import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moj_navigator/app/home_screen.dart';
import 'package:moj_navigator/app/region_prefs.dart';
import 'package:moj_navigator/app/regions.dart';
import 'package:moj_navigator/core/db/app_database.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('nav040_');
    final schema = await File('assets/db/schema.sql').readAsString();
    final db = await AppDatabase.openWith(
      factory: databaseFactoryFfi,
      path: p.join(tmp.path, 'moj_navigator.db'),
      loadSchema: () async => schema,
    );
    // Пользователь уже прошёл первый запуск и выбрал домашний регион Хакасия.
    await RegionPrefs.saveSelected(db.db, regionByCode('khakassia'));
    await RegionPrefs.markOnboarded(db.db);
    databaseFactory = databaseFactoryFfi;
    await databaseFactory.setDatabasesPath(tmp.path);
    await db.db.close();
  });

  tearDown(() async {
    await tmp.delete(recursive: true);
  });

  testWidgets('главный экран: после определения по GPS нет карточки «скачать офлайн-карту?»', (tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          gpsDetector: () async => GpsRegionResult(region: regionByCode('orenburg')),
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.text('Республика Хакасия'), findsOneWidget);

    await tester.runAsync(() async {
      await tester.tap(find.text('Определить мой регион'));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(find.text('Оренбургская область'), findsOneWidget);
    expect(find.textContaining('скачать офлайн-карту'), findsNothing);
    expect(find.text('Скачать карту'), findsNothing);
    expect(find.text('Позже'), findsNothing);
  });
}
