import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';

/// Bookshelf page inspired by Wenku8_Flutter's clean editorial grid/list layout.
class BookshelfPage extends StatefulWidget {
  const BookshelfPage({super.key});

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
  bool _isGrid = true;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return CustomScrollView(
      slivers: [
        SliverAppBar(
          floating: true,
          title: Text('回声书架', style: AppTypography.pageTitle(context)),
          actions: [
            IconButton(
              tooltip: _isGrid ? '切换列表视图' : '切换网格视图',
              onPressed: () => setState(() => _isGrid = !_isGrid),
              icon: Icon(
                _isGrid ? Icons.view_list_rounded : Icons.grid_view_rounded,
              ),
            ),
            IconButton(
              tooltip: '导入本地有声书',
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Step 2 将接入本地文件夹扫描（MP3 / M4B / FLAC）。'),
                  ),
                );
              },
              icon: const Icon(Icons.add_rounded),
            ),
            const SizedBox(width: 4),
          ],
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 170),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Card(
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: const BorderRadius.all(Radius.circular(20)),
                    side: BorderSide(
                      color: colorScheme.onSurface.withValues(alpha: 0.08),
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: colorScheme.primary.withValues(alpha: 0.12),
                            borderRadius:
                                const BorderRadius.all(Radius.circular(18)),
                          ),
                          child: Icon(
                            Icons.headphones_rounded,
                            size: 30,
                            color: colorScheme.primary,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '书架还是空的',
                          style: AppTypography.sectionTitle(context),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '支持本地 MP3 / M4B / FLAC 有声书目录，也可在「音源」中订阅独立仓库获取公开有声书与播客。',
                          textAlign: TextAlign.center,
                          style: AppTypography.mutedBody(context),
                        ),
                        const SizedBox(height: 18),
                        Wrap(
                          spacing: 10,
                          runSpacing: 10,
                          alignment: WrapAlignment.center,
                          children: [
                            FilledButton.icon(
                              onPressed: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('本地音频导入入口将在 Step 2 实现。'),
                                  ),
                                );
                              },
                              icon: const Icon(Icons.folder_open_rounded),
                              label: const Text('导入本地音频库'),
                            ),
                            OutlinedButton.icon(
                              onPressed: null,
                              icon: Icon(
                                _isGrid
                                    ? Icons.grid_view_rounded
                                    : Icons.view_list_rounded,
                              ),
                              label: Text(_isGrid ? '当前：网格模式' : '当前：列表模式'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
