import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';

import '../../app/app_controller.dart';
import '../../core/download/download_manager.dart';
import '../../core/models/cached_chapter.dart';
import '../../core/models/quality_formatter.dart';
import '../settings/listening_setup.dart';
import '../player/full_player_page.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/app_typography.dart';
import '../../core/theme/archive_design.dart';

/// Offline chapter cache, custom cache location, migration, and export management page.
class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key, required this.controller});

  final AppController controller;

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> {
  static const _exports = MethodChannel('com.echoshelf.echo_shelf/downloads');
  String? _exportProgress;

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  String _mediaLabel(CachedChapterRecord record) {
    final id = record.bookKey.split('::').first;
    final playback =
        widget.controller.registry.installedManifestFor(id)?.playback;
    final tier =
        QualityDisplayFormatter.formatAll(playback?.qualities ?? const [])
            .where((q) => q.option.id == record.qualityId)
            .firstOrNull;
    return [
      if (tier != null) tier.tierLabel,
      record.extension.replaceFirst('.', '').toUpperCase(),
      formatByteSize(record.fileSizeBytes)
    ].join(' · ');
  }

  Future<void> _play(CachedChapterRecord record,
      {bool resumeBook = false}) async {
    try {
      if (ModalRoute.of(context)?.isCurrent == false) return;
      final playback =
          widget.controller.playOffline(record, resumeBook: resumeBook);
      FullPlayerPage.open(context, widget.controller);
      await playback;
    } catch (error) {
      if (mounted) {
        _message(error is StateError ? error.message : '离线播放失败');
      }
    }
  }

  Future<void> _export(List<CachedChapterRecord> records) async {
    if (_exportProgress != null || records.isEmpty) return;
    final folder = DownloadManager.safeName(records.first.bookTitle);
    var done = 0;
    Directory? target;
    String? exportTree;
    String? location;
    try {
      for (final rec in records) {
        if (!mounted) return;
        setState(() => _exportProgress = '正在导出 $done / ${records.length}');
        if (Platform.isAndroid && exportTree == null) {
          location = await _exports.invokeMethod<String>('export', {
            'folder': folder,
            'path': rec.localPath,
            'name': widget.controller.downloads.cacheName(rec, rec.extension),
          });
        }
        if (Platform.isAndroid && (location == null || exportTree != null)) {
          exportTree ??= await widget.controller.chooseCacheLocation();
          if (exportTree == null) return;
          await widget.controller.folders.store(
              exportTree,
              rec.localPath,
              folder,
              widget.controller.downloads.cacheName(rec, rec.extension),
              rec.fileSizeBytes);
          location = '所选文件夹';
        } else if (location == null || target != null) {
          if (target == null) {
            final picked = await widget.controller
                .pickDirectoryPath(dialogTitle: '选择导出目录');
            if (picked == null) return;
            target = Directory(p.join(picked, folder));
          }
          await widget.controller.exportCachedChapter(rec, target);
          location = target.path;
        }
        done++;
      }
      _message('已导出 $done 个文件至 $location');
    } catch (_) {
      _message('已导出 $done 个文件，请检查剩余空间和目录权限');
    } finally {
      if (mounted) setState(() => _exportProgress = null);
    }
  }

  Future<void> _organize() async {
    try {
      final count = await widget.controller.organizeDownloads();
      _message('已整理 $count 个文件');
    } catch (error) {
      _message(error is StateError ? error.message : '整理失败，请检查目录权限或可用空间');
    }
  }

  Future<void> _removeBook(String key, String title) async {
    final yes = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('删除整本缓存'),
                content: Text('删除《$title》的缓存及下载任务？'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('取消')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('删除')),
                ]));
    if (yes == true && mounted) {
      try {
        await widget.controller.downloads.deleteBookCache(key);
      } catch (_) {
        _message('删除失败，请检查目录权限');
      }
    }
  }

  Future<void> _confirmClearAll(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: const Text('清空全部离线缓存'),
          content: const Text('确定取消全部任务并删除所有已缓存的章节？'),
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
      try {
        await widget.controller.downloads.clearAllCache();
      } catch (_) {
        _message('清理失败，请检查目录权限');
      }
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

        final grouped = <String, List<CachedChapterRecord>>{};
        for (final rec in records) {
          grouped.putIfAbsent(rec.bookKey, () => []).add(rec);
        }

        return Scaffold(
          appBar: AppBar(
            title: const Text('离线缓存管理'),
            actions: [
              if (records.isNotEmpty || tasks.isNotEmpty)
                IconButton(
                  tooltip: '清空全部缓存',
                  onPressed: () => _confirmClearAll(context),
                  icon: const Icon(Icons.delete_sweep_outlined),
                ),
            ],
          ),
          body: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: CustomScrollView(slivers: [
                SliverList.list(children: [
                  const SizedBox(height: 8),
                  if (_exportProgress != null)
                    ListTile(
                        title: Text(_exportProgress!),
                        leading: const CupertinoActivityIndicator()),
                  ArchivePanel(
                      child: Column(children: [
                    ListTile(
                      leading: const Icon(CupertinoIcons.folder),
                      title: const Text('缓存位置'),
                      subtitle: Text(widget.controller.storageNotice ??
                          widget.controller.storageLabel),
                      trailing:
                          const Icon(CupertinoIcons.chevron_right, size: 17),
                      onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute<void>(
                              builder: (_) => ListeningSetup(
                                  controller: widget.controller,
                                  section: ListeningSection.storage))),
                    ),
                    if (records.isNotEmpty) ...[
                      const ArchiveRule(indent: 16),
                      ListTile(
                          leading:
                              const Icon(CupertinoIcons.arrow_right_arrow_left),
                          title: const Text('整理到当前目录'),
                          onTap: _organize),
                    ],
                  ])),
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
                    Row(children: [
                      Expanded(
                          child: Text('下载任务 (${tasks.length})',
                              style: AppTypography.sectionTitle(context))),
                      TextButton(
                          onPressed: () async {
                            final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (ctx) => AlertDialog(
                                        title: const Text('取消所有未完成任务？'),
                                        actions: [
                                          TextButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, false),
                                              child: const Text('返回')),
                                          FilledButton(
                                              onPressed: () =>
                                                  Navigator.pop(ctx, true),
                                              child: const Text('取消全部')),
                                        ]));
                            if (confirmed == true && mounted) {
                              try {
                                await downloads.cancelAllTasks();
                              } catch (_) {
                                _message('无法保存任务状态');
                              }
                            }
                          },
                          child: const Text('取消全部')),
                    ]),
                    const SizedBox(height: 8),
                  ],
                ]),
                SliverList.builder(
                    itemCount: tasks.length,
                    itemBuilder: (context, i) {
                      final task = tasks[i];
                      final progress = task.progress;
                      final tiers = widget.controller.registry
                          .installedManifestFor(task.bookKey.split('::').first)
                          ?.playback
                          ?.qualities;
                      final tier = tiers
                          ?.where((q) => q.id == task.qualityId)
                          .firstOrNull
                          ?.label;
                      final isFailed = task.status == DownloadStatus.failed;
                      final statusText = isFailed
                          ? '下载失败：${task.errorMessage ?? ''}'
                          : task.status == DownloadStatus.queued
                              ? '等待队列中…'
                              : task.totalBytes > 0
                                  ? '${formatByteSize(task.receivedBytes)} / '
                                      '${formatByteSize(task.totalBytes)}'
                                  : task.receivedBytes == 0
                                      ? '正在连接音源…'
                                      : formatByteSize(task.receivedBytes);

                      return ArchivePanel(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(children: [
                              Expanded(
                                  child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                    Text(
                                        tier == null
                                            ? task.bookTitle
                                            : '${task.bookTitle} · $tier',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppTypography.caption(context)),
                                    Text(task.chapterTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w600)),
                                  ])),
                              if (isFailed)
                                IconButton(
                                    tooltip: '重试',
                                    onPressed: () => downloads.retry(task),
                                    icon: const Icon(Icons.refresh_rounded)),
                              IconButton(
                                  tooltip: '取消任务',
                                  onPressed: () async {
                                    try {
                                      await downloads.cancel(task);
                                    } catch (_) {
                                      _message('无法保存任务状态');
                                    }
                                  },
                                  icon: const Icon(Icons.close_rounded)),
                            ]),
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
                SliverList.list(children: [
                  const SizedBox(height: 20),
                  Text('已缓存书籍', style: AppTypography.sectionTitle(context)),
                  const SizedBox(height: 8),
                  if (grouped.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Center(
                        child: Text(
                          '暂无离线缓存',
                          textAlign: TextAlign.center,
                          style: AppTypography.mutedBody(context),
                        ),
                      ),
                    )
                  else
                    ...grouped.entries.map((entry) {
                      final bookRecords = entry.value
                        ..sort((a, b) {
                          final order = a.section.compareTo(b.section);
                          return order != 0
                              ? order
                              : a.qualityId.compareTo(b.qualityId);
                        });
                      final bookTitle = bookRecords.first.bookTitle;
                      final bookBytes = bookRecords.fold<int>(
                        0,
                        (sum, r) => sum + r.fileSizeBytes,
                      );

                      return ArchivePanel(
                        margin: const EdgeInsets.only(bottom: 10),
                        child: ExpansionTile(
                          shape: const Border(),
                          tilePadding:
                              const EdgeInsets.symmetric(horizontal: 4),
                          leading: IconButton.filledTonal(
                              tooltip: '离线播放书籍 · $bookTitle',
                              onPressed: () =>
                                  _play(bookRecords.first, resumeBook: true),
                              icon: const Icon(CupertinoIcons.play_fill,
                                  size: 18)),
                          title: Text(
                            bookTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${bookRecords.map((r) => r.chapterId).toSet().length} 章 · ${formatByteSize(bookBytes)}',
                            style: AppTypography.caption(context),
                          ),
                          key: PageStorageKey(entry.key),
                          trailing: PopupMenuButton<String>(
                              tooltip: '管理缓存',
                              onSelected: (action) {
                                if (action == 'export') _export(bookRecords);
                                if (action == 'remove') {
                                  _removeBook(entry.key, bookTitle);
                                }
                              },
                              itemBuilder: (_) => [
                                    PopupMenuItem(
                                        value: 'export',
                                        enabled: _exportProgress == null,
                                        child: const Text('导出整本缓存')),
                                    const PopupMenuItem(
                                        value: 'remove', child: Text('删除整本缓存')),
                                  ]),
                          children: List.generate(bookRecords.length, (i) {
                            final rec = bookRecords[i];
                            return ListTile(
                              dense: true,
                              title: Text(
                                rec.chapterTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(_mediaLabel(rec)),
                              onTap: () => _play(rec),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: '导出到本地目录',
                                    onPressed: _exportProgress != null
                                        ? null
                                        : () => _export([rec]),
                                    icon: const Icon(
                                      Icons.drive_file_move_outlined,
                                      size: 18,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: '删除该章缓存',
                                    onPressed: () async {
                                      try {
                                        await downloads.deleteChapterCache(
                                            rec.bookKey, rec.chapterId,
                                            qualityId: rec.qualityId);
                                      } catch (_) {
                                        _message('删除失败，请检查目录权限');
                                      }
                                    },
                                    icon: const Icon(Icons.close_rounded,
                                        size: 18),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ),
                      );
                    }),
                  const SizedBox(height: 36),
                ]),
              ])),
        );
      },
    );
  }
}
