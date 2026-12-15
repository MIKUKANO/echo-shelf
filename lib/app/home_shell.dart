import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/theme/archive_design.dart';
import '../core/theme/glass_surface.dart';
import '../features/bookshelf/bookshelf_page.dart';
import '../features/discover/discover_page.dart';
import '../features/player/full_player_page.dart';
import '../features/player/mini_player_bar.dart';
import '../features/settings/settings_page.dart';
import '../features/sources/sources_page.dart';
import 'app_controller.dart';

/// Main application shell hosting the 4 modular tabs, progressive edge blur, and spring GlassDock.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;
  late final StreamSubscription<bool> _mediaTaps;

  @override
  void initState() {
    super.initState();
    _mediaTaps = AudioService.notificationClicked.listen((clicked) {
      if (!mounted || !clicked || !widget.controller.player.hasActiveBook) {
        return;
      }
      FullPlayerPage.open(context, widget.controller);
    });
  }

  @override
  void dispose() {
    _mediaTaps.cancel();
    super.dispose();
  }

  void _selectTab(int index) {
    if (_currentIndex == index) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      DiscoverPage(
        active: _currentIndex == 0,
        controller: widget.controller,
        onGoToSources: () => _selectTab(2),
      ),
      BookshelfPage(controller: widget.controller),
      SourcesPage(controller: widget.controller),
      SettingsPage(controller: widget.controller),
    ];

    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(
              child: CustomPaint(
                  painter: ArchiveGrid(Theme.of(context).colorScheme.onSurface,
                      MediaQuery.paddingOf(context).top + 60))),
          IndexedStack(
            index: _currentIndex,
            children: pages,
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ProgressiveEdgeBlur(fromBottom: true, height: 102),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) {
                  const dockItems = [
                    GlassDockItem(
                        label: '发现',
                        icon: CupertinoIcons.house,
                        activeIcon: CupertinoIcons.house),
                    GlassDockItem(
                        label: '书架',
                        icon: CupertinoIcons.book,
                        activeIcon: CupertinoIcons.book),
                    GlassDockItem(
                        label: '音源',
                        icon: CupertinoIcons.folder,
                        activeIcon: CupertinoIcons.folder),
                    GlassDockItem(
                        label: '我的',
                        icon: CupertinoIcons.person_crop_circle,
                        activeIcon: CupertinoIcons.person_crop_circle_fill),
                  ];

                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      MiniPlayerBar(controller: widget.controller),
                      if (widget.controller.player.currentBook != null &&
                          widget.controller.player.currentChapter != null)
                        const SizedBox(height: 8),
                      GlassDock(
                        items: dockItems,
                        currentIndex: _currentIndex,
                        onTap: _selectTab,
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}
