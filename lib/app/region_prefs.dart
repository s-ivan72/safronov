import 'package:geolocator/geolocator.dart';
import 'package:sqflite/sqflite.dart';

import 'regions.dart';

/// Хранение выбранного и «домашнего» региона пользователя в таблице data_meta.
///
/// Разделение [kHomeRegionKey] и [kSelectedRegionKey] подготовлено для будущей
/// монетизации (RuStore Pay: домашний регион бесплатно, доп. регионы и слои — платно).
class RegionPrefs {
  static const String kSelectedRegionKey = 'selected_region';
  static const String kHomeRegionKey = 'home_region';
  static const String kOnboardedKey = 'region_onboarded';

  static Future<String?> _get(DatabaseExecutor db, String key) async {
    final rows = await db.query('data_meta', columns: ['value'], where: 'key = ?', whereArgs: [key], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  static Future<void> _set(DatabaseExecutor db, String key, String value) async {
    await db.insert(
      'data_meta',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// Текущий выбранный регион (если ещё не сохраняли — регион по умолчанию).
  static Future<Region> loadSelected(DatabaseExecutor db) async {
    final code = await _get(db, kSelectedRegionKey);
    return tryRegionByCode(code) ?? kRegions.first;
  }

  /// Сохранить выбранный регион; если домашний регион ещё не задан, запоминает его.
  static Future<void> saveSelected(DatabaseExecutor db, Region region) async {
    await _set(db, kSelectedRegionKey, region.code);
    final home = await _get(db, kHomeRegionKey);
    if (home == null || home.isEmpty) {
      await _set(db, kHomeRegionKey, region.code);
    }
  }

  /// Домашний (первый) регион пользователя, либо null, если ещё не выбран.
  static Future<Region?> loadHome(DatabaseExecutor db) async {
    return tryRegionByCode(await _get(db, kHomeRegionKey));
  }

  /// Проходил ли пользователь первичный выбор/определение региона.
  static Future<bool> isOnboarded(DatabaseExecutor db) async {
    return (await _get(db, kOnboardedKey)) == '1';
  }

  static Future<void> markOnboarded(DatabaseExecutor db) async {
    await _set(db, kOnboardedKey, '1');
  }
}

/// Результат попытки автоопределения региона по GPS.
class GpsRegionResult {
  const GpsRegionResult({this.region, this.errorRu, this.permissionDenied = false});

  final Region? region;
  final String? errorRu;
  final bool permissionDenied;
}

/// Определить регион РФ по текущим GPS-координатам устройства.
/// Безопасно обрабатывает отсутствие геолокации, отказ в разрешении и таймаут.
Future<GpsRegionResult> detectRegionFromGps({bool requestPermission = true}) async {
  try {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return const GpsRegionResult(
        errorRu: 'Геолокация выключена на телефоне. Выберите регион вручную из списка.',
      );
    }
    var perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied && requestPermission) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
      return const GpsRegionResult(
        permissionDenied: true,
        errorRu: 'Нет разрешения на геолокацию. Выберите регион вручную из списка.',
      );
    }
    Position? pos;
    try {
      pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.low,
          timeLimit: Duration(seconds: 8),
        ),
      );
    } catch (_) {
      pos = await Geolocator.getLastKnownPosition();
    }
    if (pos == null) {
      return const GpsRegionResult(
        errorRu: 'Не удалось получить координаты GPS. Выберите регион из списка.',
      );
    }
    final detected = detectRegionByCoordinates(pos.latitude, pos.longitude);
    if (detected == null) {
      return const GpsRegionResult(
        errorRu: 'Ваши координаты вне границ регионов РФ. Выберите нужный регион из списка.',
      );
    }
    return GpsRegionResult(region: detected);
  } catch (_) {
    return const GpsRegionResult(
      errorRu: 'Геолокация недоступна. Выберите регион вручную из списка.',
    );
  }
}
