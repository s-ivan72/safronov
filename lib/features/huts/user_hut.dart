import '../../core/db/app_database.dart';

/// Избушка, добавленная пользователем. sync_status = 'pending': отправится на сервер в v0.3.0.
class UserHut {
  const UserHut({this.id, required this.name, this.note, required this.lat, required this.lon,
      this.syncStatus = 'pending'});
  final int? id;
  final String name;
  final String? note;
  final double lat;
  final double lon;
  final String syncStatus;

  static UserHut fromRow(Map<String, Object?> r) => UserHut(
    id: r['id'] as int?,
    name: '${r['name'] ?? ''}',
    note: r['note'] as String?,
    lat: (r['lat'] as num).toDouble(),
    lon: (r['lon'] as num).toDouble(),
    syncStatus: '${r['sync_status'] ?? 'pending'}',
  );
}

class UserHutRepository {
  UserHutRepository(this._db);
  final AppDatabase _db;

  Future<int> add(UserHut h) => _db.db.insert('user_huts', {
    'name': h.name,
    'note': h.note,
    'lat': h.lat,
    'lon': h.lon,
    'created_at': DateTime.now().toUtc().toIso8601String(),
    'sync_status': 'pending',
  });

  Future<void> update(UserHut h) => _db.db.update(
    'user_huts',
    {'name': h.name, 'note': h.note, 'lat': h.lat, 'lon': h.lon,
     'updated_at': DateTime.now().toUtc().toIso8601String(), 'sync_status': 'pending'},
    where: 'id = ?',
    whereArgs: [h.id],
  );

  Future<void> delete(int id) => _db.db.delete('user_huts', where: 'id = ?', whereArgs: [id]);

  Future<UserHut?> byId(int id) async {
    final r = await _db.db.query('user_huts', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : UserHut.fromRow(r.first);
  }

  Future<List<UserHut>> all() async =>
      (await _db.db.query('user_huts', orderBy: 'id')).map(UserHut.fromRow).toList();

  Future<int> pendingCount() async => (await _db.db.rawQuery(
        "SELECT COUNT(*) AS n FROM user_huts WHERE sync_status = 'pending'",
      )).first['n'] as int;
}
