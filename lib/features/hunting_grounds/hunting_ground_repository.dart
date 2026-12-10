import 'dart:convert';

import '../../core/db/app_database.dart';
import '../../core/geo/geo_utils.dart';
import 'hunting_ground.dart';

/// Чтение и импорт границ охотугодий (SQLite + R-tree).
class HuntingGroundRepository {
  HuntingGroundRepository(this._db);

  final AppDatabase _db;

  /// Добавляет угодье и запись в R-tree. Возвращает id.
  Future<int> insert(HuntingGround g) async {
    final box = bboxOfGeometry(g.geometry);
    return _db.db.transaction((txn) async {
      final id = await txn.insert('hunting_grounds', {
        'region_code': g.regionCode,
        'name': g.name,
        'kind': g.kind,
        'user': g.user,
        'legal_ref': g.legalRef,
        'source_url': g.sourceUrl,
        'source_date': g.sourceDate,
        'imported_at': DateTime.now().toUtc().toIso8601String(),
        'verified': g.verified ? 1 : 0,
        'user_added': g.userAdded ? 1 : 0,
        'geometry': jsonEncode(g.geometry),
      });
      await txn.insert('hunting_grounds_rtree', {
        'id': id,
        'min_lon': box.minLon,
        'max_lon': box.maxLon,
        'min_lat': box.minLat,
        'max_lat': box.maxLat,
      });
      return id;
    });
  }

  /// Угодья, чьи рамки пересекают заданную рамку (то, что на экране).
  Future<List<HuntingGround>> inBBox(BBox b) async {
    final rows = await _db.db.rawQuery(
      '''
      SELECT g.* FROM hunting_grounds g
      JOIN hunting_grounds_rtree r ON r.id = g.id
      WHERE r.max_lon >= ? AND r.min_lon <= ? AND r.max_lat >= ? AND r.min_lat <= ?
    ''',
      [b.minLon, b.maxLon, b.minLat, b.maxLat],
    );
    return [
      for (final r in rows)
        HuntingGround.fromRow(
          r,
          jsonDecode(r['geometry'] as String) as Map<String, dynamic>,
        ),
    ];
  }

  Future<List<HuntingGround>> byRegion(String regionCode) async {
    final rows = await _db.db.query(
      'hunting_grounds',
      where: 'region_code = ?',
      whereArgs: [regionCode],
    );
    return [
      for (final r in rows)
        HuntingGround.fromRow(
          r,
          jsonDecode(r['geometry'] as String) as Map<String, dynamic>,
        ),
    ];
  }

  /// Импорт FeatureCollection (assets/data или скачанный пакет). Свойства: name, user, legal_ref,
  /// source_url, source_date, verified.
  Future<int> importFeatureCollection(
    String regionCode,
    Map<String, dynamic> fc,
  ) async {
    var n = 0;
    for (final f in (fc['features'] as List? ?? const [])) {
      final props = (f['properties'] as Map?)?.cast<String, dynamic>() ?? {};
      await insert(
        HuntingGround(
          regionCode: regionCode,
          name: (props['name'] as String?) ?? 'Без названия',
          geometry: (f['geometry'] as Map).cast<String, dynamic>(),
          user: props['user'] as String?,
          legalRef: props['legal_ref'] as String?,
          sourceUrl: props['source_url'] as String?,
          sourceDate: props['source_date'] as String?,
          verified: props['verified'] == true,
        ),
      );
      n++;
    }
    return n;
  }
}
