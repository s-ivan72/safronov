import '../../core/db/app_database.dart';
import 'fishing_spot.dart';

/// Места рыбалки пользователя в локальной БД (таблица fishing_spots, user_added = 1).
class FishingRepository {
  FishingRepository(this._db);

  final AppDatabase _db;

  static String _now() => DateTime.now().toUtc().toIso8601String();

  Future<int> add(FishingSpot s) async {
    final id = await _db.db.insert('fishing_spots', {
      ...s.toRow(),
      'user_added': 1,
      'created_at': _now(),
    });
    await _db.indexPoint(
      table: 'fishing_spots', refType: 'fishing_spot', id: id,
      lat: s.lat, lon: s.lon, name: s.name,
    );
    return id;
  }

  Future<void> update(FishingSpot s) async {
    final id = s.id;
    if (id == null) throw ArgumentError('Место без id');
    await _db.db.update(
      'fishing_spots',
      {...s.toRow(), 'updated_at': _now()},
      where: 'id = ?',
      whereArgs: [id],
    );
    await _db.indexPoint(
      table: 'fishing_spots', refType: 'fishing_spot', id: id,
      lat: s.lat, lon: s.lon, name: s.name,
    );
  }

  Future<void> delete(int id) async {
    await _db.db.delete('fishing_spots', where: 'id = ?', whereArgs: [id]);
    await _db.unindexPoint(table: 'fishing_spots', refType: 'fishing_spot', id: id);
  }

  Future<FishingSpot?> byId(int id) async {
    final rows = await _db.db.query('fishing_spots', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : FishingSpot.fromRow(rows.first);
  }

  Future<List<FishingSpot>> all() async {
    final rows = await _db.db.query('fishing_spots', orderBy: 'name COLLATE NOCASE, id');
    return rows.map(FishingSpot.fromRow).toList();
  }
}
