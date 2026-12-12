import '../routing/water/river_router.dart';

/// Слой «Реки»: линии рек из скачанного пакета «Реки и паромы» региона.
/// Толщина по длине реки (цепочка рёбер с тем же названием, [RiverRouter.chainLengthM]):
/// w=3 от 300 км, w=2 от 100 км, w=1 от 30 км, w=0 короче. Мелкие речки (короче [minChainM]) не рисуем,
/// точки ближе [minStepM] друг к другу пропускаем: иначе GeoJSON края в несколько мегабайт.
Map<String, dynamic> riversGeoJson(
  RiverRouter rv, {
  double minChainM = 10000,
  double minStepM = 150,
}) {
  final pack = rv.pack;
  final feats = <Map<String, dynamic>>[];
  final step = minStepM / 111320.0; // градусы широты, грубо
  for (var i = 0; i < pack.edges.length; i++) {
    final chain = rv.chainLengthM[i];
    if (chain < minChainM) continue;
    final e = pack.edges[i];
    final n = e.lons.length;
    if (n < 2) continue;
    final coords = <List<double>>[];
    double? plon, plat;
    for (var k = 0; k < n; k++) {
      final lon = e.lons[k] / 1e5, lat = e.lats[k] / 1e5;
      final last = k == n - 1;
      if (!last && plon != null && (lon - plon).abs() * 0.55 < step && (lat - plat!).abs() < step) continue;
      coords.add([double.parse(lon.toStringAsFixed(4)), double.parse(lat.toStringAsFixed(4))]);
      plon = lon;
      plat = lat;
    }
    if (coords.length < 2) continue;
    final w = chain >= 300000
        ? 3
        : chain >= 100000
        ? 2
        : chain >= 30000
        ? 1
        : 0;
    feats.add({
      'type': 'Feature',
      'properties': {'w': w},
      'geometry': {'type': 'LineString', 'coordinates': coords},
    });
  }
  return {'type': 'FeatureCollection', 'features': feats};
}

/// Толщина линии слоя «Реки» по свойству w (см. [riversGeoJson]).
/// Толщина зависит и от масштаба: на мелком масштабе (z≤6) тонко, чтобы реки не сливались в пятно.
const riversLineWidth = [
  'interpolate',
  ['linear'],
  ['zoom'],
  5,
  ['match', ['get', 'w'], 3, 1.4, 2, 0.9, 1, 0.5, 0.3],
  8,
  ['match', ['get', 'w'], 3, 2.4, 2, 1.6, 1, 1.0, 0.6],
  11,
  ['match', ['get', 'w'], 3, 4.0, 2, 2.6, 1, 1.6, 0.9],
  14,
  ['match', ['get', 'w'], 3, 6.0, 2, 4.0, 1, 2.4, 1.4],
];
