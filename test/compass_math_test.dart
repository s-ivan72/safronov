import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/features/map/compass_math.dart';

void main() {
  test('normDeg приводит угол в [0, 360)', () {
    expect(normDeg(0), 0);
    expect(normDeg(360), 0);
    expect(normDeg(370), 10);
    expect(normDeg(-10), 350);
    expect(normDeg(-370), 350);
    expect(normDeg(double.nan), 0);
  });

  test('angleDelta идёт кратчайшим путём', () {
    expect(angleDelta(350, 10), 20);
    expect(angleDelta(10, 350), -20);
    expect(angleDelta(0, 180), 180);
    expect(angleDelta(90, 90), 0);
    expect(angleDelta(0, 270), -90);
  });

  test('роза ветров поворачивается против азимута карты', () {
    expect(roseRotationRad(0), 0);
    expect(roseRotationRad(90), closeTo(-math.pi / 2, 1e-9));
    // Карта повёрнута на 90° по часовой: север ушёл влево, роза повернута на -90°.
    expect(roseRotationRad(270), closeTo(-3 * math.pi / 2, 1e-9));
    expect(roseRotationRad(360), closeTo(0, 1e-9));
  });

  test('isNorthUp с допуском', () {
    expect(isNorthUp(0), isTrue);
    expect(isNorthUp(359.7), isTrue);
    expect(isNorthUp(0.4), isTrue);
    expect(isNorthUp(1), isFalse);
    expect(isNorthUp(180), isFalse);
  });

  test('cardinalRu: стороны света', () {
    expect(cardinalRu(0), 'С');
    expect(cardinalRu(44), 'СВ');
    expect(cardinalRu(90), 'В');
    expect(cardinalRu(135), 'ЮВ');
    expect(cardinalRu(180), 'Ю');
    expect(cardinalRu(237), 'ЮЗ');
    expect(cardinalRu(270), 'З');
    expect(cardinalRu(315), 'СЗ');
    expect(cardinalRu(359), 'С');
    expect(cardinalRu(-20), 'С');
  });

  test('headingLabelRu', () {
    expect(headingLabelRu(237.2), '237° ЮЗ');
    expect(headingLabelRu(359.8), '0° С');
  });

  test('smoothHeading не идёт в обход через 180°', () {
    expect(smoothHeading(350, 10, k: 0.5), closeTo(0, 1e-9));
    expect(smoothHeading(10, 350, k: 0.5), closeTo(0, 1e-9));
    expect(smoothHeading(100, 100), 100);
    expect(smoothHeading(0, 90, k: 1), 90);
  });

  test('shouldApplyHeading и headingFromSensor', () {
    expect(shouldApplyHeading(null, 5), isTrue);
    expect(shouldApplyHeading(10, 11), isFalse);
    expect(shouldApplyHeading(10, 12), isTrue);
    expect(shouldApplyHeading(359, 1), isTrue);
    expect(shouldApplyHeading(359, 0), isFalse);
    expect(headingFromSensor(null), isNull);
    expect(headingFromSensor(double.nan), isNull);
    expect(headingFromSensor(-90), 270);
    expect(headingFromSensor(725), 5);
  });
}
