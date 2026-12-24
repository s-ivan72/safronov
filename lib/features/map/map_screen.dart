import 'dart:convert';
import 'dart:io';
import 'dart:async';
import 'dart:math' as math;
import 'dart:math' show Point;

import 'package:flutter/gestures.dart';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_compass/flutter_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre_gl/maplibre_gl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/region_picker_screen.dart';
import '../../app/region_prefs.dart';
import '../../app/regions.dart';
import '../../core/db/app_database.dart';
import '../../core/geo/bearing.dart';
import '../../core/diag/diag.dart';
import '../fishing/fishing_edit_screen.dart';
import '../fishing/fishing_filter_sheet.dart';
import '../fishing/fishing_repository.dart';
import '../fishing/fishing_spot.dart';
import '../hunting_grounds/hunting_ground_repository.dart';
import '../hunting_grounds/hunting_grounds_layer.dart';
import '../hunting_grounds/hunting_pack_store.dart';
import '../hunting_grounds/hunting_point_card.dart';
import '../ice_water/ice_water_layer.dart';
import '../ice_water/ice_water_repository.dart';
import '../huts/hut_edit_screen.dart';
import '../huts/user_hut.dart';
import '../huts/hut_catalog.dart' show osmHutKey;
import '../huts/hut_catalog_section.dart';
import 'hut_markers.dart';
import 'crossing_markers.dart';
import '../crossings/crossing_catalog.dart';
import '../crossings/crossing_marks.dart';
import '../crossings/crossing_status.dart';
import '../crossings/crossings_screen.dart' show CrossingCard;
import '../routing/water/water_pack.dart';
import '../packs/region_data.dart';
import '../packs/region_manager_screen.dart';
import '../search/search_screen.dart';
import 'sat_area.dart';
import '../routing/valhalla_service.dart';
import '../salt_licks/salt_lick_edit_screen.dart';
import '../salt_licks/salt_lick_repository.dart';
import 'offline_style.dart';
import 'online_style.dart';
import '../routing/online/online_router.dart';
import 'points_layer.dart';
import 'rivers_layer.dart';
import 'compass_math.dart';
import 'downloaded_areas.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import '../routing/navigation/nav_math.dart';
import '../../core/geo/track_math.dart';
import '../track/saved_tracks_screen.dart';
import '../track/track_recorder.dart';
import '../track/track_repository.dart';
import 'wind_rose.dart';
import '../routing/route_failure.dart';
import '../routing/multimodal/multimodal_route.dart';
import '../routing/multimodal/planner.dart';
import '../routing/multimodal/road_route.dart' show LatLon;
import '../routing/multimodal/valhalla_road_router.dart';
import '../routing/water/river_router.dart';
import '../routing/water/water_packs.dart';

/// Карта региона: офлайн-подложка (скачанный пакет или обзор из APK), границы охотугодий, лёд и вода,
/// солонцы, места рыбалки, маршрут Valhalla.
class MapScreen extends StatefulWidget {
  const MapScreen({
    super.key,
    required this.region,
    this.focusLat,
    this.focusLon,
    this.routeToFocus = false,
  });

  /// Сразу построить маршрут от «Где я» до точки focusLat/focusLon («Маршрут сюда» из «Моих мест»).
  final bool routeToFocus;

  final Region region;

  /// Если задано: карта открывается на этой точке (из списка «На карте»).
  final double? focusLat;
  final double? focusLon;

  @override
  State<MapScreen> createState() => _MapScreenState();
}

/// Что показывать на карте (живёт, пока открыто приложение).
class MapLayersState {
  static bool saltLicks = true;
  static bool fishing = true;
  static FishingFilter fishingFilter = const FishingFilter();
  static bool huts = true;
  static bool rivers = false;
  static bool areas = true;
  static MapMode mode = MapMode.hybrid;

  /// Онлайн-карта (dev7) вместо офлайн-подложки. Офлайн-карты при этом не меняются.
  static bool online = false;
}

class _MapScreenState extends State<MapScreen> {
  final _salt = PointsLayer(prefix: 'salt', color: '#8D6E63');
  final _fish = PointsLayer(prefix: 'fish', color: '#1565C0');
  List<Hut> _osmHuts = const [];

  /// Нет пакета «Подписи и данные» региона: чужих избушек нет, показываем подсказку.
  bool _hutDataMissing = false;

  /// Текущий маршрут (линия) и отмеченный результат поиска: рисуются заново после смены вида карты.
  Map<String, dynamic>? _routeFc;

  /// Текущий маршрут из этапов (карточка внизу). null: прямая или маршрута нет.
  MultimodalRoute? _mm;

  /// Варианты маршрута («Быстрый», «С лодкой» ...) и выбранный; остальные рисуются бледными линиями.
  List<RouteAlternative> _alts = const [];
  int _altSel = 0;

  /// Подпись под маршрутом без заметок этапов (прямая, «нет пакета рек», закрытая переправа).
  String _routeExtra = '';

  /// Посёлки у рек (assets/data/river_settlements.json) для мест спуска лодки.
  static List<RiverSettlement>? _settlements;

  /// Слой «Реки»: какие данные сейчас в источнике (null — пусто).
  String? _riversShownFor;

  /// Карточка маршрута развёрнута (по строке на этап).
  bool _cardOpen = false;
  RiverRouter? _river;
  String? _riverRegion;
  LatLng? _searchPt;

  /// Номер загрузки стиля: растёт при каждой смене вида карты (гибрид/спутник/схема).
  int _styleGen = 0;
  final Set<String> _quietLogged = {};
  List<UserHut> _userHuts = const [];

  /// Переправы (ледовые из набора и паромы OSM) с состоянием: для карты и маршрута.
  List<KnownCrossing> _crossings = const [];
  CrossingCatalog? _crossCat;

  MapLibreMapController? _controller;
  OfflineStyle? _style;
  AppDatabase? _db;
  final _valhalla = ValhallaService();
  final _online = OnlineRouter();
  int _routeGen = 0;
  String _status = '';
  bool _layersReady = false;

  /// Где я (последняя точка GPS), начало маршрута «отсюда», метка «Вернуться».
  LatLng? _me;
  LatLng? _routeFrom;
  LatLng? _mark;

  /// Движение указателя: если палец/мышь сдвинулись, удержание не считается «долгим нажатием»
  /// (в BlueStacks зажатая кнопка мыши при перетаскивании приходит как долгое нажатие).
  Offset? _downPos;
  bool _pointerMoved = false;

  @override
  void initState() {
    super.initState();
    _init();
    _loadMark();
  }

  static const _empty = {'type': 'FeatureCollection', 'features': <Object>[]};

  Map<String, dynamic> _pointFc(LatLng? ll) => ll == null
      ? _empty
      : {
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'properties': <String, Object?>{},
              'geometry': {
                'type': 'Point',
                'coordinates': [ll.longitude, ll.latitude],
              },
            },
          ],
        };

  Future<File> _markFile() async =>
      File(p.join((await getApplicationDocumentsDirectory()).path, 'mark.json'));

  Future<void> _loadMark() async {
    try {
      final f = await _markFile();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      _mark = LatLng((j['lat'] as num).toDouble(), (j['lon'] as num).toDouble());
      await _setSource('mark-src', _pointFc(_mark));
    } catch (_) {}
  }

  /// Текущее местоположение (GPS). null — нет разрешения или выключена геолокация.
  Future<LatLng?> _locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _setStatus('Геолокация выключена: включите GPS');
        return null;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        _setStatus('Нет разрешения на геолокацию');
        return null;
      }
      Position? pos;
      try {
        pos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 20),
          ),
        );
      } catch (_) {
        pos = await Geolocator.getLastKnownPosition();
      }
      if (pos == null) {
        _setStatus('GPS пока не определил место. Подождите на открытом месте.');
        return null;
      }
      final ll = LatLng(pos.latitude, pos.longitude);
      _me = ll;
      await _setSource('me-src', _pointFc(ll));
      return ll;
    } catch (e) {
      _setStatus('Ошибка GPS: $e');
      return null;
    }
  }

  void _setStatus(String s) {
    if (mounted) setState(() => _status = s);
  }

  /// Ошибка «карта/источник/слой ещё не готовы» (стиль перезагружается): не показываем как ошибку,
  /// один раз пишем в файл журнала. Остальные ошибки: в журнал ошибок как обычно.
  void _mapError(String what, Object e, StackTrace st) {
    if (isMapNotReadyError(e)) {
      if (_quietLogged.add(what)) Diag.note('Карта', '$what: карта ещё не готова, данные дорисуются после загрузки ($e)');
    } else {
      Diag.record('Карта ($what)', e, st);
    }
  }

  /// Обновить точки GeoJSON-источника, только когда слои карты готовы.
  Future<void> _setSource(String id, Map<String, dynamic> fc) async {
    final c = _controller;
    if (c == null || !_layersReady) return;
    try {
      await c.setGeoJsonSource(id, fc);
    } catch (e, st) {
      _mapError('источник $id', e, st);
    }
  }

  /// Чужие избушки из пакета «Подписи и данные» (перечитываются после возврата из «Регионы и пакеты»).
  Future<void> _loadOsmHuts() async {
    try {
      final has = await (await RegionData.fileFor(widget.region)).exists();
      final huts = has ? (await RegionData.load(widget.region))?.huts ?? const <Hut>[] : const <Hut>[];
      _osmHuts = huts;
      _hutDataMissing = !has;
      if (mounted) setState(() {});
    } catch (e, st) {
      Diag.record('Карта (избушки)', e, st);
    }
  }

  /// После «Регионы и пакеты»: подхватить скачанное без повторного открытия карты.
  Future<void> _openPacks() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => RegionManagerScreen(initialRegion: widget.region)),
    );
    if (!mounted) return;
    RegionData.invalidate();
    await _loadOsmHuts();
    await _loadAreas();
    await _setMode(MapLayersState.mode);
  }

  Future<void> _clearRoute() async {
    _routeGen++;
    if (_navActive) _stopNav();
    _routeFc = null;
    _mm = null;
    _alts = const [];
    _routeFrom = null;
    await _setSource('route-src', _empty);
    await _setSource('route-alt-src', _empty);
    _setStatus('');
  }

  Future<void> _whereAmI() async {
    final ll = await _locate();
    if (ll == null) return;
    await _controller?.animateCamera(CameraUpdate.newLatLngZoom(ll, 14));
    _setStatus('Вы здесь: ${ll.latitude.toStringAsFixed(5)}, ${ll.longitude.toStringAsFixed(5)}');
  }

  final GlobalKey _mapKey = GlobalKey();
  final GlobalKey _cardKey = GlobalKey();

  /// Масштаб карты (плитки 512 px), при котором прямоугольник [s,w,n,e] помещается в область w×h px.
  static double _zoomForBounds(double s, double w, double n, double e, double wPx, double hPx) {
    double mercY(double lat) {
      final r = lat * math.pi / 180;
      return (1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2;
    }
    final dx = ((e - w) / 360).abs().clamp(1e-9, 1.0);
    final dy = (mercY(s) - mercY(n)).abs().clamp(1e-9, 1.0);
    final zx = math.log(wPx / (512 * dx)) / math.ln2;
    final zy = math.log(hPx / (512 * dy)) / math.ln2;
    return math.max(3.0, math.min(16.0, math.min(zx, zy)));
  }

  /// Показать весь маршрут на экране. Границы считаются в Dart по всем точкам (хоть тысячи),
  /// отступ снизу берётся из реальной высоты карточки маршрута и не даёт области стать слишком узкой.
  Future<void> _fitRoute(List<LatLng> pts) async {
    if (pts.length < 2) return;
    var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
    for (final p in pts) {
      s = p.latitude < s ? p.latitude : s;
      n = p.latitude > n ? p.latitude : n;
      w = p.longitude < w ? p.longitude : w;
      e = p.longitude > e ? p.longitude : e;
    }
    // Дать карточке построиться, чтобы измерить её высоту.
    try {
      await WidgetsBinding.instance.endOfFrame;
    } catch (_) {}
    if (!mounted) return;
    double mapH = MediaQuery.sizeOf(context).height, mapW = MediaQuery.sizeOf(context).width;
    var bottom = 110.0; // место под кнопку «Точка» и подпись
    try {
      final mapBox = _mapKey.currentContext?.findRenderObject() as RenderBox?;
      if (mapBox != null && mapBox.hasSize) {
        mapH = mapBox.size.height;
        mapW = mapBox.size.width;
        final cardBox = _cardKey.currentContext?.findRenderObject() as RenderBox?;
        if (cardBox != null && cardBox.attached && cardBox.hasSize) {
          final top = cardBox.localToGlobal(Offset.zero, ancestor: mapBox).dy;
          bottom = (mapH - top) + 24;
        }
      }
    } catch (err, st) {
      Diag.note('Карта', 'Не удалось измерить карточку маршрута для охвата: $err\n$st');
    }
    const top = 110.0, side = 40.0;
    // Свободная область должна остаться не меньше 30 % высоты карты.
    final maxSum = mapH * 0.7;
    if (top + bottom > maxSum) bottom = math.max(60.0, maxSum - top);
    final bounds = LatLngBounds(southwest: LatLng(s, w), northeast: LatLng(n, e));
    // ignore: avoid_print
    try {
      await _controller?.animateCamera(CameraUpdate.newLatLngBounds(
        bounds,
        left: side, right: side, top: top, bottom: bottom,
      ));
      // ignore: avoid_print
    } catch (err, st) {
      // ignore: avoid_print
      Diag.note('Карта', 'Охват маршрута (animateCamera по границам) не удался: $err\n$st');
      try {
        // Запасной путь: центр и масштаб считаем сами, без нативного вычисления границ.
        final z = _zoomForBounds(s, w, n, e, mapW - 2 * side, mapH - top - bottom);
        final cLat = (s + n) / 2, cLon = (w + e) / 2;
        await _controller?.animateCamera(CameraUpdate.newLatLngZoom(LatLng(cLat, cLon), z));
      } catch (err2, st2) {
        Diag.record('Карта (охват маршрута)', err2, st2);
      }
    }
  }

  Future<void> _setMark() async {
    final ll = await _locate();
    if (ll == null) return;
    _mark = ll;
    await (await _markFile()).writeAsString(jsonEncode({'lat': ll.latitude, 'lon': ll.longitude}));
    await _setSource('mark-src', _pointFc(ll));
    _setStatus('Метка поставлена. «Вернуться» покажет путь к ней.');
  }

  Future<void> _returnToMark() async {
    final mark = _mark;
    if (mark == null) {
      _setStatus('Метки нет: сначала нажмите «Метка» там, куда надо вернуться.');
      return;
    }
    final me = await _locate();
    if (me == null) return;
    await _buildRoute(mark, from: me);
  }

  Future<void> _init() async {
    try {
      Diag.stage('карта: подложка ${widget.region.packFile}, стиль и БД');
      // БД отдельно: если она сломается, карта всё равно покажется.
      final dbFuture = AppDatabase.open()
          .then<AppDatabase?>((d) => d)
          .catchError((Object e, StackTrace st) {
            Diag.record('Карта (БД)', e, st);
            return null;
          });
      var style = await loadOfflineStyle(widget.region, MapLayersState.mode);
    if (MapLayersState.online) {
      try {
        style = OfflineStyle(await loadOnlineStyle(), hasBasemap: true, mode: MapLayersState.mode);
      } catch (e) {
        MapLayersState.online = false;
        Diag.note('Онлайн-карта', 'не загрузилась при открытии: $e');
      }
    }
    await _loadOsmHuts();
      final db = await dbFuture;
      if (!mounted) return;
      if (db != null) _initRecorder(db);
      _areas = await findDownloadedAreas();
      Diag.stage('карта: создание виджета MapLibre');
      setState(() {
        _style = style;
        _db = db;
        _status = !style.hasBasemap
            ? 'Нет офлайн-карты для региона «${widget.region.nameRu}» (${widget.region.packFile}): показан пустой фон'
            : style.overviewOnly
            ? 'Подробная карта региона не скачана: показан обзор. Кнопка ⬇ вверху — «Регионы и пакеты».'
            : db == null
            ? 'База данных не открылась: точки не показаны (см. журнал ошибок)'
            : '';
      });
    } catch (e, st) {
      Diag.record('Карта (init)', e, st);
      if (mounted) setState(() => _status = 'Ошибка карты: $e');
    }
  }

  void _onMapCreated(MapLibreMapController c) {
    _controller = c;
    c.onFeatureTapped.add(_onFeatureTapped);
    c.addListener(_onCameraChanged);
  }

  // ---- Роза ветров и компас ----
  /// Азимут карты для розы ветров (обновляется при каждом движении камеры).
  final ValueNotifier<double> _bearing = ValueNotifier<double>(0);
  StreamSubscription<CompassEvent>? _compassSub;
  Timer? _noSignalTimer;
  bool _following = false;
  double? _heading;
  double? _appliedHeading;
  DateTime _lastHeadingApply = DateTime.fromMillisecondsSinceEpoch(0);

  void _onCameraChanged() {
    final b = _controller?.cameraPosition?.bearing;
    if (b != null && b.isFinite) {
      final n = normDeg(b);
      if ((n - _bearing.value).abs() > 0.01) _bearing.value = n;
    }
  }

  /// Нажатие на розу ветров: выключить слежение за компасом и повернуть карту на север, без наклона.
  Future<void> _resetNorth() async {
    if (_following) _stopCompass();
    if (_courseUp) _stopCourse();
    final c = _controller;
    final cam = c?.cameraPosition;
    if (c == null || cam == null) return;
    try {
      await c.animateCamera(CameraUpdate.newCameraPosition(
        CameraPosition(target: cam.target, zoom: cam.zoom, bearing: 0, tilt: 0),
      ));
      _bearing.value = 0;
    } catch (e, st) {
      Diag.record('Карта (роза ветров, поворот на север)', e, st);
    }
  }

  void _compassMessage(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 6)));
  }

  void _stopCompass() {
    _compassSub?.cancel();
    _compassSub = null;
    _noSignalTimer?.cancel();
    _noSignalTimer = null;
    _appliedHeading = null;
    if (mounted) setState(() => _following = false);
  }

  void _noCompass(String why) {
    Diag.note('Компас', 'Режим компаса не включился: $why');
    _stopCompass();
    _compassMessage('Компас недоступен: в телефоне нет датчика направления или он не отвечает. Карта осталась как была.');
  }

  /// Кнопка компаса: карта поворачивается вслед за телефоном (по магнитометру). Повторное нажатие выключает.
  void _toggleCompass() {
    if (_following) {
      _stopCompass();
      return;
    }
    if (_courseUp) {
      _stopCourse();
      return;
    }
    _startPhoneCompass();
  }

  void _startPhoneCompass() {
    if (_courseUp) _stopCourse();
    Stream<CompassEvent>? events;
    try {
      events = FlutterCompass.events;
    } catch (e, st) {
      Diag.record('Компас (запуск датчика)', e, st);
    }
    if (events == null) {
      _noCompass('датчик не найден (поток событий отсутствует)');
      return;
    }
    var got = false;
    setState(() {
      _following = true;
      _heading = null;
      _appliedHeading = null;
    });
    _noSignalTimer = Timer(const Duration(seconds: 4), () {
      if (!got) _noCompass('за 4 секунды не пришло ни одного значения');
    });
    _compassSub = events.listen(
      (e) {
        final h = headingFromSensor(e.heading);
        if (h == null) {
          if (!got) _noCompass('датчик не отдаёт направление (heading = null)');
          return;
        }
        got = true;
        _noSignalTimer?.cancel();
        final smooth = _heading == null ? h : smoothHeading(_heading!, h);
        _heading = smooth;
        final now = DateTime.now();
        if (shouldApplyHeading(_appliedHeading, smooth) &&
            now.difference(_lastHeadingApply).inMilliseconds >= 120) {
          _appliedHeading = smooth;
          _lastHeadingApply = now;
          _controller?.moveCamera(CameraUpdate.bearingTo(smooth)).catchError((Object err, StackTrace st) {
            Diag.record('Компас (поворот карты)', err, st);
            return false;
          });
        }
        if (mounted) setState(() {});
      },
      onError: (Object err, StackTrace st) {
        Diag.record('Компас (датчик)', err, st);
        _noCompass('ошибка датчика: $err');
      },
    );
  }

  // ---- Режимы компаса, курс по GPS, азимут до точки, треки ----
  bool _courseUp = false;
  double? _course; // последний известный курс (направление движения), градусы
  double _speedKmh = 0;
  GeoPt? _prevFix;
  DateTime _prevFixAt = DateTime.fromMillisecondsSinceEpoch(0);
  StreamSubscription<Position>? _posSub;

  LatLng? _target;
  String _targetName = '';
  List<GeoPt>? _back; // линия «Вернуться по треку» (трек задом наперёд)
  PathProgress? _backProg;
  List<GeoPt>? _shown; // трек, показанный на карте
  String _shownName = '';
  double _shownDistM = 0; // длина показанного трека из базы (без шагов через паузу)
  Set<int> _backSkips = const {};
  List<DownloadedArea> _areas = const [];
  TrackRecorder? _rec;

  Map<String, dynamic> _lineFc(List<GeoPt>? pts) => pts == null || pts.length < 2
      ? _empty
      : {
          'type': 'FeatureCollection',
          'features': [
            {
              'type': 'Feature',
              'properties': <String, Object?>{},
              'geometry': {
                'type': 'LineString',
                'coordinates': [for (final q in pts) [q.lon, q.lat]],
              },
            },
          ],
        };

  GeoPt? get _meGeo => _me == null ? null : GeoPt(_me!.latitude, _me!.longitude);

  /// Есть ли разрешение и включён ли GPS; иначе пишет причину на экран.
  Future<bool> _gpsAllowed() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        _compassMessage('Геолокация выключена: включите GPS в телефоне.');
        return false;
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        _compassMessage('Нет разрешения на геолокацию. Разрешите её для приложения в настройках телефона.');
        return false;
      }
      return true;
    } catch (e, st) {
      Diag.record('GPS (разрешения)', e, st);
      return false;
    }
  }

  /// Подписка на GPS нужна, пока включён режим «по ходу», выбрана точка или идёт возврат по треку.
  void _syncPos() {
    final need = _courseUp || _target != null || _back != null || _navActive;
    if (need && _posSub == null) {
      try {
        _posSub = Geolocator.getPositionStream(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, distanceFilter: 2),
        ).listen(_onPos, onError: (Object e, StackTrace st) => Diag.record('GPS (поток)', e, st));
      } catch (e, st) {
        Diag.record('GPS (подписка)', e, st);
      }
    } else if (!need) {
      _posSub?.cancel();
      _posSub = null;
    }
  }

  /// Новая точка GPS: курс и скорость (от датчика или по двум соседним точкам), линия до цели, возврат по треку.
  void _onPos(Position pos) {
    final ll = LatLng(pos.latitude, pos.longitude);
    final cur = GeoPt(pos.latitude, pos.longitude);
    _me = ll;
    _setSource('me-src', _pointFc(ll));
    var speed = pos.speed.isFinite && pos.speed > 0 ? pos.speed : 0.0;
    double heading = pos.heading.isFinite ? pos.heading : -1;
    if (speed < 0.5) {
      // Датчик скорости молчит (так бывает на эмуляторе): считаем по сдвигу между точками.
      final d = _prevFix == null ? null : deriveMotion(_prevFix!, _prevFixAt, cur, pos.timestamp);
      if (d != null) {
        speed = d.speedMps;
        heading = d.courseDeg;
      }
    }
    if (_prevFix == null || distM(_prevFix!, cur) >= 3) {
      _prevFix = cur;
      _prevFixAt = pos.timestamp;
    }
    _speedKmh = speed * 3.6;
    final c = courseFromMotion(speedMps: speed, headingDeg: heading, lastCourse: _course);
    if (c != null) _course = _course == null ? c : smoothHeading(_course!, c, k: 0.6);
    if (_courseUp) {
      final cam = _controller?.cameraPosition;
      if (cam != null) {
        _controller
            ?.moveCamera(CameraUpdate.newCameraPosition(
              CameraPosition(target: ll, zoom: _navActive ? _navZoomV : cam.zoom, bearing: _course ?? cam.bearing, tilt: 0),
            ))
            .catchError((Object err, StackTrace st) {
          Diag.record('Компас (поворот по ходу)', err, st);
          return false;
        });
      }
    }
    _drawTargetLine();
    _updateBackProgress();
    if (_navActive) _navStep(cur, speed);
    if ((_back != null || _navActive) && _status.startsWith('Вы здесь')) {
      _status = 'Вы здесь: ${pos.latitude.toStringAsFixed(5)}, ${pos.longitude.toStringAsFixed(5)}';
    }
    if (mounted) setState(() {});
  }

  void _drawTargetLine() {
    final me = _meGeo;
    final t = _target;
    _setSource('target-line-src', me != null && t != null ? _lineFc([me, GeoPt(t.latitude, t.longitude)]) : _empty);
  }

  void _stopCourse() {
    _courseUp = false;
    _syncPos();
    if (mounted) setState(() {});
  }

  Future<void> _startCourse() async {
    if (_following) _stopCompass();
    if (!await _gpsAllowed()) return;
    _courseUp = true;
    _syncPos();
    if (mounted) setState(() {});
    final ll = await _locate();
    if (ll != null) await _controller?.animateCamera(CameraUpdate.newLatLng(ll));
    _compassMessage(_course == null
        ? 'Карта повернётся по ходу движения, когда вы пойдёте быстрее 3 км/ч. Пока стоите: север сверху.'
        : 'Карта поворачивается по ходу движения.');
  }

  /// Выбор режима: север сверху, по компасу телефона, по ходу движения.
  Future<void> _compassMenu() async {
    final cur = _courseUp ? 'course' : (_following ? 'phone' : 'north');
    Widget item(BuildContext ctx, String v, IconData icon, String title, String sub) => ListTile(
          leading: Icon(icon, size: 30),
          title: Text(title, style: const TextStyle(fontSize: 18)),
          subtitle: Text(sub),
          trailing: cur == v ? const Icon(Icons.check_circle, color: Color(0xFF2E7D32)) : null,
          onTap: () => Navigator.pop(ctx, v),
        );
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text('Как поворачивать карту', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            ),
            item(ctx, 'north', Icons.north, 'Север сверху', 'Карта не поворачивается'),
            item(ctx, 'phone', Icons.explore, 'По компасу телефона', 'Карта поворачивается, как вы держите телефон'),
            item(ctx, 'course', Icons.navigation, 'По ходу движения', 'Карта поворачивается по GPS, когда вы идёте быстрее 3 км/ч'),
          ],
        ),
      ),
    );
    if (v == null || !mounted) return;
    switch (v) {
      case 'north':
        await _resetNorth();
      case 'phone':
        if (_courseUp) _stopCourse();
        if (!_following) _startPhoneCompass();
      case 'course':
        await _startCourse();
    }
  }

  // ---- Азимут и расстояние до выбранной точки ----
  Future<void> _setTarget(LatLng p, String name) async {
    _target = p;
    _targetName = name;
    if (mounted) setState(() {});
    await _setSource('target-src', _pointFc(p));
    _syncPos();
    if (_me == null) await _locate();
    _drawTargetLine();
    if (mounted) setState(() {});
  }

  Future<void> _clearTarget() async {
    _target = null;
    _syncPos();
    await _setSource('target-src', _empty);
    await _setSource('target-line-src', _empty);
    if (mounted) setState(() {});
  }

  // ---- Запись трека ----
  Future<void> _fitPts(List<GeoPt> pts) async {
    if (pts.isEmpty) return;
    final b = boundsOf(pts);
    try {
      await _controller?.animateCamera(CameraUpdate.newLatLngBounds(
        LatLngBounds(southwest: LatLng(b[0], b[1]), northeast: LatLng(b[2], b[3])),
        left: 60, top: 120, right: 100, bottom: 160,
      ));
    } catch (e, st) {
      Diag.record('Карта (показать трек)', e, st);
    }
  }

  void _initRecorder(AppDatabase db) {
    final rec = TrackRecorder.instance ??= TrackRecorder(repo: TrackRepository(db));
    _rec = rec;
    rec.live.addListener(_onRecLive);
    rec.snapshot.addListener(_onRecSnap);
  }

  void _onRecLive() => _setSource('rec-src', _lineFc(_rec?.live.value));
  void _onRecSnap() {
    if (mounted) setState(() {});
  }

  Future<void> _startRec() async {
    final rec = _rec;
    if (rec == null) {
      _compassMessage('База данных не открылась: запись трека недоступна (см. журнал ошибок).');
      return;
    }
    final r = await rec.start();
    switch (r) {
      case RecStart.ok:
        _compassMessage('Запись трека началась. В шторке видно уведомление «Идёт запись трека»; запись рассчитана на работу и при выключенном экране.');
      case RecStart.noPermission:
        _compassMessage('Нет разрешения на геолокацию. Разрешите её для приложения в настройках телефона.');
      case RecStart.gpsOff:
        _compassMessage('Геолокация выключена: включите GPS в телефоне.');
      case RecStart.failed:
        _compassMessage('Запись не началась. Причина записана в журнал ошибок.');
    }
  }

  Future<void> _stopRec() async {
    final id = await _rec?.stop();
    _compassMessage(id == null
        ? 'Трек слишком короткий (меньше двух точек), он не сохранён.'
        : 'Трек сохранён. Он в списке «Трек» → «Сохранённые треки».');
  }

  Future<void> _openSavedTracks() async {
    final db = _db;
    if (db == null) return;
    final repo = TrackRepository(db);
    final ch = await Navigator.of(context).push<TrackChoice>(
      MaterialPageRoute(builder: (_) => SavedTracksScreen(repo: repo)),
    );
    if (ch == null || !mounted) return;
    try {
      final rawPts = await repo.points(ch.track.id);
      final pts = [for (final q in rawPts) q.geo];
      final skips = segmentStarts(rawPts);
      if (pts.length < 2) {
        _compassMessage('В этом треке меньше двух точек.');
        return;
      }
      if (ch.action == TrackAction.show) {
        _shown = pts;
        _shownName = ch.track.name;
        _shownDistM = ch.track.distanceM > 0 ? ch.track.distanceM : pathLengthM(pts);
        await _setSource('track-src', _lineFc(pts));
        await _fitPts(pts);
      } else {
        await _startBack(pts, skips);
      }
      if (mounted) setState(() {});
    } catch (e, st) {
      Diag.record('Трек (показать)', e, st);
      _compassMessage('Не удалось открыть трек: $e');
    }
  }

  /// «Вернуться по треку»: линия идёт от конца трека к началу; считаем, сколько осталось.
  Future<void> _startBack(List<GeoPt> trackPts, Set<int> skips) async {
    _back = trackPts.reversed.toList();
    _backSkips = reversedSkips(trackPts.length, skips);
    _backProg = null;
    await _setSource('back-src', _lineFc(_back));
    _syncPos();
    // Обновляем место, чтобы остаток считался от текущего положения, а не от старой точки.
    await _locate();
    _updateBackProgress(allowFinish: false);
    final fit = <GeoPt>[...trackPts.reversed];
    final meNow = _meGeo;
    if (meNow != null) fit.add(meNow);
    await _fitPts(fit);
    _compassMessage('Идите по бирюзовой линии: это ваш трек в обратную сторону. Внизу видно, сколько осталось.');
  }

  void _updateBackProgress({bool allowFinish = true}) {
    final b = _back;
    final me = _meGeo;
    if (b == null || me == null) return;
    final pr = progressAlong(b, me, skipStepTo: _backSkips);
    _backProg = pr;
    if (allowFinish && pr != null && pr.remainingM < 25 && pr.nearestIndex >= b.length - 2) {
      _compassMessage('Вы вернулись к началу трека.');
      _clearBack();
    }
  }

  Future<void> _clearBack() async {
    _back = null;
    _backProg = null;
    _syncPos();
    await _setSource('back-src', _empty);
    if (mounted) setState(() {});
  }

  Future<void> _clearShown() async {
    _shown = null;
    await _setSource('track-src', _empty);
    if (mounted) setState(() {});
  }

  Future<void> _trackMenu() async {
    final rec = _rec;
    if (rec == null) {
      _compassMessage('База данных не открылась: треки недоступны (см. журнал ошибок).');
      return;
    }
    final s = rec.snapshot.value;
    final v = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Text(
                s.state == RecState.idle
                    ? 'Трек'
                    : '${s.state == RecState.paused ? 'Пауза' : 'Идёт запись'}: ${distanceTextRu(s.distanceM)}, точек ${s.points}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
              ),
            ),
            if (s.state == RecState.idle)
              ListTile(
                leading: const Icon(Icons.fiber_manual_record, color: Color(0xFFC62828), size: 30),
                title: const Text('Начать запись', style: TextStyle(fontSize: 18)),
                subtitle: const Text('Рассчитана на работу и при выключенном экране'),
                onTap: () => Navigator.pop(ctx, 'start'),
              ),
            if (s.state == RecState.recording)
              ListTile(
                leading: const Icon(Icons.pause_circle, size: 30),
                title: const Text('Пауза', style: TextStyle(fontSize: 18)),
                onTap: () => Navigator.pop(ctx, 'pause'),
              ),
            if (s.state == RecState.paused)
              ListTile(
                leading: const Icon(Icons.play_circle, size: 30),
                title: const Text('Продолжить запись', style: TextStyle(fontSize: 18)),
                onTap: () => Navigator.pop(ctx, 'resume'),
              ),
            if (s.state != RecState.idle)
              ListTile(
                leading: const Icon(Icons.stop_circle, color: Color(0xFFC62828), size: 30),
                title: const Text('Закончить и сохранить', style: TextStyle(fontSize: 18)),
                onTap: () => Navigator.pop(ctx, 'stop'),
              ),
            ListTile(
              leading: const Icon(Icons.timeline, size: 30),
              title: const Text('Сохранённые треки', style: TextStyle(fontSize: 18)),
              subtitle: const Text('Показать на карте, вернуться по треку, выгрузить в GPX'),
              onTap: () => Navigator.pop(ctx, 'list'),
            ),
            if (_back != null)
              ListTile(
                leading: const Icon(Icons.close, size: 30),
                title: const Text('Закончить возврат по треку', style: TextStyle(fontSize: 18)),
                onTap: () => Navigator.pop(ctx, 'endback'),
              ),
          ],
        ),
      ),
    );
    if (v == null || !mounted) return;
    switch (v) {
      case 'start':
        await _startRec();
      case 'pause':
        await rec.pause();
      case 'resume':
        await rec.resume();
      case 'stop':
        await _stopRec();
      case 'list':
        await _openSavedTracks();
      case 'endback':
        await _clearBack();
    }
  }

  Future<void> _loadAreas() async {
    _areas = await findDownloadedAreas();
    await _setSource('areas-src', MapLayersState.areas ? downloadedAreasGeoJson(_areas) : _empty);
  }

  Widget _chip(IconData icon, String text, {Color color = const Color(0xFF37474F), VoidCallback? onClose, VoidCallback? onTap}) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Material(
          elevation: 4,
          color: const Color(0xF2FFFFFF),
          borderRadius: BorderRadius.circular(22),
          child: InkWell(
            borderRadius: BorderRadius.circular(22),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.fromLTRB(12, 6, onClose == null ? 12 : 4, 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 22, color: color),
                  const SizedBox(width: 6),
                  Flexible(child: Text(text, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
                  if (onClose != null)
                    InkResponse(
                      onTap: onClose,
                      radius: 20,
                      child: const Padding(padding: EdgeInsets.all(6), child: Icon(Icons.close, size: 20)),
                    ),
                ],
              ),
            ),
          ),
        ),
      );

  /// Плашки внизу слева: запись трека, возврат по треку, азимут до точки, показанный трек.
  List<Widget> _infoChips() {
    final out = <Widget>[];
    final s = _rec?.snapshot.value;
    if (s != null && s.state != RecState.idle) {
      out.add(_chip(
        s.state == RecState.paused ? Icons.pause_circle : Icons.fiber_manual_record,
        '${s.state == RecState.paused ? 'Пауза' : 'Запись'}: ${distanceTextRu(s.distanceM)}',
        color: const Color(0xFFC62828),
        onTap: _trackMenu,
      ));
    }
    final bp = _backProg;
    if (_back != null) {
      final text = bp == null
          ? 'Возврат по треку: определяю, где вы…'
          : bp.offPathM > 100
              ? 'Возврат по треку: до линии ${distanceTextRu(bp.offPathM)}, потом ${distanceTextRu(bp.remainingM)}'
              : 'Возврат по треку: осталось ${distanceTextRu(bp.remainingM)}';
      out.add(_chip(Icons.u_turn_left, text, color: const Color(0xFF00897B), onClose: _clearBack));
    }
    final t = _target;
    if (t != null) {
      final me = _meGeo;
      out.add(_chip(
        Icons.straight,
        me == null ? '$_targetName: определяю, где вы…' : '$_targetName: ${azimuthDistanceRu(me, GeoPt(t.latitude, t.longitude))}',
        color: const Color(0xFF6A1B9A),
        onClose: _clearTarget,
      ));
    }
    if (_shown != null) {
      out.add(_chip(Icons.timeline, '$_shownName: ${distanceTextRu(_shownDistM)}',
          color: const Color(0xFFEF6C00), onClose: _clearShown));
    }
    if (_courseUp) {
      out.add(_chip(
        Icons.navigation,
        _course == null ? 'По ходу: жду движения (быстрее 3 км/ч)' : 'По ходу: ${headingLabelRu(_course!)}, ${_speedKmh.round()} км/ч',
        color: const Color(0xFF2E7D32),
      ));
    }
    return out;
  }

  // ---- «Поехали»: навигация по построенному маршруту ----
  bool _navActive = false;
  NavPath? _navPath;
  List<NavEvent> _navEvents = const [];
  NavFix? _navFix;
  double _navAlong = 0;
  bool _navOff = false;
  bool _navArrived = false;
  bool _navRebuilding = false;
  double _navZoomV = 16;
  GeoPt? _navMe;
  LatLng? _navDest;
  final OffRouteTracker _offTracker = OffRouteTracker();

  void _navInit(MultimodalRoute r) {
    _navPath = NavPath.fromRoute(r);
    _navEvents = buildEvents(_navPath!);
    _navAlong = 0;
    _navFix = null;
    _navOff = false;
    _navArrived = false;
    _offTracker.reset();
    final e = _navPath!.end;
    _navDest = LatLng(e.lat, e.lon);
  }

  Future<void> _startNav() async {
    final r = _mm;
    if (r == null) return;
    try {
      if (!await _gpsAllowed()) return;
      _navInit(r);
      if (_following) _stopCompass();
      _navActive = true;
      _courseUp = true;
      _navZoomV = navZoom(0, _navPath!.stageModes.first);
      try {
        await WakelockPlus.enable();
      } catch (e, st) {
        Diag.record('Навигация (экран не гаснет)', e, st);
      }
      _syncPos();
      if (mounted) setState(() {});
      final ll = await _locate();
      if (ll != null) {
        final cam = _controller?.cameraPosition;
        await _controller?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(target: ll, zoom: _navZoomV, bearing: cam?.bearing ?? 0, tilt: 0),
        ));
        _navStep(GeoPt(ll.latitude, ll.longitude), 0);
      } else {
        _compassMessage('Не удалось определить, где вы. Навигация включится, когда появится GPS.');
      }
      if (mounted) setState(() {});
    } catch (e, st) {
      Diag.record('Навигация (старт)', e, st);
      _compassMessage('Навигация не включилась: $e');
    }
  }

  void _stopNav() {
    _navActive = false;
    _navArrived = false;
    _navOff = false;
    _navRebuilding = false;
    WakelockPlus.disable().catchError((Object e, StackTrace st) {
      Diag.record('Навигация (экран)', e, st);
    });
    _courseUp = false;
    _syncPos();
    if (mounted) setState(() {});
  }

  /// Новая точка GPS в навигации: где мы на маршруте, сошли ли с него, приехали ли.
  void _navStep(GeoPt cur, double speedMps) {
    final p = _navPath;
    if (p == null || _navRebuilding) return;
    try {
      _navMe = cur;
      final f = projectOnPath(p, cur, prevAlong: _navAlong);
      _navFix = f;
      if (f.offM <= 100) _navAlong = f.along;
      _offTracker.add(f.offM);
      _navOff = _offTracker.off;
      final z = navZoom(speedMps * 3.6, p.stageModes[f.stage]);
      if ((z - _navZoomV).abs() >= 1) _navZoomV = z;
      if (!_navArrived && hasArrived(p, cur)) {
        _navArrived = true;
        _navOff = false;
      }
    } catch (e, st) {
      Diag.record('Навигация (шаг)', e, st);
    }
  }

  /// «Перестроить»: новый маршрут от текущего места до той же цели, навигация продолжается.
  Future<void> _navRebuild() async {
    final dest = _navDest;
    final me = _navMe ?? _meGeo;
    if (dest == null || me == null || _navRebuilding) return;
    _navRebuilding = true;
    if (mounted) setState(() {});
    try {
      await _buildRoute(dest, from: LatLng(me.lat, me.lon));
      final r = _mm;
      if (r != null) {
        _navInit(r);
        _navDest = dest;
        _navRebuilding = false;
        _navStep(me, 0);
        final cam = _controller?.cameraPosition;
        await _controller?.animateCamera(CameraUpdate.newCameraPosition(
          CameraPosition(target: LatLng(me.lat, me.lon), zoom: _navZoomV, bearing: _course ?? cam?.bearing ?? 0, tilt: 0),
        ));
      } else {
        _compassMessage('Маршрут от вашего места не построился. Причина в подписи внизу и в журнале.');
      }
    } catch (e, st) {
      Diag.record('Навигация (перестроение)', e, st);
    } finally {
      _navRebuilding = false;
      if (mounted) setState(() {});
    }
  }

  IconData _navIcon(NavIcon i) => switch (i) {
        NavIcon.left => Icons.turn_left,
        NavIcon.right => Icons.turn_right,
        NavIcon.uTurn => Icons.u_turn_left,
        NavIcon.boat => Icons.directions_boat,
        NavIcon.foot => Icons.directions_walk,
        NavIcon.car => Icons.directions_car,
        NavIcon.ferry => Icons.directions_ferry,
        NavIcon.offRoad => Icons.explore,
        NavIcon.arrive => Icons.flag,
      };

  /// Верхняя плашка навигации: следующий манёвр, «Вы сошли с маршрута» или «Вы на месте».
  Widget _navBanner() {
    final p = _navPath;
    Widget box(Color c, Widget child) => Material(
          elevation: 6,
          color: c,
          borderRadius: BorderRadius.circular(14),
          child: Padding(padding: const EdgeInsets.fromLTRB(12, 10, 8, 10), child: child),
        );
    if (_navArrived) {
      return box(
        const Color(0xFF1B5E20),
        Row(children: [
          const Icon(Icons.flag, color: Colors.white, size: 34),
          const SizedBox(width: 10),
          const Expanded(child: Text('Вы на месте', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFF1B5E20)),
            onPressed: _stopNav,
            child: const Text('Закончить'),
          ),
        ]),
      );
    }
    if (_navOff) {
      return box(
        const Color(0xFFE65100),
        Row(children: [
          const Icon(Icons.wrong_location, color: Colors.white, size: 34),
          const SizedBox(width: 10),
          const Expanded(child: Text('Вы сошли с маршрута', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: const Color(0xFFE65100)),
            onPressed: _navRebuilding ? null : _navRebuild,
            child: Text(_navRebuilding ? 'Строю…' : 'Перестроить'),
          ),
        ]),
      );
    }
    final me = _navMe;
    if (p == null || me == null || _navFix == null) {
      return box(
        const Color(0xFF1B5E20),
        const Row(children: [
          SizedBox(width: 26, height: 26, child: CircularProgressIndicator(strokeWidth: 3, color: Colors.white)),
          SizedBox(width: 12),
          Expanded(child: Text('Определяю, где вы…', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600))),
        ]),
      );
    }
    final ins = nextInstruction(p, _navEvents, _navAlong, me);
    return box(
      const Color(0xFF1B5E20),
      Row(children: [
        Icon(_navIcon(ins.icon), color: Colors.white, size: 38),
        const SizedBox(width: 10),
        Expanded(child: Text(ins.text, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold))),
      ]),
    );
  }

  /// Нижняя строка навигации: сколько осталось и кнопка «Стоп».
  Widget _navBottom() {
    final p = _navPath;
    final f = _navFix;
    final text = (p == null || f == null || _navMe == null)
        ? 'Навигация включена'
        : _navArrived
            ? 'Маршрут пройден'
            : remainingTextRu(math.max(0, p.totalM - _navAlong) + (f.offM > 100 ? f.offM : 0), remainingSeconds(p, _navAlong));
    return Material(
      elevation: 6,
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(text, maxLines: 1, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFC62828), minimumSize: const Size(0, 48)),
            onPressed: _stopNav,
            icon: const Icon(Icons.stop),
            label: const Text('Стоп', style: TextStyle(fontSize: 18)),
          ),
        ]),
      ),
    );
  }

  Future<void> _onStyleLoaded() async {
    final gen = _styleGen;
    try {
      Diag.stage('карта: стиль загружен, добавляю слои');
      await _addLayers(gen);
      Diag.stage('карта: готова');
    } catch (e, st) {
      if (gen != _styleGen || isMapNotReadyError(e)) {
        // Стиль сменился, пока добавлялись слои: их добавит следующая загрузка стиля.
        _mapError('слои', e, st);
        return;
      }
      Diag.record('Карта (слои)', e, st);
      if (mounted) setState(() => _status = 'Ошибка слоёв карты: $e');
    }
  }

  Future<void> _addLayers(int gen) async {
    final c = _controller;
    final db = _db;
    if (c == null || db == null) return;
    _layersReady = false;
    // Скачанные области: самый нижний слой.
    await c.addGeoJsonSource('areas-src', MapLayersState.areas ? downloadedAreasGeoJson(_areas) : _empty);
    await c.addFillLayer('areas-src', 'areas-fill', const FillLayerProperties(fillColor: '#2E7D32', fillOpacity: 0.12));
    await c.addLineLayer('areas-src', 'areas-line', const LineLayerProperties(lineColor: '#2E7D32', lineOpacity: 0.85, lineWidth: 3));
    _salt.styleGone();
    _fish.styleGone();
    await HuntingGroundsLayer.addFeatures(c, await _huntingFeatures());
    unawaited(_refreshHuntingView());
    final obs = await IceWaterRepository(db).latest();
    await IceWaterLayer.add(c, obs);
    // Реки (переключатель «Реки» в слоях) — под маршрутом.
    _riversShownFor = null;
    final riversFc = MapLayersState.rivers ? await _riversFc() : null;
    await c.addGeoJsonSource('rivers-src', riversFc ?? _empty);
    if (riversFc != null) _riversShownFor = widget.region.code;
    await c.addLineLayer(
      'rivers-src',
      'rivers-line',
      const LineLayerProperties(
        lineColor: '#1E88E5',
        lineOpacity: 0.85,
        lineWidth: riversLineWidth,
      ),
    );
    // Другие варианты маршрута: бледные линии под выбранным.
    await c.addGeoJsonSource('route-alt-src', _altsFc());
    await c.addLineLayer(
      'route-alt-src',
      'route-alt-line',
      const LineLayerProperties(
        lineColor: '#616161',
        lineOpacity: 0.9,
        lineWidth: 4,
        // Без пунктира: с lineDasharray слой на Android не рисовался (проверено на эмуляторе).
        // Сдвиг вбок: иначе там, где варианты идут по одной дороге, пунктир скрыт под выбранным маршрутом.
        lineOffset: 5,
      ),
    );
    await c.addGeoJsonSource('route-src', _routeFc ?? _empty);
    await c.addLineLayer(
      'route-src',
      'route-line',
      LineLayerProperties(
        // Цвет по способу этапа (см. modeColorHex).
        lineColor: [
          'match',
          ['get', 'mode'],
          for (final m in TravelMode.values) ...[m.name, modeColorHex(m)],
          '#D32F2F',
        ],
        lineWidth: 5,
      ),
    );
    // Треки: показанный (оранжевый), возврат (бирюзовый), идущая запись (красный).
    await c.addGeoJsonSource('track-src', _lineFc(_shown));
    await c.addLineLayer('track-src', 'track-line', const LineLayerProperties(lineColor: '#EF6C00', lineWidth: 5, lineOpacity: 0.9));
    await c.addGeoJsonSource('back-src', _lineFc(_back));
    await c.addLineLayer('back-src', 'back-line', const LineLayerProperties(lineColor: '#00897B', lineWidth: 6, lineOpacity: 0.95));
    await c.addGeoJsonSource('rec-src', _lineFc(_rec?.live.value));
    await c.addLineLayer('rec-src', 'rec-line', const LineLayerProperties(lineColor: '#C62828', lineWidth: 5, lineOpacity: 0.95));
    await c.addGeoJsonSource('target-line-src', _empty);
    await c.addLineLayer('target-line-src', 'target-line', const LineLayerProperties(lineColor: '#6A1B9A', lineWidth: 2.5, lineOpacity: 0.9));
    await c.addGeoJsonSource('target-src', _pointFc(_target));
    await c.addCircleLayer('target-src', 'target-circle', const CircleLayerProperties(
        circleRadius: 10, circleColor: '#00000000', circleStrokeColor: '#6A1B9A', circleStrokeWidth: 4));
    await c.addGeoJsonSource('mark-src', _pointFc(_mark));
    await c.addCircleLayer(
      'mark-src',
      'mark-circle',
      const CircleLayerProperties(
        circleRadius: 9,
        circleColor: '#FF6F00',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 3,
      ),
    );
    await c.addGeoJsonSource('me-src', _pointFc(_me));
    await c.addCircleLayer(
      'me-src',
      'me-circle',
      const CircleLayerProperties(
        circleRadius: 9,
        circleColor: '#1E88E5',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 3,
      ),
    );
    await _salt.add(c, await _saltFeatures());
    await _fish.add(c, await _fishFeatures());
    await _salt.setVisible(c, MapLayersState.saltLicks);
    await _fish.setVisible(c, MapLayersState.fishing);
    // Избушки рисуются виджетами поверх карты (HutMarkersOverlay), а не слоями MapLibre.
    await _loadUserHuts();
    await _loadCrossings();
    await c.addGeoJsonSource('search-src', _pointFc(_searchPt));
    await c.addCircleLayer(
      'search-src',
      'search-circle',
      const CircleLayerProperties(
        circleRadius: 12,
        circleColor: '#00000000',
        circleStrokeColor: '#E91E63',
        circleStrokeWidth: 4,
      ),
    );
    if (gen != _styleGen) return; // стиль уже сменился: слои добавит следующая загрузка
    _layersReady = true;
    _drawTargetLine();
    if (widget.routeToFocus && widget.focusLat != null && !_routedToFocus) {
      _routedToFocus = true;
      await _buildRoute(LatLng(widget.focusLat!, widget.focusLon!));
    }
  }

  bool _routedToFocus = false;

  Future<void> _loadUserHuts() async {
    final db = _db;
    if (db == null) return;
    final list = await UserHutRepository(db).all();
    if (mounted) setState(() => _userHuts = list);
  }

  /// Переправы региона карты и регионов, чьи водные пакеты уже загружены (старт/цель маршрута).
  Future<void> _loadCrossings({Iterable<String> extraRegions = const []}) async {
    final db = _db;
    if (db == null) return;
    try {
      _crossCat ??= CrossingCatalog.parse(await rootBundle.loadString('assets/data/ice_crossings.json'));
      final packs = <String, WaterPack>{};
      for (final code in {widget.region.code, ...extraRegions}) {
        final pk = await WaterPacks.load(code);
        if (pk != null) packs[code] = pk;
      }
      final repo = CrossingMarkRepository(db.db);
      final list = await buildKnownCrossings(catalog: _crossCat!, packs: packs, latestMark: repo.latestFor);
      if (mounted) setState(() => _crossings = list);
    } catch (e, st) {
      Diag.record('Карта (переправы)', e, st);
    }
  }

  Future<void> _onCrossingTapped(KnownCrossing k) async {
    final db = _db;
    final cat = _crossCat;
    if (db == null || cat == null) return;
    final region = k.ice?.region ?? k.key.split(':')[1];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CrossingCard(
        crossingKey: k.key,
        title: k.title,
        ice: k.ice,
        authorities: cat.authoritiesIn(region),
        repo: CrossingMarkRepository(db.db),
      ),
    );
    await _loadCrossings(extraRegions: {for (final c in _crossings) c.ice?.region ?? c.key.split(':')[1]});
  }

  List<HutMarker> _hutMarkers() => [
    for (var i = 0; i < _osmHuts.length; i++)
      HutMarker(lat: _osmHuts[i].lat, lon: _osmHuts[i].lon, name: _osmHuts[i].name, mine: false, key: i),
    for (final h in _userHuts)
      if (h.id != null) HutMarker(lat: h.lat, lon: h.lon, name: h.name, mine: true, key: h.id!),
  ];

  Future<void> _onHutTapped(HutMarker m) async {
    final db = _db;
    if (db == null) return;
    if (m.mine) {
      final h = await UserHutRepository(db).byId(m.key);
      if (h != null) await _open(HutEditScreen(existing: h, lat: h.lat, lon: h.lon));
    } else if (m.key >= 0 && m.key < _osmHuts.length) {
      await _showHut(_osmHuts[m.key]);
    }
  }

  Future<void> _showHut(Hut h) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(h.name.isEmpty ? 'Избушка без названия' : h.name,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(h.kindRu, style: const TextStyle(fontSize: 17)),
              Text(
                h.nearRiver
                    ? 'У реки${h.riverDistM != null ? ' (~${h.riverDistM} м до воды)' : ''}'
                    : 'Реки рядом нет',
                style: const TextStyle(fontSize: 17),
              ),
              Text('${h.lat.toStringAsFixed(5)}, ${h.lon.toStringAsFixed(5)} · данные OSM',
                  style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 10),
              FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _buildRoute(LatLng(h.lat, h.lon));
                },
                icon: const Icon(Icons.flag, color: Color(0xFFD32F2F)),
                label: const Text('Маршрут сюда', style: TextStyle(fontSize: 17)),
              ),
              const SizedBox(height: 6),
              FilledButton.tonalIcon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _setTarget(LatLng(h.lat, h.lon), h.name.isEmpty ? 'Избушка' : h.name);
                },
                icon: const Icon(Icons.straighten, color: Color(0xFF6A1B9A)),
                label: const Text('Азимут и расстояние', style: TextStyle(fontSize: 17)),
              ),
              HutCatalogSection(hutKey: osmHutKey(h)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _search() async {
    final n = await Navigator.of(context).push<NamedPlace>(
      MaterialPageRoute(builder: (_) => SearchScreen(region: widget.region)),
    );
    if (n == null) return;
    final ll = LatLng(n.lat, n.lon);
    _searchPt = ll;
    await _setSource('search-src', _pointFc(ll));
    await _controller?.animateCamera(CameraUpdate.newLatLngZoom(ll, 12));
    _setStatus('${n.name} (${n.kindRu})');
  }

  Future<void> _setOnline(bool on) async {
    MapLayersState.online = on;
    await _setMode(MapLayersState.mode);
  }

  Future<void> _setMode(MapMode m) async {
    MapLayersState.mode = m;
    OfflineStyle st;
    var onlineFailed = '';
    if (MapLayersState.online) {
      try {
        final json = await loadOnlineStyle();
        st = OfflineStyle(json, hasBasemap: true, mode: m);
      } catch (e) {
        MapLayersState.online = false;
        onlineFailed = 'Онлайн-карта не загрузилась (нужен интернет): $e. Показана офлайн-карта.';
        Diag.note('Онлайн-карта', 'не загрузилась: $e');
        st = await loadOfflineStyle(widget.region, m);
      }
    } else {
      st = await loadOfflineStyle(widget.region, m);
    }
    if (!mounted) return;
    if (st.json == _style?.json) return; // тот же стиль: карта не перезагружается, слои на месте
    // Стиль меняется: старые источники и слои пропадут. До загрузки нового стиля точки не обновляем.
    _styleGen++;
    _layersReady = false;
    _salt.styleGone();
    _fish.styleGone();
    setState(() {
      if (!st.overviewOnly && _status.startsWith('Подробная карта региона не скачана')) _status = '';
      if (onlineFailed.isNotEmpty) _status = onlineFailed;
      _style = st;
      if (m != MapMode.scheme && st.mode == MapMode.scheme) {
        _status = 'Спутник для региона не скачан: показана схема. Скачайте «Спутник z≤12» в «Регионы и пакеты».';
      }
    });
  }

  Future<void> _downloadSatArea() async {
    final c = _controller;
    if (c == null) return;
    try {
      final b = await c.getVisibleRegion();
      _setStatus('Качаю спутник для этой области…');
      final got = await downloadSatArea(
        b.southwest.latitude, b.southwest.longitude, b.northeast.latitude, b.northeast.longitude,
        onProgress: (d, t) {
          if (d % 20 == 0 || d == t) _setStatus('Спутник для области: $d из $t');
        },
      );
      _setStatus('Спутник для области скачан ($got новых снимков). Приблизьте карту.');
      await _setMode(MapLayersState.mode);
    } catch (e) {
      _setStatus(e is StateError ? e.message : 'Не удалось скачать спутник: $e');
    }
  }

  Future<List<Map<String, Object?>>> _saltFeatures() async =>
      (await SaltLickRepository(_db!).all()).map((s) => s.toFeature()).toList();

  Future<List<Map<String, Object?>>> _fishFeatures() async {
    final all = await FishingRepository(_db!).all();
    return MapLayersState.fishingFilter
        .apply(all, DateTime.now())
        .map((s) => s.toFeature())
        .toList();
  }

  Future<void> _refreshPoints() async {
    final c = _controller;
    if (c == null || !_layersReady) return;
    try {
      await _salt.update(c, await _saltFeatures());
      await _fish.update(c, await _fishFeatures());
      await _refreshRivers();
      await _salt.setVisible(c, MapLayersState.saltLicks);
      await _fish.setVisible(c, MapLayersState.fishing);
      await _loadUserHuts();
      if (mounted) setState(() {});
    } catch (e, st) {
      _mapError('точки', e, st);
    }
  }

  void _onFeatureTapped(
    Point<double> _,
    LatLng ll,
    String id,
    String layerId,
    Annotation? _,
  ) async {
    final n = int.tryParse(id) ?? num.tryParse(id)?.toInt();
    final db = _db;
    if (n == null || db == null) return;
    if (_salt.ownsLayer(layerId)) {
      final s = await SaltLickRepository(db).byId(n);
      if (s != null) {
        await _open(SaltLickEditScreen(existing: s, lat: s.lat, lon: s.lon));
      }
    } else if (_fish.ownsLayer(layerId)) {
      final s = await FishingRepository(db).byId(n);
      if (s != null) {
        await _open(FishingEditScreen(existing: s, lat: s.lat, lon: s.lon));
      }
    }
  }

  Future<void> _open(Widget screen) async {
    if (!mounted) return;
    final changed = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (changed == true) await _refreshPoints();
  }

  Future<void> _zoom(bool zoomIn) async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.animateCamera(
        zoomIn ? CameraUpdate.zoomIn() : CameraUpdate.zoomOut(),
        duration: const Duration(milliseconds: 250),
      );
    } catch (e, st) {
      Diag.record('Карта (масштаб)', e, st);
    }
  }

  void _onPointerSignal(PointerSignalEvent e) {
    if (e is PointerScrollEvent) {
      // Колесо мыши: вверх (dy < 0) = приблизить.
      if (e.scrollDelta.dy.abs() < 0.5) return;
      _zoom(e.scrollDelta.dy < 0);
    }
  }

  LatLng _center() {
    final pos = _controller?.cameraPosition?.target;
    return pos ?? LatLng(widget.region.centerLat, widget.region.centerLon);
  }

  /// Меню «что поставить в этой точке»: долгое нажатие на карту или кнопка «Точка» (центр карты).
  /// Компактное: одна строка кнопок внизу, закрывается тапом мимо или свайпом вниз.
  Future<void> _pointMenu(LatLng p, {required bool withRoute}) async {
    Widget btn(
      BuildContext ctx,
      IconData icon,
      Color color,
      String text,
      String value,
    ) => Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: FilledButton.tonalIcon(
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          onPressed: () => Navigator.pop(ctx, value),
          icon: Icon(icon, color: color, size: 26),
          label: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              style: const TextStyle(fontSize: 15),
              textAlign: TextAlign.center,
              softWrap: text.contains(' '),
            ),
          ),
        ),
      ),
    );
    final choice = await showModalBottomSheet<String>(
      context: context,
      isDismissible: true,
      enableDrag: true,
      barrierColor: const Color(0x22000000),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}',
                style: Theme.of(ctx).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  btn(
                    ctx,
                    Icons.place,
                    const Color(0xFF8D6E63),
                    'Солонец',
                    'salt',
                  ),
                  btn(
                    ctx,
                    Icons.set_meal,
                    const Color(0xFF1565C0),
                    'Рыбалка',
                    'fish',
                  ),
                  btn(ctx, Icons.cabin, const Color(0xFFE65100), 'Избушка', 'hut'),
                  IconButton(
                    tooltip: 'Закрыть',
                    iconSize: 30,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              if (withRoute) ...[
                const SizedBox(height: 6),
                Row(
                  children: [
                    btn(ctx, Icons.flag, const Color(0xFFD32F2F), 'Маршрут сюда', 'to'),
                    btn(ctx, Icons.trip_origin, const Color(0xFF2E7D32), 'Маршрут отсюда', 'from'),
                    const SizedBox(width: 48),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    btn(ctx, Icons.straighten, const Color(0xFF6A1B9A), 'Азимут и расстояние', 'az'),
                    const Expanded(child: SizedBox()),
                    const SizedBox(width: 48),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
    switch (choice) {
      case 'salt':
        await _open(SaltLickEditScreen(lat: p.latitude, lon: p.longitude));
      case 'fish':
        await _open(FishingEditScreen(lat: p.latitude, lon: p.longitude));
      case 'hut':
        await _open(HutEditScreen(lat: p.latitude, lon: p.longitude));
      case 'az':
        await _setTarget(p, 'Точка');
      case 'to':
        await _buildRoute(p);
      case 'from':
        _routeFrom = p;
        _setStatus('Начало маршрута задано. Теперь выберите «Маршрут сюда» в нужной точке.');
    }
  }

  /// Границы охотугодий из пакетов регионов (assets/hunting) плюс угодья из базы
  /// (добавленные пользователем или импортированные).
  Future<List<Map<String, dynamic>>> _huntingFeatures({LatLngBounds? view}) async {
    final out = <Map<String, dynamic>>[];
    try {
      final boxes = regionBoxes();
      final store = HuntingPackStore.instance;
      final List<HuntingFeature> feats;
      if (view == null) {
        feats = await store.region(widget.region.code);
      } else {
        feats = await store.forView(
          view.southwest.longitude,
          view.southwest.latitude,
          view.northeast.longitude,
          view.northeast.latitude,
          boxes: boxes,
          currentRegion: widget.region.code,
        );
      }
      out.addAll([for (final f in feats) f.toFeature()]);
    } catch (e, st) {
      Diag.record('Карта (охотугодья)', e, st);
    }
    final db = _db;
    if (db != null) {
      try {
        final local = await HuntingGroundRepository(db).byRegion(widget.region.code);
        out.addAll([for (final g in local) g.toFeature()]);
      } catch (_) {}
    }
    return out;
  }

  bool _huntingRefreshing = false;

  /// После остановки карты дорисовывает угодья соседних регионов, попавших на экран.
  Future<void> _refreshHuntingView() async {
    final c = _controller;
    if (c == null || !_layersReady || _huntingRefreshing) return;
    _huntingRefreshing = true;
    try {
      final view = await c.getVisibleRegion();
      final feats = await _huntingFeatures(view: view);
      if (_layersReady) await HuntingGroundsLayer.updateFeatures(c, feats);
    } catch (_) {
    } finally {
      _huntingRefreshing = false;
    }
  }

  bool _huntingCardOpen = false;

  /// Короткое нажатие на карту открывает карточку: чьё охотугодье и контакты региона.
  Future<void> _onMapClick(Point<double> _, LatLng point) async {
    if (_pointerMoved || _huntingCardOpen || !mounted) return;
    _huntingCardOpen = true;
    try {
      await HuntingPointCard.show(context, point, widget.region.code);
    } catch (e, st) {
      Diag.record('Карта (карточка охотугодья)', e, st);
    } finally {
      _huntingCardOpen = false;
    }
  }

  Future<void> _onLongClick(Point<double> _, LatLng point) async {
    if (_pointerMoved) return; // это было перетаскивание, а не долгое нажатие
    unawaited(_setTarget(point, 'Точка'));
    await _pointMenu(point, withRoute: true);
  }

  Future<void> _layersMenu() async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                child: SegmentedButton<MapMode>(
                  segments: [
                    for (final m in MapMode.values)
                      ButtonSegment(value: m, label: Text(m.titleRu, style: const TextStyle(fontSize: 16))),
                  ],
                  selected: {MapLayersState.mode},
                  onSelectionChanged: (v) {
                    Navigator.pop(ctx);
                    MapLayersState.online = false; // выбор офлайн-вида выключает онлайн-карту
                    _setMode(v.first);
                  },
                ),
              ),
              SwitchListTile(
                secondary: const Icon(Icons.public),
                title: const Text('Онлайн-карта', style: TextStyle(fontSize: 18)),
                subtitle: const Text('Карта из интернета (OpenFreeMap). Выкл.: офлайн-карты, как раньше'),
                value: MapLayersState.online,
                onChanged: (v) {
                  Navigator.pop(ctx);
                  _setOnline(v);
                },
              ),
              if (MapLayersState.mode != MapMode.scheme && !MapLayersState.online)
                ListTile(
                  leading: const Icon(Icons.satellite_alt),
                  title: const Text('Скачать спутник для этой области', style: TextStyle(fontSize: 17)),
                  subtitle: const Text('Подробнее (z13–14), нужен интернет'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _downloadSatArea();
                  },
                ),
              SwitchListTile(
                title: const Text('Избушки', style: TextStyle(fontSize: 18)),
                value: MapLayersState.huts,
                onChanged: (v) {
                  setLocal(() => MapLayersState.huts = v);
                  if (mounted) setState(() {});
                },
              ),
              SwitchListTile(
                title: const Text('Реки', style: TextStyle(fontSize: 18)),
                subtitle: const Text('Из пакета «Реки и паромы», крупные толще'),
                value: MapLayersState.rivers,
                onChanged: (v) => setLocal(() => MapLayersState.rivers = v),
              ),
              SwitchListTile(
                title: const Text('Скачанные области', style: TextStyle(fontSize: 18)),
                subtitle: const Text('Зелёная рамка: где скачаны карта, дороги или спутник (рамка примерная)'),
                value: MapLayersState.areas,
                onChanged: (v) {
                  setLocal(() => MapLayersState.areas = v);
                  _loadAreas();
                },
              ),
              SwitchListTile(
                title: const Text('Солонцы', style: TextStyle(fontSize: 18)),
                value: MapLayersState.saltLicks,
                onChanged: (v) => setLocal(() => MapLayersState.saltLicks = v),
              ),
              SwitchListTile(
                title: const Text(
                  'Места рыбалки',
                  style: TextStyle(fontSize: 18),
                ),
                value: MapLayersState.fishing,
                onChanged: (v) => setLocal(() => MapLayersState.fishing = v),
              ),
              ListTile(
                leading: const Icon(Icons.filter_alt),
                title: const Text(
                  'Фильтр рыбалки (сезон, рыба)',
                  style: TextStyle(fontSize: 18),
                ),
                subtitle: Text(
                  MapLayersState.fishingFilter.onlyCurrentSeason
                      ? 'Только текущий сезон'
                      : 'Все сезоны',
                ),
                onTap: () async {
                  final f = await showFishingFilter(
                    ctx,
                    MapLayersState.fishingFilter,
                  );
                  if (f != null) {
                    setLocal(() => MapLayersState.fishingFilter = f);
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
    await _refreshPoints();
  }

  /// Только для debug-сборки: загрузить ДЕМО-полигон, чтобы увидеть слой.
  Future<void> _importDemo() async {
    final db = _db;
    final c = _controller;
    if (db == null || c == null) return;
    final fc = jsonDecode(
      await rootBundle.loadString('assets/data/hunting_grounds_demo.geojson'),
    ) as Map<String, dynamic>;
    final repo = HuntingGroundRepository(db);
    await repo.importFeatureCollection(widget.region.code, fc);
    if (!_layersReady) return;
    try {
      await HuntingGroundsLayer.updateFeatures(c, await _huntingFeatures());
    } catch (e, st) {
      _mapError('охотугодья', e, st);
    }
  }

  /// Мультимодальный маршрут (v0.3.0) в точку [dest]. Старт: [from], иначе точка «отсюда», иначе GPS.
  /// Этапы подбираются сами: машина (с паромами) → лодка по реке с течением → пешком → без дороги.
  /// Дороги: общий пакет «Дороги, 5 регионов», если скачан, иначе пакет региона. Реки: «Реки и паромы» региона цели.
  /// Не получилось ничего: прямая линия с расстоянием и азимутом и настоящая причина в подписи.
  Future<void> _buildRoute(LatLng dest, {LatLng? from}) async {
    final c = _controller;
    if (c == null) return;
    final start = from ?? _routeFrom ?? await _locate();
    if (start == null) return;
    _routeFrom = null;
    final straight = straightLineText(start.latitude, start.longitude, dest.latitude, dest.longitude);
    // Онлайн-варианты (машина, пешком, велосипед) считаются параллельно с офлайн-маршрутом.
    final routeGen = ++_routeGen;
    final onlineFuture = _online.routes(start.latitude, start.longitude, dest.latitude, dest.longitude);
    String ll(LatLng q) => '${q.latitude.toStringAsFixed(5)},${q.longitude.toStringAsFixed(5)}';

    File? tar;
    var combined = false;
    final all = await valhallaAllTilesFile();
    final regional = await valhallaTilesFile(widget.region);
    if (await regional.exists()) {
      tar = regional;
    } else if (widget.region.hasGuides && await all.exists()) {
      // Общий пакет «Дороги, 5 регионов» покрывает только исходные регионы Сибири.
      tar = all;
      combined = true;
    } else {
      final t = await valhallaTilesFile(widget.region);
      if (await t.exists()) tar = t;
    }
    bool inPack(LatLng q) =>
        combined ? inAnyRegion(q.latitude, q.longitude) : widget.region.containsPoint(q.latitude, q.longitude);

    RouteFailure why;
    // Если машина упёрлась в закрытую переправу без объезда — сказать об этом прямо.
    var closedMsg = '';
    String? closedWhy;
    if (tar == null) {
      why = RouteFailure.noPack;
      Diag.note('Маршрут', 'не построен: нет пакета маршрутов (${ll(start)} -> ${ll(dest)})');
    } else {
      var duringInit = true;
      try {
        if (_valhalla.tilesPath != tar.path) await _valhalla.init(tar.path);
        duringInit = false;
        _setStatus('Подбираю маршрут…');
        final river = await _riverFor(dest);
        // Переправы старта и цели: закрытые не используются, у паромов в этапах пишется состояние.
        await _loadCrossings(extraRegions: [
          for (final r in kRegions)
            if (r.containsPoint(start.latitude, start.longitude) || r.containsPoint(dest.latitude, dest.longitude)) r.code,
        ]);
        final guard = CrossingGuard(ValhallaRoadRouter(_valhalla), _crossings);
        final sw = Stopwatch()..start();
        _settlements ??= await _loadSettlements();
        final res = await MultimodalPlanner(road: guard, river: river, settlements: _settlements!)
            .plan(LatLon(start.latitude, start.longitude), LatLon(dest.latitude, dest.longitude));
        final ms = sw.elapsedMilliseconds;
        for (final f in res.failures) {
          Diag.note('Маршрут', f);
          final cr = closedCrossingReason(f);
          if (cr != null && closedMsg.isEmpty) closedMsg = '\n$cr.';
        }
        if (res.straightOnly && res.failures.isNotEmpty) throw Exception(res.failures.first);
        final route = res.best.route;
        _cardOpen = false;
        _alts = res.alternatives;
        final offlineCount = _alts.length;
        Diag.note(
          'Маршрут',
          'построен по ${p.basename(tar.path)}, реки: ${river == null ? 'нет пакета' : 'есть'}, $ms мс: '
              '${res.best.kind}; ${route.summaryLinesRu().join('; ')} (${ll(start)} -> ${ll(dest)}); '
              'объезд закрытых переправ: ${guard.avoided}; варианты: ${res.candidates.map((x) => '${x.kind} ${durationRu(x.route.totalDurationS)}${x.putIn == null ? '' : ' (спуск: ${x.putIn})'}${x.detour ? ' КРЮК' : ''}').join(', ')}; '
              'в списке: ${_alts.map((a) => a.label).join(' | ')}',
        );
        final noRiver = river == null ? '\nЛодка не учитывалась: скачайте «Реки и паромы (лодка)» региона.' : '';
        _routeExtra = '$straight$noRiver$closedMsg';
        await _showAlt(res.bestIndex);
        unawaited(_addOnlineAlts(routeGen, onlineFuture, offlineCount));
        return;
      } catch (e, st) {
        why = classifyRouteError('$e', duringInit: duringInit, fromInPack: inPack(start), toInPack: inPack(dest));
        closedWhy = closedCrossingReason('$e');
        final msg = 'не построен (${why.textRu}); пакет ${p.basename(tar.path)}; '
            '${ll(start)} -> ${ll(dest)}; ошибка движка: $e';
        if (why == RouteFailure.engineFailed || why == RouteFailure.other) {
          Diag.record('Маршрут', 'Маршрут $msg', st);
        } else {
          Diag.note('Маршрут', msg);
        }
      }
    }
    _mm = null;
    _alts = const [];
    final online = await onlineFuture;
    if (routeGen != _routeGen || !mounted) return;
    if (online.isNotEmpty) {
      // Офлайн-маршрут не построен: показываем онлайн-варианты.
      _alts = [for (final o in online) o.toAlternative()];
      _routeExtra = '$straight\nОфлайн-маршрут не построен. Показаны онлайн-варианты (нужен интернет).';
      Diag.note('Маршрут онлайн', 'офлайн не построен, онлайн-вариантов: ${online.length}: ${online.map((o) => o.label).join(' | ')}');
      await _showAlt(0);
      return;
    }
    await _setSource('route-alt-src', _empty);
    _routeFc = {
      'type': 'FeatureCollection',
      'features': [
        {
          'type': 'Feature',
          'properties': <String, Object?>{'mode': 'offRoad'},
          'geometry': {
            'type': 'LineString',
            'coordinates': [
              [start.longitude, start.latitude],
              [dest.longitude, dest.latitude],
            ],
          },
        },
      ],
    };
    await _setSource('route-src', _routeFc!);
    await _fitRoute([start, dest]);
    final hint = switch (why) {
      RouteFailure.noPack =>
        '\nСкачайте «Маршруты (пешком)» региона (кнопка ⬇ вверху).',
      RouteFailure.outsidePack when !combined =>
        '',
      _ => '',
    };
    if (mounted) setState(() {}); // показать кнопку «Убрать маршрут»
    final reason = closedWhy ?? (closedMsg.isNotEmpty ? closedMsg.substring(1).replaceFirst(RegExp(r'\.$'), '') : null);
    // Закрытая переправа — настоящая причина; «нет дорог и троп рядом» здесь было бы неверно.
    _setStatus(reason != null
        ? '$straight\n(маршрут по дорогам не построен: $reason)\nПроверьте переправу: «Переправы» или значок на карте.'
        : '$straight\n(маршрут по дорогам не построен: ${why.textRu})$hint');
  }

  /// Значок способа: машина, паром, лодка, пешком, без дороги (компас).
  static IconData _modeIcon(TravelMode m) => switch (m) {
    TravelMode.car => Icons.directions_car,
    TravelMode.ferry => Icons.directions_ferry,
    TravelMode.boat => Icons.directions_boat,
    TravelMode.foot => Icons.directions_walk,
    TravelMode.offRoad => Icons.explore,
    TravelMode.bike => Icons.directions_bike,
  };

  static Color _modeColor(TravelMode m) => Color(int.parse('FF${modeColorHex(m).substring(1)}', radix: 16));

  /// Карточка маршрута из этапов. Свёрнута: одна строка (значки способов, итог, ▲, ✕).
  /// Развёрнута: по строке на этап и пояснения. Нажатие на строку сворачивает/разворачивает.
  Widget _routeCard(MultimodalRoute r) {
    final seq = <TravelMode>[];
    for (final st in r.stages) {
      if (seq.isEmpty || seq.last != st.mode) seq.add(st.mode);
    }
    final header = InkWell(
      onTap: () => setState(() => _cardOpen = !_cardOpen),
      child: Row(
        children: [
          for (final m in seq) Icon(_modeIcon(m), size: 22, color: _modeColor(m)),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              r.summaryLinesRu().last,
              style: const TextStyle(fontWeight: FontWeight.bold),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Icon(_cardOpen ? Icons.expand_more : Icons.expand_less),
          IconButton(
            tooltip: 'Убрать маршрут',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close),
            onPressed: _clearRoute,
          ),
        ],
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        if (_alts.length > 1)
          for (var i = 0; i < _alts.length; i++) _altRow(i),
        if (!_navActive)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56), backgroundColor: const Color(0xFF2E7D32)),
                onPressed: _startNav,
                icon: const Icon(Icons.navigation, size: 28),
                label: const Text('Поехали', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              ),
            ),
          ),
        if (_cardOpen) ...[
          for (final st in r.stages)
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                children: [
                  Icon(_modeIcon(st.mode), size: 20, color: _modeColor(st.mode)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(st.summaryRu()),
                        if (st.mode == TravelMode.ferry && st.note != null)
                          Text(st.note!, style: TextStyle(fontSize: 12, color: st.note!.contains('закрыта') ? const Color(0xFFC62828) : const Color(0xFF424242))),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          if (_status.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_status)),
        ],
      ],
    );
  }

  /// Строка варианта: подпись, итог (время, км) и км по этапам; нажатие — показать этот вариант на карте.
  Widget _altRow(int i) {
    final a = _alts[i];
    final r = a.route;
    final sel = i == _altSel;
    // Подряд идущие этапы одного способа складываем.
    final parts = <(TravelMode, double)>[];
    for (final st in r.stages) {
      if (parts.isNotEmpty && parts.last.$1 == st.mode) {
        parts[parts.length - 1] = (st.mode, parts.last.$2 + st.distanceM);
      } else {
        parts.add((st.mode, st.distanceM));
      }
    }
    return Material(
      color: sel ? const Color(0xFFE3F2FD) : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: sel ? null : () => _showAlt(i),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(sel ? Icons.radio_button_checked : Icons.radio_button_off, size: 18, color: const Color(0xFF1565C0)),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      a.label,
                      style: TextStyle(fontWeight: sel ? FontWeight.bold : FontWeight.w600, fontSize: 15),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  Text(
                    '${durationRu(r.totalDurationS)}, ${distanceRu(r.totalDistanceM)}',
                    style: const TextStyle(fontSize: 14),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(left: 24),
                child: Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final (mode, d) in parts)
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(_modeIcon(mode), size: 16, color: _modeColor(mode)),
                          const SizedBox(width: 2),
                          Text(distanceRu(d), style: const TextStyle(fontSize: 13)),
                        ],
                      ),
                    if (a.candidate.putIn != null)
                      Text('спуск: ${a.candidate.putIn}', style: const TextStyle(fontSize: 12, color: Color(0xFF424242))),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Добавить онлайн-варианты к уже показанным офлайн-вариантам, когда они придут.
  /// Выбранным остаётся офлайн-вариант; онлайн-варианты появляются строками в карточке.
  Future<void> _addOnlineAlts(int gen, Future<List<OnlineRoute>> f, int offlineCount) async {
    List<OnlineRoute> online;
    try {
      online = await f;
    } catch (e) {
      online = const [];
    }
    if (gen != _routeGen || !mounted || _mm == null) return;
    if (online.isEmpty) {
      Diag.note('Маршрут онлайн', 'онлайн-вариантов нет${_online.lastError == null ? '' : ': ${_online.lastError}'}');
      return;
    }
    if (_alts.length != offlineCount) return; // маршрут уже сменился
    _alts = [..._alts, for (final o in online) o.toAlternative()];
    Diag.note('Маршрут онлайн', 'добавлено онлайн-вариантов: ${online.length}: ${online.map((o) => o.label).join(' | ')}');
    await _setSource('route-alt-src', _altsFc());
    if (mounted) setState(() {});
  }

  /// Показать вариант [i]: он рисуется цветами этапов, остальные — бледными линиями.
  Future<void> _showAlt(int i) async {
    if (i < 0 || i >= _alts.length) return;
    _altSel = i;
    final route = _alts[i].route;
    _mm = route;
    _routeFc = route.toGeoJson();
    // ignore: avoid_print
    await _setSource('route-alt-src', _altsFc());
    await _setSource('route-src', _routeFc!);
    final notes = [
      for (final st in route.stages)
        if (st.note != null && (st.mode == TravelMode.boat || (st.mode == TravelMode.car && st.note!.contains('крюк')))) st.note!,
    ];
    _setStatus('${notes.isEmpty ? '' : '${notes.join('\n')}\n'}$_routeExtra');
    if (mounted) setState(() {});
    // Охват считаем после перестроения карточки (её высота зависит от варианта).
    // Вписываем выбранный вариант и бледные: все линии должны быть видны.
    await _fitRoute([
      for (final a in _alts)
        for (final st in a.route.stages)
          for (final pt in st.geometry) LatLng(pt[1], pt[0]),
    ]);
  }

  /// Невыбранные варианты одной коллекцией линий.
  Map<String, dynamic> _altsFc() => {
    'type': 'FeatureCollection',
    'features': [
      for (var i = 0; i < _alts.length; i++)
        if (i != _altSel)
          for (final st in _alts[i].route.stages)
            if (st.geometry.length >= 2)
              {
                'type': 'Feature',
                'properties': <String, Object?>{'alt': i},
                'geometry': {'type': 'LineString', 'coordinates': st.geometry},
              },
    ],
  };

  Future<List<RiverSettlement>> _loadSettlements() async {
    try {
      final j = jsonDecode(await rootBundle.loadString('assets/data/river_settlements.json')) as Map<String, Object?>;
      return RiverSettlement.parseAll(j);
    } catch (e, st) {
      Diag.record('Маршрут (посёлки у рек)', e, st);
      return const [];
    }
  }

  static final Map<String, Map<String, dynamic>> _riversCache = {};

  /// Реки региона карты из пакета «Реки и паромы»; null, если пакет не скачан.
  Future<Map<String, dynamic>?> _riversFc() async {
    final code = widget.region.code;
    final hit = _riversCache[code];
    if (hit != null) return hit;
    final pack = await WaterPacks.load(code);
    if (pack == null) return null;
    final fc = riversGeoJson(RiverRouter(pack));
    _riversCache[code] = fc;
    return fc;
  }

  /// После переключателя «Реки»: залить или очистить источник (если слои уже есть).
  Future<void> _refreshRivers() async {
    final want = MapLayersState.rivers ? widget.region.code : null;
    if (want == _riversShownFor) return;
    if (want == null) {
      await _setSource('rivers-src', _empty);
      _riversShownFor = null;
      return;
    }
    final fc = await _riversFc();
    if (fc == null) {
      _setStatus('Реки не показаны: скачайте «Реки и паромы (лодка)» региона «${widget.region.nameRu}».');
      return;
    }
    await _setSource('rivers-src', fc);
    _riversShownFor = want;
  }

  /// Речной граф региона, где лежит цель (пакет «Реки и паромы»). null, если пакет не скачан.
  Future<RiverRouter?> _riverFor(LatLng dest) async {
    final regs = [
      if (widget.region.containsPoint(dest.latitude, dest.longitude)) widget.region,
      for (final r in kRegions)
        if (r.code != widget.region.code && r.containsPoint(dest.latitude, dest.longitude)) r,
    ];
    for (final r in regs) {
      if (_riverRegion == r.code && _river != null) return _river;
      final pack = await WaterPacks.load(r.code);
      if (pack != null) {
        _river = RiverRouter(pack);
        _riverRegion = r.code;
        return _river;
      }
    }
    return null;
  }

  Future<void> _switchRegion(Region r) async {
    if (r.code == widget.region.code) return;
    try {
      final db = await AppDatabase.open();
      await RegionPrefs.saveSelected(db.db, r);
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => MapScreen(region: r)),
    );
  }

  Future<void> _pickRegionFromMap() async {
    final chosen = await Navigator.of(context).push<Region>(
      MaterialPageRoute<Region>(
        builder: (_) => RegionPickerScreen(current: widget.region),
      ),
    );
    if (chosen != null) await _switchRegion(chosen);
  }

  @override
  void dispose() {
    _controller?.onFeatureTapped.remove(_onFeatureTapped);
    _controller?.removeListener(_onCameraChanged);
    _compassSub?.cancel();
    _noSignalTimer?.cancel();
    _posSub?.cancel();
    if (_navActive) WakelockPlus.disable().catchError((Object e, StackTrace st) {});
    _rec?.live.removeListener(_onRecLive);
    _rec?.snapshot.removeListener(_onRecSnap);
    _bearing.dispose();
    _valhalla.close().catchError((_) {});
    _online.close();
    super.dispose();
  }

  Widget _sideButton(IconData icon, String label, VoidCallback onTap) => FilledButton.tonalIcon(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          elevation: 3,
        ),
        onPressed: onTap,
        icon: Icon(icon, size: 24),
        label: Text(label, style: const TextStyle(fontSize: 16)),
      );

  @override
  Widget build(BuildContext context) {
    final style = _style;
    final focus = widget.focusLat != null && widget.focusLon != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.region.nameRu, style: const TextStyle(fontSize: 16)),
        actions: [
          if (kDebugMode)
            TextButton(onPressed: _importDemo, child: const Text('Демо')),
          IconButton(
            tooltip: 'Поиск',
            icon: const Icon(Icons.search),
            onPressed: _search,
          ),
          IconButton(
            tooltip: 'Регионы и пакеты',
            icon: const Icon(Icons.download_for_offline),
            onPressed: _openPacks,
          ),
          IconButton(
            tooltip: 'Выбрать регион',
            icon: const Icon(Icons.public),
            onPressed: _pickRegionFromMap,
          ),
          IconButton(
            tooltip: 'Слои',
            icon: const Icon(Icons.layers),
            onPressed: _layersMenu,
          ),
        ],
      ),
      floatingActionButton: style == null || _navActive
          ? null
          : FloatingActionButton.extended(
              heroTag: 'add-point',
              tooltip: 'Поставить точку в центре карты (под перекрестием)',
              onPressed: () => _pointMenu(_center(), withRoute: true),
              icon: const Icon(Icons.add_location_alt, size: 28),
              label: const Text('Точка', style: TextStyle(fontSize: 18)),
            ),
      body: style == null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 16),
                  Text(
                    _status.isEmpty
                        ? 'Готовлю офлайн-карту…\n(первый раз дольше: файл копируется)'
                        : _status,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            )
          : Stack(
              children: [
                Positioned.fill(
                  child: Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerSignal: _onPointerSignal,
                    onPointerDown: (e) {
                      _downPos = e.position;
                      _pointerMoved = false;
                    },
                    onPointerMove: (e) {
                      final d = _downPos;
                      if (d != null && (e.position - d).distance > 12) {
                        _pointerMoved = true;
                      }
                    },
                    onPointerPanZoomStart: (_) => _pointerMoved = true,
                    child: MapLibreMap(
                      key: _mapKey,
                      styleString: style.json,
                      initialCameraPosition: CameraPosition(
                        target: focus
                            ? LatLng(widget.focusLat!, widget.focusLon!)
                            : LatLng(
                                widget.region.centerLat,
                                widget.region.centerLon,
                              ),
                        zoom: focus ? 13 : widget.region.zoom,
                      ),
                      minMaxZoomPreference: const MinMaxZoomPreference(3, 17),
                      // Без этого cameraPosition всегда null и «Точка» ставилась в центр региона.
                      trackCameraPosition: true,
                      onMapCreated: _onMapCreated,
                      onStyleLoadedCallback: _onStyleLoaded,
                      onMapLongClick: _onLongClick,
                      onMapClick: _onMapClick,
                      onCameraIdle: () => unawaited(_refreshHuntingView()),
                    ),
                  ),
                ),
                // Избушки: значки-виджеты (PNG), нажатие открывает карточку.
                Positioned.fill(
                  child: HutMarkersOverlay(
                    controller: _controller,
                    initialTarget: focus
                        ? LatLng(widget.focusLat!, widget.focusLon!)
                        : LatLng(widget.region.centerLat, widget.region.centerLon),
                    initialZoom: focus ? 13 : widget.region.zoom,
                    markers: _hutMarkers(),
                    onTap: _onHutTapped,
                    visible: MapLayersState.huts,
                  ),
                ),
                // Переправы: значки с цветом состояния, нажатие открывает карточку переправы.
                Positioned.fill(
                  child: CrossingMarkersOverlay(
                    controller: _controller,
                    initialTarget: focus
                        ? LatLng(widget.focusLat!, widget.focusLon!)
                        : LatLng(widget.region.centerLat, widget.region.centerLon),
                    initialZoom: focus ? 13 : widget.region.zoom,
                    crossings: _crossings,
                    onTap: _onCrossingTapped,
                  ),
                ),
                // Кнопки масштаба в правом верхнем углу карты.
                Positioned(
                  top: 12 + (_navActive ? 80.0 : 0),
                  right: 12,
                  child: Material(
                    elevation: 4,
                    borderRadius: BorderRadius.circular(12),
                    color: Theme.of(context).colorScheme.surface,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: 'Приблизить',
                          iconSize: 36,
                          padding: const EdgeInsets.all(12),
                          icon: const Icon(Icons.add),
                          onPressed: () => _zoom(true),
                        ),
                        const SizedBox(width: 48, child: Divider(height: 1)),
                        IconButton(
                          tooltip: 'Отдалить',
                          iconSize: 36,
                          padding: const EdgeInsets.all(12),
                          icon: const Icon(Icons.remove),
                          onPressed: () => _zoom(false),
                        ),
                      ],
                    ),
                  ),
                ),
                // Где я / Метка / Вернуться — слева сверху.
                Positioned(
                  top: 12 + (_navActive ? 80.0 : 0),
                  left: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sideButton(Icons.my_location, 'Где я', _whereAmI),
                      const SizedBox(height: 8),
                      _sideButton(Icons.push_pin, 'Метка', _setMark),
                      const SizedBox(height: 8),
                      _sideButton(Icons.u_turn_left, 'Вернуться', _returnToMark),
                      const SizedBox(height: 8),
                      _sideButton(
                        (_rec?.snapshot.value.state ?? RecState.idle) == RecState.idle ? Icons.timeline : Icons.fiber_manual_record,
                        (_rec?.snapshot.value.state ?? RecState.idle) == RecState.idle ? 'Трек' : 'Запись',
                        _trackMenu,
                      ),
                      // Для маршрута из этапов кнопка ✕ в карточке; здесь только для прямой линии.
                      if (_routeFc != null && _mm == null) ...[
                        const SizedBox(height: 8),
                        _sideButton(Icons.close, 'Убрать маршрут', _clearRoute),
                      ],
                    ],
                  ),
                ),
                // Роза ветров (нажатие: север вверх) и под ней кнопка компаса (слежение за телефоном).
                // Колонка справа под кнопками масштаба; выше карточки маршрута.
                Positioned(
                  top: 12 + 121 + 10 + (_navActive ? 80.0 : 0),
                  right: 12 + 0,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      WindRoseButton(bearing: _bearing, onTap: _resetNorth),
                      const SizedBox(height: 8),
                      Material(
                        elevation: 4,
                        shape: const CircleBorder(),
                        color: (_following || _courseUp) ? const Color(0xFF2E7D32) : Theme.of(context).colorScheme.surface,
                        child: Tooltip(
                          message: (_following || _courseUp)
                              ? 'Выключить компас. Удерживайте: выбор режима'
                              : 'Компас: нажмите, карта повернётся за телефоном. Удерживайте: выбор режима',
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: _toggleCompass,
                            onLongPress: _compassMenu,
                            child: Padding(
                              padding: const EdgeInsets.all(10),
                              child: Icon(
                                _courseUp ? Icons.navigation : (_following ? Icons.explore : Icons.explore_outlined),
                                size: 30,
                                color: (_following || _courseUp) ? Colors.white : const Color(0xFF37474F),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (!_following && !_courseUp)
                        const Padding(
                          padding: EdgeInsets.only(top: 2),
                          child: Text('режимы', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white, shadows: [Shadow(blurRadius: 3, color: Colors.black)])),
                        ),
                      if (_courseUp)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: DecoratedBox(
                            decoration: BoxDecoration(color: const Color(0xDDFFFFFF), borderRadius: BorderRadius.circular(6)),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              child: Text(
                                _course == null ? 'по ходу' : headingLabelRu(_course!),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                      if (_following)
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: const Color(0xDDFFFFFF),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                              child: Text(
                                _heading == null ? 'ищу…' : headingLabelRu(_heading!),
                                style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_navActive) ...[
                  Positioned(top: 8, left: 8, right: 8, child: _navBanner()),
                  Positioned(left: 8, right: 8, bottom: 12, child: _navBottom()),
                ],
                // Подсказка: чужих избушек нет, пока не скачан пакет «Подписи и данные».
                if (MapLayersState.huts && _hutDataMissing)
                  Positioned(
                    top: 12,
                    left: 150,
                    right: 84,
                    child: Center(
                      child: Material(
                        elevation: 3,
                        borderRadius: BorderRadius.circular(10),
                        color: const Color(0xFFFFF3E0),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: _openPacks,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            child: Text(
                              'Чужие избушки появятся после скачивания «Подписи и данные» (нажмите)',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: Color(0xFF5D4037)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                // Перекрестие: куда встанет точка по кнопке «Точка».
                const IgnorePointer(
                  child: Center(
                    child: Icon(Icons.add, size: 28, color: Color(0xAA000000)),
                  ),
                ),
                if (style.mode != MapMode.scheme)
                  const Positioned(
                    left: 40,
                    bottom: 2,
                    child: IgnorePointer(
                      child: Text(
                        '© EOxCloudless 2016 (Copernicus Sentinel), CC BY 4.0',
                        style: TextStyle(fontSize: 10, color: Colors.white,
                            shadows: [Shadow(blurRadius: 2, color: Colors.black)]),
                      ),
                    ),
                  ),
                if (_status.isNotEmpty || (_mm != null && !_navActive) || _infoChips().isNotEmpty)
                  Positioned(
                    // Над кнопкой «Точка», чтобы не перекрывать её. Сверху плашки (запись трека, возврат по треку,
                    // азимут до точки), ниже карточка маршрута или сообщение.
                    left: 8,
                    right: 8,
                    bottom: 84,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ..._infoChips(),
                        if (_status.isNotEmpty || (_mm != null && !_navActive))
                          SizedBox(
                            width: double.infinity,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Card(
                                key: _cardKey,
                                margin: EdgeInsets.zero,
                                child: Padding(
                                  padding: const EdgeInsets.all(8),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      if (_mm != null && !_navActive) _routeCard(_mm!) else Text(_status),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
    );
  }
}
