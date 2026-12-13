import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/book_cover_card.dart';
import '../book_detail/book_detail_page.dart';

/// Bookshelf page displaying persisted user books with grid/list switching and local folder import.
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
    final folderPath = await showDialog<String>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('导入本地有声书目录'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '输入包含 MP3 / M4A / M4B / FLAC 文件的目录路径（或包含多本书子目录的总目录）：',
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pathController,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '目录路径',
                  hintText: '/storage/emulated/0/Audiobooks',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(context).pop(pathController.text.trim()),
              child: const Text('导入并扫描'),
            ),
          ],
        );
      },
    );
    pathController.dispose();

    if (folderPath == null || folderPath.isEmpty) return;

    await widget.controller.addLocalFolder(folderPath);
    final localProvider = widget.controller.providerFor('local-audio');
    if (localProvider == null) return;

    final scanned = await localProvider.browseLatest();
    var addedCount = 0;
    for (final book in scanned) {
      if (!widget.controller.isInBookshelf(book.id, book.sourceId)) {
        await widget.controller.toggleBookshelf(book);
        addedCount++;
      }
    }

    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          scanned.isEmpty
              ? '目录已记录，未扫描到音频文件（可检查路径与读取权限）'
              : '扫描到 ${scanned.length} 本本地有声书，新增 $addedCount 本到书架',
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
            if (books.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 170),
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
