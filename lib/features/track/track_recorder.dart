import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../../core/diag/diag.dart';
import '../../core/geo/track_math.dart';
import 'track_repository.dart';

enum RecState { idle, recording, paused }

/// Итог попытки начать запись.
enum RecStart { ok, noPermission, gpsOff, failed }

/// Что сейчас происходит с записью (для кнопки и окна «Запись трека»).
class RecSnapshot {
  const RecSnapshot({
    this.state = RecState.idle,
    this.trackId,
    this.distanceM = 0,
    this.points = 0,
    this.startedAt,
  });

  final RecState state;
  final int? trackId;
  final double distanceM;
  final int points;
  final DateTime? startedAt;
}

/// Запись трека в базу. Живёт, пока работает приложение (не привязана к экрану карты).
///
/// Запись идёт и при выключенном экране: подписка на GPS работает как служба переднего плана
/// с уведомлением «Идёт запись трека». Фоновое разрешение ACCESS_BACKGROUND_LOCATION не запрашиваем:
/// если приложение закрыто совсем (смахнули из списка задач или систему убила), запись прерывается,
/// а уже записанные точки остаются в базе.
class TrackRecorder {
  TrackRecorder({required this.repo, Stream<Position> Function()? positions, DateTime Function()? now})
      : _positions = positions ?? _defaultPositions,
        _now = now ?? DateTime.now;

  final TrackRepository repo;
  final Stream<Position> Function() _positions;
  final DateTime Function() _now;

  /// Единый рекордер приложения (создаётся при открытии карты).
  static TrackRecorder? instance;

  final ValueNotifier<RecSnapshot> snapshot = ValueNotifier(const RecSnapshot());

  /// Точки текущей записи (для линии на карте).
  final ValueNotifier<List<GeoPt>> live = ValueNotifier(const []);

  StreamSubscription<Position>? _sub;
  final List<TrackPt> _buffer = [];
  int _flushed = 0; // сколько точек уже в базе
  int _seq = 0;
  double _dist = 0;
  GeoPt? _last;
  int? _trackId;
  DateTime? _startedAt;
  RecState _state = RecState.idle;

  /// Первая точка после паузы: помечается в базе скоростью -1, чтобы шаг через паузу не считался путём.
  bool _newSegment = false;

  /// Не точнее этого (метры) точки пропускаем: в помещении и в начале GPS даёт «прыжки».
  static const double maxAccuracyM = 50;

  /// Ближе этого к прошлой точке (метры) точку не пишем.
  static const double minStepM = 3;

  static Stream<Position> _defaultPositions() => Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Мой Навигатор',
            notificationText: 'Идёт запись трека',
            enableWakeLock: true,
          ),
        ),
      );

  RecState get state => _state;

  void _publish() {
    snapshot.value = RecSnapshot(
      state: _state,
      trackId: _trackId,
      distanceM: _dist,
      points: _seq,
      startedAt: _startedAt,
    );
  }

  Future<RecStart> _checkAccess() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return RecStart.gpsOff;
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        return RecStart.noPermission;
      }
      return RecStart.ok;
    } catch (e, st) {
      Diag.record('Запись трека (разрешения)', e, st);
      return RecStart.failed;
    }
  }

  /// Начать новую запись. [skipAccessCheck] нужен тестам.
  Future<RecStart> start({String? name, bool skipAccessCheck = false}) async {
    if (_state != RecState.idle) return RecStart.ok;
    if (!skipAccessCheck) {
      final a = await _checkAccess();
      if (a != RecStart.ok) {
        Diag.note('Запись трека', 'не начата: $a');
        return a;
      }
    }
    try {
      final t = _now();
      _startedAt = t;
      _trackId = await repo.create(name ?? defaultTrackName(t), t);
      TrackRepository.setActive(_trackId);
      _seq = 0;
      _flushed = 0;
      _dist = 0;
      _last = null;
      _buffer.clear();
      live.value = const [];
      _state = RecState.recording;
      _listen();
      _publish();
      return RecStart.ok;
    } catch (e, st) {
      Diag.record('Запись трека (начало)', e, st);
      _state = RecState.idle;
      return RecStart.failed;
    }
  }

  void _listen() {
    _sub?.cancel();
    _sub = _positions().listen(
      onPosition,
      onError: (Object e, StackTrace st) => Diag.record('Запись трека (GPS)', e, st),
    );
  }

  /// Новая точка от GPS (открыто для тестов).
  void onPosition(Position p) {
    if (_state != RecState.recording) return;
    if (p.accuracy.isFinite && p.accuracy > maxAccuracyM) return;
    final cur = GeoPt(p.latitude, p.longitude);
    final prev = _last;
    if (prev != null) {
      final d = distM(prev, cur);
      if (d < minStepM) return;
      _dist += d;
    }
    _last = cur;
    _buffer.add(TrackPt(
      seq: _seq,
      lat: p.latitude,
      lon: p.longitude,
      time: p.timestamp,
      ele: p.altitude.isFinite ? p.altitude : null,
      speed: _newSegment ? kSegmentStartSpeed : (p.speed.isFinite && p.speed >= 0 ? p.speed : null),
      accuracy: p.accuracy.isFinite ? p.accuracy : null,
    ));
    _newSegment = false;
    _seq++;
    live.value = [...live.value, cur];
    _publish();
    if (_buffer.length >= 5) unawaited(_flush());
  }

  Future<void> _flush() async {
    final id = _trackId;
    if (id == null || _buffer.isEmpty) return;
    final chunk = List<TrackPt>.of(_buffer);
    _buffer.clear();
    try {
      await repo.addPoints(id, _flushed, chunk, distanceM: _dist);
      _flushed += chunk.length;
    } catch (e, st) {
      _buffer.insertAll(0, chunk);
      Diag.record('Запись трека (сохранение точек)', e, st);
    }
  }

  Future<void> pause() async {
    if (_state != RecState.recording) return;
    _state = RecState.paused;
    await _sub?.cancel();
    _sub = null;
    await _flush();
    _publish();
  }

  Future<void> resume() async {
    if (_state != RecState.paused) return;
    _state = RecState.recording;
    _last = null; // не считаем «прыжок» за время паузы как пройденный путь
    _newSegment = true;
    _listen();
    _publish();
  }

  /// Закончить запись. Возвращает номер сохранённого трека; null, если точек меньше двух (трек удалён).
  Future<int?> stop() async {
    if (_state == RecState.idle) return null;
    await _sub?.cancel();
    _sub = null;
    await _flush();
    final id = _trackId;
    final enough = _seq >= 2;
    int? saved;
    try {
      if (id != null) {
        if (enough) {
          await repo.finish(id, _now());
          saved = id;
        } else {
          await repo.delete(id);
        }
      }
    } catch (e, st) {
      Diag.record('Запись трека (завершение)', e, st);
    }
    _state = RecState.idle;
    _trackId = null;
    TrackRepository.setActive(null);
    _startedAt = null;
    _last = null;
    _buffer.clear();
    live.value = const [];
    _publish();
    return saved;
  }
}
