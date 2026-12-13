import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/models/chapter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/book_cover_card.dart';

/// Audiobook detail page displaying metadata, bookshelf toggle, and chapters.
class BookDetailPage extends StatefulWidget {
  const BookDetailPage({
    super.key,
    required this.book,
    required this.controller,
  });

  final Audiobook book;
  final AppController controller;

  @override
  State<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends State<BookDetailPage> {
  late Audiobook _book = widget.book;
  List<AudioChapter> _chapters = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final provider = widget.controller.providerFor(_book.sourceId);
      if (provider == null) {
        throw StateError('未找到对应音源适配器 (${_book.sourceId})');
      }
      final detail = await provider.getDetail(_book.id);
      final chapters = await provider.getChapters(_book.id);
      if (!mounted) return;
      setState(() {
        _book = detail;
        _chapters = chapters;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _loading = false;
      });
    }
  }

  String _formatDuration(int durationMs) {
    if (durationMs <= 0) return '';
    final totalSeconds = durationMs ~/ 1000;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:'
          '${minutes.toString().padLeft(2, '0')}:'
          '${seconds.toString().padLeft(2, '0')}';
    }
    return '${minutes.toString().padLeft(2, '0')}:'
        '${seconds.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final inShelf =
            widget.controller.isInBookshelf(_book.id, _book.sourceId);
        final activeChapter = widget.controller.currentChapter;

        return Scaffold(
          appBar: AppBar(
            title: Text(
              _book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              IconButton(
                tooltip: '刷新章节',
                onPressed: _loadData,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: _loadData,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 108,
                              height: 150,
                              child: BookCoverImage(book: _book),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _book.title,
                                    style: AppTypography.sectionTitle(context),
                                  ),
                                  if (_book.author.isNotEmpty) ...[
                                    const SizedBox(height: 6),
                                    Text(
                                      '作者 / 主播：${_book.author}',
                                      style: AppTypography.mutedBody(context),
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      Chip(
                                        label: Text(_book.sourceId),
                                        visualDensity: VisualDensity.compact,
                                      ),
                                      ..._book.tags.take(3).map(
                                            (t) => Chip(
                                              label: Text(t),
                                              visualDensity:
                                                  VisualDensity.compact,
                                            ),
                                          ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.tonalIcon(
                                    onPressed: () async {
                                      final added = await widget.controller
                                          .toggleBookshelf(_book);
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            added ? '已加入书架' : '已从书架移除',
                                          ),
                                        ),
                                      );
                                    },
                                    icon: Icon(
                                      inShelf
                                          ? Icons.bookmark_added_rounded
                                          : Icons.bookmark_add_outlined,
                                    ),
                                    label: Text(inShelf ? '已在书架' : '加入书架'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        if (_book.description.isNotEmpty) ...[
                          const SizedBox(height: 18),
                          Text('内容简介', style: AppTypography.sectionTitle(context)),
                          const SizedBox(height: 6),
                          Text(
                            _book.description,
                            style: AppTypography.mutedBody(context),
                          ),
                        ],
                        const SizedBox(height: 20),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '章节目录 (${_chapters.length})',
                              style: AppTypography.sectionTitle(context),
                            ),
                            if (_chapters.isNotEmpty)
                              TextButton.icon(
                                onPressed: () {
                                  widget.controller
                                      .selectChapter(_book, _chapters.first);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        '已选中「${_chapters.first.title}」（Step 3 将接入后台音频播放）',
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.play_arrow_rounded),
                                label: const Text('从首章试听'),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                if (_loading)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_error != null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '章节加载失败\n$_error',
                              textAlign: TextAlign.center,
                              style: AppTypography.mutedBody(context),
                            ),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: _loadData,
                              child: const Text('重试'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  )
                else if (_chapters.isEmpty)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text(
                        '暂无可用音频章节',
                        style: AppTypography.mutedBody(context),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 36),
                    sliver: SliverList.separated(
                      itemCount: _chapters.length,
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        color: colorScheme.onSurface.withValues(alpha: 0.06),
                      ),
                      itemBuilder: (context, index) {
                        final chapter = _chapters[index];
                        final isSelected = activeChapter?.id == chapter.id &&
                            activeChapter?.bookId == chapter.bookId;
                        final durationLabel = _formatDuration(chapter.durationMs);

                        return ListTile(
                          contentPadding:
                              const EdgeInsets.symmetric(horizontal: 6),
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: isSelected
                                ? colorScheme.primary
                                : colorScheme.primary.withValues(alpha: 0.1),
                            child: Text(
                              '${index + 1}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: isSelected
                                    ? colorScheme.onPrimary
                                    : colorScheme.primary,
                              ),
                            ),
                          ),
                          title: Text(
                            chapter.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: isSelected
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: isSelected ? colorScheme.primary : null,
                            ),
                          ),
                          trailing: durationLabel.isNotEmpty
                              ? Text(
                                  durationLabel,
                                  style: AppTypography.caption(context),
                                )
                              : null,
                          onTap: () {
                            widget.controller.selectChapter(_book, chapter);
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  '已选中「${chapter.title}」（Step 3 将接入后台音频播放）',
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
