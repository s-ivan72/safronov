import 'dart:math' as math;

/// Федеральные округа РФ.
enum FederalDistrict {
  central('cfo', 'Центральный ФО', 'central-fed-district'),
  northwestern('szfo', 'Северо-Западный ФО', 'northwestern-fed-district'),
  southern('ufo', 'Южный ФО', 'south-fed-district'),
  northCaucasian('skfo', 'Северо-Кавказский ФО', 'north-caucasus-fed-district'),
  volga('pfo', 'Приволжский ФО', 'volga-fed-district'),
  ural('urfo', 'Уральский ФО', 'ural-fed-district'),
  siberian('sfo', 'Сибирский ФО', 'siberian-fed-district'),
  farEastern('dfo', 'Дальневосточный ФО', 'far-eastern-fed-district');

  const FederalDistrict(this.code, this.nameRu, this.geofabrikSlug);

  final String code;
  final String nameRu;
  final String geofabrikSlug;
}

/// Прямоугольник вокруг границы региона (WGS84, градусы).
/// Используется для автоопределения региона по GPS и проверки «точка в регионе / вне пакета».
class GeoBox {
  const GeoBox(this.south, this.west, this.north, this.east);

  final double south;
  final double west;
  final double north;
  final double east;

  bool contains(double lat, double lon) {
    if (lat < south || lat > north) return false;
    // Чукотский АО пересекает 180° меридиан (west > east).
    if (west <= east) return lon >= west && lon <= east;
    return lon >= west || lon <= east;
  }

  /// Приблизительная площадь прямоугольника в кв. градусах (с поправкой на широту).
  double get approxAreaDeg2 {
    final dLat = (north - south).abs();
    final dLon = west <= east ? (east - west).abs() : (180.0 - west) + (east + 180.0);
    final midLatRad = ((south + north) * 0.5) * math.pi / 180.0;
    return dLat * dLon * math.cos(midLatRad).abs().clamp(0.1, 1.0);
  }
}

/// Регион России с офлайн-подложкой карты (`<documents>/packs/<packFile>`).
///
/// [osmRelation]: номер relation границы в OpenStreetMap (admin_level=4).
/// [centerLat]/[centerLon]/[zoom]: стартовое положение камеры.
/// [maxZoom]: до какого масштаба в подложке есть тайлы (дальше карта растягивается).
/// [hasGuides]: есть ли в приложении предзагруженные региональные справочники (5 исходных регионов Сибири).
class Region {
  const Region({
    required this.code,
    required this.nameRu,
    required this.district,
    required this.osmRelation,
    required this.centerLat,
    required this.centerLon,
    required this.zoom,
    required this.packFile,
    required this.maxZoom,
    required this.box,
    this.hasGuides = false,
  });

  final String code;
  final String nameRu;
  final FederalDistrict district;
  final int osmRelation;
  final double centerLat;
  final double centerLon;
  final double zoom;
  final String packFile;
  final int maxZoom;
  final GeoBox box;
  final bool hasGuides;
}

/// Коды 5 исходных сибирских регионов с полными справочниками (переправы, водные маршруты и т.д.).
const Set<String> kCoreSiberianRegionCodes = {
  'khakassia',
  'altai',
  'altai_krai',
  'tyva',
  'krasnoyarsk',
};

/// Все 85 регионов Российской Федерации.
/// Первый в списке — регион по умолчанию (Республика Хакасия), для обратной совместимости.
const List<Region> kRegions = [
  // === 5 исходных регионов Сибири (коды и имена файлов сохранены для обратной совместимости) ===
  Region(
    code: 'khakassia',
    nameRu: 'Республика Хакасия',
    district: FederalDistrict.siberian,
    osmRelation: 190911,
    centerLat: 53.4,
    centerLon: 90.1,
    zoom: 7.0,
    packFile: 'khakassia.pmtiles',
    maxZoom: 14,
    box: GeoBox(51.23, 87.81, 55.49, 91.97),
    hasGuides: true,
  ),
  Region(
    code: 'altai',
    nameRu: 'Республика Алтай',
    district: FederalDistrict.siberian,
    osmRelation: 145194,
    centerLat: 50.9,
    centerLon: 86.9,
    zoom: 6.6,
    packFile: 'altai_rep.pmtiles',
    maxZoom: 13,
    box: GeoBox(49.02, 83.88, 52.71, 89.92),
    hasGuides: true,
  ),
  Region(
    code: 'altai_krai',
    nameRu: 'Алтайский край',
    district: FederalDistrict.siberian,
    osmRelation: 144764,
    centerLat: 52.6,
    centerLon: 82.6,
    zoom: 6.3,
    packFile: 'altai_krai.pmtiles',
    maxZoom: 12,
    box: GeoBox(50.59, 77.84, 54.50, 87.22),
    hasGuides: true,
  ),
  Region(
    code: 'tyva',
    nameRu: 'Республика Тыва',
    district: FederalDistrict.siberian,
    osmRelation: 145195,
    centerLat: 51.6,
    centerLon: 94.6,
    zoom: 6.0,
    packFile: 'tyva.pmtiles',
    maxZoom: 13,
    box: GeoBox(49.69, 88.74, 53.78, 99.32),
    hasGuides: true,
  ),
  Region(
    code: 'krasnoyarsk',
    nameRu: 'Красноярский край',
    district: FederalDistrict.siberian,
    osmRelation: 190090,
    centerLat: 66.6,
    centerLon: 94.9,
    zoom: 4.0,
    // Полный край, включая север выше Северо-Енисейска (v0.4.0+4020).
    packFile: 'krasnoyarsk.pmtiles',
    maxZoom: 13,
    box: GeoBox(51.72, 74.90, 81.50, 114.80),
    hasGuides: true,
  ),

  // === Остальные регионы Сибирского ФО ===
  Region(
    code: 'irkutsk',
    nameRu: 'Иркутская область',
    district: FederalDistrict.siberian,
    osmRelation: 145454,
    centerLat: 56.5,
    centerLon: 105.0,
    zoom: 5.2,
    packFile: 'irkutsk.pmtiles',
    maxZoom: 12,
    box: GeoBox(51.05, 95.55, 64.35, 119.25),
  ),
  Region(
    code: 'kemerovo',
    nameRu: 'Кемеровская область — Кузбасс',
    district: FederalDistrict.siberian,
    osmRelation: 144763,
    centerLat: 54.8,
    centerLon: 87.1,
    zoom: 6.7,
    packFile: 'kemerovo.pmtiles',
    maxZoom: 13,
    box: GeoBox(52.10, 84.50, 56.90, 89.55),
  ),
  Region(
    code: 'novosibirsk',
    nameRu: 'Новосибирская область',
    district: FederalDistrict.siberian,
    osmRelation: 140294,
    centerLat: 55.1,
    centerLon: 79.8,
    zoom: 6.2,
    packFile: 'novosibirsk.pmtiles',
    maxZoom: 13,
    box: GeoBox(53.25, 75.05, 57.25, 85.15),
  ),
  Region(
    code: 'omsk',
    nameRu: 'Омская область',
    district: FederalDistrict.siberian,
    osmRelation: 140292,
    centerLat: 56.0,
    centerLon: 73.4,
    zoom: 6.3,
    packFile: 'omsk.pmtiles',
    maxZoom: 13,
    box: GeoBox(53.40, 70.35, 58.60, 76.35),
  ),
  Region(
    code: 'tomsk',
    nameRu: 'Томская область',
    district: FederalDistrict.siberian,
    osmRelation: 140295,
    centerLat: 58.5,
    centerLon: 82.5,
    zoom: 5.7,
    packFile: 'tomsk.pmtiles',
    maxZoom: 12,
    box: GeoBox(55.65, 75.05, 61.10, 89.45),
  ),

  // === Центральный ФО (18) ===
  Region(
    code: 'belgorod',
    nameRu: 'Белгородская область',
    district: FederalDistrict.central,
    osmRelation: 83184,
    centerLat: 50.7,
    centerLon: 37.5,
    zoom: 7.4,
    packFile: 'belgorod.pmtiles',
    maxZoom: 13,
    box: GeoBox(49.80, 35.30, 51.45, 39.25),
  ),
  Region(
    code: 'bryansk',
    nameRu: 'Брянская область',
    district: FederalDistrict.central,
    osmRelation: 81997,
    centerLat: 52.9,
    centerLon: 33.4,
    zoom: 7.2,
    packFile: 'bryansk.pmtiles',
    maxZoom: 13,
    box: GeoBox(51.80, 31.20, 54.05, 35.35),
  ),
  Region(
    code: 'vladimir',
    nameRu: 'Владимирская область',
    district: FederalDistrict.central,
    osmRelation: 72197,
    centerLat: 56.1,
    centerLon: 40.6,
    zoom: 7.4,
    packFile: 'vladimir.pmtiles',
    maxZoom: 13,
    box: GeoBox(55.05, 38.25, 56.85, 42.95),
  ),
  Region(
    code: 'voronezh',
    nameRu: 'Воронежская область',
    district: FederalDistrict.central,
    osmRelation: 72181,
    centerLat: 51.0,
    centerLon: 40.1,
    zoom: 6.9,
    packFile: 'voronezh.pmtiles',
    maxZoom: 13,
    box: GeoBox(49.50, 38.10, 52.15, 42.95),
  ),
  Region(
    code: 'ivanovo',
    nameRu: 'Ивановская область',
    district: FederalDistrict.central,
    osmRelation: 85617,
    centerLat: 57.0,
    centerLon: 41.5,
    zoom: 7.6,
    packFile: 'ivanovo.pmtiles',
    maxZoom: 13,
    box: GeoBox(56.30, 39.35, 57.75, 43.45),
  ),
  Region(
    code: 'kaluga',
    nameRu: 'Калужская область',
    district: FederalDistrict.central,
    osmRelation: 81995,
    centerLat: 54.4,
    centerLon: 35.6,
    zoom: 7.4,
    packFile: 'kaluga.pmtiles',
    maxZoom: 13,
    box: GeoBox(53.25, 33.40, 55.35, 37.30),
  ),
  Region(
    code: 'kostroma',
    nameRu: 'Костромская область',
    district: FederalDistrict.central,
    osmRelation: 85963,
    centerLat: 58.5,
    centerLon: 43.7,
    zoom: 6.8,
    packFile: 'kostroma.pmtiles',
    maxZoom: 13,
    box: GeoBox(57.20, 40.40, 59.65, 47.65),
  ),
  Region(
    code: 'kursk',
    nameRu: 'Курская область',
    district: FederalDistrict.central,
    osmRelation: 72223,
    centerLat: 51.7,
    centerLon: 36.1,
    zoom: 7.4,
    packFile: 'kursk.pmtiles',
    maxZoom: 13,
    box: GeoBox(50.85, 34.05, 52.45, 38.55),
  ),
  Region(
    code: 'lipetsk',
    nameRu: 'Липецкая область',
    district: FederalDistrict.central,
    osmRelation: 72169,
    centerLat: 52.6,
    centerLon: 39.2,
    zoom: 7.5,
    packFile: 'lipetsk.pmtiles',
    maxZoom: 13,
    box: GeoBox(51.85, 37.65, 53.60, 40.80),
  ),
  Region(
    code: 'moscow',
    nameRu: 'Москва',
    district: FederalDistrict.central,
    osmRelation: 102269,
    centerLat: 55.75,
    centerLon: 37.62,
    zoom: 9.8,
    packFile: 'moscow.pmtiles',
    maxZoom: 14,
    box: GeoBox(55.14, 36.80, 56.03, 37.97),
  ),
  Region(
    code: 'moscow_oblast',
    nameRu: 'Московская область',
    district: FederalDistrict.central,
    osmRelation: 51490,
    centerLat: 55.70,
    centerLon: 37.80,
    zoom: 7.0,
    packFile: 'moscow_oblast.pmtiles',
    maxZoom: 13,
    box: GeoBox(54.25, 35.10, 56.95, 40.25),
  ),
  Region(
    code: 'oryol',
    nameRu: 'Орловская область',
    district: FederalDistrict.central,
    osmRelation: 72224,
    centerLat: 52.9,
    centerLon: 36.5,
    zoom: 7.6,
    packFile: 'oryol.pmtiles',
    maxZoom: 13,
    box: GeoBox(52.10, 34.80, 53.60, 38.25),
  ),
  Region(
    code: 'ryazan',
    nameRu: 'Рязанская область',
    district: FederalDistrict.central,
    osmRelation: 71950,
    centerLat: 54.4,
    centerLon: 40.6,
    zoom: 7.2,
    packFile: 'ryazan.pmtiles',
    maxZoom: 13,
    box: GeoBox(53.25, 38.60, 55.45, 42.65),
  ),
  Region(
    code: 'smolensk',
    nameRu: 'Смоленская область',
    district: FederalDistrict.central,
    osmRelation: 81996,
    centerLat: 54.8,
    centerLon: 33.0,
    zoom: 7.0,
    packFile: 'smolensk.pmtiles',
    maxZoom: 13,
    box: GeoBox(53.40, 30.75, 56.10, 35.40),
  ),
  Region(
    code: 'tambov',
    nameRu: 'Тамбовская область',
    district: FederalDistrict.central,
    osmRelation: 72180,
    centerLat: 52.7,
    centerLon: 41.5,
    zoom: 7.3,
    packFile: 'tambov.pmtiles',
    maxZoom: 13,
    box: GeoBox(51.55, 39.85, 53.85, 43.25),
  ),
  Region(
    code: 'tver',
    nameRu: 'Тверская область',
    district: FederalDistrict.central,
    osmRelation: 2095259,
    centerLat: 57.1,
    centerLon: 34.9,
    zoom: 6.7,
    packFile: 'tver.pmtiles',
    maxZoom: 13,
    box: GeoBox(55.55, 30.80, 58.90, 38.45),
  ),
  Region(
    code: 'tula',
    nameRu: 'Тульская область',
    district: FederalDistrict.central,
    osmRelation: 81993,
    centerLat: 54.0,
    centerLon: 37.6,
    zoom: 7.5,
    packFile: 'tula.pmtiles',
    maxZoom: 13,
    box: GeoBox(52.95, 35.85, 54.85, 39.00),
  ),
  Region(
    code: 'yaroslavl',
    nameRu: 'Ярославская область',
    district: FederalDistrict.central,
    osmRelation: 81994,
    centerLat: 57.8,
    centerLon: 39.3,
    zoom: 7.3,
    packFile: 'yaroslavl.pmtiles',
    maxZoom: 13,
    box: GeoBox(56.50, 37.30, 59.05, 41.30),
  ),

  // === Северо-Западный ФО (11) ===
  Region(
    code: 'arkhangelsk',
    nameRu: 'Архангельская область',
    district: FederalDistrict.northwestern,
    osmRelation: 140337,
    centerLat: 63.5,
    centerLon: 43.0,
    zoom: 5.5,
    packFile: 'arkhangelsk.pmtiles',
    maxZoom: 12,
    box: GeoBox(60.65, 35.80, 66.85, 50.25),
  ),
  Region(
    code: 'vologda',
    nameRu: 'Вологодская область',
    district: FederalDistrict.northwestern,
    osmRelation: 115106,
    centerLat: 59.9,
    centerLon: 40.5,
    zoom: 6.2,
    packFile: 'vologda.pmtiles',
    maxZoom: 13,
    box: GeoBox(58.40, 34.70, 61.65, 47.20),
  ),
  Region(
    code: 'kaliningrad',
    nameRu: 'Калининградская область',
    district: FederalDistrict.northwestern,
    osmRelation: 103906,
    centerLat: 54.7,
    centerLon: 21.2,
    zoom: 7.8,
    packFile: 'kaliningrad.pmtiles',
    maxZoom: 14,
    box: GeoBox(54.28, 19.60, 55.35, 22.92),
  ),
  Region(
    code: 'karelia',
    nameRu: 'Республика Карелия',
    district: FederalDistrict.northwestern,
    osmRelation: 393980,
    centerLat: 63.1,
    centerLon: 33.4,
    zoom: 6.0,
    packFile: 'karelia.pmtiles',
    maxZoom: 13,
    box: GeoBox(60.65, 29.30, 66.70, 37.95),
  ),
  Region(
    code: 'komi',
    nameRu: 'Республика Коми',
    district: FederalDistrict.northwestern,
    osmRelation: 115136,
    centerLat: 64.0,
    centerLon: 54.5,
    zoom: 5.4,
    packFile: 'komi.pmtiles',
    maxZoom: 12,
    box: GeoBox(59.20, 45.40, 68.45, 66.30),
  ),
  Region(
    code: 'leningrad',
    nameRu: 'Ленинградская область',
    district: FederalDistrict.northwestern,
    osmRelation: 176095,
    centerLat: 60.0,
    centerLon: 31.8,
    zoom: 6.7,
    packFile: 'leningrad.pmtiles',
    maxZoom: 13,
    box: GeoBox(58.40, 27.75, 61.35, 35.75),
  ),
  Region(
    code: 'murmansk',
    nameRu: 'Мурманская область',
    district: FederalDistrict.northwestern,
    osmRelation: 2099216,
    centerLat: 68.0,
    centerLon: 34.5,
    zoom: 6.0,
    packFile: 'murmansk.pmtiles',
    maxZoom: 13,
    box: GeoBox(66.05, 28.40, 70.00, 41.50),
  ),
  Region(
    code: 'nenets',
    nameRu: 'Ненецкий автономный округ',
    district: FederalDistrict.northwestern,
    osmRelation: 274048,
    centerLat: 67.6,
    centerLon: 54.0,
    zoom: 5.6,
    packFile: 'nenets.pmtiles',
    maxZoom: 12,
    box: GeoBox(65.80, 43.15, 70.55, 65.50),
  ),
  Region(
    code: 'novgorod',
    nameRu: 'Новгородская область',
    district: FederalDistrict.northwestern,
    osmRelation: 89331,
    centerLat: 58.4,
    centerLon: 32.6,
    zoom: 7.0,
    packFile: 'novgorod.pmtiles',
    maxZoom: 13,
    box: GeoBox(56.95, 29.60, 59.45, 36.25),
  ),
  Region(
    code: 'pskov',
    nameRu: 'Псковская область',
    district: FederalDistrict.northwestern,
    osmRelation: 155262,
    centerLat: 57.3,
    centerLon: 29.2,
    zoom: 7.0,
    packFile: 'pskov.pmtiles',
    maxZoom: 13,
    box: GeoBox(55.55, 27.30, 59.05, 31.55),
  ),
  Region(
    code: 'spb',
    nameRu: 'Санкт-Петербург',
    district: FederalDistrict.northwestern,
    osmRelation: 337422,
    centerLat: 59.94,
    centerLon: 30.31,
    zoom: 9.8,
    packFile: 'spb.pmtiles',
    maxZoom: 14,
    box: GeoBox(59.63, 29.42, 60.25, 30.76),
  ),

  // === Южный ФО (8) ===
  Region(
    code: 'adygea',
    nameRu: 'Республика Адыгея',
    district: FederalDistrict.southern,
    osmRelation: 253256,
    centerLat: 44.6,
    centerLon: 40.1,
    zoom: 8.3,
    packFile: 'adygea.pmtiles',
    maxZoom: 14,
    box: GeoBox(43.75, 38.70, 45.22, 40.80),
  ),
  Region(
    code: 'astrakhan',
    nameRu: 'Астраханская область',
    district: FederalDistrict.southern,
    osmRelation: 112819,
    centerLat: 47.0,
    centerLon: 47.6,
    zoom: 6.8,
    packFile: 'astrakhan.pmtiles',
    maxZoom: 13,
    box: GeoBox(45.50, 44.95, 48.90, 49.30),
  ),
  Region(
    code: 'volgograd',
    nameRu: 'Волгоградская область',
    district: FederalDistrict.southern,
    osmRelation: 77665,
    centerLat: 49.6,
    centerLon: 44.2,
    zoom: 6.5,
    packFile: 'volgograd.pmtiles',
    maxZoom: 13,
    box: GeoBox(47.40, 41.15, 51.25, 47.45),
  ),
  Region(
    code: 'kalmykia',
    nameRu: 'Республика Калмыкия',
    district: FederalDistrict.southern,
    osmRelation: 108083,
    centerLat: 46.5,
    centerLon: 45.2,
    zoom: 6.8,
    packFile: 'kalmykia.pmtiles',
    maxZoom: 13,
    box: GeoBox(44.75, 41.60, 48.25, 47.70),
  ),
  Region(
    code: 'krasnodar',
    nameRu: 'Краснодарский край',
    district: FederalDistrict.southern,
    osmRelation: 108082,
    centerLat: 45.1,
    centerLon: 39.2,
    zoom: 6.8,
    packFile: 'krasnodar.pmtiles',
    maxZoom: 13,
    box: GeoBox(43.38, 36.55, 46.88, 41.75),
  ),
  Region(
    code: 'crimea',
    nameRu: 'Республика Крым',
    district: FederalDistrict.southern,
    osmRelation: 3795586,
    centerLat: 45.2,
    centerLon: 34.4,
    zoom: 7.4,
    packFile: 'crimea.pmtiles',
    maxZoom: 13,
    box: GeoBox(44.38, 32.45, 46.23, 36.65),
  ),
  Region(
    code: 'rostov',
    nameRu: 'Ростовская область',
    district: FederalDistrict.southern,
    osmRelation: 85606,
    centerLat: 47.8,
    centerLon: 41.2,
    zoom: 6.6,
    packFile: 'rostov.pmtiles',
    maxZoom: 13,
    box: GeoBox(45.90, 38.20, 50.25, 44.35),
  ),
  Region(
    code: 'sevastopol',
    nameRu: 'Севастополь',
    district: FederalDistrict.southern,
    osmRelation: 3788485,
    centerLat: 44.60,
    centerLon: 33.53,
    zoom: 10.2,
    packFile: 'sevastopol.pmtiles',
    maxZoom: 14,
    box: GeoBox(44.38, 33.36, 44.86, 33.90),
  ),

  // === Северо-Кавказский ФО (7) ===
  Region(
    code: 'dagestan',
    nameRu: 'Республика Дагестан',
    district: FederalDistrict.northCaucasian,
    osmRelation: 109876,
    centerLat: 43.0,
    centerLon: 46.9,
    zoom: 7.0,
    packFile: 'dagestan.pmtiles',
    maxZoom: 13,
    box: GeoBox(41.15, 45.10, 44.95, 48.65),
  ),
  Region(
    code: 'ingushetia',
    nameRu: 'Республика Ингушетия',
    district: FederalDistrict.northCaucasian,
    osmRelation: 253252,
    centerLat: 43.2,
    centerLon: 44.8,
    zoom: 8.8,
    packFile: 'ingushetia.pmtiles',
    maxZoom: 14,
    box: GeoBox(42.65, 44.45, 43.62, 45.25),
  ),
  Region(
    code: 'kabardino_balkaria',
    nameRu: 'Кабардино-Балкарская Республика',
    district: FederalDistrict.northCaucasian,
    osmRelation: 109879,
    centerLat: 43.5,
    centerLon: 43.4,
    zoom: 8.2,
    packFile: 'kabardino_balkaria.pmtiles',
    maxZoom: 14,
    box: GeoBox(42.85, 42.35, 44.05, 44.45),
  ),
  Region(
    code: 'karachay_cherkessia',
    nameRu: 'Карачаево-Черкесская Республика',
    district: FederalDistrict.northCaucasian,
    osmRelation: 109878,
    centerLat: 43.8,
    centerLon: 41.8,
    zoom: 8.2,
    packFile: 'karachay_cherkessia.pmtiles',
    maxZoom: 14,
    box: GeoBox(43.15, 40.70, 44.50, 42.60),
  ),
  Region(
    code: 'north_ossetia',
    nameRu: 'Республика Северная Осетия — Алания',
    district: FederalDistrict.northCaucasian,
    osmRelation: 110032,
    centerLat: 43.1,
    centerLon: 44.3,
    zoom: 8.5,
    packFile: 'north_ossetia.pmtiles',
    maxZoom: 14,
    box: GeoBox(42.55, 43.35, 43.85, 44.95),
  ),
  Region(
    code: 'stavropol',
    nameRu: 'Ставропольский край',
    district: FederalDistrict.northCaucasian,
    osmRelation: 108081,
    centerLat: 45.0,
    centerLon: 43.3,
    zoom: 7.0,
    packFile: 'stavropol.pmtiles',
    maxZoom: 13,
    box: GeoBox(43.65, 40.80, 46.25, 45.75),
  ),
  Region(
    code: 'chechnya',
    nameRu: 'Чеченская Республика',
    district: FederalDistrict.northCaucasian,
    osmRelation: 109877,
    centerLat: 43.3,
    centerLon: 45.7,
    zoom: 8.1,
    packFile: 'chechnya.pmtiles',
    maxZoom: 14,
    box: GeoBox(42.45, 44.80, 44.05, 46.65),
  ),

  // === Приволжский ФО (14) ===
  Region(
    code: 'bashkortostan',
    nameRu: 'Республика Башкортостан',
    district: FederalDistrict.volga,
    osmRelation: 77677,
    centerLat: 54.3,
    centerLon: 56.5,
    zoom: 6.4,
    packFile: 'bashkortostan.pmtiles',
    maxZoom: 13,
    box: GeoBox(51.55, 53.15, 56.55, 60.05),
  ),
  Region(
    code: 'kirov',
    nameRu: 'Кировская область',
    district: FederalDistrict.volga,
    osmRelation: 115100,
    centerLat: 58.6,
    centerLon: 49.8,
    zoom: 6.4,
    packFile: 'kirov.pmtiles',
    maxZoom: 13,
    box: GeoBox(56.05, 46.25, 61.10, 53.95),
  ),
  Region(
    code: 'mari_el',
    nameRu: 'Республика Марий Эл',
    district: FederalDistrict.volga,
    osmRelation: 115114,
    centerLat: 56.6,
    centerLon: 47.9,
    zoom: 7.7,
    packFile: 'mari_el.pmtiles',
    maxZoom: 13,
    box: GeoBox(55.85, 45.60, 57.35, 50.25),
  ),
  Region(
    code: 'mordovia',
    nameRu: 'Республика Мордовия',
    district: FederalDistrict.volga,
    osmRelation: 72196,
    centerLat: 54.4,
    centerLon: 44.4,
    zoom: 7.6,
    packFile: 'mordovia.pmtiles',
    maxZoom: 13,
    box: GeoBox(53.60, 42.15, 55.20, 46.75),
  ),
  Region(
    code: 'nizhny_novgorod',
    nameRu: 'Нижегородская область',
    district: FederalDistrict.volga,
    osmRelation: 72195,
    centerLat: 56.3,
    centerLon: 44.5,
    zoom: 6.8,
    packFile: 'nizhny_novgorod.pmtiles',
    maxZoom: 13,
    box: GeoBox(54.45, 41.70, 58.10, 47.80),
  ),
  Region(
    code: 'orenburg',
    nameRu: 'Оренбургская область',
    district: FederalDistrict.volga,
    osmRelation: 77669,
    centerLat: 51.8,
    centerLon: 55.5,
    zoom: 6.3,
    packFile: 'orenburg.pmtiles',
    maxZoom: 13,
    box: GeoBox(50.45, 50.75, 54.40, 61.75),
  ),
  Region(
    code: 'penza',
    nameRu: 'Пензенская область',
    district: FederalDistrict.volga,
    osmRelation: 72182,
    centerLat: 53.2,
    centerLon: 44.6,
    zoom: 7.2,
    packFile: 'penza.pmtiles',
    maxZoom: 13,
    box: GeoBox(52.30, 42.05, 54.05, 46.95),
  ),
  Region(
    code: 'perm',
    nameRu: 'Пермский край',
    district: FederalDistrict.volga,
    osmRelation: 115135,
    centerLat: 59.0,
    centerLon: 56.3,
    zoom: 6.2,
    packFile: 'perm.pmtiles',
    maxZoom: 13,
    box: GeoBox(56.10, 51.75, 61.70, 59.55),
  ),
  Region(
    code: 'samara',
    nameRu: 'Самарская область',
    district: FederalDistrict.volga,
    osmRelation: 72194,
    centerLat: 53.3,
    centerLon: 50.3,
    zoom: 7.0,
    packFile: 'samara.pmtiles',
    maxZoom: 13,
    box: GeoBox(51.75, 47.90, 54.70, 52.60),
  ),
  Region(
    code: 'saratov',
    nameRu: 'Саратовская область',
    district: FederalDistrict.volga,
    osmRelation: 72193,
    centerLat: 51.6,
    centerLon: 46.8,
    zoom: 6.6,
    packFile: 'saratov.pmtiles',
    maxZoom: 13,
    box: GeoBox(49.75, 42.50, 52.85, 50.90),
  ),
  Region(
    code: 'tatarstan',
    nameRu: 'Республика Татарстан',
    district: FederalDistrict.volga,
    osmRelation: 79374,
    centerLat: 55.4,
    centerLon: 50.9,
    zoom: 7.0,
    packFile: 'tatarstan.pmtiles',
    maxZoom: 13,
    box: GeoBox(53.95, 47.25, 56.70, 54.35),
  ),
  Region(
    code: 'udmurtia',
    nameRu: 'Удмуртская Республика',
    district: FederalDistrict.volga,
    osmRelation: 115134,
    centerLat: 57.1,
    centerLon: 52.8,
    zoom: 7.2,
    packFile: 'udmurtia.pmtiles',
    maxZoom: 13,
    box: GeoBox(55.85, 51.15, 58.55, 54.45),
  ),
  Region(
    code: 'ulyanovsk',
    nameRu: 'Ульяновская область',
    district: FederalDistrict.volga,
    osmRelation: 72192,
    centerLat: 53.9,
    centerLon: 47.9,
    zoom: 7.3,
    packFile: 'ulyanovsk.pmtiles',
    maxZoom: 13,
    box: GeoBox(52.50, 45.75, 54.90, 50.25),
  ),
  Region(
    code: 'chuvashia',
    nameRu: 'Чувашская Республика',
    district: FederalDistrict.volga,
    osmRelation: 80513,
    centerLat: 55.6,
    centerLon: 47.2,
    zoom: 7.8,
    packFile: 'chuvashia.pmtiles',
    maxZoom: 13,
    box: GeoBox(54.60, 45.95, 56.40, 48.50),
  ),

  // === Уральский ФО (6) ===
  Region(
    code: 'kurgan',
    nameRu: 'Курганская область',
    district: FederalDistrict.ural,
    osmRelation: 140290,
    centerLat: 55.5,
    centerLon: 64.9,
    zoom: 6.8,
    packFile: 'kurgan.pmtiles',
    maxZoom: 13,
    box: GeoBox(54.15, 62.00, 56.90, 68.75),
  ),
  Region(
    code: 'sverdlovsk',
    nameRu: 'Свердловская область',
    district: FederalDistrict.ural,
    osmRelation: 79379,
    centerLat: 58.6,
    centerLon: 61.5,
    zoom: 6.0,
    packFile: 'sverdlovsk.pmtiles',
    maxZoom: 13,
    box: GeoBox(56.05, 57.20, 61.95, 66.20),
  ),
  Region(
    code: 'tyumen',
    nameRu: 'Тюменская область',
    district: FederalDistrict.ural,
    osmRelation: 140291,
    centerLat: 57.3,
    centerLon: 68.5,
    zoom: 6.3,
    packFile: 'tyumen.pmtiles',
    maxZoom: 13,
    box: GeoBox(55.20, 64.80, 60.05, 75.20),
  ),
  Region(
    code: 'khanty_mansi',
    nameRu: 'Ханты-Мансийский автономный округ — Югра',
    district: FederalDistrict.ural,
    osmRelation: 140296,
    centerLat: 61.5,
    centerLon: 71.0,
    zoom: 5.3,
    packFile: 'khanty_mansi.pmtiles',
    maxZoom: 12,
    box: GeoBox(58.45, 59.15, 65.70, 85.95),
  ),
  Region(
    code: 'chelyabinsk',
    nameRu: 'Челябинская область',
    district: FederalDistrict.ural,
    osmRelation: 77687,
    centerLat: 54.4,
    centerLon: 60.5,
    zoom: 6.6,
    packFile: 'chelyabinsk.pmtiles',
    maxZoom: 13,
    box: GeoBox(51.95, 57.10, 56.40, 63.45),
  ),
  Region(
    code: 'yamalo_nenets',
    nameRu: 'Ямало-Ненецкий автономный округ',
    district: FederalDistrict.ural,
    osmRelation: 191706,
    centerLat: 67.2,
    centerLon: 74.5,
    zoom: 4.9,
    packFile: 'yamalo_nenets.pmtiles',
    maxZoom: 12,
    box: GeoBox(62.20, 62.00, 73.55, 86.25),
  ),

  // === Дальневосточный ФО (11) ===
  Region(
    code: 'amur',
    nameRu: 'Амурская область',
    district: FederalDistrict.farEastern,
    osmRelation: 147166,
    centerLat: 53.3,
    centerLon: 127.8,
    zoom: 5.6,
    packFile: 'amur.pmtiles',
    maxZoom: 12,
    box: GeoBox(48.80, 119.60, 57.10, 134.95),
  ),
  Region(
    code: 'buryatia',
    nameRu: 'Республика Бурятия',
    district: FederalDistrict.farEastern,
    osmRelation: 145729,
    centerLat: 53.5,
    centerLon: 109.5,
    zoom: 5.7,
    packFile: 'buryatia.pmtiles',
    maxZoom: 12,
    box: GeoBox(49.90, 98.65, 57.30, 116.95),
  ),
  Region(
    code: 'jewish_ao',
    nameRu: 'Еврейская автономная область',
    district: FederalDistrict.farEastern,
    osmRelation: 147167,
    centerLat: 48.5,
    centerLon: 132.5,
    zoom: 7.4,
    packFile: 'jewish_ao.pmtiles',
    maxZoom: 13,
    box: GeoBox(47.60, 130.50, 49.50, 135.05),
  ),
  Region(
    code: 'zabaykalsky',
    nameRu: 'Забайкальский край',
    district: FederalDistrict.farEastern,
    osmRelation: 145730,
    centerLat: 53.0,
    centerLon: 116.0,
    zoom: 5.6,
    packFile: 'zabaykalsky.pmtiles',
    maxZoom: 12,
    box: GeoBox(49.10, 107.70, 58.45, 122.15),
  ),
  Region(
    code: 'kamchatka',
    nameRu: 'Камчатский край',
    district: FederalDistrict.farEastern,
    osmRelation: 151233,
    centerLat: 56.5,
    centerLon: 160.0,
    zoom: 5.2,
    packFile: 'kamchatka.pmtiles',
    maxZoom: 12,
    box: GeoBox(50.80, 155.30, 65.05, 174.60),
  ),
  Region(
    code: 'magadan',
    nameRu: 'Магаданская область',
    district: FederalDistrict.farEastern,
    osmRelation: 151228,
    centerLat: 62.5,
    centerLon: 153.5,
    zoom: 5.3,
    packFile: 'magadan.pmtiles',
    maxZoom: 12,
    box: GeoBox(58.80, 144.80, 66.35, 163.55),
  ),
  Region(
    code: 'primorye',
    nameRu: 'Приморский край',
    district: FederalDistrict.farEastern,
    osmRelation: 151225,
    centerLat: 45.0,
    centerLon: 135.0,
    zoom: 6.2,
    packFile: 'primorye.pmtiles',
    maxZoom: 13,
    box: GeoBox(42.25, 130.35, 48.55, 139.05),
  ),
  Region(
    code: 'sakha',
    nameRu: 'Республика Саха (Якутия)',
    district: FederalDistrict.farEastern,
    osmRelation: 151234,
    centerLat: 64.0,
    centerLon: 129.0,
    zoom: 4.3,
    packFile: 'sakha.pmtiles',
    maxZoom: 11,
    box: GeoBox(55.45, 105.50, 76.95, 162.90),
  ),
  Region(
    code: 'sakhalin',
    nameRu: 'Сахалинская область',
    district: FederalDistrict.farEastern,
    osmRelation: 394235,
    centerLat: 49.5,
    centerLon: 143.0,
    zoom: 6.0,
    packFile: 'sakhalin.pmtiles',
    maxZoom: 13,
    box: GeoBox(43.35, 141.15, 54.45, 156.55),
  ),
  Region(
    code: 'khabarovsk',
    nameRu: 'Хабаровский край',
    district: FederalDistrict.farEastern,
    osmRelation: 151223,
    centerLat: 54.5,
    centerLon: 136.5,
    zoom: 5.0,
    packFile: 'khabarovsk.pmtiles',
    maxZoom: 12,
    box: GeoBox(46.55, 130.35, 62.55, 147.60),
  ),
  Region(
    code: 'chukotka',
    nameRu: 'Чукотский автономный округ',
    district: FederalDistrict.farEastern,
    osmRelation: 151231,
    centerLat: 66.5,
    centerLon: 171.0,
    zoom: 4.9,
    packFile: 'chukotka.pmtiles',
    maxZoom: 11,
    box: GeoBox(61.90, 157.80, 71.60, -169.00),
  ),
];

/// Карта прямоугольников по коду региона (для обратной совместимости).
final Map<String, GeoBox> kRegionBoxes = {
  for (final r in kRegions) r.code: r.box,
};

/// Найти регион по коду; если неизвестен — регион по умолчанию (Хакасия).
Region regionByCode(String code) =>
    kRegions.firstWhere((r) => r.code == code, orElse: () => kRegions.first);

/// Найти регион по коду или вернуть null.
Region? tryRegionByCode(String? code) {
  if (code == null || code.isEmpty) return null;
  for (final r in kRegions) {
    if (r.code == code) return r;
  }
  return null;
}

String _normQuery(String s) => s.trim().toLowerCase().replaceAll('ё', 'е');

/// Поиск регионов по названию, федеральному округу или коду (без учёта регистра и ё/е).
List<Region> searchRegions(String query) {
  final q = _normQuery(query);
  if (q.isEmpty) return kRegions;
  final exactPrefix = <Region>[];
  final contains = <Region>[];
  for (final r in kRegions) {
    final name = _normQuery(r.nameRu);
    final dist = _normQuery(r.district.nameRu);
    final code = r.code.toLowerCase();
    if (name.startsWith(q)) {
      exactPrefix.add(r);
    } else if (name.contains(q) || dist.contains(q) || code.contains(q)) {
      contains.add(r);
    }
  }
  exactPrefix.sort((a, b) => a.nameRu.compareTo(b.nameRu));
  contains.sort((a, b) => a.nameRu.compareTo(b.nameRu));
  return [...exactPrefix, ...contains];
}

/// Группировка регионов по федеральным округам (внутри округа — по алфавиту).
Map<FederalDistrict, List<Region>> regionsByDistrict([Iterable<Region>? source]) {
  final map = <FederalDistrict, List<Region>>{};
  for (final d in FederalDistrict.values) {
    map[d] = <Region>[];
  }
  for (final r in source ?? kRegions) {
    map[r.district]!.add(r);
  }
  for (final list in map.values) {
    list.sort((a, b) => a.nameRu.compareTo(b.nameRu));
  }
  map.removeWhere((_, v) => v.isEmpty);
  return map;
}

double _haversineKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0;
  final dLat = (lat2 - lat1) * math.pi / 180.0;
  final dLon = (lon2 - lon1) * math.pi / 180.0;
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(lat1 * math.pi / 180.0) *
          math.cos(lat2 * math.pi / 180.0) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return r * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

/// Автоопределение региона РФ по GPS-координатам:
/// сначала отбираем регионы, в чей прямоугольник попадает точка, затем выбираем
/// лучший (компактные города-анклавы вроде Москвы/СПб/Севастополя имеют приоритет
/// внутри своей границы, среди остальных — ближайший к центру региона).
/// Если точка не попадает ни в один регион РФ, возвращает null.
Region? detectRegionByCoordinates(double lat, double lon) {
  final hits = <Region>[
    for (final r in kRegions)
      if (r.box.contains(lat, lon)) r,
  ];
  if (hits.isEmpty) return null;
  if (hits.length == 1) return hits.first;

  // Если точка попала в компактный регион (Москва, Санкт-Петербург, Севастополь, Адыгея и т.п.),
  // у которого площадь < 1.5 кв. градуса, отдаём ему приоритет перед окружающим большим регионом.
  final small = hits.where((r) => r.box.approxAreaDeg2 < 1.5).toList();
  final candidates = small.isNotEmpty ? small : hits;

  Region best = candidates.first;
  var bestScore = _scoreCandidate(best, lat, lon);
  for (var i = 1; i < candidates.length; i++) {
    final c = candidates[i];
    final sc = _scoreCandidate(c, lat, lon);
    if (sc < bestScore) {
      best = c;
      bestScore = sc;
    }
  }
  return best;
}

double _scoreCandidate(Region r, double lat, double lon) {
  final dist = _haversineKm(lat, lon, r.centerLat, r.centerLon);
  // Лёгкая поправка на размер региона, чтобы при равной близости побеждал более точный регион.
  return dist + math.sqrt(r.box.approxAreaDeg2) * 4.0;
}

extension RegionBoxX on Region {
  /// Попадает ли точка в прямоугольник региона.
  bool containsPoint(double lat, double lon) => box.contains(lat, lon);
}

/// Попадает ли точка хотя бы в один регион РФ.
bool inAnyRegion(double lat, double lon) => kRegions.any((r) => r.box.contains(lat, lon));
