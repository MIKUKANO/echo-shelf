import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/book_cover_card.dart';
import '../book_detail/book_detail_page.dart';
import '../history/history_page.dart';

/// Bookshelf page displaying persisted user books, recent resume card, and native folder import.
class BookshelfPage extends StatefulWidget {
  const BookshelfPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
  bool _isGrid = true;

  Future<void> _showAddLocalFolderDialog() async {
    final pathController = TextEditingController();
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('导入本地有声书目录'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                '可直接通过系统目录选择器挑选文件夹，或手动填写设备路径（支持 MP3 / M4A / M4B / FLAC）：',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () =>
                    Navigator.of(dialogContext).pop('__PICK_SYSTEM__'),
                icon: const Icon(Icons.folder_open_rounded),
                label: const Text('选择系统文件夹（推荐）'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pathController,
                decoration: const InputDecoration(
                  labelText: '或手动输入目录路径',
                  hintText: '/storage/emulated/0/Audiobooks',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(pathController.text.trim()),
              child: const Text('导入并扫描'),
            ),
          ],
        );
      },
    );
    pathController.dispose();

    if (action == null || action.isEmpty) return;

    int? addedCount;
    if (action == '__PICK_SYSTEM__') {
      addedCount = await widget.controller.pickAndImportLocalFolder();
      if (addedCount == null) return;
    } else {
      addedCount = await widget.controller.importLocalFolderPath(action);
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          addedCount == 0
              ? '目录已导入（若未新增书籍可检查目录权限或是否已在书架）'
              : '已导入并新增 $addedCount 本本地有声书到书架',
        ),
      ),
    );
  }

  void _openDetail(Audiobook book) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookDetailPage(
          book: book,
          controller: widget.controller,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final books = widget.controller.bookshelf;
        final history = widget.controller.history;
        final recent = history.isNotEmpty ? history.first : null;

        return CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              title: Text('回声书架', style: AppTypography.pageTitle(context)),
              actions: [
                IconButton(
                  tooltip: '播放历史记录',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            HistoryPage(controller: widget.controller),
                      ),
                    );
                  },
                  icon: const Icon(Icons.history_rounded),
                ),
                IconButton(
                  tooltip: _isGrid ? '切换列表视图' : '切换网格视图',
                  onPressed: () => setState(() => _isGrid = !_isGrid),
                  icon: Icon(
                    _isGrid
                        ? Icons.view_list_rounded
                        : Icons.grid_view_rounded,
                  ),
                ),
                IconButton(
                  tooltip: '导入本地有声书',
                  onPressed: _showAddLocalFolderDialog,
                  icon: const Icon(Icons.add_rounded),
                ),
                const SizedBox(width: 4),
              ],
            ),
            if (recent != null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Card(
                    elevation: 0,
                    color: colorScheme.primary.withValues(alpha: 0.08),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          const BorderRadius.all(Radius.circular(18)),
                      side: BorderSide(
                        color: colorScheme.primary.withValues(alpha: 0.16),
                      ),
                    ),
                    child: InkWell(
                      borderRadius:
                          const BorderRadius.all(Radius.circular(18)),
                      onTap: () => _openDetail(recent.book),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 44,
                              height: 58,
                              child: BookCoverImage(
                                book: recent.book,
                                borderRadius:
                                    const BorderRadius.all(Radius.circular(8)),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '继续收听 · ${recent.book.title}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '第${recent.chapterIndex + 1}章 · '
                                    '${recent.chapterTitle} '
                                    '(${formatPlaybackDuration(Duration(milliseconds: recent.positionMs))})',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.caption(context),
                                  ),
                                ],
                              ),
                            ),
                            Icon(
                              Icons.chevron_right_rounded,
                              color: colorScheme.primary,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (books.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 170),
                sliver: SliverToBoxAdapter(
                  child: Card(
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          const BorderRadius.all(Radius.circular(20)),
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
                              color:
                                  colorScheme.primary.withValues(alpha: 0.12),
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
                            '可导入本机 MP3 / M4B / FLAC 目录，或在「发现」页面浏览 LibriVox、RSS 播客后加入书架。',
                            textAlign: TextAlign.center,
                            style: AppTypography.mutedBody(context),
                          ),
                          const SizedBox(height: 18),
                          FilledButton.icon(
                            onPressed: _showAddLocalFolderDialog,
                            icon: const Icon(Icons.folder_open_rounded),
                            label: const Text('导入本地音频库'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              )
            else if (_isGrid)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 170),
                sliver: SliverGrid(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      final book = books[index];
                      return BookCoverGridTile(
                        book: book,
                        onTap: () => _openDetail(book),
                      );
                    },
                    childCount: books.length,
                  ),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 16,
                    crossAxisSpacing: 14,
                    childAspectRatio: 0.56,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 170),
                sliver: SliverList.builder(
                  itemCount: books.length,
                  itemBuilder: (context, index) {
                    final book = books[index];
                    return BookCoverListTile(
                      book: book,
                      onTap: () => _openDetail(book),
                    );
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}
