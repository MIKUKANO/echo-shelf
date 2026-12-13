import 'package:flutter/material.dart';

import '../core/source/source_registry.dart';
import '../core/theme/glass_surface.dart';
import '../features/bookshelf/bookshelf_page.dart';
import '../features/discover/discover_page.dart';
import '../features/player/mini_player_bar.dart';
import '../features/settings/settings_page.dart';
import '../features/sources/sources_page.dart';

/// Main application shell hosting the 4 modular tabs and floating GlassDock.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final SourceRegistry _registry = SourceRegistry();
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
      const BookshelfPage(),
      DiscoverPage(registry: _registry),
      SourcesPage(registry: _registry),
      SettingsPage(
        themeMode: widget.themeMode,
        onThemeModeChanged: widget.onThemeModeChanged,
      ),
    ];

    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          IndexedStack(
            index: _currentIndex,
            children: pages,
          ),
          Positioned(
            left: 14,
            right: 14,
            bottom: 12,
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const MiniPlayerBar(),
                  const SizedBox(height: 10),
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
