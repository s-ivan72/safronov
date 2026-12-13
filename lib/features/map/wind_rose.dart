import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import 'compass_math.dart';

/// Роза ветров в духе старинных карт: пергамент, сепия, 16-лучевая звезда, лилия на севере.
/// Нарисована кодом (CustomPainter), без картинок из интернета.
class WindRoseButton extends StatelessWidget {
  const WindRoseButton({
    super.key,
    required this.bearing,
    required this.onTap,
    this.size = 72,
  });

  /// Азимут карты в градусах; роза поворачивается так, чтобы «С» смотрела на север.
  final ValueListenable<double> bearing;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Роза ветров. Нажмите, чтобы повернуть карту на север',
      child: Tooltip(
        message: 'Север вверх',
        child: Material(
          color: Colors.transparent,
          shape: const CircleBorder(),
          elevation: 4,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: ValueListenableBuilder<double>(
                valueListenable: bearing,
                builder: (_, b, _) => Transform.rotate(
                  angle: roseRotationRad(b),
                  child: CustomPaint(painter: WindRosePainter()),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class WindRosePainter extends CustomPainter {
  static const _ink = Color(0xFF4E3620); // тёмная сепия
  static const _inkSoft = Color(0xFF8A6A43);
  static const _light = Color(0xFFF6E9C8);
  static const _red = Color(0xFF9B2B1E); // киноварь, как на портуланах

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2;

    // Пергаментный диск.
    final disc = Paint()
      ..shader = const RadialGradient(
        colors: [Color(0xFFF7EBCB), Color(0xFFE5CC96), Color(0xFFC9A765)],
        stops: [0.0, 0.7, 1.0],
      ).createShader(Rect.fromCircle(center: c, radius: r));
    canvas.drawCircle(c, r - 1, disc);

    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..color = _ink;
    canvas.drawCircle(c, r - 1.5, ring..strokeWidth = 2);
    canvas.drawCircle(c, r * 0.80, ring..strokeWidth = 1..color = _inkSoft);
    // Деления по 22,5 градуса между кольцами.
    final tick = Paint()
      ..color = _inkSoft
      ..strokeWidth = 1;
    for (var i = 0; i < 32; i++) {
      final a = i * math.pi / 16;
      final long = i % 2 == 0;
      final r1 = r * (long ? 0.80 : 0.86);
      final r2 = r * 0.93;
      canvas.drawLine(c + Offset(math.sin(a), -math.cos(a)) * r1, c + Offset(math.sin(a), -math.cos(a)) * r2, tick);
    }

    // 16 лучей: длинные (С В Ю З), средние (СВ ЮВ ЮЗ СЗ), короткие.
    for (var i = 0; i < 16; i++) {
      final a = i * math.pi / 8;
      final len = i % 4 == 0 ? r * 0.64 : (i % 2 == 0 ? r * 0.50 : r * 0.36);
      final wid = i % 4 == 0 ? r * 0.13 : (i % 2 == 0 ? r * 0.09 : r * 0.06);
      _ray(canvas, c, a, len, wid, northRay: i == 0);
    }
    // Центральная точка.
    canvas.drawCircle(c, r * 0.06, Paint()..color = _ink);
    canvas.drawCircle(c, r * 0.03, Paint()..color = _light);

    // Лилия на севере, над звездой, между кольцами.
    _fleur(canvas, c + Offset(0, -r * 0.90), r * 0.20);

    // Буквы сторон света: В, Ю, З — внутри внешнего кольца; «С» подписана лилией.
    _letter(canvas, 'С', c + Offset(0, -r * 0.72), r * 0.19, _red);
    _letter(canvas, 'В', c + Offset(r * 0.72, 0), r * 0.16, _ink);
    _letter(canvas, 'Ю', c + Offset(0, r * 0.72), r * 0.16, _ink);
    _letter(canvas, 'З', c + Offset(-r * 0.72, 0), r * 0.16, _ink);
  }

  /// Луч из двух половинок: светлой и тёмной, как на гравюрах.
  void _ray(Canvas canvas, Offset c, double angle, double len, double wid, {bool northRay = false}) {
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle);
    final tip = Offset(0, -len);
    final left = Path()
      ..moveTo(0, 0)
      ..lineTo(-wid, -wid)
      ..lineTo(tip.dx, tip.dy)
      ..close();
    final right = Path()
      ..moveTo(0, 0)
      ..lineTo(wid, -wid)
      ..lineTo(tip.dx, tip.dy)
      ..close();
    canvas.drawPath(left, Paint()..color = northRay ? _red : _light);
    canvas.drawPath(right, Paint()..color = northRay ? const Color(0xFF6E1D14) : _ink);
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = _ink;
    canvas.drawPath(left, edge);
    canvas.drawPath(right, edge);
    canvas.restore();
  }

  /// Простая геральдическая лилия: три лепестка и перевязь.
  void _fleur(Canvas canvas, Offset c, double s) {
    final fill = Paint()..color = _red;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = _ink;
    final mid = Path()
      ..moveTo(c.dx, c.dy - s * 0.95)
      ..cubicTo(c.dx + s * 0.55, c.dy - s * 0.35, c.dx + s * 0.30, c.dy + s * 0.25, c.dx, c.dy + s * 0.35)
      ..cubicTo(c.dx - s * 0.30, c.dy + s * 0.25, c.dx - s * 0.55, c.dy - s * 0.35, c.dx, c.dy - s * 0.95)
      ..close();
    final leftP = Path()
      ..moveTo(c.dx - s * 0.10, c.dy + s * 0.10)
      ..cubicTo(c.dx - s * 0.90, c.dy - s * 0.55, c.dx - s * 1.10, c.dy + s * 0.10, c.dx - s * 0.70, c.dy + s * 0.40)
      ..cubicTo(c.dx - s * 0.45, c.dy + s * 0.55, c.dx - s * 0.25, c.dy + s * 0.35, c.dx - s * 0.10, c.dy + s * 0.10)
      ..close();
    final rightP = Path()
      ..moveTo(c.dx + s * 0.10, c.dy + s * 0.10)
      ..cubicTo(c.dx + s * 0.90, c.dy - s * 0.55, c.dx + s * 1.10, c.dy + s * 0.10, c.dx + s * 0.70, c.dy + s * 0.40)
      ..cubicTo(c.dx + s * 0.45, c.dy + s * 0.55, c.dx + s * 0.25, c.dy + s * 0.35, c.dx + s * 0.10, c.dy + s * 0.10)
      ..close();
    for (final p in [mid, leftP, rightP]) {
      canvas.drawPath(p, fill);
      canvas.drawPath(p, line);
    }
    final band = Rect.fromCenter(center: Offset(c.dx, c.dy + s * 0.38), width: s * 0.9, height: s * 0.16);
    canvas.drawRect(band, Paint()..color = _ink);
  }

  void _letter(Canvas canvas, String t, Offset at, double fontSize, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: t,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w800,
          fontFamily: 'serif',
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
