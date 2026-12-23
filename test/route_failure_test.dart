import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/app/regions.dart';
import 'package:moj_navigator/features/routing/route_failure.dart';

void main() {
  const prefix = 'com.valhalla.valhalla.ValhallaException\$Internal: ';

  test('лимит расстояния (154) -> слишком далеко', () {
    expect(
      classifyRouteError('${prefix}ValhallaError(code=154, Path distance exceeds the max distance limit: 250000 meters)'),
      RouteFailure.tooFar,
    );
  });

  test('нет рёбер рядом: внутри пакета -> нет дорог, вне -> другой регион', () {
    const e = '${prefix}ValhallaError(code=171, No suitable edges near location)';
    expect(classifyRouteError(e), RouteFailure.noRoads);
    expect(classifyRouteError(e, toInPack: false), RouteFailure.outsidePack);
    expect(classifyRouteError(e, fromInPack: false), RouteFailure.outsidePack);
  });

  test('нет пути (442)', () {
    const e = '${prefix}ValhallaError(code=442, No path could be found for input)';
    expect(classifyRouteError(e), RouteFailure.noRoads);
    expect(classifyRouteError(e, toInPack: false), RouteFailure.outsidePack);
  });

  test('ошибка запуска и нет нативной библиотеки -> движок не запустился', () {
    expect(classifyRouteError('java.io.IOException: bad tar', duringInit: true), RouteFailure.engineFailed);
    expect(
      classifyRouteError('java.lang.UnsatisfiedLinkError: dlopen failed: library "libvalhalla-wrapper.so" not found'),
      RouteFailure.engineFailed,
    );
  });

  test('прочее', () {
    expect(classifyRouteError('ValhallaError(code=999, что-то)'), RouteFailure.other);
    expect(classifyRouteError('ValhallaError(code=999, что-то)', toInPack: false), RouteFailure.outsidePack);
  });

  test('код ошибки', () {
    expect(valhallaErrorCode('ValhallaError(code=171, x)'), 171);
    expect(valhallaErrorCode('{"error_code":442}'), 442);
    expect(valhallaErrorCode('нет кода'), isNull);
  });

  test('прямоугольники регионов', () {
    final kh = kRegions.firstWhere((r) => r.code == 'khakassia');
    expect(kh.containsPoint(53.72, 91.44), isTrue); // Абакан
    expect(kh.containsPoint(56.01, 92.87), isFalse); // Красноярск
    expect(inAnyRegion(56.01, 92.87), isTrue);
    expect(inAnyRegion(55.75, 37.6), isTrue); // Москва (вся Россия в v0.4.0)
    expect(inAnyRegion(51.51, -0.13), isFalse); // Лондон (вне РФ)
    for (final r in kRegions) {
      expect(kRegionBoxes.containsKey(r.code), isTrue, reason: r.code);
    }
  });

  test('закрытая переправа: причина без ошибки движка', () {
    expect(
      closedCrossingReason('Exception: Объезда закрытой переправы нет (Паром без названия: закрыта с 12.12.2026 (отметка пользователя)): {"error": "No path could be found for input"}'),
      'Объезда закрытой переправы нет (Паром без названия: закрыта с 12.12.2026 (отметка пользователя))',
    );
    expect(
      closedCrossingReason('Exception: Маршрут идёт только через закрытую переправу: Паром: закрыта с 01.12.2026 (газета)'),
      'Маршрут идёт только через закрытую переправу: Паром: закрыта с 01.12.2026 (газета)',
    );
    expect(closedCrossingReason('{"error": "No path could be found for input"}'), isNull);
  });

}
