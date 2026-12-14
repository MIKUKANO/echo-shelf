import 'package:flutter/material.dart';

import 'archive_design.dart';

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

/// Soft editorial color palette aligned with ArchiveDesign.
class AppPalette {
  AppPalette._();

  static const Color lightBackground = ArchiveDesign.background;
  static const Color lightSurface = ArchiveDesign.surface;
  static const Color lightPrimary = Color(0xFF607D71);
  static const Color lightInk = ArchiveDesign.ink;

  static const Color darkBackground = ArchiveDesign.darkBackground;
  static const Color darkSurface = ArchiveDesign.darkSurface;
  static const Color darkInk = ArchiveDesign.darkInk;

  static const int defaultSeed = 0xFF246581;

  static const List<AppAccentPreset> presets = [
    AppAccentPreset(name: '鼠尾草', seed: 0xFF607D71),
    AppAccentPreset(name: '浅海', seed: defaultSeed),
    AppAccentPreset(name: '青瓷', seed: 0xFF2F5D62),
    AppAccentPreset(name: '靛蓝', seed: 0xFF3D5A80),
    AppAccentPreset(name: '陶土', seed: 0xFF9A5B47),
    AppAccentPreset(name: '雾紫', seed: 0xFF6B5B95),
  ];

  static ThemeData lightTheme({int seedValue = defaultSeed}) {
    final seedColor = Color(seedValue);
    final paper = Color.lerp(const Color(0xFFFAFBFF), seedColor, .043)!;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: seedColor,
      brightness: Brightness.light,
      primary: seedColor,
      surface: paper,
      onSurface: lightInk,
    );

    return ThemeData(
      useMaterial3: true,
      splashFactory: NoSplash.splashFactory,
      highlightColor: seedColor.withValues(alpha: 0.045),
      bottomSheetTheme:
          const BottomSheetThemeData(surfaceTintColor: Colors.transparent),
      colorScheme: colorScheme,
      scaffoldBackgroundColor: paper,
      cardColor: lightSurface,
      dividerColor: ArchiveDesign.outline,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 24,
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
      splashFactory: NoSplash.splashFactory,
      highlightColor: seedColor.withValues(alpha: 0.045),
      bottomSheetTheme:
          const BottomSheetThemeData(surfaceTintColor: Colors.transparent),
      colorScheme: baseScheme,
      scaffoldBackgroundColor: darkBackground,
      cardColor: darkSurface,
      dividerColor: ArchiveDesign.darkOutline,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 24,
      ),
    );
  }
}
