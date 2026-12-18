import 'dart:convert';

import '../valhalla_service.dart';
import 'multimodal_route.dart';
import 'road_route.dart';

/// Маршруты по дорогам на телефоне: нативный Valhalla (ValhallaPlugin.kt).
class ValhallaRoadRouter implements RoadRouter {
  ValhallaRoadRouter(this.service, {this.speeds = const DefaultSpeeds()});

  final ValhallaService service;
  final DefaultSpeeds speeds;

  @override
  Future<RoadRoute> route(LatLon a, LatLon b, RoadProfile profile, {List<List<List<double>>> excludePolygons = const []}) async {
    final raw = await service.routeRaw(jsonEncode(valhallaRequest(a, b, profile, speeds: speeds, excludePolygons: excludePolygons)));
    return RoadRoute.fromValhallaJson(raw, ferryKmh: speeds.ferryKmh);
  }
}

/// Цвет линии и значка этапа на карте.
String modeColorHex(TravelMode m) => switch (m) {
  TravelMode.car => '#1565C0',
  TravelMode.ferry => '#6A1B9A',
  TravelMode.boat => '#00897B',
  TravelMode.foot => '#D32F2F',
  TravelMode.offRoad => '#F57C00',
  TravelMode.bike => '#6D4C41',
};
