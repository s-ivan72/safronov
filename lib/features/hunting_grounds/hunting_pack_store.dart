import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle, AssetManifest;

/// Пакеты границ охотугодий по регионам: assets/hunting/<код региона>.json.gz.
/// Пакет региона распаковывается при первом обращении и держится в памяти (не больше [_maxCached] регионов).
class HuntingFeature {
  HuntingFeature(this.props, this.geometry) {
    final b = BBox.empty();
    _walk(geometry['coordinates'], b);
    box = b;
  }

  final Map<String, dynamic> props;
  final Map<String, dynamic> geometry;
  late final BBox box;

  String _s(String k) => props[k] == null ? '' : '${props[k]}';
  String get id => _s('id');
  String get name => _s('name');
  String get user => _s('user');
  String get kind => _s('kind');
  String get region => _s('region');

  bool contains(double lon, double lat) {
    if (!box.contains(lon, lat)) return false;
    final type = geometry['type'];
    final coords = geometry['coordinates'] as List;
    if (type == 'Polygon') return _inPolygon(coords, lon, lat);
    if (type == 'MultiPolygon') {
      for (final poly in coords) {
        if (_inPolygon(poly as List, lon, lat)) return true;
      }
    }
    return false;
  }

  static bool _inRing(List ring, double x, double y) {
    var inside = false;
    for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
      final a = ring[i] as List;
      final b = ring[j] as List;
      final xi = (a[0] as num).toDouble(), yi = (a[1] as num).toDouble();
      final xj = (b[0] as num).toDouble(), yj = (b[1] as num).toDouble();
      if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) {
        inside = !inside;
      }
    }
    return inside;
  }

  static bool _inPolygon(List poly, double x, double y) {
    if (poly.isEmpty || !_inRing(poly[0] as List, x, y)) return false;
    for (var k = 1; k < poly.length; k++) {
      if (_inRing(poly[k] as List, x, y)) return false; // дырка
    }
    return true;
  }

  static void _walk(dynamic c, BBox b) {
    if (c is List && c.isNotEmpty && c[0] is num) {
      b.add((c[0] as num).toDouble(), (c[1] as num).toDouble());
      return;
    }
    if (c is List) {
      for (final x in c) {
        _walk(x, b);
      }
    }
  }

  Map<String, dynamic> toFeature() => {
    'type': 'Feature',
    'properties': {'name': name, 'kind': kind, 'hg_id': id},
    'geometry': geometry,
  };
}

class BBox {
  BBox.empty();
  double minLon = 1e9, minLat = 1e9, maxLon = -1e9, maxLat = -1e9;
  void add(double lon, double lat) {
    if (lon < minLon) minLon = lon;
    if (lon > maxLon) maxLon = lon;
    if (lat < minLat) minLat = lat;
    if (lat > maxLat) maxLat = lat;
  }

  bool contains(double lon, double lat) =>
      lon >= minLon && lon <= maxLon && lat >= minLat && lat <= maxLat;
}

class RegionShape {
  RegionShape(this.code, this.geometry);
  final String code;
  final Map<String, dynamic> geometry;
  late final HuntingFeature _f = HuntingFeature(const {}, geometry);
  bool contains(double lon, double lat) => _f.contains(lon, lat);
}

class HuntingPackStore {
  HuntingPackStore._();
  static final HuntingPackStore instance = HuntingPackStore._();

  static const _maxCached = 4;
  final _cache = <String, List<HuntingFeature>>{};
  final _order = <String>[];
  List<RegionShape>? _regions;
  Set<String>? _available;

  Future<Set<String>> availableRegions() async {
    if (_available != null) return _available!;
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final keys = manifest.listAssets();
    const prefix = 'assets/hunting/';
    const suffix = '.json.gz';
    _available = {
      for (final k in keys)
        if (k.startsWith(prefix) && k.endsWith(suffix))
          k.substring(prefix.length, k.length - suffix.length),
    };
    return _available!;
  }

  Future<List<HuntingFeature>> region(String code) async {
    final cached = _cache[code];
    if (cached != null) {
      _order.remove(code);
      _order.add(code);
      return cached;
    }
    List<HuntingFeature> list = const [];
    try {
      final data = await rootBundle.load('assets/hunting/$code.json.gz');
      final bytes = gzip.decode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      final fc = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      list = [
        for (final f in (fc['features'] as List))
          HuntingFeature(
            ((f as Map)['properties'] as Map).cast<String, dynamic>(),
            (f['geometry'] as Map).cast<String, dynamic>(),
          ),
      ];
    } catch (_) {
      list = const [];
    }
    _cache[code] = list;
    _order.remove(code);
    _order.add(code);
    while (_order.length > _maxCached) {
      _cache.remove(_order.removeAt(0));
    }
    return list;
  }

  Future<List<RegionShape>> _loadRegions() async {
    if (_regions != null) return _regions!;
    final text = await rootBundle.loadString('assets/hunting/regions_boundaries.geojson');
    final fc = jsonDecode(text) as Map<String, dynamic>;
    _regions = [
      for (final f in (fc['features'] as List))
        RegionShape(
          '${((f as Map)["properties"] as Map)["region"]}',
          (f['geometry'] as Map).cast<String, dynamic>(),
        ),
    ];
    return _regions!;
  }

  /// Регион, в котором лежит точка. null — точка вне известных границ регионов.
  /// Севастополь проверяется первым по рамке из справочника регионов: его территория
  /// попадает внутрь упрощённого контура Крыма, отдельного контура нет.
  Future<String?> regionAt(double lon, double lat, {required Map<String, List<double>> boxes}) async {
    final sev = boxes['sevastopol'];
    if (sev != null && lat >= sev[0] && lon >= sev[1] && lat <= sev[2] && lon <= sev[3]) {
      return 'sevastopol';
    }
    final regions = await _loadRegions();
    for (final r in regions) {
      if (r.contains(lon, lat)) return r.code;
    }
    return null;
  }

  /// Все угодья, накрывающие точку. Ищет в регионе точки и в соседних регионах,
  /// чьи рамки близки к точке (угодья у границ регионов).
  Future<List<HuntingFeature>> at(double lon, double lat, {required Map<String, List<double>> boxes}) async {
    final avail = await availableRegions();
    final candidates = <String>{};
    final own = await regionAt(lon, lat, boxes: boxes);
    if (own != null) candidates.add(own);
    const pad = 0.05;
    boxes.forEach((code, b) {
      if (lat >= b[0] - pad && lon >= b[1] - pad && lat <= b[2] + pad && lon <= b[3] + pad) {
        candidates.add(code);
      }
    });
    final hits = <HuntingFeature>[];
    for (final code in candidates) {
      if (!avail.contains(code)) continue;
      for (final f in await region(code)) {
        if (f.contains(lon, lat)) hits.add(f);
      }
    }
    hits.sort((a, b) => (a.kind == 'fixed' ? 0 : 1).compareTo(b.kind == 'fixed' ? 0 : 1));
    return hits;
  }

  /// Угодья регионов, чьи рамки пересекают видимую область, для отрисовки.
  Future<List<HuntingFeature>> forView(
    double minLon,
    double minLat,
    double maxLon,
    double maxLat, {
    required Map<String, List<double>> boxes,
    required String currentRegion,
  }) async {
    final avail = await availableRegions();
    final codes = <String>{currentRegion};
    boxes.forEach((code, b) {
      if (b[2] >= minLat && b[0] <= maxLat && b[3] >= minLon && b[1] <= maxLon) codes.add(code);
    });
    final out = <HuntingFeature>[];
    for (final code in codes) {
      if (!avail.contains(code)) continue;
      out.addAll(await region(code));
    }
    return out;
  }
}
