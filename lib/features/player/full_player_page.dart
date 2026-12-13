import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/player/player_controller.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_surface.dart';

/// Immersive full-screen audiobook player with speed, sleep timer, skip intro/outro, and chapter sheet.
class FullPlayerPage extends StatefulWidget {
  const FullPlayerPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<FullPlayerPage> createState() => _FullPlayerPageState();
}

class _FullPlayerPageState extends State<FullPlayerPage> {
  double? _dragSeconds;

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
                    '播放倍速 · ${player.speed.toStringAsFixed(2)}x',
                    style: AppTypography.sectionTitle(context),
                  ),
                  const SizedBox(height: 12),
                  Slider(
                    min: 0.5,
                    max: 3.0,
                    divisions: 25,
                    value: player.speed.clamp(0.5, 3.0),
                    label: '${player.speed.toStringAsFixed(1)}x',
                    onChanged: (v) => player.setSpeed(v),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: presets.map((p) {
                      final selected = (player.speed - p).abs() < 0.05;
                      return ChoiceChip(
                        label: Text('${p}x'),
                        selected: selected,
                        onSelected: (_) => player.setSpeed(p),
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
                        '睡眠定时关闭',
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
                  for (final minutes in [15, 30, 45, 60])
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
                  Text(
                    '单书片头/片尾跳过设置',
                    style: AppTypography.sectionTitle(context),
                  ),
                  const SizedBox(height: 12),
                  Text('跳过片头：${player.skipIntroSec} 秒'),
                  Slider(
                    min: 0,
                    max: 180,
                    divisions: 36,
                    value: player.skipIntroSec.toDouble().clamp(0, 180),
                    label: '${player.skipIntroSec}s',
                    onChanged: (v) =>
                        player.updateSkipSettings(introSec: v.round()),
                  ),
                  const SizedBox(height: 8),
                  Text('跳过片尾：${player.skipOutroSec} 秒'),
                  Slider(
                    min: 0,
                    max: 180,
                    divisions: 36,
                    value: player.skipOutroSec.toDouble().clamp(0, 180),
                    label: '${player.skipOutroSec}s',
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
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        final chapters = player.chapters;
        final colorScheme = Theme.of(sheetContext).colorScheme;
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          itemCount: chapters.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (context, index) {
            final ch = chapters[index];
            final active = index == player.currentIndex;
            return ListTile(
              leading: Text(
                '${index + 1}',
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
                  fontWeight: active ? FontWeight.w700 : FontWeight.w400,
                  color: active ? colorScheme.primary : null,
                ),
              ),
              trailing: active
                  ? Icon(Icons.graphic_eq_rounded, color: colorScheme.primary)
                  : null,
              onTap: () {
                Navigator.of(context).pop();
                player.jumpToChapter(index);
              },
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

        final inShelf =
            widget.controller.isInBookshelf(book.id, book.sourceId);
        final totalSeconds = player.duration.inSeconds > 0
            ? player.duration.inSeconds.toDouble()
            : 1.0;
        final currentSeconds = (_dragSeconds ??
                player.position.inSeconds.toDouble())
            .clamp(0.0, totalSeconds);
        final displayPosition = Duration(seconds: currentSeconds.round());

        return Scaffold(
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  colorScheme.primary.withValues(alpha: 0.16),
                  Theme.of(context).scaffoldBackgroundColor,
                ],
              ),
            ),
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final coverHeight =
                      (constraints.maxHeight * 0.30).clamp(96.0, 250.0);
                  final coverWidth = coverHeight * 0.78;
                  final minBodyHeight =
                      (constraints.maxHeight - 24).clamp(0.0, double.infinity);

                  return SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minBodyHeight),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              IconButton(
                                tooltip: '收起',
                                onPressed: () => Navigator.of(context).pop(),
                                icon: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                  size: 30,
                                ),
                              ),
                              Expanded(
                                child: Center(
                                  child: Chip(
                                    label: Text(
                                      book.sourceId,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    visualDensity: VisualDensity.compact,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: inShelf ? '移出书架' : '加入书架',
                                onPressed: () =>
                                    widget.controller.toggleBookshelf(book),
                                icon: Icon(
                                  inShelf
                                      ? Icons.bookmark_added_rounded
                                      : Icons.bookmark_add_outlined,
                                ),
                              ),
                            ],
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                SizedBox(
                                  width: coverWidth,
                                  height: coverHeight,
                                  child: BookCoverImage(
                                    book: book,
                                    borderRadius: const BorderRadius.all(
                                      Radius.circular(20),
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
                                const SizedBox(height: 6),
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
                                if (player.errorMessage != null) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    player.errorMessage!,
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
                              Slider(
                                min: 0,
                                max: totalSeconds,
                                value: currentSeconds,
                                onChanged: player.duration > Duration.zero
                                    ? (value) =>
                                        setState(() => _dragSeconds = value)
                                    : null,
                                onChangeEnd: player.duration > Duration.zero
                                    ? (value) {
                                        setState(() => _dragSeconds = null);
                                        player.seekTo(
                                          Duration(seconds: value.round()),
                                        );
                                      }
                                    : null,
                              ),
                              Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 10),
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
                              const SizedBox(height: 10),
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
                                  IconButton(
                                    tooltip: '快退 15 秒',
                                    onPressed: () => player.seekRelative(
                                      const Duration(seconds: -15),
                                    ),
                                    icon: const Icon(
                                      Icons.replay_10_rounded,
                                      size: 30,
                                    ),
                                  ),
                                  SizedBox(
                                    width: 64,
                                    height: 64,
                                    child: FilledButton(
                                      style: FilledButton.styleFrom(
                                        shape: const CircleBorder(),
                                        padding: EdgeInsets.zero,
                                      ),
                                      onPressed: player.togglePlayPause,
                                      child: player.isBuffering
                                          ? SizedBox(
                                              width: 24,
                                              height: 24,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.5,
                                                color: colorScheme.onPrimary,
                                              ),
                                            )
                                          : Icon(
                                              player.isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              size: 34,
                                            ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '快进 30 秒',
                                    onPressed: () => player.seekRelative(
                                      const Duration(seconds: 30),
                                    ),
                                    icon: const Icon(
                                      Icons.forward_30_rounded,
                                      size: 30,
                                    ),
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
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceAround,
                                  children: [
                                    _ToolAction(
                                      icon: Icons.speed_rounded,
                                      label:
                                          '${player.speed.toStringAsFixed(1)}x',
                                      onTap: () => _showSpeedSheet(player),
                                    ),
                                    _ToolAction(
                                      icon: Icons.bedtime_outlined,
                                      label: _sleepLabel(player),
                                      active: player.sleepMode !=
                                          SleepTimerMode.off,
                                      onTap: () => _showSleepTimerSheet(player),
                                    ),
                                    _ToolAction(
                                      icon: Icons.content_cut_rounded,
                                      label: '跳过',
                                      active: player.skipIntroSec > 0 ||
                                          player.skipOutroSec > 0,
                                      onTap: () => _showSkipSheet(player),
                                    ),
                                    _ToolAction(
                                      icon: Icons.format_list_bulleted_rounded,
                                      label: '目录',
                                      onTap: () => _showChaptersSheet(player),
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
          ),
        );
      },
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
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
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
