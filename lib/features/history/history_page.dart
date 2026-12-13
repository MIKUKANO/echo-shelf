import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/player/duration_formatter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/book_cover_card.dart';
import '../../core/theme/glass_controls.dart';
import '../book_detail/book_detail_page.dart';

/// Recent playback history page styled with ArchivePanel and tactile jelly tiles.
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
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final entries = controller.history;

        return Scaffold(
          appBar: AppBar(
            backgroundColor: ArchiveDesign.appBarBackground(context),
            surfaceTintColor: Colors.transparent,
            title: const ArchiveMasthead(
              title: '播放历史记录',
              code: 'ARCHIVE · HISTORY',
            ),
            actions: [
              if (entries.isNotEmpty) ...[
                GlassIconChip(
                  tooltip: '清空历史',
                  icon: CupertinoIcons.trash,
                  onTap: () => _confirmClear(context),
                ),
                const SizedBox(width: 14),
              ],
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

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: JellyTapSurface(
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
                        child: ArchivePanel(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 48,
                                height: 64,
                                child: BookCoverImage(book: entry.book),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      entry.book.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '第${entry.chapterIndex + 1}章 · ${entry.chapterTitle}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppTypography.caption(context),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '听到 $posText · ${_formatDateTime(entry.playedAt)}',
                                      style: ArchiveDesign.codeStyle(context),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: '移除记录',
                                onPressed: () =>
                                    controller.removeHistory(entry.bookKey),
                                icon: const Icon(
                                  CupertinoIcons.xmark,
                                  size: 17,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        );
      },
    );
  }
}
