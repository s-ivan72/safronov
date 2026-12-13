import 'dart:math' as math;

import 'bearing.dart';

/// Точка на карте без привязки к картографическому пакету (чтобы проверять тестами).
class GeoPt {
  const GeoPt(this.lat, this.lon);
  final double lat;
  final double lon;

  @override
  bool operator ==(Object other) => other is GeoPt && other.lat == lat && other.lon == lon;
  @override
  int get hashCode => Object.hash(lat, lon);
  @override
  String toString() => 'GeoPt($lat, $lon)';
}

/// Расстояние между точками, метры.
double distM(GeoPt a, GeoPt b) => distanceKm(a.lat, a.lon, b.lat, b.lon) * 1000;

/// Азимут из [a] на [b], градусы от севера по часовой.
double azimuth(GeoPt a, GeoPt b) => bearingDeg(a.lat, a.lon, b.lat, b.lon);

/// Длина ломаной, метры.
/// [skipStepTo]: номера точек, к которым шаг от прошлой не считается (запись ставили на паузу, прямая через паузу не путь).
double pathLengthM(List<GeoPt> pts, {Set<int> skipStepTo = const {}}) {
  var s = 0.0;
  for (var i = 1; i < pts.length; i++) {
    if (skipStepTo.contains(i)) continue;
    s += distM(pts[i - 1], pts[i]);
  }
  return s;
}

/// Для трека, записанного задом наперёд ([n] точек): какие шаги пропускать, если в исходном порядке
/// пропускались шаги к точкам [skipStepTo].
Set<int> reversedSkips(int n, Set<int> skipStepTo) => {for (final k in skipStepTo) n - k};

/// Расстояние в метрах простыми словами: «850 м», «4,2 км», «120 км».
String distanceTextRu(double meters) {
  if (meters < 1000) return '${meters.round()} м';
  final km = meters / 1000;
  if (km >= 100) return '${km.round()} км';
  return '${km.toStringAsFixed(1).replaceAll('.', ',')} км';
}

/// «азимут 123° ЮВ, 4,2 км» — от [me] до [target].
String azimuthDistanceRu(GeoPt me, GeoPt target) {
  final b = azimuth(me, target);
  final deg = b.round() % 360;
  return 'азимут $deg° ${compassRu(b)}, ${distanceTextRu(distM(me, target))}';
}

/// Скорость, при которой ход считается движением (около 3 км/ч), м/с.
const double kMovingSpeedMps = 3 / 3.6;

/// Курс (направление движения) для режима «по ходу»: если едем быстрее ~3 км/ч и курс известен,
/// берём его, иначе оставляем прошлый.
double? courseFromMotion({
  required double speedMps,
  required double headingDeg,
  required double? lastCourse,
}) {
  final ok = speedMps.isFinite && speedMps >= kMovingSpeedMps && headingDeg.isFinite && headingDeg >= 0;
  if (!ok) return lastCourse;
  return headingDeg % 360;
}

/// Скорость и курс по двум соседним точкам (если датчик GPS их не отдал).
/// null, если сдвиг меньше [minMoveM] или время не идёт вперёд.
({double speedMps, double courseDeg})? deriveMotion(GeoPt prev, DateTime prevAt, GeoPt cur, DateTime curAt, {double minMoveM = 3}) {
  final dt = curAt.difference(prevAt).inMilliseconds / 1000;
  if (dt <= 0) return null;
  final d = distM(prev, cur);
  if (d < minMoveM) return null;
  return (speedMps: d / dt, courseDeg: azimuth(prev, cur));
}

/// Где мы относительно линии: расстояние до неё и сколько ещё идти по ней до конца.
class PathProgress {
  const PathProgress({required this.offPathM, required this.remainingM, required this.nearestIndex});

  /// Расстояние от нас до ближайшей точки линии, метры.
  final double offPathM;

  /// Сколько осталось по линии от ближайшей точки до конца, метры.
  final double remainingM;

  /// Индекс ближайшей точки линии.
  final int nearestIndex;

  /// Всего до конца: дойти до линии и пройти по ней.
  double get totalM => offPathM + remainingM;
}

/// Прогресс движения по линии [path] (одна точка и больше). Ближайшая точка среди вершин.
PathProgress? progressAlong(List<GeoPt> path, GeoPt me, {Set<int> skipStepTo = const {}}) {
  if (path.isEmpty) return null;
  var best = 0;
  var bestD = double.infinity;
  for (var i = 0; i < path.length; i++) {
    final d = distM(me, path[i]);
    if (d < bestD) {
      bestD = d;
      best = i;
    }
  }
  final rest = pathLengthM(path.sublist(best), skipStepTo: {for (final k in skipStepTo) if (k > best) k - best});
  return PathProgress(offPathM: bestD, remainingM: rest, nearestIndex: best);
}

/// Название трека по умолчанию: «Трек 13.12.2026 10:15».
String defaultTrackName(DateTime t) {
  String two(int v) => v.toString().padLeft(2, '0');
  return 'Трек ${two(t.day)}.${two(t.month)}.${t.year} ${two(t.hour)}:${two(t.minute)}';
}

/// Точка трека для экспорта.
class GpxPoint {
  const GpxPoint(this.lat, this.lon, {this.ele, this.time});
  final double lat;
  final double lon;
  final double? ele;
  final DateTime? time;
}

String _xml(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

/// Трек в формате GPX 1.1.
String gpxFromTrack(String name, List<GpxPoint> pts) {
  final b = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln('<gpx version="1.1" creator="Мой Навигатор" xmlns="http://www.topografix.com/GPX/1/1">')
    ..writeln('  <trk>')
    ..writeln('    <name>${_xml(name)}</name>')
    ..writeln('    <trkseg>');
  for (final p in pts) {
    b.write('      <trkpt lat="${p.lat.toStringAsFixed(6)}" lon="${p.lon.toStringAsFixed(6)}">');
    if (p.ele != null && p.ele!.isFinite) b.write('<ele>${p.ele!.toStringAsFixed(1)}</ele>');
    if (p.time != null) b.write('<time>${p.time!.toUtc().toIso8601String()}</time>');
    b.writeln('</trkpt>');
  }
  b
    ..writeln('    </trkseg>')
    ..writeln('  </trk>')
    ..writeln('</gpx>');
  return b.toString();
}

/// Угол между направлениями, чтобы не плодить копии: кратчайший модуль разницы, 0..180.
double angleDiffAbs(double a, double b) {
  final d = ((a - b) % 360 + 540) % 360 - 180;
  return d.abs();
}

/// Для тестов: прямоугольник [south, west, north, east] по точкам.
List<double> boundsOf(List<GeoPt> pts) {
  var s = 90.0, w = 180.0, n = -90.0, e = -180.0;
  for (final p in pts) {
    s = math.min(s, p.lat);
    n = math.max(n, p.lat);
    w = math.min(w, p.lon);
    e = math.max(e, p.lon);
  }
  return [s, w, n, e];
}
