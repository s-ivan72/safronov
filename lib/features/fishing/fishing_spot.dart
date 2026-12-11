import '../../core/geo/seasons.dart';

/// Место рыбалки пользователя: рыбы и времена года.
/// Пустой список сезонов = круглый год.
class FishingSpot {
  const FishingSpot({
    this.id,
    required this.name,
    this.note,
    required this.lat,
    required this.lon,
    this.species = const [],
    this.seasons = const {},
    this.waterBody,
    this.favorite = false,
  });

  final int? id;
  final String name;
  final String? note;
  final double lat;
  final double lon;
  final List<String> species;
  final Set<Season> seasons;

  /// Река или водоём (для сортировки в «Моих местах»).
  final String? waterBody;

  /// В «Моих местах» (звёздочка). Личное, никуда не отправляется.
  final bool favorite;

  FishingSpot copyWith({bool? favorite}) => FishingSpot(
    id: id, name: name, note: note, lat: lat, lon: lon, species: species, seasons: seasons,
    waterBody: waterBody, favorite: favorite ?? this.favorite,
  );

  Map<String, Object?> toJson() => {
    'name': name, 'note': note, 'lat': lat, 'lon': lon, 'species': species,
    'seasons': Season.values.where(seasons.contains).map((s) => s.code).toList(),
    'water_body': waterBody, 'favorite': favorite,
  };

  static FishingSpot fromJson(Map<String, dynamic> j) => FishingSpot(
    name: '${j['name'] ?? ''}',
    note: j['note'] as String?,
    lat: (j['lat'] as num).toDouble(),
    lon: (j['lon'] as num).toDouble(),
    species: [for (final x in (j['species'] as List? ?? const [])) '$x'],
    seasons: {for (final x in (j['seasons'] as List? ?? const [])) ?Season.byCode('$x')},
    waterBody: j['water_body'] as String?,
    favorite: j['favorite'] == true,
  );

  bool get allYear => seasons.isEmpty;

  static List<String> _split(Object? v) => ((v as String?) ?? '')
      .split(',')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  static FishingSpot fromRow(Map<String, Object?> r) => FishingSpot(
    id: r['id'] as int?,
    name: (r['name'] as String?) ?? '',
    note: r['note'] as String?,
    lat: (r['lat'] as num).toDouble(),
    lon: (r['lon'] as num).toDouble(),
    species: _split(r['species']),
    seasons: _split(r['seasons']).map(Season.byCode).whereType<Season>().toSet(),
    waterBody: r['water_body'] as String?,
    favorite: (r['favorite'] as int? ?? 0) == 1,
  );

  /// Поля для БД (без id и дат).
  Map<String, Object?> toRow() {
    final ordered = Season.values.where(seasons.contains).toList();
    final months = ordered.expand((s) => s.months).toList()..sort();
    return {
      'name': name,
      'note': note,
      'lat': lat,
      'lon': lon,
      'species': species.join(','),
      'seasons': ordered.map((s) => s.code).join(','),
      'season_months': months.join(','),
      'water_body': waterBody,
      'favorite': favorite ? 1 : 0,
    };
  }

  String get seasonsText => allYear
      ? 'круглый год'
      : Season.values.where(seasons.contains).map((s) => s.titleRu.toLowerCase()).join(', ');

  String get label => species.isEmpty ? name : '$name (${species.take(3).join(', ')}${species.length > 3 ? '…' : ''})';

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

/// Фильтр мест рыбалки для карты и списка.
class FishingFilter {
  const FishingFilter({this.onlyCurrentSeason = true, this.fish = const {}});

  /// Показывать только места текущего времени года (и круглогодичные).
  final bool onlyCurrentSeason;

  /// Если не пусто: только места, где есть хотя бы одна из этих рыб.
  final Set<String> fish;

  FishingFilter copyWith({bool? onlyCurrentSeason, Set<String>? fish}) => FishingFilter(
    onlyCurrentSeason: onlyCurrentSeason ?? this.onlyCurrentSeason,
    fish: fish ?? this.fish,
  );

  bool matches(FishingSpot s, DateTime now) {
    if (onlyCurrentSeason && !s.allYear && !s.seasons.contains(Season.ofDate(now))) {
      return false;
    }
    if (fish.isNotEmpty && !s.species.any(fish.contains)) return false;
    return true;
  }

  List<FishingSpot> apply(List<FishingSpot> spots, DateTime now) =>
      spots.where((s) => matches(s, now)).toList();
}
