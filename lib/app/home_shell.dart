import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../core/theme/archive_design.dart';
import '../core/theme/glass_surface.dart';
import '../features/bookshelf/bookshelf_page.dart';
import '../features/discover/discover_page.dart';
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

  @override
  Widget build(BuildContext context) {
    final pages = [
      BookshelfPage(controller: widget.controller),
      DiscoverPage(
        controller: widget.controller,
        onGoToSources: () => setState(() => _currentIndex = 2),
      ),
      SourcesPage(controller: widget.controller),
      SettingsPage(controller: widget.controller),
    ];

    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          IndexedStack(
            index: _currentIndex,
            children: pages,
          ),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: ProgressiveEdgeBlur(fromBottom: true, height: 156),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 10,
            child: SafeArea(
              top: false,
              child: ListenableBuilder(
                listenable: widget.controller,
                builder: (context, _) {
                  final dockItems = [
                    const GlassDockItem(
                      label: '书架',
                      icon: CupertinoIcons.book,
                      activeIcon: CupertinoIcons.book_fill,
                    ),
                    const GlassDockItem(
                      label: '发现',
                      icon: CupertinoIcons.compass,
                      activeIcon: CupertinoIcons.compass_fill,
                    ),
                    const GlassDockItem(
                      label: '音源',
                      icon: CupertinoIcons.square_stack_3d_up,
                      activeIcon: CupertinoIcons.square_stack_3d_up_fill,
                    ),
                    GlassDockItem(
                      label: '我的',
                      icon: CupertinoIcons.slider_horizontal_3,
                      activeIcon: CupertinoIcons.person_crop_circle_fill,
                      hasBadge: widget.controller.hasUnignoredUpdate,
                    ),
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
                        onTap: (index) => setState(() => _currentIndex = index),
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
