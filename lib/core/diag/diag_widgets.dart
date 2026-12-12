import 'package:flutter/widgets.dart';

import 'diag.dart';

const _bg = Color(0xFFFFFFFF);
const _red = Color(0xFFB71C1C);
const _text = TextStyle(
  color: Color(0xFF000000),
  fontSize: 13,
  decoration: TextDecoration.none,
  fontWeight: FontWeight.normal,
);

/// Простая кнопка без Material (экран ошибки не должен зависеть от остального приложения).
class DiagButton extends StatelessWidget {
  const DiagButton(this.label, this.onTap, {super.key});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(right: 8, top: 4, bottom: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF2E6B3F),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: _text.copyWith(color: const Color(0xFFFFFFFF), fontSize: 14),
        ),
      ),
    );
  }
}

/// Полный экран ошибок: текст, стек, путь к файлу журнала, кнопка «Копировать».
class DiagErrorScreen extends StatelessWidget {
  const DiagErrorScreen({
    super.key,
    required this.errors,
    this.onContinue,
    this.title = 'Ошибка',
    this.extra = '',
  });

  final List<DiagError> errors;
  final VoidCallback? onContinue;
  final String title;
  final String extra;

  String get _all {
    final b = StringBuffer()
      ..writeln('Мой Навигатор $kBuildLabel')
      ..writeln('Этап: ${Diag.currentStage}')
      ..writeln('Файл журнала: ${Diag.logPath ?? '(не создан)'}')
      ..writeln(extra);
    for (final e in errors) {
      b
        ..writeln('----')
        ..writeln(e.text);
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        color: _bg,
        padding: EdgeInsets.fromLTRB(
          12,
          MediaQuery.maybeOf(context)?.padding.top ?? 24,
          12,
          12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$title ($kBuildLabel)',
              style: _text.copyWith(
                color: _red,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text('Этап: ${Diag.currentStage}', style: _text),
            Text(
              'Файл журнала: ${Diag.logPath ?? '(не создан)'}',
              style: _text,
            ),
            Row(
              children: [
                DiagButton('Копировать', () => Diag.copy(_all)),
                DiagButton('Поделиться журналом', () => Diag.shareLog(_all)),
                if (onContinue != null)
                  DiagButton('Продолжить', onContinue!),
              ],
            ),
            Expanded(
              child: SingleChildScrollView(
                child: Text(
                  extra.isEmpty ? _bodyOnly : '$extra\n\n$_bodyOnly',
                  style: _text.copyWith(fontFamily: 'monospace', fontSize: 11),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String get _bodyOnly => errors.map((e) => e.text).join('\n\n----\n\n');
}

/// Что показывать вместо упавшего виджета (вместо серого/белого квадрата).
Widget diagErrorWidget(FlutterErrorDetails details) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Container(
      color: const Color(0xFFFFEBEE),
      padding: const EdgeInsets.all(6),
      child: Text(
        'Ошибка в виджете:\n${details.exceptionAsString()}',
        maxLines: 14,
        style: _text.copyWith(fontSize: 11, color: _red),
      ),
    ),
  );
}
