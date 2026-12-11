import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/core/geo/bearing.dart';
import 'package:moj_navigator/features/packs/pack_manifest.dart';
import 'package:moj_navigator/app/regions.dart';
import 'package:moj_navigator/core/db/app_database.dart';
import 'package:moj_navigator/core/geo/geo_utils.dart';
import 'package:moj_navigator/features/hunting_grounds/hunting_ground_repository.dart';
import 'package:moj_navigator/core/geo/seasons.dart';
import 'package:moj_navigator/features/fishing/fishing_repository.dart';
import 'package:moj_navigator/features/fishing/fishing_spot.dart';
import 'package:moj_navigator/features/map/offline_style.dart';
import 'package:moj_navigator/features/salt_licks/salt_lick.dart';
import 'package:moj_navigator/features/salt_licks/salt_lick_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<String> _schema() async => File('assets/db/schema.sql').readAsString();

Future<AppDatabase> _openMem() => AppDatabase.openWith(
  factory: databaseFactoryFfi,
  path: inMemoryDatabasePath,
  loadSchema: _schema,
);

void main() {
  sqfliteFfiInit();

  group('Солонцы (БД)', () {
    test('добавить, прочитать, изменить, удалить', () async {
      final db = await _openMem();
      final repo = SaltLickRepository(db);
      final id = await repo.add(const SaltLick(name: 'У ручья', note: 'соль 10 кг', lat: 53.1, lon: 90.2));
      var s = await repo.byId(id);
      expect(s!.name, 'У ручья');
      expect(s.note, 'соль 10 кг');
      expect(s.lat, 53.1);
      await repo.update(SaltLick(id: id, name: 'Старый солонец', lat: 53.2, lon: 90.3));
      s = await repo.byId(id);
      expect(s!.name, 'Старый солонец');
      expect(s.note, isNull);
      expect(s.lon, 90.3);
      expect(s.updatedAt, isNotNull);
      expect((await repo.all()).length, 1);
      await repo.delete(id);
      expect(await repo.byId(id), isNull);
      expect(await repo.all(), isEmpty);
      await db.db.close();
    });

    test('точка для карты: GeoJSON с подписью', () {
      final f = const SaltLick(id: 7, name: 'Солонец', lat: 53, lon: 90).toFeature();
      expect(f['id'], 7);
      expect((f['geometry'] as Map)['coordinates'], [90, 53]);
      expect((f['properties'] as Map)['label'], 'Солонец');
    });
  });

  group('Рыбалка (БД)', () {
    test('добавить с рыбой и сезонами, изменить, удалить', () async {
      final db = await _openMem();
      final repo = FishingRepository(db);
      final id = await repo.add(const FishingSpot(
        name: 'Енисей, яма',
        lat: 53.7,
        lon: 91.4,
        species: ['хариус', 'ленок'],
        seasons: {Season.summer, Season.autumn},
      ));
      var s = await repo.byId(id);
      expect(s!.species, ['хариус', 'ленок']);
      expect(s.seasons, {Season.summer, Season.autumn});
      final row = (await db.db.query('fishing_spots', where: 'id = ?', whereArgs: [id])).single;
      expect(row['season_months'], '6,7,8,9,10,11');
      expect(row['user_added'], 1);
      await repo.update(FishingSpot(id: id, name: 'Абакан', lat: 53.7, lon: 91.4, species: const ['щука'], note: 'с лодки'));
      s = await repo.byId(id);
      expect(s!.name, 'Абакан');
      expect(s.species, ['щука']);
      expect(s.allYear, isTrue);
      expect(s.note, 'с лодки');
      await repo.delete(id);
      expect(await repo.all(), isEmpty);
      await db.db.close();
    });
  });

  group('Сезоны и фильтр', () {
    test('сезон по дате', () {
      expect(Season.ofDate(DateTime(2026, 12, 11)), Season.winter);
      expect(Season.ofDate(DateTime(2026, 2, 28)), Season.winter);
      expect(Season.ofDate(DateTime(2026, 3, 1)), Season.spring);
      expect(Season.ofDate(DateTime(2026, 7, 15)), Season.summer);
      expect(Season.ofDate(DateTime(2026, 11, 30)), Season.autumn);
    });

    const winter = FishingSpot(name: 'Зимнее', lat: 0, lon: 0, species: ['налим'], seasons: {Season.winter});
    const summer = FishingSpot(name: 'Летнее', lat: 0, lon: 0, species: ['хариус', 'ленок'], seasons: {Season.summer});
    const allYear = FishingSpot(name: 'Круглый год', lat: 0, lon: 0, species: ['щука']);
    final spots = [winter, summer, allYear];
    final december = DateTime(2026, 12, 11);

    test('только текущий сезон (по умолчанию включено)', () {
      final r = const FishingFilter().apply(spots, december);
      expect(r.map((s) => s.name), ['Зимнее', 'Круглый год']);
    });

    test('все сезоны', () {
      final r = const FishingFilter(onlyCurrentSeason: false).apply(spots, december);
      expect(r.length, 3);
    });

    test('по рыбе', () {
      final r = const FishingFilter(onlyCurrentSeason: false, fish: {'ленок', 'щука'}).apply(spots, december);
      expect(r.map((s) => s.name), ['Летнее', 'Круглый год']);
      final r2 = const FishingFilter(fish: {'хариус'}).apply(spots, DateTime(2026, 7, 1));
      expect(r2.map((s) => s.name), ['Летнее']);
    });
  });

  group('Миграция БД 1 -> 2', () {
    test('старые данные сохраняются, новые поля и регионы появляются', () async {
      final dir = await Directory.systemTemp.createTemp('mn');
      final path = '${dir.path}/t.db';
      final v1 = await AppDatabase.openWith(factory: databaseFactoryFfi, path: path, loadSchema: _schema, version: 1);
      await v1.db.insert('ice_water_observations', {
        'kind': 'ice_thickness_cm', 'value': 40, 'observed_at': '2026-12-01', 'created_at': '2026-12-01',
      });
      await v1.db.insert('salt_licks', {'name': 'старый', 'lat': 53, 'lon': 90, 'created_at': '2026-12-01'});
      expect((await v1.db.rawQuery('PRAGMA table_info(fishing_spots)')).any((r) => r['name'] == 'seasons'), isFalse);
      await v1.db.close();

      final v2 = await AppDatabase.openWith(factory: databaseFactoryFfi, path: path, loadSchema: _schema);
      expect(await v2.db.getVersion(), 2);
      expect((await v2.db.query('ice_water_observations')).length, 1);
      expect((await SaltLickRepository(v2).all()).single.name, 'старый');
      expect((await v2.db.rawQuery('PRAGMA table_info(fishing_spots)')).any((r) => r['name'] == 'seasons'), isTrue);
      final codes = (await v2.db.query('regions')).map((r) => r['code']).toSet();
      expect(codes, containsAll(kRegions.map((r) => r.code)));
      await FishingRepository(v2).add(const FishingSpot(name: 'новое', lat: 1, lon: 2, seasons: {Season.winter}));
      expect((await FishingRepository(v2).all()).single.seasons, {Season.winter});
      await v2.db.close();
      await dir.delete(recursive: true);
    });
  });

  group('SQLite без R-tree и FTS5 (как на Android)', () {
    test('база создаётся, солонцы, рыбалка и угодья пишутся и удаляются', () async {
      final db = await AppDatabase.openWith(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
        loadSchema: () async => (await _schema())
            .replaceAll('USING rtree', 'USING rtree_missing')
            .replaceAll('USING fts5', 'USING fts5_missing'),
      );
      expect(await AppDatabase.tableExists(db.db, 'salt_licks_rtree'), isFalse);
      expect(await AppDatabase.tableExists(db.db, 'names_fts'), isFalse);
      final sl = SaltLickRepository(db);
      final id = await sl.add(const SaltLick(name: 'a', lat: 1, lon: 2));
      await sl.update(SaltLick(id: id, name: 'b', lat: 1, lon: 2));
      await sl.delete(id);
      final fr = FishingRepository(db);
      await fr.delete(await fr.add(const FishingSpot(name: 'c', lat: 1, lon: 2)));
      final hg = HuntingGroundRepository(db);
      await hg.importFeatureCollection('khakassia', {
        'features': [
          {
            'properties': {'name': 'Угодье'},
            'geometry': {
              'type': 'Polygon',
              'coordinates': [[[90.0, 53.0], [90.5, 53.0], [90.5, 53.5], [90.0, 53.0]]],
            },
          },
        ],
      });
      expect((await hg.byRegion('khakassia')).single.name, 'Угодье');
      expect((await hg.inBBox(const BBox(90.2, 53.1, 90.3, 53.2))).length, 1);
      expect((await hg.inBBox(const BBox(80, 40, 81, 41))), isEmpty);
      await db.db.delete('hunting_grounds');
      await db.db.close();
    });

    test('в schema.sql нет кусков из одних комментариев', () {
      final parts = AppDatabase.splitSchema(File('assets/db/schema.sql').readAsStringSync());
      for (final p in parts) {
        expect(p.split('\n').any((l) => l.trim().isNotEmpty && !l.trim().startsWith('--')), isTrue, reason: p);
      }
    });
  });

  group('Офлайн-карта', () {
    test('в APK только обзорная карта (лёгкий APK)', () {
      final o = File('assets/packs/overview.pmtiles');
      expect(o.existsSync(), isTrue);
      expect(o.lengthSync(), greaterThan(1000000));
      expect(o.lengthSync(), lessThan(20 * 1024 * 1024));
      final others = Directory('assets/packs')
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.pmtiles') && !f.path.endsWith('overview.pmtiles'));
      expect(others, isEmpty);
      expect(kRegions.first.code, 'khakassia');
    });

    test('manifest пакетов: разбор и поиск', () {
      final m = PackManifest.parse('''{"version":"20261211","packs":[
        {"region":"khakassia","layer":"basemap","file":"khakassia.pmtiles","size":22831659,
         "sha256":"E4B3","url":"https://x/khakassia.pmtiles"},
        {"region":"tyva","layer":"valhalla","file":"valhalla_tyva.tar","size":5,"sha256":"aa","url":"u"},
        {"region":"tyva","layer":"unknown","file":"x","size":1,"sha256":"bb","url":"u"}]}''');
      expect(m.version, '20261211');
      expect(m.items.length, 2);
      expect(m.find('khakassia', PackLayer.basemap)!.sha256, 'e4b3');
      expect(m.find('tyva', PackLayer.valhalla)!.file, 'valhalla_tyva.tar');
      expect(m.find('tyva', PackLayer.basemap), isNull);
      expect(formatBytes(22831659), '21,8 МБ');
      for (final r in kRegions) {
        expect(r.packFile.endsWith('.pmtiles'), isTrue);
      }
    });

    test('расстояние и азимут по прямой', () {
      // Абакан -> Красноярск: около 275 км на север-северо-восток.
      final d = distanceKm(53.72, 91.43, 56.01, 92.87);
      expect(d, inInclusiveRange(270, 280));
      final b = bearingDeg(53.72, 91.43, 56.01, 92.87);
      expect(b, inInclusiveRange(15, 25));
      expect(compassRu(b), 'С');
      expect(compassRu(225), 'ЮЗ');
      expect(straightLineText(53.72, 91.43, 53.72, 91.44), contains('м, азимут 90° (В)'));
      expect(durationRu(5100), '1 ч 25 мин');
    });

    test('стиль без адресов в интернете, шрифты на месте', () {
      final tpl = File('assets/map/style_offline.json').readAsStringSync();
      final s = fillStyleTemplate(tpl, pmtilesPath: '/data/p/khakassia.pmtiles', glyphsDir: '/data/g');
      expect(s.contains('http://'), isFalse);
      expect(s.contains('https://'), isFalse);
      expect(s.contains('"pmtiles://file:///data/p/khakassia.pmtiles"'), isTrue);
      expect(s.contains('"file:///data/g/{fontstack}/{range}.pbf"'), isTrue);
      expect(s.contains('"sprite"'), isFalse);
      final fonts = RegExp(r'NotoSans(Regular|Medium|Italic)').allMatches(s).map((m) => m.group(0)).toSet();
      for (final font in fonts) {
        for (final range in kGlyphRanges) {
          expect(File('assets/glyphs/$font/$range.pbf').existsSync(), isTrue, reason: '$font $range');
        }
      }
    });
  });
}
