import 'package:flutter/services.dart' show MethodChannel, rootBundle;
import 'package:flutter/widgets.dart';

import '../../features/map/offline_style.dart';
import '../db/app_database.dart';
import 'diag.dart';
import 'diag_widgets.dart';

/// Один этап запуска: название и действие.
class _Stage {
  const _Stage(this.name, this.run);
  final String name;
  final Future<void> Function() run;
}

/// Корневой виджет: прогоняет тяжёлую инициализацию по этапам (каждый в своём try/catch),
/// показывает, на каком этапе что сломалось, и поверх приложения держит метку версии
/// и полоску «были ошибки, нажмите».
class StartupGate extends StatefulWidget {
  const StartupGate({super.key, required this.app});

  final Widget app;

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  bool _done = false;
  bool _showErrors = false;
  final List<DiagError> _startupErrors = [];
  final List<String> _log = [];

  @override
  void initState() {
    super.initState();
    Diag.errors.addListener(_onErrors);
    _run();
  }

  @override
  void dispose() {
    Diag.errors.removeListener(_onErrors);
    super.dispose();
  }

  void _onErrors() {
    if (mounted) setState(() {});
  }

  Future<void> _run() async {
    final stages = <_Stage>[
      _Stage('Журнал и папки (path_provider)', Diag.init),
      _Stage('Ресурсы приложения (assets/db/schema.sql)', () async {
        await rootBundle.loadString('assets/db/schema.sql');
      }),
      _Stage('Мост Valhalla (нативный плагин)', () async {
        // Только проверка, что плагин на месте: движок не запускается.
        await const MethodChannel('ru.mojnavigator/valhalla')
            .invokeMethod<void>('selfTest');
      }),
      _Stage('База данных (sqflite, R-tree, FTS5)', () async {
        await AppDatabase.open();
      }),
      _Stage('Стиль карты (assets и packs/)', () async {
        await loadOfflineStyle();
      }),
    ];
    for (final s in stages) {
      Diag.stage(s.name);
      if (mounted) setState(() => _log.add('… ${s.name}'));
      try {
        await s.run().timeout(const Duration(seconds: 30));
        if (mounted) setState(() => _log[_log.length - 1] = 'OK  ${s.name}');
      } catch (e, st) {
        final err = DiagError('Запуск', s.name, e, st);
        _startupErrors.add(err);
        Diag.record('Запуск', e, st);
        if (mounted) setState(() => _log[_log.length - 1] = 'ОШИБКА  ${s.name}');
      }
    }
    Diag.stage('приложение запущено');
    if (mounted) setState(() => _done = true);
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_showErrors) {
      body = DiagErrorScreen(
        errors: Diag.errors.value.isNotEmpty ? Diag.errors.value : _startupErrors,
        title: 'Журнал ошибок',
        onContinue: () => setState(() => _showErrors = false),
      );
    } else if (!_done) {
      body = _StartScreen(log: _log);
    } else if (_startupErrors.isNotEmpty && !_ackStartup) {
      body = DiagErrorScreen(
        errors: _startupErrors,
        title: 'При запуске были ошибки',
        extra: _log.join('\n'),
        onContinue: () => setState(() => _ackStartup = true),
      );
    } else {
      body = widget.app;
    }
    final count = Diag.errors.value.length;
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: [
          Positioned.fill(child: body),
          Positioned(
            left: 4,
            bottom: 2,
            child: IgnorePointer(
              child: Text(
                'v$kBuildLabel',
                style: const TextStyle(
                  fontSize: 10,
                  color: Color(0xFFB71C1C),
                  decoration: TextDecoration.none,
                  fontWeight: FontWeight.normal,
                ),
              ),
            ),
          ),
          if (count > 0 && !_showErrors)
            Positioned(
              right: 4,
              bottom: 4,
              child: DiagButton(
                'Ошибок: $count (показать)',
                () => setState(() => _showErrors = true),
              ),
            ),
        ],
      ),
    );
  }

  bool _ackStartup = false;
}

class _StartScreen extends StatelessWidget {
  const _StartScreen({required this.log});

  final List<String> log;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: const Color(0xFFFFFFFF),
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Мой Навигатор: запуск',
              style: TextStyle(
                fontSize: 20,
                color: Color(0xFF000000),
                decoration: TextDecoration.none,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 12),
            for (final l in log)
              Text(
                l,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF000000),
                  decoration: TextDecoration.none,
                  fontWeight: FontWeight.normal,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
