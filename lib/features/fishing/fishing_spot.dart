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
  });

  final int? id;
  final String name;
  final String? note;
  final double lat;
  final double lon;
  final List<String> species;
  final Set<Season> seasons;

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
