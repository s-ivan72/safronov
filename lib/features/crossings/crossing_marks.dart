import 'package:sqflite/sqflite.dart';

/// Отметка пользователя: «переправа открыта/закрыта с даты».
/// Ключ переправы: 'ice:id' (из набора) или 'osm:регион:название' (паром из OSM).
class CrossingMark {
  const CrossingMark({this.id, required this.crossingKey, required this.open, required this.since, required this.createdAt, this.note, this.syncStatus = 'pending', this.remoteId, this.fromOthers = false});

  final int? id;
  final String crossingKey;
  final bool open;
  final DateTime since;
  final DateTime createdAt;
  final String? note;

  /// 'pending' (ещё не отправлена) или 'synced'.
  final String syncStatus;
  final String? remoteId;

  /// Отметка другого пользователя, пришедшая с сервера.
  final bool fromOthers;

  static String day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Map<String, Object?> toRow() => {
        'crossing_key': crossingKey,
        'open': open ? 1 : 0,
        'since': day(since),
        'note': note,
        'created_at': createdAt.toUtc().toIso8601String(),
        'sync_status': syncStatus,
        'remote_id': remoteId,
        'from_others': fromOthers ? 1 : 0,
      };

  factory CrossingMark.fromRow(Map<String, Object?> r) => CrossingMark(
        id: r['id'] as int?,
        crossingKey: r['crossing_key'] as String,
        open: (r['open'] as int) == 1,
        since: DateTime.parse(r['since'] as String),
        createdAt: DateTime.parse(r['created_at'] as String),
        note: r['note'] as String?,
        syncStatus: r['sync_status'] as String? ?? 'pending',
        remoteId: r['remote_id'] as String?,
        fromOthers: (r['from_others'] as int? ?? 0) == 1,
      );

  String get summaryRu => '${open ? 'Открыта' : 'Закрыта'} с ${since.day.toString().padLeft(2, '0')}.${since.month.toString().padLeft(2, '0')}.${since.year}';
}

/// Таблица отметок (создаётся миграцией 3 -> 4 в AppDatabase).
const String kCrossingMarksDdl = '''
  CREATE TABLE IF NOT EXISTS crossing_marks (
    id           INTEGER PRIMARY KEY,
    crossing_key TEXT NOT NULL,
    open         INTEGER NOT NULL,
    since        TEXT NOT NULL,
    note         TEXT,
    created_at   TEXT NOT NULL,
    sync_status  TEXT NOT NULL DEFAULT 'pending',
    remote_id    TEXT UNIQUE,
    from_others  INTEGER NOT NULL DEFAULT 0
  )''';

class CrossingMarkRepository {
  CrossingMarkRepository(this._db);

  final DatabaseExecutor _db;

  Future<int> add(CrossingMark m) => _db.insert('crossing_marks', m.toRow());

  /// Самая свежая отметка: по дате «с какого дня», при равенстве — по времени записи.
  Future<CrossingMark?> latestFor(String key) async {
    final rows = await _db.query('crossing_marks', where: 'crossing_key = ?', whereArgs: [key], orderBy: 'since DESC, created_at DESC', limit: 1);
    return rows.isEmpty ? null : CrossingMark.fromRow(rows.first);
  }

  Future<List<CrossingMark>> allFor(String key) async {
    final rows = await _db.query('crossing_marks', where: 'crossing_key = ?', whereArgs: [key], orderBy: 'since DESC, created_at DESC');
    return rows.map(CrossingMark.fromRow).toList();
  }

  /// Очередь на отправку: свои отметки, ещё не ушедшие на сервер.
  Future<List<CrossingMark>> pending() async {
    final rows = await _db.query('crossing_marks', where: "sync_status = 'pending' AND from_others = 0", orderBy: 'id');
    return rows.map(CrossingMark.fromRow).toList();
  }

  Future<void> markSynced(int id, String remoteId) =>
      _db.update('crossing_marks', {'sync_status': 'synced', 'remote_id': remoteId}, where: 'id = ?', whereArgs: [id]);

  /// Отметка с сервера; повтор (тот же remote_id) пропускается. true = добавлена.
  Future<bool> addRemote(CrossingMark m) async {
    final id = await _db.insert('crossing_marks', {...m.toRow(), 'sync_status': 'synced', 'from_others': 1}, conflictAlgorithm: ConflictAlgorithm.ignore);
    return id > 0;
  }
}

/// Сервер отметок. Реальной реализации пока нет: Supabase подключим на этапе 6.
abstract class CrossingSyncBackend {
  /// Отправить отметки; вернуть id на сервере в том же порядке.
  Future<List<String>> push(List<CrossingMark> marks);

  /// Отметки других пользователей, появившиеся после [since].
  Future<List<CrossingMark>> pull({DateTime? since});
}

/// Очередь синхронизации: офлайн всё копится в 'pending', при связи уходит на сервер.
class CrossingSyncQueue {
  CrossingSyncQueue(this.repo, this.backend);

  final CrossingMarkRepository repo;
  final CrossingSyncBackend backend;

  /// Отправить накопленное. Возвращает число отправленных. При ошибке сети отметки остаются в очереди.
  Future<int> flush() async {
    final items = await repo.pending();
    if (items.isEmpty) return 0;
    final ids = await backend.push(items);
    if (ids.length != items.length) throw StateError('сервер вернул ${ids.length} id на ${items.length} отметок');
    for (var i = 0; i < items.length; i++) {
      await repo.markSynced(items[i].id!, ids[i]);
    }
    return items.length;
  }

  /// Забрать чужие отметки. Возвращает число новых.
  Future<int> pull({DateTime? since}) async {
    var n = 0;
    for (final m in await backend.pull(since: since)) {
      if (m.remoteId == null) continue;
      if (await repo.addRemote(m)) n++;
    }
    return n;
  }
}
