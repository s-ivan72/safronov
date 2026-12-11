import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../app/regions.dart';
import '../map/offline_style.dart' show packsDir;

/// Название для офлайн-поиска.
class NamedPlace {
  const NamedPlace(this.name, this.kind, this.lat, this.lon);
  final String name;
  final String kind;
  final double lat;
  final double lon;

  String get kindRu => kKindRu[kind] ?? kind;
}

/// Избушка из OSM (пакет «Подписи и данные»).
class Hut {
  const Hut({required this.name, required this.kind, required this.lat, required this.lon,
      this.nearRiver = false, this.riverDistM});
  final String name;
  final String kind;
  final double lat;
  final double lon;
  final bool nearRiver;
  final int? riverDistM;
}

const Map<String, String> kKindRu = {
  'city': 'город', 'town': 'город', 'village': 'село', 'hamlet': 'деревня', 'locality': 'урочище',
  'isolated_dwelling': 'хутор/заимка', 'river': 'река', 'stream': 'ручей', 'canal': 'канал',
  'lake': 'озеро', 'reservoir': 'водохранилище', 'pond': 'пруд', 'oxbow': 'старица',
  'peak': 'вершина', 'spring': 'родник', 'volcano': 'вулкан', 'ridge': 'хребет', 'valley': 'долина',
  'bay': 'залив', 'wilderness_hut': 'избушка', 'alpine_hut': 'приют', 'hut': 'избушка',
  'shelter': 'укрытие',
};

class RegionData {
  RegionData(this.names, this.huts);
  final List<NamedPlace> names;
  final List<Hut> huts;

  static final Map<String, RegionData> _cache = {};

  static RegionData parse(String text) {
    final j = jsonDecode(text) as Map<String, dynamic>;
    return RegionData(
      [
        for (final e in (j['names'] as List? ?? const []))
          NamedPlace('${e[0]}', '${e[1]}', (e[2] as num).toDouble(), (e[3] as num).toDouble()),
      ],
      [
        for (final h in (j['huts'] as List? ?? const []))
          Hut(
            name: '${h['name'] ?? ''}',
            kind: '${h['kind'] ?? 'hut'}',
            lat: (h['lat'] as num).toDouble(),
            lon: (h['lon'] as num).toDouble(),
            nearRiver: h['near_river'] == true,
            riverDistM: (h['river_dist_m'] as num?)?.toInt(),
          ),
      ],
    );
  }

  static Future<File> fileFor(Region r) async =>
      File(p.join((await packsDir()).path, 'data_${r.code}.json'));

  /// null — пакет «Подписи и данные» региона не скачан.
  static Future<RegionData?> load(Region r) async {
    final c = _cache[r.code];
    if (c != null) return c;
    final f = await fileFor(r);
    if (!await f.exists()) return null;
    return _cache[r.code] = parse(await f.readAsString());
  }

  static void invalidate() => _cache.clear();
}

/// Нормализация для поиска: регистр, ё -> е, лишние пробелы.
String normName(String s) => s.toLowerCase().replaceAll('ё', 'е').replaceAll(RegExp(r'\s+'), ' ').trim();

/// Поиск по названию: сначала совпадения с начала названия, потом с начала слова, потом внутри.
List<NamedPlace> searchNames(List<NamedPlace> all, String query, {int limit = 100}) {
  final q = normName(query);
  if (q.isEmpty) return const [];
  final a = <NamedPlace>[], b = <NamedPlace>[], c = <NamedPlace>[];
  for (final n in all) {
    final s = normName(n.name);
    if (s.startsWith(q)) {
      a.add(n);
    } else if (s.contains(' $q') || s.contains('-$q')) {
      b.add(n);
    } else if (s.contains(q)) {
      c.add(n);
    }
  }
  int byLen(NamedPlace x, NamedPlace y) => x.name.length.compareTo(y.name.length);
  return [...(a..sort(byLen)), ...(b..sort(byLen)), ...(c..sort(byLen))].take(limit).toList();
}
