import 'dart:convert';

import '../../core/geo/geo_utils.dart';

/// Результат маршрута Valhalla (формат JSON ответа /route).
class RouteResult {
  const RouteResult({
    required this.lengthKm,
    required this.timeSeconds,
    required this.shape,
  });

  final double lengthKm;
  final double timeSeconds;

  /// Точки маршрута [lon, lat].
  final List<List<double>> shape;

  /// Разбор ответа Valhalla: trip.summary.length (км), trip.summary.time (сек),
  /// trip.legs[].shape (polyline6). Поля сверены с документацией Valhalla API (требует проверки на устройстве).
  factory RouteResult.fromValhallaJson(String raw) {
    final json = jsonDecode(raw) as Map<String, dynamic>;
    final trip = json['trip'] as Map<String, dynamic>;
    final summary = trip['summary'] as Map<String, dynamic>;
    final shape = <List<double>>[];
    for (final leg in (trip['legs'] as List)) {
      shape.addAll(
        decodePolyline6((leg as Map<String, dynamic>)['shape'] as String),
      );
    }
    return RouteResult(
      lengthKm: (summary['length'] as num).toDouble(),
      timeSeconds: (summary['time'] as num).toDouble(),
      shape: shape,
    );
  }

  Map<String, dynamic> toGeoJson() => {
    'type': 'FeatureCollection',
    'features': [
      {
        'type': 'Feature',
        'properties': <String, dynamic>{},
        'geometry': {'type': 'LineString', 'coordinates': shape},
      },
    ],
  };
}
