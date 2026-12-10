import '../../core/db/app_database.dart';
import 'ice_water_observation.dart';

class IceWaterRepository {
  IceWaterRepository(this._db);

  final AppDatabase _db;

  Future<int> add(IceWaterObservation o) {
    return _db.db.insert('ice_water_observations', {
      'water_name': o.waterName,
      'kind': o.kind.dbValue,
      'value': o.value,
      'lat': o.lat,
      'lon': o.lon,
      'observed_at': o.observedAt.toUtc().toIso8601String(),
      'source': o.source,
      'source_url': o.sourceUrl,
      'note': o.note,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<IceWaterObservation>> latest({int limit = 100}) async {
    final rows = await _db.db.query(
      'ice_water_observations',
      orderBy: 'observed_at DESC',
      limit: limit,
    );
    return rows.map(IceWaterObservation.fromRow).toList();
  }

  Future<void> delete(int id) =>
      _db.db.delete('ice_water_observations', where: 'id = ?', whereArgs: [id]);
}
