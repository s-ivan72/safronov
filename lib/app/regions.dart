/// Три региона первого этапа.
///
/// [osmRelation] — номера relation границ в OpenStreetMap (используются в tools/data/config.sh).
/// [center] и [zoom] — ПРИБЛИЗИТЕЛЬНЫЕ значения для стартового положения камеры (требует проверки).
class Region {
  const Region({
    required this.code,
    required this.nameRu,
    required this.osmRelation,
    required this.centerLat,
    required this.centerLon,
    required this.zoom,
  });

  final String code;
  final String nameRu;
  final int osmRelation;
  final double centerLat;
  final double centerLon;
  final double zoom;
}

const List<Region> kRegions = [
  Region(
    code: 'altai',
    nameRu: 'Республика Алтай',
    osmRelation: 145194,
    centerLat: 50.8,
    centerLon: 86.5,
    zoom: 6.5,
  ),
  Region(
    code: 'krasnoyarsk',
    nameRu: 'Красноярский край',
    osmRelation: 190090,
    centerLat: 64.0,
    centerLon: 94.0,
    zoom: 3.8,
  ),
  Region(
    code: 'khakassia',
    nameRu: 'Республика Хакасия',
    osmRelation: 190911,
    centerLat: 53.4,
    centerLon: 90.1,
    zoom: 7.0,
  ),
];

Region regionByCode(String code) =>
    kRegions.firstWhere((r) => r.code == code, orElse: () => kRegions.first);
