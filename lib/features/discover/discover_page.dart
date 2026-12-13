import 'package:flutter/material.dart';

import '../../core/source/source_registry.dart';
import '../../core/theme/app_typography.dart';

/// Discover page browsing enabled local and subscribed sources.
class DiscoverPage extends StatelessWidget {
  const DiscoverPage({super.key, required this.registry});

  final SourceRegistry registry;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final sources = registry.availableSources;

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: Text('发现', style: AppTypography.pageTitle(context)),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 170),
          sliver: SliverList.list(
            children: [
              TextField(
                readOnly: true,
                onTap: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('聚合搜索将在 Step 2 接入网络适配器后启用。'),
                    ),
                  );
                },
                decoration: InputDecoration(
                  hintText: '搜索跨源有声书、主播或 RSS 播客…',
                  prefixIcon: const Icon(Icons.search_rounded),
                  filled: true,
                  fillColor: colorScheme.onSurface.withValues(alpha: 0.05),
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(16)),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              Text('已就绪音源模块', style: AppTypography.sectionTitle(context)),
              const SizedBox(height: 10),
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
                    leading: CircleAvatar(
                      backgroundColor:
                          colorScheme.primary.withValues(alpha: 0.12),
                      child: Icon(
                        source.type == 'rss'
                            ? Icons.rss_feed_rounded
                            : Icons.public_rounded,
                        color: colorScheme.primary,
                      ),
                    ),
                    title: Text(source.name),
                    subtitle: Text(
                      source.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: Chip(
                      label: Text(source.type.toUpperCase()),
                      visualDensity: VisualDensity.compact,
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
