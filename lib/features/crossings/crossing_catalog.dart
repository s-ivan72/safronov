import 'dart:convert';

/// Кто отвечает за переправы в регионе (с источником, откуда это известно).
class CrossingAuthority {
  const CrossingAuthority({required this.region, required this.name, required this.role, required this.url, required this.checkedOn, required this.verified, this.note});

  final String region;
  final String name;
  final String role;
  final String url;
  final String checkedOn;

  /// false: источник найден, но не прочитан или не подтверждён (требует проверки).
  final bool verified;
  final String? note;

  factory CrossingAuthority.fromJson(Map<String, dynamic> j) => CrossingAuthority(
        region: j['region'] as String,
        name: j['name'] as String,
        role: j['role'] as String,
        url: j['url'] as String,
        checkedOn: j['checkedOn'] as String,
        verified: j['verified'] as bool? ?? false,
        note: j['note'] as String?,
      );
}

/// Официальное сообщение об открытии/закрытии переправы.
class CrossingEvent {
  const CrossingEvent({required this.open, required this.dateIso, required this.dateText, required this.source, required this.url, required this.verified, this.loadT});

  final bool open;

  /// Дата, если она точно известна; иначе null (тогда смотреть dateText).
  final DateTime? dateIso;
  final String dateText;
  final num? loadT;
  final String source;
  final String url;
  final bool verified;

  factory CrossingEvent.fromJson(Map<String, dynamic> j) => CrossingEvent(
        open: j['status'] == 'open',
        dateIso: j['dateIso'] == null ? null : DateTime.parse(j['dateIso'] as String),
        dateText: j['dateText'] as String,
        loadT: j['loadT'] as num?,
        source: j['source'] as String,
        url: j['url'] as String,
        verified: j['verified'] as bool? ?? false,
      );

  String get statusRu => open ? 'открыта' : 'закрыта';
}

/// Ледовая переправа из собранного вручную набора (assets/data/ice_crossings.json).
class IceCrossing {
  const IceCrossing({required this.id, required this.region, required this.name, required this.river, required this.district, required this.responsible, required this.events, this.road, this.note, this.historical = false, this.lat, this.lon, this.coordMethod, this.nearFerry});

  final String id;
  final String region;
  final String name;
  final String river;
  final String district;
  final String? road;
  final String responsible;
  final List<CrossingEvent> events;
  final String? note;
  final bool historical;

  /// Координаты из OSM (см. tools/data/60_ice_crossings_coords.py): всегда «требует проверки», null = не найдено.
  final double? lat;
  final double? lon;
  final String? coordMethod;
  final String? nearFerry;

  /// Ключ для отметок пользователя.
  String get key => 'ice:$id';

  factory IceCrossing.fromJson(Map<String, dynamic> j) => IceCrossing(
        id: j['id'] as String,
        region: j['region'] as String,
        name: j['name'] as String,
        river: j['river'] as String,
        district: j['district'] as String,
        road: j['road'] as String?,
        responsible: j['responsible'] as String,
        note: j['note'] as String?,
        historical: j['historical'] as bool? ?? false,
        lat: (j['lat'] as num?)?.toDouble(),
        lon: (j['lon'] as num?)?.toDouble(),
        coordMethod: j['coordMethod'] as String?,
        nearFerry: j['nearFerry'] as String?,
        events: [for (final e in (j['events'] as List)) CrossingEvent.fromJson(e as Map<String, dynamic>)],
      );

  /// Последнее сообщение с точной датой, а если таких нет, последнее в списке.
  CrossingEvent? get latest {
    if (events.isEmpty) return null;
    final dated = events.where((e) => e.dateIso != null).toList()
      ..sort((a, b) => a.dateIso!.compareTo(b.dateIso!));
    return dated.isNotEmpty ? dated.last : events.last;
  }
}

class CrossingCatalog {
  const CrossingCatalog({required this.compiledOn, required this.authorities, required this.crossings});

  final String compiledOn;
  final List<CrossingAuthority> authorities;
  final List<IceCrossing> crossings;

  factory CrossingCatalog.parse(String json) {
    final j = jsonDecode(json) as Map<String, dynamic>;
    return CrossingCatalog(
      compiledOn: j['compiledOn'] as String,
      authorities: [for (final a in (j['authorities'] as List)) CrossingAuthority.fromJson(a as Map<String, dynamic>)],
      crossings: [for (final c in (j['crossings'] as List)) IceCrossing.fromJson(c as Map<String, dynamic>)],
    );
  }

  List<IceCrossing> crossingsIn(String region) => crossings.where((c) => c.region == region).toList();
  List<CrossingAuthority> authoritiesIn(String region) => authorities.where((a) => a.region == region).toList();
}
