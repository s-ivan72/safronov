import 'dart:math' as math;

import '../../../core/geo/bearing.dart' as geo;
import '../multimodal/multimodal_route.dart';
import 'water_pack.dart';

/// Скорости лодки. Значения по умолчанию утверждены Иваном 12.12.2026 (лодка 15 км/ч);
/// течение в пакете — по умолчанию, требует проверки.
class BoatSpeeds {
  const BoatSpeeds({
    this.boatKmh = 15,
    this.minUpstreamKmh = 3,
    this.currentFactor = 1.0,
  });

  /// Собственная скорость лодки относительно воды.
  final double boatKmh;

  /// Если против течения выходит медленнее, участок считается непроходимым вверх.
  final double minUpstreamKmh;

  /// Множитель течения из пакета (1 = как в пакете, 0 = без течения).
  final double currentFactor;

  double downKmh(double currentKmh) => boatKmh + currentKmh * currentFactor;

  /// null = против течения не пройти.
  double? upKmh(double currentKmh) {
    final v = boatKmh - currentKmh * currentFactor;
    return v < minUpstreamKmh ? null : v;
  }
}

/// Точка на реке, ближайшая к заданной.
class RiverSnap {
  RiverSnap(this.edge, this.geomOffsetM, this.lon, this.lat, this.distanceM);

  final int edge;

  /// Расстояние вдоль упрощённой линии ребра от узла from, метры.
  final double geomOffsetM;
  final double lon;
  final double lat;

  /// Насколько далеко от исходной точки, метры.
  final double distanceM;
}

/// Результат лодочного маршрута.
class RiverRoute {
  RiverRoute({
    required this.distanceM,
    required this.durationS,
    required this.downstreamM,
    required this.upstreamM,
    required this.geometry,
    required this.riverNames,
    required this.start,
    required this.end,
  });

  final double distanceM;
  final double durationS;
  final double downstreamM;
  final double upstreamM;

  /// Точки [lon, lat].
  final List<List<double>> geometry;
  final List<String> riverNames;
  final RiverSnap start;
  final RiverSnap end;

  RouteStage toStage() => RouteStage(
    mode: TravelMode.boat,
    distanceM: distanceM,
    durationS: durationS,
    geometry: geometry,
    note:
        'Вниз по течению ${distanceRu(downstreamM)}, вверх ${distanceRu(upstreamM)}'
        '${riverNames.isEmpty ? '' : ': ${riverNames.join(' → ')}'}',
  );
}

/// Поиск пути на лодке по речному графу: Дейкстра, цена = время с учётом течения.
class RiverRouter {
  RiverRouter(this.pack, {this.speeds = const BoatSpeeds()}) {
    _cum = List.generate(pack.edges.length, (i) => _cumulative(pack.edges[i]));
    final n = pack.nodeCount;
    _adj = List.generate(n, (_) => <_Arc>[]);
    for (var i = 0; i < pack.edges.length; i++) {
      final e = pack.edges[i];
      _adj[e.from].add(_Arc(e.to, i, true));
      _adj[e.to].add(_Arc(e.from, i, false));
    }
  }

  final WaterPack pack;
  final BoatSpeeds speeds;
  late final List<List<double>> _cum;
  late final List<List<_Arc>> _adj;

  static const _ky = 110540.0;
  static double _kx(double latDeg) =>
      111320.0 * math.cos(latDeg * math.pi / 180);

  static List<double> _cumulative(RiverEdge e) {
    final c = List<double>.filled(e.lons.length, 0);
    for (var i = 1; i < e.lons.length; i++) {
      final lat = (e.lats[i] + e.lats[i - 1]) / 2e5;
      final dx = (e.lons[i] - e.lons[i - 1]) / 1e5 * _kx(lat);
      final dy = (e.lats[i] - e.lats[i - 1]) / 1e5 * _ky;
      c[i] = c[i - 1] + math.sqrt(dx * dx + dy * dy);
    }
    return c;
  }

  /// Длина вдоль ребра по OSM (метры) для отрезка упрощённой линии длиной [geomM].
  double _realM(int edge, double geomM) {
    final total = _cum[edge].last;
    final e = pack.edges[edge];
    return total <= 0 ? 0 : geomM / total * e.lengthM;
  }

  /// Длина «реки» ребра: связная цепочка рёбер с тем же названием, метры (без названия: само ребро).
  late final List<double> chainLengthM = _chains();

  List<double> _chains() {
    final edges = pack.edges;
    final parent = List<int>.generate(edges.length, (i) => i);
    int find(int i) {
      while (parent[i] != i) {
        parent[i] = parent[parent[i]];
        i = parent[i];
      }
      return i;
    }

    // Рёбра с одним названием, сходящиеся в узле, относятся к одной реке.
    final byNode = <int, List<int>>{};
    for (var i = 0; i < edges.length; i++) {
      if (edges[i].nameIdx == 0) continue;
      byNode.putIfAbsent(edges[i].from, () => []).add(i);
      byNode.putIfAbsent(edges[i].to, () => []).add(i);
    }
    for (final list in byNode.values) {
      for (var a = 0; a < list.length; a++) {
        for (var b = a + 1; b < list.length; b++) {
          if (edges[list[a]].nameIdx == edges[list[b]].nameIdx) {
            parent[find(list[a])] = find(list[b]);
          }
        }
      }
    }
    final sum = <int, double>{};
    for (var i = 0; i < edges.length; i++) {
      final r = find(i);
      sum[r] = (sum[r] ?? 0) + edges[i].lengthM;
    }
    return [for (var i = 0; i < edges.length; i++) sum[find(i)]!];
  }

  /// Штраф (метры) к расстоянию до реки при выборе места на воде: крупные реки предпочтительнее
  /// мелких ручьёв рядом. Пороги по умолчанию, требуют проверки.
  static double majorPenaltyM(double chainM) {
    if (chainM >= 300000) return 0;
    if (chainM >= 100000) return 1000;
    if (chainM >= 30000) return 3000;
    return 6000;
  }

  /// Ближайшая точка реки. null, если дальше [maxDistanceM].
  /// [preferMajor]: выбирать по «расстояние + штраф за мелкую реку» (см. [majorPenaltyM]).
  RiverSnap? snap(
    double lat,
    double lon, {
    double maxDistanceM = 20000,
    bool preferMajor = false,
  }) {
    final kx = _kx(lat);
    final qx = (lon * 1e5).round(), qy = (lat * 1e5).round();
    final pad = (maxDistanceM / _ky * 1e5).ceil();
    final padX = (maxDistanceM / kx * 1e5).ceil();
    final maxD2 = maxDistanceM * maxDistanceM;
    RiverSnap? best;
    var bestScore = double.infinity;
    for (var ei = 0; ei < pack.edges.length; ei++) {
      final e = pack.edges[ei];
      final penalty = preferMajor ? majorPenaltyM(chainLengthM[ei]) : 0.0;
      if (penalty >= bestScore) continue;
      for (var i = 1; i < e.lons.length; i++) {
        final x1 = e.lons[i - 1],
            y1 = e.lats[i - 1],
            x2 = e.lons[i],
            y2 = e.lats[i];
        if ((x1 < qx - padX && x2 < qx - padX) ||
            (x1 > qx + padX && x2 > qx + padX)) {
          continue;
        }
        if ((y1 < qy - pad && y2 < qy - pad) ||
            (y1 > qy + pad && y2 > qy + pad)) {
          continue;
        }
        final ax = (x1 - qx) / 1e5 * kx, ay = (y1 - qy) / 1e5 * _ky;
        final bx = (x2 - qx) / 1e5 * kx, by = (y2 - qy) / 1e5 * _ky;
        final dx = bx - ax, dy = by - ay;
        final l2 = dx * dx + dy * dy;
        var t = l2 == 0 ? 0.0 : -(ax * dx + ay * dy) / l2;
        t = t.clamp(0.0, 1.0);
        final px = ax + t * dx, py = ay + t * dy;
        final d2 = px * px + py * py;
        if (d2 > maxD2) continue;
        final d = math.sqrt(d2);
        final score = d + penalty;
        if (score < bestScore) {
          bestScore = score;
          final off = _cum[ei][i - 1] + t * (_cum[ei][i] - _cum[ei][i - 1]);
          best = RiverSnap(
            ei,
            off,
            (x1 + t * (x2 - x1)) / 1e5,
            (y1 + t * (y2 - y1)) / 1e5,
            d,
          );
        }
      }
    }
    return best;
  }

  /// Время (сек) на [realM] метров по ребру [edge]; [down] = по течению. null = не пройти.
  double? _time(int edge, double realM, bool down) {
    final c = pack.edges[edge].currentKmh;
    final v = down ? speeds.downKmh(c) : speeds.upKmh(c);
    if (v == null) return null;
    return realM / 1000 / v * 3600;
  }

  /// Маршрут от точки к точке. null, если точки далеко от рек или реки не связаны.
  RiverRoute? route(
    double fromLat,
    double fromLon,
    double toLat,
    double toLon, {
    double maxSnapM = 20000,
    bool preferMajor = true,
  }) {
    final s = snap(
      fromLat,
      fromLon,
      maxDistanceM: maxSnapM,
      preferMajor: preferMajor,
    );
    final t = snap(
      toLat,
      toLon,
      maxDistanceM: maxSnapM,
      preferMajor: preferMajor,
    );
    if (s == null || t == null) return null;
    return routeBetween(s, t);
  }

  RiverRoute? routeBetween(RiverSnap s, RiverSnap t) {
    final n = pack.nodeCount;
    final src = n, dst = n + 1;
    final dist = List<double>.filled(n + 2, double.infinity);
    final prev = List<int>.filled(n + 2, -1);
    final prevArc = List<_Piece?>.filled(n + 2, null);
    final es = pack.edges[s.edge], et = pack.edges[t.edge];

    // Из стартовой точки к концам её ребра и, если на том же ребре, прямо к цели.
    final startArcs = <(int, _Piece)>[
      (es.from, _Piece(s.edge, s.geomOffsetM, 0)),
      (es.to, _Piece(s.edge, s.geomOffsetM, _cum[s.edge].last)),
      if (s.edge == t.edge) (dst, _Piece(s.edge, s.geomOffsetM, t.geomOffsetM)),
    ];
    // К цели: с концов её ребра.
    final toDst = <int, _Piece>{
      et.from: _Piece(t.edge, 0, t.geomOffsetM),
      et.to: _Piece(t.edge, _cum[t.edge].last, t.geomOffsetM),
    };

    final heap = _Heap();
    dist[src] = 0;
    heap.push(0, src);
    void relax(int u, int v, _Piece p) {
      final real = _realM(p.edge, (p.b - p.a).abs());
      final tm = _time(p.edge, real, p.b >= p.a);
      if (tm == null) return;
      final nd = dist[u] + tm;
      if (nd < dist[v]) {
        dist[v] = nd;
        prev[v] = u;
        prevArc[v] = p;
        heap.push(nd, v);
      }
    }

    while (heap.isNotEmpty) {
      final (d, u) = heap.pop();
      if (d > dist[u]) continue;
      if (u == dst) break;
      if (u == src) {
        for (final (v, p) in startArcs) {
          relax(u, v, p);
        }
        continue;
      }
      for (final a in _adj[u]) {
        final full = _cum[a.edge].last;
        relax(
          u,
          a.to,
          a.down ? _Piece(a.edge, 0, full) : _Piece(a.edge, full, 0),
        );
      }
      final p = toDst[u];
      if (p != null) relax(u, dst, p);
    }
    if (dist[dst].isInfinite) return null;

    final pieces = <_Piece>[];
    for (var v = dst; v != src; v = prev[v]) {
      pieces.add(prevArc[v]!);
    }
    final ordered = pieces.reversed.toList();
    final geom = <List<double>>[];
    var down = 0.0, up = 0.0;
    final names = <String>[];
    for (final p in ordered) {
      final real = _realM(p.edge, (p.b - p.a).abs());
      if (p.b >= p.a) {
        down += real;
      } else {
        up += real;
      }
      final nm = pack.edgeName(pack.edges[p.edge]);
      if (nm != null && real > 0 && (names.isEmpty || names.last != nm)) {
        names.add(nm);
      }
      final pts = _slice(p);
      if (geom.isNotEmpty && pts.isNotEmpty && _same(geom.last, pts.first)) {
        pts.removeAt(0);
      }
      geom.addAll(pts);
    }
    if (geom.length < 2) {
      geom.add(List.of(geom.isEmpty ? [s.lon, s.lat] : geom.first));
    }
    if (geom.length < 2) geom.add([t.lon, t.lat]);
    return RiverRoute(
      distanceM: down + up,
      durationS: dist[dst],
      downstreamM: down,
      upstreamM: up,
      geometry: geom,
      riverNames: names,
      start: s,
      end: t,
    );
  }

  static bool _same(List<double> a, List<double> b) =>
      (a[0] - b[0]).abs() < 1e-7 && (a[1] - b[1]).abs() < 1e-7;

  /// Точки участка ребра от смещения a до смещения b (в любую сторону).
  List<List<double>> _slice(_Piece p) {
    final e = pack.edges[p.edge];
    final c = _cum[p.edge];
    List<double> at(double off) {
      var i = 1;
      while (i < c.length - 1 && c[i] < off) {
        i++;
      }
      final seg = c[i] - c[i - 1];
      final t = seg <= 0 ? 0.0 : ((off - c[i - 1]) / seg).clamp(0.0, 1.0);
      return [
        (e.lons[i - 1] + t * (e.lons[i] - e.lons[i - 1])) / 1e5,
        (e.lats[i - 1] + t * (e.lats[i] - e.lats[i - 1])) / 1e5,
      ];
    }

    final lo = math.min(p.a, p.b), hi = math.max(p.a, p.b);
    final out = <List<double>>[at(lo)];
    for (var i = 0; i < c.length; i++) {
      if (c[i] > lo && c[i] < hi) out.add([e.lons[i] / 1e5, e.lats[i] / 1e5]);
    }
    out.add(at(hi));
    return p.b >= p.a ? out : out.reversed.toList();
  }

  /// Прямая от точки до реки (для подсказки «до воды»).
  static String toWaterText(double lat, double lon, RiverSnap s) =>
      geo.straightLineText(lat, lon, s.lat, s.lon);
}

class _Arc {
  const _Arc(this.to, this.edge, this.down);
  final int to;
  final int edge;
  final bool down;
}

/// Участок ребра от смещения a до b вдоль упрощённой линии (b > a = вниз по течению).
class _Piece {
  const _Piece(this.edge, this.a, this.b);
  final int edge;
  final double a;
  final double b;
}

class _Heap {
  final _k = <double>[];
  final _v = <int>[];
  bool get isNotEmpty => _k.isNotEmpty;

  void push(double k, int v) {
    _k.add(k);
    _v.add(v);
    var i = _k.length - 1;
    while (i > 0) {
      final p = (i - 1) >> 1;
      if (_k[p] <= _k[i]) break;
      _swap(i, p);
      i = p;
    }
  }

  (double, int) pop() {
    final r = (_k[0], _v[0]);
    final lk = _k.removeLast(), lv = _v.removeLast();
    if (_k.isNotEmpty) {
      _k[0] = lk;
      _v[0] = lv;
      var i = 0;
      while (true) {
        final l = 2 * i + 1, rr = l + 1;
        var m = i;
        if (l < _k.length && _k[l] < _k[m]) m = l;
        if (rr < _k.length && _k[rr] < _k[m]) m = rr;
        if (m == i) break;
        _swap(i, m);
        i = m;
      }
    }
    return r;
  }

  void _swap(int a, int b) {
    final tk = _k[a];
    _k[a] = _k[b];
    _k[b] = tk;
    final tv = _v[a];
    _v[a] = _v[b];
    _v[b] = tv;
  }
}
