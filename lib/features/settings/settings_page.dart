import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';

/// Settings page for theme appearance, source architecture info, and app details.
class SettingsPage extends StatelessWidget {
  const SettingsPage({
    super.key,
    required this.themeMode,
    required this.onThemeModeChanged,
  });

  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: Text('设置与关于', style: AppTypography.pageTitle(context)),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 170),
          sliver: SliverList.list(
            children: [
              Text('界面主题', style: AppTypography.sectionTitle(context)),
              const SizedBox(height: 10),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.system,
                    label: Text('跟随系统'),
                    icon: Icon(Icons.brightness_auto_rounded),
                  ),
                  ButtonSegment(
                    value: ThemeMode.light,
                    label: Text('浅色纸感'),
                    icon: Icon(Icons.light_mode_rounded),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    label: Text('深色护眼'),
                    icon: Icon(Icons.dark_mode_rounded),
                  ),
                ],
                selected: {themeMode},
                onSelectionChanged: (selection) {
                  if (selection.isNotEmpty) {
                    onThemeModeChanged(selection.first);
                  }
                },
              ),
              const SizedBox(height: 22),
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadius.all(Radius.circular(16)),
                  side: BorderSide(
                    color: colorScheme.onSurface.withValues(alpha: 0.08),
                  ),
                ),
                child: const Column(
                  children: [
                    ListTile(
                      leading: Icon(Icons.layers_outlined),
                      title: Text('EchoShelf · 回声书架'),
                      subtitle: Text('v0.1.0 · 模块化有声书客户端骨架'),
                    ),
                    Divider(height: 1),
                    ListTile(
                      leading: Icon(Icons.auto_awesome_outlined),
                      title: Text('视觉设计参考'),
                      subtitle: Text('借鉴 MIKUKANO/Wenku8_Flutter 磨砂玻璃与纸感排版'),
                    ),
                    Divider(height: 1),
                    ListTile(
                      leading: Icon(Icons.extension_outlined),
                      title: Text('音源订阅架构'),
                      subtitle: Text('独立源仓库订阅（MIKUKANO/echo-shelf-sources）'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
