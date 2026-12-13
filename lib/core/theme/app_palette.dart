import 'package:flutter/material.dart';

/// Named accent color presets for paper/ink visual themes.
class AppAccentPreset {
  const AppAccentPreset({
    required this.name,
    required this.seed,
  });

  final String name;
  final int seed;

  Color get color => Color(seed);
}

/// Soft editorial color palette inspired by mikufoxxx/Wenku8_Flutter.
class AppPalette {
  AppPalette._();

  static const Color lightBackground = Color(0xFFF6F4EF);
  static const Color lightSurface = Color(0xFFFFFFFF);
  static const Color lightSurfaceMuted = Color(0xFFECE8DF);
  static const Color lightPrimary = Color(0xFF2F5D62);
  static const Color lightInk = Color(0xFF1E2428);

  static const Color darkBackground = Color(0xFF111316);
  static const Color darkSurface = Color(0xFF1A1D22);
  static const Color darkSurfaceMuted = Color(0xFF242931);
  static const Color darkPrimary = Color(0xFF7FA8AD);
  static const Color darkInk = Color(0xFFE9ECEF);

  static const int defaultSeed = 0xFF2F5D62;

  static const List<AppAccentPreset> presets = [
    AppAccentPreset(name: '青瓷', seed: 0xFF2F5D62),
    AppAccentPreset(name: '鼠尾草', seed: 0xFF607D71),
    AppAccentPreset(name: '靛蓝', seed: 0xFF3D5A80),
    AppAccentPreset(name: '陶土', seed: 0xFF9A5B47),
    AppAccentPreset(name: '雾紫', seed: 0xFF6B5B95),
  ];

  static ThemeData lightTheme({int seedValue = defaultSeed}) {
    final seedColor = Color(seedValue);
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
      primary: seedColor,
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

  static ThemeData darkTheme({int seedValue = defaultSeed}) {
    final seedColor = Color(seedValue);
    final baseScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.dark,
      surface: darkBackground,
      onSurface: darkInk,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: baseScheme,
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
