import 'package:maplibre_gl/maplibre_gl.dart';

import 'ice_water_observation.dart';

/// Слой точек «лёд / уровень воды» на карте. Подпись: значение и единица.
/// Данные в приложении пользовательские или из официальных источников (поле source).
/// Это не оценка безопасности льда: решение принимает человек.
class IceWaterLayer {
  static const sourceId = 'ice-water-src';
  static const circleId = 'ice-water-circle';
  static const labelId = 'ice-water-label';

  static Map<String, dynamic> _collection(List<IceWaterObservation> items) => {
    'type': 'FeatureCollection',
    'features': [
      for (final o in items)
        if (o.toFeature() != null) o.toFeature(),
    ],
  };

  static Future<void> add(
    MapLibreMapController c,
    List<IceWaterObservation> items,
  ) async {
    await c.addGeoJsonSource(sourceId, _collection(items));
    await c.addCircleLayer(
      sourceId,
      circleId,
      const CircleLayerProperties(
        circleRadius: 7,
        circleColor: '#1E88E5',
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: 2,
      ),
    );
    try {
      await c.addSymbolLayer(
        sourceId,
        labelId,
        const SymbolLayerProperties(
          textField: ['get', 'label'],
          textSize: 12,
          textOffset: [0, 1.4],
          textHaloColor: '#FFFFFF',
          textHaloWidth: 1.5,
        ),
      );
    } catch (_) {
      // Нет шрифтов в стиле: остаются только точки.
    }
  }

  static Future<void> update(
    MapLibreMapController c,
    List<IceWaterObservation> items,
  ) => c.setGeoJsonSource(sourceId, _collection(items));
}
