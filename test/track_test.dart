import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:moj_navigator/core/db/app_database.dart';
import 'package:moj_navigator/core/geo/track_math.dart';
import 'package:moj_navigator/app/regions.dart';
import 'package:moj_navigator/features/map/compass_math.dart';
import 'package:moj_navigator/features/map/downloaded_areas.dart';
import 'package:moj_navigator/features/track/track_recorder.dart';
import 'package:moj_navigator/features/track/track_repository.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<String> _schema() async => File('assets/db/schema.sql').readAsStringSync();

Position _pos(double lat, double lon, {double acc = 5, int sec = 0, double speed = 0, double heading = 0}) => Position(
      latitude: lat,
      longitude: lon,
      timestamp: DateTime(2026, 12, 13, 10, 0, sec),
      accuracy: acc,
      altitude: 250,
      altitudeAccuracy: 1,
      heading: heading,
      headingAccuracy: 1,
      speed: speed,
      speedAccuracy: 1,
    );

void main() {
  sqfliteFfiInit();

  group('азимут и расстояние', () {
    test('на восток от точки: азимут 90 В', () {
      const a = GeoPt(53.0, 90.0);
      const b = GeoPt(53.0, 90.05);
      expect(azimuth(a, b), closeTo(90, 0.5));
      final t = azimuthDistanceRu(a, b);
      expect(t, startsWith('азимут 90° В, '));
      expect(t, endsWith(' км'));
    });
    test('юго-восток и километры с запятой', () {
      const a = GeoPt(53.0, 90.0);
      const b = GeoPt(52.97, 90.05);
      final t = azimuthDistanceRu(a, b);
      expect(t, matches(RegExp(r'^азимут \d+° ЮВ, \d,\d км$')));
    });
    test('расстояние простыми словами', () {
      expect(distanceTextRu(850), '850 м');
      expect(distanceTextRu(4200), '4,2 км');
      expect(distanceTextRu(123000), '123 км');
    });
  });

  group('курс по ходу', () {
    test('медленнее 3 км/ч курс не меняется', () {
      expect(courseFromMotion(speedMps: 0.5, headingDeg: 200, lastCourse: 45), 45);
      expect(courseFromMotion(speedMps: 0.5, headingDeg: 200, lastCourse: null), isNull);
    });
    test('быстрее 3 км/ч берём курс датчика', () {
      expect(courseFromMotion(speedMps: 1.2, headingDeg: 200, lastCourse: 45), 200);
      expect(courseFromMotion(speedMps: 1.2, headingDeg: 365, lastCourse: 45), 5);
    });
    test('курс без значения (-1) игнорируется', () {
      expect(courseFromMotion(speedMps: 5, headingDeg: -1, lastCourse: 10), 10);
    });
    test('курс и скорость по двум точкам', () {
      const a = GeoPt(53.0, 90.0);
      const b = GeoPt(53.001, 90.0); // ~111 м на север
      final t0 = DateTime(2026, 1, 1, 10);
      final d = deriveMotion(a, t0, b, t0.add(const Duration(seconds: 20)))!;
      expect(d.courseDeg, closeTo(0, 0.5));
      expect(d.speedMps, closeTo(5.5, 0.3));
      expect(deriveMotion(a, t0, const GeoPt(53.000005, 90.0), t0.add(const Duration(seconds: 5))), isNull);
      expect(deriveMotion(a, t0, b, t0), isNull);
    });
    test('сглаживание курса не ломает переход через север', () {
      final s = smoothHeading(350, 10, k: 0.5);
      expect(s > 350 || s < 10, isTrue);
    });
  });

  group('возврат по треку', () {
    const path = [GeoPt(53.0, 90.0), GeoPt(53.01, 90.0), GeoPt(53.02, 90.0)];
    test('длина ломаной', () {
      expect(pathLengthM(path), closeTo(2223, 15));
    });
    test('сколько осталось от ближайшей точки', () {
      final p = progressAlong(path, const GeoPt(53.0101, 90.0))!;
      expect(p.nearestIndex, 1);
      expect(p.remainingM, closeTo(1112, 10));
      expect(p.offPathM, lessThan(20));
      expect(p.totalM, closeTo(p.offPathM + p.remainingM, 0.001));
    });
    test('пустая линия', () {
      expect(progressAlong(const [], const GeoPt(0, 0)), isNull);
    });
  });

  group('GPX', () {
    test('в файле есть точки, высота, время и экранирование имени', () {
      final g = gpxFromTrack('Тропа <1> & "2"', [
        GpxPoint(53.1, 90.2, ele: 300.55, time: DateTime.utc(2026, 12, 13, 3, 0)),
        const GpxPoint(53.2, 90.3),
      ]);
      expect(g, contains('<gpx version="1.1"'));
      expect(g, contains('<name>Тропа &lt;1&gt; &amp; &quot;2&quot;</name>'));
      expect(g, contains('<trkpt lat="53.100000" lon="90.200000"><ele>300.6</ele><time>2026-12-13T03:00:00.000Z</time></trkpt>'));
      expect('<trkpt'.allMatches(g).length, 2);
    });
    test('название трека по умолчанию', () {
      expect(defaultTrackName(DateTime(2026, 12, 3, 9, 5)), 'Трек 03.12.2026 09:05');
    });
  });

  group('скачанные области', () {
    test('GeoJSON: прямоугольник региона с замкнутым контуром', () {
      final r = kRegions.first;
      final fc = downloadedAreasGeoJson([DownloadedArea(r, {'карта', 'дороги'})]);
      final f = (fc['features'] as List).single as Map;
      expect((f['properties'] as Map)['name'], r.nameRu);
      final ring = ((f['geometry'] as Map)['coordinates'] as List).first as List;
      expect(ring.length, 5);
      expect(ring.first, ring.last);
    });
    test('нет скачанного: пустой набор', () {
      expect((downloadedAreasGeoJson(const [])['features'] as List), isEmpty);
    });
  });

  group('миграция 13 и запись трека', () {
    test('база v12 получает новые поля треков, старые треки сохраняются', () async {
      final dir = await Directory.systemTemp.createTemp('mn');
      final path = '${dir.path}/t.db';
      final v12 = await AppDatabase.openWith(factory: databaseFactoryFfi, path: path, loadSchema: _schema, version: 12);
      await v12.db.insert('tracks', {'name': 'старый', 'started_at': '2026-12-01T10:00:00', 'ended_at': '2026-12-01T11:00:00'});
      expect((await v12.db.rawQuery('PRAGMA table_info(tracks)')).any((r) => r['name'] == 'distance_m'), isFalse);
      await v12.db.close();
      final v13 = await AppDatabase.openWith(factory: databaseFactoryFfi, path: path, loadSchema: _schema);
      expect(await v13.db.getVersion(), AppDatabase.schemaVersion);
      final cols = (await v13.db.rawQuery('PRAGMA table_info(tracks)')).map((r) => r['name']).toSet();
      expect(cols, containsAll(['distance_m', 'points_count']));
      final pcols = (await v13.db.rawQuery('PRAGMA table_info(track_points)')).map((r) => r['name']).toSet();
      expect(pcols, containsAll(['ele', 'speed']));
      final all = await TrackRepository(v13).all();
      expect(all.single.name, 'старый');
      expect(all.single.interrupted, isFalse);
      await v13.db.close();
      await dir.delete(recursive: true);
    });

    test('повторная миграция не падает', () async {
      final db = await AppDatabase.openWith(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath, loadSchema: _schema);
      await migrateTracksToV13(db.db);
      await migrateTracksToV13(db.db);
      await db.db.close();
    });

    test('запись: точки, пропуск неточных и близких, пауза, продолжение, остановка', () async {
      final db = await AppDatabase.openWith(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath, loadSchema: _schema);
      final repo = TrackRepository(db);
      final ctl = StreamController<Position>.broadcast();
      final rec = TrackRecorder(repo: repo, positions: () => ctl.stream, now: () => DateTime(2026, 12, 13, 10, 0, 0));
      expect(await rec.start(skipAccessCheck: true), RecStart.ok);
      expect(rec.state, RecState.recording);
      rec.onPosition(_pos(53.0, 90.0, sec: 1));
      rec.onPosition(_pos(53.0, 90.00001, sec: 2)); // ~0,7 м: слишком близко
      rec.onPosition(_pos(53.5, 90.5, acc: 200, sec: 3)); // неточная точка
      rec.onPosition(_pos(53.001, 90.0, sec: 4));
      expect(rec.snapshot.value.points, 2);
      expect(rec.snapshot.value.distanceM, closeTo(111, 3));
      await rec.pause();
      expect(rec.state, RecState.paused);
      rec.onPosition(_pos(53.002, 90.0, sec: 5)); // на паузе не пишется
      expect(rec.snapshot.value.points, 2);
      await rec.resume();
      rec.onPosition(_pos(53.003, 90.0, sec: 6));
      final id = await rec.stop();
      expect(id, isNotNull);
      expect(rec.state, RecState.idle);
      final info = (await repo.byId(id!))!;
      expect(info.interrupted, isFalse);
      expect(info.pointsCount, 3);
      // после паузы прыжок 111 м -> 333 м не считаем пройденным путём: от 53.001 до 53.003 нет, т.к. последняя точка сброшена
      expect(info.distanceM, closeTo(111, 3));
      final pts = await repo.points(id);
      expect(pts.map((p) => p.seq), [0, 1, 2]);
      expect(pts.first.ele, 250);
      await ctl.close();
      await db.db.close();
    });

    test('слишком короткий трек удаляется, список и удаление работают', () async {
      final db = await AppDatabase.openWith(
        factory: databaseFactoryFfi, path: inMemoryDatabasePath, loadSchema: _schema);
      final repo = TrackRepository(db);
      final ctl = StreamController<Position>.broadcast();
      final rec = TrackRecorder(repo: repo, positions: () => ctl.stream);
      await rec.start(skipAccessCheck: true);
      rec.onPosition(_pos(53.0, 90.0));
      expect(await rec.stop(), isNull);
      expect(await repo.all(), isEmpty);
      final id = await repo.create('Ручной', DateTime(2026, 12, 13));
      await repo.addPoints(id, 0, [
        TrackPt(seq: 0, lat: 1, lon: 2, time: DateTime(2026, 12, 13)),
        TrackPt(seq: 1, lat: 1.1, lon: 2, time: DateTime(2026, 12, 13)),
      ], distanceM: 11000);
      expect((await repo.all()).single.distanceM, 11000);
      await repo.rename(id, 'Новое имя');
      expect((await repo.byId(id))!.name, 'Новое имя');
      await repo.delete(id);
      expect(await repo.all(), isEmpty);
      expect(await repo.points(id), isEmpty);
      await ctl.close();
      await db.db.close();
    });
  });
}
