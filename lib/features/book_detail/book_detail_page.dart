import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/models/audiobook.dart';
import '../../core/models/chapter.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../player/full_player_page.dart';
import '../downloads/downloads_page.dart';

/// Audiobook detail page with ArchivePanel metadata, chapter order toggle, and offline caching.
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
  late Audiobook _book = widget.controller.bookAssets.describe(widget.book);
  List<AudioChapter> _chapters = const [];
  bool _loading = true;
  bool _cachedOnly = false;
  bool _preferOffline = false;
  int _loadId = 0;
  bool _descending = false;
  String? _error;
  String? _syncNotice;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _showFullCatalog() {
    _preferOffline = false;
    return _loadData();
  }

  Future<void> _loadData() async {
    final request = ++_loadId;
    final cached = widget.controller.offlineChapters(_book);
    setState(() {
      _cachedOnly = cached.isNotEmpty;
      _chapters = cached;
      _loading = !_cachedOnly;
      _error = null;
      _preferOffline = _preferOffline && _cachedOnly;
      _syncNotice =
          _cachedOnly && !_preferOffline ? '可直接播放已缓存章节，正在加载完整目录' : null;
    });

    if (_preferOffline) return;
    if (widget.controller.downloads.offline && cached.isNotEmpty) {
      setState(() => _syncNotice = '当前离线，联网后可查看完整目录');
      return;
    }
    try {
      final provider = widget.controller.providerFor(_book.sourceId);
      if (provider == null) {
        throw StateError('请先在「音源」中安装这本书的音源');
      }
      // A catalog can expose chapters without a separate metadata endpoint.
      final detail = provider.manifest.rules != null &&
              (provider.manifest.rules?.detail?.path.isEmpty ?? true)
          ? _book
          : await provider.getDetail(_book.id);
      if (!mounted || request != _loadId) return;
      widget.controller.rememberDetail(detail);
      _book = widget.controller.bookAssets.describe(detail);
      final chapters = await provider.getChapters(_book.id);
      if (!mounted || request != _loadId) return;
      if (chapters.isEmpty && cached.isNotEmpty) throw StateError('在线目录为空');
      setState(() {
        _cachedOnly = false;
        _syncNotice = null;
        _book = widget.controller.bookAssets.describe(detail);
        _chapters = chapters;
        _loading = false;
      });
      final notice =
          await widget.controller.pullListeningProgress(detail, chapters);
      if (mounted && identical(chapters, _chapters) && notice != null) {
        setState(() => _syncNotice = notice);
      }
    } catch (err) {
      if (!mounted || request != _loadId) return;
      setState(() {
        if (_cachedOnly) {
          _syncNotice = '当前仅显示已缓存章节，联网后可刷新完整目录';
        } else {
          _error = err is StateError ? err.message : '请检查网络或音源登录状态';
        }
        _loading = false;
      });
    }
  }

  Future<void> _startPlayback({int? startIndex}) async {
    final controller = widget.controller;
    final player = controller.player;
    if (_chapters.isEmpty || ModalRoute.of(context)?.isCurrent == false) return;
    if (_cachedOnly && startIndex == null) {
      final saved = controller.getSavedProgress(_book);
      if (saved != null && !_chapters.any((c) => c.id == saved.chapterId)) {
        await _manageDownloads();
        return;
      }
    }
    final sameChapter = player.currentBook?.id == _book.id &&
        player.currentBook?.sourceId == _book.sourceId &&
        player.errorMessage == null &&
        player.offlineOnly == _cachedOnly &&
        (startIndex == null ||
            player.currentChapter?.id == _chapters[startIndex].id);
    try {
      final playback = sameChapter
          ? (player.isPlaying || player.isBuffering || player.interrupted
              ? Future<void>.value()
              : player.togglePlayPause())
          : _cachedOnly
              ? controller.startOffline(_book,
                  chapterId:
                      startIndex == null ? null : _chapters[startIndex].id)
              : controller.playBook(_book, _chapters, startIndex: startIndex);
      FullPlayerPage.open(context, controller);
      await playback;
    } on StateError catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('无法保存播放记录，请检查可用空间')));
      }
    }
  }

  Future<void> _manageDownloads() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => DownloadsPage(
            controller: widget.controller,
            expandedBookKey:
                DownloadManager.bookKeyFor(_book.sourceId, _book.id))));
    if (mounted && _cachedOnly) {
      await _loadData();
    }
  }

  Future<void> _onChapterDownloadTap(
    String bookKey,
    AudioChapter chapter,
  ) async {
    final downloads = widget.controller.downloads;
    if (downloads.isCached(bookKey, chapter.id)) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          return AlertDialog(
            title: const Text('删除离线缓存'),
            content: Text('确定删除「${chapter.title}」的本地缓存文件吗？'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('保留'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(true),
                child: const Text('删除'),
              ),
            ],
          );
        },
      );
      if (confirmed == true) {
        try {
          await downloads.deleteChapterCache(bookKey, chapter.id);
        } catch (_) {
          if (mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(const SnackBar(content: Text('删除失败，请检查目录权限')));
          }
        }
      }
      return;
    }

    await downloads.enqueueChapter(_book, chapter);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已加入离线缓存队列：${chapter.title}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final bookKey = DownloadManager.bookKeyFor(_book.sourceId, _book.id);
    final isLocalSource = _book.sourceId == 'local-audio';

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final inShelf =
            widget.controller.isInBookshelf(_book.id, _book.sourceId);
        final activeBook = widget.controller.player.currentBook;
        final activeChapter = widget.controller.player.currentChapter;
        final savedProgress = widget.controller.getSavedProgress(_book);
        final downloads = widget.controller.downloads;

        final savedIndex = savedProgress == null
            ? -1
            : _chapters.indexWhere((c) => c.id == savedProgress.chapterId);
        final resumeMissing =
            _cachedOnly && savedProgress != null && savedIndex < 0;
        final primaryPlayLabel = resumeMissing
            ? '上次收听章节未缓存 · 选择章节'
            : savedIndex >= 0 && savedProgress != null
                ? '继续播放 · 第${_chapters[savedIndex].index + 1}章 '
                    '${formatPlaybackDuration(Duration(milliseconds: savedProgress.positionMs))}'
                : _cachedOnly
                    ? '播放离线章节'
                    : '从首章播放';

        return Scaffold(
          appBar: AppBar(
            title: Text(
              _book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            actions: [
              if (!isLocalSource)
                GlassIconChip(
                  tooltip: '离线缓存管理',
                  icon: CupertinoIcons.arrow_down_circle,
                  onTap: _manageDownloads,
                ),
              GlassIconChip(
                tooltip: '刷新章节',
                icon: CupertinoIcons.arrow_clockwise,
                onTap: _showFullCatalog,
              ),
              const SizedBox(width: 14),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: _showFullCatalog,
            child: CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ArchivePanel(
                          padding: const EdgeInsets.all(14),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 102,
                                height: 142,
                                child: BookCoverImage(
                                    book: _book, allowNetwork: !_cachedOnly),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (isLocalSource) const Text('本地音频'),
                                    Text(
                                      _book.title,
                                      style:
                                          AppTypography.sectionTitle(context),
                                    ),
                                    if (_book.author.isNotEmpty) ...[
                                      const SizedBox(height: 5),
                                      Text(
                                        '作者：${_book.author}',
                                        style: AppTypography.mutedBody(context)
                                            .copyWith(fontSize: 13),
                                      ),
                                    ],
                                    if (_book.narrator.isNotEmpty) ...[
                                      const SizedBox(height: 2),
                                      Text(
                                        '播讲：${_book.narrator}',
                                        style: AppTypography.mutedBody(context)
                                            .copyWith(fontSize: 13),
                                      ),
                                    ],
                                    if (_book.tags.isNotEmpty) ...[
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: _book.tags
                                            .take(3)
                                            .map(
                                              (t) => BookSourceBadge(label: t),
                                            )
                                            .toList(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (_syncNotice != null)
                          Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(_syncNotice!,
                                  style: AppTypography.caption(context))),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (_chapters.isNotEmpty)
                              GlassPillButton(
                                label: primaryPlayLabel,
                                icon: CupertinoIcons.play_fill,
                                accent: true,
                                onTap: () => _startPlayback(),
                              ),
                            GlassPillButton(
                              label: inShelf ? '已在书架' : '加入书架',
                              icon: inShelf
                                  ? CupertinoIcons.bookmark_fill
                                  : CupertinoIcons.bookmark,
                              selected: inShelf,
                              onTap: () async {
                                final added = await widget.controller
                                    .toggleBookshelf(_book);
                                if (!context.mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(added ? '已加入书架' : '已从书架移除'),
                                  ),
                                );
                              },
                            ),
                            if (!isLocalSource &&
                                !_cachedOnly &&
                                _chapters.isNotEmpty)
                              GlassPillButton(
                                label: '全部缓存',
                                icon: CupertinoIcons.arrow_down_circle,
                                onTap: () async {
                                  await downloads.enqueueAll(_book, _chapters);
                                  if (!context.mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text('已将全部未缓存章节加入下载队列'),
                                    ),
                                  );
                                },
                              ),
                          ],
                        ),
                        if (_book.description.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Text('内容简介',
                              style: AppTypography.sectionTitle(context)),
                          const SizedBox(height: 6),
                          Text(
                            _book.description,
                            style: AppTypography.mutedBody(context),
                          ),
                        ],
                        const SizedBox(height: 18),
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              _cachedOnly
                                  ? '已缓存目录 (${_chapters.length})'
                                  : '章节目录 (${_chapters.length})',
                              style: AppTypography.sectionTitle(context),
                            ),
                            if (!isLocalSource)
                              ListenableBuilder(
                                  listenable: downloads,
                                  builder: (context, _) {
                                    if (!_cachedOnly &&
                                        !downloads.allRecords
                                            .any((r) => r.bookKey == bookKey)) {
                                      return const SizedBox.shrink();
                                    }
                                    return TextButton(
                                        onPressed: _cachedOnly
                                            ? _showFullCatalog
                                            : () {
                                                if (widget.controller
                                                    .offlineChapters(_book)
                                                    .isEmpty) {
                                                  ScaffoldMessenger.of(context)
                                                      .showSnackBar(const SnackBar(
                                                          content: Text(
                                                              '没有可用缓存，请重新下载')));
                                                  return;
                                                }
                                                _preferOffline = true;
                                                _loadData();
                                              },
                                        child: Text(
                                            _cachedOnly ? '完整目录' : '仅看缓存'));
                                  }),
                            if (_chapters.length > 1)
                              TextButton.icon(
                                onPressed: () =>
                                    setState(() => _descending = !_descending),
                                icon: Icon(
                                  _descending
                                      ? Icons.arrow_upward_rounded
                                      : Icons.arrow_downward_rounded,
                                  size: 16,
                                ),
                                label: Text(_descending ? '倒序' : '正序'),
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
                      separatorBuilder: (_, __) => const ArchiveRule(),
                      itemBuilder: (context, displayIndex) {
                        final rawIndex = _descending
                            ? _chapters.length - 1 - displayIndex
                            : displayIndex;
                        final chapter = _chapters[rawIndex];
                        final isSelected = activeBook?.id == _book.id &&
                            activeBook?.sourceId == _book.sourceId &&
                            activeChapter?.id == chapter.id;
                        final durationLabel = chapter.durationMs > 0
                            ? formatPlaybackDuration(
                                Duration(milliseconds: chapter.durationMs),
                              )
                            : '';

                        final isCached =
                            downloads.isCached(bookKey, chapter.id);
                        final task =
                            downloads.taskStateFor(bookKey, chapter.id);

                        Widget? downloadIcon;
                        if (_cachedOnly) {
                          downloadIcon = IconButton(
                              tooltip: '管理缓存',
                              onPressed: _manageDownloads,
                              icon: const Icon(CupertinoIcons.checkmark_circle,
                                  size: 20));
                        } else if (!isLocalSource) {
                          if (isCached) {
                            downloadIcon = IconButton(
                              tooltip: '已离线缓存（点击管理）',
                              onPressed: () =>
                                  _onChapterDownloadTap(bookKey, chapter),
                              icon: Icon(
                                Icons.offline_pin_rounded,
                                size: 20,
                                color: colorScheme.primary,
                              ),
                            );
                          } else if (task != null &&
                              (task.status == DownloadStatus.waiting ||
                                  task.status == DownloadStatus.queued ||
                                  task.status == DownloadStatus.downloading)) {
                            downloadIcon = IconButton(
                              tooltip: '查看下载任务',
                              onPressed: _manageDownloads,
                              icon: task.status != DownloadStatus.downloading
                                  ? const Icon(CupertinoIcons.clock, size: 18)
                                  : SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          value: task.progress,
                                          strokeWidth: 2)),
                            );
                          } else {
                            downloadIcon = IconButton(
                              tooltip: task?.status == DownloadStatus.failed
                                  ? '${task?.errorMessage ?? "下载失败"}，点击重试'
                                  : '离线缓存本章',
                              onPressed: () =>
                                  _onChapterDownloadTap(bookKey, chapter),
                              icon: Icon(
                                task?.status == DownloadStatus.failed
                                    ? Icons.error_outline_rounded
                                    : Icons.download_outlined,
                                size: 20,
                                color: task?.status == DownloadStatus.failed
                                    ? colorScheme.error
                                    : null,
                              ),
                            );
                          }
                        }

                        return ListTile(
                          selected: isSelected,
                          selectedTileColor:
                              colorScheme.primary.withValues(alpha: 0.08),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          contentPadding:
                              const EdgeInsets.only(left: 10, right: 4),
                          leading: CircleAvatar(
                            radius: 16,
                            backgroundColor: isSelected
                                ? colorScheme.primary
                                : colorScheme.primary.withValues(alpha: 0.1),
                            child: isSelected
                                ? Icon(
                                    widget.controller.player.isPlaying
                                        ? Icons.graphic_eq_rounded
                                        : Icons.headphones_rounded,
                                    size: 18,
                                    color: colorScheme.onPrimary)
                                : FittedBox(
                                    child: Text(
                                    '${chapter.index + 1}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: colorScheme.primary,
                                    ),
                                  )),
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
                          subtitle: durationLabel.isEmpty && !isSelected
                              ? null
                              : Text(
                                  [
                                    if (isSelected)
                                      widget.controller.player.isPlaying
                                          ? '正在播放'
                                          : '当前章节',
                                    if (durationLabel.isNotEmpty) durationLabel
                                  ].join(' · '),
                                  style: AppTypography.caption(context)),
                          trailing: downloadIcon,
                          onTap: () => _startPlayback(startIndex: rawIndex),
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
