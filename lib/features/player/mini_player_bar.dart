import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/glass_surface.dart';
import '../book_detail/book_detail_page.dart';

/// Floating mini player bar anchored above the GlassDock.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key, required this.controller});

  final AppController controller;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final book = controller.currentBook;
        final chapter = controller.currentChapter;
        final hasActive = book != null && chapter != null;
        final isPlaying = controller.isPlayingPreview;

        final title = hasActive ? chapter.title : '尚未播放有声书';
        final subtitle = hasActive
            ? '${book.title} · 待 Step 3 接入音频引擎'
            : '从书架导入本地音频或从发现页选择章节';

        return GlassSurface(
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: InkWell(
            borderRadius: const BorderRadius.all(Radius.circular(16)),
            onTap: hasActive
                ? () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => BookDetailPage(
                          book: book,
                          controller: controller,
                        ),
                      ),
                    );
                  }
                : null,
            child: Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: colorScheme.primary.withValues(alpha: 0.14),
                    borderRadius: const BorderRadius.all(Radius.circular(12)),
                  ),
                  child: Icon(
                    Icons.graphic_eq_rounded,
                    color: colorScheme.primary,
                    size: 20,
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
                  onPressed:
                      hasActive ? controller.togglePreviewPlayback : null,
                  tooltip: isPlaying ? '暂停' : '播放',
                  icon: Icon(
                    isPlaying
                        ? Icons.pause_circle_filled_rounded
                        : Icons.play_circle_filled_rounded,
                    size: 30,
                    color: hasActive
                        ? colorScheme.primary
                        : colorScheme.onSurface.withValues(alpha: 0.35),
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
