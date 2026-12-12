import 'dart:convert';

/// Слои пакета региона.
enum PackLayer {
  basemap('basemap', 'Карта (схема)'),
  valhalla('valhalla', 'Маршруты (пешком)'),
  satellite('satellite', 'Спутник z≤12'),
  data('data', 'Подписи и данные'),

  /// Общий пакет маршрутов на все 5 регионов (регион [kAllRegionsCode]): маршруты через границы регионов.
  roadsAll('roads_all', 'Дороги, 5 регионов (маршруты)'),

  /// v0.3.0: реки с течением и паромы, отдельный предрелиз packs-water-YYYYMMDD.
  water('water', 'Реки и паромы (лодка)');

  const PackLayer(this.code, this.titleRu);
  final String code;
  final String titleRu;

  static PackLayer? byCode(String c) {
    for (final l in values) {
      if (l.code == c) return l;
    }
    return null;
  }
}

/// Код «региона» общего пакета на все 5 регионов в manifest.json.
const String kAllRegionsCode = 'all';

/// Один файл пакета в manifest.json (лежит в релизе packs-YYYYMMDD на GitHub).
class PackItem {
  const PackItem({
    required this.region,
    required this.layer,
    required this.file,
    required this.size,
    required this.sha256,
    required this.url,
  });

  final String region;
  final PackLayer layer;
  final String file;
  final int size;
  final String sha256;
  final String url;

  static PackItem? fromJson(Map<String, dynamic> j) {
    final layer = PackLayer.byCode('${j['layer']}');
    if (layer == null) return null;
    return PackItem(
      region: '${j['region']}',
      layer: layer,
      file: '${j['file']}',
      size: (j['size'] as num).toInt(),
      sha256: '${j['sha256']}'.toLowerCase(),
      url: '${j['url']}',
    );
  }
}

class PackManifest {
  const PackManifest({required this.version, required this.items});

  final String version;
  final List<PackItem> items;

  static PackManifest parse(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    final items = <PackItem>[];
    for (final e in (j['packs'] as List? ?? const [])) {
      final it = PackItem.fromJson(Map<String, dynamic>.from(e as Map));
      if (it != null) items.add(it);
    }
    return PackManifest(version: '${j['version']}', items: items);
  }

  PackItem? find(String region, PackLayer layer) {
    for (final i in items) {
      if (i.region == region && i.layer == layer) return i;
    }
    return null;
  }
}

/// Размер по-русски: 12,3 МБ.
String formatBytes(int b) {
  if (b >= 1024 * 1024 * 1024) {
    return '${(b / (1024 * 1024 * 1024)).toStringAsFixed(2).replaceAll('.', ',')} ГБ';
  }
  if (b >= 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} МБ';
  if (b >= 1024) return '${(b / 1024).toStringAsFixed(0)} КБ';
  return '$b Б';
}
