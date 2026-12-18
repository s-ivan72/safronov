import '../../../core/geo/bearing.dart' as geo;
import '../route_result.dart';

/// Способ передвижения на этапе мультимодального маршрута (v0.3.0).
///
/// Порядок в enum = порядок этапов в маршруте: машина, паром, лодка, пешком, без дороги.
/// Этапы необязательные: любой можно пропустить, но порядок не меняется.
enum TravelMode {
  car('Машина'),
  ferry('Паром'),
  boat('Лодка'),
  foot('Пешком'),
  offRoad('Без дороги'),
  bike('Велосипед');

  const TravelMode(this.labelRu);
  final String labelRu;

  /// Место в порядке этапов. Машина и паром на одном месте: дорога может идти через несколько паромов
  /// (машина → паром → машина).
  int get rank => switch (this) {
    TravelMode.car || TravelMode.ferry => 0,
    TravelMode.boat => 1,
    TravelMode.foot => 2,
    TravelMode.offRoad => 3,
    TravelMode.bike => 0,
  };
}

/// Скорости по умолчанию, км/ч. Это ЧЕРНОВЫЕ значения (требует проверки у Ивана),
/// пользователь сможет их поменять в настройках.
class DefaultSpeeds {
  const DefaultSpeeds({
    this.carKmh = 60,
    this.ferryKmh = 10,
    this.boatKmh = 15,
    this.footKmh = 4,
    this.offRoadKmh = 2,
    this.bikeKmh = 15,
  });

  final double carKmh;
  final double ferryKmh;
  final double boatKmh;
  final double footKmh;
  final double offRoadKmh;
  final double bikeKmh;

  double of(TravelMode m) => switch (m) {
    TravelMode.car => carKmh,
    TravelMode.ferry => ferryKmh,
    TravelMode.boat => boatKmh,
    TravelMode.foot => footKmh,
    TravelMode.offRoad => offRoadKmh,
    TravelMode.bike => bikeKmh,
  };

  /// Время (сек) на [distanceM] метров при скорости по умолчанию для [m].
  double secondsFor(TravelMode m, double distanceM) {
    final v = of(m);
    if (v <= 0) throw ArgumentError('Скорость должна быть больше нуля: $m');
    return distanceM / 1000 / v * 3600;
  }
}

/// Один этап маршрута: способ, расстояние, время и линия на карте.
class RouteStage {
  RouteStage({
    required this.mode,
    required this.distanceM,
    required this.durationS,
    required List<List<double>> geometry,
    this.bearingDeg,
    this.note,
  }) : geometry = List.unmodifiable(geometry) {
    if (distanceM < 0 || durationS < 0) {
      throw ArgumentError('Расстояние и время не могут быть отрицательными');
    }
    if (geometry.length < 2) {
      throw ArgumentError('У этапа должно быть минимум две точки');
    }
  }

  /// Этап «без дороги»: прямая от [fromLat],[fromLon] до [toLat],[toLon],
  /// с расстоянием (гаверсинус) и азимутом (градусы от севера по часовой).
  factory RouteStage.offRoad({
    required double fromLat,
    required double fromLon,
    required double toLat,
    required double toLon,
    DefaultSpeeds speeds = const DefaultSpeeds(),
  }) {
    final d = geo.distanceKm(fromLat, fromLon, toLat, toLon) * 1000;
    final b = geo.bearingDeg(fromLat, fromLon, toLat, toLon);
    return RouteStage(
      mode: TravelMode.offRoad,
      distanceM: d,
      durationS: speeds.secondsFor(TravelMode.offRoad, d),
      geometry: [
        [fromLon, fromLat],
        [toLon, toLat],
      ],
      bearingDeg: b,
      note: geo.straightLineText(fromLat, fromLon, toLat, toLon),
    );
  }

  /// Этап из ответа Valhalla (машина или пешком): расстояние и время берём из ответа.
  factory RouteStage.fromRouteResult(TravelMode mode, RouteResult r) =>
      RouteStage(
        mode: mode,
        distanceM: r.lengthKm * 1000,
        durationS: r.timeSeconds,
        geometry: r.shape,
      );

  final TravelMode mode;
  final double distanceM;
  final double durationS;

  /// Точки [lon, lat].
  final List<List<double>> geometry;

  /// Азимут, только для этапа «без дороги».
  final double? bearingDeg;
  final String? note;

  /// «Пешком: 3,2 км, 48 мин»
  String summaryRu() =>
      '${mode.labelRu}: ${distanceRu(distanceM)}, ${geo.durationRu(durationS)}';
}

/// Мультимодальный маршрут: этапы в порядке (машина и паромы) → лодка → пешком → без дороги.
/// Один и тот же способ может идти несколькими этапами подряд (например, две паромные линии).
class MultimodalRoute {
  MultimodalRoute(List<RouteStage> stages)
    : stages = List.unmodifiable(stages) {
    if (stages.isEmpty) throw ArgumentError('Маршрут без этапов');
    for (var i = 1; i < stages.length; i++) {
      if (stages[i].mode.rank < stages[i - 1].mode.rank) {
        throw ArgumentError(
          'Порядок этапов нарушен: ${stages[i - 1].mode.labelRu} → ${stages[i].mode.labelRu}',
        );
      }
    }
  }

  final List<RouteStage> stages;

  double get totalDistanceM => stages.fold(0, (s, e) => s + e.distanceM);
  double get totalDurationS => stages.fold(0, (s, e) => s + e.durationS);

  /// Какие способы реально есть в маршруте (без пропущенных).
  List<TravelMode> get modes => [for (final s in stages) s.mode];

  /// Строки для карточки маршрута + итог.
  List<String> summaryLinesRu() => [
    for (final s in stages) s.summaryRu(),
    'Всего: ${distanceRu(totalDistanceM)}, ${geo.durationRu(totalDurationS)}',
  ];

  /// GeoJSON для карты: каждая линия со свойством mode (чтобы раскрасить этапы по-разному).
  Map<String, dynamic> toGeoJson() => {
    'type': 'FeatureCollection',
    'features': [
      for (var i = 0; i < stages.length; i++)
        {
          'type': 'Feature',
          'properties': {
            'mode': stages[i].mode.name,
            'stage': i,
            'distanceM': stages[i].distanceM.round(),
            'durationS': stages[i].durationS.round(),
          },
          'geometry': {'type': 'LineString', 'coordinates': stages[i].geometry},
        },
    ],
  };
}

/// «850 м» / «3,2 км» / «350 км»
String distanceRu(double meters) {
  if (meters < 1000) return '${meters.round()} м';
  final km = meters / 1000;
  if (km >= 100) return '${km.round()} км';
  return '${km.toStringAsFixed(1).replaceAll('.', ',')} км';
}

/// Разбор тега OSM duration у паромов: «HH:MM», «HH:MM:SS» или минуты числом.
/// Возвращает секунды или null, если формат не распознан.
double? parseOsmDuration(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;
  final mins = int.tryParse(s);
  if (mins != null) return mins * 60.0;
  final parts = s.split(':');
  if (parts.length < 2 || parts.length > 3) return null;
  final n = parts.map(int.tryParse).toList();
  if (n.any((e) => e == null || e < 0)) return null;
  final h = n[0]!, m = n[1]!, sec = parts.length == 3 ? n[2]! : 0;
  if (m >= 60 || sec >= 60) return null;
  return (h * 3600 + m * 60 + sec).toDouble();
}
