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
  String? _tilesPath;

  bool get isReady => _ready;

  /// На каком tar запущен движок (общий «Дороги, 5 регионов» или пакет региона).
  String? get tilesPath => _ready ? _tilesPath : null;

  /// Запускает движок на tar-экстракте (абсолютный путь на устройстве).
  Future<void> init(String tilesTarPath) async {
    _ready = false;
    await _channel.invokeMethod<void>('init', {'tilesTar': tilesTarPath});
    _tilesPath = tilesTarPath;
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

  /// Запрос Valhalla /route как есть (JSON-строка), ответ как есть. Для мультимодального маршрута.
  Future<String> routeRaw(String requestJson) async {
    if (!_ready) {
      throw StateError('Valhalla не запущен: сначала вызовите init() с путём к tar-экстракту');
    }
    final raw = await _channel.invokeMethod<String>('route', {'request': requestJson});
    return raw!;
  }

  Future<void> close() async {
    await _channel.invokeMethod<void>('close');
    _ready = false;
  }
}
