import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../app/regions.dart';

/// Версия встроенных подложек. Увеличить при замене файлов в assets/packs:
/// тогда при запуске файлы скопируются заново.
const String kPacksVersion = '2026-12-24a';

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

/// Подложка региона в папке приложения: `<documents>/packs/<packFile>` (скачивается в менеджере регионов).
Future<File> regionPackFile(Region r) async =>
    File(p.join((await packsDir()).path, r.packFile));

/// Прежние имена файлов подложек (до v0.4.0+4020): юг Красноярского края.
/// Уже скачанный старый файл продолжает использоваться, пока не скачан новый.
const Map<String, String> kLegacyPackFiles = {'krasnoyarsk': 'krasnoyarsk_south.pmtiles'};

/// Старая подложка региона, если она скачана, иначе null.
Future<File?> legacyRegionPackFile(Region r) async {
  final name = kLegacyPackFiles[r.code];
  if (name == null) return null;
  final f = File(p.join((await packsDir()).path, name));
  if (!await f.exists()) return null;
  if (await File('${f.path}.sha256').exists() || await File('${f.path}.version').exists()) return f;
  return null;
}

/// Tar-экстракт Valhalla региона: `<documents>/packs/valhalla_<код>.tar`
Future<File> valhallaTilesFile(Region r) async =>
    File(p.join((await packsDir()).path, 'valhalla_${r.code}.tar'));

/// Общий tar-экстракт Valhalla на все 5 регионов («Дороги, 5 регионов»): `<documents>/packs/valhalla_all5.tar`.
/// Если он скачан, маршруты строятся по нему (и через границы регионов).
const String kValhallaAllFile = 'valhalla_all5.tar';
Future<File> valhallaAllTilesFile() async => File(p.join((await packsDir()).path, kValhallaAllFile));

/// Обзорная карта всей России (z≤6, включая Чукотку за 180°), встроена в APK: `assets/packs/overview.pmtiles`.
const String kOverviewAsset = 'assets/packs/overview.pmtiles';

/// Скачанная (проверенная по sha256) подложка региона, либо файл, оставшийся от v0.2.1
/// (тогда подложки были встроены в APK и копировались с меткой `.version`).
Future<File?> installedRegionPack(Region r) async {
  final f = await regionPackFile(r);
  if (await f.exists() &&
      (await File('${f.path}.sha256').exists() || await File('${f.path}.version').exists())) {
    return f;
  }
  return legacyRegionPackFile(r);
}

/// MapLibre читает PMTiles только с диска (не из APK), поэтому обзорная карта копируется
/// в папку приложения при первом запуске (потоком, нативным кодом).
Future<File?> ensureOverviewPack() async {
  final f = File(p.join((await packsDir()).path, 'overview.pmtiles'));
  final marker = File('${f.path}.version');
  if (await f.exists() &&
      await marker.exists() &&
      (await marker.readAsString()).trim() == kPacksVersion) {
    return f;
  }
  try {
    await _packsChannel.invokeMethod<int>('copyAsset', {'asset': kOverviewAsset, 'dest': f.path});
    await marker.writeAsString(kPacksVersion);
    return f;
  } catch (_) {
    return await f.exists() ? f : null;
  }
}

/// Подложка для региона: скачанная подробная, иначе обзорная.
Future<(File, bool)?> ensureRegionPack(Region r) async {
  final f = await installedRegionPack(r);
  if (f != null) return (f, false);
  final o = await ensureOverviewPack();
  return o == null ? null : (o, true);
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

/// Вид карты.
enum MapMode {
  hybrid('Гибрид'),
  satellite('Спутник'),
  scheme('Схема');

  const MapMode(this.titleRu);
  final String titleRu;
}

/// Подпись к спутниковому слою (условие лицензии CC BY 4.0).
const String kSatAttribution =
    'Спутник: EOxCloudless 2016 by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2016), CC BY 4.0';

/// Адрес тайлов EOxCloudless 2016 (CC BY 4.0) для докачки z13–14 по видимой области.
const String kSatTileUrl = 'https://tiles.maps.eox.at/wmts/1.0.0/s2cloudless_3857/default/g/{z}/{y}/{x}.jpg';

/// Пакет «Спутник z≤12» региона: `<documents>/packs/satellite_<код>.pmtiles`
Future<File> satellitePackFile(Region r) async =>
    File(p.join((await packsDir()).path, 'satellite_${r.code}.pmtiles'));

/// Докачанные по области тайлы z13–14: `<documents>/sat_area/{z}/{x}/{y}.jpg`
Future<Directory> satAreaDir() async {
  final docs = await getApplicationDocumentsDirectory();
  return Directory(p.join(docs.path, 'sat_area'));
}

/// Слои схемы, которые в гибриде закрывали бы снимок (заливки).
bool _isFillLayer(Map<String, dynamic> l) =>
    l['type'] == 'fill' || l['id'] == 'background';

/// Перестроить стиль под вид карты. Без спутникового пакета — всегда схема.
String applyMapMode(String styleJson, MapMode mode, {String? satPmtiles, String? satAreaDir}) {
  if (mode == MapMode.scheme || satPmtiles == null) return styleJson;
  final st = jsonDecode(styleJson) as Map<String, dynamic>;
  final sources = Map<String, dynamic>.from(st['sources'] as Map);
  sources['sat'] = {
    'type': 'raster',
    'url': 'pmtiles://file://$satPmtiles',
    'tileSize': 256,
    'attribution': kSatAttribution,
  };
  final layers = [for (final l in st['layers'] as List) Map<String, dynamic>.from(l as Map)];
  final kept = <Map<String, dynamic>>[
    {'id': 'background', 'type': 'background', 'paint': {'background-color': '#1f2a1a'}},
    {'id': 'satellite', 'type': 'raster', 'source': 'sat'},
  ];
  if (satAreaDir != null) {
    sources['sat-area'] = {
      'type': 'raster',
      'tiles': ['file://$satAreaDir/{z}/{x}/{y}.jpg'],
      'tileSize': 256,
      'minzoom': 13,
      'maxzoom': 14,
    };
    kept.add({'id': 'satellite-area', 'type': 'raster', 'source': 'sat-area', 'minzoom': 13});
  }
  if (mode == MapMode.hybrid) {
    for (final l in layers) {
      if (_isFillLayer(l)) continue;
      // На снимке подписи и линии нужны светлыми с тёмной обводкой.
      if (l['type'] == 'symbol') {
        final paint = Map<String, dynamic>.from((l['paint'] as Map?) ?? {});
        paint['text-color'] = '#ffffff';
        paint['text-halo-color'] = '#000000';
        paint['text-halo-width'] = 1.5;
        l['paint'] = paint;
      }
      kept.add(l);
    }
  }
  st['sources'] = sources;
  st['layers'] = kept;
  return jsonEncode(st);
}

class OfflineStyle {
  const OfflineStyle(this.json,
      {required this.hasBasemap, this.overviewOnly = false, this.mode = MapMode.scheme});

  /// Какой вид карты получился (гибрид/спутник без спутникового пакета становятся схемой).
  final MapMode mode;

  /// Подробной карты региона нет: показана только обзорная (мелкий масштаб).
  final bool overviewOnly;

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

/// Стиль карты региона: скачанная подложка, иначе обзорная из APK, иначе пустой фон.
/// Никаких адресов в интернете: всё из файлов на устройстве.
Future<OfflineStyle> loadOfflineStyle([Region? region, MapMode mode = MapMode.hybrid]) async {
  final r = region ?? kRegions.first;
  final satFile = await satellitePackFile(r);
  final hasSat = await File('${satFile.path}.sha256').exists() && await satFile.exists();
  final areaDir = await satAreaDir();
  final hasArea = await areaDir.exists();
  final effective = hasSat ? mode : MapMode.scheme;
  final pack = await ensureRegionPack(r);
  if (pack != null) {
    final (file, overview) = pack;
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
      applyMapMode(
        fillStyleTemplate(tpl, pmtilesPath: file.path, glyphsDir: glyphs.path),
        effective,
        satPmtiles: hasSat ? satFile.path : null,
        satAreaDir: hasArea ? areaDir.path : null,
      ),
      hasBasemap: true,
      overviewOnly: overview,
      mode: effective,
    );
  }
  return OfflineStyle(
    await rootBundle.loadString('assets/map/style_empty.json'),
    hasBasemap: false,
  );
}
