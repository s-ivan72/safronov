import 'dart:math' as math;

/// Математика компаса и розы ветров (без Flutter, чтобы проверять тестами).
///
/// Азимут карты (bearing): куда смотрит верх экрана, градусы по часовой от севера.
/// Азимут телефона (heading): куда смотрит верх телефона, тоже от севера по часовой.

/// Привести угол в диапазон [0, 360).
double normDeg(double d) {
  if (d.isNaN || d.isInfinite) return 0;
  final m = d % 360;
  return m < 0 ? m + 360 : m;
}

/// Кратчайший поворот от [from] к [to], градусы, диапазон (-180, 180].
double angleDelta(double from, double to) {
  var d = normDeg(to) - normDeg(from);
  if (d > 180) d -= 360;
  if (d <= -180) d += 360;
  return d;
}

/// На сколько радиан повернуть розу ветров, чтобы её «С» смотрела на настоящий север.
/// Карта повёрнута на [bearing] по часовой, значит север на экране уходит против часовой.
double roseRotationRad(double bearing) => -normDeg(bearing) * math.pi / 180;

/// Карта смотрит на север (с допуском в градусах).
bool isNorthUp(double bearing, {double toleranceDeg = 0.5}) {
  final n = normDeg(bearing);
  return n <= toleranceDeg || n >= 360 - toleranceDeg;
}

const _names8 = ['С', 'СВ', 'В', 'ЮВ', 'Ю', 'ЮЗ', 'З', 'СЗ'];

/// Название стороны света по азимуту: С, СВ, В, ЮВ, Ю, ЮЗ, З, СЗ.
String cardinalRu(double deg) {
  final i = ((normDeg(deg) + 22.5) ~/ 45) % 8;
  return _names8[i];
}

/// Подпись вида «237° ЮЗ».
String headingLabelRu(double deg) => '${normDeg(deg).round() % 360}° ${cardinalRu(deg)}';

/// Сгладить азимут телефона: шаг к новому значению по кратчайшему пути, [k] от 0 до 1.
double smoothHeading(double prev, double next, {double k = 0.35}) =>
    normDeg(prev + angleDelta(prev, next) * k.clamp(0.0, 1.0));

/// Нужно ли двигать карту: разница с уже применённым азимутом не меньше [minDeltaDeg].
bool shouldApplyHeading(double? applied, double next, {double minDeltaDeg = 2}) =>
    applied == null || angleDelta(applied, next).abs() >= minDeltaDeg;

/// Азимут из события датчика: null, если значения нет или оно не число.
double? headingFromSensor(double? raw) {
  if (raw == null || raw.isNaN || raw.isInfinite) return null;
  return normDeg(raw);
}
