import 'package:sqflite/sqflite.dart';

import '../packs/region_data.dart' show Hut;

/// Каталог избушек (этап 5): отчёты о состоянии, отзывы, фото. Сначала всё в телефоне
/// (sync_status = 'pending'), на сервер (Supabase, этап 6) уходит через [HutSyncQueue].

/// Ключ избушки: OSM — по координатам (5 знаков ≈ 1 м; в данных OSM у нас нет id), своя — по id.
String osmHutKey(Hut h) => 'osm:${h.lat.toStringAsFixed(5)},${h.lon.toStringAsFixed(5)}';
String userHutKey(int id) => 'user:$id';

enum HutCondition {
  ok('ok', 'в порядке'),
  damaged('damaged', 'повреждена'),
  looted('looted', 'разграблена');

  const HutCondition(this.dbValue, this.labelRu);
  final String dbValue;
  final String labelRu;

  static HutCondition fromDb(String v) => HutCondition.values.firstWhere((c) => c.dbValue == v);
}

String _day(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
String dmy(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Общие поля записи каталога для синхронизации.
abstract class HutItem {
  int? get id;
  String get hutKey;
  String get syncStatus;
}

class HutReport implements HutItem {
  const HutReport({this.id, required this.hutKey, required this.condition, required this.observedOn, required this.createdAt, this.note, this.syncStatus = 'pending', this.remoteId, this.fromOthers = false});
  @override
  final int? id;
  @override
  final String hutKey;
  final HutCondition condition;
  final DateTime observedOn;
  final DateTime createdAt;
  final String? note;
  @override
  final String syncStatus;
  final String? remoteId;
  final bool fromOthers;

  Map<String, Object?> toRow() => {
        'hut_key': hutKey,
        'condition': condition.dbValue,
        'observed_on': _day(observedOn),
        'note': note,
        'created_at': createdAt.toUtc().toIso8601String(),
        'sync_status': syncStatus,
        'remote_id': remoteId,
        'from_others': fromOthers ? 1 : 0,
      };

  factory HutReport.fromRow(Map<String, Object?> r) => HutReport(
        id: r['id'] as int?,
        hutKey: r['hut_key'] as String,
        condition: HutCondition.fromDb(r['condition'] as String),
        observedOn: DateTime.parse(r['observed_on'] as String),
        createdAt: DateTime.parse(r['created_at'] as String),
        note: r['note'] as String?,
        syncStatus: r['sync_status'] as String,
        remoteId: r['remote_id'] as String?,
        fromOthers: (r['from_others'] as int? ?? 0) == 1,
      );

  String get summaryRu => '${condition.labelRu[0].toUpperCase()}${condition.labelRu.substring(1)} (${dmy(observedOn)})';
}

class HutReview implements HutItem {
  const HutReview({this.id, required this.hutKey, required this.text, required this.createdAt, this.syncStatus = 'pending', this.remoteId, this.fromOthers = false});
  @override
  final int? id;
  @override
  final String hutKey;
  final String text;
  final DateTime createdAt;
  @override
  final String syncStatus;
  final String? remoteId;
  final bool fromOthers;

  Map<String, Object?> toRow() => {
        'hut_key': hutKey,
        'text': text,
        'created_at': createdAt.toUtc().toIso8601String(),
        'sync_status': syncStatus,
        'remote_id': remoteId,
        'from_others': fromOthers ? 1 : 0,
      };

  factory HutReview.fromRow(Map<String, Object?> r) => HutReview(
        id: r['id'] as int?,
        hutKey: r['hut_key'] as String,
        text: r['text'] as String,
        createdAt: DateTime.parse(r['created_at'] as String),
        syncStatus: r['sync_status'] as String,
        remoteId: r['remote_id'] as String?,
        fromOthers: (r['from_others'] as int? ?? 0) == 1,
      );
}

class HutPhoto implements HutItem {
  const HutPhoto({this.id, required this.hutKey, required this.path, required this.bytes, required this.takenAt, this.syncStatus = 'pending', this.remoteId, this.fromOthers = false});
  @override
  final int? id;
  @override
  final String hutKey;

  /// Файл в папке приложения (уже сжатый: до 1600 px, JPEG ~70%).
  final String path;
  final int bytes;
  final DateTime takenAt;
  @override
  final String syncStatus;
  final String? remoteId;
  final bool fromOthers;

  Map<String, Object?> toRow() => {
        'hut_key': hutKey,
        'path': path,
        'bytes': bytes,
        'taken_at': takenAt.toUtc().toIso8601String(),
        'sync_status': syncStatus,
        'remote_id': remoteId,
        'from_others': fromOthers ? 1 : 0,
      };

  factory HutPhoto.fromRow(Map<String, Object?> r) => HutPhoto(
        id: r['id'] as int?,
        hutKey: r['hut_key'] as String,
        path: r['path'] as String,
        bytes: r['bytes'] as int,
        takenAt: DateTime.parse(r['taken_at'] as String),
        syncStatus: r['sync_status'] as String,
        remoteId: r['remote_id'] as String?,
        fromOthers: (r['from_others'] as int? ?? 0) == 1,
      );
}

/// Таблицы каталога (миграция 11 -> 12 в AppDatabase).
const List<String> kHutCatalogDdl = [
  '''CREATE TABLE IF NOT EXISTS hut_reports (
    id INTEGER PRIMARY KEY, hut_key TEXT NOT NULL, condition TEXT NOT NULL, observed_on TEXT NOT NULL,
    note TEXT, created_at TEXT NOT NULL, sync_status TEXT NOT NULL DEFAULT 'pending',
    remote_id TEXT UNIQUE, from_others INTEGER NOT NULL DEFAULT 0)''',
  '''CREATE TABLE IF NOT EXISTS hut_reviews (
    id INTEGER PRIMARY KEY, hut_key TEXT NOT NULL, text TEXT NOT NULL, created_at TEXT NOT NULL,
    sync_status TEXT NOT NULL DEFAULT 'pending', remote_id TEXT UNIQUE, from_others INTEGER NOT NULL DEFAULT 0)''',
  '''CREATE TABLE IF NOT EXISTS hut_photos (
    id INTEGER PRIMARY KEY, hut_key TEXT NOT NULL, path TEXT NOT NULL, bytes INTEGER NOT NULL, taken_at TEXT NOT NULL,
    sync_status TEXT NOT NULL DEFAULT 'pending', remote_id TEXT UNIQUE, from_others INTEGER NOT NULL DEFAULT 0)''',
  'CREATE INDEX IF NOT EXISTS idx_hut_reports_key ON hut_reports(hut_key)',
  'CREATE INDEX IF NOT EXISTS idx_hut_reviews_key ON hut_reviews(hut_key)',
  'CREATE INDEX IF NOT EXISTS idx_hut_photos_key ON hut_photos(hut_key)',
];

/// Что показать на карточке: счётчики и последний отчёт о состоянии.
class HutSummary {
  const HutSummary({required this.reports, required this.reviews, required this.photos, this.latest, this.latestReview, this.photoList = const []});
  final int reports;
  final int reviews;
  final int photos;
  final HutReport? latest;
  final HutReview? latestReview;
  final List<HutPhoto> photoList;
}

class HutCatalogRepository {
  HutCatalogRepository(this._db);
  final DatabaseExecutor _db;

  Future<int> addReport(HutReport r) => _db.insert('hut_reports', r.toRow());
  Future<int> addReview(HutReview r) => _db.insert('hut_reviews', r.toRow());
  Future<int> addPhoto(HutPhoto p) => _db.insert('hut_photos', p.toRow());

  Future<int> _count(String t, String key) async =>
      Sqflite.firstIntValue(await _db.rawQuery('SELECT COUNT(*) FROM $t WHERE hut_key = ?', [key])) ?? 0;

  Future<HutSummary> summary(String key) async {
    final rep = await _db.query('hut_reports', where: 'hut_key = ?', whereArgs: [key], orderBy: 'observed_on DESC, created_at DESC', limit: 1);
    final rev = await _db.query('hut_reviews', where: 'hut_key = ?', whereArgs: [key], orderBy: 'created_at DESC', limit: 1);
    final ph = await _db.query('hut_photos', where: 'hut_key = ?', whereArgs: [key], orderBy: 'taken_at DESC', limit: 12);
    return HutSummary(
      reports: await _count('hut_reports', key),
      reviews: await _count('hut_reviews', key),
      photos: await _count('hut_photos', key),
      latest: rep.isEmpty ? null : HutReport.fromRow(rep.first),
      latestReview: rev.isEmpty ? null : HutReview.fromRow(rev.first),
      photoList: ph.map(HutPhoto.fromRow).toList(),
    );
  }

  Future<List<HutReport>> reports(String key) async =>
      (await _db.query('hut_reports', where: 'hut_key = ?', whereArgs: [key], orderBy: 'observed_on DESC, created_at DESC')).map(HutReport.fromRow).toList();
  Future<List<HutReview>> reviews(String key) async =>
      (await _db.query('hut_reviews', where: 'hut_key = ?', whereArgs: [key], orderBy: 'created_at DESC')).map(HutReview.fromRow).toList();

  static const _pendingWhere = "sync_status = 'pending' AND from_others = 0";
  Future<List<HutReport>> pendingReports() async => (await _db.query('hut_reports', where: _pendingWhere, orderBy: 'id')).map(HutReport.fromRow).toList();
  Future<List<HutReview>> pendingReviews() async => (await _db.query('hut_reviews', where: _pendingWhere, orderBy: 'id')).map(HutReview.fromRow).toList();
  Future<List<HutPhoto>> pendingPhotos() async => (await _db.query('hut_photos', where: _pendingWhere, orderBy: 'id')).map(HutPhoto.fromRow).toList();

  Future<void> markSynced(String table, int id, String remoteId) =>
      _db.update(table, {'sync_status': 'synced', 'remote_id': remoteId}, where: 'id = ?', whereArgs: [id]);

  /// Запись другого пользователя с сервера; повтор по remote_id пропускается.
  Future<bool> addRemoteReport(HutReport r) async =>
      await _db.insert('hut_reports', {...r.toRow(), 'sync_status': 'synced', 'from_others': 1}, conflictAlgorithm: ConflictAlgorithm.ignore) > 0;
  Future<bool> addRemoteReview(HutReview r) async =>
      await _db.insert('hut_reviews', {...r.toRow(), 'sync_status': 'synced', 'from_others': 1}, conflictAlgorithm: ConflictAlgorithm.ignore) > 0;
}

/// Сервер каталога (Supabase на этапе 6). Ключей и адресов в приложении пока нет.
abstract class HutSyncBackend {
  /// Вернуть id на сервере в том же порядке.
  Future<List<String>> pushReports(List<HutReport> items);
  Future<List<String>> pushReviews(List<HutReview> items);

  /// Загрузить файл фото (в хранилище) и запись о нём; вернуть id записи на сервере.
  Future<String> pushPhoto(HutPhoto photo, List<int> jpegBytes);

  Future<List<HutReport>> pullReports({DateTime? since});
  Future<List<HutReview>> pullReviews({DateTime? since});
}

class HutSyncResult {
  const HutSyncResult(this.reports, this.reviews, this.photos);
  final int reports;
  final int reviews;
  final int photos;
}

/// Очередь: всё копится офлайн, при связи уходит; ошибка сети ничего не теряет (статус остаётся pending).
class HutSyncQueue {
  HutSyncQueue(this.repo, this.backend, {required this.readBytes});
  final HutCatalogRepository repo;
  final HutSyncBackend backend;
  final Future<List<int>> Function(String path) readBytes;

  Future<HutSyncResult> flush() async {
    final reps = await repo.pendingReports();
    if (reps.isNotEmpty) {
      final ids = await backend.pushReports(reps);
      _check(ids, reps);
      for (var i = 0; i < reps.length; i++) {
        await repo.markSynced('hut_reports', reps[i].id!, ids[i]);
      }
    }
    final revs = await repo.pendingReviews();
    if (revs.isNotEmpty) {
      final ids = await backend.pushReviews(revs);
      _check(ids, revs);
      for (var i = 0; i < revs.length; i++) {
        await repo.markSynced('hut_reviews', revs[i].id!, ids[i]);
      }
    }
    final photos = await repo.pendingPhotos();
    for (final p in photos) {
      final id = await backend.pushPhoto(p, await readBytes(p.path));
      await repo.markSynced('hut_photos', p.id!, id);
    }
    return HutSyncResult(reps.length, revs.length, photos.length);
  }

  Future<int> pull({DateTime? since}) async {
    var n = 0;
    for (final r in await backend.pullReports(since: since)) {
      if (r.remoteId != null && await repo.addRemoteReport(r)) n++;
    }
    for (final r in await backend.pullReviews(since: since)) {
      if (r.remoteId != null && await repo.addRemoteReview(r)) n++;
    }
    return n;
  }

  static void _check(List<String> ids, List<Object> items) {
    if (ids.length != items.length) throw StateError('сервер вернул ${ids.length} id на ${items.length} записей');
  }
}
