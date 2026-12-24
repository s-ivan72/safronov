import 'package:maplibre_gl/maplibre_gl.dart';

import 'hunting_ground.dart';

/// Слой границ охотугодий на карте: только контур линией и подпись названия.
/// Заливки нет, чтобы не перекрывать карту.
class HuntingGroundsLayer {
  static const sourceId = 'hunting-grounds-src';
  static const fillId = 'hunting-grounds-fill';
  static const lineId = 'hunting-grounds-line';
  static const labelId = 'hunting-grounds-label';

  static Map<String, dynamic> collectionOf(List<Map<String, dynamic>> features) => {
    'type': 'FeatureCollection',
    'features': features,
  };

  /// Вызывать после загрузки стиля карты.
  static Future<void> add(
    MapLibreMapController c,
    List<HuntingGround> items,
  ) => addFeatures(c, [for (final g in items) g.toFeature()]);

  static Future<void> addFeatures(
    MapLibreMapController c,
    List<Map<String, dynamic>> features,
  ) async {
    await c.addGeoJsonSource(sourceId, collectionOf(features));
    await c.addLineLayer(
      sourceId,
      lineId,
      const LineLayerProperties(
        lineColor: '#1B5E20',
        lineWidth: 1.8,
        lineOpacity: 0.9,
      ),
    );
    // Подпись по свойству name. Шрифты Noto Sans лежат в приложении (assets/glyphs)
    // и копируются для офлайн-стиля, поэтому подписи должны работать без сети.
    try {
      await c.addSymbolLayer(
        sourceId,
        labelId,
        const SymbolLayerProperties(
          textField: ['get', 'name'],
          textFont: ['NotoSansRegular'],
          textSize: 11,
          textColor: '#1B3D26',
          textHaloColor: '#FFFFFF',
          textHaloWidth: 1.5,
          textMaxWidth: 9,
          symbolPlacement: 'point',
        ),
        minzoom: 8,
      );
    } catch (_) {
      // Без glyphs подпись не добавится. Контуры при этом остаются.
    }
  }

  static Future<void> update(
    MapLibreMapController c,
    List<HuntingGround> items,
  ) => updateFeatures(c, [for (final g in items) g.toFeature()]);

  static Future<void> updateFeatures(
    MapLibreMapController c,
    List<Map<String, dynamic>> features,
  ) => c.setGeoJsonSource(sourceId, collectionOf(features));
}
