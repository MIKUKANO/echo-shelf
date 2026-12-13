import 'package:flutter/material.dart';

import '../../core/theme/app_typography.dart';
import '../../core/theme/glass_surface.dart';

/// Floating mini player bar anchored above the GlassDock.
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({
    super.key,
    this.title = '尚未播放有声书',
    this.subtitle = '从书架导入本地音频或从发现页打开内容',
    this.isPlaying = false,
    this.onTogglePlay,
  });

  final String title;
  final String subtitle;
  final bool isPlaying;
  final VoidCallback? onTogglePlay;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return GlassSurface(
      borderRadius: const BorderRadius.all(Radius.circular(20)),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
            onPressed: onTogglePlay,
            tooltip: isPlaying ? '暂停' : '播放',
            icon: Icon(
              isPlaying
                  ? Icons.pause_circle_filled_rounded
                  : Icons.play_circle_filled_rounded,
              size: 30,
              color: onTogglePlay == null
                  ? colorScheme.onSurface.withValues(alpha: 0.35)
                  : colorScheme.primary,
            ),
          ),
        ],
      ),
    );
  }
}
