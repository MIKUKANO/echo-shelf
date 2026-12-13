import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/models/cached_chapter.dart';
import '../../core/theme/app_typography.dart';

/// Offline chapter cache and download queue management page.
class DownloadsPage extends StatelessWidget {
  const DownloadsPage({super.key, required this.controller});

  final AppController controller;

  Future<void> _confirmClearAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('清空全部离线缓存'),
          content: const Text('确定删除所有已下载的章节音频文件吗？此操作无法撤销。'),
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
      await controller.downloads.clearAllCache();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: controller.downloads,
      builder: (context, _) {
        final downloads = controller.downloads;
        final tasks = downloads.activeTasks;
        final records = downloads.allRecords;

        final grouped = <String, List<CachedChapterRecord>>{};
        for (final rec in records) {
          grouped.putIfAbsent(rec.bookKey, () => []).add(rec);
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('离线缓存管理'),
            actions: [
              if (records.isNotEmpty)
                IconButton(
                  tooltip: '清空全部缓存',
                  onPressed: () => _confirmClearAll(context),
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
            children: [
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadius.all(Radius.circular(18)),
                  side: BorderSide(
                    color: colorScheme.onSurface.withValues(alpha: 0.08),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      CircleAvatar(
                        radius: 24,
                        backgroundColor:
                            colorScheme.primary.withValues(alpha: 0.12),
                        child: Icon(
                          Icons.offline_pin_rounded,
                          color: colorScheme.primary,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '已缓存 ${records.length} 个章节',
                              style: AppTypography.sectionTitle(context),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '共占用空间 ${formatByteSize(downloads.totalCacheBytes)}',
                              style: AppTypography.mutedBody(context),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              if (tasks.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text('下载任务 (${tasks.length})',
                    style: AppTypography.sectionTitle(context)),
                const SizedBox(height: 8),
                ...tasks.map((task) {
                  final progress = task.progress;
                  final isFailed = task.status == DownloadStatus.failed;
                  final statusText = isFailed
                      ? '下载失败：${task.errorMessage ?? ''}'
                      : task.status == DownloadStatus.queued
                          ? '等待队列中…'
                          : task.totalBytes > 0
                              ? '${formatByteSize(task.receivedBytes)} / '
                                  '${formatByteSize(task.totalBytes)}'
                              : formatByteSize(task.receivedBytes);

                  return Card(
                    elevation: 0,
                    margin: const EdgeInsets.only(bottom: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          const BorderRadius.all(Radius.circular(14)),
                      side: BorderSide(
                        color: colorScheme.onSurface.withValues(alpha: 0.08),
                      ),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            task.chapterTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          const SizedBox(height: 6),
                          if (!isFailed) ...[
                            LinearProgressIndicator(value: progress),
                            const SizedBox(height: 6),
                          ],
                          Text(
                            statusText,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: isFailed
                                ? TextStyle(
                                    fontSize: 12,
                                    color: colorScheme.error,
                                  )
                                : AppTypography.caption(context),
                          ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
              const SizedBox(height: 20),
              Text('已缓存书籍', style: AppTypography.sectionTitle(context)),
              const SizedBox(height: 8),
              if (grouped.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 40),
                  child: Center(
                    child: Text(
                      '暂无离线缓存，可在书籍详情页点击章节旁的下载图标缓存到本地。',
                      textAlign: TextAlign.center,
                      style: AppTypography.mutedBody(context),
                    ),
                  ),
                )
              else
                ...grouped.entries.map((entry) {
                  final bookRecords = entry.value;
                  final bookTitle = bookRecords.first.bookTitle;
                  final bookBytes = bookRecords.fold<int>(
                    0,
                    (sum, r) => sum + r.fileSizeBytes,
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
                    child: ExpansionTile(
                      shape: const Border(),
                      title: Text(
                        bookTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        '${bookRecords.length} 章 · ${formatByteSize(bookBytes)}',
                        style: AppTypography.caption(context),
                      ),
                      trailing: IconButton(
                        tooltip: '删除整本缓存',
                        onPressed: () =>
                            downloads.deleteBookCache(entry.key),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                      children: bookRecords
                          .map(
                            (rec) => ListTile(
                              dense: true,
                              title: Text(
                                rec.chapterTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(formatByteSize(rec.fileSizeBytes)),
                              trailing: IconButton(
                                tooltip: '删除该章缓存',
                                onPressed: () => downloads.deleteChapterCache(
                                  rec.bookKey,
                                  rec.chapterId,
                                ),
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }
}
