import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../../core/theme/glass_surface.dart';
import 'full_player_page.dart';

/// Floating milky-glass mini player capsule anchored above the GlassDock when playback is active.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key, required this.controller});

  final AppController controller;

  void _openFullPlayer(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (_, __, ___) => FullPlayerPage(controller: controller),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final player = controller.player;
        final book = player.currentBook;
        final chapter = player.currentChapter;
        if (book == null || chapter == null) {
          return const SizedBox.shrink();
        }

        final isPlaying = player.isPlaying;
        final isBuffering = player.isBuffering;
        final progressText = player.duration > Duration.zero
            ? '${formatPlaybackDuration(player.position)} / '
                '${formatPlaybackDuration(player.duration)}'
            : '';
        final subtitle = [
          book.title,
          if (progressText.isNotEmpty) progressText,
        ].join(' · ');

        final ratio = player.duration.inMilliseconds > 0
            ? (player.position.inMilliseconds /
                    player.duration.inMilliseconds)
                .clamp(0.0, 1.0)
            : 0.0;

        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: JellyTapSurface(
            onTap: () => _openFullPlayer(context),
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            child: GlassSurface(
              borderRadius: const BorderRadius.all(Radius.circular(20)),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 7),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 38,
                        height: 38,
                        child: BookCoverImage(
                          book: book,
                          borderRadius: const BorderRadius.all(
                            Radius.circular(ArchiveDesign.coverRadius),
                          ),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              chapter.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption(context),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          player.togglePlayPause();
                        },
                        tooltip: isPlaying ? '暂停' : '播放',
                        icon: isBuffering
                            ? SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: colorScheme.primary,
                                ),
                              )
                            : Icon(
                                isPlaying
                                    ? CupertinoIcons.pause_circle_fill
                                    : CupertinoIcons.play_circle_fill,
                                size: 30,
                                color: colorScheme.primary,
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 5),
                  ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(2)),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 2.2,
                      backgroundColor:
                          colorScheme.onSurface.withValues(alpha: 0.08),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
