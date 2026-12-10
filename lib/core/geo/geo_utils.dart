import 'dart:math' as math;

/// Рамка (bbox) в градусах WGS84.
class BBox {
  const BBox(this.minLon, this.minLat, this.maxLon, this.maxLat);
  final double minLon;
  final double minLat;
  final double maxLon;
  final double maxLat;
}

/// Рамка GeoJSON-геометрии Polygon или MultiPolygon. Для R-tree при импорте.
BBox bboxOfGeometry(Map<String, dynamic> geometry) {
  var minLon = double.infinity;
  var minLat = double.infinity;
  var maxLon = -double.infinity;
  var maxLat = -double.infinity;

  void walk(dynamic node) {
    if (node is List && node.length >= 2 && node[0] is num && node[1] is num) {
      final lon = (node[0] as num).toDouble();
      final lat = (node[1] as num).toDouble();
      minLon = math.min(minLon, lon);
      maxLon = math.max(maxLon, lon);
      minLat = math.min(minLat, lat);
      maxLat = math.max(maxLat, lat);
    } else if (node is List) {
      node.forEach(walk);
    }
  }

  walk(geometry['coordinates']);
  if (minLon.isInfinite) {
    throw const FormatException('Пустая геометрия');
  }
  return BBox(minLon, minLat, maxLon, maxLat);
}

/// Декодер polyline с точностью 6 знаков (формат Valhalla): список пар [lon, lat].
List<List<double>> decodePolyline6(String encoded) {
  final result = <List<double>>[];
  var index = 0;
  var lat = 0;
  var lon = 0;
  while (index < encoded.length) {
    int shift = 0;
    int value = 0;
    int b;
    do {
      b = encoded.codeUnitAt(index++) - 63;
      value |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    lat += (value & 1) != 0 ? ~(value >> 1) : (value >> 1);

    shift = 0;
    value = 0;
    do {
      b = encoded.codeUnitAt(index++) - 63;
      value |= (b & 0x1f) << shift;
      shift += 5;
    } while (b >= 0x20);
    lon += (value & 1) != 0 ? ~(value >> 1) : (value >> 1);

    result.add([lon / 1e6, lat / 1e6]);
  }
  return result;
}
