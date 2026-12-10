/// Наблюдение за льдом или уровнем воды. Всегда с датой измерения и источником.
enum ObservationKind {
  iceThicknessCm('ice_thickness_cm', 'Толщина льда, см'),
  waterLevelCm('water_level_cm', 'Уровень воды, см');

  const ObservationKind(this.dbValue, this.titleRu);
  final String dbValue;
  final String titleRu;

  static ObservationKind fromDb(String v) =>
      ObservationKind.values.firstWhere((k) => k.dbValue == v);
}

class IceWaterObservation {
  const IceWaterObservation({
    this.id,
    required this.kind,
    required this.value,
    required this.observedAt,
    this.waterName,
    this.lat,
    this.lon,
    this.source = 'user',
    this.sourceUrl,
    this.note,
  });

  final int? id;
  final ObservationKind kind;
  final double value;
  final DateTime observedAt;
  final String? waterName;
  final double? lat;
  final double? lon;

  /// 'user' или 'official'
  final String source;
  final String? sourceUrl;
  final String? note;

  factory IceWaterObservation.fromRow(Map<String, Object?> r) =>
      IceWaterObservation(
        id: r['id'] as int?,
        kind: ObservationKind.fromDb(r['kind'] as String),
        value: (r['value'] as num).toDouble(),
        observedAt: DateTime.parse(r['observed_at'] as String),
        waterName: r['water_name'] as String?,
        lat: (r['lat'] as num?)?.toDouble(),
        lon: (r['lon'] as num?)?.toDouble(),
        source: (r['source'] as String?) ?? 'user',
        sourceUrl: r['source_url'] as String?,
        note: r['note'] as String?,
      );

  /// Точка для карты (только если есть координаты).
  Map<String, dynamic>? toFeature() {
    if (lat == null || lon == null) return null;
    return {
      'type': 'Feature',
      'id': id,
      'properties': {
        'kind': kind.dbValue,
        'value': value,
        'label': '${value.toStringAsFixed(0)} см',
        'water_name': waterName,
        'observed_at': observedAt.toIso8601String(),
        'source': source,
      },
      'geometry': {
        'type': 'Point',
        'coordinates': [lon, lat],
      },
    };
  }
}
