import 'package:flutter/material.dart';

import '../core/theme/app_palette.dart';
import '../core/theme/book_cover_card.dart';
import 'app_controller.dart';
import 'home_shell.dart';
import '../features/settings/listening_setup.dart';

/// Root EchoShelf Flutter application widget.
class EchoShelfApp extends StatefulWidget {
  const EchoShelfApp({super.key, this.controller, this.ownsController = false});
  final bool ownsController;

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
    if (widget.controller == null || widget.ownsController) {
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
          title: '听屿',
          builder: (context, child) =>
              BookAssetScope(cache: _controller.bookAssets, child: child!),
          debugShowCheckedModeBanner: false,
          theme: AppPalette.lightTheme(seedValue: _controller.accentSeed),
          darkTheme: AppPalette.darkTheme(seedValue: _controller.accentSeed),
          themeMode: _controller.themeMode,
          home: !_controller.initialized
              ? const Scaffold(body: Center(child: CircularProgressIndicator()))
              : _controller.needsSetup
                  ? ListeningSetup(
                      controller: _controller,
                      section: ListeningSection.firstRun)
                  : HomeShell(controller: _controller),
        );
      },
    );
  }
}
