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

  String get kindRu => kindRuOf(kind);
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

  /// Тип по-русски. Для найденных по названию: зимовье / кордон / приют, если это есть в названии.
  String get kindRu {
    final n = name.toLowerCase();
    if (kind.startsWith('named_match') || kind == 'wilderness_hut' || kind == 'building_hut') {
      if (n.contains('зимов')) return 'зимовье';
      if (n.contains('кордон')) return 'кордон';
      if (n.contains('приют')) return 'приют';
      if (kind.startsWith('named_match')) return 'избушка';
    }
    return kindRuOf(kind);
  }
}

const Map<String, String> kKindRu = {
  'city': 'город', 'town': 'город', 'village': 'село', 'hamlet': 'деревня', 'locality': 'урочище',
  'isolated_dwelling': 'хутор/заимка', 'river': 'река', 'stream': 'ручей', 'canal': 'канал',
  'lake': 'озеро', 'reservoir': 'водохранилище', 'pond': 'пруд', 'oxbow': 'старица',
  'peak': 'гора', 'spring': 'родник', 'volcano': 'вулкан', 'ridge': 'хребет', 'valley': 'долина',
  'bay': 'залив', 'wilderness_hut': 'избушка', 'alpine_hut': 'горный приют', 'hut': 'избушка',
  'shelter': 'приют (укрытие)', 'building_hut': 'избушка', 'cabin': 'домик', 'basic_hut': 'избушка',
  'hunting_lodge': 'охотничий домик', 'lean_to': 'навес', 'building_cabin': 'домик',
  'hunting_stand': 'охотничья вышка', 'named_match': 'избушка',
};

/// Тип по-русски; составные типы вида «shelter:lean_to» — по последней, затем первой части.
String kindRuOf(String k) {
  if (kKindRu[k] != null) return kKindRu[k]!;
  final parts = k.split(':');
  return kKindRu[parts.last] ?? kKindRu[parts.first] ?? k;
}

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

const Map<String, String> _tr = {
  'а': 'a', 'б': 'b', 'в': 'v', 'г': 'g', 'д': 'd', 'е': 'e', 'ж': 'zh', 'з': 'z', 'и': 'i',
  'й': 'i', 'к': 'k', 'л': 'l', 'м': 'm', 'н': 'n', 'о': 'o', 'п': 'p', 'р': 'r', 'с': 's',
  'т': 't', 'у': 'u', 'ф': 'f', 'х': 'kh', 'ц': 'ts', 'ч': 'ch', 'ш': 'sh', 'щ': 'sch',
  'ъ': '', 'ы': 'y', 'ь': '', 'э': 'e', 'ю': 'yu', 'я': 'ya',
};

/// Нормализация для поиска: регистр, ё -> е, кириллица -> латиница (можно искать и латиницей:
/// «bolshoi pit»), лишние пробелы.
String normName(String s) {
  final l = s.toLowerCase().replaceAll('ё', 'е');
  final b = StringBuffer();
  for (final ch in l.split('')) {
    b.write(_tr[ch] ?? ch);
  }
  return b.toString().replaceAll('j', 'i').replaceAll(RegExp(r'\s+'), ' ').trim();
}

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
  // Сначала города и сёла, потом реки и озёра, потом остальное; внутри — короче выше.
  const pr = {'city': 0, 'town': 1, 'village': 2, 'river': 3, 'lake': 4, 'reservoir': 4, 'hamlet': 5,
      'stream': 6, 'peak': 7};
  int byLen(NamedPlace x, NamedPlace y) {
    final c = x.name.length.compareTo(y.name.length);
    if (c != 0) return c;
    return (pr[x.kind] ?? 9).compareTo(pr[y.kind] ?? 9);
  }
  return [...(a..sort(byLen)), ...(b..sort(byLen)), ...(c..sort(byLen))].take(limit).toList();
}
