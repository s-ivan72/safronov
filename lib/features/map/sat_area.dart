import 'dart:io';
import 'dart:math' as math;

import 'package:path/path.dart' as p;

import 'offline_style.dart';

/// Номера тайлов (z, x, y) для прямоугольника.
List<(int, int, int)> tilesForBBox(double south, double west, double north, double east, int z) {
  int lon2x(double lon) => ((lon + 180) / 360 * (1 << z)).floor().clamp(0, (1 << z) - 1);
  int lat2y(double lat) {
    final r = lat * math.pi / 180;
    return ((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * (1 << z))
        .floor()
        .clamp(0, (1 << z) - 1);
  }
  final out = <(int, int, int)>[];
  for (var x = lon2x(west); x <= lon2x(east); x++) {
    for (var y = lat2y(north); y <= lat2y(south); y++) {
      out.add((z, x, y));
    }
  }
  return out;
}

/// Лимит одной докачки: около 30 МБ.
const int kSatAreaMaxTiles = 2000;

/// Скачать спутник z13–14 для видимой области (нужен интернет). Уже скачанные тайлы пропускаются.
/// Возвращает число скачанных тайлов.
Future<int> downloadSatArea(
  double south, double west, double north, double east, {
  void Function(int done, int total)? onProgress,
  HttpClient? client,
}) async {
  final tiles = [
    for (final z in [13, 14]) ...tilesForBBox(south, west, north, east, z),
  ];
  if (tiles.length > kSatAreaMaxTiles) {
    throw StateError('Область слишком большая (${tiles.length} тайлов). Приблизьте карту.');
  }
  final dir = await satAreaDir();
  final http = client ?? HttpClient();
  http.userAgent = 'MojNavigator/0.2 (github.com/s-ivan72/safronov)';
  var done = 0, got = 0;
  Future<void> one((int, int, int) t) async {
    final (z, x, y) = t;
    final f = File(p.join(dir.path, '$z', '$x', '$y.jpg'));
    if (!await f.exists()) {
      final url = kSatTileUrl
          .replaceAll('{z}', '$z')
          .replaceAll('{x}', '$x')
          .replaceAll('{y}', '$y');
      final req = await http.getUrl(Uri.parse(url));
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.statusCode == 200) {
        await f.parent.create(recursive: true);
        final tmp = File('${f.path}.part');
        await resp.pipe(tmp.openWrite());
        await tmp.rename(f.path);
        got++;
      } else {
        await resp.drain<void>();
      }
    }
    done++;
    onProgress?.call(done, tiles.length);
  }
  // Два потока: бережём бесплатный сервер EOX.
  var i = 0;
  Future<void> worker() async {
    while (i < tiles.length) {
      final t = tiles[i++];
      await one(t);
    }
  }
  await Future.wait([worker(), worker()]);
  return got;
}
