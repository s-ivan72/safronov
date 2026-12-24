import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show MethodChannel;
import 'package:path/path.dart' as p;

import '../map/offline_style.dart' show packsDir;
import 'pack_manifest.dart';

/// Адрес списка пакетов. Пакеты лежат файлами релиза на GitHub (каждый меньше 2 ГБ).
const String kPacksTag = 'packs-20261211';
const String kManifestUrl =
    'https://github.com/s-ivan72/safronov/releases/download/$kPacksTag/manifest.json';

/// «Водные пакеты» (реки с течением + паромы, v0.3.0) лежат в отдельном предрелизе со своим manifest.json.
const String kWaterTag = 'packs-water-20261212-2';
const String kWaterManifestUrl =
    'https://github.com/s-ivan72/safronov/releases/download/$kWaterTag/manifest.json';

/// Пакеты подложек на всю Россию (v0.4.0, собираются пайплайном tools/data/build_russia_basemaps.py).
/// Необязательный источник: если релиз ещё не выложен, приложение продолжает работать с packs-20261211.
const String kRussiaMapsTag = 'packs-russia-20261223';
const String kRussiaManifestUrl =
    'https://github.com/s-ivan72/safronov/releases/download/$kRussiaMapsTag/manifest.json';

const _ch = MethodChannel('ru.mojnavigator/packs');

/// Состояние пакета на устройстве.
enum PackState { absent, partial, installed, outdated }

class CancelToken {
  bool cancelled = false;
  void cancel() => cancelled = true;
}

class PackStore {
  PackStore({HttpClient? client}) : _client = client ?? HttpClient();

  final HttpClient _client;

  Future<File> fileFor(PackItem it) async => File(p.join((await packsDir()).path, it.file));

  /// Подтверждённая sha256 установленного файла хранится рядом: `<file>.sha256`.
  Future<PackState> state(PackItem it) async {
    final f = await fileFor(it);
    if (await f.exists()) {
      final mark = File('${f.path}.sha256');
      if (await mark.exists() && (await mark.readAsString()).trim() == it.sha256) {
        return PackState.installed;
      }
      return PackState.outdated;
    }
    if (await File('${f.path}.part').exists()) return PackState.partial;
    return PackState.absent;
  }

  Future<int> partialBytes(PackItem it) async {
    final part = File('${(await fileFor(it)).path}.part');
    return await part.exists() ? await part.length() : 0;
  }

  Future<int?> freeBytes() async {
    try {
      return await _ch.invokeMethod<int>('freeBytes', {'path': (await packsDir()).path});
    } catch (_) {
      return null;
    }
  }

  Future<String> sha256Of(File f) async => (await _ch.invokeMethod<String>('sha256', {'path': f.path}))!;

  /// Основной список + водные пакеты + общероссийские подложки (необязательные источники пропускаются при ошибке).
  Future<PackManifest> fetchManifest() async {
    final main = await _fetchOne(kManifestUrl, 'manifest.json');
    final merged = <String, PackItem>{
      for (final it in main.items) '${it.region}/${it.layer.code}': it,
    };
    for (final extra in const [
      (kWaterManifestUrl, 'manifest_water.json'),
      (kRussiaManifestUrl, 'manifest_russia.json'),
    ]) {
      try {
        final m = await _fetchOne(extra.$1, extra.$2);
        for (final it in m.items) {
          merged['${it.region}/${it.layer.code}'] = it;
        }
      } catch (_) {
        // Необязательный релиз ещё не выложен или недоступен — продолжаем с тем, что есть.
      }
    }
    // Общие пакеты на несколько регионов (например, «Дороги, 5 регионов») не предлагаются:
    // каждый из 85 регионов скачивается отдельно.
    final items = merged.values
        .where((it) => it.region != kAllRegionsCode && it.layer != PackLayer.roadsAll)
        .toList();
    return PackManifest(version: main.version, items: items);
  }

  Future<PackManifest> _fetchOne(String url, String cacheName) async {
    final cacheFile = File(p.join((await packsDir()).path, cacheName));
    try {
      final text = await _getText(url);
      final m = PackManifest.parse(text);
      await cacheFile.writeAsString(text);
      return m;
    } catch (e) {
      // Нет сети: последний скачанный список.
      if (await cacheFile.exists()) return PackManifest.parse(await cacheFile.readAsString());
      rethrow;
    }
  }

  Future<String> _getText(String url) async {
    final resp = await _open(url, 0);
    final body = await resp.transform(utf8.decoder).join();
    return body;
  }

  /// GET с ручными переадресациями (GitHub отдаёт 302 на хранилище): заголовок Range
  /// не теряется на переадресации.
  Future<HttpClientResponse> _open(String url, int from) async {
    var uri = Uri.parse(url);
    for (var hop = 0; hop < 8; hop++) {
      final req = await _client.getUrl(uri);
      req.followRedirects = false;
      if (from > 0) req.headers.set(HttpHeaders.rangeHeader, 'bytes=$from-');
      final resp = await req.close().timeout(const Duration(seconds: 30));
      if (resp.isRedirect || (resp.statusCode >= 300 && resp.statusCode < 400)) {
        final loc = resp.headers.value(HttpHeaders.locationHeader);
        await resp.drain<void>();
        if (loc == null) throw HttpException('переадресация без адреса', uri: uri);
        uri = uri.resolve(loc);
        continue;
      }
      if (resp.statusCode != 200 && resp.statusCode != 206) {
        await resp.drain<void>();
        throw HttpException('HTTP ${resp.statusCode}', uri: uri);
      }
      return resp;
    }
    throw HttpException('слишком много переадресаций', uri: uri);
  }

  /// Скачать пакет с докачкой (`<file>.part`), проверить sha256, переименовать.
  /// [onProgress] получает (скачано, всего).
  Future<void> download(
    PackItem it, {
    void Function(int done, int total)? onProgress,
    CancelToken? cancel,
  }) async {
    final f = await fileFor(it);
    final part = File('${f.path}.part');
    var have = await part.exists() ? await part.length() : 0;
    if (have > it.size) {
      await part.delete();
      have = 0;
    }
    final free = await freeBytes();
    final need = it.size - have + 16 * 1024 * 1024;
    if (free != null && free < need) {
      throw PackError('Мало места: нужно ${formatBytes(need)}, свободно ${formatBytes(free)}');
    }
    if (have < it.size) {
      final resp = await _open(it.url, have);
      if (have > 0 && resp.statusCode == 200) {
        // Сервер не поддержал докачку: начинаем заново.
        have = 0;
      }
      final sink = part.openWrite(mode: have > 0 ? FileMode.append : FileMode.write);
      var done = have;
      var last = DateTime.now();
      try {
        await for (final chunk in resp.timeout(const Duration(seconds: 60))) {
          if (cancel?.cancelled ?? false) throw PackError('Отменено');
          sink.add(chunk);
          done += chunk.length;
          final now = DateTime.now();
          if (now.difference(last).inMilliseconds > 300) {
            last = now;
            onProgress?.call(done, it.size);
          }
        }
      } finally {
        await sink.flush();
        await sink.close();
      }
      onProgress?.call(done, it.size);
    }
    final len = await part.length();
    if (len != it.size) {
      throw PackError('Файл не докачан (${formatBytes(len)} из ${formatBytes(it.size)}). Нажмите ещё раз — докачается.');
    }
    final sum = await sha256Of(part);
    if (sum != it.sha256) {
      await part.delete();
      throw PackError('Контрольная сумма не совпала, файл удалён. Скачайте заново.');
    }
    if (await f.exists()) await f.delete();
    await part.rename(f.path);
    await File('${f.path}.sha256').writeAsString(it.sha256);
  }

  Future<void> delete(PackItem it) async {
    final f = await fileFor(it);
    for (final x in [f, File('${f.path}.part'), File('${f.path}.sha256')]) {
      if (await x.exists()) await x.delete();
    }
  }
}

class PackError implements Exception {
  PackError(this.message);
  final String message;
  @override
  String toString() => message;
}
