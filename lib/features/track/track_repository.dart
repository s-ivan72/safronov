import 'package:sqflite/sqflite.dart';

import '../../core/db/app_database.dart';
import '../../core/geo/track_math.dart';

/// Миграция -> 13 (v0.3.0): к таблицам tracks / track_points из схемы v1 добавляем поля статистики.
/// Повторяема: столбцы добавляются только если их ещё нет.
Future<void> migrateTracksToV13(DatabaseExecutor db) async {
  Future<void> addCol(String table, String col, String ddl) async {
    final cols = (await db.rawQuery('PRAGMA table_info($table)')).map((r) => r['name'] as String).toSet();
    if (!cols.contains(col)) await db.execute('ALTER TABLE $table ADD COLUMN $col $ddl');
  }

  await db.execute('''CREATE TABLE IF NOT EXISTS tracks (
    id INTEGER PRIMARY KEY, name TEXT, started_at TEXT NOT NULL, ended_at TEXT)''');
  await db.execute('''CREATE TABLE IF NOT EXISTS track_points (
    track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
    seq INTEGER NOT NULL, lat REAL NOT NULL, lon REAL NOT NULL, ts TEXT NOT NULL, accuracy REAL,
    PRIMARY KEY (track_id, seq))''');
  await addCol('tracks', 'distance_m', 'REAL NOT NULL DEFAULT 0');
  await addCol('tracks', 'points_count', 'INTEGER NOT NULL DEFAULT 0');
  await addCol('track_points', 'ele', 'REAL');
  await addCol('track_points', 'speed', 'REAL');
  await db.execute(
    "INSERT OR REPLACE INTO data_meta(key, value) VALUES ('schema_version', '13')",
  );
}

/// Скорость -1 в track_points: метка «новый отрезок после паузы». Настоящая скорость не бывает отрицательной.
const double kSegmentStartSpeed = -1;

/// Номера точек, к которым шаг не считается (начало отрезков после пауз).
Set<int> segmentStarts(List<TrackPt> pts) => {for (var i = 1; i < pts.length; i++) if (pts[i].segmentStart) i};

/// Сохранённый трек.
class TrackInfo {
  const TrackInfo({
    required this.id,
    required this.name,
    required this.startedAt,
    required this.endedAt,
    required this.distanceM,
    required this.pointsCount,
  });

  final int id;
  final String name;
  final DateTime startedAt;
  final DateTime? endedAt;
  final double distanceM;
  final int pointsCount;

  /// Запись не была закончена (приложение закрыли или телефон выключился).
  bool get interrupted => endedAt == null;
}

/// Точка записанного трека.
class TrackPt {
  const TrackPt({required this.seq, required this.lat, required this.lon, required this.time, this.ele, this.speed, this.accuracy});
  final int seq;
  final double lat;
  final double lon;
  final DateTime time;
  final double? ele;
  final double? speed;
  final double? accuracy;

  GeoPt get geo => GeoPt(lat, lon);

  /// Первая точка после паузы (шаг к ней от прошлой точки не считается путём).
  bool get segmentStart => speed == kSegmentStartSpeed;
}

class TrackRepository {
  TrackRepository(this._db);

  final AppDatabase _db;
  Database get _d => _db.db;

  /// Начать новый трек, вернуть его номер.
  Future<int> create(String name, DateTime startedAt) =>
      _d.insert('tracks', {'name': name, 'started_at': startedAt.toIso8601String(), 'distance_m': 0, 'points_count': 0});

  /// Дописать точки; [startSeq] — номер первой точки. Обновляет длину и число точек трека.
  Future<void> addPoints(int trackId, int startSeq, List<TrackPt> pts, {required double distanceM}) async {
    if (pts.isEmpty) return;
    await _d.transaction((txn) async {
      final b = txn.batch();
      for (var i = 0; i < pts.length; i++) {
        final p = pts[i];
        b.insert('track_points', {
          'track_id': trackId,
          'seq': startSeq + i,
          'lat': p.lat,
          'lon': p.lon,
          'ts': p.time.toIso8601String(),
          'accuracy': p.accuracy,
          'ele': p.ele,
          'speed': p.speed,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      await b.commit(noResult: true);
      await txn.update(
        'tracks',
        {'distance_m': distanceM, 'points_count': startSeq + pts.length},
        where: 'id = ?',
        whereArgs: [trackId],
      );
    });
  }

  Future<void> finish(int trackId, DateTime endedAt) =>
      _d.update('tracks', {'ended_at': endedAt.toIso8601String()}, where: 'id = ?', whereArgs: [trackId]);

  Future<void> rename(int trackId, String name) =>
      _d.update('tracks', {'name': name}, where: 'id = ?', whereArgs: [trackId]);

  Future<void> delete(int trackId) async {
    await _d.delete('track_points', where: 'track_id = ?', whereArgs: [trackId]);
    await _d.delete('tracks', where: 'id = ?', whereArgs: [trackId]);
  }

  TrackInfo _info(Map<String, Object?> r) => TrackInfo(
    id: r['id'] as int,
    name: (r['name'] as String?) ?? 'Трек',
    startedAt: DateTime.parse(r['started_at'] as String),
    endedAt: r['ended_at'] == null ? null : DateTime.parse(r['ended_at'] as String),
    distanceM: (r['distance_m'] as num?)?.toDouble() ?? 0,
    pointsCount: (r['points_count'] as num?)?.toInt() ?? 0,
  );

  /// Все треки, новые сверху. Пустые незаконченные треки (запись не удалась или прервалась без точек) убираются.
  Future<List<TrackInfo>> all() async {
    await _d.rawDelete(
      'DELETE FROM tracks WHERE ended_at IS NULL AND id NOT IN (SELECT track_id FROM track_points GROUP BY track_id HAVING COUNT(*) >= 2)'
      '${_activeId == null ? '' : ' AND id != $_activeId'}',
    );
    return [for (final r in await _d.query('tracks', orderBy: 'started_at DESC, id DESC')) _info(r)];
  }

  /// Номер трека, который сейчас пишется (его не удаляем, даже если точек ещё мало).
  static int? _activeId;
  static void setActive(int? id) => _activeId = id;

  Future<TrackInfo?> byId(int id) async {
    final r = await _d.query('tracks', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : _info(r.first);
  }

  Future<List<TrackPt>> points(int trackId) async {
    final rows = await _d.query('track_points', where: 'track_id = ?', whereArgs: [trackId], orderBy: 'seq');
    return [
      for (final r in rows)
        TrackPt(
          seq: r['seq'] as int,
          lat: (r['lat'] as num).toDouble(),
          lon: (r['lon'] as num).toDouble(),
          time: DateTime.parse(r['ts'] as String),
          ele: (r['ele'] as num?)?.toDouble(),
          speed: (r['speed'] as num?)?.toDouble(),
          accuracy: (r['accuracy'] as num?)?.toDouble(),
        ),
    ];
  }
}
