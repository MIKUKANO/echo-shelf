import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/theme/app_palette.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/tingyu_mark.dart';
import '../../core/update/app_version.dart';
import '../../core/update/update_service.dart';
import '../downloads/downloads_page.dart';
import '../history/history_page.dart';
import 'appearance_page.dart';
import 'listening_setup.dart';
import 'local_books_page.dart';
import 'update_dialog.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.controller});
  final AppController controller;

  Future<void> _checkUpdate(BuildContext context) async {
    final result = await controller.checkForUpdates(userInitiated: true);
    if (!context.mounted) return;
    if (result.status == UpdateCheckStatus.updateAvailable &&
        result.release != null) {
      await showUpdateDialog(context, controller, result.release!);
      return;
    }
    final message = result.status == UpdateCheckStatus.upToDate
        ? (result.noReleasePublished ? '暂无可用更新' : '已是最新版本')
        : '检查更新失败，请稍后重试';
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  String _versionLabel(UpdateCheckResult state) => switch (state.status) {
        UpdateCheckStatus.checking => '检查中',
        UpdateCheckStatus.updateAvailable => controller.hasUnignoredUpdate
            ? '新版本 ${state.release?.tagName ?? ''}'
            : '已忽略此版本',
        UpdateCheckStatus.error => '重新检查',
        UpdateCheckStatus.upToDate =>
          state.noReleasePublished ? '暂无更新' : '已是最新版本',
        UpdateCheckStatus.idle => AppVersion.version,
      };

  void _about(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
          child: Column(children: [
            const TingyuMark(size: 62),
            const SizedBox(height: 12),
            Text('听屿', style: Theme.of(sheet).textTheme.titleLarge),
            const Text('版本 ${AppVersion.version}'),
            const SizedBox(height: 20),
            Text('界面设计参考了 mikufoxxx 的开源项目 Wenku8_Flutter。感谢所有开源贡献者。',
                textAlign: TextAlign.center,
                style: Theme.of(sheet).textTheme.bodySmall),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => showLicensePage(
                  context: sheet,
                  applicationName: '听屿',
                  applicationVersion: AppVersion.version,
                  applicationIcon: const TingyuMark(size: 42)),
              child: const Text('开源许可'),
            ),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    void open(Widget page) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final downloads = controller.downloads;
        final tasks = downloads.activeTasks;
        final failed =
            tasks.where((task) => task.status == DownloadStatus.failed).length;
        final cachedBytes = downloads.totalCacheBytes;
        final cacheSummary = switch (tasks.length) {
          0 => cachedBytes == 0 ? null : formatByteSize(cachedBytes),
          _ when failed > 0 => '$failed 个失败',
          _ => '${tasks.length} 个下载任务',
        };
        final history = controller.history.length;
        final folders = controller.localFolders.length;
        final player = controller.player;
        final update = controller.updateState;
        final checking = update.status == UpdateCheckStatus.checking;
        final colors = Theme.of(context).colorScheme;
        final notice = controller.storageNotice;
        final mode = switch (controller.themeMode) {
          ThemeMode.dark => '深色',
          ThemeMode.light => '浅色',
          ThemeMode.system => '跟随系统'
        };
        final swatch = AppPalette.presets
            .where((p) => p.seed == controller.accentSeed)
            .firstOrNull;
        return CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              snap: true,
              toolbarHeight: 56,
              backgroundColor: ArchiveDesign.appBarBackground(context),
              surfaceTintColor: Colors.transparent,
              title: const ArchiveMasthead(title: '设置'),
            ),
            SliverToBoxAdapter(
              child: SafeArea(
                top: false,
                child: Center(
                    child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                        20, 8, 20, player.hasActiveBook ? 196 : 112),
                    child: Column(children: [
                      _Group('收听与下载', [
                        _Entry(CupertinoIcons.clock, '最近收听',
                            value: history == 0 ? null : '$history 条',
                            onTap: () =>
                                open(HistoryPage(controller: controller))),
                        _Entry(CupertinoIcons.arrow_down_circle, '离线缓存',
                            value: cacheSummary,
                            highlight: failed > 0,
                            onTap: () =>
                                open(DownloadsPage(controller: controller))),
                        _Entry(CupertinoIcons.folder, '本地有声书',
                            value: folders == 0 ? '导入' : '$folders 个目录',
                            onTap: () =>
                                open(LocalBooksPage(controller: controller))),
                      ]),
                      _Group('偏好设置', [
                        _Entry(CupertinoIcons.headphones, '播放设置',
                            value:
                                '快退 ${player.rewindSeconds} 秒 · 快进 ${player.forwardSeconds} 秒',
                            onTap: () => open(ListeningSetup(
                                controller: controller,
                                section: ListeningSection.playback))),
                        _Entry(CupertinoIcons.tray_arrow_down, '缓存位置',
                            value: controller.storageLabel,
                            onTap: () => open(ListeningSetup(
                                controller: controller,
                                section: ListeningSection.storage))),
                        _Entry(CupertinoIcons.paintbrush, '外观与书架',
                            value: [mode, if (swatch != null) swatch.name]
                                .join(' · '),
                            onTap: () =>
                                open(AppearancePage(controller: controller))),
                      ]),
                      if (notice != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                          child: Text(notice,
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(color: colors.error)),
                        ),
                      _Group('应用', [
                        _Entry(CupertinoIcons.arrow_2_circlepath, '检查更新',
                            value: _versionLabel(update),
                            busy: checking,
                            highlight: controller.hasUnignoredUpdate,
                            onTap:
                                checking ? null : () => _checkUpdate(context)),
                        _Entry(CupertinoIcons.info_circle, '关于听屿',
                            onTap: () => _about(context)),
                      ]),
                    ]),
                  ),
                )),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Group extends StatelessWidget {
  const _Group(this.title, this.entries);
  final String title;
  final List<_Entry> entries;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
            padding: const EdgeInsets.fromLTRB(6, 0, 0, 9),
            child: Semantics(
                header: true,
                child: Text(title,
                    style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.onSurfaceVariant)))),
        ArchivePanel(
          color: ArchiveDesign.panelColor(context),
          borderColor: ArchiveDesign.borderColor(context).withValues(alpha: .6),
          child: Column(children: [
            for (final entry in entries) ...[
              if (entry != entries.first) const ArchiveRule(indent: 52),
              entry,
            ]
          ]),
        ),
      ]),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry(this.icon, this.title,
      {this.value,
      this.busy = false,
      this.highlight = false,
      required this.onTap});
  final IconData icon;
  final String title;
  final String? value;
  final bool busy, highlight;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = Text(title,
        style: theme.textTheme.titleMedium
            ?.copyWith(fontSize: 16, fontWeight: FontWeight.w500));
    final detail = Text(value ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 13,
            color: highlight ? colors.primary : colors.onSurfaceVariant));
    return Semantics(
      button: true,
      enabled: onTap != null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(ArchiveDesign.panelRadius),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(children: [
              Icon(icon, size: 22, color: colors.primary),
              const SizedBox(width: 14),
              Expanded(child: LayoutBuilder(builder: (context, box) {
                if (value == null) return label;
                final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
                if (box.maxWidth < 216 * scale) {
                  return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, const SizedBox(height: 3), detail]);
                }
                return Row(children: [
                  label,
                  const SizedBox(width: 10),
                  Expanded(
                      child: Align(
                          alignment: Alignment.centerRight, child: detail)),
                ]);
              })),
              const SizedBox(width: 8),
              if (busy)
                const CupertinoActivityIndicator(radius: 8)
              else
                Icon(CupertinoIcons.chevron_right,
                    size: 16, color: colors.outline),
            ]),
          ),
        ),
      ),
    );
  }
}
