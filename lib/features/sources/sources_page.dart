import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/source/source_registry.dart';
import '../../core/theme/app_typography.dart';
import 'source_config_sheet.dart';

/// Subscribed source repository and per-source configuration management page.
class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  Future<void> _showAddRepoDialog() async {
    final textController = TextEditingController();
    final addedUrl = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('添加源仓库订阅'),
          content: TextField(
            controller: textController,
            decoration: const InputDecoration(
              labelText: '仓库索引地址 (index.min.json)',
              hintText: 'https://raw.githubusercontent.com/.../index.min.json',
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
              onPressed: () =>
                  Navigator.of(context).pop(textController.text.trim()),
              child: const Text('添加并同步'),
            ),
          ],
        );
      },
    );
    textController.dispose();

    if (addedUrl != null && addedUrl.isNotEmpty) {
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
        final repos = widget.controller.registry.repos;
        final indexes = widget.controller.registry.repoIndexes;
        final sources = widget.controller.registry.availableSources;
        final syncing = widget.controller.isSyncingRepos;
        final syncError = widget.controller.syncError;

        return RefreshIndicator(
          onRefresh: widget.controller.refreshRepos,
          child: CustomScrollView(
            slivers: [
              SliverAppBar(
                floating: true,
                title: Text('音源订阅', style: AppTypography.pageTitle(context)),
                actions: [
                  if (syncing)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 14),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else
                    IconButton(
                      tooltip: '刷新所有源仓库',
                      onPressed: widget.controller.refreshRepos,
                      icon: const Icon(Icons.sync_rounded),
                    ),
                  IconButton(
                    tooltip: '添加仓库地址',
                    onPressed: _showAddRepoDialog,
                    icon: const Icon(Icons.add_link_rounded),
                  ),
                  const SizedBox(width: 4),
                ],
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 170),
                sliver: SliverList.list(
                  children: [
                    if (syncError != null) ...[
                      Card(
                        color: colorScheme.errorContainer,
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 12),
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Text(
                            '仓库同步遇到问题：$syncError',
                            style: TextStyle(
                              color: colorScheme.onErrorContainer,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                    Text('已订阅源仓库', style: AppTypography.sectionTitle(context)),
                    const SizedBox(height: 8),
                    ...repos.map((repo) {
                      final count = indexes[repo.indexUrl]?.sources.length;
                      final isDefault =
                          repo.indexUrl == SourceRegistry.defaultOfficialRepoUrl;
                      return Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              const BorderRadius.all(Radius.circular(16)),
                          side: BorderSide(
                            color:
                                colorScheme.onSurface.withValues(alpha: 0.08),
                          ),
                        ),
                        child: ListTile(
                          leading: Icon(
                            Icons.inventory_2_outlined,
                            color: colorScheme.primary,
                          ),
                          title: Text(repo.name),
                          subtitle: Text(
                            '${count != null ? '$count 个音源 · ' : ''}'
                            '同步：${_formatSyncTime(repo.lastSyncedAt)}\n'
                            '${repo.indexUrl}',
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption(context),
                          ),
                          isThreeLine: true,
                          trailing: isDefault
                              ? const Icon(Icons.verified_outlined)
                              : IconButton(
                                  tooltip: '移除仓库',
                                  onPressed: () => widget.controller
                                      .removeRepo(repo.indexUrl),
                                  icon: const Icon(Icons.delete_outline_rounded),
                                ),
                        ),
                      );
                    }),
                    const SizedBox(height: 16),
                    Text(
                      '可用音源 (${sources.length})',
                      style: AppTypography.sectionTitle(context),
                    ),
                    const SizedBox(height: 8),
                    ...sources.map((source) {
                      final hasFields = source.auth.fields.isNotEmpty;
                      final configured =
                          widget.controller.isSourceConfigured(source);

                      return Card(
                        elevation: 0,
                        margin: const EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              const BorderRadius.all(Radius.circular(16)),
                          side: BorderSide(
                            color:
                                colorScheme.onSurface.withValues(alpha: 0.08),
                          ),
                        ),
                        child: ListTile(
                          title: Text(
                            '${source.name} (${source.lang.toUpperCase()})',
                          ),
                          subtitle: Text(
                            'v${source.version} · ${source.description}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: hasFields
                              ? FilledButton.tonal(
                                  onPressed: () => showSourceConfigSheet(
                                    context,
                                    widget.controller,
                                    source,
                                  ),
                                  child: Text(configured ? '已配置' : '配置'),
                                )
                              : Text(
                                  source.auth.requiresCredentials
                                      ? '需鉴权'
                                      : '开箱即用',
                                  style: AppTypography.caption(context),
                                ),
                        ),
                      );
                    }),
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
