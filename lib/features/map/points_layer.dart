import 'package:flutter/services.dart' show PlatformException;
import 'package:maplibre_gl/maplibre_gl.dart';

/// Ошибки MapLibre «карта/слой/источник ещё не готовы»: бывают, когда стиль карты перезагружается
/// (переключение гибрид/спутник/схема, возврат на карту). Не поломка: данные дорисуются после загрузки стиля.
bool isMapNotReadyError(Object e) {
  final code = e is PlatformException ? e.code : '';
  if (code == 'STYLE_NOT_READY' || code == 'SOURCE_NOT_FOUND' || code == 'LAYER_NOT_FOUND_ERROR') return true;
  final s = '$e';
  return s.contains('STYLE_NOT_READY') || s.contains('SOURCE_NOT_FOUND') || s.contains('LAYER_NOT_FOUND');
}

/// Слой точек пользователя (солонцы, места рыбалки): кружок и подпись.
///
/// Помнит, добавлены ли его слои в текущий стиль карты ([present]). Пока не добавлены
/// (стиль грузится или перезагружается), [update] и [setVisible] ничего не делают и не дают
/// ошибок LAYER_NOT_FOUND / SOURCE_NOT_FOUND: при загрузке стиля слой добавляется заново
/// с текущими данными и видимостью.
class PointsLayer {
  PointsLayer({required this.prefix, required this.color});

  final String prefix;
  final String color;

  /// Слои есть в текущем стиле карты.
  bool present = false;

  /// Стиль карты сменился: прежних слоёв больше нет.
  void styleGone() => present = false;

  String get sourceId => '$prefix-src';
  String get circleId => '$prefix-circle';
  String get labelId => '$prefix-label';

  bool ownsLayer(String layerId) => layerId == circleId || layerId == labelId || layerId == '$prefix-icon';

  static Map<String, dynamic> collection(Iterable<Map<String, Object?>> features) => {
    'type': 'FeatureCollection',
    'features': features.toList(),
  };

  String get iconId => '$prefix-icon';

  bool ownsIcon(String layerId) => layerId == iconId;

  /// [icon]: имя картинки (addImage) — значок поверх точки. Кружок под значком остаётся маленьким:
  /// если значки не рисуются (программная графика эмулятора), точку всё равно видно.
  Future<void> add(MapLibreMapController c, Iterable<Map<String, Object?>> features, {String? icon}) async {
    present = false;
    await c.addGeoJsonSource(sourceId, collection(features));
    await c.addCircleLayer(
      sourceId,
      circleId,
      CircleLayerProperties(
        circleRadius: icon == null ? 10 : 7,
        circleColor: color,
        circleStrokeColor: '#FFFFFF',
        circleStrokeWidth: icon == null ? 3 : 2,
      ),
    );
    present = true;
    if (icon != null) {
      try {
        await c.addSymbolLayer(
          sourceId,
          iconId,
          SymbolLayerProperties(
            iconImage: icon,
            iconSize: 0.6,
            iconAllowOverlap: true,
            iconIgnorePlacement: true,
          ),
        );
      } catch (_) {}
    }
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

  Future<void> update(MapLibreMapController c, Iterable<Map<String, Object?>> features) async {
    if (!present) return;
    try {
      await c.setGeoJsonSource(sourceId, collection(features));
    } catch (e) {
      if (!isMapNotReadyError(e)) rethrow;
      present = false;
    }
  }

  Future<void> setVisible(MapLibreMapController c, bool visible) async {
    if (!present) return;
    try {
      await c.setLayerVisibility(circleId, visible);
    } catch (e) {
      if (!isMapNotReadyError(e)) rethrow;
      present = false;
      return;
    }
    try {
      await c.setLayerVisibility(iconId, visible);
    } catch (_) {}
    try {
      await c.setLayerVisibility(labelId, visible);
    } catch (_) {}
  }
}
