import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/models/audiobook.dart';
import '../../core/source/audio_source_provider.dart';
import '../sources/source_config_sheet.dart';
import 'full_player_page.dart';

/// Separate hit target so the rest of the cover still opens book details.
class BookPlayButton extends StatefulWidget {
  const BookPlayButton(
      {super.key,
      required this.controller,
      required this.book,
      this.compact = false});
  final AppController controller;
  final Audiobook book;
  final bool compact;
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
        playing = player.isPlaying || player.isBuffering
            ? Future<void>.value()
            : player.togglePlayPause();
      } else {
        final saved = app.getSavedProgress(book);
        final cached = app.offlineChapters(book);
        final canResume = saved == null
            ? cached.isNotEmpty && cached.first.index == 0
            : cached.any((c) => c.id == saved.chapterId);
        final provider = app.providerFor(book.sourceId);
        if (canResume || (cached.isNotEmpty && provider == null)) {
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
                            const SnackBar(content: Text('缓存已不可用，请检查文件或目录授权')));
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
    final size = widget.compact ? 24.0 : 34.0;
    return Tooltip(
        message: '播放 · ${widget.book.title}',
        child: Semantics(
            button: true,
            child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _play,
                child: SizedBox.square(
                    dimension: widget.compact ? 38 : 48,
                    child: Center(
                        child: DecoratedBox(
                      decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primary,
                          border: Border.all(color: colors.surface, width: 1.7),
                          boxShadow: [
                            BoxShadow(
                                color: Colors.black.withValues(alpha: .18),
                                blurRadius: 6,
                                offset: const Offset(0, 2))
                          ]),
                      child: SizedBox.square(
                          dimension: size,
                          child: Center(
                              child: _busy
                                  ? CupertinoActivityIndicator(
                                      color: colors.onPrimary,
                                      radius: size * .22)
                                  : Icon(CupertinoIcons.play_fill,
                                      size: size * .47,
                                      color: colors.onPrimary))),
                    ))))));
  }
}
