import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../app/regions.dart';

/// Локальная БД приложения (SQLite). Схема лежит в assets/db/schema.sql.
///
/// Нужны R-tree и FTS5. Работают ли они в системном SQLite на нужных версиях Android,
/// надо проверить на эмуляторе (требует проверки).
class AppDatabase {
  AppDatabase._(this.db);

  final Database db;

  static AppDatabase? _instance;

  static Future<AppDatabase> open() async {
    final existing = _instance;
    if (existing != null) return existing;
    final path = p.join(await getDatabasesPath(), 'moj_navigator.db');
    final db = await openDatabase(
      path,
      version: 1,
      onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, version) async {
        final sql = await rootBundle.loadString('assets/db/schema.sql');
        for (final stmt in splitSchema(sql)) {
          await db.execute(stmt);
        }
        for (final r in kRegions) {
          await db.insert('regions', {
            'code': r.code,
            'name_ru': r.nameRu,
            'osm_relation': r.osmRelation,
          });
        }
      },
    );
    return _instance = AppDatabase._(db);
  }

  /// Делит schema.sql на команды по строкам-разделителям (две черты, пробел, два знака «@»).
  /// Нужно из-за триггеров: внутри них есть «;».
  static List<String> splitSchema(String sql) {
    return sql
        .split(RegExp(r'^-- @@\s*$', multiLine: true))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }
}
