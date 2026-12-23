import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../app/regions.dart';
import '../../features/crossings/crossing_marks.dart' show kCrossingMarksDdl;
import '../../features/huts/hut_catalog.dart' show kHutCatalogDdl;
import '../../features/track/track_repository.dart' show migrateTracksToV13;

/// Локальная БД приложения (SQLite). Схема лежит в assets/db/schema.sql.
///
/// Версии схемы:
///  1: исходная схема (schema.sql).
///  4–10: зарезервированы для ветки main (0.2.x), см. docs/db-migrations.md.
///  11: отметки «переправа открыта/закрыта с даты» (crossing_marks, очередь синхронизации) — v0.3.0.
///  12: каталог избушек: отчёты, отзывы, фото (hut_reports, hut_reviews, hut_photos) — v0.3.0.
///  2: солонцы и места рыбалки пользователя (поля seasons/note/updated_at у fishing_spots),
///     триггеры солонцов и рыбалки убраны: индексы (R-tree, FTS5) обновляет код и только
///     если эти модули есть в SQLite устройства. Так запись не ломается на старых Android,
///     где R-tree или FTS5 нет (требует проверки на конкретных устройствах).
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static const int schemaVersion = 14;

  static AppDatabase? _instance;

  /// Таблицы/модули, которые не создались при установке (нет R-tree или FTS5 в SQLite).
  static final List<String> skippedStatements = [];

  static Future<AppDatabase> open() async {
    final existing = _instance;
    if (existing != null) return existing;
    final path = p.join(await getDatabasesPath(), 'moj_navigator.db');
    final db = await openWith(
      factory: databaseFactory,
      path: path,
      loadSchema: () => rootBundle.loadString('assets/db/schema.sql'),
    );
    return _instance = db;
  }

  /// Открыть БД через заданную фабрику (в тестах: sqflite_common_ffi, база в памяти).
  static Future<AppDatabase> openWith({
    required DatabaseFactory factory,
    required String path,
    required Future<String> Function() loadSchema,
    int version = schemaVersion,
  }) async {
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: version,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, v) async {
          await createV1(db, await loadSchema());
          if (v >= 2) await migrateToV2(db);
          if (v >= 3) await migrateToV3(db);
          if (v >= 11) await migrateToV11(db);
          if (v >= 12) await migrateToV12(db);
          if (v >= 13) await migrateTracksToV13(db);
          if (v >= 14) await migrateToV14(db);
        },
        onUpgrade: (db, oldV, newV) async {
          if (oldV < 2 && newV >= 2) await migrateToV2(db);
          if (oldV < 3 && newV >= 3) await migrateToV3(db);
          if (oldV < 11 && newV >= 11) await migrateToV11(db);
          if (oldV < 12 && newV >= 12) await migrateToV12(db);
          if (oldV < 13 && newV >= 13) await migrateTracksToV13(db);
          if (oldV < 14 && newV >= 14) await migrateToV14(db);
        },
      ),
    );
    return AppDatabase._(db);
  }

  /// Схема версии 1. Виртуальные таблицы (R-tree, FTS5) необязательны: если модуля нет,
  /// команда пропускается, остальная база создаётся.
  static Future<void> createV1(DatabaseExecutor db, String sql) async {
    for (final stmt in splitSchema(sql)) {
      try {
        await db.execute(stmt);
      } on DatabaseException {
        if (stmt.contains('CREATE VIRTUAL TABLE')) {
          skippedStatements.add(stmt.split('\n').first);
          continue;
        }
        rethrow;
      }
    }
    for (final r in kRegions) {
      await db.insert('regions', {
        'code': r.code,
        'name_ru': r.nameRu,
        'osm_relation': r.osmRelation,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
    }
  }

  /// Миграция 1 -> 2. Старые данные не трогаем, только добавляем столбцы и убираем триггеры.
  static Future<void> migrateToV2(DatabaseExecutor db) async {
    final cols = (await db.rawQuery('PRAGMA table_info(fishing_spots)'))
        .map((r) => r['name'] as String)
        .toSet();
    for (final c in ['seasons', 'note', 'updated_at']) {
      if (!cols.contains(c)) {
        await db.execute('ALTER TABLE fishing_spots ADD COLUMN $c TEXT');
      }
    }
    for (final t in ['trg_sl_ai', 'trg_sl_ad', 'trg_fs_ai', 'trg_fs_ad']) {
      await db.execute('DROP TRIGGER IF EXISTS $t');
    }
    // Если R-tree не создался (системный SQLite Android без rtree: проверено на эмуляторе Android 11),
    // триггер удаления угодья ломал бы удаление.
    if (!await tableExists(db, 'hunting_grounds_rtree')) {
      await db.execute('DROP TRIGGER IF EXISTS trg_hg_ad');
      if (await tableExists(db, 'names_fts')) {
        await db.execute(
          "CREATE TRIGGER IF NOT EXISTS trg_hg_ad2 AFTER DELETE ON hunting_grounds BEGIN "
          "DELETE FROM names_fts WHERE ref_type = 'hunting_ground' AND ref_id = old.id; END",
        );
      }
    }
    // Если FTS5 не создался, триггеры по нему ломали бы любую запись в эти таблицы.
    if (!await tableExists(db, 'names_fts')) {
      for (final t in ['trg_hg_ai', 'trg_hg_ad', 'trg_hg_ad2', 'trg_wb_ai', 'trg_wb_ad']) {
        await db.execute('DROP TRIGGER IF EXISTS $t');
      }
    }
    // Новые регионы (Алтайский край, Тыва) в справочник.
    for (final r in kRegions) {
      await db.insert('regions', {
        'code': r.code,
        'name_ru': r.nameRu,
        'osm_relation': r.osmRelation,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await db.update('regions', {'name_ru': r.nameRu},
          where: 'code = ?', whereArgs: [r.code]);
    }
    await db.execute(
      "INSERT OR REPLACE INTO data_meta(key, value) VALUES ('schema_version', '2')",
    );
  }

  /// Миграция 2 -> 3: «Мои места» (избранное) и избушки, добавленные пользователем.
  /// user_huts.sync_status = 'pending': сервер синхронизации будет в v0.3.0.
  static Future<void> migrateToV3(DatabaseExecutor db) async {
    final cols = (await db.rawQuery('PRAGMA table_info(fishing_spots)'))
        .map((r) => r['name'] as String)
        .toSet();
    if (!cols.contains('favorite')) {
      await db.execute('ALTER TABLE fishing_spots ADD COLUMN favorite INTEGER NOT NULL DEFAULT 0');
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS user_huts (
        id          INTEGER PRIMARY KEY,
        name        TEXT NOT NULL,
        note        TEXT,
        lat         REAL NOT NULL,
        lon         REAL NOT NULL,
        created_at  TEXT NOT NULL,
        updated_at  TEXT,
        sync_status TEXT NOT NULL DEFAULT 'pending'
      )''');
    await db.execute(
      "INSERT OR REPLACE INTO data_meta(key, value) VALUES ('schema_version', '3')",
    );
  }

  /// Миграция -> 11 (v0.3.0): отметки пользователей о переправах (sync_status = 'pending' до сервера).
  /// Все миграции v0.3.0 повторяемы (IF NOT EXISTS): безопасно, даже если main займёт номера 4–10.
  static Future<void> migrateToV11(DatabaseExecutor db) async {
    await db.execute(kCrossingMarksDdl);
    await db.execute('CREATE INDEX IF NOT EXISTS idx_crossing_marks_key ON crossing_marks(crossing_key)');
    await db.execute(
      "INSERT OR REPLACE INTO data_meta(key, value) VALUES ('schema_version', '11')",
    );
  }

  /// Миграция -> 12 (v0.3.0): каталог избушек.
  static Future<void> migrateToV12(DatabaseExecutor db) async {
    for (final s in kHutCatalogDdl) {
      await db.execute(s);
    }
    await db.execute(
      "INSERT OR REPLACE INTO data_meta(key, value) VALUES ('schema_version', '12')",
    );
  }

  /// Миграция -> 14 (v0.4.0): добавить все регионы РФ в таблицу regions.
  static Future<void> migrateToV14(DatabaseExecutor db) async {
    for (final r in kRegions) {
      await db.insert('regions', {
        'code': r.code,
        'name_ru': r.nameRu,
        'osm_relation': r.osmRelation,
      }, conflictAlgorithm: ConflictAlgorithm.ignore);
      await db.update('regions', {'name_ru': r.nameRu, 'osm_relation': r.osmRelation},
          where: 'code = ?', whereArgs: [r.code]);
    }
    await db.execute(
      "INSERT OR REPLACE INTO data_meta(key, value) VALUES ('schema_version', '14')",
    );
  }

  static Future<bool> tableExists(DatabaseExecutor db, String name) async {
    final r = await db.rawQuery(
      "SELECT 1 FROM sqlite_master WHERE name = ? AND type IN ('table','view')",
      [name],
    );
    return r.isNotEmpty;
  }

  /// Обновить R-tree и поиск по названию для точки. Без ошибок, если модулей нет.
  Future<void> indexPoint({
    required String table,
    required String refType,
    required int id,
    required double lat,
    required double lon,
    required String name,
  }) async {
    try {
      await db.execute(
        'INSERT OR REPLACE INTO ${table}_rtree(id, min_lon, max_lon, min_lat, max_lat) VALUES (?,?,?,?,?)',
        [id, lon, lon, lat, lat],
      );
    } on DatabaseException {
      // нет R-tree
    }
    try {
      await db.delete(
        'names_fts',
        where: 'ref_type = ? AND ref_id = ?',
        whereArgs: [refType, id],
      );
      await db.insert('names_fts', {
        'name': name,
        'ref_type': refType,
        'ref_id': id,
      });
    } on DatabaseException {
      // нет FTS5
    }
  }

  Future<void> unindexPoint({
    required String table,
    required String refType,
    required int id,
  }) async {
    try {
      await db.delete('${table}_rtree', where: 'id = ?', whereArgs: [id]);
    } on DatabaseException {
      // нет R-tree
    }
    try {
      await db.delete(
        'names_fts',
        where: 'ref_type = ? AND ref_id = ?',
        whereArgs: [refType, id],
      );
    } on DatabaseException {
      // нет FTS5
    }
  }

  /// Делит schema.sql на команды по строкам-разделителям (две черты, пробел, два знака «@»).
  /// Нужно из-за триггеров: внутри них есть «;».
  static List<String> splitSchema(String sql) {
    return sql
        .split(RegExp(r'^-- @@\s*$', multiLine: true))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty && !_onlyComments(s))
        .toList();
  }

  /// Кусок из одних комментариев: Android-SQLite на нём падает с «not an error».
  static bool _onlyComments(String s) {
    return s
        .split('\n')
        .map((l) => l.trim())
        .every((l) => l.isEmpty || l.startsWith('--'));
  }
}
