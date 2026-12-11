/// Солонец, поставленный пользователем.
class SaltLick {
  const SaltLick({
    this.id,
    required this.name,
    this.note,
    required this.lat,
    required this.lon,
    this.createdAt,
    this.updatedAt,
  });

  final int? id;
  final String name;
  final String? note;
  final double lat;
  final double lon;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  SaltLick copyWith({String? name, String? note, double? lat, double? lon}) =>
      SaltLick(
        id: id,
        name: name ?? this.name,
        note: note ?? this.note,
        lat: lat ?? this.lat,
        lon: lon ?? this.lon,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );

  static SaltLick fromRow(Map<String, Object?> r) => SaltLick(
    id: r['id'] as int?,
    name: (r['name'] as String?) ?? '',
    note: r['note'] as String?,
    lat: (r['lat'] as num).toDouble(),
    lon: (r['lon'] as num).toDouble(),
    createdAt: DateTime.tryParse((r['created_at'] as String?) ?? ''),
    updatedAt: DateTime.tryParse((r['updated_at'] as String?) ?? ''),
  );

  Map<String, Object?> toFeature() => {
    'type': 'Feature',
    'id': id,
    'properties': {'id': id, 'label': name},
    'geometry': {
      'type': 'Point',
      'coordinates': [lon, lat],
    },
  };
}
