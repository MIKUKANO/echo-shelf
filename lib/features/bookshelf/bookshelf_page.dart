import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/source/audio_source_provider.dart';
import '../discover/discover_page.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/archive_wave_shelf.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../book_detail/book_detail_page.dart';
import '../player/book_play_button.dart';
import '../history/history_page.dart';
import '../downloads/downloads_page.dart';

/// Bookshelf page featuring the 3D archival wave shelf, grid/list views, and local folder import.
class BookshelfPage extends StatefulWidget {
  const BookshelfPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
  Widget _libraryLinks() {
    final links = <Widget>[];
    for (final source in widget.controller.installedSources) {
      final provider = widget.controller.providerFor(source.id);
      if (provider is! AccountLibraryProvider) continue;
      final feeds = provider.accountFeeds;
      if (feeds.isEmpty) continue;
      links.add(Text(source.name, style: AppTypography.caption(context)));
      for (final feed in feeds) {
        links.add(ActionChip(
          avatar: Icon(
              feed.id == 'collection'
                  ? CupertinoIcons.heart
                  : CupertinoIcons.clock,
              size: 16),
          label: Text(feed.title),
          tooltip: source.name,
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                  body: DiscoverPage(
                      controller: widget.controller,
                      library: (sourceId: source.id, feedId: feed.id))))),
        ));
      }
    }
    if (links.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 6),
        child: Row(children: [
          const Icon(CupertinoIcons.person_crop_circle,
              size: 18, semanticLabel: '音源书房'),
          for (final link in links)
            Padding(padding: const EdgeInsets.only(left: 10), child: link)
        ]));
  }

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
              FilledButton.tonalIcon(
                onPressed: () =>
                    Navigator.of(dialogContext).pop('__PICK_SYSTEM__'),
                icon: const Icon(CupertinoIcons.folder_open),
                label: const Text('选择文件夹'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: pathController,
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
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.of(dialogContext).pop(pathController.text.trim()),
              child: const Text('导入'),
            ),
          ],
        );
      },
    );
    pathController.dispose();

    if (action == null || action.isEmpty) return;

    try {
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
            addedCount == 0 ? '未发现新书' : '已导入 $addedCount 本',
          ),
        ),
      );
    } catch (err) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(err is StateError ? err.message : '无法读取所选文件夹')));
      }
    }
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
    if (book.sourceId == 'local-audio') return '本地';
    final source = widget.controller.registry
        .installedManifestFor(book.sourceId)
        ?.name
        .trim();
    if (source == null ||
        source.isEmpty ||
        source.toLowerCase() == book.sourceId.toLowerCase()) {
      return '在线';
    }
    return source;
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
              snap: true,
              toolbarHeight: 56,
              backgroundColor: ArchiveDesign.appBarBackground(context),
              surfaceTintColor: Colors.transparent,
              title: const ArchiveMasthead(
                title: '我的书架',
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
                GlassIconChip(
                  tooltip: _viewModeTooltip(viewMode),
                  icon: _viewModeIcon(viewMode),
                  onTap: () => _cycleViewMode(viewMode),
                ),
                GlassIconChip(
                  tooltip: '导入本地有声书',
                  icon: CupertinoIcons.add,
                  onTap: _showAddLocalFolderDialog,
                ),
                const SizedBox(width: 16),
              ],
            ),
            SliverToBoxAdapter(child: _libraryLinks()),
            if (recent != null)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 10),
                sliver: SliverToBoxAdapter(
                  child: JellyTapSurface(
                    onTap: () => _openDetail(recent.book),
                    child: ArchivePanel(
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
                                  '继续收听 · ${recent.book.title}',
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
            SliverPadding(
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
                sliver: SliverToBoxAdapter(
                    child: ArchiveSectionHeader(
                  title: '全部藏书 (${books.length})',
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    if (viewMode == 'grid')
                      GlassPillButton(
                          label: '$gridColumns 列',
                          icon: CupertinoIcons.square_grid_2x2,
                          onTap: () => widget.controller.setGridColumns(
                              gridColumns == 4 ? 2 : gridColumns + 1)),
                    _offlineButton(),
                  ]),
                ))),
            if (books.isEmpty)
              SliverToBoxAdapter(
                  child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 96),
                      child: Column(children: [
                        const ArchiveShelfEmptyArt(size: 90),
                        const SizedBox(height: 20),
                        GlassPillButton(
                            label: '导入本地音频库',
                            icon: CupertinoIcons.folder_open,
                            onTap: _showAddLocalFolderDialog),
                      ])))
            else ...[
              if (viewMode == 'wave') ...[
                SliverPadding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 0),
                    sliver: SliverToBoxAdapter(
                        child: ArchiveWaveShelf(
                            books: books,
                            onOpen: _openDetail,
                            progressLabel: _progressLabelFor,
                            sourceLabel: _sourceTagFor))),
                ArchiveListLink(inset: 24, count: books.length),
              ],
              if (viewMode == 'grid') ...[
                _buildBookGridSliver(books, gridColumns),
              ] else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 186),
                  sliver: SliverList.builder(
                    itemCount: books.length,
                    itemBuilder: (context, index) {
                      final book = books[index];
                      return BookCoverListTile(
                        book: book,
                        onTap: () => _openDetail(book),
                        trailing: BookPlayButton(
                            controller: widget.controller,
                            book: book,
                            inList: true),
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

  Widget _offlineButton() {
    return GlassIconChip(
        tooltip: '离线缓存管理',
        icon: CupertinoIcons.arrow_down_circle,
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => DownloadsPage(controller: widget.controller))));
  }

  Widget _buildBookGridSliver(List<Audiobook> books, int columns) {
    final media = MediaQuery.of(context);
    final tileWidth = (media.size.width - 48 - (columns - 1) * 14) / columns;
    final textHeight = media.textScaler.scale(12.5) * 2.5 +
        media.textScaler.scale(12) * 1.5 +
        12;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(24, 6, 24, 186),
      sliver: SliverGrid(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final book = books[index];
            return BookCoverGridTile(
              coverAction: BookPlayButton(
                  controller: widget.controller,
                  book: book,
                  compact: tileWidth < 90),
              book: book,
              sourceLabel: tileWidth < media.textScaler.scale(72)
                  ? null
                  : _sourceTagFor(book),
              onTap: () => _openDetail(book),
            );
          },
          childCount: books.length,
        ),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: columns,
          mainAxisSpacing: 16,
          crossAxisSpacing: 14,
          mainAxisExtent: tileWidth / .72 + textHeight,
        ),
      ),
    );
  }
}
