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
