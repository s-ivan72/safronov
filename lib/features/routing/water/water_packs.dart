import 'dart:io';

import 'package:path/path.dart' as p;

import '../../map/offline_style.dart' show packsDir;
import 'water_pack.dart';

/// Водный пакет региона из папки пакетов (water_<регион>.bin.gz). null, если не скачан или битый.
/// Читается один раз и держится в памяти.
class WaterPacks {
  static final Map<String, WaterPack> _cache = {};

  static Future<WaterPack?> load(String region) async {
    final c = _cache[region];
    if (c != null) return c;
    final f = File(p.join((await packsDir()).path, 'water_$region.bin.gz'));
    if (!await f.exists()) return null;
    try {
      final pack = WaterPack.decodeGz(await f.readAsBytes());
      _cache[region] = pack;
      return pack;
    } catch (_) {
      return null;
    }
  }

  static void invalidate() => _cache.clear();
}
