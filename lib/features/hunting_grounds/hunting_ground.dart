/// Охотничье угодье (охотхозяйство). Границы только из официальных источников,
/// у каждой записи есть источник и дата. Пользовательские контуры помечаются [userAdded].
class HuntingGround {
  const HuntingGround({
    this.id,
    required this.regionCode,
    required this.name,
    required this.geometry,
    this.kind = 'hunting_ground',
    this.user,
    this.legalRef,
    this.sourceUrl,
    this.sourceDate,
    this.verified = false,
    this.userAdded = false,
  });

  final int? id;
  final String regionCode;
  final String name;

  /// GeoJSON Polygon или MultiPolygon (lon, lat).
  final Map<String, dynamic> geometry;
  final String kind;
  final String? user;
  final String? legalRef;
  final String? sourceUrl;
  final String? sourceDate;
  final bool verified;
  final bool userAdded;

  factory HuntingGround.fromRow(
    Map<String, Object?> r,
    Map<String, dynamic> geometry,
  ) {
    return HuntingGround(
      id: r['id'] as int?,
      regionCode: (r['region_code'] as String?) ?? '',
      name: r['name'] as String,
      geometry: geometry,
      kind: (r['kind'] as String?) ?? 'hunting_ground',
      user: r['user'] as String?,
      legalRef: r['legal_ref'] as String?,
      sourceUrl: r['source_url'] as String?,
      sourceDate: r['source_date'] as String?,
      verified: (r['verified'] as int? ?? 0) == 1,
      userAdded: (r['user_added'] as int? ?? 0) == 1,
    );
  }

  /// GeoJSON Feature для слоя карты. В свойствах есть подпись, источник и дата.
  Map<String, dynamic> toFeature() => {
    'type': 'Feature',
    'id': id,
    'properties': {
      'name': name,
      'kind': kind,
      'user': user,
      'legal_ref': legalRef,
      'source_url': sourceUrl,
      'source_date': sourceDate,
      'verified': verified,
      'user_added': userAdded,
    },
    'geometry': geometry,
  };
}
