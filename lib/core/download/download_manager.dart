import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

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
  });

  final Audiobook book;
  final AudioChapter chapter;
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
    required AudioSourceProvider? Function(String sourceId) providerLookup,
    required List<CachedChapterRecord> Function() loadRecords,
    required Future<void> Function(List<CachedChapterRecord> records)
        saveRecords,
  })  : _httpClient = httpClient ?? http.Client(),
        _cacheRootResolver = cacheRootResolver ?? _defaultCacheRoot,
        _providerLookup = providerLookup,
        _loadRecords = loadRecords,
        _saveRecords = saveRecords;

  final http.Client _httpClient;
  final Future<Directory> Function() _cacheRootResolver;
  final AudioSourceProvider? Function(String sourceId) _providerLookup;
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

  static String _entryKey(String bookKey, String chapterId) =>
      '$bookKey::$chapterId';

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
        _records[_entryKey(rec.bookKey, rec.chapterId)] = rec;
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
    final eKey = _entryKey(bKey, chapter.id);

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
    _queue.add(_QueuedDownloadJob(book: book, chapter: chapter));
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
        await _downloadSingle(job.book, job.chapter);
      }
    } finally {
      _processingQueue = false;
    }
  }

  Future<void> _downloadSingle(Audiobook book, AudioChapter chapter) async {
    final bKey = bookKeyFor(book.sourceId, book.id);
    final eKey = _entryKey(bKey, chapter.id);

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

      final streamSource = await provider.resolveStream(chapter);
      final rootDir = await _cacheRootResolver();
      final bookDir = Directory(p.join(rootDir.path, _safeSlug(bKey)));
      if (!await bookDir.exists()) {
        await bookDir.create(recursive: true);
      }

      if (streamSource.isLocalFile) {
        await _copyLocalMedia(
          book: book,
          chapter: chapter,
          bookKey: bKey,
          entryKey: eKey,
          bookDir: bookDir,
          sourcePath: streamSource.url,
        );
        return;
      }

      final uri = Uri.tryParse(streamSource.url.trim());
      if (uri == null || !uri.hasScheme) {
        throw FormatException('无效音频流地址：${streamSource.url}');
      }

      final ext = _inferExtension(
        uri.path,
        fallbackFormat: provider.manifest.playback?.mediaFormat,
      );
      final targetPath = p.join(bookDir.path, '${_safeSlug(chapter.id)}$ext');
      final partPath = '$targetPath.part';
      partFile = File(partPath);
      if (await partFile.exists()) {
        await partFile.delete();
      }

      final request = http.Request('GET', uri);
      if (streamSource.headers.isNotEmpty) {
        request.headers.addAll(streamSource.headers);
      }
      final streamed = await _httpClient.send(request);
      if (streamed.statusCode < 200 || streamed.statusCode >= 300) {
        throw Exception('下载失败 (HTTP ${streamed.statusCode})');
      }

      final totalBytes = streamed.contentLength ?? 0;
      sink = partFile.openWrite();
      var received = 0;
      var lastNotify = DateTime.now();

      await for (final chunk in streamed.stream) {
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

      final targetFile = File(targetPath);
      if (await targetFile.exists()) {
        await targetFile.delete();
      }
      await partFile.rename(targetPath);

      final fileSize = await targetFile.length();
      _records[eKey] = CachedChapterRecord(
        bookKey: bKey,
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

  /// Copies a provider-produced local audio file (for example a decrypted
  /// QMC2 stream) into the managed offline cache and records it.
  Future<void> _copyLocalMedia({
    required Audiobook book,
    required AudioChapter chapter,
    required String bookKey,
    required String entryKey,
    required Directory bookDir,
    required String sourcePath,
  }) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw StateError('音源返回的本地音频文件不存在：$sourcePath');
    }

    final sourceSize = await sourceFile.length();
    final ext = _inferExtension(sourcePath);
    final targetPath = p.join(bookDir.path, '${_safeSlug(chapter.id)}$ext');
    final partFile = File('$targetPath.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final sink = partFile.openWrite();
    var received = 0;
    var lastNotify = DateTime.now();
    try {
      await for (final chunk in sourceFile.openRead()) {
        sink.add(chunk);
        received += chunk.length;
        final now = DateTime.now();
        if (now.difference(lastNotify) >= const Duration(milliseconds: 120)) {
          lastNotify = now;
          _tasks[entryKey] = _tasks[entryKey]!.copyWith(
            status: DownloadStatus.downloading,
            receivedBytes: received,
            totalBytes: sourceSize,
          );
          if (!_disposed) notifyListeners();
        }
      }
      await sink.flush();
      await sink.close();
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {
        // Ignore double-close errors.
      }
      if (await partFile.exists()) {
        await partFile.delete();
      }
      rethrow;
    }

    final target = File(targetPath);
    if (await target.exists()) {
      await target.delete();
    }
    await partFile.rename(targetPath);

    final fileSize = await target.length();
    _records[entryKey] = CachedChapterRecord(
      bookKey: bookKey,
      bookTitle: book.title,
      chapterId: chapter.id,
      chapterTitle: chapter.title,
      localPath: targetPath,
      fileSizeBytes: fileSize,
      downloadedAt: DateTime.now(),
    );
    _tasks.remove(entryKey);
    await _saveRecords(_records.values.toList());
    if (!_disposed) notifyListeners();
  }

  Future<void> deleteChapterCache(String bookKey, String chapterId) async {
    final eKey = _entryKey(bookKey, chapterId);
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
      _records.remove(_entryKey(rec.bookKey, rec.chapterId));
      _tasks.remove(_entryKey(rec.bookKey, rec.chapterId));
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
    final sec = sectionNumber ?? 1;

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

    final destPath = p.join(targetDir.path, fileName);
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
