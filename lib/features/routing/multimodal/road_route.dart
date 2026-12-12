import 'dart:convert';

import '../../../core/geo/geo_utils.dart';
import 'multimodal_route.dart';

/// Точка (широта, долгота).
class LatLon {
  const LatLon(this.lat, this.lon);
  final double lat;
  final double lon;

  @override
  String toString() => '${lat.toStringAsFixed(5)},${lon.toStringAsFixed(5)}';
}

enum RoadProfile { car, foot }

/// Кусок маршрута по дорогам: обычная дорога или паром.
class RoadPiece {
  RoadPiece({
    required this.ferry,
    required this.distanceM,
    required this.durationS,
    required this.shape,
  });
  final bool ferry;
  final double distanceM;
  final double durationS;

  /// Пояснение к куску (для парома: состояние переправы и откуда оно известно).
  String? note;

  /// Точки [lon, lat].
  final List<List<double>> shape;
}

/// Маршрут Valhalla, разрезанный на куски «дорога / паром».
class RoadRoute {
  RoadRoute(this.pieces);
  final List<RoadPiece> pieces;

  double get distanceM => pieces.fold(0, (s, p) => s + p.distanceM);
  double get durationS => pieces.fold(0, (s, p) => s + p.durationS);
  List<double> get first => pieces.first.shape.first;
  List<double> get last => pieces.last.shape.last;
  LatLon get start => LatLon(first[1], first[0]);
  LatLon get end => LatLon(last[1], last[0]);

  /// Разбор ответа Valhalla /route. Паром: манёвр type 28 («Take the ... Ferry»), его участок формы
  /// begin_shape_index..end_shape_index. Время на пароме считаем по [ferryKmh] (решение Ивана: 10 км/ч),
  /// время Valhalla на пароме не берём: оно включает условное ожидание.
  factory RoadRoute.fromValhallaJson(String raw, {double ferryKmh = 10}) {
    final j = jsonDecode(raw) as Map<String, dynamic>;
    final trip = j['trip'] as Map<String, dynamic>;
    final pieces = <RoadPiece>[];
    for (final leg in (trip['legs'] as List).cast<Map<String, dynamic>>()) {
      final shape = decodePolyline6(leg['shape'] as String);
      final mans = (leg['maneuvers'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      if (mans.isEmpty) {
        final s =
            leg['summary'] as Map<String, dynamic>? ??
            trip['summary'] as Map<String, dynamic>;
        pieces.add(
          RoadPiece(
            ferry: false,
            distanceM: (s['length'] as num).toDouble() * 1000,
            durationS: (s['time'] as num).toDouble(),
            shape: shape,
          ),
        );
        continue;
      }
      bool? curFerry;
      var b0 = 0, b1 = 0;
      var dist = 0.0, time = 0.0;
      void flush() {
        if (curFerry == null) return;
        final pts = shape.sublist(b0, (b1 + 1).clamp(b0 + 1, shape.length));
        if (pts.length == 1) pts.add(List.of(pts.first));
        pieces.add(
          RoadPiece(
            ferry: curFerry,
            distanceM: dist,
            durationS: curFerry ? dist / 1000 / ferryKmh * 3600 : time,
            shape: pts,
          ),
        );
      }

      for (final m in mans) {
        final ferry = (m['type'] as num?)?.toInt() == 28;
        final len = ((m['length'] as num?) ?? 0).toDouble() * 1000;
        final t = ((m['time'] as num?) ?? 0).toDouble();
        final bi = ((m['begin_shape_index'] as num?) ?? 0).toInt();
        final ei = ((m['end_shape_index'] as num?) ?? bi).toInt();
        if (curFerry != ferry) {
          flush();
          curFerry = ferry;
          b0 = bi;
          dist = 0;
          time = 0;
        }
        b1 = ei;
        dist += len;
        time += t;
      }
      flush();
    }
    // Нулевые куски (манёвр «Вы прибыли») не нужны.
    final out = pieces.where((p) => p.distanceM > 0.5 || p.ferry).toList();
    return RoadRoute(out.isEmpty ? pieces : out);
  }

  /// Этапы маршрута: машина и паромы вперемешку, или один этап «пешком».
  List<RouteStage> toStages(RoadProfile profile) => [
    for (final p in pieces)
      if (p.distanceM > 0.5 && p.shape.length >= 2)
        RouteStage(
          mode: p.ferry
              ? TravelMode.ferry
              : (profile == RoadProfile.car ? TravelMode.car : TravelMode.foot),
          distanceM: p.distanceM,
          durationS: p.durationS,
          geometry: p.shape,
          note: p.note,
        ),
  ];
}

/// Запрос Valhalla для машины или пешехода со скоростями Ивана:
/// машина не быстрее [DefaultSpeeds.carKmh] (top_speed, только дороги, открытые для машин),
/// пешком [DefaultSpeeds.footKmh] (walking_speed) без паромов (use_ferry 0: паром только в составе машины).
Map<String, dynamic> valhallaRequest(
  LatLon a,
  LatLon b,
  RoadProfile p, {
  DefaultSpeeds speeds = const DefaultSpeeds(),
  List<List<List<double>>> excludePolygons = const [],
}) => {
  'locations': [
    {'lat': a.lat, 'lon': a.lon},
    {'lat': b.lat, 'lon': b.lon},
  ],
  'costing': p == RoadProfile.car ? 'auto' : 'pedestrian',
  'costing_options': p == RoadProfile.car
      ? {
          'auto': {'top_speed': speeds.carKmh.round()},
        }
      : {
          'pedestrian': {'walking_speed': speeds.footKmh, 'use_ferry': 0},
        },
  'directions_options': {'language': 'ru-RU'},
  // Закрытые переправы: маленькие квадраты вокруг середины паромной линии ([lon, lat]).
  if (excludePolygons.isNotEmpty) 'exclude_polygons': excludePolygons,
};

/// Кто строит маршруты по дорогам (на телефоне: Valhalla; в тестах: заглушка).
abstract class RoadRouter {
  /// Бросает исключение, если маршрута нет.
  /// [excludePolygons]: области, через которые ехать нельзя (кольца точек [lon, lat]).
  Future<RoadRoute> route(LatLon a, LatLon b, RoadProfile profile, {List<List<List<double>>> excludePolygons = const []});
}
