import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/source/audio_source_provider.dart';
import '../../core/theme/archive_design.dart';
import '../sources/source_config_sheet.dart';
import '../downloads/downloads_page.dart';
import 'full_player_page.dart';

/// Separate hit target so the rest of the cover still opens book details.
class BookPlayButton extends StatefulWidget {
  const BookPlayButton(
      {super.key,
      required this.controller,
      required this.book,
      this.cover,
      this.inList = false,
      this.compact = false});
  final AppController controller;
  final Audiobook book;

  /// In a compact resume card the cover itself is the play target.
  final Widget? cover;
  final bool inList, compact;
  @override
  State<BookPlayButton> createState() => _BookPlayButtonState();
}

class _BookPlayButtonState extends State<BookPlayButton> {
  bool _busy = false;
  @override
  void didUpdateWidget(BookPlayButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.book.id != widget.book.id ||
        oldWidget.book.sourceId != widget.book.sourceId) {
      _busy = false;
    }
  }

  Future<void> _play() async {
    if (_busy) return;
    final book = widget.book;
    final app = widget.controller;
    final player = app.player;
    final ticket = app.beginCoverPlay();
    final previousLoad = player.activeLoad;
    bool current() =>
        mounted &&
        ticket == app.coverPlayTicket &&
        book.id == widget.book.id &&
        book.sourceId == widget.book.sourceId &&
        ModalRoute.of(context)?.isCurrent == true;
    setState(() => _busy = true);
    try {
      final active = player.currentBook;
      Future<void> playing;
      if (active?.id == book.id &&
          active?.sourceId == book.sourceId &&
          player.errorMessage == null) {
        playing = player.isPlaying || player.isBuffering || player.interrupted
            ? Future<void>.value()
            : player.togglePlayPause();
      } else {
        final saved = app.getSavedProgress(book);
        final cached = app.offlineChapters(book);
        final canResume = saved == null
            ? cached.isNotEmpty && cached.first.index == 0
            : cached.any((c) => c.id == saved.chapterId);
        final provider = app.providerFor(book.sourceId);
        if (canResume) {
          playing = app.playCachedFirst(book);
        } else if (cached.isNotEmpty &&
            (provider == null || app.downloads.offline)) {
          playing = app.startOffline(book);
        } else {
          if (provider == null) throw StateError('请先安装这本书的音源');
          final chapters = await provider.getChapters(book.id);
          if (!current() ||
              previousLoad != player.activeLoad ||
              !identical(provider, app.providerFor(book.sourceId))) {
            return;
          }
          if (chapters.isEmpty) throw StateError('暂无可播放章节');
          playing = app.playBook(book, chapters);
        }
      }
      if (mounted) FullPlayerPage.open(context, app);
      await playing;
    } on SourceAuthExpiredException {
      final source = app.registry.installedManifestFor(book.sourceId);
      if (mounted && current() && source != null) {
        await showSourceConfigSheet(context, app, source);
      }
    } catch (error) {
      if (!current() || !mounted) return;
      final offline = app.offlineChapters(book);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(error is StateError ? error.message : '暂时无法播放，请检查网络或音源'),
          action: offline.isEmpty
              ? null
              : app.getSavedProgress(book) != null &&
                      !offline.any(
                          (c) => c.id == app.getSavedProgress(book)?.chapterId)
                  ? SnackBarAction(
                      label: '选择缓存章节',
                      onPressed: () {
                        if (mounted && current()) {
                          Navigator.of(context).push(MaterialPageRoute<void>(
                              builder: (_) => DownloadsPage(
                                  controller: app,
                                  expandedBookKey:
                                      '${book.sourceId}::${book.id}')));
                        }
                      })
                  : SnackBarAction(
                      label: '听已缓存',
                      onPressed: () async {
                        if (!mounted ||
                            !current() ||
                            previousLoad != player.activeLoad) {
                          return;
                        }
                        try {
                          final playback = app.startOffline(book);
                          FullPlayerPage.open(context, app);
                          await playback;
                        } catch (_) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                    content: Text('缓存已不可用，请检查文件或目录授权')));
                          }
                        }
                      })));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final cover = widget.cover;
    if (cover != null) {
      return Tooltip(
          message: '继续收听 · ${widget.book.title}',
          child: Semantics(
              button: true,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _busy ? null : _play,
                child: Stack(fit: StackFit.expand, children: [
                  cover,
                  const DecoratedBox(
                      decoration: BoxDecoration(
                    color: Color(0x52000000),
                    borderRadius: BorderRadius.all(
                        Radius.circular(ArchiveDesign.coverRadius)),
                  )),
                  Center(
                      child: _busy
                          ? const CupertinoActivityIndicator(
                              color: Colors.white, radius: 8)
                          : const Icon(CupertinoIcons.play_fill,
                              color: Colors.white,
                              size: 19,
                              shadows: [
                                  Shadow(blurRadius: 5, color: Colors.black54)
                                ])),
                ]),
              )));
    }
    final list = widget.inList;
    final size = widget.compact ? 19.0 : 23.0;
    final ink = list ? colors.onSurface : Colors.white;
    return Tooltip(
        message: '播放 · ${widget.book.title}',
        child: Semantics(
            button: true,
            child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _play,
                child: SizedBox.square(
                    dimension: list ? 48 : (widget.compact ? 36 : 42),
                    child: Align(
                        alignment:
                            list ? Alignment.center : Alignment.bottomRight,
                        child: Padding(
                            padding: list
                                ? EdgeInsets.zero
                                : EdgeInsets.all(widget.compact ? 5 : 7),
                            child: DecoratedBox(
                                decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: list
                                        ? Colors.transparent
                                        : const Color(0xb5222529),
                                    border: list
                                        ? null
                                        : Border.all(
                                            color: Colors.white
                                                .withValues(alpha: .65),
                                            width: .8)),
                                child: SizedBox.square(
                                    dimension: list ? 32 : size,
                                    child: Center(
                                        child: _busy
                                            ? CupertinoActivityIndicator(
                                                color: ink, radius: 6)
                                            : Icon(list ? CupertinoIcons.play_circle : CupertinoIcons.play_fill,
                                                size: list ? 28 : size * .48,
                                                color: ink))))))))));
  }
}
