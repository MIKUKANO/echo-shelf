import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/book_cover_card.dart';
import '../book_detail/book_detail_page.dart';

/// Recent playback history page allowing quick resume or entry cleanup.
class HistoryPage extends StatelessWidget {
  const HistoryPage({super.key, required this.controller});

  final AppController controller;

  String _formatDateTime(DateTime dt) {
    final local = dt.toLocal();
    return '${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')} '
        '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _confirmClear(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('清空播放历史'),
          content: const Text('确定清空最近收听列表吗？（单本书的断点进度仍会保留）'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('确认清空'),
            ),
          ],
        );
      },
    );
    if (confirmed == true) {
      await controller.clearHistory();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final entries = controller.history;

        return Scaffold(
          appBar: AppBar(
            title: const Text('播放历史记录'),
            actions: [
              if (entries.isNotEmpty)
                IconButton(
                  tooltip: '清空历史',
                  onPressed: () => _confirmClear(context),
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
            ],
          ),
          body: entries.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '还没有收听记录，打开任意有声书开始收听吧。',
                      textAlign: TextAlign.center,
                      style: AppTypography.mutedBody(context),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                  itemCount: entries.length,
                  itemBuilder: (context, index) {
                    final entry = entries[index];
                    final posText = formatPlaybackDuration(
                      Duration(milliseconds: entry.positionMs),
                    );

                    return Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            const BorderRadius.all(Radius.circular(16)),
                        side: BorderSide(
                          color: colorScheme.onSurface.withValues(alpha: 0.08),
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(12),
                        leading: SizedBox(
                          width: 48,
                          height: 64,
                          child: BookCoverImage(
                            book: entry.book,
                            borderRadius:
                                const BorderRadius.all(Radius.circular(8)),
                          ),
                        ),
                        title: Text(
                          entry.book.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          '第${entry.chapterIndex + 1}章 · ${entry.chapterTitle}\n'
                          '听到 $posText · ${_formatDateTime(entry.playedAt)}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.caption(context),
                        ),
                        isThreeLine: true,
                        trailing: IconButton(
                          tooltip: '移除记录',
                          onPressed: () =>
                              controller.removeHistory(entry.bookKey),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => BookDetailPage(
                                book: entry.book,
                                controller: controller,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
