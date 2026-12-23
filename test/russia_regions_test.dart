import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:moj_navigator/app/region_picker_screen.dart';
import 'package:moj_navigator/app/region_prefs.dart';
import 'package:moj_navigator/app/regions.dart';
import 'package:moj_navigator/core/db/app_database.dart';
import 'package:moj_navigator/features/map/offline_style.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  group('Каталог всех регионов России (v0.4.0)', () {
    test('содержит 85 регионов РФ во всех 8 федеральных округах без дубликатов', () {
      expect(kRegions.length, 85);

      final codes = kRegions.map((r) => r.code).toSet();
      final files = kRegions.map((r) => r.packFile).toSet();
      expect(codes.length, kRegions.length);
      expect(files.length, kRegions.length);

      final grouped = regionsByDistrict();
      expect(grouped.keys.toSet(), FederalDistrict.values.toSet());

      for (final r in kRegions) {
        expect(r.nameRu.trim(), isNotEmpty);
        expect(r.osmRelation, greaterThan(0));
        expect(r.packFile, endsWith('.pmtiles'));
        expect(r.maxZoom, inInclusiveRange(10, 15));
        expect(kRegionBoxes[r.code], isNotNull);
        expect(r.containsPoint(r.centerLat, r.centerLon), isTrue,
            reason: 'центр ${r.code} должен лежать внутри его GeoBox');
      }
    });

    test('сохраняет 5 исходных сибирских регионов с прежними кодами и именами файлов', () {
      expect(kRegions.first.code, 'khakassia');
      final expected = {
        'khakassia': 'khakassia.pmtiles',
        'altai': 'altai_rep.pmtiles',
        'altai_krai': 'altai_krai.pmtiles',
        'tyva': 'tyva.pmtiles',
        'krasnoyarsk': 'krasnoyarsk_south.pmtiles',
      };
      for (final e in expected.entries) {
        final r = regionByCode(e.key);
        expect(r.code, e.key);
        expect(r.packFile, e.value);
        expect(r.hasGuides, isTrue);
      }
      expect(regionByCode('orenburg').hasGuides, isFalse);
    });
  });

  group('Автоопределение региона по GPS-координатам', () {
    test('точно определяет ключевые города и регионы РФ', () {
      expect(detectRegionByCoordinates(51.77, 55.10)?.code, 'orenburg'); // Оренбург
      expect(detectRegionByCoordinates(51.23, 58.56)?.code, 'orenburg'); // Орск
      expect(detectRegionByCoordinates(56.01, 92.85)?.code, 'krasnoyarsk'); // Красноярск
      expect(detectRegionByCoordinates(53.72, 91.43)?.code, 'khakassia'); // Абакан
      expect(detectRegionByCoordinates(55.7558, 37.6173)?.code, 'moscow'); // Москва
      expect(detectRegionByCoordinates(55.08, 38.78)?.code, 'moscow_oblast'); // Коломна
      expect(detectRegionByCoordinates(59.934, 30.335)?.code, 'spb'); // Санкт-Петербург
      expect(detectRegionByCoordinates(60.71, 28.75)?.code, 'leningrad'); // Выборг
      expect(detectRegionByCoordinates(55.79, 49.12)?.code, 'tatarstan'); // Казань
      expect(detectRegionByCoordinates(56.84, 60.60)?.code, 'sverdlovsk'); // Екатеринбург
      expect(detectRegionByCoordinates(43.12, 131.89)?.code, 'primorye'); // Владивосток
      expect(detectRegionByCoordinates(54.71, 20.51)?.code, 'kaliningrad'); // Калининград
      expect(detectRegionByCoordinates(66.50, -173.0)?.code, 'chukotka'); // Чукотка за 180°
    });

    test('возвращает null для координат вне РФ', () {
      expect(detectRegionByCoordinates(51.5074, -0.1278), isNull); // Лондон
      expect(detectRegionByCoordinates(0.0, 0.0), isNull);
    });
  });

  group('Поиск по регионам', () {
    test('ищет без учёта регистра, ё/е и по федеральному округу', () {
      final oren = searchRegions('оренбург');
      expect(oren.first.code, 'orenburg');

      final kem = searchRegions('кёмеровская');
      expect(kem.any((r) => r.code == 'kemerovo'), isTrue);

      final pfo = searchRegions('приволжский');
      expect(pfo.length, 14);
      expect(pfo.any((r) => r.code == 'orenburg'), isTrue);

      expect(searchRegions('несуществующийрегион123'), isEmpty);
    });
  });

  group('БД v14 и хранение выбранного/домашнего региона', () {
    test('миграция v14 загружает все 85 регионов, RegionPrefs разделяет выбранный и домашний регион', () async {
      final schema = await File('assets/db/schema.sql').readAsString();
      final appDb = await AppDatabase.openWith(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        loadSchema: () async => schema,
      );
      try {
        final rows = await appDb.db.rawQuery('SELECT COUNT(*) AS c FROM regions');
        expect((rows.first['c'] as num).toInt(), 85);

        expect(await RegionPrefs.isOnboarded(appDb.db), isFalse);
        expect((await RegionPrefs.loadSelected(appDb.db)).code, 'khakassia');
        expect(await RegionPrefs.loadHome(appDb.db), isNull);

        final oren = regionByCode('orenburg');
        await RegionPrefs.saveSelected(appDb.db, oren);
        await RegionPrefs.markOnboarded(appDb.db);

        expect(await RegionPrefs.isOnboarded(appDb.db), isTrue);
        expect((await RegionPrefs.loadSelected(appDb.db)).code, 'orenburg');
        expect((await RegionPrefs.loadHome(appDb.db))?.code, 'orenburg');

        // При переключении на другой регион домашний остаётся прежним (задел под RuStore Pay).
        await RegionPrefs.saveSelected(appDb.db, regionByCode('tatarstan'));
        expect((await RegionPrefs.loadSelected(appDb.db)).code, 'tatarstan');
        expect((await RegionPrefs.loadHome(appDb.db))?.code, 'orenburg');
      } finally {
        await appDb.db.close();
      }
    });
  });

  group('Офлайн-подложки и стиль без внешних URL', () {
    test('style_offline.json не содержит внешних URL и подставляет скачанную .pmtiles региона', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final tpl = await rootBundle.loadString('assets/map/style_offline.json');
      expect(tpl.contains('http://'), isFalse);
      expect(tpl.contains('https://'), isFalse);

      final filled = fillStyleTemplate(
        tpl,
        pmtilesPath: '/data/user/0/ru.mojnavigator/app_flutter/packs/orenburg.pmtiles',
        glyphsDir: '/data/user/0/ru.mojnavigator/app_flutter/glyphs',
      );
      expect(filled.contains('pmtiles://file:///data/user/0/ru.mojnavigator/app_flutter/packs/orenburg.pmtiles'), isTrue);
      expect(filled.contains('http://'), isFalse);
      expect(filled.contains('https://'), isFalse);
    });
  });

  group('UI выбора региона', () {
    testWidgets('поиск находит Оренбургскую область, кнопка GPS возвращает найденный регион', (tester) async {
      Region? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  picked = await Navigator.of(ctx).push<Region>(
                    MaterialPageRoute<Region>(
                      builder: (_) => RegionPickerScreen(
                        current: regionByCode('khakassia'),
                        gpsDetector: () async => GpsRegionResult(region: regionByCode('orenburg')),
                      ),
                    ),
                  );
                },
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Оренбург');
      await tester.pumpAndSettle();
      expect(find.text('Оренбургская область'), findsOneWidget);

      await tester.tap(find.text('Определить мой регион по GPS'));
      await tester.pumpAndSettle();
      expect(picked?.code, 'orenburg');
    });
  });
}
