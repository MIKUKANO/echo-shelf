import 'package:flutter/material.dart';

import '../../core/source/source_registry.dart';
import '../../core/theme/app_typography.dart';

/// Mihon-style subscribed source repository and extension management page.
class SourcesPage extends StatefulWidget {
  const SourcesPage({super.key, required this.registry});

  final SourceRegistry registry;

  @override
  State<SourcesPage> createState() => _SourcesPageState();
}

class _SourcesPageState extends State<SourcesPage> {
  Future<void> _showAddRepoDialog() async {
    final controller = TextEditingController();
    final addedUrl = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('添加源仓库订阅'),
          content: TextField(
            controller: controller,
            decoration: const InputDecoration(
              labelText: '仓库索引地址 (index.min.json)',
              hintText: 'https://raw.githubusercontent.com/.../index.min.json',
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(controller.text.trim()),
              child: const Text('添加'),
            ),
          ],
        );
      },
    );
    controller.dispose();

    if (addedUrl != null && addedUrl.isNotEmpty) {
      setState(() {
        widget.registry.addRepo(
          SubscribedRepo(name: '自定义订阅仓库', indexUrl: addedUrl),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final repos = widget.registry.repos;
    final sources = widget.registry.availableSources;

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: Text('音源订阅', style: AppTypography.pageTitle(context)),
          actions: [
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
              Text('已订阅源仓库', style: AppTypography.sectionTitle(context)),
              const SizedBox(height: 8),
              ...repos.map(
                (repo) => Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(16)),
                    side: BorderSide(
                      color: colorScheme.onSurface.withValues(alpha: 0.08),
                    ),
                  ),
                  child: ListTile(
                    leading: Icon(
                      Icons.inventory_2_outlined,
                      color: colorScheme.primary,
                    ),
                    title: Text(repo.name),
                    subtitle: Text(
                      repo.indexUrl,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption(context),
                    ),
                    trailing: const Icon(Icons.check_circle_outline_rounded),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text('仓库内置目录', style: AppTypography.sectionTitle(context)),
              const SizedBox(height: 8),
              ...sources.map(
                (source) => Card(
                  elevation: 0,
                  margin: const EdgeInsets.only(bottom: 10),
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(16)),
                    side: BorderSide(
                      color: colorScheme.onSurface.withValues(alpha: 0.08),
                    ),
                  ),
                  child: ListTile(
                    title: Text('${source.name} (${source.lang.toUpperCase()})'),
                    subtitle: Text(
                      'v${source.version} · ${source.description}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Text(
                      source.auth.requiresCredentials ? '需配置账号' : '免登录',
                      style: AppTypography.caption(context),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
