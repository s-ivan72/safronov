import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Где лежат офлайн-данные на устройстве: `<documents>/packs/`
Future<Directory> packsDir() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(docs.path, 'packs'));
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

/// Файл подложки PMTiles (векторные тайлы). Пока ЗАГЛУШКА: файла нет, пока его не скачали или не положили руками.
/// TODO: скрипт сборки подложки (planetiler/tilemaker) и загрузка из релиза GitHub.
Future<File> basemapFile() async =>
    File(p.join((await packsDir()).path, 'basemap.pmtiles'));

/// Tar-экстракт Valhalla: `<documents>/packs/valhalla_tiles.tar`
Future<File> valhallaTilesFile() async =>
    File(p.join((await packsDir()).path, 'valhalla_tiles.tar'));

class OfflineStyle {
  const OfflineStyle(this.json, {required this.hasBasemap});

  /// Стиль MapLibre в виде JSON-строки (подходит для MapLibreMap.styleString).
  final String json;
  final bool hasBasemap;
}

/// Стиль карты: с подложкой PMTiles, если файл есть, иначе пустой фон.
/// Схема `pmtiles://file://...` для локального файла на Android не проверена (требует проверки).
Future<OfflineStyle> loadOfflineStyle() async {
  final file = await basemapFile();
  if (await file.exists()) {
    final tpl = await rootBundle.loadString('assets/map/style_offline.json');
    return OfflineStyle(
      tpl.replaceAll('__PMTILES_URL__', 'file://${file.path}'),
      hasBasemap: true,
    );
  }
  return OfflineStyle(
    await rootBundle.loadString('assets/map/style_empty.json'),
    hasBasemap: false,
  );
}
