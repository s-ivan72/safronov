import 'dart:convert';
import 'package:moj_navigator/features/fishing/my_places_screen.dart';
import 'package:moj_navigator/features/huts/user_hut.dart';
import 'package:moj_navigator/features/map/sat_area.dart';
import 'package:moj_navigator/features/packs/region_data.dart';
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
      expect(await v2.db.getVersion(), AppDatabase.schemaVersion);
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

  group('v0.2.3', () {
    test('миграция 2->3: избранное и мои избушки (pending)', () async {
      final db = await _openMem();
      final repo = FishingRepository(db);
      final id = await repo.add(const FishingSpot(
          name: 'Яма', lat: 53.1, lon: 91.2, waterBody: 'Абакан', favorite: true, species: ['хариус']));
      final s = (await repo.byId(id))!;
      expect(s.favorite, isTrue);
      expect(s.waterBody, 'Абакан');
      final huts = UserHutRepository(db);
      await huts.add(const UserHut(name: 'Зимовьё', note: 'печка', lat: 53.2, lon: 90.1));
      final all = await huts.all();
      expect(all.single.syncStatus, 'pending');
      expect(await huts.pendingCount(), 1);
    });

    test('резервная копия мест: экспорт/импорт без повторов', () async {
      final db = await AppDatabase.openWith(
          factory: databaseFactoryFfi, path: '${Directory.systemTemp.createTempSync().path}/a.db', loadSchema: _schema);
      final repo = FishingRepository(db);
      await repo.add(const FishingSpot(name: 'Плёс', lat: 52.5, lon: 89.9, favorite: true));
      final json = jsonEncode({'spots': [for (final s in await repo.all()) s.toJson()]});
      expect(await importSpots(json, repo), 0);
      final db2 = await AppDatabase.openWith(
          factory: databaseFactoryFfi, path: '${Directory.systemTemp.createTempSync().path}/b.db', loadSchema: _schema);
      final repo2 = FishingRepository(db2);
      expect(await importSpots(json, repo2), 1);
      expect((await repo2.all()).single.favorite, isTrue);
    });

    test('офлайн-поиск: Большой Пит, ё/е, порядок', () {
      final all = [
        const NamedPlace('Малый Пит', 'river', 59.0, 93.0),
        const NamedPlace('Большой Пит', 'river', 59.16, 93.6),
        const NamedPlace('Питерка', 'village', 55.0, 92.0),
        const NamedPlace('Озёрное', 'village', 53.0, 91.0),
      ];
      expect(searchNames(all, 'большой пит').first.name, 'Большой Пит');
      expect(searchNames(all, 'пит').first.name, 'Питерка');
      expect(searchNames(all, 'пит').length, 3);
      expect(searchNames(all, 'озерное').single.name, 'Озёрное');
      expect(searchNames(all, 'bolshoi pit').first.name, 'Большой Пит');
      expect(searchNames(all, ''), isEmpty);
      final d = RegionData.parse('{"names":[["Абакан","river",53.7,91.4]],"huts":[{"name":"Приют","kind":"alpine_hut","lat":51.4,"lon":86.8,"near_river":true,"river_dist_m":96}]}');
      expect(d.names.single.kindRu, 'река');
      expect(d.huts.single.riverDistM, 96);
    });

    test('гибрид: спутник под линиями, без заливок; без пакета — схема', () {
      final tpl = File('assets/map/style_offline.json').readAsStringSync();
      final base = fillStyleTemplate(tpl, pmtilesPath: '/p/k.pmtiles', glyphsDir: '/g');
      expect(applyMapMode(base, MapMode.hybrid), base);
      final h = jsonDecode(applyMapMode(base, MapMode.hybrid, satPmtiles: '/p/s.pmtiles', satAreaDir: '/a'))
          as Map<String, dynamic>;
      final ids = [for (final l in h['layers'] as List) l['id']];
      expect(ids.take(3), ['background', 'satellite', 'satellite-area']);
      expect(ids, contains('roads_major'));
      expect(ids, contains('places_locality'));
      expect(ids, isNot(contains('landcover')));
      expect((h['sources'] as Map)['sat']['url'], 'pmtiles://file:///p/s.pmtiles');
      final sat = jsonDecode(applyMapMode(base, MapMode.satellite, satPmtiles: '/p/s.pmtiles')) as Map;
      expect((sat['layers'] as List).length, 2);
    });

    test('тайлы области z13-14', () {
      final t = tilesForBBox(53.70, 91.40, 53.75, 91.48, 13);
      expect(t, isNotEmpty);
      expect(t.every((e) => e.$1 == 13), isTrue);
      expect(tilesForBBox(53.70, 91.40, 53.75, 91.48, 14).length, greaterThanOrEqualTo(t.length));
    });
  });
}
