import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moj_navigator/core/db/app_database.dart';
import 'package:moj_navigator/core/geo/geo_utils.dart';

void main() {
  test('schema.sql делится на команды, триггеры не ломаются', () {
    final sql = File('assets/db/schema.sql').readAsStringSync();
    final parts = AppDatabase.splitSchema(sql);
    expect(parts.length, greaterThan(20));
    expect(
      parts
          .where((s) => s.startsWith('CREATE TRIGGER'))
          .every((s) => s.trim().endsWith('END;')),
      isTrue,
    );
  });

  test('bbox полигона', () {
    final b = bboxOfGeometry({
      'type': 'Polygon',
      'coordinates': [
        [
          [90.0, 53.3],
          [90.3, 53.3],
          [90.3, 53.5],
          [90.0, 53.3],
        ],
      ],
    });
    expect(b.minLon, 90.0);
    expect(b.maxLon, 90.3);
    expect(b.minLat, 53.3);
    expect(b.maxLat, 53.5);
  });

  test('polyline6 декодируется', () {
    // Пример из документации Google для polyline5; для polyline6 проверяем на самосогласованность:
    // одна точка (lat=1.0, lon=2.0) -> целые 1000000 и 2000000.
    String enc(int v) {
      var n = v < 0 ? ~(v << 1) : (v << 1);
      final sb = StringBuffer();
      while (n >= 0x20) {
        sb.writeCharCode((0x20 | (n & 0x1f)) + 63);
        n >>= 5;
      }
      sb.writeCharCode(n + 63);
      return sb.toString();
    }

    final pts = decodePolyline6(enc(1000000) + enc(2000000));
    expect(pts.single, [2.0, 1.0]);
  });
}
