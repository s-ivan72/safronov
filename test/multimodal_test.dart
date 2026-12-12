import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/features/routing/multimodal/multimodal_route.dart';

void main() {
  group('Этап «без дороги»', () {
    test('на север: азимут 0, 1 градус широты около 111 км', () {
      final s = RouteStage.offRoad(
        fromLat: 56.0,
        fromLon: 92.0,
        toLat: 57.0,
        toLon: 92.0,
      );
      expect(s.mode, TravelMode.offRoad);
      expect(s.bearingDeg, closeTo(0, 1e-6));
      expect(s.distanceM, closeTo(111195, 50));
      // 2 км/ч по умолчанию
      expect(s.durationS, closeTo(s.distanceM / 1000 / 2 * 3600, 1e-6));
      expect(s.geometry.first, [92.0, 56.0]);
      expect(s.geometry.last, [92.0, 57.0]);
      expect(s.note, contains('азимут 0°'));
    });

    test('на восток и на юго-запад', () {
      final e = RouteStage.offRoad(fromLat: 0, fromLon: 0, toLat: 0, toLon: 1);
      expect(e.bearingDeg, closeTo(90, 1e-6));
      final sw = RouteStage.offRoad(
        fromLat: 56.0,
        fromLon: 92.0,
        toLat: 55.99,
        toLon: 91.98,
      );
      expect(sw.bearingDeg!, inInclusiveRange(225 - 20, 225 + 20));
      expect(sw.note, contains('(ЮЗ)'));
    });

    test('своя скорость', () {
      final s = RouteStage.offRoad(
        fromLat: 0,
        fromLon: 0,
        toLat: 0,
        toLon: 0.01,
        speeds: const DefaultSpeeds(offRoadKmh: 1),
      );
      expect(s.durationS, closeTo(s.distanceM * 3.6, 1e-6));
    });
  });

  group('Мультимодальный маршрут', () {
    RouteStage st(TravelMode m, double km, {double? kmh}) {
      final d = km * 1000;
      return RouteStage(
        mode: m,
        distanceM: d,
        durationS: kmh == null
            ? const DefaultSpeeds().secondsFor(m, d)
            : d / 1000 / kmh * 3600,
        geometry: const [
          [92.0, 56.0],
          [92.1, 56.1],
        ],
      );
    }

    test('машина → паром → лодка → пешком: суммы и строки', () {
      final r = MultimodalRoute([
        st(TravelMode.car, 350, kmh: 70),
        st(TravelMode.ferry, 1.5),
        st(TravelMode.boat, 120),
        st(TravelMode.foot, 3.2),
      ]);
      expect(r.totalDistanceM, closeTo(474700, 1e-6));
      expect(
        r.totalDurationS,
        closeTo(5 * 3600 + 1.5 / 10 * 3600 + 8 * 3600 + 3.2 / 4 * 3600, 1e-6),
      );
      final lines = r.summaryLinesRu();
      expect(lines.first, 'Машина: 350 км, 5 ч 0 мин');
      expect(lines[3], 'Пешком: 3,2 км, 48 мин');
      expect(lines.last, startsWith('Всего: 475 км'));
    });

    test('пропуск этапов разрешён (нет лодки и парома)', () {
      final r = MultimodalRoute([
        st(TravelMode.car, 10),
        st(TravelMode.foot, 1),
      ]);
      expect(r.modes, [TravelMode.car, TravelMode.foot]);
    });

    test('повтор одного способа подряд разрешён', () {
      final r = MultimodalRoute([
        st(TravelMode.ferry, 1),
        st(TravelMode.ferry, 2),
      ]);
      expect(r.stages.length, 2);
    });

    test('обратный порядок запрещён, пустой маршрут запрещён', () {
      expect(
        () => MultimodalRoute([st(TravelMode.foot, 1), st(TravelMode.car, 1)]),
        throwsArgumentError,
      );
      expect(() => MultimodalRoute([]), throwsArgumentError);
    });

    test('этап с одной точкой или отрицательным расстоянием запрещён', () {
      expect(
        () => RouteStage(
          mode: TravelMode.car,
          distanceM: 1,
          durationS: 1,
          geometry: const [
            [1.0, 2.0],
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => RouteStage(
          mode: TravelMode.car,
          distanceM: -1,
          durationS: 1,
          geometry: const [
            [1.0, 2.0],
            [1.0, 3.0],
          ],
        ),
        throwsArgumentError,
      );
    });

    test('GeoJSON: по линии на этап, со способом', () {
      final r = MultimodalRoute([
        st(TravelMode.car, 10),
        st(TravelMode.boat, 5),
      ]);
      final fc = r.toGeoJson();
      final f = fc['features'] as List;
      expect(f.length, 2);
      expect((f[1] as Map)['properties']['mode'], 'boat');
    });
  });

  group('Тег duration у паромов OSM', () {
    test('форматы', () {
      expect(parseOsmDuration('00:20'), 1200);
      expect(parseOsmDuration('1:05:30'), 3930);
      expect(parseOsmDuration('45'), 2700);
      expect(parseOsmDuration('20 min'), isNull);
      expect(parseOsmDuration('1:75'), isNull);
      expect(parseOsmDuration(null), isNull);
    });
  });

  test('расстояние по-русски', () {
    expect(distanceRu(850), '850 м');
    expect(distanceRu(3240), '3,2 км');
    expect(distanceRu(350400), '350 км');
  });
}
