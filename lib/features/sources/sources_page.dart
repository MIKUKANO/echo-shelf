import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/source_manifest.dart';
import '../../core/source/audio_source_provider.dart';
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

  Widget _heading(String number, String label, int count) => Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 6),
      child: ArchiveIndexLine(number, '$label  ·  $count'));

  String _features(SourceManifest source) {
    final api = widget.controller.providerFor(source.id);
    return [
      if (source.type == 'rss') '订阅节目',
      if (api is DiscoveryProvider) ...[
        if (api.hasSearch) '搜索',
        if (api.categories.isNotEmpty) '分类',
        if (api.rankings.isNotEmpty) '榜单',
      ],
      if (api is AccountLibraryProvider)
        ...api.accountFeeds.map((feed) => feed.title),
      if (source.playback?.supportsDownload == true) '离线缓存',
      if (source.supportsProgressSync) '进度同步'
    ].join(' · ');
  }

  Widget _installed(SourceManifest source, SourceManifest? candidate) {
    final registry = widget.controller.registry;
    final configured = widget.controller.isSourceConfigured(source);
    final canConfigure = source.auth.requiresCredentials ||
        source.auth.fields.isNotEmpty ||
        (source.playback?.qualities.isNotEmpty ?? false);
    final features = _features(source);
    final update = candidate != null && registry.hasUpdate(candidate);
    final status = !source.supported
        ? '请刷新仓库并更新音源'
        : candidate != null && !registry.canInstall(candidate)
            ? '仓库中的音源地址或类型已变更'
            : [
                '版本 ${source.version}',
                if (canConfigure && !configured) '未登录',
                if (update) '可更新至 ${candidate.version}'
              ].join(' · ');
    return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            _SourceAvatar(iconUrl: source.iconUrl),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(source.name,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 3),
                  Text(status, style: AppTypography.caption(context)),
                ])),
            if (canConfigure)
              GlassPillButton(
                  label: configured ? '配置' : '登录',
                  onTap: () => showSourceConfigSheet(
                      context, widget.controller, source)),
            IconButton(
                tooltip: '卸载音源',
                onPressed: () => _uninstall(source.id, source.name),
                icon: const Icon(CupertinoIcons.trash, size: 18))
          ]),
          if (features.isNotEmpty || update)
            Padding(
                padding: const EdgeInsets.only(left: 46, top: 7),
                child: Row(children: [
                  Expanded(
                      child: Text(features,
                          style: AppTypography.mutedBody(context))),
                  if (update)
                    GlassPillButton(
                        label: '更新',
                        accent: true,
                        onTap: () => widget.controller.installSource(candidate))
                ]))
        ]));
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
        final candidates = {for (final source in catalog) source.id: source};
        final available = catalog
            .where((source) => !registry.isInstalled(source.id))
            .toList();
        final syncing = widget.controller.isSyncingRepos;
        final syncError = widget.controller.syncError;

        return RefreshIndicator(
          onRefresh: widget.controller.refreshRepos,
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                floating: true,
                snap: true,
                backgroundColor: ArchiveDesign.appBarBackground(context),
                surfaceTintColor: Colors.transparent,
                centerTitle: false,
                toolbarHeight: 62,
                title: const ArchiveMasthead(
                    title: '音源管理', brand: true, code: '订阅与安装'),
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
                padding: const EdgeInsets.fromLTRB(24, 6, 24, 186),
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
                    _heading('01', '已安装', installed.length),
                    if (installed.isEmpty)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Text(
                              repos.isEmpty ? '还没有安装音源' : '从下方可用音源中选择安装',
                              style: AppTypography.mutedBody(context))),
                    for (final (i, source) in installed.indexed) ...[
                      if (i > 0) const ArchiveRule(indent: 46),
                      _installed(source, candidates[source.id])
                    ],
                    _heading('02', '订阅仓库', repos.length),
                    if (repos.isEmpty)
                      Padding(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('添加你信任的仓库地址，再选择要安装的音源。',
                                    style: AppTypography.mutedBody(context)),
                                const SizedBox(height: 14),
                                GlassPillButton(
                                    label: '添加仓库',
                                    icon: CupertinoIcons.plus,
                                    onTap: _showAddRepoDialog)
                              ])),
                    ...repos.map((repo) {
                      final count = indexes[repo.indexUrl]?.sources.length;
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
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
                    if (repos.isNotEmpty) ...[
                      _heading('03', '可用音源', available.length),
                      if (catalog.isEmpty && !syncing)
                        Align(
                            alignment: Alignment.centerLeft,
                            child: GlassPillButton(
                                label: '立即同步仓库',
                                icon: CupertinoIcons.arrow_2_circlepath,
                                onTap: widget.controller.refreshRepos))
                      else if (available.isEmpty)
                        Padding(
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            child: Text(syncing ? '正在同步仓库' : '仓库中的音源均已安装',
                                style: AppTypography.mutedBody(context))),
                      for (final candidate in available)
                        ListTile(
                            contentPadding: EdgeInsets.zero,
                            horizontalTitleGap: 12,
                            leading: _SourceAvatar(iconUrl: candidate.iconUrl),
                            title: Text(candidate.name),
                            subtitle: Text('版本 ${candidate.version}',
                                style: AppTypography.caption(context)),
                            trailing: !registry.canInstall(candidate)
                                ? Text(candidate.supported ? '地址变更' : '暂不支持',
                                    style: AppTypography.caption(context))
                                : GlassPillButton(
                                    label: '安装',
                                    onTap: () => widget.controller
                                        .installSource(candidate)))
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
