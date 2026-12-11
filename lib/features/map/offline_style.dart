import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/regions.dart';

/// Версия встроенных подложек. Увеличить при замене файлов в assets/packs:
/// тогда при запуске файлы скопируются заново.
const String kPacksVersion = '2026-12-11c';

/// Шрифты подписей (glyphs PBF) в assets/glyphs/<шрифт>/<диапазон>.pbf.
const List<String> kGlyphFonts = ['NotoSansRegular', 'NotoSansMedium', 'NotoSansItalic'];
/// Все 256 диапазонов: если MapLibre не найдёт хоть один нужный диапазон (например, редкие буквы
/// в названиях), подписи всего тайла пропадают (видно на эмуляторе). Поэтому кладём все (около 13 МБ).
final List<String> kGlyphRanges = [
  for (var i = 0; i < 256; i++) '${i * 256}-${i * 256 + 255}',
];

const _packsChannel = MethodChannel('ru.mojnavigator/packs');

/// Где лежат офлайн-данные на устройстве: `<documents>/packs/`
Future<Directory> packsDir() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(docs.path, 'packs'));
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

/// Подложка региона в папке приложения: `<documents>/packs/<packFile>`.
Future<File> regionPackFile(Region r) async =>
    File(p.join((await packsDir()).path, r.packFile));

/// Tar-экстракт Valhalla: `<documents>/packs/valhalla_tiles.tar`
Future<File> valhallaTilesFile() async =>
    File(p.join((await packsDir()).path, 'valhalla_tiles.tar'));

/// MapLibre читает PMTiles только с диска (не из APK), поэтому встроенный файл копируется
/// в папку приложения при первом открытии региона (потоком, нативным кодом).
Future<File?> ensureRegionPack(Region r) async {
  final f = await regionPackFile(r);
  final marker = File('${f.path}.version');
  if (await f.exists() &&
      await marker.exists() &&
      (await marker.readAsString()).trim() == kPacksVersion) {
    return f;
  }
  try {
    await _packsChannel.invokeMethod<int>('copyAsset', {
      'asset': 'assets/packs/${r.packFile}',
      'dest': f.path,
    });
    await marker.writeAsString(kPacksVersion);
    return f;
  } catch (_) {
    // В APK нет подложки этого региона (или не хватило места).
    return await f.exists() ? f : null;
  }
}

/// Шрифты подписей: копируются в `<documents>/glyphs/` один раз (около 13 МБ).
Future<Directory> ensureGlyphs() async {
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory(p.join(docs.path, 'glyphs'));
  final marker = File(p.join(dir.path, '.version'));
  if (await marker.exists() &&
      (await marker.readAsString()).trim() == kPacksVersion) {
    return dir;
  }
  for (final font in kGlyphFonts) {
    final fdir = Directory(p.join(dir.path, font));
    await fdir.create(recursive: true);
    for (final range in kGlyphRanges) {
      final data = await rootBundle.load('assets/glyphs/$font/$range.pbf');
      await File(p.join(fdir.path, '$range.pbf')).writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
    }
  }
  await marker.writeAsString(kPacksVersion);
  return dir;
}

class OfflineStyle {
  const OfflineStyle(this.json, {required this.hasBasemap});

  /// Стиль MapLibre в виде JSON-строки (подходит для MapLibreMap.styleString).
  final String json;
  final bool hasBasemap;
}

/// Подставить пути к файлам в шаблон стиля. Отдельно, чтобы проверить в тестах.
String fillStyleTemplate(String tpl, {required String pmtilesPath, required String glyphsDir}) =>
    tpl
        .replaceAll('__PMTILES_URL__', 'file://$pmtilesPath')
        .replaceAll('__GLYPHS_URL__', 'file://$glyphsDir');

/// Отладка подписей: собрать с --dart-define=GLYPHS_REMOTE=true, тогда шрифты берутся из интернета
/// (protomaps basemaps-assets). Нужно только для проверки, где ломаются подписи.
const bool kGlyphsRemote = bool.fromEnvironment('GLYPHS_REMOTE');

/// Стиль карты региона: подложка PMTiles из APK, иначе пустой фон.
/// Никаких адресов в интернете: всё из файлов на устройстве.
Future<OfflineStyle> loadOfflineStyle([Region? region]) async {
  final r = region ?? kRegions.first;
  final file = await ensureRegionPack(r);
  if (file != null) {
    final glyphs = await ensureGlyphs();
    var tpl = await rootBundle.loadString('assets/map/style_offline.json');
    if (kGlyphsRemote) {
      tpl = tpl
          .replaceAll('__GLYPHS_URL__/{fontstack}', 'https://protomaps.github.io/basemaps-assets/fonts/{fontstack}')
          .replaceAll('NotoSansRegular', 'Noto Sans Regular')
          .replaceAll('NotoSansMedium', 'Noto Sans Medium')
          .replaceAll('NotoSansItalic', 'Noto Sans Italic');
    }
    return OfflineStyle(
      fillStyleTemplate(tpl, pmtilesPath: file.path, glyphsDir: glyphs.path),
      hasBasemap: true,
    );
  }
  return OfflineStyle(
    await rootBundle.loadString('assets/map/style_empty.json'),
    hasBasemap: false,
  );
}
