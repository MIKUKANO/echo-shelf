import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/models/cached_chapter.dart';
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';
import '../../core/theme/glass_controls.dart';

/// Offline chapter cache, custom cache location, migration, and export management page.
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  String _cachePath = '加载中…';

  @override
  void initState() {
    super.initState();
    _refreshCachePath();
  }

  Future<void> _refreshCachePath() async {
    final path = await widget.controller.currentCacheDirectoryPath();
    if (!mounted) return;
    setState(() => _cachePath = path);
  }

  Future<void> _showChangeCacheDirDialog() async {
    final pathController = TextEditingController(
      text: widget.controller.customCacheDir ?? '',
    );
    var migrateExisting = true;

    final result = await showDialog<(String, bool)?>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: const Text('自定义缓存目录'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () async {
                      final picked = await widget.controller.pickDirectoryPath(
                        dialogTitle: '选择音频缓存保存目录',
                      );
                      if (picked != null) {
                        pathController.text = picked;
                      }
                    },
                    icon: const Icon(Icons.folder_open_rounded),
                    label: const Text('选择系统文件夹（推荐）'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: pathController,
                    decoration: const InputDecoration(
                      labelText: '或输入目录路径',
                      hintText: '/storage/emulated/0/Download/EchoShelfCache',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: migrateExisting,
                    onChanged: (v) =>
                        setDialogState(() => migrateExisting = v ?? true),
                    title: const Text(
                      '迁移现有缓存文件到新目录',
                      style: TextStyle(fontSize: 13.5),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(null),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(dialogContext)
                      .pop((pathController.text.trim(), migrateExisting)),
                  child: const Text('应用'),
                ),
              ],
            );
          },
        );
      },
    );
    pathController.dispose();

    if (result == null || result.$1.isEmpty) return;

    final moved = await widget.controller.setCustomCacheDir(
      result.$1,
      migrateExisting: result.$2,
    );
    await _refreshCachePath();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          result.$2 ? '缓存目录已更新，已迁移 $moved 个文件' : '缓存目录已更新，后续下载将保存至新位置',
        ),
      ),
    );
  }

  Future<void> _restoreDefaultCacheDir() async {
    final moved = await widget.controller.setCustomCacheDir(
      null,
      migrateExisting: widget.controller.downloads.allRecords.isNotEmpty,
    );
    await _refreshCachePath();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已恢复默认缓存目录（迁移 $moved 个文件）')),
    );
  }

  Future<void> _exportRecord(CachedChapterRecord rec, int section) async {
    final targetPath = await widget.controller.pickDirectoryPath(
      dialogTitle: '选择音频导出目录',
    );
    if (targetPath == null) return;

    try {
      final exportedPath = await widget.controller.exportCachedChapter(
        rec,
        Directory(targetPath),
        sectionNumber: section,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已导出至：$exportedPath')),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('导出失败：$err')),
      );
    }
  }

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
      await widget.controller.downloads.clearAllCache();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final downloads = widget.controller.downloads;
        final tasks = downloads.activeTasks;
        final records = downloads.allRecords;
        final isCustomDir = widget.controller.customCacheDir != null;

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
              ArchivePanel(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          isCustomDir ? 'STORAGE · 自定义目录' : 'STORAGE · 默认目录',
                          style: ArchiveDesign.codeStyle(
                            context,
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text('缓存保存位置', style: AppTypography.sectionTitle(context)),
                    const SizedBox(height: 6),
                    Text(
                      _cachePath,
                      style: ArchiveDesign.codeStyle(context).copyWith(
                        fontSize: 11.5,
                        letterSpacing: 0.2,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        GlassPillButton(
                          label: '更改目录',
                          icon: CupertinoIcons.folder_badge_plus,
                          selected: true,
                          onTap: _showChangeCacheDirDialog,
                        ),
                        if (isCustomDir)
                          GlassPillButton(
                            label: '恢复默认',
                            onTap: _restoreDefaultCacheDir,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ArchivePanel(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 22,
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
                          const SizedBox(height: 3),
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
              if (tasks.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  '下载任务 (${tasks.length})',
                  style: AppTypography.sectionTitle(context),
                ),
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

                  return ArchivePanel(
                    margin: const EdgeInsets.only(bottom: 8),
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

                  return ArchivePanel(
                    margin: const EdgeInsets.only(bottom: 10),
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
                        onPressed: () => downloads.deleteBookCache(entry.key),
                        icon: const Icon(Icons.delete_outline_rounded),
                      ),
                      children: List.generate(bookRecords.length, (i) {
                        final rec = bookRecords[i];
                        return ListTile(
                          dense: true,
                          title: Text(
                            rec.chapterTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(formatByteSize(rec.fileSizeBytes)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                tooltip: '导出到本地目录',
                                onPressed: () => _exportRecord(rec, i + 1),
                                icon: const Icon(
                                  Icons.drive_file_move_outlined,
                                  size: 18,
                                ),
                              ),
                              IconButton(
                                tooltip: '删除该章缓存',
                                onPressed: () => downloads.deleteChapterCache(
                                  rec.bookKey,
                                  rec.chapterId,
                                ),
                                icon: const Icon(Icons.close_rounded, size: 18),
                              ),
                            ],
                          ),
                        );
                      }),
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
