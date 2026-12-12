import 'dart:math' as math;

import '../routing/multimodal/road_route.dart';
import '../routing/water/water_pack.dart';
import 'crossing_catalog.dart';
import 'crossing_marks.dart';

/// Итоговое состояние переправы: из официального сообщения или из отметки пользователя.
class CrossingStatus {
  const CrossingStatus({required this.open, required this.sinceText, required this.fromUser, required this.sourceRu, this.since});

  final bool open;
  final DateTime? since;
  final String sinceText;
  final bool fromUser;
  final String sourceRu;

  String get textRu => '${open ? 'открыта' : 'закрыта'} с $sinceText (${fromUser ? 'отметка пользователя' : sourceRu})';
}

String _dmy(DateTime d) => '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Правило: отметка пользователя побеждает, если её дата «с какого дня» не раньше даты
/// официального сообщения (или у сообщения нет точной даты). Иначе — официальное сообщение.
CrossingStatus? resolveStatus({CrossingEvent? official, CrossingMark? mark}) {
  CrossingStatus? fromMark() => mark == null
      ? null
      : CrossingStatus(open: mark.open, since: mark.since, sinceText: _dmy(mark.since), fromUser: true, sourceRu: 'отметка пользователя');
  CrossingStatus? fromOfficial() => official == null
      ? null
      : CrossingStatus(
          open: official.open,
          since: official.dateIso,
          sinceText: official.dateIso != null ? _dmy(official.dateIso!) : official.dateText,
          fromUser: false,
          sourceRu: official.source,
        );
  if (mark == null) return fromOfficial();
  if (official == null || official.dateIso == null) return fromMark();
  return mark.since.isBefore(official.dateIso!) ? fromOfficial() : fromMark();
}

/// Из нескольких состояний одного места (ледовая переправа + паромная линия OSM) берём самое свежее.
CrossingStatus? newest(Iterable<CrossingStatus?> all) {
  CrossingStatus? best;
  for (final s in all) {
    if (s == null) continue;
    if (best == null) {
      best = s;
      continue;
    }
    final a = s.since, b = best.since;
    if (a != null && (b == null || a.isAfter(b) || (a == b && s.fromUser))) best = s;
  }
  return best;
}

/// Ключ паромной линии OSM для отметок: регион и середина линии (5 знаков ≈ 1 м).
String ferryKey(String region, FerryLine f) {
  final m = f.lats.length ~/ 2;
  return 'osm:$region:${(f.lats[m] / 1e5).toStringAsFixed(5)},${(f.lons[m] / 1e5).toStringAsFixed(5)}';
}

String ferryTitle(FerryLine f) {
  final n = f.name.trim();
  return n.isEmpty ? 'Паром без названия' : n;
}

/// Переправа на карте и в маршруте: точка (ледовая) или линия (паром OSM), с состоянием.
class KnownCrossing {
  KnownCrossing({required this.key, required this.title, required this.points, this.status, this.ice});

  final String key;
  final String title;

  /// Точки [lon, lat]: одна для ледовой переправы, вся линия для парома.
  final List<List<double>> points;
  CrossingStatus? status;
  final IceCrossing? ice;

  List<double> get center => points[points.length ~/ 2];
}

double _m(List<double> a, List<double> b) {
  const r = 6371000.0;
  final la1 = a[1] * math.pi / 180, la2 = b[1] * math.pi / 180;
  final dla = la2 - la1, dlo = (b[0] - a[0]) * math.pi / 180;
  final h = math.sin(dla / 2) * math.sin(dla / 2) + math.cos(la1) * math.cos(la2) * math.sin(dlo / 2) * math.sin(dlo / 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(h)));
}

/// Точка в середине линии по длине.
List<double> midpointByLength(List<List<double>> s) {
  if (s.length == 1) return s.first;
  var total = 0.0;
  for (var i = 1; i < s.length; i++) {
    total += _m(s[i - 1], s[i]);
  }
  var acc = 0.0;
  for (var i = 1; i < s.length; i++) {
    final d = _m(s[i - 1], s[i]);
    if (acc + d >= total / 2 && d > 0) {
      final t = (total / 2 - acc) / d;
      return [s[i - 1][0] + (s[i][0] - s[i - 1][0]) * t, s[i - 1][1] + (s[i][1] - s[i - 1][1]) * t];
    }
    acc += d;
  }
  return s.last;
}

/// Квадрат около точки (полусторона [halfM] метров) для exclude_polygons Valhalla.
List<List<double>> squareAround(List<double> p, {double halfM = 40}) {
  final dLat = halfM / 111320.0;
  final dLon = halfM / (111320.0 * math.cos(p[1] * math.pi / 180));
  return [
    [p[0] - dLon, p[1] - dLat],
    [p[0] + dLon, p[1] - dLat],
    [p[0] + dLon, p[1] + dLat],
    [p[0] - dLon, p[1] + dLat],
    [p[0] - dLon, p[1] - dLat],
  ];
}

/// Обёртка над маршрутизатором дорог: подписывает паромы состоянием переправы и не пускает
/// через закрытые (повторный запрос с exclude_polygons вокруг середины паромной линии).
class CrossingGuard implements RoadRouter {
  CrossingGuard(this.inner, this.crossings, {this.matchM = 1500, this.maxRetries = 3});

  final RoadRouter inner;
  final List<KnownCrossing> crossings;

  /// Паром Valhalla относится к переправе, если проходит ближе этого расстояния от неё.
  final double matchM;
  final int maxRetries;

  /// Сколько раз пришлось объезжать закрытые переправы (для журнала и тестов).
  int avoided = 0;

  /// Все переправы рядом с куском маршрута-паромом.
  List<KnownCrossing> matchFerry(RoadPiece p) {
    final out = <KnownCrossing>[];
    for (final c in crossings) {
      var best = double.infinity;
      for (final a in p.shape) {
        for (final b in c.points) {
          final d = _m(a, b);
          if (d < best) best = d;
        }
      }
      if (best <= matchM) out.add(c);
    }
    return out;
  }

  @override
  Future<RoadRoute> route(LatLon a, LatLon b, RoadProfile profile, {List<List<List<double>>> excludePolygons = const []}) async {
    final ex = [...excludePolygons];
    String? lastClosed;
    for (var attempt = 0;; attempt++) {
      final RoadRoute r;
      try {
        r = await inner.route(a, b, profile, excludePolygons: ex);
      } catch (e) {
        if (attempt == 0) rethrow;
        throw Exception('Объезда закрытой переправы нет (${lastClosed ?? ''}): $e');
      }
      final closed = <RoadPiece>[];
      for (final p in r.pieces) {
        if (!p.ferry) continue;
        final m = matchFerry(p);
        final st = newest(m.map((c) => c.status));
        final names = {for (final c in m) c.title}.join(' / ');
        p.note = m.isEmpty
            ? 'Переправа: состояние неизвестно'
            : st == null
                ? '$names: состояние неизвестно'
                : '$names: ${st.textRu}';
        if (st != null && !st.open) closed.add(p);
      }
      if (closed.isEmpty) return r;
      if (attempt >= maxRetries) {
        throw Exception('Маршрут идёт только через закрытую переправу: ${closed.first.note}');
      }
      avoided++;
      lastClosed = closed.first.note;
      for (final p in closed) {
        ex.add(squareAround(midpointByLength(p.shape)));
      }
    }
  }
}

/// Список переправ для маршрута и карты: ледовые из набора (только с координатами)
/// и паромные линии OSM из водных пакетов; состояние — по правилу [resolveStatus].
Future<List<KnownCrossing>> buildKnownCrossings({
  required CrossingCatalog catalog,
  required Map<String, WaterPack> packs,
  required Future<CrossingMark?> Function(String key) latestMark,
}) async {
  final out = <KnownCrossing>[];
  for (final c in catalog.crossings) {
    if (c.lat == null || c.lon == null) continue;
    out.add(KnownCrossing(
      key: c.key,
      title: '${c.name} (${c.river})',
      points: [
        [c.lon!, c.lat!],
      ],
      status: resolveStatus(official: c.historical ? null : c.latest, mark: await latestMark(c.key)),
      ice: c,
    ));
  }
  for (final e in packs.entries) {
    for (final f in e.value.ferries) {
      if (f.lats.isEmpty) continue;
      final k = ferryKey(e.key, f);
      out.add(KnownCrossing(
        key: k,
        title: ferryTitle(f),
        points: [
          for (var i = 0; i < f.lats.length; i++) [f.lons[i] / 1e5, f.lats[i] / 1e5],
        ],
        status: resolveStatus(mark: await latestMark(k)),
      ));
    }
  }
  return out;
}
