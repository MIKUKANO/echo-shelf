import 'dart:io';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/models/audiobook.dart';
import '../../core/models/book_playback_settings.dart';
import '../../core/models/quality_formatter.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/player/player_controller.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../../core/theme/glass_surface.dart';
import '../sources/source_config_sheet.dart';
import '../settings/listening_setup.dart';

/// Immersive full-screen audiobook player with ambient cover blur, archive metadata flip,
/// customizable playback options, and milky-glass tool dock.
class FullPlayerPage extends StatefulWidget {
  const FullPlayerPage({super.key, required this.controller});

  final AppController controller;

  static final _routes = Expando<Route<void>>();

  static Future<void> open(
      BuildContext context, AppController controller) async {
    final nav = Navigator.of(context);
    final existing = _routes[nav];
    if (existing != null && existing.isActive) {
      if (!existing.isCurrent) nav.popUntil((route) => route == existing);
      return;
    }
    final route = PageRouteBuilder<void>(
      settings: const RouteSettings(name: '/player'),
      pageBuilder: (_, __, ___) => FullPlayerPage(controller: controller),
      transitionsBuilder: (_, animation, __, child) => SlideTransition(
          position: Tween(begin: const Offset(0, 1), end: Offset.zero)
              .animate(animation.drive(CurveTween(curve: Curves.easeOutCubic))),
          child: child),
    );
    _routes[nav] = route;
    try {
      await nav.push(route);
    } finally {
      if (_routes[nav] == route) _routes[nav] = null;
    }
  }

  @override
  State<FullPlayerPage> createState() => _FullPlayerPageState();
}

class _FullPlayerPageState extends State<FullPlayerPage> {
  double? _dragSeconds;
  int? _dragLoad;
  bool _showDescriptionCard = false;

  Future<void> _showSpeedSheet(PlayerController player) async {
    const presets = [0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 2.5];
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '播放倍速 · ${player.speed.toStringAsFixed(2)}倍',
                    style: AppTypography.sectionTitle(context),
                  ),
                  const SizedBox(height: 12),
                  Slider(
                    min: 0.5,
                    max: 3.0,
                    divisions: 50,
                    value: player.speed.clamp(0.5, 3.0),
                    label: '${player.speed.toStringAsFixed(2)}倍',
                    onChanged: (v) => player.setSpeed(v),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: presets.map((p) {
                      final selected = (player.speed - p).abs() < 0.04;
                      return GlassPillButton(
                        label: '$p倍',
                        selected: selected,
                        onTap: () => player.setSpeed(p),
                      );
                    }).toList(),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showSleepTimerSheet(PlayerController player) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            return SafeArea(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 6,
                      ),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '定时停止播放',
                          style: AppTypography.sectionTitle(context),
                        ),
                      ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.timer_off_outlined),
                      title: const Text('关闭定时'),
                      trailing: player.sleepMode == SleepTimerMode.off
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () {
                        player.cancelSleepTimer();
                        Navigator.of(context).pop();
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.skip_next_outlined),
                      title: const Text('播完当前章节后停止'),
                      trailing: player.sleepMode == SleepTimerMode.endOfChapter
                          ? const Icon(Icons.check_rounded)
                          : null,
                      onTap: () {
                        player.setSleepEndOfChapter();
                        Navigator.of(context).pop();
                      },
                    ),
                    for (final minutes in [15, 30, 45, 60, 90])
                      ListTile(
                        leading: const Icon(Icons.bedtime_outlined),
                        title: Text('$minutes 分钟后停止'),
                        onTap: () {
                          player.setSleepTimer(Duration(minutes: minutes));
                          Navigator.of(context).pop();
                        },
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showSkipSheet(PlayerController player) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return ListenableBuilder(
          listenable: player,
          builder: (context, _) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '单书片头/片尾跳过设置',
                        style: AppTypography.sectionTitle(context),
                      ),
                      TextButton(
                        onPressed: () =>
                            player.updateSkipSettings(introSec: 0, outroSec: 0),
                        child: const Text('重置'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('跳过片头：${player.skipIntroSec} 秒'),
                  Slider(
                    min: 0,
                    max: 180,
                    divisions: 36,
                    value: player.skipIntroSec.toDouble().clamp(0, 180),
                    label: '${player.skipIntroSec}秒',
                    onChanged: (v) =>
                        player.updateSkipSettings(introSec: v.round()),
                  ),
                  const SizedBox(height: 6),
                  Text('跳过片尾：${player.skipOutroSec} 秒'),
                  Slider(
                    min: 0,
                    max: 180,
                    divisions: 36,
                    value: player.skipOutroSec.toDouble().clamp(0, 180),
                    label: '${player.skipOutroSec}秒',
                    onChanged: (v) =>
                        player.updateSkipSettings(outroSec: v.round()),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _showChaptersSheet(PlayerController player) async {
    var descending = false;
    int? locatedIndex;
    final rowHeight = MediaQuery.textScalerOf(context).scale(18) * 2.8 + 24;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final chapters = player.chapters;
            final colorScheme = Theme.of(context).colorScheme;
            final book = player.currentBook;
            final bookKey = book != null
                ? DownloadManager.bookKeyFor(book.sourceId, book.id)
                : '';

            return DraggableScrollableSheet(
              expand: false,
              initialChildSize: 0.65,
              maxChildSize: 0.9,
              minChildSize: 0.4,
              builder: (_, controller) {
                void locate({bool animate = false}) {
                  if (!controller.hasClients) return;
                  final position = controller.position;
                  final i = descending
                      ? chapters.length - 1 - player.currentIndex
                      : player.currentIndex;
                  final offset = ((i + .5) * rowHeight -
                          position.viewportDimension / 2 +
                          4)
                      .clamp(0.0, position.maxScrollExtent)
                      .toDouble();
                  if (animate) {
                    controller.animateTo(offset,
                        duration: const Duration(milliseconds: 240),
                        curve: Curves.easeOutCubic);
                  } else {
                    controller.jumpTo(offset);
                  }
                }

                if (locatedIndex != player.currentIndex) {
                  locatedIndex = player.currentIndex;
                  WidgetsBinding.instance.addPostFrameCallback((_) => locate());
                }
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              '章节目录 (${chapters.length})',
                              style: AppTypography.sectionTitle(context),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: () => locate(animate: true),
                            icon:
                                const Icon(Icons.my_location_rounded, size: 16),
                            label: const Text('定位当前'),
                          ),
                          IconButton(
                            tooltip: descending ? '切换正序' : '切换倒序',
                            onPressed: () => setModalState(() {
                              descending = !descending;
                              locatedIndex = null;
                            }),
                            icon: Icon(
                              descending
                                  ? Icons.arrow_upward_rounded
                                  : Icons.arrow_downward_rounded,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView.builder(
                        controller: controller,
                        itemExtent: rowHeight,
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: chapters.length,
                        itemBuilder: (context, displayIdx) {
                          final rawIndex = descending
                              ? chapters.length - 1 - displayIdx
                              : displayIdx;
                          final ch = chapters[rawIndex];
                          final active = rawIndex == player.currentIndex;
                          final cached = player.offlineOnly ||
                              (bookKey.isNotEmpty &&
                                  widget.controller.downloads
                                          .playableFilePath(bookKey, ch.id) !=
                                      null);

                          return ListTile(
                            selected: active,
                            selectedTileColor:
                                colorScheme.primary.withValues(alpha: 0.09),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14)),
                            leading: Text(
                              '${ch.index + 1}',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: active ? colorScheme.primary : null,
                              ),
                            ),
                            title: Text(
                              ch.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight:
                                    active ? FontWeight.w700 : FontWeight.w400,
                                color: active ? colorScheme.primary : null,
                              ),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (cached)
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: Icon(
                                      Icons.offline_pin_rounded,
                                      size: 16,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                if (active)
                                  Icon(
                                    Icons.graphic_eq_rounded,
                                    color: colorScheme.primary,
                                  ),
                              ],
                            ),
                            onTap: () {
                              Navigator.of(context).pop();
                              if (!active) player.jumpToChapter(rawIndex);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _showPlaybackOptionsSheet(PlayerController player) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final book = player.currentBook;
            final chapter = player.currentChapter;
            final manifest = book != null
                ? widget.controller.registry.installedManifestFor(book.sourceId)
                : null;
            final bookKey = book != null
                ? DownloadManager.bookKeyFor(book.sourceId, book.id)
                : '';
            final isCached = book != null &&
                chapter != null &&
                widget.controller.downloads.isCached(bookKey, chapter.id);

            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const ArchiveMasthead(title: '播放选项'),
                    const SizedBox(height: 14),
                    if (!player.offlineOnly &&
                        manifest != null &&
                        manifest.playback != null &&
                        manifest.playback!.qualities.isNotEmpty) ...[
                      Text(
                        '播放音质',
                        style: AppTypography.caption(context),
                      ),
                      const SizedBox(height: 8),
                      Builder(
                        builder: (context) {
                          final formatted = QualityDisplayFormatter.formatAll(
                            manifest.playback!.qualities,
                            fallbackFormat: manifest.playback!.mediaFormat,
                          );
                          final currentQ =
                              widget.controller.selectedSourceQuality(manifest);
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: formatted.map((q) {
                              final label =
                                  '${q.tierLabel} · ${q.formatLabel}${q.requiresVip ? ' · VIP' : ''}';
                              return GlassPillButton(
                                label: label,
                                selected: q.option.id == currentQ,
                                onTap: () {
                                  widget.controller.setSourceQuality(
                                    manifest,
                                    q.option.id,
                                  );
                                },
                              );
                            }).toList(),
                          );
                        },
                      ),
                      const SizedBox(height: 16),
                    ],
                    Text(
                      '播放模式',
                      style: AppTypography.caption(context),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        GlassPillButton(
                          label: '顺序连播',
                          selected:
                              player.loopMode == PlaybackLoopMode.sequential,
                          onTap: () =>
                              player.setLoopMode(PlaybackLoopMode.sequential),
                        ),
                        GlassPillButton(
                          label: '单集循环',
                          selected:
                              player.loopMode == PlaybackLoopMode.repeatOne,
                          onTap: () =>
                              player.setLoopMode(PlaybackLoopMode.repeatOne),
                        ),
                        GlassPillButton(
                          label: '播完本章停',
                          selected: player.loopMode ==
                              PlaybackLoopMode.stopAfterChapter,
                          onTap: () => player.setLoopMode(
                            PlaybackLoopMode.stopAfterChapter,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(CupertinoIcons.slider_horizontal_3),
                      title: const Text('播放设置'),
                      subtitle: Text(
                          '快退 ${player.rewindSeconds} 秒 · 快进 ${player.forwardSeconds} 秒'),
                      trailing:
                          const Icon(CupertinoIcons.chevron_right, size: 16),
                      onTap: () => Navigator.of(sheetContext).push(
                          MaterialPageRoute<void>(
                              builder: (_) => ListeningSetup(
                                  controller: widget.controller,
                                  section: ListeningSection.playback))),
                    ),
                    if (!player.offlineOnly &&
                        book != null &&
                        book.sourceId != 'local-audio' &&
                        chapter != null) ...[
                      const SizedBox(height: 18),
                      const Divider(height: 1),
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          isCached
                              ? Icons.offline_pin_rounded
                              : Icons.download_outlined,
                        ),
                        title: Text(isCached ? '当前章节已离线缓存' : '离线缓存当前章节'),
                        onTap: isCached
                            ? null
                            : () async {
                                await widget.controller.downloads
                                    .enqueueChapter(book, chapter);
                                if (context.mounted) {
                                  Navigator.of(context).pop();
                                }
                              },
                      ),
                      if (manifest != null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.tune_rounded),
                          title: const Text('音源配置与音质设置'),
                          subtitle: Text(manifest.name),
                          onTap: () {
                            final hostContext = this.context;
                            Navigator.of(sheetContext).pop();
                            if (hostContext.mounted) {
                              showSourceConfigSheet(
                                hostContext,
                                widget.controller,
                                manifest,
                              );
                            }
                          },
                        ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  String _sleepLabel(PlayerController player) {
    switch (player.sleepMode) {
      case SleepTimerMode.off:
        return '定时';
      case SleepTimerMode.endOfChapter:
        return '播完本章';
      case SleepTimerMode.duration:
        final rem = player.sleepRemaining;
        return rem == null ? '定时' : formatPlaybackDuration(rem);
    }
  }

  Widget _buildAmbientBackdrop(
      BuildContext context, Audiobook book, bool offline) {
    final colorScheme = Theme.of(context).colorScheme;
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final assets = BookAssetScope.of(context) ?? widget.controller.bookAssets;
    final cover = assets.coverPath(book) ?? book.coverUrl.trim();
    final isNetwork =
        cover.startsWith('http://') || cover.startsWith('https://');
    final isLocal = cover.isNotEmpty && !isNetwork;

    if ((!isNetwork && !isLocal) ||
        (isNetwork && (offline || assets.available || assets.offline()))) {
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              colorScheme.primary.withValues(alpha: isDark ? 0.22 : 0.16),
              Theme.of(context).scaffoldBackgroundColor,
            ],
          ),
        ),
      );
    }

    final coverImage = isNetwork
        ? Image.network(
            cover,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          )
        : Image.file(
            File(cover),
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => const SizedBox.shrink(),
          );

    return Stack(
      fit: StackFit.expand,
      children: [
        ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: 36, sigmaY: 36),
          child: Opacity(
            opacity: isDark ? 0.28 : 0.24,
            child: coverImage,
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Theme.of(context)
                    .scaffoldBackgroundColor
                    .withValues(alpha: 0.45),
                Theme.of(context)
                    .scaffoldBackgroundColor
                    .withValues(alpha: 0.92),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final player = widget.controller.player;
        final book = player.currentBook;
        final chapter = player.currentChapter;

        if (book == null || chapter == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('播放器')),
            body: const Center(child: Text('当前没有正在播放的有声书')),
          );
        }

        final inShelf = widget.controller.isInBookshelf(book.id, book.sourceId);
        final load = player.activeLoad;
        final drag = _dragLoad == load ? _dragSeconds : null;
        final totalSeconds = player.duration.inMilliseconds > 0
            ? player.duration.inMilliseconds / 1000
            : 1.0;
        final currentSeconds = (drag ?? player.position.inMilliseconds / 1000)
            .clamp(0.0, totalSeconds);
        final displayPosition =
            Duration(milliseconds: (currentSeconds * 1000).round());
        final remaining = player.duration > displayPosition
            ? player.duration - displayPosition
            : Duration.zero;
        final sourceTag = player.interrupted
            ? (player.resumePending ? '已暂停 · 中断结束后续播' : '音频中断 · 已暂停')
            : player.isPlayingFromCache
                ? '离线播放'
                : book.sourceId == 'local-audio'
                    ? '本地音频'
                    : '在线听书';
        final canSeek = player.duration > Duration.zero &&
            !player.isBuffering &&
            player.errorMessage == null;

        return Scaffold(
          body: Stack(
            fit: StackFit.expand,
            children: [
              _buildAmbientBackdrop(context, book, player.offlineOnly),
              SafeArea(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final coverHeight =
                        (constraints.maxHeight * 0.32).clamp(96.0, 272.0);
                    final coverWidth = coverHeight * 0.78;
                    final minBodyHeight = (constraints.maxHeight - 24)
                        .clamp(0.0, double.infinity);

                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(
                          constraints.maxWidth < 360 ? 10 : 20,
                          8,
                          constraints.maxWidth < 360 ? 10 : 20,
                          16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(minHeight: minBodyHeight),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Row(
                              children: [
                                GlassIconChip(
                                  tooltip: '收起',
                                  icon: CupertinoIcons.chevron_down,
                                  onTap: () => Navigator.of(context).pop(),
                                ),
                                Expanded(
                                  child: TextButton(
                                    onPressed: () => _showChaptersSheet(player),
                                    child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                              player.isBuffering
                                                  ? (player.retrying
                                                      ? '网络不稳，正在重试…'
                                                      : '正在加载音频…')
                                                  : sourceTag,
                                              style: AppTypography.caption(
                                                  context)),
                                          const SizedBox(height: 2),
                                          Text(
                                              '第${chapter.index + 1}章 · 共${player.chapters.length}${player.offlineOnly ? '章已缓存' : '章'}',
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.w600)),
                                        ]),
                                  ),
                                ),
                                GlassIconChip(
                                  tooltip: inShelf ? '移出书架' : '加入书架',
                                  active: inShelf,
                                  icon: inShelf
                                      ? CupertinoIcons.bookmark_fill
                                      : CupertinoIcons.bookmark,
                                  onTap: () =>
                                      widget.controller.toggleBookshelf(book),
                                ),
                              ],
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  GestureDetector(
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        _showDescriptionCard =
                                            !_showDescriptionCard;
                                      });
                                    },
                                    child: AnimatedSwitcher(
                                      duration:
                                          const Duration(milliseconds: 260),
                                      child: _showDescriptionCard
                                          ? SizedBox(
                                              key: const ValueKey('desc_card'),
                                              width: (coverWidth * 1.45)
                                                  .clamp(220.0, 320.0),
                                              height: coverHeight,
                                              child: ArchivePanel(
                                                padding:
                                                    const EdgeInsets.all(14),
                                                child: SingleChildScrollView(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        '内容简介 · 轻触返回封面',
                                                        style: ArchiveDesign
                                                            .codeStyle(context),
                                                      ),
                                                      const SizedBox(height: 8),
                                                      if (book
                                                          .narrator.isNotEmpty)
                                                        Padding(
                                                          padding:
                                                              const EdgeInsets
                                                                  .only(
                                                                  bottom: 6),
                                                          child: Text(
                                                            '播讲：${book.narrator}',
                                                            style:
                                                                const TextStyle(
                                                              fontSize: 12.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w600,
                                                            ),
                                                          ),
                                                        ),
                                                      Text(
                                                        book.description
                                                                .isNotEmpty
                                                            ? book.description
                                                            : '暂无内容简介',
                                                        style: AppTypography
                                                                .mutedBody(
                                                                    context)
                                                            .copyWith(
                                                                fontSize: 12.5),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            )
                                          : AnimatedScale(
                                              key: const ValueKey('cover_art'),
                                              scale:
                                                  player.isPlaying ? 1.0 : 0.94,
                                              duration: const Duration(
                                                  milliseconds: 260),
                                              curve: Curves.easeOutCubic,
                                              child: SizedBox(
                                                width: coverWidth,
                                                height: coverHeight,
                                                child: BookCoverImage(
                                                  allowNetwork:
                                                      !player.offlineOnly,
                                                  book: book,
                                                  borderRadius:
                                                      const BorderRadius.all(
                                                    Radius.circular(14),
                                                  ),
                                                ),
                                              ),
                                            ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    chapter.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: AppTypography.sectionTitle(context)
                                        .copyWith(fontSize: 18),
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    [
                                      book.title,
                                      if (book.author.isNotEmpty) book.author,
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: AppTypography.mutedBody(context),
                                  ),
                                  if (widget.controller.mediaServiceUnavailable)
                                    const Text('系统媒体服务未连接，请重新打开听屿',
                                        textAlign: TextAlign.center),
                                  if (player.queueNotice != null)
                                    Text(player.queueNotice!,
                                        textAlign: TextAlign.center,
                                        style: AppTypography.caption(context)),
                                  if (player.errorMessage != null) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      '${player.errorMessage!} · 轻触下方重试',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: colorScheme.error,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  height: 24,
                                  child: drag != null
                                      ? Center(
                                          child: GlassSurface(
                                            borderRadius:
                                                const BorderRadius.all(
                                              Radius.circular(12),
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 2,
                                            ),
                                            child: Text(
                                              '${formatPlaybackDuration(displayPosition)}  ·  剩余 ${formatPlaybackDuration(remaining)}',
                                              style: ArchiveDesign.codeStyle(
                                                context,
                                                color: colorScheme.primary,
                                              ),
                                            ),
                                          ),
                                        )
                                      : null,
                                ),
                                Slider(
                                  key: ValueKey(load),
                                  min: 0,
                                  max: totalSeconds,
                                  value: currentSeconds,
                                  onChanged: canSeek
                                      ? (value) {
                                          if (!mounted ||
                                              player.activeLoad != load) {
                                            return;
                                          }
                                          setState(() {
                                            _dragLoad = load;
                                            _dragSeconds = value;
                                          });
                                        }
                                      : null,
                                  onChangeEnd: canSeek
                                      ? (value) {
                                          if (!mounted ||
                                              player.activeLoad != load) {
                                            return;
                                          }
                                          HapticFeedback.selectionClick();
                                          setState(() => _dragSeconds = null);
                                          player.seekTo(
                                            Duration(
                                                milliseconds:
                                                    (value * 1000).round()),
                                          );
                                        }
                                      : null,
                                ),
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        formatPlaybackDuration(displayPosition),
                                        style: AppTypography.caption(context),
                                      ),
                                      Text(
                                        formatPlaybackDuration(player.duration),
                                        style: AppTypography.caption(context),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceEvenly,
                                  children: [
                                    IconButton(
                                      tooltip: '上一章',
                                      onPressed: player.hasPrevious
                                          ? player.skipToPrevious
                                          : null,
                                      icon: const Icon(
                                        Icons.skip_previous_rounded,
                                        size: 32,
                                      ),
                                    ),
                                    _SeekStepButton(
                                      label: '-${player.rewindSeconds}秒',
                                      icon: Icons.replay_rounded,
                                      onTap: () {
                                        HapticFeedback.lightImpact();
                                        player.seekRelative(
                                          Duration(
                                              seconds: -player.rewindSeconds),
                                        );
                                      },
                                    ),
                                    SizedBox(
                                      width: 64,
                                      height: 64,
                                      child: FilledButton(
                                        style: FilledButton.styleFrom(
                                          shape: const CircleBorder(),
                                          padding: EdgeInsets.zero,
                                        ),
                                        onPressed: () {
                                          HapticFeedback.lightImpact();
                                          player.togglePlayPause();
                                        },
                                        child: player.isBuffering
                                            ? SizedBox.square(
                                                dimension: 32,
                                                child: Stack(
                                                    alignment: Alignment.center,
                                                    children: [
                                                      CircularProgressIndicator(
                                                          strokeWidth: 2.5,
                                                          color: colorScheme
                                                              .onPrimary),
                                                      const Icon(
                                                          Icons.pause_rounded,
                                                          size: 18,
                                                          semanticLabel:
                                                              '取消加载'),
                                                    ]),
                                              )
                                            : Icon(
                                                player.errorMessage != null
                                                    ? Icons.refresh_rounded
                                                    : player.isPlaying ||
                                                            player.resumePending
                                                        ? Icons.pause_rounded
                                                        : Icons
                                                            .play_arrow_rounded,
                                                semanticLabel:
                                                    player.resumePending
                                                        ? '取消自动续播'
                                                        : player.errorMessage !=
                                                                null
                                                            ? '重试播放'
                                                            : player.isPlaying
                                                                ? '暂停'
                                                                : '播放',
                                                size: 34,
                                              ),
                                      ),
                                    ),
                                    _SeekStepButton(
                                      label: '+${player.forwardSeconds}秒',
                                      icon: Icons.forward_rounded,
                                      onTap: () {
                                        HapticFeedback.lightImpact();
                                        player.seekRelative(
                                          Duration(
                                              seconds: player.forwardSeconds),
                                        );
                                      },
                                    ),
                                    IconButton(
                                      tooltip: '下一章',
                                      onPressed: player.hasNext
                                          ? player.skipToNext
                                          : null,
                                      icon: const Icon(
                                        Icons.skip_next_rounded,
                                        size: 32,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 14),
                                GlassSurface(
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(22),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 5,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceAround,
                                    children: [
                                      _ToolAction(
                                        icon: CupertinoIcons.speedometer,
                                        label: '${player.speed}倍',
                                        active:
                                            (player.speed - 1.0).abs() > 0.04,
                                        onTap: () => _showSpeedSheet(player),
                                      ),
                                      _ToolAction(
                                        icon: CupertinoIcons.moon,
                                        label: _sleepLabel(player),
                                        active: player.sleepMode !=
                                            SleepTimerMode.off,
                                        onTap: () =>
                                            _showSleepTimerSheet(player),
                                      ),
                                      _ToolAction(
                                        icon: CupertinoIcons.scissors,
                                        label: '跳过',
                                        active: player.skipIntroSec > 0 ||
                                            player.skipOutroSec > 0,
                                        onTap: () => _showSkipSheet(player),
                                      ),
                                      _ToolAction(
                                        icon: CupertinoIcons.list_bullet,
                                        label: '目录',
                                        onTap: () => _showChaptersSheet(player),
                                      ),
                                      _ToolAction(
                                        icon:
                                            CupertinoIcons.slider_horizontal_3,
                                        label: '选项',
                                        active: player.loopMode !=
                                            PlaybackLoopMode.sequential,
                                        onTap: () =>
                                            _showPlaybackOptionsSheet(player),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SeekStepButton extends StatelessWidget {
  const _SeekStepButton({
    required this.label,
    required this.icon,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: const BorderRadius.all(Radius.circular(18)),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 24),
            const SizedBox(height: 1),
            SizedBox(
                width: 42,
                child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600),
                    ))),
          ],
        ),
      ),
    );
  }
}

class _ToolAction extends StatelessWidget {
  const _ToolAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final color = active
        ? colorScheme.primary
        : colorScheme.onSurface.withValues(alpha: 0.72);

    return Expanded(
      child: InkWell(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 19, color: color),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
