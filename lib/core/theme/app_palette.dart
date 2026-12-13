import 'package:flutter/material.dart';

/// Soft editorial color palette inspired by Wenku8_Flutter.
class AppPalette {
  AppPalette._();

  static const Color lightBackground = Color(0xFFF6F4EF);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceMuted = Color(0xFFECE8DF);
  static const Color lightPrimary = Color(0xFF2F5D62);
  static const Color lightInk = Color(0xFF1E2428);
  static const Color lightMutedInk = Color(0xFF667077);

  static const Color darkBackground = Color(0xFF111316);
  static const Color darkSurface = Color(0xFF1A1D22);
  static const Color darkSurfaceMuted = Color(0xFF242931);
  static const Color darkPrimary = Color(0xFF7FA8AD);
  static const Color darkInk = Color(0xFFE9ECEF);
  static const Color darkMutedInk = Color(0xFF9AA3AE);

  static ThemeData lightTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: lightPrimary,
      brightness: Brightness.light,
      primary: lightPrimary,
      surface: lightBackground,
      onSurface: lightInk,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: lightBackground,
      cardColor: lightSurface,
      dividerColor: lightInk.withValues(alpha: 0.08),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
    );
  }

  static ThemeData darkTheme() {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: darkPrimary,
      brightness: Brightness.dark,
      primary: darkPrimary,
      surface: darkBackground,
      onSurface: darkInk,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: darkBackground,
      cardColor: darkSurface,
      dividerColor: darkInk.withValues(alpha: 0.1),
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
    );
  }
}
