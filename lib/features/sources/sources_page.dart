import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';
import 'source_config_sheet.dart';

/// Subscribed source repositories, installable catalog, and user-installed sources page.
class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  Future<void> _uninstall(String id, String name) async {
    final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
              title: Text('卸载$name？'),
              content: const Text('将清除这个音源在听屿保存的登录信息和偏好。书架和离线缓存会保留。'),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('取消')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('卸载')),
              ],
            ));
    if (confirmed == true && mounted) {
      await widget.controller.uninstallSource(id);
    }
  }

  Future<void> _showAddRepoDialog() async {
    var url = '';
    final addedUrl = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('添加音源仓库'),
          content: TextField(
            keyboardType: TextInputType.url,
            autocorrect: false,
            onChanged: (value) => url = value,
            decoration: const InputDecoration(
              labelText: '仓库索引地址',
              hintText: 'https://example.org/index.min.json',
              border: OutlineInputBorder(),
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(url.trim()),
              child: const Text('添加并同步'),
            ),
          ],
        );
      },
    );

    if (mounted && addedUrl != null && addedUrl.isNotEmpty) {
      await widget.controller.addRepo(addedUrl);
    }
  }

  String _formatSyncTime(DateTime? dt) {
    if (dt == null) return '尚未同步';
    final local = dt.toLocal();
    return '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final registry = widget.controller.registry;
        final repos = registry.repos;
        final indexes = registry.repoIndexes;
        final installed = widget.controller.installedSources;
        final catalog = widget.controller.catalogSources;
        final syncing = widget.controller.isSyncingRepos;
        final syncError = widget.controller.syncError;

        return RefreshIndicator(
          onRefresh: widget.controller.refreshRepos,
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                floating: true,
                snap: true,
                toolbarHeight: 56,
                backgroundColor: ArchiveDesign.appBarBackground(context),
                surfaceTintColor: Colors.transparent,
                title: const ArchiveMasthead(
                  title: '音源管理',
                ),
                actions: [
                  if (syncing)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 10),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else
                    GlassIconChip(
                      tooltip: '刷新所有源仓库',
                      icon: CupertinoIcons.arrow_2_circlepath,
                      onTap: widget.controller.refreshRepos,
                    ),
                  const SizedBox(width: 8),
                  GlassIconChip(
                    tooltip: '添加仓库地址',
                    icon: CupertinoIcons.link,
                    onTap: _showAddRepoDialog,
                  ),
                  const SizedBox(width: 16),
                ],
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 186),
                sliver: SliverList.list(
                  children: [
                    if (syncError != null) ...[
                      ArchivePanel(
                        color: colorScheme.errorContainer,
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          '仓库同步遇到问题：$syncError',
                          style: TextStyle(
                            color: colorScheme.onErrorContainer,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                    ArchiveSectionHeader(
                      title: '已安装音源 (${installed.length})',
                    ),
                    const SizedBox(height: 8),
                    if (installed.isEmpty)
                      ArchivePanel(
                        margin: const EdgeInsets.only(bottom: 16),
                        padding: const EdgeInsets.all(18),
                        child: Text(
                          '暂无音源',
                          style: AppTypography.mutedBody(context),
                        ),
                      )
                    else
                      ...installed.map((source) {
                        final hasConfig = source.auth.requiresCredentials ||
                            source.auth.fields.isNotEmpty ||
                            (source.playback?.qualities.isNotEmpty ?? false);
                        final configured =
                            widget.controller.isSourceConfigured(source);

                        return ArchivePanel(
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            contentPadding:
                                const EdgeInsets.only(left: 10, right: 6),
                            horizontalTitleGap: 10,
                            leading: _SourceAvatar(iconUrl: source.iconUrl),
                            title: Text(
                              source.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              source.supported
                                  ? '版本 ${source.version}'
                                  : '请刷新仓库并更新音源',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (hasConfig)
                                  GlassPillButton(
                                    label: configured ? '配置' : '登录',
                                    onTap: () => showSourceConfigSheet(
                                      context,
                                      widget.controller,
                                      source,
                                    ),
                                  ),
                                IconButton(
                                  tooltip: '卸载音源',
                                  onPressed: () =>
                                      _uninstall(source.id, source.name),
                                  icon: const Icon(
                                    CupertinoIcons.trash,
                                    size: 19,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }),
                    const SizedBox(height: 16),
                    const ArchiveSectionHeader(
                      title: '已订阅源仓库',
                    ),
                    const SizedBox(height: 8),
                    if (repos.isEmpty)
                      ArchivePanel(
                        padding: const EdgeInsets.all(18),
                        child: Column(children: [
                          const Text('添加你信任的仓库地址，再选择要安装的音源。'),
                          const SizedBox(height: 14),
                          GlassPillButton(
                              label: '添加仓库',
                              icon: CupertinoIcons.plus,
                              onTap: _showAddRepoDialog),
                        ]),
                      ),
                    ...repos.map((repo) {
                      final count = indexes[repo.indexUrl]?.sources.length;
                      return ArchivePanel(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ListTile(
                          contentPadding:
                              const EdgeInsets.only(left: 10, right: 6),
                          horizontalTitleGap: 10,
                          leading: Icon(
                            CupertinoIcons.archivebox,
                            color: colorScheme.primary,
                          ),
                          title: Tooltip(
                              message: repo.indexUrl, child: Text(repo.name)),
                          subtitle: Text(
                            '${count != null ? '$count 个音源 · ' : ''}'
                            '${_formatSyncTime(repo.lastSyncedAt)}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption(context),
                          ),
                          trailing: IconButton(
                            tooltip: '移除仓库',
                            onPressed: () =>
                                widget.controller.removeRepo(repo.indexUrl),
                            icon: const Icon(
                              CupertinoIcons.trash,
                              size: 19,
                            ),
                          ),
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                    if (repos.isNotEmpty) ...[
                      ArchiveSectionHeader(
                        title: '可用音源 (${catalog.length})',
                      ),
                      const SizedBox(height: 8),
                      if (catalog.isEmpty)
                        ArchivePanel(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            children: [
                              GlassPillButton(
                                label: '立即同步仓库',
                                icon: CupertinoIcons.arrow_2_circlepath,
                                onTap: syncing
                                    ? null
                                    : widget.controller.refreshRepos,
                              ),
                            ],
                          ),
                        )
                      else
                        ...catalog.map((candidate) {
                          final isInstalled =
                              registry.isInstalled(candidate.id);
                          final hasUpdate = registry.hasUpdate(candidate);

                          return ArchivePanel(
                            margin: const EdgeInsets.only(bottom: 10),
                            child: ListTile(
                              contentPadding:
                                  const EdgeInsets.only(left: 10, right: 6),
                              horizontalTitleGap: 10,
                              leading:
                                  _SourceAvatar(iconUrl: candidate.iconUrl),
                              title: Text(
                                candidate.name,
                              ),
                              subtitle: Text(
                                '版本 ${candidate.version}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: !registry.canInstall(candidate)
                                  ? Text(candidate.supported ? '地址变更' : '暂不支持',
                                      style: AppTypography.caption(context))
                                  : !isInstalled
                                      ? GlassPillButton(
                                          label: '安装',
                                          onTap: () => widget.controller
                                              .installSource(candidate),
                                        )
                                      : hasUpdate
                                          ? GlassPillButton(
                                              label: '更新',
                                              accent: true,
                                              onTap: () => widget.controller
                                                  .installSource(candidate),
                                            )
                                          : Text(
                                              '已安装',
                                              style: AppTypography.caption(
                                                  context),
                                            ),
                            ),
                          );
                        }),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SourceAvatar extends StatelessWidget {
  const _SourceAvatar({required this.iconUrl});

  final String iconUrl;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final trimmed = iconUrl.trim();
    final fallback = Container(
      width: 34,
      height: 34,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colorScheme.primary.withValues(alpha: 0.12),
        borderRadius: const BorderRadius.all(
          Radius.circular(ArchiveDesign.panelRadius),
        ),
      ),
      child: Icon(
        CupertinoIcons.square_stack_3d_up,
        size: 18,
        color: colorScheme.primary,
      ),
    );

    if (trimmed.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: const BorderRadius.all(
        Radius.circular(ArchiveDesign.panelRadius),
      ),
      child: Image.network(
        trimmed,
        width: 34,
        height: 34,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}
