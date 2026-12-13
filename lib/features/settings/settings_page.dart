import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';
import '../../core/update/app_version.dart';
import '../../core/update/update_service.dart';
import '../downloads/downloads_page.dart';
import '../history/history_page.dart';
import 'update_dialog.dart';

/// Settings page for appearance, bookshelf layout preferences, storage/history, and updates.
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});

  final AppController controller;

  Future<void> _handleCheckUpdate(BuildContext context) async {
    final result = await controller.checkForUpdates(userInitiated: true);
    if (!context.mounted) return;

    if (result.status == UpdateCheckStatus.updateAvailable &&
        result.release != null) {
      await showUpdateDialog(context, controller, result.release!);
      return;
    }

    if (result.status == UpdateCheckStatus.upToDate) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.noReleasePublished
                ? '当前运行 v${AppVersion.version}（GitHub Releases 暂未发布正式版）'
                : '当前已是最新版本 v${AppVersion.version}',
          ),
        ),
      );
      return;
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('检查更新失败：${result.errorMessage ?? '网络异常'}'),
      ),
    );
  }

  String _updateStatusSubtitle(UpdateCheckResult state) {
    switch (state.status) {
      case UpdateCheckStatus.checking:
        return '正在连接 GitHub Releases 检查最新版本…';
      case UpdateCheckStatus.updateAvailable:
        final tag = state.release?.tagName ?? '';
        return controller.hasUnignoredUpdate
            ? '发现新版本 $tag · 点击查看更新内容并下载'
            : '发现版本 $tag（已标记忽略 · 点击仍可查看）';
      case UpdateCheckStatus.upToDate:
        return state.noReleasePublished
            ? '内置版本 v${AppVersion.version} · 仓库暂未发布正式 Release'
            : '当前已为最新版本 v${AppVersion.version}';
      case UpdateCheckStatus.error:
        return '上次检查失败（${state.errorMessage ?? '网络异常'}）· 点击重试';
      case UpdateCheckStatus.idle:
        return '点击检查 GitHub Releases 最新版本';
    }
  }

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
        final customDir = controller.customCacheDir;
        final updateState = controller.updateState;
        final hasUpdate = updateState.status == UpdateCheckStatus.updateAvailable;

        return CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              snap: true,
              toolbarHeight: 68,
              backgroundColor: ArchiveDesign.appBarBackground(context),
              surfaceTintColor: Colors.transparent,
              title: const ArchiveMasthead(
                title: '设置与关于',
                code: 'ARCHIVE · SETTINGS',
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 174),
              sliver: SliverList.list(
                children: [
                  const ArchiveSectionHeader(
                    title: '界面主题',
                    code: 'APPEARANCE',
                  ),
                  const SizedBox(height: 10),
                  GlassSegmentedControl<ThemeMode>(
                    selected: controller.themeMode,
                    onChanged: controller.setThemeMode,
                    segments: const [
                      GlassSegment(
                        value: ThemeMode.system,
                        label: '跟随系统',
                        icon: CupertinoIcons.circle_lefthalf_fill,
                      ),
                      GlassSegment(
                        value: ThemeMode.light,
                        label: '浅色纸感',
                        icon: CupertinoIcons.sun_max,
                      ),
                      GlassSegment(
                        value: ThemeMode.dark,
                        label: '深色护眼',
                        icon: CupertinoIcons.moon,
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  const ArchiveSectionHeader(
                    title: '主题强调色',
                    code: 'PALETTE',
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: AppPalette.presets.map((preset) {
                      final selected = preset.seed == controller.accentSeed;
                      return JellyTapSurface(
                        onTap: () => controller.setAccentSeed(preset.seed),
                        enableHaptic: true,
                        borderRadius: const BorderRadius.all(
                          Radius.circular(ArchiveDesign.panelRadius + 16),
                        ),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: const BorderRadius.all(
                              Radius.circular(ArchiveDesign.panelRadius + 16),
                            ),
                            color: selected
                                ? preset.color.withValues(alpha: 0.14)
                                : ArchiveDesign.panelColor(context),
                            border: Border.all(
                              color: selected
                                  ? preset.color
                                  : ArchiveDesign.borderColor(context),
                              width: selected ? 1.1 : 0.8,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              CircleAvatar(
                                radius: 7.5,
                                backgroundColor: preset.color,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                preset.name,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 22),
                  const ArchiveSectionHeader(
                    title: '书架陈列偏好',
                    code: 'SHELF LAYOUT',
                  ),
                  const SizedBox(height: 10),
                  GlassSegmentedControl<String>(
                    selected: controller.bookshelfViewMode,
                    onChanged: controller.setBookshelfViewMode,
                    segments: const [
                      GlassSegment(
                        value: 'wave',
                        label: '档案波浪',
                        icon: CupertinoIcons.square_stack_3d_down_right,
                      ),
                      GlassSegment(
                        value: 'grid',
                        label: '封面网格',
                        icon: CupertinoIcons.square_grid_2x2,
                      ),
                      GlassSegment(
                        value: 'list',
                        label: '条目列表',
                        icon: CupertinoIcons.list_bullet,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  GlassSegmentedControl<int>(
                    selected: controller.gridColumns,
                    onChanged: controller.setGridColumns,
                    segments: const [
                      GlassSegment(value: 2, label: '2 列宽松'),
                      GlassSegment(value: 3, label: '3 列标准'),
                      GlassSegment(value: 4, label: '4 列紧凑'),
                    ],
                  ),
                  const SizedBox(height: 22),
                  const ArchiveSectionHeader(
                    title: '存储与记录',
                    code: 'STORAGE & HISTORY',
                  ),
                  const SizedBox(height: 8),
                  ArchivePanel(
                    child: Column(
                      children: [
                        ListTile(
                          leading: const Icon(CupertinoIcons.arrow_down_circle),
                          title: const Text('离线缓存管理'),
                          subtitle: Text(
                            cachedCount == 0
                                ? (customDir == null
                                    ? '暂无离线章节缓存 · 默认位置'
                                    : '暂无缓存 · 自定义：$customDir')
                                : '已缓存 $cachedCount 章 · ${formatByteSize(cachedBytes)}',
                          ),
                          trailing:
                              const Icon(CupertinoIcons.chevron_right, size: 18),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) =>
                                    DownloadsPage(controller: controller),
                              ),
                            );
                          },
                        ),
                        const ArchiveRule(),
                        ListTile(
                          leading: const Icon(CupertinoIcons.clock),
                          title: const Text('播放历史记录'),
                          subtitle: Text(
                            historyCount == 0
                                ? '暂无收听记录'
                                : '共 $historyCount 条最近收听记录',
                          ),
                          trailing:
                              const Icon(CupertinoIcons.chevron_right, size: 18),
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
                    ArchiveSectionHeader(
                      title: '本地音频目录 (${folders.length})',
                      code: 'LOCAL FOLDERS',
                    ),
                    const SizedBox(height: 8),
                    ArchivePanel(
                      child: Column(
                        children: folders
                            .map(
                              (folder) => ListTile(
                                leading: Icon(
                                  CupertinoIcons.folder,
                                  color: colorScheme.primary,
                                ),
                                title: Text(
                                  folder,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: IconButton(
                                  tooltip: '移除目录',
                                  onPressed: () =>
                                      controller.removeLocalFolder(folder),
                                  icon: const Icon(CupertinoIcons.xmark, size: 18),
                                ),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 22),
                  const ArchiveSectionHeader(
                    title: '关于与致谢',
                    code: 'ABOUT & UPDATE',
                  ),
                  const SizedBox(height: 8),
                  ArchivePanel(
                    child: Column(
                      children: [
                        const ListTile(
                          leading: Icon(CupertinoIcons.layers),
                          title: Text('EchoShelf · 回声书架'),
                          subtitle: Text(
                            'v${AppVersion.version} · 模块化有声书与播客客户端',
                          ),
                        ),
                        const ArchiveRule(),
                        ListTile(
                          leading: Icon(
                            CupertinoIcons.arrow_2_circlepath,
                            color: hasUpdate ? colorScheme.primary : null,
                          ),
                          title: Row(
                            children: [
                              const Text('检查应用更新'),
                              if (hasUpdate &&
                                  updateState.release != null) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colorScheme.primary
                                        .withValues(alpha: 0.14),
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(ArchiveDesign.panelRadius),
                                    ),
                                  ),
                                  child: Text(
                                    updateState.release!.tagName,
                                    style: ArchiveDesign.codeStyle(
                                      context,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(_updateStatusSubtitle(updateState)),
                          trailing:
                              updateState.status == UpdateCheckStatus.checking
                                  ? const SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      CupertinoIcons.chevron_right,
                                      size: 18,
                                    ),
                          onTap: () => _handleCheckUpdate(context),
                        ),
                        const ArchiveRule(),
                        const ListTile(
                          leading: Icon(CupertinoIcons.sparkles),
                          title: Text('致谢 · Wenku8_Flutter'),
                          subtitle: Text(
                            '感谢原作者 mikufoxxx（mikufoxxx/Wenku8_Flutter）带来的档案与牛奶玻璃视觉灵感',
                          ),
                        ),
                        const ArchiveRule(),
                        const ListTile(
                          leading: Icon(CupertinoIcons.square_stack_3d_up),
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
