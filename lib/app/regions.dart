/// Регионы с офлайн-подложкой карты, встроенной в APK (`assets/packs/<packFile>`).
///
/// [osmRelation]: номер relation границы в OpenStreetMap.
/// [centerLat]/[centerLon]/[zoom]: стартовое положение камеры (по середине области подложки).
/// [maxZoom]: до какого масштаба в подложке есть тайлы (дальше карта растягивается).
/// Подложки: Protomaps basemap (OSM), вырезаны по границе региона, см. tools/data/basemaps.md.
///
/// Чтобы убрать регион: удалить его запись отсюда и файл `assets/packs/<packFile>`
/// (папка `assets/packs/` подключена в pubspec целиком).
class Region {
  const Region({
    required this.code,
    required this.nameRu,
    required this.osmRelation,
    required this.centerLat,
    required this.centerLon,
    required this.zoom,
    required this.packFile,
    required this.maxZoom,
  });

  final String code;
  final String nameRu;
  final int osmRelation;
  final double centerLat;
  final double centerLon;
  final double zoom;
  final String packFile;
  final int maxZoom;
}

/// Первый в списке: регион по умолчанию (Хакасия: основной для проверки).
const List<Region> kRegions = [
  Region(
    code: 'khakassia',
    nameRu: 'Республика Хакасия',
    osmRelation: 190911,
    centerLat: 53.4,
    centerLon: 90.1,
    zoom: 7.0,
    packFile: 'khakassia.pmtiles',
    maxZoom: 14,
  ),
  Region(
    code: 'altai',
    nameRu: 'Республика Алтай',
    osmRelation: 145194,
    centerLat: 50.9,
    centerLon: 86.9,
    zoom: 6.6,
    packFile: 'altai_rep.pmtiles',
    maxZoom: 13,
  ),
  Region(
    code: 'altai_krai',
    nameRu: 'Алтайский край',
    osmRelation: 144764,
    centerLat: 52.6,
    centerLon: 82.6,
    zoom: 6.3,
    packFile: 'altai_krai.pmtiles',
    maxZoom: 12,
  ),
  Region(
    code: 'tyva',
    nameRu: 'Республика Тыва',
    osmRelation: 145195,
    centerLat: 51.6,
    centerLon: 94.6,
    zoom: 6.0,
    packFile: 'tyva.pmtiles',
    maxZoom: 13,
  ),
  Region(
    // Код прежний (данные в БД с ним остаются). Подложка обрезана по 60,6° с. ш.
    code: 'krasnoyarsk',
    nameRu: 'Красноярский край (юг, до Северо-Енисейска)',
    osmRelation: 190090,
    centerLat: 57.3,
    centerLon: 93.5,
    zoom: 5.2,
    packFile: 'krasnoyarsk_south.pmtiles',
    maxZoom: 13,
  ),
];

Region regionByCode(String code) =>
    kRegions.firstWhere((r) => r.code == code, orElse: () => kRegions.first);
