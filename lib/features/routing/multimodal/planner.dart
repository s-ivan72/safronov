import '../../../core/geo/bearing.dart' as geo;
import '../water/river_router.dart';
import 'multimodal_route.dart';
import 'road_route.dart';

/// Настройки подбора этапов. Скорости: решения Ивана 12.12.2026. Остальные пороги: по умолчанию, требуют проверки.
class PlannerOptions {
  const PlannerOptions({
    this.speeds = const DefaultSpeeds(),
    this.boat = const BoatSpeeds(),
    this.offRoadMinM = 50,
    this.footStartGapM = 300,
    this.maxPutInGapM = 1500,
    this.riverSnapM = 30000,
    this.noCarBelowM = 300,
    this.simplerToleranceS = 600,
    this.simplerToleranceFrac = 0.05,
    this.maxPutIns = 5,
  });

  final DefaultSpeeds speeds;
  final BoatSpeeds boat;

  /// Ближе этого до цели: «пришли», этап «без дороги» не нужен.
  final double offRoadMinM;

  /// Если пешая тропа начинается дальше этого от точки, пешком не идём (иначе между ними дыра).
  final double footStartGapM;

  /// Машина должна подъехать к месту спуска лодки не дальше этого (остаток несём лодку пешком).
  final double maxPutInGapM;

  /// Насколько далеко искать реку от старта, цели и конца дороги.
  final double riverSnapM;

  /// Если до точки ближе этого, машина не нужна.
  final double noCarBelowM;

  /// Более простой вариант (см. [MultimodalPlanner.complexity]) берём, если он медленнее лучшего не больше чем на
  /// max(simplerToleranceS, simplerToleranceFrac * лучшее время).
  final double simplerToleranceS;
  final double simplerToleranceFrac;

  /// Сколько мест спуска лодки пробовать (каждое: один маршрут машины).
  final int maxPutIns;
}

class PlanCandidate {
  PlanCandidate(this.kind, this.route);

  /// «пешком», «машина + пешком», «машина + лодка + пешком» и т.п.
  final String kind;
  final MultimodalRoute route;
}

class PlanResult {
  PlanResult(this.best, this.candidates, this.failures);
  final PlanCandidate best;
  final List<PlanCandidate> candidates;

  /// Ошибки маршрутов по дорогам (для журнала и подписи).
  final List<String> failures;

  /// Дороги вообще не помогли: только прямая.
  bool get straightOnly =>
      best.route.stages.every((s) => s.mode == TravelMode.offRoad);
}

/// Подбирает этапы автоматически: машина (с паромами Valhalla) → лодка (по рекам с течением) → пешком → без дороги.
/// Пробует варианты «только пешком», «машина + пешком», «машина + лодка + пешком» с несколькими местами
/// спуска лодки и берёт самый быстрый (или более простой, если он почти не медленнее).
class MultimodalPlanner {
  MultimodalPlanner({
    required this.road,
    this.river,
    this.options = const PlannerOptions(),
  });

  final RoadRouter road;
  final RiverRouter? river;
  final PlannerOptions options;

  final List<String> _failures = [];
  final Map<String, RoadRoute?> _cache = {};

  static double _dist(LatLon a, LatLon b) =>
      geo.distanceKm(a.lat, a.lon, b.lat, b.lon) * 1000;

  Future<RoadRoute?> _try(LatLon a, LatLon b, RoadProfile p) async {
    final key = '${p.name}|$a|$b';
    if (_cache.containsKey(key)) return _cache[key];
    RoadRoute? r;
    try {
      r = await road.route(a, b, p);
      if (r.pieces.isEmpty) r = null;
    } catch (e) {
      _failures.add(
        '${p == RoadProfile.car ? 'машина' : 'пешком'} $a -> $b: $e',
      );
    }
    _cache[key] = r;
    return r;
  }

  RouteStage _offRoad(LatLon a, LatLon b) => RouteStage.offRoad(
    fromLat: a.lat,
    fromLon: a.lon,
    toLat: b.lat,
    toLon: b.lon,
    speeds: options.speeds,
  );

  double _sum(List<RouteStage> s) => s.fold(0, (x, e) => x + e.durationS);

  /// Хвост маршрута от точки [from] до цели: пешком по тропам (+ прямая до цели) или сразу прямая.
  Future<List<RouteStage>> _tail(LatLon from, LatLon dest) async {
    if (_dist(from, dest) <= options.offRoadMinM) return const [];
    final straight = [_offRoad(from, dest)];
    final foot = await _try(from, dest, RoadProfile.foot);
    // Пешком через паром не идём: паром бывает только в составе машины (порядок этапов).
    if (foot == null || foot.pieces.any((p) => p.ferry) || _dist(from, foot.start) > options.footStartGapM) {
      return straight;
    }
    final st = foot.toStages(RoadProfile.foot);
    if (st.isEmpty) return straight;
    final withFoot = [
      ...st,
      if (_dist(foot.end, dest) > options.offRoadMinM) _offRoad(foot.end, dest),
    ];
    return _sum(withFoot) <= _sum(straight) ? withFoot : straight;
  }

  static String _kind(List<RouteStage> st) {
    final seen = <TravelMode>[];
    for (final s in st) {
      if (!seen.contains(s.mode)) seen.add(s.mode);
    }
    return seen.map((m) => m.labelRu.toLowerCase()).join(' + ');
  }

  /// «Сложность» варианта: пешком и без дороги по 1, машина и лодка по 2 (нужен транспорт), паром входит в машину.
  static int complexity(MultimodalRoute r) => r.modes.toSet().fold(
    0,
    (s, m) =>
        s +
        switch (m) {
          TravelMode.foot || TravelMode.offRoad => 1,
          TravelMode.car || TravelMode.boat => 2,
          TravelMode.ferry => 0,
        },
  );

  Future<PlanResult> plan(LatLon start, LatLon dest) async {
    _failures.clear();
    final cands = <PlanCandidate>[];
    void add(List<RouteStage> st) {
      if (st.isEmpty) st = [_offRoad(start, dest)];
      try {
        cands.add(PlanCandidate(_kind(st), MultimodalRoute(st)));
      } on ArgumentError catch (e) {
        _failures.add('вариант отброшен: ${e.message}');
      }
    }

    // 1. Только пешком (или прямая).
    add(await _tail(start, dest));

    // 2. Машина до ближайшей к цели дороги, дальше пешком.
    RoadRoute? car;
    if (_dist(start, dest) > options.noCarBelowM) {
      car = await _try(start, dest, RoadProfile.car);
      if (car != null && car.distanceM >= options.noCarBelowM) {
        add([...car.toStages(RoadProfile.car), ...await _tail(car.end, dest)]);
      }
    }

    // 3. Машина до реки, лодка, пешком.
    final rv = river;
    if (rv != null) {
      final take = rv.snap(
        dest.lat,
        dest.lon,
        maxDistanceM: options.riverSnapM,
        preferMajor: true,
      );
      if (take != null) {
        final takeLL = LatLon(take.lat, take.lon);
        final putIns = <RiverSnap>[];
        void addPut(RiverSnap? s) {
          if (s == null || putIns.length >= options.maxPutIns) return;
          final ll = LatLon(s.lat, s.lon);
          if (_dist(ll, takeLL) < 2000) return;
          if (putIns.any((q) => _dist(LatLon(q.lat, q.lon), ll) < 2000)) return;
          putIns.add(s);
        }

        final p0 = rv.snap(
          start.lat,
          start.lon,
          maxDistanceM: options.riverSnapM,
          preferMajor: true,
        );
        final pe = car == null
            ? null
            : rv.snap(
                car.end.lat,
                car.end.lon,
                maxDistanceM: options.riverSnapM,
                preferMajor: true,
              );
        addPut(p0);
        addPut(pe);
        // Места спуска на реке между стартом и целью: на 1/3 и 2/3 пути по воде.
        final base = p0 ?? pe;
        if (base != null) {
          final r0 = rv.routeBetween(base, take);
          if (r0 != null) {
            for (final f in const [0.66, 0.33]) {
              final pt = _along(r0.geometry, f);
              addPut(rv.snap(pt.lat, pt.lon, maxDistanceM: 200));
            }
          }
        }
        final tail = await _tail(takeLL, dest);
        for (final put in putIns) {
          final putLL = LatLon(put.lat, put.lon);
          var carSt = <RouteStage>[];
          LatLon carEnd = start;
          if (_dist(start, putLL) > options.noCarBelowM) {
            final c = await _try(start, putLL, RoadProfile.car);
            if (c == null) continue;
            carSt = c.toStages(RoadProfile.car);
            carEnd = c.end;
          }
          final gap = _dist(carEnd, putLL);
          if (gap > options.maxPutInGapM) continue;
          final boat = rv.routeBetween(put, take);
          if (boat == null) continue;
          final b = boat.toStage();
          final boatSt = gap < 1
              ? b
              : RouteStage(
                  mode: TravelMode.boat,
                  distanceM: b.distanceM + gap,
                  durationS:
                      b.durationS +
                      options.speeds.secondsFor(TravelMode.foot, gap),
                  geometry: [
                    [carEnd.lon, carEnd.lat],
                    ...b.geometry,
                  ],
                  note: '${b.note}; до воды ${distanceRu(gap)}',
                );
          add([...carSt, boatSt, ...tail]);
        }
      }
    }

    cands.sort(
      (a, b) => a.route.totalDurationS.compareTo(b.route.totalDurationS),
    );
    final fastest = cands.first;
    final limit =
        fastest.route.totalDurationS +
        [
          options.simplerToleranceS,
          options.simplerToleranceFrac * fastest.route.totalDurationS,
        ].reduce((a, b) => a > b ? a : b);
    var best = fastest;
    for (final c in cands) {
      if (c.route.totalDurationS <= limit &&
          complexity(c.route) < complexity(best.route)) {
        best = c;
      }
    }
    return PlanResult(best, cands, List.of(_failures));
  }

  /// Точка на линии на доле [f] её длины.
  static LatLon _along(List<List<double>> g, double f) {
    final seg = <double>[];
    var total = 0.0;
    for (var i = 1; i < g.length; i++) {
      final d = geo.distanceKm(g[i - 1][1], g[i - 1][0], g[i][1], g[i][0]);
      seg.add(d);
      total += d;
    }
    var want = total * f;
    for (var i = 0; i < seg.length; i++) {
      if (want <= seg[i] || i == seg.length - 1) {
        final t = seg[i] == 0 ? 0.0 : (want / seg[i]).clamp(0.0, 1.0);
        return LatLon(
          g[i][1] + t * (g[i + 1][1] - g[i][1]),
          g[i][0] + t * (g[i + 1][0] - g[i][0]),
        );
      }
      want -= seg[i];
    }
    return LatLon(g.last[1], g.last[0]);
  }
}
