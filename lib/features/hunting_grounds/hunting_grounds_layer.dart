import 'package:maplibre_gl/maplibre_gl.dart';

import 'hunting_ground.dart';

/// Слой границ охотугодий на карте: заливка, контур и подпись.
class HuntingGroundsLayer {
  static const sourceId = 'hunting-grounds-src';
  static const fillId = 'hunting-grounds-fill';
  static const lineId = 'hunting-grounds-line';
  static const labelId = 'hunting-grounds-label';

  static Map<String, dynamic> _collection(List<HuntingGround> items) => {
    'type': 'FeatureCollection',
    'features': [for (final g in items) g.toFeature()],
  };

  /// Вызывать после загрузки стиля карты.
  static Future<void> add(
    MapLibreMapController c,
    List<HuntingGround> items,
  ) async {
    await c.addGeoJsonSource(sourceId, _collection(items));
    await c.addFillLayer(
      sourceId,
      fillId,
      const FillLayerProperties(fillColor: '#2E6B3F', fillOpacity: 0.12),
    );
    await c.addLineLayer(
      sourceId,
      lineId,
      const LineLayerProperties(lineColor: '#2E6B3F', lineWidth: 2),
    );
    // Подпись по свойству name. Для текста нужны шрифты (glyphs) в стиле:
    // офлайн-шрифты пока не подключены (TODO, требует проверки).
    try {
      await c.addSymbolLayer(
        sourceId,
        labelId,
        const SymbolLayerProperties(
          textField: ['get', 'name'],
          textSize: 12,
          textColor: '#1B3D26',
          textHaloColor: '#FFFFFF',
          textHaloWidth: 1.5,
        ),
      );
    } catch (_) {
      // Без glyphs подпись не добавится. Контуры при этом остаются.
    }
  }

  static Future<void> update(
    MapLibreMapController c,
    List<HuntingGround> items,
  ) => c.setGeoJsonSource(sourceId, _collection(items));
}
