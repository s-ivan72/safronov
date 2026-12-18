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
    this.settlementPutIns = 4,
    this.settlementSnapM = 5000,
    this.boatableChainM = 50000,
    this.detourWindowM = 40000,
    this.detourRatio = 2.5,
    this.detourMinExtraM = 50000,
    this.detourBoatFavour = 1.25,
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

  /// Сколько посёлков у реки (см. [RiverSettlement]) пробовать как места спуска, сверх [maxPutIns].
  final int settlementPutIns;

  /// Посёлок привязываем к реке не дальше этого (узел place стоит в центре посёлка).
  final double settlementSnapM;

  /// Спуск из посёлка только на реку, у которой цепочка с тем же названием не короче этого (метры).
  final double boatableChainM;

  /// Проверка «крюка» у цели: смотрим участок машины внутри круга этого радиуса вокруг конца дороги.
  final double detourWindowM;

  /// Крюк: путь по дороге внутри круга длиннее прямой во столько раз ...
  final double detourRatio;

  /// ... и лишних метров не меньше этого.
  final double detourMinExtraM;

  /// Если у машины крюк, вариант с лодкой берём по умолчанию, когда он не дольше машины во столько раз.
  final double detourBoatFavour;
}

/// Посёлок у реки: кандидат на место спуска лодки (assets/data/river_settlements.json, данные OSM, не проверены).
class RiverSettlement {
  const RiverSettlement(this.name, this.lat, this.lon, {this.place = 'village', this.river});
  final String name;
  final double lat;
  final double lon;
  final String place;
  final String? river;

  /// Разбор файла assets/data/river_settlements.json: все регионы одним списком (без повторов).
  static List<RiverSettlement> parseAll(Map<String, Object?> json) {
    final out = <RiverSettlement>[];
    final seen = <String>{};
    final regions = (json['regions'] as Map?) ?? const {};
    for (final list in regions.values) {
      for (final r in (list as List)) {
        final row = r as List;
        final s = RiverSettlement(
          row[0] as String,
          (row[2] as num).toDouble(),
          (row[3] as num).toDouble(),
          place: row[1] as String,
          river: row.length > 4 ? row[4] as String? : null,
        );
        if (seen.add('${s.name}|${s.lat.toStringAsFixed(3)}|${s.lon.toStringAsFixed(3)}')) out.add(s);
      }
    }
    return out;
  }
}

class PlanCandidate {
  PlanCandidate(this.kind, this.route, {this.putIn, this.detour = false});

  /// «пешком», «машина + пешком», «машина + лодка + пешком» и т.п.
  final String kind;
  final MultimodalRoute route;

  /// Где спускаем лодку (название посёлка), если известно.
  final String? putIn;

  /// Машина делает большой крюк у цели (например, вдоль реки до моста или парома).
  final bool detour;

  bool get hasBoat => route.modes.contains(TravelMode.boat);
  bool get hasCar => route.modes.contains(TravelMode.car);

  /// Сколько идти пешком и без дороги, метры.
  double get walkM => route.stages
      .where((s) => s.mode == TravelMode.foot || s.mode == TravelMode.offRoad)
      .fold(0.0, (a, s) => a + s.distanceM);

  /// Почти тот же маршрут: те же способы по порядку, время и длина отличаются не больше чем на 3 %.
  bool sameAs(PlanCandidate o) {
    final m1 = route.stages.map((s) => s.mode).toList();
    final m2 = o.route.stages.map((s) => s.mode).toList();
    if (m1.length != m2.length) return false;
    for (var i = 0; i < m1.length; i++) {
      if (m1[i] != m2[i]) return false;
    }
    bool near(double a, double b) => (a - b).abs() <= 0.03 * (a > b ? a : b) + 1;
    if (!near(route.totalDurationS, o.route.totalDurationS)) return false;
    if (!near(route.totalDistanceM, o.route.totalDistanceM)) return false;
    for (var i = 0; i < m1.length; i++) {
      final a = route.stages[i].distanceM, b = o.route.stages[i].distanceM;
      if ((a - b).abs() > 0.05 * (a > b ? a : b) + 500) return false;
    }
    return true;
  }
}

/// Вариант для списка «Варианты маршрута»: кандидат и подписи («Быстрый», «С лодкой» ...).
class RouteAlternative {
  RouteAlternative(this.candidate, this.tags);
  final PlanCandidate candidate;
  final List<String> tags;
  MultimodalRoute get route => candidate.route;

  /// «Быстрый · с лодкой».
  String get label {
    if (tags.isEmpty) return candidate.kind;
    return [tags.first, ...tags.skip(1).map((t) => t.toLowerCase())].join(' · ');
  }
}

class PlanResult {
  PlanResult(this.best, this.candidates, this.failures);
  final PlanCandidate best;
  final List<PlanCandidate> candidates;

  /// Ошибки маршрутов по дорогам (для журнала и подписи).
  final List<String> failures;

  /// Лучший вариант с лодкой (даже если медленнее), если есть.
  PlanCandidate? get bestBoat {
    PlanCandidate? b;
    for (final c in candidates) {
      if (c.hasBoat && (b == null || c.route.totalDurationS < b.route.totalDurationS)) b = c;
    }
    return b;
  }

  /// 2–4 разных варианта для выбора; [best] всегда в списке, лучший с лодкой тоже (если есть).
  late final List<RouteAlternative> alternatives = buildAlternatives(this);

  /// Номер [best] в [alternatives].
  int get bestIndex {
    final i = alternatives.indexWhere((a) => identical(a.candidate, best));
    return i < 0 ? 0 : i;
  }

  static List<RouteAlternative> buildAlternatives(PlanResult r, {int max = 4}) {
    final out = <RouteAlternative>[];
    void put(PlanCandidate? c, String tag) {
      if (c == null) return;
      for (final a in out) {
        if (identical(a.candidate, c) || a.candidate.sameAs(c)) {
          if (!a.tags.contains(tag)) a.tags.add(tag);
          return;
        }
      }
      if (out.length < max) out.add(RouteAlternative(c, [tag]));
    }

    final byTime = [...r.candidates]
      ..sort((a, b) => a.route.totalDurationS.compareTo(b.route.totalDurationS));
    if (byTime.isEmpty) return [RouteAlternative(r.best, const [])];
    final fastest = byTime.first;
    PlanCandidate? firstWhere(bool Function(PlanCandidate) f) {
      for (final c in byTime) {
        if (f(c)) return c;
      }
      return null;
    }

    put(fastest, 'Быстрый');
    if (!identical(r.best, fastest)) put(r.best, 'Проще');
    put(r.bestBoat, 'С лодкой');
    put(firstWhere((c) => c.hasCar && !c.hasBoat), 'Машина и пешком');
    // Меньше всего пешком и без дороги (если это заметно меньше, чем у быстрого).
    PlanCandidate? lessWalk;
    for (final c in byTime) {
      if (c.route.stages.every((s) => s.mode == TravelMode.offRoad)) continue;
      if (lessWalk == null || c.walkM < lessWalk.walkM - 1) lessWalk = c;
    }
    if (lessWalk != null && lessWalk.walkM < fastest.walkM * 0.8 - 500) put(lessWalk, 'Меньше пешком');
    final foot = firstWhere((c) => !c.hasCar && !c.hasBoat && c.route.modes.contains(TravelMode.foot));
    if (foot != null && foot.route.totalDurationS <= 3 * fastest.route.totalDurationS) put(foot, 'Пешком');
    out.sort((a, b) => a.route.totalDurationS.compareTo(b.route.totalDurationS));
    return out;
  }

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
    this.settlements = const [],
  });

  final RoadRouter road;
  final RiverRouter? river;

  /// Посёлки у рек: дополнительные места спуска лодки (до них можно доехать на машине).
  final List<RiverSettlement> settlements;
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
          TravelMode.car || TravelMode.boat || TravelMode.bike => 2,
          TravelMode.ferry => 0,
        },
  );

  Future<PlanResult> plan(LatLon start, LatLon dest) async {
    _failures.clear();
    final cands = <PlanCandidate>[];
    void add(List<RouteStage> st, {String? putIn, bool detour = false}) {
      if (st.isEmpty) st = [_offRoad(start, dest)];
      try {
        cands.add(PlanCandidate(_kind(st), MultimodalRoute(st), putIn: putIn, detour: detour));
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
        final det = detourM(car);
        final carSt = car.toStages(RoadProfile.car);
        if (det != null && carSt.isNotEmpty) {
          final last = carSt.length - 1 - carSt.reversed.toList().indexWhere((x) => x.mode == TravelMode.car);
          if (last < carSt.length) {
            final x = carSt[last];
            carSt[last] = RouteStage(
              mode: x.mode,
              distanceM: x.distanceM,
              durationS: x.durationS,
              geometry: x.geometry,
              bearingDeg: x.bearingDeg,
              note: [
                if (x.note != null) x.note!,
                'крюк у цели: по дороге ${distanceRu(det.$1)}, по прямой ${distanceRu(det.$2)} (посмотрите вариант с лодкой)',
              ].join('; '),
            );
          }
        }
        add([...carSt, ...await _tail(car.end, dest)], detour: det != null);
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
        final putNames = <RiverSnap, String>{};
        void addPut(RiverSnap? s, {String? name, bool extra = false}) {
          if (s == null) return;
          if (!extra && putIns.length >= options.maxPutIns) return;
          final ll = LatLon(s.lat, s.lon);
          if (_dist(ll, takeLL) < 2000) return;
          if (putIns.any((q) => _dist(LatLon(q.lat, q.lon), ll) < 2000)) return;
          putIns.add(s);
          if (name != null) putNames[s] = name;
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
        // Посёлки у реки (до них есть дорога): спуск лодки ближе к цели, например Енисейск для цели за Енисеем.
        for (final (s, name) in _settlementPutIns(rv, start, take)) {
          addPut(s, name: name, extra: true);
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
          final name = putNames[put];
          final boatNamed = name == null
              ? boatSt
              : RouteStage(
                  mode: boatSt.mode,
                  distanceM: boatSt.distanceM,
                  durationS: boatSt.durationS,
                  geometry: boatSt.geometry,
                  bearingDeg: boatSt.bearingDeg,
                  note: [if (boatSt.note != null) boatSt.note!, 'спуск лодки: $name'].join('; '),
                );
          add([...carSt, boatNamed, ...tail], putIn: name);
        }
      }
    }

    cands.sort(
      (a, b) => a.route.totalDurationS.compareTo(b.route.totalDurationS),
    );
    // Почти одинаковые варианты (например, два места спуска рядом) оставляем один, более быстрый.
    final uniq = <PlanCandidate>[];
    for (final c in cands) {
      if (!uniq.any((u) => u.sameAs(c))) uniq.add(c);
    }
    cands
      ..clear()
      ..addAll(uniq);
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
    // Машина делает крюк у цели (объезд реки), а лодка не намного дольше: по умолчанию лодка.
    if (best.detour && !best.hasBoat) {
      PlanCandidate? boat;
      for (final c in cands) {
        if (c.hasBoat && (boat == null || c.route.totalDurationS < boat.route.totalDurationS)) boat = c;
      }
      if (boat != null && boat.route.totalDurationS <= options.detourBoatFavour * best.route.totalDurationS) {
        best = boat;
      }
    }
    return PlanResult(best, cands, List.of(_failures));
  }

  /// Крюк машины у цели: (путь по дороге, прямая) внутри круга [PlannerOptions.detourWindowM] вокруг конца дороги,
  /// если путь длиннее прямой в [PlannerOptions.detourRatio] раз и лишнего не меньше [PlannerOptions.detourMinExtraM].
  /// Также крюк, если весь путь машины длиннее прямой старт–конец в те же разы с тем же запасом. Иначе null.
  (double, double)? detourM(RoadRoute car) {
    final pts = <List<double>>[for (final p in car.pieces) ...p.shape];
    if (pts.length < 2) return null;
    final end = car.end;
    var inside = -1;
    for (var i = 0; i < pts.length; i++) {
      if (_dist(LatLon(pts[i][1], pts[i][0]), end) <= options.detourWindowM) {
        inside = i;
        break;
      }
    }
    (double, double)? check(int from) {
      var along = 0.0;
      for (var i = from + 1; i < pts.length; i++) {
        along += _dist(LatLon(pts[i - 1][1], pts[i - 1][0]), LatLon(pts[i][1], pts[i][0]));
      }
      final straight = _dist(LatLon(pts[from][1], pts[from][0]), end);
      if (along >= options.detourRatio * straight && along - straight >= options.detourMinExtraM) {
        return (along, straight);
      }
      return null;
    }

    return (inside > 0 ? check(inside) : null) ?? check(0);
  }

  /// Места спуска в посёлках у реки: оценка «машина по прямой 60 км/ч ×1,3 + лодка по воде», лучшие
  /// [PlannerOptions.settlementPutIns]. Только посёлки ближе к цели, чем старт, и на судоходной (длинной) реке.
  List<(RiverSnap, String)> _settlementPutIns(RiverRouter rv, LatLon start, RiverSnap take) {
    if (settlements.isEmpty || options.settlementPutIns <= 0) return const [];
    final takeLL = LatLon(take.lat, take.lon);
    final startToTake = _dist(start, takeLL);
    final pre = <(double, RiverSettlement)>[];
    for (final s in settlements) {
      final ll = LatLon(s.lat, s.lon);
      final toTake = _dist(ll, takeLL);
      if (toTake < 2000 || toTake >= startToTake) continue;
      final est = _dist(start, ll) * 1.3 / (60 / 3.6) + toTake * 1.2 / (options.boat.boatKmh / 3.6);
      pre.add((est, s));
    }
    pre.sort((a, b) => a.$1.compareTo(b.$1));
    final scored = <(double, RiverSnap, String)>[];
    for (final (_, s) in pre.take(options.settlementPutIns * 3)) {
      final sn = rv.snap(s.lat, s.lon, maxDistanceM: options.settlementSnapM, preferMajor: true);
      if (sn == null || rv.chainLengthM[sn.edge] < options.boatableChainM) continue;
      final b = rv.routeBetween(sn, take);
      if (b == null) continue;
      final carS = _dist(start, LatLon(s.lat, s.lon)) * 1.3 / (60 / 3.6);
      scored.add((carS + b.toStage().durationS, sn, s.name));
    }
    scored.sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final x in scored.take(options.settlementPutIns)) (x.$2, x.$3)];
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
