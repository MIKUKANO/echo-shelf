import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/app_typography.dart';
import '../downloads/downloads_page.dart';
import '../history/history_page.dart';

/// Settings page for appearance, storage/history management, local folders, and open-source attributions.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final folders = controller.localFolders;
        final cachedCount = controller.downloads.allRecords.length;
        final cachedBytes = controller.downloads.totalCacheBytes;
        final historyCount = controller.history.length;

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
                    selected: {controller.themeMode},
                    onSelectionChanged: (selection) {
                      if (selection.isNotEmpty) {
                        controller.setThemeMode(selection.first);
                      }
                    },
                  ),
                  const SizedBox(height: 18),
                  Text('主题强调色', style: AppTypography.sectionTitle(context)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    children: AppPalette.presets.map((preset) {
                      final selected = preset.seed == controller.accentSeed;
                      return InkWell(
                        onTap: () => controller.setAccentSeed(preset.seed),
                        borderRadius:
                            const BorderRadius.all(Radius.circular(24)),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius:
                                const BorderRadius.all(Radius.circular(24)),
                            color: selected
                                ? preset.color.withValues(alpha: 0.14)
                                : colorScheme.onSurface.withValues(alpha: 0.04),
                            border: Border.all(
                              color: selected
                                  ? preset.color
                                  : colorScheme.onSurface
                                      .withValues(alpha: 0.1),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 8,
                                backgroundColor: preset.color,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                preset.name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: selected
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 22),
                  Text('存储与记录', style: AppTypography.sectionTitle(context)),
                  const SizedBox(height: 8),
                  Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: const BorderRadius.all(Radius.circular(16)),
                      side: BorderSide(
                        color: colorScheme.onSurface.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.offline_pin_outlined),
                          title: const Text('离线缓存管理'),
                          subtitle: Text(
                            cachedCount == 0
                                ? '暂无离线章节缓存'
                                : '已缓存 $cachedCount 章 · ${formatByteSize(cachedBytes)}',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    DownloadsPage(controller: controller),
                              ),
                            );
                          },
                        ),
                        const Divider(height: 1),
                        ListTile(
                          leading: const Icon(Icons.history_rounded),
                          title: const Text('播放历史记录'),
                          subtitle: Text(
                            historyCount == 0
                                ? '暂无收听记录'
                                : '共 $historyCount 条最近收听记录',
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    HistoryPage(controller: controller),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                  if (folders.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Text(
                      '本地音频目录 (${folders.length})',
                      style: AppTypography.sectionTitle(context),
                    ),
                    const SizedBox(height: 8),
                    Card(
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            const BorderRadius.all(Radius.circular(16)),
                        side: BorderSide(
                          color: colorScheme.onSurface.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Column(
                        children: folders
                            .map(
                              (folder) => ListTile(
                                leading: const Icon(Icons.folder_outlined),
                                title: Text(
                                  folder,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: IconButton(
                                  tooltip: '移除目录',
                                  onPressed: () =>
                                      controller.removeLocalFolder(folder),
                                  icon: const Icon(Icons.close_rounded),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  Text('关于与致谢', style: AppTypography.sectionTitle(context)),
                  const SizedBox(height: 8),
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
                          subtitle: Text('v0.5.0 · 模块化有声书与播客客户端'),
                        ),
                        Divider(height: 1),
                        ListTile(
                          leading: Icon(Icons.auto_awesome_outlined),
                          title: Text('致谢 · Wenku8_Flutter'),
                          subtitle: Text(
                            '感谢原作者 mikufoxxx（mikufoxxx/Wenku8_Flutter）带来的磨砂玻璃交互与排版灵感',
                          ),
                        ),
                        Divider(height: 1),
                        ListTile(
                          leading: Icon(Icons.extension_outlined),
                          title: Text('音源订阅仓库'),
                          subtitle: Text('MIKUKANO/echo-shelf-sources'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}
