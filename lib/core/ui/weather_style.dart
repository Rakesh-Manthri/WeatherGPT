import 'dart:math' as math;
import 'package:flutter/material.dart';

abstract final class WeatherStyle {
  static const paper = Color(0xFFFAFAF7);
  static const ink = Color(0xFF202522);
  static const muted = Color(0xFF646B68);
  static const line = Color(0xFFE2E4DE);
  static const teal = Color(0xFF087D80);
  static const soft = Color(0xFFE5F2EF);
  static const title = TextStyle(
    fontFamily: 'Source Serif',
    color: ink,
    fontSize: 42,
    fontWeight: FontWeight.w500,
    letterSpacing: -2.1,
    height: 1.13,
  );

  static ThemeData theme(BuildContext context) {
    final base = Theme.of(context);
    return base.copyWith(
      scaffoldBackgroundColor: paper,
      iconTheme: const IconThemeData(color: ink),
      colorScheme: base.colorScheme.copyWith(primary: teal, onSurface: ink),
      textTheme: base.textTheme.apply(
        fontFamily: 'DM Sans',
        bodyColor: ink,
        displayColor: ink,
      ),
    );
  }
}

class WeatherMark extends StatelessWidget {
  const WeatherMark({super.key, this.size = 64});
  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(size, size * .8),
      painter: const _HorizonPainter(),
    );
  }
}

// A rising sun above contour lines. Use the same mark at both text and hero sizes.
class _HorizonPainter extends CustomPainter {
  const _HorizonPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 64);
    final pen = Paint()
      ..color = WeatherStyle.teal
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width < 36 ? 4 : 3
      ..strokeCap = StrokeCap.round;
    const center = Offset(32, 29);
    canvas.drawArc(
      const Rect.fromLTWH(18, 15, 28, 28),
      math.pi,
      math.pi,
      false,
      pen,
    );
    for (int i = 0; i <= 8; i++) {
      final ray = Offset.fromDirection(math.pi + i * math.pi / 8);
      canvas.drawLine(center + ray * 21, center + ray * 27, pen);
    }
    for (var i = 0; i < 3; i++) {
      final y = 35.0 + i * 6;
      final edge = 3.0 + i * 6;
      canvas.drawPath(
        Path()
          ..moveTo(edge, y)
          ..cubicTo(28, y - 6, 36, y + 6, 64 - edge, y),
        pen,
      );
    }
  }

  @override
  bool shouldRepaint(_HorizonPainter oldDelegate) => false;
}
