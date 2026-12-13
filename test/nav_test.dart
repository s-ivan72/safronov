import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/core/geo/track_math.dart';
import 'package:moj_navigator/features/routing/multimodal/multimodal_route.dart';
import 'package:moj_navigator/features/routing/navigation/nav_math.dart';

// Маршрут-«Г»: на восток примерно 1,3 км (lon 90.40 -> 90.42 на широте 53.7), потом на север примерно 1,1 км.
RouteStage _stage(TravelMode m, List<List<double>> g, {double? dist, double dur = 600, String? note}) =>
    RouteStage(mode: m, distanceM: dist ?? 1000, durationS: dur, geometry: g, note: note);

List<List<double>> _line(double lon0, double lat0, double lon1, double lat1, {int n = 20}) =>
    [for (var i = 0; i <= n; i++) [lon0 + (lon1 - lon0) * i / n, lat0 + (lat1 - lat0) * i / n]];

MultimodalRoute _gRoute() => MultimodalRoute([
      _stage(TravelMode.car, [..._line(90.40, 53.70, 90.42, 53.70), ..._line(90.42, 53.70, 90.42, 53.71).skip(1)], dur: 1200),
    ]);

void main() {
  group('положение на маршруте', () {
    final p = NavPath.fromRoute(_gRoute());
    test('длина и остаток в начале, в углу и в конце', () {
      expect(p.totalM, closeTo(1318 + 1112, 25));
      final a = projectOnPath(p, const GeoPt(53.70, 90.40));
      expect(a.along, closeTo(0, 2));
      expect(a.offM, lessThan(2));
      final b = projectOnPath(p, const GeoPt(53.70, 90.42));
      expect(b.along, closeTo(1318, 25));
      final c = projectOnPath(p, const GeoPt(53.71, 90.42));
      expect(p.totalM - c.along, closeTo(0, 3));
    });
    test('уход от линии измеряется в метрах', () {
      final f = projectOnPath(p, const GeoPt(53.7009, 90.41)); // ~100 м севернее линии
      expect(f.offM, closeTo(100, 10));
      expect(f.along, closeTo(659, 20));
    });
    test('остаток времени уменьшается пропорционально пути', () {
      expect(remainingSeconds(p, 0), closeTo(1200, 1));
      expect(remainingSeconds(p, p.totalM / 2), closeTo(600, 15));
      expect(remainingSeconds(p, p.totalM), closeTo(0, 1));
    });
    test('на петле не перескакиваем на чужой отрезок', () {
      // Маршрут туда и обратно по одной дороге: точка у середины подходит двум отрезкам.
      final loop = NavPath.fromRoute(MultimodalRoute([
        _stage(TravelMode.car, [..._line(90.40, 53.70, 90.42, 53.70), ..._line(90.42, 53.70, 90.40, 53.7001).skip(1)]),
      ]));
      final mid = const GeoPt(53.70005, 90.41);
      final early = projectOnPath(loop, mid, prevAlong: 600);
      final late = projectOnPath(loop, mid, prevAlong: 2000);
      expect(early.along, lessThan(loop.totalM / 2));
      expect(late.along, greaterThan(loop.totalM / 2));
    });
  });

  group('повороты по геометрии', () {
    test('Г-образный маршрут: один поворот налево', () {
      final p = NavPath.fromRoute(_gRoute());
      final t = detectTurns(p);
      expect(t.length, 1);
      expect(t.single.turn, TurnDir.left);
      expect(t.single.atM, closeTo(1318, 40));
    });
    test('поворот направо и резкий поворот', () {
      final right = NavPath.fromRoute(MultimodalRoute([
        _stage(TravelMode.car, [..._line(90.40, 53.70, 90.42, 53.70), ..._line(90.42, 53.70, 90.42, 53.69).skip(1)]),
      ]));
      expect(detectTurns(right).single.turn, TurnDir.right);
      final sharp = NavPath.fromRoute(MultimodalRoute([
        _stage(TravelMode.car, [..._line(90.40, 53.70, 90.42, 53.70), ..._line(90.42, 53.70, 90.40, 53.6990).skip(1)]),
      ]));
      expect(detectTurns(sharp).single.turn, anyOf(TurnDir.sharpRight, TurnDir.uTurn));
    });
    test('плавный изгиб меньше 30° поворотом не считается', () {
      final p = NavPath.fromRoute(MultimodalRoute([
        _stage(TravelMode.car, [..._line(90.40, 53.70, 90.41, 53.70), ..._line(90.41, 53.70, 90.42, 53.7025).skip(1)]),
      ]));
      expect(detectTurns(p), isEmpty);
    });
    test('классификация по углу', () {
      expect(classifyTurn(20), isNull);
      expect(classifyTurn(45), TurnDir.slightRight);
      expect(classifyTurn(-90), TurnDir.left);
      expect(classifyTurn(140), TurnDir.sharpRight);
      expect(classifyTurn(-175), TurnDir.uTurn);
    });
    test('мелкая рябь шума не даёт ложных поворотов', () {
      final pts = [for (var i = 0; i <= 200; i++) [90.40 + i * 0.0001, 53.70 + (i.isEven ? 0.000004 : -0.000004)]];
      final p = NavPath.fromRoute(MultimodalRoute([_stage(TravelMode.car, pts)]));
      expect(detectTurns(p), isEmpty);
    });
  });

  group('подсказки', () {
    test('«через 1,3 км поворот налево» и «сейчас» у самого поворота', () {
      final p = NavPath.fromRoute(_gRoute());
      final ev = buildEvents(p);
      final a = nextInstruction(p, ev, 0, const GeoPt(53.70, 90.40));
      expect(a.text, startsWith('через 1,3 км поворот налево'));
      expect(a.icon, NavIcon.left);
      final b = nextInstruction(p, ev, 1300, const GeoPt(53.70, 90.4195));
      expect(b.text, startsWith('сейчас поворот налево'));
      final c = nextInstruction(p, ev, 1400, const GeoPt(53.7005, 90.42));
      expect(c.text, startsWith('через 1,0 км конец маршрута'));
    });
    test('смена этапов: лодка с названием, пересадка пешком, без дороги', () {
      final r = MultimodalRoute([
        _stage(TravelMode.car, _line(90.40, 53.70, 90.41, 53.70)),
        _stage(TravelMode.boat, _line(90.41, 53.70, 90.42, 53.70), note: 'вниз по Енисею; спуск лодки: Верхнепашино'),
        _stage(TravelMode.foot, _line(90.42, 53.70, 90.43, 53.70)),
        _stage(TravelMode.offRoad, _line(90.43, 53.70, 90.44, 53.7005, n: 2)),
      ]);
      final p = NavPath.fromRoute(r);
      final ev = buildEvents(p).where((e) => e.kind == NavEventKind.stage).toList();
      expect(ev.length, 3);
      expect(stageChangeTextRu(ev[0]), 'спуск лодки у Верхнепашино, дальше по реке');
      expect(stageChangeTextRu(ev[1]), 'высадка: дальше пешком');
      expect(stageChangeTextRu(ev[2]), startsWith('дальше без дороги, азимут '));
      final i = nextInstruction(p, buildEvents(p), 0, const GeoPt(53.70, 90.40));
      expect(i.text, startsWith('через 660 м спуск лодки у Верхнепашино'));
      expect(i.icon, NavIcon.boat);
    });
    test('без дороги: направление и расстояние', () {
      final p = NavPath.fromRoute(MultimodalRoute([
        _stage(TravelMode.offRoad, _line(90.40, 53.70, 90.41, 53.70, n: 2)),
      ]));
      final i = nextInstruction(p, buildEvents(p), 100, const GeoPt(53.70, 90.401));
      expect(i.text, startsWith('идите по азимуту 90° В, '));
      expect(i.text, endsWith('до цели'));
    });
    test('тексты расстояния и остатка', () {
      expect(navDistanceRu(45), '45 м');
      expect(navDistanceRu(847), '850 м');
      expect(navDistanceRu(1500), '1,5 км');
      expect(navDistanceRu(40200), '40 км');
      expect(remainingTextRu(40200, 3900), 'осталось 40 км, ~1 ч 05 мин');
      expect(remainingTextRu(2300, 540), 'осталось 2,3 км, ~9 мин');
    });
  });

  group('сход с маршрута и прибытие', () {
    test('нужно три замера подряд дальше 100 м', () {
      final t = OffRouteTracker();
      t.add(150);
      t.add(150);
      expect(t.off, isFalse);
      t.add(150);
      expect(t.off, isTrue);
      t.add(20);
      expect(t.off, isFalse);
    });
    test('один выброс GPS не считается сходом', () {
      final t = OffRouteTracker();
      t.add(300);
      t.add(10);
      t.add(300);
      t.add(10);
      expect(t.off, isFalse);
    });
    test('прибытие: ближе 40 м до конца', () {
      final p = NavPath.fromRoute(_gRoute());
      expect(hasArrived(p, const GeoPt(53.7099, 90.42)), isTrue);
      expect(hasArrived(p, const GeoPt(53.705, 90.42)), isFalse);
    });
    test('масштаб: быстрее ближе, пешком крупно', () {
      expect(navZoom(90, TravelMode.car), 14);
      expect(navZoom(50, TravelMode.car), 15);
      expect(navZoom(10, TravelMode.car), 16);
      expect(navZoom(4, TravelMode.foot), 17);
    });
  });

  group('длина трека с паузой (dev6)', () {
    const pts = [GeoPt(53.0, 90.0), GeoPt(53.001, 90.0), GeoPt(53.003, 90.0), GeoPt(53.004, 90.0)];
    test('шаг через паузу не считается ни в прямом, ни в обратном порядке', () {
      // пауза: точка 2 — первая после паузы (шаг 1 -> 2 не путь).
      final full = pathLengthM(pts);
      final withPause = pathLengthM(pts, skipStepTo: {2});
      expect(full - withPause, closeTo(222, 3));
      final rev = pts.reversed.toList();
      final skips = reversedSkips(pts.length, {2});
      expect(pathLengthM(rev, skipStepTo: skips), closeTo(withPause, 0.5));
      final pr = progressAlong(rev, const GeoPt(53.004, 90.0), skipStepTo: skips)!;
      expect(pr.remainingM, closeTo(withPause, 0.5));
      final mid = progressAlong(rev, const GeoPt(53.003, 90.0), skipStepTo: skips)!;
      expect(mid.remainingM, closeTo(111, 3)); // осталась только часть до начала записи после паузы... 
    });
  });
}
