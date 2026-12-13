import 'package:flutter/material.dart';

import '../core/theme/archive_design.dart';
import '../core/theme/glass_surface.dart';
import '../features/bookshelf/bookshelf_page.dart';
import '../features/discover/discover_page.dart';
import '../features/player/mini_player_bar.dart';
import '../features/settings/settings_page.dart';
import '../features/sources/sources_page.dart';
import 'app_controller.dart';

/// Main application shell hosting the 4 modular tabs, edge fade, and centered GlassDock.
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, required this.controller});

  final AppController controller;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _currentIndex = 0;

  static const List<GlassDockItem> _dockItems = [
    GlassDockItem(
      label: '书架',
      icon: Icons.collections_bookmark_outlined,
      activeIcon: Icons.collections_bookmark_rounded,
    ),
    GlassDockItem(
      label: '发现',
      icon: Icons.explore_outlined,
      activeIcon: Icons.explore_rounded,
    ),
    GlassDockItem(
      label: '音源',
      icon: Icons.extension_outlined,
      activeIcon: Icons.extension_rounded,
    ),
    GlassDockItem(
      label: '我的',
      icon: Icons.tune_outlined,
      activeIcon: Icons.tune_rounded,
    ),
  ];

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
            child: ScrollEdgeFade(fromBottom: true, height: 148),
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 10,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MiniPlayerBar(controller: widget.controller),
                  const SizedBox(height: 8),
                  GlassDock(
                    items: _dockItems,
                    currentIndex: _currentIndex,
                    onTap: (index) => setState(() => _currentIndex = index),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
