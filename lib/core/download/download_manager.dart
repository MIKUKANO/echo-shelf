import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../crypto/qmc2.dart';
import '../source/providers/declarative_api_provider.dart';
import '../models/audiobook.dart';
import '../models/cached_chapter.dart';
import '../models/chapter.dart';
import '../source/audio_source_provider.dart';

/// Download status for a queued or active chapter task.
enum DownloadStatus {
  idle,
  queued,
  downloading,
  completed,
  failed,
}

/// Live progress snapshot for a chapter download task.
class DownloadTaskState {
  const DownloadTaskState({
    required this.bookKey,
    required this.chapterId,
    required this.chapterTitle,
    this.status = DownloadStatus.idle,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.errorMessage,
  });

  final String bookKey;
  final String chapterId;
  final String chapterTitle;
  final DownloadStatus status;
  final int receivedBytes;
  final int totalBytes;
  final String? errorMessage;

  double? get progress {
    if (status == DownloadStatus.completed) return 1.0;
    if (totalBytes <= 0) return null;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  DownloadTaskState copyWith({
    DownloadStatus? status,
    int? receivedBytes,
    int? totalBytes,
    String? errorMessage,
  }) {
    return DownloadTaskState(
      bookKey: bookKey,
      chapterId: chapterId,
      chapterTitle: chapterTitle,
      status: status ?? this.status,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class _QueuedDownloadJob {
  const _QueuedDownloadJob({
    required this.book,
    required this.chapter,
    required this.qualityId,
  });

  final Audiobook book;
  final AudioChapter chapter;
  final String qualityId;
}

/// Formats byte sizes into human-readable labels (`B`, `KB`, `MB`, `GB`).
String formatByteSize(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(1)} KB';
  }
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

/// Manages sequential chapter downloads, local cache indexing, and cleanup.
class DownloadManager extends ChangeNotifier {
  DownloadManager({
    http.Client? httpClient,
    Future<Directory> Function()? cacheRootResolver,
    String Function(String sourceId)? qualityLookup,
    required AudioSourceProvider? Function(String sourceId) providerLookup,
    required List<CachedChapterRecord> Function() loadRecords,
    required Future<void> Function(List<CachedChapterRecord> records)
        saveRecords,
  })  : _httpClient = httpClient ?? http.Client(),
        _cacheRootResolver = cacheRootResolver ?? _defaultCacheRoot,
        _providerLookup = providerLookup,
        _qualityLookup = qualityLookup,
        _loadRecords = loadRecords,
        _saveRecords = saveRecords;

  final http.Client _httpClient;
  final Future<Directory> Function() _cacheRootResolver;
  final AudioSourceProvider? Function(String sourceId) _providerLookup;
  final String Function(String sourceId)? _qualityLookup;
  final List<CachedChapterRecord> Function() _loadRecords;
  final Future<void> Function(List<CachedChapterRecord> records) _saveRecords;

  final Map<String, CachedChapterRecord> _records = {};
  final Map<String, DownloadTaskState> _tasks = {};
  final List<_QueuedDownloadJob> _queue = [];
  bool _processingQueue = false;
  bool _disposed = false;

  static Future<Directory> _defaultCacheRoot() async {
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'echo_shelf_cache'));
  }

  static String bookKeyFor(String sourceId, String bookId) =>
      '$sourceId::$bookId';

  String _quality(String bookKey) =>
      _qualityLookup?.call(bookKey.split('::').first) ?? '';

  String _entryKey(String bookKey, String chapterId, [String? quality]) =>
      '$bookKey::$chapterId::${quality ?? _quality(bookKey)}';

  List<CachedChapterRecord> get allRecords =>
      List.unmodifiable(_records.values);

  List<DownloadTaskState> get activeTasks => _tasks.values
      .where(
        (t) =>
            t.status == DownloadStatus.queued ||
            t.status == DownloadStatus.downloading ||
            t.status == DownloadStatus.failed,
      )
      .toList();

  int get totalCacheBytes =>
      _records.values.fold<int>(0, (sum, r) => sum + r.fileSizeBytes);

  Future<void> init() async {
    final loaded = _loadRecords();
    var pruned = false;
    _records.clear();

    for (final rec in loaded) {
      if (rec.localPath.isNotEmpty && await File(rec.localPath).exists()) {
        _records[_entryKey(rec.bookKey, rec.chapterId, rec.qualityId)] = rec;
      } else {
        pruned = true;
      }
    }

    if (pruned) {
      await _saveRecords(_records.values.toList());
    }
    if (!_disposed) {
      notifyListeners();
    }
  }

  bool isCached(String bookKey, String chapterId) {
    final rec = _records[_entryKey(bookKey, chapterId)];
    return rec != null && File(rec.localPath).existsSync();
  }

  String? cachedFilePath(String bookKey, String chapterId) {
    final rec = _records[_entryKey(bookKey, chapterId)];
    if (rec == null) return null;
    if (!File(rec.localPath).existsSync()) return null;
    return rec.localPath;
  }

  DownloadTaskState? taskStateFor(String bookKey, String chapterId) {
    return _tasks[_entryKey(bookKey, chapterId)];
  }

  List<CachedChapterRecord> recordsForBook(String bookKey) {
    return _records.values.where((r) => r.bookKey == bookKey).toList();
  }

  Future<void> enqueueChapter(Audiobook book, AudioChapter chapter) async {
    final bKey = bookKeyFor(book.sourceId, book.id);
    final qualityId = _quality(bKey);
    final eKey = _entryKey(bKey, chapter.id, qualityId);

    if (isCached(bKey, chapter.id)) return;
    final existing = _tasks[eKey];
    if (existing != null &&
        (existing.status == DownloadStatus.queued ||
            existing.status == DownloadStatus.downloading)) {
      return;
    }

    _tasks[eKey] = DownloadTaskState(
      bookKey: bKey,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      status: DownloadStatus.queued,
    );
    _queue.add(
        _QueuedDownloadJob(book: book, chapter: chapter, qualityId: qualityId));
    if (!_disposed) {
      notifyListeners();
    }
    unawaited(_drainQueue());
  }

  Future<void> enqueueAll(
    Audiobook book,
    List<AudioChapter> chapters,
  ) async {
    for (final chapter in chapters) {
      await enqueueChapter(book, chapter);
    }
  }

  Future<void> _drainQueue() async {
    if (_processingQueue) return;
    _processingQueue = true;

    try {
      while (_queue.isNotEmpty && !_disposed) {
        final job = _queue.removeAt(0);
        await _downloadSingle(job.book, job.chapter, job.qualityId);
      }
    } finally {
      _processingQueue = false;
    }
  }

  Future<void> _downloadSingle(
      Audiobook book, AudioChapter chapter, String qualityId) async {
    final bKey = bookKeyFor(book.sourceId, book.id);
    final eKey = _entryKey(bKey, chapter.id, qualityId);

    _tasks[eKey] = (_tasks[eKey] ??
            DownloadTaskState(
              bookKey: bKey,
              chapterId: chapter.id,
              chapterTitle: chapter.title,
            ))
        .copyWith(
      status: DownloadStatus.downloading,
      receivedBytes: 0,
      totalBytes: 0,
      errorMessage: null,
    );
    if (!_disposed) notifyListeners();

    File? partFile;
    IOSink? sink;

    try {
      final provider = _providerLookup(book.sourceId);
      if (provider == null) {
        throw StateError('未找到音源适配器 (${book.sourceId})');
      }
      if (provider.manifest.playback?.supportsDownload == false) {
        throw StateError('该音源不支持离线缓存');
      }

      final streamSource =
          provider is DeclarativeApiSourceProvider && qualityId.isNotEmpty
              ? await provider.resolveStream(chapter, qualityId: qualityId)
              : await provider.resolveStream(chapter);
      final rootDir = await _cacheRootResolver();
      final bookDir = Directory(p.join(rootDir.path, _safeSlug(bKey)));
      if (!await bookDir.exists()) {
        await bookDir.create(recursive: true);
      }

      final stem = _safeSlug(
          qualityId.isEmpty ? chapter.id : '${chapter.id}_$qualityId');
      partFile = File(p.join(bookDir.path, '$stem.part'));
      final Stream<List<int>> bytes;
      final int totalBytes;
      final String mediaPath;
      if (streamSource.isLocalFile) {
        final local = File(streamSource.url);
        totalBytes = await local.length();
        mediaPath = local.path;
        bytes = local.openRead();
      } else {
        final uri = Uri.parse(streamSource.url);
        if (uri.scheme != 'https' && uri.scheme != 'http') {
          throw const FormatException('无效音频流地址');
        }
        final request = http.Request('GET', uri)
          ..headers.addAll(streamSource.headers);
        final response = await _httpClient.send(request);
        if (response.statusCode != HttpStatus.ok) {
          throw HttpException('下载失败 (HTTP ${response.statusCode})');
        }
        totalBytes = response.contentLength ?? 0;
        mediaPath = uri.path;
        bytes = response.stream;
      }
      final header = <int>[];
      sink = partFile.openWrite();
      var received = 0;
      var lastNotify = DateTime.now();

      await for (final chunk in bytes) {
        if (header.length < 32) {
          header.addAll(chunk.take(32 - header.length));
        }
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastNotify) >= const Duration(milliseconds: 120)) {
          lastNotify = now;
          _tasks[eKey] = _tasks[eKey]!.copyWith(
            status: DownloadStatus.downloading,
            receivedBytes: received,
            totalBytes: totalBytes,
          );
          if (!_disposed) notifyListeners();
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (received == 0 || (totalBytes > 0 && received != totalBytes)) {
        throw const FormatException('音频下载不完整');
      }
      final detected = detectAudioExtension(header);
      if (book.sourceId == 'lrts' && (detected.isEmpty || received < 16)) {
        throw const FormatException('未识别到标准音频，请检查音质和登录状态');
      }
      final ext = detected.isNotEmpty
          ? detected
          : _inferExtension(mediaPath,
              fallbackFormat: provider.manifest.playback?.mediaFormat);
      final targetPath = p.join(bookDir.path, '$stem$ext');
      final targetFile = File(targetPath);
      await partFile.rename(targetPath);

      final fileSize = await targetFile.length();
      _records[eKey] = CachedChapterRecord(
        bookKey: bKey,
        qualityId: qualityId,
        section: chapter.index + 1,
        bookTitle: book.title,
        chapterId: chapter.id,
        chapterTitle: chapter.title,
        localPath: targetPath,
        fileSizeBytes: fileSize,
        downloadedAt: DateTime.now(),
      );
      _tasks.remove(eKey);
      await _saveRecords(_records.values.toList());
      if (!_disposed) notifyListeners();
    } catch (err) {
      await sink?.close();
      if (partFile != null && await partFile.exists()) {
        await partFile.delete();
      }
      _tasks[eKey] = (_tasks[eKey] ??
              DownloadTaskState(
                bookKey: bKey,
                chapterId: chapter.id,
                chapterTitle: chapter.title,
              ))
          .copyWith(
        status: DownloadStatus.failed,
        errorMessage: err.toString(),
      );
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> deleteChapterCache(String bookKey, String chapterId,
      {String? qualityId}) async {
    final eKey = _entryKey(bookKey, chapterId, qualityId);
    final rec = _records.remove(eKey);
    _tasks.remove(eKey);
    if (rec != null) {
      final file = File(rec.localPath);
      if (await file.exists()) {
        await file.delete();
      }
    }
    await _saveRecords(_records.values.toList());
    if (!_disposed) notifyListeners();
  }

  Future<void> deleteBookCache(String bookKey) async {
    final targets = _records.values.where((r) => r.bookKey == bookKey).toList();
    for (final rec in targets) {
      _records.remove(_entryKey(rec.bookKey, rec.chapterId, rec.qualityId));
      _tasks.remove(_entryKey(rec.bookKey, rec.chapterId, rec.qualityId));
      final file = File(rec.localPath);
      if (await file.exists()) {
        await file.delete();
      }
    }
    await _saveRecords(_records.values.toList());
    if (!_disposed) notifyListeners();
  }

  Future<String> currentCacheDirectoryPath() async {
    final dir = await _cacheRootResolver();
    return dir.path;
  }

  /// Moves existing cached audio files into [newRoot] and updates persisted records.
  Future<int> migrateCacheTo(Directory newRoot) async {
    if (!await newRoot.exists()) {
      await newRoot.create(recursive: true);
    }

    var moved = 0;
    final entries = _records.entries.toList();
    for (final entry in entries) {
      final rec = entry.value;
      final srcFile = File(rec.localPath);
      if (!await srcFile.exists()) continue;

      final bookDir = Directory(p.join(newRoot.path, _safeSlug(rec.bookKey)));
      if (!await bookDir.exists()) {
        await bookDir.create(recursive: true);
      }

      final destPath = p.join(bookDir.path, p.basename(rec.localPath));
      if (p.equals(p.normalize(srcFile.path), p.normalize(destPath))) {
        continue;
      }

      await srcFile.copy(destPath);
      try {
        await srcFile.delete();
      } catch (_) {
        // Ignore deletion error if source cannot be removed.
      }

      _records[entry.key] = CachedChapterRecord(
        bookKey: rec.bookKey,
        bookTitle: rec.bookTitle,
        chapterId: rec.chapterId,
        chapterTitle: rec.chapterTitle,
        localPath: destPath,
        section: rec.section,
        qualityId: rec.qualityId,
        fileSizeBytes: rec.fileSizeBytes,
        downloadedAt: rec.downloadedAt,
      );
      moved++;
    }

    if (moved > 0) {
      await _saveRecords(_records.values.toList());
      if (!_disposed) notifyListeners();
    }
    return moved;
  }

  /// Copies a cached audio file into [targetDir] using [filenameTemplate].
  Future<String> exportChapterToDirectory(
    CachedChapterRecord record,
    Directory targetDir, {
    String? filenameTemplate,
    int? sectionNumber,
  }) async {
    final srcFile = File(record.localPath);
    if (!await srcFile.exists()) {
      throw StateError('缓存文件已不存在：${record.localPath}');
    }
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final rawExt = p.extension(record.localPath).replaceFirst('.', '');
    final ext = rawExt.isEmpty ? 'mp3' : rawExt;
    final safeTitle = _sanitizeFileName(record.chapterTitle);
    final sec = sectionNumber ?? (record.section > 0 ? record.section : 1);

    var fileName = '$safeTitle.$ext';
    final tpl = (filenameTemplate ?? '').trim();
    if (tpl.isNotEmpty) {
      fileName = tpl
          .replaceAll('{section:04d}', sec.toString().padLeft(4, '0'))
          .replaceAll('{section}', '$sec')
          .replaceAll('{title}', safeTitle)
          .replaceAll('{ext}', ext);
      fileName = _sanitizeFileName(fileName);
    }

    if (p.extension(fileName).toLowerCase() != '.$ext') {
      fileName = '${p.withoutExtension(fileName)}.$ext';
    }
    var destPath = p.join(targetDir.path, fileName);
    for (var i = 2; await File(destPath).exists(); i++) {
      destPath =
          p.join(targetDir.path, '${p.withoutExtension(fileName)} ($i).$ext');
    }
    await srcFile.copy(destPath);
    return destPath;
  }

  String _sanitizeFileName(String name) {
    final cleaned = name.replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_').trim();
    return cleaned.isEmpty ? 'chapter' : cleaned;
  }

  Future<void> clearAllCache() async {
    final all = _records.values.toList();
    _records.clear();
    _tasks.clear();
    _queue.clear();
    for (final rec in all) {
      final file = File(rec.localPath);
      if (await file.exists()) {
        await file.delete();
      }
    }
    final rootDir = await _cacheRootResolver();
    if (await rootDir.exists()) {
      await rootDir.delete(recursive: true);
    }
    await _saveRecords(const []);
    if (!_disposed) notifyListeners();
  }

  String _safeSlug(String input) {
    final hash = input.hashCode.toUnsigned(32).toRadixString(16);
    final cleaned = input.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final clipped = cleaned.length > 36 ? cleaned.substring(0, 36) : cleaned;
    return '${clipped}_$hash';
  }

  String _inferExtension(String pathStr, {String? fallbackFormat}) {
    final ext = p.extension(pathStr).toLowerCase();
    const allowed = {'.mp3', '.m4a', '.m4b', '.flac', '.ogg', '.opus', '.wav'};
    if (allowed.contains(ext)) return ext;
    final cleanFallback = (fallbackFormat ?? '').trim().toLowerCase();
    if (cleanFallback.isNotEmpty) {
      final dotExt =
          cleanFallback.startsWith('.') ? cleanFallback : '.$cleanFallback';
      if (allowed.contains(dotExt)) return dotExt;
    }
    return '.mp3';
  }

  @override
  void dispose() {
    _disposed = true;
    _queue.clear();
    super.dispose();
  }
}
