import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Метка сборки: показывается на экране, чтобы было видно, какая версия установлена.
const String kBuildLabel = '0.3.0-dev7';

/// Одна записанная ошибка.
class DiagError {
  DiagError(this.source, this.stage, this.error, this.stack)
      : time = DateTime.now();

  final String source;
  final String stage;
  final Object error;
  final StackTrace? stack;
  final DateTime time;

  String get text =>
      '[${time.toIso8601String()}] $source (этап: $stage)\n$error\n\n${stack ?? '(стека нет)'}';
}

/// Диагностика: журнал ошибок в файл и в память, текущий этап запуска, безопасный режим.
/// Ничего здесь не должно падать: все обращения к файлам и к нативной части обёрнуты в try/catch.
class Diag {
  Diag._();

  static const MethodChannel _native = MethodChannel('ru.mojnavigator/diag');

  static final ValueNotifier<List<DiagError>> errors =
      ValueNotifier<List<DiagError>>(const []);

  static String currentStage = 'старт';
  static String? logPath;
  static bool safeMode = false;
  static File? _logFile;
  static File? _safeFile;

  /// Готовит папку журнала и читает флаг безопасного режима.
  static Future<void> init() async {
    Directory? dir;
    try {
      dir = await getExternalStorageDirectory();
    } catch (_) {}
    if (dir == null) {
      try {
        dir = await getApplicationDocumentsDirectory();
      } catch (_) {}
    }
    if (dir != null) {
      try {
        await dir.create(recursive: true);
        _logFile = File(p.join(dir.path, 'diag_log.txt'));
        logPath = _logFile!.path;
        _logFile!.writeAsStringSync(
          '--- запуск ${DateTime.now().toIso8601String()} версия $kBuildLabel ---\n',
          mode: FileMode.append,
          flush: true,
        );
      } catch (_) {
        _logFile = null;
      }
    }
    try {
      final support = await getApplicationSupportDirectory();
      _safeFile = File(p.join(support.path, 'safe_mode.flag'));
      safeMode = _safeFile!.existsSync();
    } catch (_) {}
  }

  static void setSafeMode(bool value) {
    safeMode = value;
    try {
      final f = _safeFile;
      if (f == null) return;
      if (value) {
        f.writeAsStringSync('1', flush: true);
      } else if (f.existsSync()) {
        f.deleteSync();
      }
    } catch (_) {}
  }

  /// Запоминает этап (и в нативный файл: если процесс умрёт, при следующем запуске его покажут).
  static void stage(String name) {
    currentStage = name;
    _appendLog('этап: $name');
    try {
      unawaited(
        _native.invokeMethod<void>('stage', name).catchError((Object _) {}),
      );
    } catch (_) {}
  }

  static void record(String source, Object error, StackTrace? stack) {
    final e = DiagError(source, currentStage, error, stack);
    _appendLog(e.text);
    // Список меняем после кадра, чтобы не трогать виджеты во время сборки.
    scheduleMicrotask(() {
      errors.value = [...errors.value, e];
    });
  }

  /// Запись только в файл журнала, без показа на экране как ошибки
  /// (например, причина, по которой маршрут по дорогам не построился, или «карта ещё не готова»).
  static void note(String source, String text) {
    _appendLog('[${DateTime.now().toIso8601String()}] $source: $text');
  }

  /// Отправить файл журнала diag_log.txt (Telegram, почта и т.п.) через стандартное меню «Поделиться».
  /// Если файла нет: отправляет [fallbackText] как текст. Возвращает текст ошибки или null.
  static Future<String?> shareLog(String fallbackText) async {
    try {
      final f = _logFile;
      if (f != null && f.existsSync()) {
        await SharePlus.instance.share(ShareParams(
          files: [XFile(f.path, mimeType: 'text/plain', name: 'diag_log.txt')],
          subject: 'Мой Навигатор $kBuildLabel: журнал ошибок',
          text: 'Мой Навигатор $kBuildLabel: журнал ошибок (diag_log.txt)',
        ));
      } else {
        await SharePlus.instance.share(ShareParams(text: fallbackText, subject: 'Мой Навигатор: журнал ошибок'));
      }
      return null;
    } catch (e) {
      return '$e';
    }
  }

  static void _appendLog(String line) {
    try {
      _logFile?.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
    } catch (_) {}
  }

  static Future<void> copy(String text) async {
    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (_) {}
  }
}
