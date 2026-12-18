import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../multimodal/multimodal_route.dart';
import '../multimodal/planner.dart';

/// Онлайн-маршруты (dev7): публичные серверы OSRM проекта FOSSGIS
/// (routing.openstreetmap.de), без ключа. Нужен интернет.
/// Три вида транспорта, как выбор способа передвижения в Яндекс Навигаторе:
/// машина, пешком, велосипед. Для каждого сервер может дать до 3 вариантов.
class OnlineProfile {
  const OnlineProfile(this.path, this.profile, this.labelRu, this.mode);
  final String path;
  final String profile;
  final String labelRu;
  final TravelMode mode;
}

const List<OnlineProfile> kOnlineProfiles = [
  OnlineProfile('routed-car', 'driving', 'Онлайн: машина', TravelMode.car),
  OnlineProfile('routed-foot', 'foot', 'Онлайн: пешком', TravelMode.foot),
  OnlineProfile('routed-bike', 'bike', 'Онлайн: велосипед', TravelMode.bike),
];

const String kOnlineRouterHost = 'routing.openstreetmap.de';

/// Один онлайн-вариант маршрута.
class OnlineRoute {
  OnlineRoute(this.profile, this.index, this.route);
  final OnlineProfile profile;

  /// Номер варианта внутри вида транспорта (0 — основной).
  final int index;
  final MultimodalRoute route;

  String get label => index == 0 ? profile.labelRu : '${profile.labelRu}, вариант ${index + 1}';

  RouteAlternative toAlternative() => RouteAlternative(PlanCandidate(label, route), const []);
}

/// Разобрать ответ OSRM. Пустой список, если маршрута нет.
List<OnlineRoute> parseOsrmResponse(OnlineProfile p, String body) {
  final j = jsonDecode(body);
  if (j is! Map || j['code'] != 'Ok') return const [];
  final routes = j['routes'];
  if (routes is! List) return const [];
  final out = <OnlineRoute>[];
  for (final r in routes) {
    if (r is! Map) continue;
    final geom = r['geometry'];
    final coords = geom is Map ? geom['coordinates'] : null;
    if (coords is! List || coords.length < 2) continue;
    final pts = <List<double>>[
      for (final c in coords)
        if (c is List && c.length >= 2) [(c[0] as num).toDouble(), (c[1] as num).toDouble()],
    ];
    if (pts.length < 2) continue;
    final dist = (r['distance'] as num?)?.toDouble() ?? 0;
    final dur = (r['duration'] as num?)?.toDouble() ?? 0;
    out.add(OnlineRoute(
      p,
      out.length,
      MultimodalRoute([RouteStage(mode: p.mode, distanceM: dist, durationS: dur, geometry: pts)]),
    ));
  }
  return out;
}

/// Адрес запроса OSRM.
Uri onlineRouteUri(OnlineProfile p, double fromLat, double fromLon, double toLat, double toLon) => Uri.https(
      kOnlineRouterHost,
      '/${p.path}/route/v1/${p.profile}/$fromLon,$fromLat;$toLon,$toLat',
      {'alternatives': '3', 'overview': 'full', 'geometries': 'geojson', 'steps': 'false'},
    );

class OnlineRouter {
  OnlineRouter({HttpClient? client, this.timeout = const Duration(seconds: 15)}) : _client = client ?? HttpClient();
  final HttpClient _client;
  final Duration timeout;

  /// Последняя ошибка (для журнала). null, если всё получилось.
  String? lastError;

  Future<List<OnlineRoute>> _one(OnlineProfile p, double a, double b, double c, double d) async {
    try {
      final req = await _client.getUrl(onlineRouteUri(p, a, b, c, d)).timeout(timeout);
      req.headers.set(HttpHeaders.userAgentHeader, 'MojNavigator/0.3 (github.com/s-ivan72/safronov)');
      final resp = await req.close().timeout(timeout);
      final body = await resp.transform(utf8.decoder).join().timeout(timeout);
      if (resp.statusCode != 200) {
        lastError = '${p.labelRu}: HTTP ${resp.statusCode}';
        return const [];
      }
      return parseOsrmResponse(p, body);
    } catch (e) {
      lastError = '${p.labelRu}: $e';
      return const [];
    }
  }

  /// Все онлайн-варианты: машина, пешком, велосипед (параллельно).
  Future<List<OnlineRoute>> routes(double fromLat, double fromLon, double toLat, double toLon) async {
    lastError = null;
    final lists = await Future.wait([
      for (final p in kOnlineProfiles) _one(p, fromLat, fromLon, toLat, toLon),
    ]);
    // Убрать повторы: одинаковые расстояние и время у одного вида транспорта.
    final out = <OnlineRoute>[];
    for (final l in lists) {
      for (final r in l) {
        final dup = out.any((o) =>
            o.profile == r.profile &&
            (o.route.totalDistanceM - r.route.totalDistanceM).abs() < 1 &&
            (o.route.totalDurationS - r.route.totalDurationS).abs() < 1);
        if (!dup) out.add(r);
      }
    }
    return out;
  }

  void close() => _client.close(force: true);
}
