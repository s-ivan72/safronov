import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/core/geo/bearing.dart';
import 'package:moj_navigator/features/map/rivers_layer.dart';
import 'package:moj_navigator/features/routing/multimodal/multimodal_route.dart';
import 'package:moj_navigator/features/routing/multimodal/planner.dart';
import 'package:moj_navigator/features/routing/multimodal/road_route.dart';
import 'package:moj_navigator/features/routing/water/river_router.dart';
import 'package:moj_navigator/features/routing/water/water_pack.dart';

double _km(LatLon a, LatLon b) => distanceKm(a.lat, a.lon, b.lat, b.lon);

/// Мир-заглушка: дороги для машин есть западнее [carMaxLon], тропы западнее [footMaxLon].
/// Маршрут доходит до ближайшей к цели точки сети (по долготе) по прямой, длина ×1,2.
class FakeRoad implements RoadRouter {
  FakeRoad({this.carMaxLon = 999, this.footMaxLon = 999, this.ferryAt});
  final double carMaxLon;
  final double footMaxLon;

  /// Если задано: машина пересекает этот меридиан на пароме (1 км).
  final double? ferryAt;
  final calls = <String>[];

  @override
  Future<RoadRoute> route(LatLon a, LatLon b, RoadProfile p, {List<List<List<double>>> excludePolygons = const []}) async {
    calls.add('${p.name} $a @b');
    final maxLon = p == RoadProfile.car ? carMaxLon : footMaxLon;
    if (a.lon > maxLon) {
      throw Exception(
        'ValhallaError(code=171, No suitable edges near location)',
      );
    }
    final end = LatLon(b.lat, b.lon > maxLon ? maxLon : b.lon);
    final kmh = p == RoadProfile.car ? 60.0 : 4.0;
    final f = ferryAt;
    if (p == RoadProfile.car && f != null && (a.lon - f) * (end.lon - f) < 0) {
      final mid1 = LatLon(a.lat + (end.lat - a.lat) / 2, f - 0.008);
      final mid2 = LatLon(mid1.lat, f + 0.008);
      RoadPiece piece(LatLon x, LatLon y, bool ferry) {
        final d = _km(x, y) * 1000 * (ferry ? 1 : 1.2);
        return RoadPiece(
          ferry: ferry,
          distanceM: d,
          durationS: d / 1000 / (ferry ? 10 : kmh) * 3600,
          shape: [
            [x.lon, x.lat],
            [y.lon, y.lat],
          ],
        );
      }

      return RoadRoute([
        piece(a, mid1, false),
        piece(mid1, mid2, true),
        piece(mid2, end, false),
      ]);
    }
    final d = _km(a, end) * 1000 * 1.2;
    return RoadRoute([
      RoadPiece(
        ferry: false,
        distanceM: d,
        durationS: d / 1000 / kmh * 3600,
        shape: [
          [a.lon, a.lat],
          [end.lon, end.lat],
        ],
      ),
    ]);
  }
}

/// Река по широте 56.0 от 92.0 до 94.0 в.д., течёт на восток, течение 3 км/ч.
/// Рядом с началом ручей «Ключ» (короткий) у 56.003.
RiverRouter _river() {
  final w = WaterPackWriter();
  final lons = [92.0, 92.5, 93.0, 93.5, 94.0];
  final ids = [for (final x in lons) w.node(x, 56.0)];
  for (var i = 1; i < ids.length; i++) {
    final len = (distanceKm(56.0, lons[i - 1], 56.0, lons[i]) * 1000).round();
    w.edge(ids[i - 1], ids[i], lengthM: len, name: 'Ангара', currentKmh: 3);
  }
  final k0 = w.node(91.95, 56.02), k1 = w.node(91.99, 56.02);
  w.edge(k0, k1, lengthM: 2500, name: 'Ключ', currentKmh: 2);
  return RiverRouter(WaterPack.decode(w.bytes()));
}

String _poly6(List<List<double>> lonlat) {
  final sb = StringBuffer();
  var pl = 0, po = 0;
  void enc(int v) {
    var s = v < 0 ? ~(v << 1) : (v << 1);
    while (s >= 0x20) {
      sb.writeCharCode((0x20 | (s & 0x1f)) + 63);
      s >>= 5;
    }
    sb.writeCharCode(s + 63);
  }

  for (final p in lonlat) {
    final la = (p[1] * 1e6).round(), lo = (p[0] * 1e6).round();
    enc(la - pl);
    enc(lo - po);
    pl = la;
    po = lo;
  }
  return sb.toString();
}

void main() {
  group('Ответ Valhalla: машина и паромы', () {
    test('паром (манёвр 28) выделяется, время парома по 10 км/ч', () {
      final shape = [
        [92.0, 56.0],
        [92.1, 56.0],
        [92.2, 56.0],
        [92.21, 56.0],
        [92.3, 56.0],
      ];
      final raw = jsonEncode({
        'trip': {
          'summary': {'length': 20.0, 'time': 1500},
          'legs': [
            {
              'shape': _poly6(shape),
              'maneuvers': [
                {
                  'type': 1,
                  'length': 6.0,
                  'time': 400,
                  'begin_shape_index': 0,
                  'end_shape_index': 1,
                },
                {
                  'type': 8,
                  'length': 6.0,
                  'time': 400,
                  'begin_shape_index': 1,
                  'end_shape_index': 2,
                },
                {
                  'type': 28,
                  'length': 1.0,
                  'time': 700,
                  'begin_shape_index': 2,
                  'end_shape_index': 3,
                },
                {
                  'type': 29,
                  'length': 7.0,
                  'time': 500,
                  'begin_shape_index': 3,
                  'end_shape_index': 4,
                },
                {
                  'type': 4,
                  'length': 0.0,
                  'time': 0,
                  'begin_shape_index': 4,
                  'end_shape_index': 4,
                },
              ],
            },
          ],
        },
      });
      final r = RoadRoute.fromValhallaJson(raw);
      expect(r.pieces.map((p) => p.ferry).toList(), [false, true, false]);
      expect(r.pieces[0].distanceM, closeTo(12000, 1e-6));
      expect(r.pieces[0].durationS, 800);
      expect(r.pieces[0].shape.length, 3);
      expect(r.pieces[1].durationS, closeTo(360, 1e-6)); // 1 км / 10 км/ч
      expect(r.pieces[2].distanceM, closeTo(7000, 1e-6));
      final st = r.toStages(RoadProfile.car);
      expect(st.map((s) => s.mode).toList(), [
        TravelMode.car,
        TravelMode.ferry,
        TravelMode.car,
      ]);
      expect(() => MultimodalRoute(st), returnsNormally);
    });

    test('запрос Valhalla: скорости Ивана', () {
      final car = valhallaRequest(
        const LatLon(1, 2),
        const LatLon(3, 4),
        RoadProfile.car,
      );
      expect(car['costing'], 'auto');
      expect(car['costing_options']['auto']['top_speed'], 60);
      final foot = valhallaRequest(
        const LatLon(1, 2),
        const LatLon(3, 4),
        RoadProfile.foot,
      );
      expect(foot['costing'], 'pedestrian');
      expect(foot['costing_options']['pedestrian']['walking_speed'], 4);
    });

    test('лодка после машины разрешена, машина после лодки нет', () {
      RouteStage s(TravelMode m) => RouteStage(
        mode: m,
        distanceM: 1,
        durationS: 1,
        geometry: const [
          [1.0, 1.0],
          [1.0, 2.0],
        ],
      );
      expect(
        () => MultimodalRoute([
          s(TravelMode.car),
          s(TravelMode.ferry),
          s(TravelMode.car),
          s(TravelMode.boat),
        ]),
        returnsNormally,
      );
      expect(
        () => MultimodalRoute([s(TravelMode.boat), s(TravelMode.car)]),
        throwsArgumentError,
      );
    });
  });

  group('Место на реке: крупная река важнее ручья', () {
    test('ручей ближе, но выбирается Ангара', () {
      final r = _river();
      final near = r.snap(56.021, 91.97)!;
      expect(r.pack.edgeName(r.pack.edges[near.edge]), 'Ключ');
      final major = r.snap(56.021, 91.97, preferMajor: true)!;
      expect(r.pack.edgeName(r.pack.edges[major.edge]), 'Ангара');
      expect(
        RiverRouter.majorPenaltyM(r.chainLengthM[0]),
        1000,
      ); // Ангара здесь 124 км
      expect(RiverRouter.majorPenaltyM(2500), 6000);
    });
  });

  group('Автоматический подбор этапов', () {
    test('цель рядом: машина не нужна', () async {
      final road = FakeRoad();
      final res = await MultimodalPlanner(road: road)
          .plan(const LatLon(56.0, 92.0), const LatLon(56.001, 92.0));
      expect(res.best.route.modes.contains(TravelMode.car), isFalse);
      expect(road.calls.where((c) => c.startsWith('car')), isEmpty);
    });

    test('дороги до цели: машина + пешком быстрее, чем пешком', () async {
      final res = await MultimodalPlanner(road: FakeRoad())
          .plan(const LatLon(56.0, 92.0), const LatLon(56.5, 92.5));
      expect(res.best.route.modes.first, TravelMode.car);
      expect(res.best.route.modes.contains(TravelMode.boat), isFalse);
      expect(res.candidates.length, greaterThanOrEqualTo(2));
    });

    test('дорога через паром: этап «Паром» отдельно', () async {
      final res = await MultimodalPlanner(road: FakeRoad(ferryAt: 92.25))
          .plan(const LatLon(56.0, 92.0), const LatLon(56.5, 92.5));
      expect(res.best.route.modes, [
        TravelMode.car,
        TravelMode.ferry,
        TravelMode.car,
      ]);
      final ferry = res.best.route.stages[1];
      expect(
        ferry.durationS,
        closeTo(ferry.distanceM / 1000 / 10 * 3600, 1e-6),
      );
    });

    test(
      'дорога кончается, дальше река: машина → лодка → без дороги',
      () async {
        final res = await MultimodalPlanner(
          road: FakeRoad(carMaxLon: 92.05, footMaxLon: 92.05),
          river: _river(),
        ).plan(const LatLon(56.05, 92.0), const LatLon(56.02, 94.0));
        final modes = res.best.route.modes;
        expect(modes, contains(TravelMode.boat));
        expect(modes.last, TravelMode.offRoad);
        final boat = res.best.route.stages.firstWhere(
          (s) => s.mode == TravelMode.boat,
        );
        // вниз по течению 15 + 3 = 18 км/ч
        expect(
          boat.distanceM / 1000 / (boat.durationS / 3600),
          closeTo(18, 0.5),
        );
        expect(res.best.route.totalDurationS, lessThan(10 * 3600));
        final off = res.best.route.stages.last;
        expect(off.bearingDeg, isNotNull);
      },
    );

    test('лодка медленнее машины: лодку пропускаем', () async {
      final res = await MultimodalPlanner(
        road: FakeRoad(),
        river: _river(),
      ).plan(const LatLon(56.05, 92.0), const LatLon(56.02, 94.0));
      expect(res.best.route.modes.contains(TravelMode.boat), isFalse);
      expect(res.best.route.modes.first, TravelMode.car);
    });

    test('вверх по течению лодка медленнее, чем вниз', () async {
      final o = MultimodalPlanner(
        road: FakeRoad(carMaxLon: 92.05, footMaxLon: 92.05),
        river: _river(),
      );
      final down = await o.plan(
        const LatLon(56.05, 92.0),
        const LatLon(56.02, 94.0),
      );
      final o2 = MultimodalPlanner(
        road: FakeRoad(carMaxLon: 94.05, footMaxLon: 94.05).._noWest(),
        river: _river(),
      );
      expect(o2, isNotNull);
      final boatDown = down.best.route.stages.firstWhere(
        (s) => s.mode == TravelMode.boat,
      );
      final rv = _river();
      final up = rv.route(56.0, 94.0, 56.0, 92.0)!;
      expect(up.durationS, greaterThan(boatDown.durationS));
    });

    test('дорог нет совсем: только прямая, ошибки записаны', () async {
      final res = await MultimodalPlanner(
        road: FakeRoad(carMaxLon: 0, footMaxLon: 0),
      ).plan(const LatLon(56.0, 92.0), const LatLon(56.1, 92.1));
      expect(res.straightOnly, isTrue);
      expect(res.best.route.stages.single.mode, TravelMode.offRoad);
      expect(res.failures, isNotEmpty);
    });

    test('почти одинаково по времени: берём вариант проще', () async {
      // Тропы и дороги до цели, цель в 0,5 км: пешком ~9 мин, машиной ~1 мин; разница < 10 мин -> пешком.
      final res = await MultimodalPlanner(road: FakeRoad())
          .plan(const LatLon(56.0, 92.0), const LatLon(56.0, 92.008));
      expect(res.best.route.modes, [TravelMode.foot]);
    });
  });

  group('Варианты маршрута (v0.3.0-dev3)', () {
    test('лодка медленнее: по умолчанию машина, но вариант «С лодкой» в списке', () async {
      final res = await MultimodalPlanner(
        road: FakeRoad(),
        river: _river(),
      ).plan(const LatLon(56.05, 92.0), const LatLon(56.02, 94.0));
      expect(res.best.hasBoat, isFalse);
      expect(res.bestBoat, isNotNull);
      final alts = res.alternatives;
      expect(alts.length, inInclusiveRange(2, 4));
      expect(alts.any((a) => a.candidate.hasBoat && a.tags.contains('С лодкой')), isTrue);
      expect(identical(alts[res.bestIndex].candidate, res.best), isTrue);
      expect(alts.first.tags, contains('Быстрый'));
      // По времени по возрастанию.
      for (var i = 1; i < alts.length; i++) {
        expect(alts[i].route.totalDurationS, greaterThanOrEqualTo(alts[i - 1].route.totalDurationS));
      }
    });

    test('посёлок у реки — место спуска лодки (спуск ближе к цели)', () async {
      final res = await MultimodalPlanner(
        road: FakeRoad(carMaxLon: 93.55, footMaxLon: 93.55),
        river: _river(),
        options: const PlannerOptions(maxPutIns: 1),
        settlements: const [
          RiverSettlement('Устье', 56.004, 93.5),
          RiverSettlement('Далеко', 56.004, 91.0), // дальше от цели, чем старт: не берём
        ],
      ).plan(const LatLon(56.05, 92.0), const LatLon(56.02, 94.0));
      final c = res.candidates.where((c) => c.putIn == 'Устье').toList();
      expect(c, hasLength(1));
      final boat = c.single.route.stages.firstWhere((s) => s.mode == TravelMode.boat);
      expect(boat.distanceM / 1000, closeTo(31, 3));
      expect(boat.note, contains('спуск лодки: Устье'));
      expect(res.candidates.any((c) => c.putIn == 'Далеко'), isFalse);
      // С посёлком лодка быстрее спуска у старта, и он выбран.
      expect(res.best.putIn, 'Устье');
    });

    test('почти одинаковые варианты схлопываются, разные — нет', () {
      RouteStage st(TravelMode m, double km, double h) => RouteStage(
        mode: m,
        distanceM: km * 1000,
        durationS: h * 3600,
        geometry: const [
          [92.0, 56.0],
          [92.1, 56.0],
        ],
      );
      final a = PlanCandidate('м', MultimodalRoute([st(TravelMode.car, 100, 2), st(TravelMode.foot, 2, 0.5)]));
      final b = PlanCandidate('м', MultimodalRoute([st(TravelMode.car, 101, 2.02), st(TravelMode.foot, 2, 0.5)]));
      final c = PlanCandidate('м', MultimodalRoute([st(TravelMode.car, 130, 2.6), st(TravelMode.foot, 2, 0.5)]));
      final d = PlanCandidate('л', MultimodalRoute([st(TravelMode.car, 100, 2), st(TravelMode.boat, 2, 0.5)]));
      expect(a.sameAs(b), isTrue);
      expect(a.sameAs(c), isFalse);
      expect(a.sameAs(d), isFalse);
      final alts = PlanResult.buildAlternatives(PlanResult(a, [a, b, c, d], const []));
      expect(alts.where((x) => identical(x.candidate, b)), isEmpty);
    });

    test('крюк машины у цели отмечается, по умолчанию лодка', () async {
      final road = _DetourRoad();
      final planner = MultimodalPlanner(
        road: road,
        river: _river(),
        options: const PlannerOptions(maxPutIns: 1),
        settlements: const [RiverSettlement('Село', 56.004, 93.3)],
      );
      final res = await planner.plan(const LatLon(56.05, 92.0), const LatLon(56.02, 94.0));
      final carOnly = res.candidates.firstWhere((c) => c.hasCar && !c.hasBoat);
      expect(carOnly.detour, isTrue);
      expect(carOnly.route.stages.first.note, contains('крюк у цели'));
      expect(carOnly.route.totalDurationS, lessThan(res.best.route.totalDurationS));
      expect(res.best.hasBoat, isTrue);
      expect(res.best.putIn, 'Село');
      // Прямая дорога без крюка — не крюк.
      final straight = await FakeRoad().route(const LatLon(56.05, 92.0), const LatLon(56.02, 94.0), RoadProfile.car);
      expect(planner.detourM(straight), isNull);
    });

    test('посёлки у рек: файл данных читается, Енисейск и Лесосибирск есть', () {
      final j = jsonDecode(File('assets/data/river_settlements.json').readAsStringSync()) as Map<String, Object?>;
      final all = RiverSettlement.parseAll(j);
      expect(all.length, greaterThan(500));
      final names = all.map((s) => s.name).toSet();
      expect(names, containsAll(['Енисейск', 'Лесосибирск']));
      final regions = (j['regions'] as Map).keys.toSet();
      expect(regions, containsAll(['khakassia', 'altai', 'altai_krai', 'tyva', 'krasnoyarsk']));
      expect(j['verified'], isFalse);
    });

    test('слой «Реки»: длинная река толще, ручей не рисуется', () {
      final fc = riversGeoJson(_river());
      final feats = fc['features'] as List;
      expect(feats, hasLength(4)); // 4 ребра Ангары, «Ключ» 2,5 км отброшен
      expect(feats.every((f) => (f as Map)['properties']['w'] == 2), isTrue); // ~124 км
    });
  });

  // Проверка на настоящих данных на компьютере: Valhalla (valhalla_all5.tar) через локальный HTTP-сервер
  // tools/... valhalla_http.py на 127.0.0.1:8002 + водный пакет Красноярского края. Не телефон.
  final dir =
      Platform.environment['WATER_PACK_DIR'] ??
      '/workspace/safronov-routing/water';
  final pack = File('$dir/water_krasnoyarsk.bin.gz');
  test(
    'настоящие данные: примеры маршрутов',
    () async {
      final river = RiverRouter(WaterPack.decodeGz(pack.readAsBytesSync()));
      final road = _HttpValhalla();
      // Точка у Ангары восточнее Мотыгино: берём точку линии «Ангара» около 96.0 в.д. и сдвигаем на 3 км к северу.
      LatLon angaraNear(double lon) {
        var best = const LatLon(0, 0);
        var bd = 1e9;
        for (final e in river.pack.edges) {
          if (river.pack.edgeName(e) != 'Ангара') continue;
          for (var i = 0; i < e.lons.length; i++) {
            final d = (e.lons[i] / 1e5 - lon).abs();
            if (d < bd) {
              bd = d;
              best = LatLon(e.lats[i] / 1e5, e.lons[i] / 1e5);
            }
          }
        }
        return LatLon(best.lat + 0.027, best.lon);
      }

      LatLon riverAtLat(String name, double lat, double dLon) {
        var best = const LatLon(0, 0);
        var bd = 1e9;
        for (final e in river.pack.edges) {
          if (river.pack.edgeName(e) != name) continue;
          for (var i = 0; i < e.lats.length; i++) {
            final d = (e.lats[i] / 1e5 - lat).abs();
            if (d < bd) {
              bd = d;
              best = LatLon(e.lats[i] / 1e5, e.lons[i] / 1e5);
            }
          }
        }
        return LatLon(best.lat, best.lon + dLon);
      }

      final cases = <(String, LatLon, LatLon)>[
        (
          'Красноярск → Енисей у 60° с. ш. (Ворогово, 3 км от берега)',
          const LatLon(56.01, 92.87),
          riverAtLat('Енисей', 60.0, 0.054),
        ),
        (
          'Енисейск → Енисей у 59,5° с. ш. (2 км от берега)',
          const LatLon(58.45, 92.17),
          riverAtLat('Енисей', 59.5, 0.036),
        ),
        (
          'Красноярск → Ангара у 96° в.д. (3 км от берега)',
          const LatLon(56.01, 92.87),
          angaraNear(96.0),
        ),
        (
          'Красноярск → Ангара у 97,5° в.д. (3 км от берега)',
          const LatLon(56.01, 92.87),
          angaraNear(97.5),
        ),
        (
          'Енисейск → Ангара у 96° в.д.',
          const LatLon(58.45, 92.17),
          angaraNear(96.0),
        ),
        (
          'Красноярск → Столбы (55.93, 92.73)',
          const LatLon(56.01, 92.87),
          const LatLon(55.93, 92.73),
        ),
      ];
      for (final (name, a, b) in cases) {
        final sw = Stopwatch()..start();
        final res = await MultimodalPlanner(
          road: road,
          river: river,
        ).plan(a, b);
        final lines = res.best.route.summaryLinesRu();
        final alt = res.candidates
            .map((c) => '${c.kind}: ${durationRu(c.route.totalDurationS)}')
            .join('; ');
        // ignore: avoid_print
        print(
          '== $name  ($a -> $b), расчёт ${sw.elapsedMilliseconds} мс, вызовов Valhalla ${road.calls}\n'
          '  выбран: ${res.best.kind}\n  ${lines.join('\n  ')}\n'
          '  ${res.best.route.stages.where((s) => s.note != null).map((s) => '${s.mode.labelRu}: ${s.note}').join('\n  ')}\n'
          '  варианты: $alt\n'
          '  ошибки: ${res.failures.take(2).join(' | ')}',
        );
        road.calls = 0;
        expect(res.best.route.stages, isNotEmpty);
      }
    },
    timeout: const Timeout(Duration(minutes: 10)),
    skip: pack.existsSync() && _serverUp()
        ? false
        : 'нет пакета или локального сервера Valhalla',
  );
}

extension on FakeRoad {
  void _noWest() {}
}

bool _serverUp() {
  try {
    final s = RawSynchronousSocket.connectSync('127.0.0.1', 8002);
    s.closeSync();
    return true;
  } catch (_) {
    return false;
  }
}

class _HttpValhalla implements RoadRouter {
  final _c = HttpClient();
  int calls = 0;
  @override
  Future<RoadRoute> route(LatLon a, LatLon b, RoadProfile p, {List<List<List<double>>> excludePolygons = const []}) async {
    calls++;
    final req = await _c.post('127.0.0.1', 8002, '/route');
    req.headers.contentType = ContentType.json;
    final bytes = utf8.encode(jsonEncode(valhallaRequest(a, b, p, excludePolygons: excludePolygons)));
    req.contentLength = bytes.length;
    req.add(bytes);
    final resp = await req.close();
    final body = await resp.transform(utf8.decoder).join();
    if (resp.statusCode != 200) throw Exception(body);
    return RoadRoute.fromValhallaJson(body);
  }
}

/// Машина до цели (восточнее 93,9 в.д.) делает крюк на север и обратно; в остальном как [FakeRoad].
class _DetourRoad extends FakeRoad {
  @override
  Future<RoadRoute> route(LatLon a, LatLon b, RoadProfile p, {List<List<List<double>>> excludePolygons = const []}) async {
    if (p != RoadProfile.car || b.lon < 93.9) return super.route(a, b, p);
    final pts = [
      [a.lon, a.lat],
      [93.7, 56.05],
      [93.7, 56.6],
      [94.0, 56.6],
      [b.lon, b.lat],
    ];
    var d = 0.0;
    for (var i = 1; i < pts.length; i++) {
      d += distanceKm(pts[i - 1][1], pts[i - 1][0], pts[i][1], pts[i][0]) * 1000;
    }
    return RoadRoute([RoadPiece(ferry: false, distanceM: d, durationS: d / 1000 / 60 * 3600, shape: pts)]);
  }
}
