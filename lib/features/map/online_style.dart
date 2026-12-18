import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'offline_style.dart';

/// Онлайн-карта (dev7): стиль OpenFreeMap «Liberty» (векторные тайлы OpenStreetMap),
/// без ключа. Офлайн-карты не меняются: это отдельный переключатель в «Слоях».
const String kOnlineStyleUrl = 'https://tiles.openfreemap.org/styles/liberty';

const String kOnlineAttribution = 'Онлайн-карта: OpenFreeMap © OpenMapTiles © OpenStreetMap';

/// Скачать стиль онлайн-карты. При успехе сохраняет копию в папку приложения,
/// чтобы при следующем включении карта открылась быстрее. Если сети нет,
/// берётся последняя сохранённая копия (сами тайлы всё равно грузятся из сети).
/// Возвращает JSON стиля или бросает исключение, если нет ни сети, ни копии.
Future<String> loadOnlineStyle({HttpClient? client, Duration timeout = const Duration(seconds: 12)}) async {
  final cache = File(p.join((await packsDir()).path, 'online_style_liberty.json'));
  final http = client ?? HttpClient();
  try {
    http.userAgent = 'MojNavigator/0.3 (github.com/s-ivan72/safronov)';
    final req = await http.getUrl(Uri.parse(kOnlineStyleUrl)).timeout(timeout);
    final resp = await req.close().timeout(timeout);
    if (resp.statusCode != 200) throw HttpException('HTTP ${resp.statusCode}');
    final body = await resp.transform(utf8.decoder).join().timeout(timeout);
    final st = jsonDecode(body);
    if (st is! Map || st['layers'] is! List) throw const FormatException('стиль онлайн-карты не распознан');
    try {
      await cache.writeAsString(body, flush: true);
    } catch (_) {}
    return body;
  } catch (e) {
    if (await cache.exists()) {
      final body = await cache.readAsString();
      if (body.isNotEmpty) return body;
    }
    rethrow;
  } finally {
    if (client == null) http.close(force: true);
  }
}
