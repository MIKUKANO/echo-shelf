import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import 'home_shell.dart';

/// Root EchoShelf Flutter application widget.
class EchoShelfApp extends StatefulWidget {
  const EchoShelfApp({super.key});

  @override
  State<EchoShelfApp> createState() => _EchoShelfAppState();
}

class _EchoShelfAppState extends State<EchoShelfApp> {
  ThemeMode _themeMode = ThemeMode.system;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'EchoShelf',
      debugShowCheckedModeBanner: false,
      theme: AppPalette.lightTheme(),
      darkTheme: AppPalette.darkTheme(),
      themeMode: _themeMode,
      home: HomeShell(
        themeMode: _themeMode,
        onThemeModeChanged: (mode) => setState(() => _themeMode = mode),
      ),
    );
  }
}
