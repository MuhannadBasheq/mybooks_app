import 'package:flutter/material.dart';

class AppTheme {
  static final Color _seedColor = Color(0xFF9F8D7C); // لون السيبيا الدافئ

  // --- نظام الألوان للوضع الفاتح ---
  static final _lightColorScheme = ColorScheme.fromSeed(
    seedColor: _seedColor,
    brightness: Brightness.light,
  );

  // --- نظام الألوان للوضع الداكن ---
  static final _darkColorScheme = ColorScheme.fromSeed(
    seedColor: _seedColor,
    brightness: Brightness.dark,
  );

  // --- الثيم الفاتح الكامل ---
  static final ThemeData lightTheme = ThemeData(
    useMaterial3: true,
   // fontFamily: 'Cairo',
    colorScheme: _lightColorScheme,
    appBarTheme: AppBarTheme(
      // لون الشريط العلوي يتولد تلقائياً من الثيم
      backgroundColor: _lightColorScheme.surfaceContainer,
      foregroundColor: _lightColorScheme.onSurfaceVariant,
    ),
  );

  // --- الثيم الداكن الكامل ---
  static final ThemeData darkTheme = ThemeData(
    useMaterial3: true,
    //fontFamily: 'Cairo',
    colorScheme: _darkColorScheme,
    appBarTheme: AppBarTheme(
      backgroundColor: _darkColorScheme.surfaceContainer,
      foregroundColor: _darkColorScheme.onSurfaceVariant,
    ),
  );
}