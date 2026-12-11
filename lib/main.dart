import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'app/app.dart';
import 'core/diag/diag.dart';
import 'core/diag/diag_widgets.dart';
import 'core/diag/startup_gate.dart';

/// Точка входа. Тяжёлая инициализация (БД, Valhalla, карта) вынесена в StartupGate:
/// там каждый этап в своём try/catch. Любая ошибка попадает в журнал и на экран, а не в белое окно.
void main() {
  runZonedGuarded<void>(
    () {
      WidgetsFlutterBinding.ensureInitialized();

      FlutterError.onError = (FlutterErrorDetails d) {
        Diag.record('Flutter', d.exception, d.stack);
        if (kDebugMode) FlutterError.dumpErrorToConsole(d);
      };
      PlatformDispatcher.instance.onError = (Object e, StackTrace s) {
        Diag.record('Platform', e, s);
        return true;
      };
      ErrorWidget.builder = diagErrorWidget;

      runApp(const StartupGate(app: MojNavigatorApp()));
    },
    (Object e, StackTrace s) => Diag.record('Zone', e, s),
  );
}
