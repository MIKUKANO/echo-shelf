import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app/app_controller.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_surface.dart';
import 'full_player_page.dart';

/// Floating milky-glass mini player bar anchored above the GlassDock.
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
        final hasActive = book != null && chapter != null;
        final isPlaying = player.isPlaying;
        final isBuffering = player.isBuffering;

        final title = hasActive ? chapter.title : '尚未播放有声书';
        final progressText = hasActive && player.duration > Duration.zero
            ? '${formatPlaybackDuration(player.position)} / '
                '${formatPlaybackDuration(player.duration)}'
            : '';
        final subtitle = hasActive
            ? [
                book.title,
                if (progressText.isNotEmpty) progressText,
              ].join(' · ')
            : '从书架导入本地音频或从发现页打开作品';

        final ratio = (hasActive && player.duration.inMilliseconds > 0)
            ? (player.position.inMilliseconds /
                    player.duration.inMilliseconds)
                .clamp(0.0, 1.0)
            : 0.0;

        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: GlassSurface(
            borderRadius: const BorderRadius.all(Radius.circular(20)),
            padding: const EdgeInsets.fromLTRB(12, 8, 8, 7),
            child: InkWell(
              borderRadius: const BorderRadius.all(Radius.circular(14)),
              onTap: hasActive ? () => _openFullPlayer(context) : null,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 38,
                        height: 38,
                        child: hasActive
                            ? BookCoverImage(
                                book: book,
                                borderRadius: const BorderRadius.all(
                                  Radius.circular(ArchiveDesign.coverRadius),
                                ),
                              )
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colorScheme.primary
                                      .withValues(alpha: 0.14),
                                  borderRadius: const BorderRadius.all(
                                    Radius.circular(ArchiveDesign.coverRadius),
                                  ),
                                ),
                                child: Icon(
                                  Icons.graphic_eq_rounded,
                                  color: colorScheme.primary,
                                  size: 20,
                                ),
                              ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              title,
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
                        onPressed: hasActive
                            ? () {
                                HapticFeedback.lightImpact();
                                player.togglePlayPause();
                              }
                            : null,
                        tooltip: isPlaying ? '暂停' : '播放',
                        icon: isBuffering
                            ? SizedBox(
                                width: 22,
                                height: 22,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.2,
                                  color: colorScheme.primary,
                                ),
                              )
                            : Icon(
                                isPlaying
                                    ? Icons.pause_circle_filled_rounded
                                    : Icons.play_circle_filled_rounded,
                                size: 30,
                                color: hasActive
                                    ? colorScheme.primary
                                    : colorScheme.onSurface
                                        .withValues(alpha: 0.35),
                              ),
                      ),
                    ],
                  ),
                  if (hasActive) ...[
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
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
