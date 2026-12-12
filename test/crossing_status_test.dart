import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/app/ru_localizations.dart';
import 'package:moj_navigator/features/crossings/crossing_catalog.dart';
import 'package:moj_navigator/features/crossings/crossing_marks.dart';
import 'package:moj_navigator/features/crossings/crossing_status.dart';
import 'package:moj_navigator/features/routing/multimodal/multimodal_route.dart';
import 'package:moj_navigator/features/routing/multimodal/road_route.dart';

/// Дорога с паромом через меридиан 90.0; если середина парома исключена — объезд по мосту (+20 км).
class _FerryRoad implements RoadRouter {
  final excl = <List<List<List<double>>>>[];
  @override
  Future<RoadRoute> route(
    LatLon a,
    LatLon b,
    RoadProfile p, {
    List<List<List<double>>> excludePolygons = const [],
  }) async {
    excl.add(excludePolygons);
    bool inside(List<List<double>> ring, double lon, double lat) {
      final xs = ring.map((q) => q[0]), ys = ring.map((q) => q[1]);
      return lon >= xs.reduce((x, y) => x < y ? x : y) &&
          lon <= xs.reduce((x, y) => x > y ? x : y) &&
          lat >= ys.reduce((x, y) => x < y ? x : y) &&
          lat <= ys.reduce((x, y) => x > y ? x : y);
    }

    final blocked = excludePolygons.any((r) => inside(r, 90.0, 55.0));
    if (blocked) {
      return RoadRoute([
        RoadPiece(
          ferry: false,
          distanceM: 30000,
          durationS: 1800,
          shape: [
            [89.9, 55.0],
            [90.0, 55.2],
            [90.1, 55.0],
          ],
        ),
      ]);
    }
    return RoadRoute([
      RoadPiece(
        ferry: false,
        distanceM: 5000,
        durationS: 300,
        shape: [
          [89.9, 55.0],
          [89.995, 55.0],
        ],
      ),
      RoadPiece(
        ferry: true,
        distanceM: 600,
        durationS: 216,
        shape: [
          [89.995, 55.0],
          [90.005, 55.0],
        ],
      ),
      RoadPiece(
        ferry: false,
        distanceM: 5000,
        durationS: 300,
        shape: [
          [90.005, 55.0],
          [90.1, 55.0],
        ],
      ),
    ]);
  }
}

class _NoDetour extends _FerryRoad {
  @override
  Future<RoadRoute> route(LatLon a, LatLon b, RoadProfile p, {List<List<List<double>>> excludePolygons = const []}) async {
    if (excludePolygons.isNotEmpty) throw Exception('No path could be found for input');
    return super.route(a, b, p);
  }
}

CrossingEvent _ev(bool open, DateTime? d) => CrossingEvent(
  open: open,
  dateIso: d,
  dateText: d == null ? 'без года' : 'дата',
  source: 'газета',
  url: 'https://x',
  verified: d != null,
);
CrossingMark _mk(bool open, DateTime d) =>
    CrossingMark(crossingKey: 'k', open: open, since: d, createdAt: d);

void main() {
  test('координаты: у всех переправ из набора, метод записан, все «требует проверки»', () {
    final cat = CrossingCatalog.parse(
      File('assets/data/ice_crossings.json').readAsStringSync(),
    );
    final withC = cat.crossings.where((c) => c.lat != null).toList();
    expect(withC.length, 13);
    for (final c in withC) {
      expect(c.coordMethod, contains('OSM'));
      expect(c.coordMethod, contains('Требует проверки'));
      expect(c.lat!, inInclusiveRange(49.0, 60.0));
      expect(c.lon!, inInclusiveRange(80.0, 100.0));
    }
  });

  group('состояние: отметка пользователя новее источника — побеждает', () {
    test('отметка новее', () {
      final s = resolveStatus(
        official: _ev(true, DateTime(2026, 12, 6)),
        mark: _mk(false, DateTime(2026, 12, 10)),
      )!;
      expect(s.open, isFalse);
      expect(s.fromUser, isTrue);
    });
    test('источник новее', () {
      final s = resolveStatus(
        official: _ev(false, DateTime(2026, 4, 3)),
        mark: _mk(true, DateTime(2026, 3, 1)),
      )!;
      expect(s.open, isFalse);
      expect(s.fromUser, isFalse);
    });
    test('у источника нет точной даты — берём отметку', () {
      expect(
        resolveStatus(
          official: _ev(false, null),
          mark: _mk(true, DateTime(2026, 1, 1)),
        )!.fromUser,
        isTrue,
      );
    });
    test('ничего нет', () => expect(resolveStatus(), isNull));
    test('newest: из двух мест берём свежее', () {
      final a = resolveStatus(official: _ev(true, DateTime(2025, 12, 22)));
      final b = resolveStatus(mark: _mk(false, DateTime(2026, 12, 12)));
      expect(newest([a, b])!.open, isFalse);
    });
  });

  group('маршрут и переправы', () {
    KnownCrossing ferry(CrossingStatus? s) => KnownCrossing(
      key: 'osm:t:55,90',
      title: 'Паром Тест',
      points: [
        [89.995, 55.0],
        [90.005, 55.0],
      ],
      status: s,
    );

    test(
      'открытая переправа: используется, в этапе написано состояние',
      () async {
        final g = CrossingGuard(_FerryRoad(), [
          ferry(resolveStatus(official: _ev(true, DateTime(2026, 12, 6)))),
        ]);
        final r = await g.route(
          const LatLon(55, 89.9),
          const LatLon(55, 90.1),
          RoadProfile.car,
        );
        final st = r
            .toStages(RoadProfile.car)
            .firstWhere((s) => s.mode == TravelMode.ferry);
        expect(st.note, 'Паром Тест: открыта с 06.12.2026 (газета)');
        expect(g.avoided, 0);
      },
    );

    test(
      'закрытая (отметка новее источника): объезд, паром не используется',
      () async {
        final road = _FerryRoad();
        final g = CrossingGuard(road, [
          ferry(
            resolveStatus(
              official: _ev(true, DateTime(2026, 12, 6)),
              mark: _mk(false, DateTime(2026, 12, 12)),
            ),
          ),
        ]);
        final r = await g.route(
          const LatLon(55, 89.9),
          const LatLon(55, 90.1),
          RoadProfile.car,
        );
        expect(r.pieces.any((p) => p.ferry), isFalse);
        expect(g.avoided, 1);
        expect(road.excl.last, hasLength(1));
      },
    );

    test('закрытая без объезда: понятная ошибка', () async {
      final g = CrossingGuard(_NoDetour(), [ferry(resolveStatus(mark: _mk(false, DateTime(2026, 12, 12))))]);
      await expectLater(g.route(const LatLon(55, 89.9), const LatLon(55, 90.1), RoadProfile.car),
          throwsA(predicate((e) => '$e'.contains('Объезда закрытой переправы нет'))));
    });

    test('неизвестная переправа: используется с пометкой', () async {
      final g = CrossingGuard(_FerryRoad(), const []);
      final r = await g.route(
        const LatLon(55, 89.9),
        const LatLon(55, 90.1),
        RoadProfile.car,
      );
      expect(
        r.pieces.firstWhere((p) => p.ferry).note,
        'Переправа: состояние неизвестно',
      );
    });

    test('exclude_polygons уходит в запрос Valhalla', () {
      final req = valhallaRequest(
        const LatLon(55, 89.9),
        const LatLon(55, 90.1),
        RoadProfile.car,
        excludePolygons: [
          squareAround([90.0, 55.0]),
        ],
      );
      expect((req['exclude_polygons'] as List).single, hasLength(5));
      expect(
        valhallaRequest(
          const LatLon(55, 89.9),
          const LatLon(55, 90.1),
          RoadProfile.car,
        ).containsKey('exclude_polygons'),
        isFalse,
      );
    });
  });

  test('русские даты в календаре', () {
    const l = RuMaterialLocalizations();
    final d = DateTime(2026, 12, 12);
    expect(l.formatMonthYear(d), 'декабрь 2026');
    expect(l.formatMediumDate(d), 'сб, 12 дек.');
    expect(l.formatCompactDate(d), '12.12.2026');
    expect(l.parseCompactDate('08.12.2026'), DateTime(2026, 12, 8));
    expect(l.parseCompactDate('31.02.2026'), isNull);
    expect(l.firstDayOfWeekIndex, 1);
    expect(l.okButtonLabel, 'ОК');
  });
}
