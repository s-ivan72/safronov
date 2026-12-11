import 'package:maplibre_gl/maplibre_gl.dart';

/// Слой точек пользователя (солонцы, места рыбалки): кружок и подпись.
class PointsLayer {
  const PointsLayer({required this.prefix, required this.color});

  final String prefix;
  final String color;

  String get sourceId => '$prefix-src';
  String get circleId => '$prefix-circle';
  String get labelId => '$prefix-label';

  bool ownsLayer(String layerId) => layerId == circleId || layerId == labelId;

  static Map<String, dynamic> collection(Iterable<Map<String, Object?>> features) => {
    'type': 'FeatureCollection',
    'features': features.toList(),
  };

  Future<void> add(MapLibreMapController c, Iterable<Map<String, Object?>> features) async {
    await c.addGeoJsonSource(sourceId, collection(features));
    await c.addCircleLayer(
      sourceId,
      circleId,
      CircleLayerProperties(
        circleRadius: 10,
        circleColor: color,
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 3,
      ),
    );
    try {
      await c.addSymbolLayer(
        sourceId,
        labelId,
        const SymbolLayerProperties(
          textField: ['get', 'label'],
          textFont: ['NotoSansMedium'],
          textSize: 14,
          textOffset: [0, 1.5],
          textAnchor: 'top',
          textColor: '#222222',
          textHaloColor: '#FFFFFF',
          textHaloWidth: 2,
          textAllowOverlap: true,
        ),
      );
    } catch (_) {
      // Нет шрифтов в стиле: остаются только точки.
    }
  }

  Future<void> update(MapLibreMapController c, Iterable<Map<String, Object?>> features) =>
      c.setGeoJsonSource(sourceId, collection(features));

  Future<void> setVisible(MapLibreMapController c, bool visible) async {
    await c.setLayerVisibility(circleId, visible);
    try {
      await c.setLayerVisibility(labelId, visible);
    } catch (_) {}
  }
}
