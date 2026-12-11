import 'dart:math' as math;

/// Расстояние по прямой (км, формула гаверсинусов).
double distanceKm(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371.0088;
  final dLat = _rad(lat2 - lat1), dLon = _rad(lon2 - lon1);
  final a = math.pow(math.sin(dLat / 2), 2) +
      math.cos(_rad(lat1)) * math.cos(_rad(lat2)) * math.pow(math.sin(dLon / 2), 2);
  return 2 * r * math.asin(math.min(1, math.sqrt(a)));
}

/// Азимут из точки 1 на точку 2 (градусы от севера по часовой, 0..360).
double bearingDeg(double lat1, double lon1, double lat2, double lon2) {
  final y = math.sin(_rad(lon2 - lon1)) * math.cos(_rad(lat2));
  final x = math.cos(_rad(lat1)) * math.sin(_rad(lat2)) -
      math.sin(_rad(lat1)) * math.cos(_rad(lat2)) * math.cos(_rad(lon2 - lon1));
  return (math.atan2(y, x) * 180 / math.pi + 360) % 360;
}

/// Сторона света по азимуту: С, СВ, В, ЮВ, Ю, ЮЗ, З, СЗ.
String compassRu(double deg) {
  const names = ['С', 'СВ', 'В', 'ЮВ', 'Ю', 'ЮЗ', 'З', 'СЗ'];
  return names[((deg % 360) / 45).round() % 8];
}

/// «По прямой 3,2 км, азимут 245° (ЮЗ)»
String straightLineText(double lat1, double lon1, double lat2, double lon2) {
  final d = distanceKm(lat1, lon1, lat2, lon2);
  final b = bearingDeg(lat1, lon1, lat2, lon2);
  final ds = d < 1 ? '${(d * 1000).round()} м' : '${d.toStringAsFixed(1).replaceAll('.', ',')} км';
  return 'По прямой $ds, азимут ${b.round()}° (${compassRu(b)})';
}

/// Время в пути: «1 ч 25 мин» / «40 мин».
String durationRu(double seconds) {
  final m = (seconds / 60).round();
  if (m < 60) return '$m мин';
  return '${m ~/ 60} ч ${m % 60} мин';
}

double _rad(double d) => d * math.pi / 180;
