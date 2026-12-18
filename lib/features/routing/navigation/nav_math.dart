import 'dart:math' as math;

import '../../../core/geo/track_math.dart';
import '../../map/compass_math.dart' show angleDelta, cardinalRu, normDeg;
import '../multimodal/multimodal_route.dart';

/// Подсказки «Поехали»: положение на маршруте, остаток, повороты и смена этапов. Без карты и без телефона,
/// чтобы проверять тестами.

/// Маршрут одной линией: точки, накопленное расстояние и этап каждого отрезка.
class NavPath {
  NavPath._(this.pts, this.cum, this.stageOfSeg, this.stageModes, this.stageNotes, this.stageDurS, this.stageStartM);

  final List<GeoPt> pts;

  /// Расстояние от начала до каждой точки, метры.
  final List<double> cum;

  /// Номер этапа для отрезка i (между точками i и i+1).
  final List<int> stageOfSeg;
  final List<TravelMode> stageModes;
  final List<String?> stageNotes;
  final List<double> stageDurS;

  /// Где начинается каждый этап, метры от начала маршрута.
  final List<double> stageStartM;

  double get totalM => cum.last;
  GeoPt get end => pts.last;

  factory NavPath.fromRoute(MultimodalRoute r) {
    final pts = <GeoPt>[];
    final seg = <int>[];
    final modes = <TravelMode>[];
    final notes = <String?>[];
    final durs = <double>[];
    final starts = <double>[];
    var total = 0.0;
    for (var si = 0; si < r.stages.length; si++) {
      final st = r.stages[si];
      modes.add(st.mode);
      notes.add(st.note);
      durs.add(st.durationS);
      starts.add(total);
      for (final g in st.geometry) {
        final p = GeoPt(g[1], g[0]);
        if (pts.isNotEmpty && distM(pts.last, p) < 0.5) continue;
        if (pts.isNotEmpty) {
          seg.add(si);
          total += distM(pts.last, p);
        }
        pts.add(p);
      }
    }
    if (pts.length < 2) throw ArgumentError('В маршруте меньше двух точек');
    final cum = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      cum.add(cum.last + distM(pts[i - 1], pts[i]));
    }
    return NavPath._(pts, cum, seg, modes, notes, durs, starts);
  }

  int stageAtM(double along) {
    var s = 0;
    for (var i = 0; i < stageStartM.length; i++) {
      if (along >= stageStartM[i] - 0.01) s = i;
    }
    return s;
  }

  double stageEndM(int s) => s + 1 < stageStartM.length ? stageStartM[s + 1] : totalM;
}

/// Где мы на маршруте.
class NavFix {
  const NavFix({required this.along, required this.offM, required this.seg, required this.stage});

  /// Пройдено по маршруту, метры.
  final double along;

  /// Расстояние от нас до линии маршрута, метры.
  final double offM;
  final int seg;
  final int stage;
}

/// Ближайшая точка на линии маршрута. [prevAlong]: где были раньше, чтобы на петлях и возвратах не перескочить
/// на «чужой» отрезок: из почти равных по расстоянию выбираем ближайший к прошлому месту вперёд,
/// но не раньше чем на 150 м назад.
NavFix projectOnPath(NavPath p, GeoPt me, {double prevAlong = 0}) {
  final cosLat = math.cos(me.lat * math.pi / 180);
  const mLat = 111195.0;
  final mLon = mLat * cosLat;
  var bestD = double.infinity;
  final cands = <(double, double, int)>[];
  for (var i = 0; i < p.pts.length - 1; i++) {
    final ax = (p.pts[i].lon - me.lon) * mLon, ay = (p.pts[i].lat - me.lat) * mLat;
    final bx = (p.pts[i + 1].lon - me.lon) * mLon, by = (p.pts[i + 1].lat - me.lat) * mLat;
    final dx = bx - ax, dy = by - ay;
    final len2 = dx * dx + dy * dy;
    var t = len2 == 0 ? 0.0 : (-(ax * dx + ay * dy) / len2);
    t = t.clamp(0.0, 1.0);
    final px = ax + dx * t, py = ay + dy * t;
    final d = math.sqrt(px * px + py * py);
    final segLen = p.cum[i + 1] - p.cum[i];
    cands.add((d, p.cum[i] + segLen * t, i));
    if (d < bestD) bestD = d;
  }
  var best = cands.first;
  var found = false;
  for (final c in cands) {
    if (c.$1 <= bestD + 8 && c.$2 >= prevAlong - 150) {
      if (!found || c.$2 < best.$2) {
        best = c;
        found = true;
      }
    }
  }
  if (!found) best = cands.firstWhere((c) => c.$1 == bestD);
  return NavFix(along: best.$2, offM: best.$1, seg: best.$3, stage: p.stageOfSeg[best.$3]);
}

/// Сколько секунд осталось: по каждому этапу берём его время и долю, которая ещё впереди.
double remainingSeconds(NavPath p, double along) {
  var s = 0.0;
  for (var i = 0; i < p.stageModes.length; i++) {
    final a = p.stageStartM[i], b = p.stageEndM(i);
    final len = b - a;
    if (len <= 0) continue;
    final left = (b - math.max(along, a)).clamp(0.0, len);
    s += p.stageDurS[i] * left / len;
  }
  return s;
}

/// Расстояние для подсказок: «850 м», «1,5 км», «40 км».
String navDistanceRu(double m) {
  if (m < 1000) {
    final r = m < 100 ? m.round() : (m / 10).round() * 10;
    return '$r м';
  }
  final km = m / 1000;
  if (km >= 10) return '${km.round()} км';
  return '${km.toStringAsFixed(1).replaceAll('.', ',')} км';
}

/// «осталось 40 км, ~1 ч 05 мин»
String remainingTextRu(double remM, double remS) {
  final mins = (remS / 60).round();
  final t = mins < 60 ? '$mins мин' : '${mins ~/ 60} ч ${(mins % 60).toString().padLeft(2, '0')} мин';
  return 'осталось ${navDistanceRu(remM)}, ~$t';
}

enum TurnDir { slightLeft, left, sharpLeft, slightRight, right, sharpRight, uTurn }

String turnTextRu(TurnDir d) => switch (d) {
      TurnDir.slightLeft => 'слегка налево',
      TurnDir.left => 'поворот налево',
      TurnDir.sharpLeft => 'резкий поворот налево',
      TurnDir.slightRight => 'слегка направо',
      TurnDir.right => 'поворот направо',
      TurnDir.sharpRight => 'резкий поворот направо',
      TurnDir.uTurn => 'разворот',
    };

/// Поворот по изменению азимута [deltaDeg] (плюс = направо). null: прямо (меньше [minDeg]).
TurnDir? classifyTurn(double deltaDeg, {double minDeg = 30}) {
  final a = deltaDeg.abs();
  if (a < minDeg) return null;
  final right = deltaDeg > 0;
  if (a >= 170) return TurnDir.uTurn;
  if (a >= 120) return right ? TurnDir.sharpRight : TurnDir.sharpLeft;
  if (a >= 60) return right ? TurnDir.right : TurnDir.left;
  return right ? TurnDir.slightRight : TurnDir.slightLeft;
}

enum NavEventKind { turn, stage, arrive }

class NavEvent {
  const NavEvent({required this.kind, required this.atM, this.turn, this.toMode, this.fromMode, this.note, this.bearing});
  final NavEventKind kind;

  /// Где это случится, метры от начала маршрута.
  final double atM;
  final TurnDir? turn;
  final TravelMode? toMode;
  final TravelMode? fromMode;
  final String? note;

  /// Азимут нового этапа (для «без дороги»).
  final double? bearing;
}

int _indexAtOrBefore(NavPath p, double m) {
  var lo = 0, hi = p.cum.length - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) ~/ 2;
    if (p.cum[mid] <= m) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return lo;
}

/// Повороты по геометрии: азимут за [windowM] до точки против азимута за [windowM] после неё, в пределах одного этапа.
/// Близкие друг к другу (меньше [mergeM]) повороты склеиваются в сильнейший.
List<NavEvent> detectTurns(NavPath p, {double minDeg = 30, double windowM = 40, double mergeM = 60}) {
  final raw = <(double, double)>[];
  for (var i = 1; i < p.pts.length - 1; i++) {
    final seg0 = p.stageOfSeg[i - 1], seg1 = p.stageOfSeg[i];
    if (seg0 != seg1) continue;
    final mode = p.stageModes[seg1];
    if (mode == TravelMode.boat || mode == TravelMode.offRoad || mode == TravelMode.ferry) continue;
    var b = i - 1;
    while (b > 0 && p.cum[i] - p.cum[b] < windowM && p.stageOfSeg[b - 1] == seg0) {
      b--;
    }
    var f = i + 1;
    while (f < p.pts.length - 1 && p.cum[f] - p.cum[i] < windowM && p.stageOfSeg[f] == seg1) {
      f++;
    }
    if (p.cum[i] - p.cum[b] < 8 || p.cum[f] - p.cum[i] < 8) continue;
    final d = angleDelta(azimuth(p.pts[b], p.pts[i]), azimuth(p.pts[i], p.pts[f]));
    if (d.abs() >= minDeg) raw.add((p.cum[i], d));
  }
  final out = <NavEvent>[];
  var k = 0;
  while (k < raw.length) {
    var best = raw[k];
    var j = k + 1;
    while (j < raw.length && raw[j].$1 - best.$1 < mergeM) {
      if (raw[j].$2.abs() > best.$2.abs()) best = raw[j];
      j++;
    }
    final dir = classifyTurn(best.$2, minDeg: minDeg);
    if (dir != null) out.add(NavEvent(kind: NavEventKind.turn, atM: best.$1, turn: dir));
    k = j;
  }
  return out;
}

/// Все события маршрута по порядку: повороты, смены этапов, прибытие.
List<NavEvent> buildEvents(NavPath p) {
  final ev = <NavEvent>[...detectTurns(p)];
  for (var s = 1; s < p.stageModes.length; s++) {
    double? bearing;
    if (p.stageModes[s] == TravelMode.offRoad) {
      final i = _indexAtOrBefore(p, p.stageStartM[s]);
      bearing = azimuth(p.pts[i], p.pts[math.min(i + 1, p.pts.length - 1)]);
    }
    ev.add(NavEvent(
      kind: NavEventKind.stage,
      atM: p.stageStartM[s],
      fromMode: p.stageModes[s - 1],
      toMode: p.stageModes[s],
      note: p.stageNotes[s],
      bearing: bearing,
    ));
  }
  ev.add(NavEvent(kind: NavEventKind.arrive, atM: p.totalM));
  ev.sort((a, b) => a.atM.compareTo(b.atM));
  return ev;
}

/// Что делать на смене этапа: «спуск лодки у Верхнепашино, дальше по реке», «пересадка: дальше пешком».
String stageChangeTextRu(NavEvent e) {
  switch (e.toMode) {
    case TravelMode.boat:
      final m = RegExp(r'спуск лодки: ([^;]+)').firstMatch(e.note ?? '');
      final name = m?.group(1)?.trim();
      return name == null || name.isEmpty ? 'спуск лодки, дальше по реке' : 'спуск лодки у $name, дальше по реке';
    case TravelMode.foot:
      return e.fromMode == TravelMode.boat ? 'высадка: дальше пешком' : 'пересадка: дальше пешком';
    case TravelMode.car:
      return 'пересадка: дальше на машине';
    case TravelMode.bike:
      return 'пересадка: дальше на велосипеде';
    case TravelMode.ferry:
      return 'паром: заезд на переправу';
    case TravelMode.offRoad:
      return 'дальше без дороги${e.bearing == null ? '' : ', азимут ${normDeg(e.bearing!).round() % 360}° ${cardinalRu(e.bearing!)}'}';
    case null:
      return 'новый этап';
  }
}

/// Значок для верхней плашки.
enum NavIcon { left, right, uTurn, boat, foot, car, ferry, offRoad, arrive }

class NavInstruction {
  const NavInstruction(this.text, this.icon, this.distM);
  final String text;
  final NavIcon icon;

  /// До события, метры.
  final double distM;
}

NavIcon _turnIcon(TurnDir d) => switch (d) {
      TurnDir.slightLeft || TurnDir.left || TurnDir.sharpLeft => NavIcon.left,
      TurnDir.slightRight || TurnDir.right || TurnDir.sharpRight => NavIcon.right,
      TurnDir.uTurn => NavIcon.uTurn,
    };

NavIcon _modeIcon(TravelMode? m) => switch (m) {
      TravelMode.boat => NavIcon.boat,
      TravelMode.foot => NavIcon.foot,
      TravelMode.car => NavIcon.car,
      TravelMode.ferry => NavIcon.ferry,
      _ => NavIcon.offRoad,
    };

/// Следующая подсказка: «через 2 км поворот направо». Для «без дороги»: направление и расстояние.
NavInstruction nextInstruction(NavPath p, List<NavEvent> events, double along, GeoPt me) {
  const passedM = 15.0;
  NavEvent? next;
  for (final e in events) {
    if (e.atM > along - passedM) {
      next = e;
      break;
    }
  }
  next ??= events.last;
  final dist = math.max(0.0, next.atM - along);
  String lead(String core) => dist < 30 ? 'сейчас $core' : 'через ${navDistanceRu(dist)} $core';
  final mode = p.stageModes[p.stageAtM(along)];
  if (mode == TravelMode.offRoad && next.kind != NavEventKind.turn) {
    final target = next.kind == NavEventKind.arrive ? p.end : p.pts[_indexAtOrBefore(p, next.atM)];
    final b = azimuth(me, target);
    final txt = 'идите по азимуту ${normDeg(b).round() % 360}° ${cardinalRu(b)}, ${navDistanceRu(distM(me, target))}';
    return NavInstruction(next.kind == NavEventKind.arrive ? '$txt до цели' : txt, NavIcon.offRoad, dist);
  }
  switch (next.kind) {
    case NavEventKind.turn:
      return NavInstruction(lead(turnTextRu(next.turn!)), _turnIcon(next.turn!), dist);
    case NavEventKind.stage:
      return NavInstruction(lead(stageChangeTextRu(next)), _modeIcon(next.toMode), dist);
    case NavEventKind.arrive:
      return NavInstruction(dist < 30 ? 'вы на месте' : 'через ${navDistanceRu(dist)} конец маршрута', NavIcon.arrive, dist);
  }
}

/// «Вы сошли с маршрута»: дальше [limitM] от линии в нескольких замерах подряд.
class OffRouteTracker {
  OffRouteTracker({this.limitM = 100, this.need = 3});
  final double limitM;
  final int need;
  int _n = 0;

  bool get off => _n >= need;

  void add(double offM) {
    _n = offM > limitM ? _n + 1 : 0;
  }

  void reset() => _n = 0;
}

/// Приехали: до конца маршрута меньше [radiusM] по прямой.
bool hasArrived(NavPath p, GeoPt me, {double radiusM = 40}) => distM(me, p.end) <= radiusM;

/// Масштаб карты в навигации: чем быстрее едем, тем дальше смотрим.
double navZoom(double speedKmh, TravelMode mode) {
  if (mode == TravelMode.foot || mode == TravelMode.offRoad) return 17;
  if (mode == TravelMode.boat) return 15;
  if (speedKmh >= 70) return 14;
  if (speedKmh >= 35) return 15;
  return 16;
}
