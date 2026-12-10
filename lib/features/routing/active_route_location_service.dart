import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Местоположение запрашивается ТОЛЬКО во время активного маршрута (экономия батареи).
///
/// Правила:
///  * [start] вызывается, когда пользователь нажал «Поехали»;
///  * [stop] вызывается при завершении маршрута и при уходе с экрана;
///  * вне маршрута подписок на GPS нет, фоновое разрешение ACCESS_BACKGROUND_LOCATION не запрашиваем.
class ActiveRouteLocationService {
  StreamSubscription<Position>? _sub;

  bool get isActive => _sub != null;

  /// Возвращает false, если нет разрешения или выключена геолокация.
  Future<bool> start(void Function(Position p) onPosition) async {
    if (_sub != null) return true;
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      return false;
    }
    _sub = Geolocator.getPositionStream(
      locationSettings: AndroidSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter:
            10, // метров между обновлениями: баланс точности и батареи
        // Служба переднего плана с уведомлением, чтобы маршрут не обрывался при выключенном экране.
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'Мой Навигатор',
          notificationText: 'Идёт маршрут',
        ),
      ),
    ).listen(onPosition);
    return true;
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }
}
