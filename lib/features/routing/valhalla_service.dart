import 'dart:convert';

import 'package:flutter/services.dart';

import 'route_result.dart';

/// Обёртка над нативным Valhalla (Kotlin-плагин `ValhallaPlugin`, канал `ru.mojnavigator/valhalla`).
///
/// Тайлы: один tar-экстракт, собранный tools/data/40_valhalla_tiles.sh и скачанный на телефон.
class ValhallaService {
  ValhallaService({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('ru.mojnavigator/valhalla');

  final MethodChannel _channel;
  bool _ready = false;

  bool get isReady => _ready;

  /// Запускает движок на tar-экстракте (абсолютный путь на устройстве).
  Future<void> init(String tilesTarPath) async {
    await _channel.invokeMethod<void>('init', {'tilesTar': tilesTarPath});
    _ready = true;
  }

  /// Маршрут между двумя точками. [costing]: 'auto', 'pedestrian', 'bicycle' и т.д. (профили Valhalla).
  Future<RouteResult> route({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    String costing = 'auto',
  }) async {
    if (!_ready) {
      throw StateError(
        'Valhalla не запущен: сначала вызовите init() с путём к tar-экстракту',
      );
    }
    final request = jsonEncode({
      'locations': [
        {'lat': fromLat, 'lon': fromLon},
        {'lat': toLat, 'lon': toLon},
      ],
      'costing': costing,
      'directions_options': {'language': 'ru-RU'},
    });
    final raw = await _channel.invokeMethod<String>('route', {
      'request': request,
    });
    return RouteResult.fromValhallaJson(raw!);
  }

  Future<void> close() async {
    await _channel.invokeMethod<void>('close');
    _ready = false;
  }
}
