import '../../core/db/app_database.dart';
import 'salt_lick.dart';

/// Солонцы в локальной БД (таблица salt_licks).
class SaltLickRepository {
  SaltLickRepository(this._db);

  final AppDatabase _db;

  static String _now() => DateTime.now().toUtc().toIso8601String();

  Future<int> add(SaltLick s) async {
    final id = await _db.db.insert('salt_licks', {
      'name': s.name,
      'note': s.note,
      'lat': s.lat,
      'lon': s.lon,
      'user_added': 1,
      'created_at': _now(),
    });
    await _db.indexPoint(
      table: 'salt_licks', refType: 'salt_lick', id: id,
      lat: s.lat, lon: s.lon, name: s.name,
    );
    return id;
  }

  Future<void> update(SaltLick s) async {
    final id = s.id;
    if (id == null) throw ArgumentError('Солонец без id');
    await _db.db.update(
      'salt_licks',
      {'name': s.name, 'note': s.note, 'lat': s.lat, 'lon': s.lon, 'updated_at': _now()},
      where: 'id = ?',
      whereArgs: [id],
    );
    await _db.indexPoint(
      table: 'salt_licks', refType: 'salt_lick', id: id,
      lat: s.lat, lon: s.lon, name: s.name,
    );
  }

  Future<void> delete(int id) async {
    await _db.db.delete('salt_licks', where: 'id = ?', whereArgs: [id]);
    await _db.unindexPoint(table: 'salt_licks', refType: 'salt_lick', id: id);
  }

  Future<SaltLick?> byId(int id) async {
    final rows = await _db.db.query('salt_licks', where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : SaltLick.fromRow(rows.first);
  }

  Future<List<SaltLick>> all() async {
    final rows = await _db.db.query('salt_licks', orderBy: 'name COLLATE NOCASE, id');
    return rows.map(SaltLick.fromRow).toList();
  }
}
