import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import 'app_controller.dart';
import 'home_shell.dart';

/// Root EchoShelf Flutter application widget.
class EchoShelfApp extends StatefulWidget {
  const EchoShelfApp({super.key, this.controller});

  final AppController? controller;

  @override
  State<EchoShelfApp> createState() => _EchoShelfAppState();
}

class _EchoShelfAppState extends State<EchoShelfApp> {
  late final AppController _controller;

  @override
  void initState() {
    super.initState();
    _controller = widget.controller ?? AppController();
    _controller.init();
  }

  @override
  void dispose() {
    if (widget.controller == null) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        return MaterialApp(
          title: 'EchoShelf',
          debugShowCheckedModeBanner: false,
          theme: AppPalette.lightTheme(seedValue: _controller.accentSeed),
          darkTheme: AppPalette.darkTheme(seedValue: _controller.accentSeed),
          themeMode: _controller.themeMode,
          home: HomeShell(controller: _controller),
        );
      },
    );
  }
}
