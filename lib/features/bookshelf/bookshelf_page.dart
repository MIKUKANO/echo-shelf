import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/archive_wave_shelf.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../book_detail/book_detail_page.dart';
import '../history/history_page.dart';

/// Bookshelf page featuring the 3D archival wave shelf, grid/list views, and local folder import.
class BookshelfPage extends StatefulWidget {
  const BookshelfPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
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
                icon: const Icon(CupertinoIcons.folder_open),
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

  void _cycleViewMode(String current) {
    final next = switch (current) {
      'wave' => 'grid',
      'grid' => 'list',
      _ => 'wave',
    };
    widget.controller.setBookshelfViewMode(next);
  }

  IconData _viewModeIcon(String mode) {
    return switch (mode) {
      'wave' => CupertinoIcons.square_stack_3d_down_right,
      'grid' => CupertinoIcons.square_grid_2x2,
      _ => CupertinoIcons.list_bullet,
    };
  }

  String _viewModeTooltip(String mode) {
    return switch (mode) {
      'wave' => '切换视图（当前：档案波浪）',
      'grid' => '切换视图（当前：封面网格）',
      _ => '切换视图（当前：条目列表）',
    };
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

  String _sourceTagFor(Audiobook book) {
    if (book.sourceId == 'local-audio') return 'LOCAL';
    return book.sourceId;
  }

  String? _progressLabelFor(Audiobook book) {
    final progress = widget.controller.getSavedProgress(book);
    if (progress == null || progress.positionMs <= 0) return null;
    return formatPlaybackDuration(Duration(milliseconds: progress.positionMs));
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
        final viewMode = widget.controller.bookshelfViewMode;
        final gridColumns = widget.controller.gridColumns;

        return CustomScrollView(
          slivers: [
            SliverAppBar(
              floating: true,
              toolbarHeight: 68,
              title: const ArchiveMasthead(
                title: '回声书架',
                code: 'ARCHIVE · BOOKSHELF',
              ),
              actions: [
                GlassIconChip(
                  tooltip: '播放历史记录',
                  icon: CupertinoIcons.clock,
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            HistoryPage(controller: widget.controller),
                      ),
                    );
                  },
                ),
                const SizedBox(width: 8),
                GlassIconChip(
                  tooltip: _viewModeTooltip(viewMode),
                  icon: _viewModeIcon(viewMode),
                  onTap: () => _cycleViewMode(viewMode),
                ),
                const SizedBox(width: 8),
                GlassIconChip(
                  tooltip: '导入本地有声书',
                  icon: CupertinoIcons.add,
                  onTap: _showAddLocalFolderDialog,
                ),
                const SizedBox(width: 14),
              ],
            ),
            if (recent != null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                sliver: SliverToBoxAdapter(
                  child: JellyTapSurface(
                    onTap: () => _openDetail(recent.book),
                    child: ArchivePanel(
                      color: colorScheme.primary.withValues(alpha: 0.08),
                      borderColor: colorScheme.primary.withValues(alpha: 0.24),
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            height: 58,
                            child: BookCoverImage(book: recent.book),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'CONTINUE · ${recent.book.title}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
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
                            CupertinoIcons.chevron_right,
                            size: 18,
                            color: colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            if (books.isEmpty)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 174),
                sliver: SliverToBoxAdapter(
                  child: ArchivePanel(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        const ArchiveShelfEmptyArt(size: 82),
                        const SizedBox(height: 14),
                        Text(
                          '书架还是空的',
                          style: AppTypography.sectionTitle(context),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '可导入本机 MP3 / M4B / FLAC 目录，或在「发现」页面浏览已安装音源加入书架。',
                          textAlign: TextAlign.center,
                          style: AppTypography.mutedBody(context),
                        ),
                        const SizedBox(height: 18),
                        GlassPillButton(
                          label: '导入本地音频库',
                          icon: CupertinoIcons.folder_open,
                          accent: true,
                          onTap: _showAddLocalFolderDialog,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else ...[
              if (viewMode == 'wave') ...[
                SliverPadding(
                  padding: const EdgeInsets.only(top: 2, bottom: 16),
                  sliver: SliverToBoxAdapter(
                    child: ArchiveWaveShelf(
                      books: books,
                      onOpen: _openDetail,
                      sourceLabel: _sourceTagFor,
                      progressLabel: _progressLabelFor,
                      sectionCode: 'COLLECTION',
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                  sliver: SliverToBoxAdapter(
                    child: ArchiveSectionHeader(
                      title: '全部藏书 (${books.length})',
                      code: 'ALL VOLUMES',
                      trailing: GlassSegmentedControl<String>(
                        selected: viewMode,
                        onChanged: widget.controller.setBookshelfViewMode,
                        segments: const [
                          GlassSegment(value: 'wave', label: '波浪'),
                          GlassSegment(value: 'grid', label: '网格'),
                          GlassSegment(value: 'list', label: '列表'),
                        ],
                      ).let((widget) => SizedBox(width: 170, child: widget)),
                    ),
                  ),
                ),
                _buildBookGridSliver(books, gridColumns),
              ] else if (viewMode == 'grid') ...[
                _buildBookGridSliver(books, gridColumns),
              ] else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 174),
                  sliver: SliverList.builder(
                    itemCount: books.length,
                    itemBuilder: (context, index) {
                      final book = books[index];
                      return BookCoverListTile(
                        book: book,
                        onTap: () => _openDetail(book),
                        trailing: Icon(
                          CupertinoIcons.chevron_right,
                          size: 17,
                          color: colorScheme.onSurface.withValues(alpha: 0.45),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ],
        );
      },
    );
  }

  Widget _buildBookGridSliver(List<Audiobook> books, int columns) {
    final aspect = columns == 2 ? 0.62 : (columns == 4 ? 0.52 : 0.56);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 174),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final book = books[index];
            return BookCoverGridTile(
              book: book,
              sourceLabel: _sourceTagFor(book),
              onTap: () => _openDetail(book),
            );
          },
          childCount: books.length,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 16,
          crossAxisSpacing: 14,
          childAspectRatio: aspect,
        ),
      ),
    );
  }
}

extension _WidgetWrapExt on Widget {
  Widget let(Widget Function(Widget widget) transform) => transform(this);
}
