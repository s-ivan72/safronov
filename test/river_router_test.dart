import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/core/geo/bearing.dart';
import 'package:moj_navigator/features/packs/pack_manifest.dart';
import 'package:moj_navigator/features/routing/multimodal/multimodal_route.dart';
import 'package:moj_navigator/features/routing/water/river_router.dart';
import 'package:moj_navigator/features/routing/water/water_pack.dart';

/// Река течёт с севера на юг: n0 (56.0) -> n1 (55.9) -> n2 (55.8), течение 3 км/ч.
/// Приток с востока n3 -> n1, течение 2 км/ч.
WaterPack _pack({double mainCurrent = 3}) {
  final w = WaterPackWriter();
  final n0 = w.node(92.0, 56.0),
      n1 = w.node(92.0, 55.9),
      n2 = w.node(92.0, 55.8),
      n3 = w.node(92.1, 55.9);
  w.edge(
    n0,
    n1,
    lengthM: 11000,
    name: 'Енисей',
    currentKmh: mainCurrent,
    mid: [(92.0, 55.95)],
  );
  w.edge(n1, n2, lengthM: 11000, name: 'Енисей', currentKmh: mainCurrent);
  w.edge(n3, n1, lengthM: 6000, name: 'Ангара', currentKmh: 2);
  w.ferry(
    'Паром Ёлкино',
    [(92.0, 55.85), (92.01, 55.85)],
    durationS: 1200,
    lengthM: 630,
  );
  w.ferry('', [(92.0, 55.86), (92.01, 55.86)]);
  return WaterPack.decode(w.bytes());
}

void main() {
  group('Водный пакет', () {
    test('чтение: узлы, рёбра, течение, паромы, кириллица', () {
      final p = _pack();
      expect(p.nodeCount, 4);
      expect(p.edges.length, 3);
      expect(p.edges[0].lons.length, 3);
      expect(p.edges[0].lats[1], 5595000);
      expect(p.edges[0].currentKmh, 3);
      expect(p.edgeName(p.edges[2]), 'Ангара');
      expect(p.ferries.length, 2);
      expect(p.ferries[0].name, 'Паром Ёлкино');
      expect(p.ferries[0].durationS, 1200);
      expect(p.ferries[1].durationS, isNull);
      expect(p.ferries[1].name, '');
    });

    test('чужой файл и обрезанный файл не читаются', () {
      expect(
        () => WaterPack.decode(WaterPackWriter().bytes().sublist(0, 3)),
        throwsFormatException,
      );
      final b = WaterPackWriter().bytes();
      b[0] = 0x41;
      expect(() => WaterPack.decode(b), throwsFormatException);
      final full = (WaterPackWriter()..node(1, 1)).bytes();
      expect(
        () => WaterPack.decode(full.sublist(0, full.length - 2)),
        throwsFormatException,
      );
    });
  });

  test('manifest: слой water распознаётся', () {
    final m = PackManifest.parse(
      '{"version":"water-20261212","packs":[{"region":"tyva","layer":"water","file":"water_tyva.bin.gz",'
      '"size":10,"sha256":"AB","url":"u"}]}',
    );
    expect(m.find('tyva', PackLayer.water)!.file, 'water_tyva.bin.gz');
    expect(m.find('tyva', PackLayer.water)!.sha256, 'ab');
  });

  group('Лодочный маршрут', () {
    test('вниз по течению быстрее, чем вверх', () {
      final r = RiverRouter(_pack());
      final down = r.route(56.0, 92.0, 55.8, 92.0)!;
      final up = r.route(55.8, 92.0, 56.0, 92.0)!;
      expect(down.distanceM, closeTo(22000, 1));
      expect(down.downstreamM, closeTo(22000, 1));
      expect(down.upstreamM, closeTo(0, 1));
      expect(down.durationS, closeTo(22 / 18 * 3600, 1)); // 15 + 3
      expect(up.upstreamM, closeTo(22000, 1));
      expect(up.durationS, closeTo(22 / 12 * 3600, 1)); // 15 - 3
      expect(down.geometry.first[1], closeTo(56.0, 1e-6));
      expect(down.geometry.last[1], closeTo(55.8, 1e-6));
      expect(up.geometry.first[1], closeTo(55.8, 1e-6));
    });

    test('без течения (множитель 0): в обе стороны одинаково, 15 км/ч', () {
      final r = RiverRouter(
        _pack(),
        speeds: const BoatSpeeds(currentFactor: 0),
      );
      final a = r.route(56.0, 92.0, 55.8, 92.0)!,
          b = r.route(55.8, 92.0, 56.0, 92.0)!;
      expect(a.durationS, closeTo(22 / 15 * 3600, 1));
      expect(b.durationS, closeTo(a.durationS, 1e-6));
    });

    test('по одному ребру от середины до середины', () {
      final r = RiverRouter(_pack());
      final x = r.route(55.975, 92.0, 55.925, 92.0)!;
      expect(x.distanceM, closeTo(5500, 60));
      expect(x.upstreamM, 0);
      expect(x.geometry.length, greaterThanOrEqualTo(2));
    });

    test('с притока вниз, потом вверх по главной реке', () {
      final r = RiverRouter(_pack());
      final x = r.route(55.9, 92.1, 56.0, 92.0)!;
      expect(x.downstreamM, closeTo(6000, 1));
      expect(x.upstreamM, closeTo(11000, 1));
      expect(x.riverNames, ['Ангара', 'Енисей']);
      expect(x.durationS, closeTo(6 / 17 * 3600 + 11 / 12 * 3600, 1));
      final st = x.toStage();
      expect(st.mode, TravelMode.boat);
      expect(st.note, contains('Ангара → Енисей'));
      expect(st.note, contains('вверх 11,0 км'));
    });

    test('против сильного течения не пройти', () {
      final r = RiverRouter(_pack(mainCurrent: 13));
      expect(r.route(56.0, 92.0, 55.8, 92.0), isNotNull);
      expect(r.route(55.8, 92.0, 56.0, 92.0), isNull);
    });

    test('точка далеко от реки: маршрута нет', () {
      final r = RiverRouter(_pack());
      expect(r.snap(56.0, 95.0), isNull);
      expect(r.route(56.0, 95.0, 55.8, 92.0), isNull);
      final s = r.snap(55.95, 92.01)!;
      expect(s.distanceM, closeTo(624, 5));
    });
  });

  // Проверка на настоящем пакете Красноярского края (если он есть на этом компьютере).
  final dir =
      Platform.environment['WATER_PACK_DIR'] ??
      '/workspace/safronov-routing/water';
  final real = File('$dir/water_krasnoyarsk.bin.gz');
  test('настоящий пакет: Красноярск, Енисейск, Ангара', () {
    final sw = Stopwatch()..start();
    final p = WaterPack.decodeGz(real.readAsBytesSync());
    final tLoad = sw.elapsedMilliseconds;
    final r = RiverRouter(p);
    final tIndex = sw.elapsedMilliseconds - tLoad;
    const kras = (56.01, 92.87), yen = (58.45, 92.17), mot = (58.18, 94.70);
    String fmt(RiverRoute x) =>
        '${distanceRu(x.distanceM)}, ${durationRu(x.durationS)} (вниз ${distanceRu(x.downstreamM)}, вверх ${distanceRu(x.upstreamM)}; '
        'до воды ${x.start.distanceM.round()} и ${x.end.distanceM.round()} м; ${x.riverNames.take(6).join(' → ')})';
    final sw2 = Stopwatch()..start();
    final a = r.route(kras.$1, kras.$2, yen.$1, yen.$2)!;
    final tRoute = sw2.elapsedMilliseconds;
    final b = r.route(yen.$1, yen.$2, kras.$1, kras.$2)!;
    final c = r.route(yen.$1, yen.$2, mot.$1, mot.$2)!;
    final d = r.route(mot.$1, mot.$2, yen.$1, yen.$2)!;
    // ignore: avoid_print
    print(
      'пакет: ${real.lengthSync()} байт, узлов ${p.nodeCount}, рёбер ${p.edges.length}, паромов ${p.ferries.length}; '
      'чтение $tLoad мс, граф $tIndex мс, маршрут $tRoute мс\n'
      'Красноярск → Енисейск: ${fmt(a)}\nЕнисейск → Красноярск: ${fmt(b)}\n'
      'Енисейск → Мотыгино: ${fmt(c)}\nМотыгино → Енисейск: ${fmt(d)}',
    );
    expect(a.downstreamM, greaterThan(a.upstreamM));
    expect(b.durationS, greaterThan(a.durationS));
    expect(a.riverNames, contains('Енисей'));
    expect(c.riverNames, contains('Ангара'));
  }, skip: real.existsSync() ? false : 'нет файла ${real.path}');
}
