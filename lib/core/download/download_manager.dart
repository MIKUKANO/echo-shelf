import 'dart:async';
import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../storage/audio_folders.dart';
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
  waiting,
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
    this.bookTitle = '',
    this.qualityId = '',
    this.status = DownloadStatus.idle,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.errorMessage,
  });

  final String bookKey;
  final String chapterId;
  final String chapterTitle;
  final String bookTitle;
  final String qualityId;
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
      bookTitle: bookTitle,
      qualityId: qualityId,
      status: status ?? this.status,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

class _QueuedDownloadJob {
  _QueuedDownloadJob(this.book, this.chapter, this.qualityId,
      {this.refreshLink = false});
  final Audiobook book;
  final AudioChapter chapter;
  final String qualityId;
  final bool refreshLink;
  bool retried = false;
  _QueuedDownloadJob fresh() =>
      _QueuedDownloadJob(book, chapter, qualityId, refreshLink: refreshLink);
  final abort = Completer<void>();
  String get bookKey => DownloadManager.bookKeyFor(book.sourceId, book.id);
  String get key => '$bookKey::${chapter.id}::$qualityId';

  DownloadTaskState state(DownloadStatus status, [String? message]) =>
      DownloadTaskState(
          bookKey: bookKey,
          bookTitle: book.title,
          chapterId: chapter.id,
          chapterTitle: chapter.title,
          qualityId: qualityId,
          status: status,
          errorMessage: message);

  // Resolve fresh links after restart. Never store temporary URLs or headers.
  Map<String, dynamic> snapshot(bool failed) => {
        'book': {'sourceId': book.sourceId, 'id': book.id, 'title': book.title},
        'chapter': {
          'id': chapter.id,
          'bookId': chapter.bookId,
          'title': chapter.title,
          'index': chapter.index,
          'durationMs': chapter.durationMs,
          'requiresAuth': chapter.requiresAuth
        },
        'quality': qualityId,
        'failed': failed,
        'refresh': refreshLink ||
            chapter.streamUrl.isNotEmpty ||
            chapter.headers.isNotEmpty,
      };

  void stop() {
    if (!abort.isCompleted) abort.complete();
  }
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
    this.folders = const AudioFolders(),
    this.documentTree,
    this.onStorageFallback,
    this.onBookQueued,
    this.onTemporaryStorageFallback,
    this.loadQueue,
    this.saveQueue,
    this.idleTimeout = const Duration(seconds: 35),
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

  final AudioFolders folders;
  final void Function(Audiobook)? onBookQueued;
  final String? Function()? documentTree;
  final Future<void> Function()? onStorageFallback;
  final VoidCallback? onTemporaryStorageFallback;
  final Set<String> _missing = {};
  final String Function()? loadQueue;
  final Future<void> Function(String)? saveQueue;
  final Duration idleTimeout;
  final http.Client _httpClient;
  final Future<Directory> Function() _cacheRootResolver;
  final AudioSourceProvider? Function(String sourceId) _providerLookup;
  final String Function(String sourceId)? _qualityLookup;
  final List<CachedChapterRecord> Function() _loadRecords;
  final Future<void> Function(List<CachedChapterRecord> records) _saveRecords;

  final Map<String, CachedChapterRecord> _records = {};
  final Map<String, DownloadTaskState> _tasks = {};
  final Map<String, _QueuedDownloadJob> _jobs = {};
  final List<_QueuedDownloadJob> _queue = [];
  bool _connected = true;
  bool _metered = false;
  bool _waitForUnmetered = false;
  bool get offline => !_connected;
  bool get waitingForUnmetered => _waitForUnmetered;
  bool get _suspended => !_connected || _waitForUnmetered;

  void setNetwork({required bool connected, required bool metered}) {
    if (_disposed) return;
    final wasOffline = !_connected;
    final wasSuspended = _suspended;
    _connected = connected;
    _waitForUnmetered = connected &&
        metered &&
        (wasSuspended || !_metered) &&
        _jobs.keys.any((k) => _tasks[k]?.status != DownloadStatus.failed);
    _metered = connected && metered;
    if (_suspended) {
      for (final job in _queue) {
        _tasks[job.key] = _waiting(job);
      }
    } else if (wasSuspended) {
      _releaseWaiting();
      unawaited(_drainQueue());
    }
    if (wasOffline != offline || wasSuspended != _suspended) notifyListeners();
  }

  DownloadTaskState _waiting(_QueuedDownloadJob job) =>
      job.state(DownloadStatus.waiting, offline ? '等待网络恢复' : '已切换至计费网络，等待免费网络');

  void _releaseWaiting() {
    _waitForUnmetered = false;
    final queued = _queue.toSet();
    for (final job in _jobs.values) {
      if (_tasks[job.key]?.status != DownloadStatus.waiting) continue;
      _tasks[job.key] = job.state(DownloadStatus.queued);
      if (!queued.contains(job)) _queue.add(job);
    }
  }

  Future<void> resumeWaiting() async {
    if (_disposed || offline) return;
    _releaseWaiting();
    await _startQueue();
  }

  Future<void> _writes = Future.value();

  Future<void> _persist({bool records = false}) {
    final write = _writes.then((_) async {
      if (records) await _saveRecords(_records.values.toList());
      if (saveQueue != null) {
        final snapshot = jsonEncode([
          for (final job in _jobs.values)
            if (!_exists(job.key))
              job.snapshot(_tasks[job.key]?.status == DownloadStatus.failed),
        ]);
        try {
          await saveQueue!(snapshot);
        } catch (_) {
          // A committed file is already durable. A stale queue entry will be
          // skipped by init, so never remove its audio if only this write fails.
          if (!records) rethrow;
        }
      }
    });
    _writes = write.catchError((Object _) {});
    return write;
  }

  Completer<void>? _draining;
  bool get _processingQueue => _draining != null;

  /// Also waits for cancelled downloads to close streams and remove partial files.
  Future<void> get whenIdle => _draining?.future ?? Future<void>.value();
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
            t.status == DownloadStatus.waiting ||
            t.status == DownloadStatus.downloading ||
            t.status == DownloadStatus.failed,
      )
      .toList();

  int get totalCacheBytes =>
      _records.values.fold<int>(0, (sum, r) => sum + r.fileSizeBytes);

  Future<void> init() async {
    final loaded = _loadRecords();
    _records.clear();
    for (final rec in loaded) {
      // External storage may be temporarily inaccessible at startup.
      if (rec.localPath.isNotEmpty) {
        _records[_entryKey(rec.bookKey, rec.chapterId, rec.qualityId)] = rec;
      }
    }
    final raw = loadQueue?.call();
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          for (final row in list.whereType<Map<String, dynamic>>()) {
            try {
              final job = _QueuedDownloadJob(
                  Audiobook.fromJson(row['book']),
                  AudioChapter.fromJson(row['chapter']),
                  row['quality'] as String,
                  refreshLink: row['refresh'] == true);
              if (job.book.id.isEmpty ||
                  job.chapter.id.isEmpty ||
                  _jobs.containsKey(job.key) ||
                  _exists(job.key)) {
                continue;
              }
              if (_metered && row['failed'] != true) _waitForUnmetered = true;
              _register(job, failed: row['failed'] == true);
            } catch (_) {
              continue;
            }
          }
        }
      } on FormatException {
        // Completed records are independent of the queue.
      }
    }
    if (!_disposed) notifyListeners();
    unawaited(_drainQueue());
  }

  bool _exists(String key) {
    final rec = _records[key];
    return rec != null && isPlayableRecord(rec);
  }

  bool isPlayableRecord(CachedChapterRecord rec) {
    if (_missing.contains(rec.localPath)) return false;
    // The document provider checks access asynchronously. Never stat a URI.
    if (AudioFolders.document(rec.localPath)) return true;
    final stat = FileStat.statSync(rec.localPath);
    return stat.type == FileSystemEntityType.file &&
        stat.size > 0 &&
        (rec.fileSizeBytes <= 0 || rec.fileSizeBytes == stat.size);
  }

  /// Keep download and removal keyed to the requested quality. For playback
  /// use one readable copy per chapter, even when preferences have changed.
  List<CachedChapterRecord> playableRecords(String bookKey, {String? quality}) {
    final preferred = quality ?? _quality(bookKey);
    final byChapter = <String, CachedChapterRecord>{};
    for (final rec in _records.values) {
      if (rec.bookKey != bookKey ||
          !_exists(_entryKey(bookKey, rec.chapterId, rec.qualityId))) {
        continue;
      }
      final previous = byChapter[rec.chapterId];
      if (previous == null ||
          (rec.qualityId == preferred && previous.qualityId != preferred) ||
          (previous.qualityId != preferred &&
              rec.downloadedAt.isAfter(previous.downloadedAt))) {
        byChapter[rec.chapterId] = rec;
      }
    }
    return byChapter.values.toList()
      ..sort((a, b) {
        if (a.section == 0 && b.section == 0) {
          return a.downloadedAt.compareTo(b.downloadedAt);
        }
        if (a.section == 0) return 1;
        if (b.section == 0) return -1;
        return a.section.compareTo(b.section);
      });
  }

  String? playableFilePath(String bookKey, String chapterId) {
    final preferred = cachedFilePath(bookKey, chapterId);
    if (preferred != null) return preferred;
    CachedChapterRecord? best;
    for (final entry in _records.entries) {
      final r = entry.value;
      if (r.bookKey == bookKey &&
          r.chapterId == chapterId &&
          _exists(entry.key) &&
          (best == null || r.downloadedAt.isAfter(best.downloadedAt))) {
        best = r;
      }
    }
    return best?.localPath;
  }

  void unavailable(String path) {
    _missing.add(path);
    if (!_disposed) notifyListeners();
  }

  void reauthorized(String tree) {
    _missing.removeWhere((path) => path.startsWith('$tree/'));
    if (!_disposed) notifyListeners();
  }

  bool isCached(String bookKey, String chapterId) {
    return _exists(_entryKey(bookKey, chapterId));
  }

  String? cachedFilePath(String bookKey, String chapterId) {
    final rec = _records[_entryKey(bookKey, chapterId)];
    if (rec == null) return null;
    if (!_exists(_entryKey(bookKey, chapterId))) return null;
    return rec.localPath;
  }

  DownloadTaskState? taskStateFor(String bookKey, String chapterId) {
    return _tasks[_entryKey(bookKey, chapterId)];
  }

  List<CachedChapterRecord> recordsForBook(String bookKey) {
    return _records.values.where((r) => r.bookKey == bookKey).toList();
  }

  void _register(_QueuedDownloadJob job, {bool failed = false}) {
    _jobs[job.key] = job;
    _tasks[job.key] = failed
        ? job.state(DownloadStatus.failed, '上次下载未完成')
        : _suspended
            ? _waiting(job)
            : job.state(DownloadStatus.queued);
    if (!failed) _queue.add(job);
  }

  Future<void> enqueueChapter(Audiobook book, AudioChapter chapter) =>
      enqueueAll(book, [chapter]);

  Future<void> enqueueAll(Audiobook book, List<AudioChapter> chapters) async {
    final quality = _quality(bookKeyFor(book.sourceId, book.id));
    var added = false;
    for (final chapter in chapters) {
      final job = _QueuedDownloadJob(book, chapter, quality);
      if (_exists(job.key) ||
          (_jobs.containsKey(job.key) &&
              _tasks[job.key]?.status != DownloadStatus.failed)) {
        continue;
      }
      _register(job);
      added = true;
    }
    if (added) {
      onBookQueued?.call(book);
      await _startQueue();
    }
  }

  Future<void> _startQueue() async {
    if (!_disposed) notifyListeners();
    try {
      await _persist();
    } catch (_) {
      for (final job in _queue) {
        _tasks[job.key] = job.state(DownloadStatus.failed, '无法保存下载队列，请检查可用空间');
      }
      _queue.clear();
      if (!_disposed) notifyListeners();
      return;
    }
    unawaited(_drainQueue());
  }

  Future<void> cancelAllTasks() async {
    for (final job in _jobs.values) {
      job.stop();
    }
    _queue.clear();
    _jobs.clear();
    _waitForUnmetered = false;
    _tasks.clear();
    if (!_disposed) notifyListeners();
    await _persist();
  }

  Future<void> retry(DownloadTaskState task) async {
    final key = _entryKey(task.bookKey, task.chapterId, task.qualityId);
    final old = _jobs[key];
    if (old == null || _tasks[key]?.status != DownloadStatus.failed) return;
    _register(old.fresh());
    await _startQueue();
  }

  Future<void> retryFailed() async {
    final failed = _jobs.values
        .where((j) => _tasks[j.key]?.status == DownloadStatus.failed)
        .toList();
    if (failed.isEmpty || _disposed) return;
    if (!_suspended) _releaseWaiting();
    for (final job in failed) {
      _register(job.fresh());
    }
    await _startQueue();
  }

  void _cancel(String key) {
    final job = _jobs.remove(key);
    if (_jobs.isEmpty) _waitForUnmetered = false;
    if (job == null) return;
    job.stop();
    _queue.remove(job);
    _tasks.remove(key);
  }

  Future<void> cancel(DownloadTaskState task) async {
    _cancel(_entryKey(task.bookKey, task.chapterId, task.qualityId));
    if (!_disposed) notifyListeners();
    await _persist();
  }

  Future<void> _drainQueue() async {
    if (_processingQueue || _disposed) return;
    _draining = Completer<void>();
    final failuresBySource = <String, int>{};
    try {
      while (_queue.isNotEmpty && !_disposed && !_suspended) {
        final job = _queue.removeAt(0);
        if (_jobs[job.key] != job) continue;
        _tasks[job.key] = job.state(DownloadStatus.downloading);
        notifyListeners();
        try {
          await _downloadSingle(job);
          failuresBySource.remove(job.book.sourceId);
        } catch (err) {
          if (_disposed || _jobs[job.key] != job) continue;
          final networkIssue = err is TimeoutException ||
              err is SocketException ||
              err is http.ClientException ||
              err is TemporarySourceException;
          if (_suspended && networkIssue) {
            final next = job.fresh();
            _jobs[job.key] = next;
            _tasks[job.key] = _waiting(next);
            _queue.insert(0, next);
            continue;
          }
          if (!job.retried && networkIssue) {
            job.stop();
            final next = job.fresh()..retried = true;
            _jobs[job.key] = next;
            _tasks[job.key] = next.state(DownloadStatus.queued, '连接中断，正在重试…');
            notifyListeners();
            await Future.any([
              next.abort.future,
              Future<void>.delayed(const Duration(seconds: 1))
            ]);
            if (!_disposed && _jobs[job.key] == next) {
              if (_suspended) _tasks[job.key] = _waiting(next);
              _queue.insert(0, next);
            }
            continue;
          }
          final message = switch (err) {
            TemporarySourceException() => err.toString(),
            TimeoutException() => '连接超时，请重试',
            FileSystemException(osError: OSError(errorCode: 28)) => '手机存储空间不足',
            FileSystemException(osError: OSError(errorCode: 13)) =>
              '无法读写本地音频或临时文件，请检查文件访问权限',
            FileSystemException() => '文件写入失败，请检查目录或可用空间',
            SourceAuthExpiredException() => err.message,
            PlatformException() => err.message ?? '存储目录不可用',
            http.ClientException() || SocketException() => '网络连接失败，请重试',
            StateError() => err.message,
            FormatException() => err.message,
            HttpException() => err.message,
            _ => '下载失败，请检查音源和网络后重试',
          };
          _tasks[job.key] = job.state(DownloadStatus.failed, message);
          // Don't run an entire book through repeated timeouts while offline.
          // Keep other sources independent and retain jobs for batch retry.
          final source = job.book.sourceId;
          if (!networkIssue) {
            failuresBySource.remove(source);
          } else if (failuresBySource.update(source, (n) => n + 1,
                  ifAbsent: () => 1) >=
              2) {
            _queue.removeWhere((pending) {
              if (pending.book.sourceId != source) return false;
              _tasks[pending.key] =
                  pending.state(DownloadStatus.waiting, '连续连接失败，等待恢复下载');
              return true;
            });
          }
          try {
            await _persist();
          } catch (_) {
            if (_jobs[job.key] == job) {
              _tasks[job.key] = job.state(DownloadStatus.failed, '无法保存下载记录');
            }
          }
        } finally {
          job.stop();
          if (!_disposed) notifyListeners();
        }
      }
    } finally {
      if (_jobs.isEmpty) _waitForUnmetered = false;
      _draining!.complete();
      _draining = null;
    }
  }

  Future<void> _downloadSingle(_QueuedDownloadJob job) async {
    final key = job.key;
    final book = job.book;
    final provider = _providerLookup(book.sourceId);
    if (provider == null) throw StateError('请先安装对应音源');
    if (provider.manifest.playback?.supportsDownload == false) {
      throw StateError('该音源不支持离线缓存');
    }

    void check() {
      if (_disposed || job.abort.isCompleted || _jobs[key] != job) {
        throw StateError('下载已取消');
      }
    }

    var lastNotify = DateTime.fromMillisecondsSinceEpoch(0);
    void progress(int received, int total) {
      check();
      final now = DateTime.now();
      if (received != total &&
          now.difference(lastNotify).inMilliseconds < 180) {
        return;
      }
      lastNotify = now;
      _tasks[key] =
          _tasks[key]!.copyWith(receivedBytes: received, totalBytes: total);
      notifyListeners();
    }

    final root = await _cacheRootResolver();
    final dir = await _bookDirectory(root, job.bookKey, book.title);
    final stem =
        '.tingyu-${sha256.convert(utf8.encode(key)).toString().substring(0, 20)}';
    final part = File(p.join(dir.path, '$stem.part'));
    File? staged;
    try {
      var chapter = job.chapter;
      if (job.refreshLink) {
        final chapters =
            await provider.getChapters(book.id).timeout(idleTimeout);
        chapter = chapters.firstWhere((c) => c.id == job.chapter.id,
            orElse: () => throw StateError('章节已下架或不存在'));
      }
      check();
      final abort = job.abort.future;
      final resolving = provider is DeclarativeApiSourceProvider
          ? provider.resolveStream(chapter,
              qualityId: job.qualityId.isEmpty ? null : job.qualityId,
              downloadDirectory: dir,
              downloadStem: stem,
              onProgress: progress,
              abortTrigger: abort)
          : provider.resolveStream(chapter).timeout(idleTimeout);
      // Wait for a file-writing resolver to close its .part before retrying.
      final source = provider is DeclarativeApiSourceProvider
          ? await resolving
          : await Future.any<AudioStreamSource>([
              resolving,
              abort.then<AudioStreamSource>((_) => throw StateError('已取消')),
            ]);
      check();
      final local = source.isLocalFile ? File(source.url) : null;
      final String mediaPath;
      final int total;
      final Stream<List<int>> bytes;
      if (local != null) {
        total = await local.length();
        mediaPath = local.path;
        if (p.equals(p.withoutExtension(mediaPath), p.join(dir.path, stem))) {
          staged = local;
        }
        bytes = local.openRead(0, staged == null ? null : 32.clamp(0, total));
      } else {
        final uri = Uri.parse(source.url);
        if (!['https', 'http'].contains(uri.scheme)) {
          throw const FormatException('无效音频流地址');
        }
        final request = http.AbortableRequest('GET', uri, abortTrigger: abort)
          ..headers.addAll(source.headers);
        final response = await _httpClient.send(request).timeout(idleTimeout);
        if (response.statusCode != HttpStatus.ok) {
          await response.stream.listen(null).cancel();
          if (response.statusCode == 401 || response.statusCode == 403) {
            throw HttpException(
                '音源拒绝下载（HTTP ${response.statusCode}），请检查登录状态及章节权限');
          }
          if (const {408, 502, 503, 504}.contains(response.statusCode)) {
            throw TemporarySourceException(response.statusCode);
          }
          throw HttpException('下载失败 (HTTP ${response.statusCode})');
        }
        total = response.contentLength ?? 0;
        mediaPath = uri.path;
        bytes = response.stream;
      }
      check();
      final header = <int>[];
      var received = 0;
      final sink =
          staged == null ? await part.open(mode: FileMode.write) : null;
      try {
        await for (final chunk in bytes.timeout(idleTimeout)) {
          check();
          if (header.length < 32) header.addAll(chunk.take(32 - header.length));
          if (sink != null) {
            await sink.writeFrom(chunk);
            received += chunk.length;
            progress(received, total);
          }
        }
        await sink?.flush();
      } finally {
        await sink?.close();
      }
      if (staged != null) received = total;
      if (received == 0 || (total > 0 && received != total)) {
        throw const FormatException('音频下载不完整');
      }
      final detected = detectAudioExtension(header);
      final prefix = String.fromCharCodes(header).trimLeft().toLowerCase();
      final strict = provider.manifest.playback?.strictAudio == true;
      if ((strict && received < 16) ||
          detected.isEmpty &&
              (strict || prefix.startsWith('<') || prefix.startsWith('{'))) {
        throw const FormatException('未识别到标准音频，请检查音质和登录状态');
      }
      final ext = detected.isNotEmpty
          ? detected
          : _inferExtension(mediaPath,
              fallbackFormat: provider.manifest.playback?.mediaFormat);
      final record = CachedChapterRecord(
          bookKey: job.bookKey,
          qualityId: job.qualityId,
          section: chapter.index + 1,
          durationMs: chapter.durationMs,
          bookTitle: book.title,
          bookSnapshot: book,
          chapterId: chapter.id,
          chapterTitle: chapter.title,
          localPath: '',
          mediaExtension: ext,
          fileSizeBytes: received,
          downloadedAt: DateTime.now());
      final name = cacheName(record, ext);
      final tree = documentTree?.call();
      check();
      final input = staged ?? part;
      String? destination;
      var temporaryFallback = false;
      if (tree != null) {
        try {
          destination = await folders.store(
              tree, input.path, safeName(book.title), name, received);
        } on PlatformException catch (error) {
          // Keep the completed private staging file if the document provider
          // fails. A transient write error must not revoke the user's choice.
          if (error.code == 'access' && onStorageFallback != null) {
            if (documentTree?.call() == tree) await onStorageFallback!();
          } else if (error.code == 'io' && onTemporaryStorageFallback != null) {
            temporaryFallback = true;
          } else {
            rethrow;
          }
        }
      }
      final target = destination ??
          (await input.rename(await _availablePath(dir, name))).path;
      if (_disposed || _jobs[key] != job) {
        await folders.remove(target);
        return;
      }
      _missing.remove(target);
      final saved = record.atPath(target);
      final previous = _records[key];
      _records[key] = saved;
      try {
        await _persist(records: true);
      } catch (_) {
        if (_records[key] == saved) {
          _records.remove(key);
          if (previous != null) _records[key] = previous;
        }
        await folders.remove(target);
        rethrow;
      }
      if (_jobs[key] == job) {
        _jobs.remove(key);
        _tasks.remove(key);
        if (temporaryFallback && !_disposed && documentTree?.call() == tree) {
          onTemporaryStorageFallback!();
        }
      }
    } finally {
      for (final file in [part, if (staged != null) staged]) {
        try {
          if (await file.exists()) await file.delete();
        } on FileSystemException {
          // A retry reuses this staging path.
        }
      }
    }
  }

  Future<void> deleteChapterCache(String bookKey, String chapterId,
          {String? qualityId}) =>
      _removeEntries([_entryKey(bookKey, chapterId, qualityId)]);

  Future<void> deleteBookCache(String bookKey) => _removeEntries({
        for (final entry in _records.entries)
          if (entry.value.bookKey == bookKey) entry.key,
        for (final job in _jobs.values)
          if (job.bookKey == bookKey) job.key,
      });

  Future<void> clearAllCache() =>
      _removeEntries({..._jobs.keys, ..._records.keys});

  Future<void> _removeEntries(Iterable<String> keys) async {
    // A custom root can be a shared folder containing unrelated user files.
    for (final key in keys) {
      _cancel(key);
    }
    try {
      for (final key in keys) {
        final record = _records[key];
        if (record == null) continue;
        await folders.remove(record.localPath);
        _missing.remove(record.localPath);
        if (_records[key] == record) _records.remove(key);
      }
    } finally {
      await _persist(records: true);
      if (!_disposed) notifyListeners();
    }
  }

  static String safeName(String name) {
    final cleaned = name
        .replaceAll(RegExp(r'[\x00-\x1f\\/:*?"<>|]+'), '_')
        .trim()
        .replaceAll(RegExp(r'^[. ]+|[. ]+$'), '');
    final clipped = String.fromCharCodes(cleaned.runes.take(45))
        .replaceAll(RegExp(r'[. ]+$'), '');
    if (clipped.isEmpty) return '未命名';
    if (RegExp(r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
            caseSensitive: false)
        .hasMatch(clipped)) {
      return '_$clipped';
    }
    return clipped;
  }

  String cacheName(CachedChapterRecord record, String extension) {
    final quality = record.qualityId;
    final source = record.bookKey.split('::').first;
    final options = _providerLookup(source)?.manifest.playback?.qualities;
    final label =
        options?.where((q) => q.id == quality).firstOrNull?.label ?? quality;
    final suffix = quality.isEmpty
        ? ''
        : ' [${String.fromCharCodes(safeName(label).runes.take(10))}]';
    final index = record.section > 0
        ? "${record.section.toString().padLeft(4, '0')}_"
        : '';
    return '$index${safeName(record.chapterTitle)}$suffix$extension';
  }

  Future<Directory> _bookDirectory(
      Directory root, String bookKey, String title) async {
    final base = safeName(title);
    final used = <String>{};
    for (final r in _records.values) {
      final parent = p.dirname(r.localPath);
      if (!p.equals(p.dirname(parent), root.path)) continue;
      final name = p.basename(parent);
      if (r.bookKey == bookKey &&
          (name == base || name.startsWith('$base ('))) {
        return Directory(parent).create(recursive: true);
      }
      if (r.bookKey != bookKey) used.add(name.toLowerCase());
    }
    var candidate = base;
    for (var i = 2; used.contains(candidate.toLowerCase()); i++) {
      candidate = '$base ($i)';
    }
    return Directory(p.join(root.path, candidate)).create(recursive: true);
  }

  Future<String> _availablePath(Directory dir, String name) async {
    var candidate = p.join(dir.path, name);
    for (var i = 2;
        await FileSystemEntity.type(candidate, followLinks: false) !=
            FileSystemEntityType.notFound;
        i++) {
      candidate = p.join(
          dir.path, '${p.withoutExtension(name)} ($i)${p.extension(name)}');
    }
    return candidate;
  }

  Future<String> currentCacheDirectoryPath() async {
    return documentTree?.call() ?? (await _cacheRootResolver()).path;
  }

  /// Moves existing cached audio files into [newRoot] and updates persisted records.
  Future<int> migrateCacheTo(Directory newRoot, {String? tree}) async {
    if (_processingQueue || _queue.isNotEmpty) throw StateError('请先完成或取消下载');
    await newRoot.create(recursive: true);
    var moved = 0;
    for (final entry in _records.entries.toList()) {
      final rec = entry.value;
      final old = File(rec.localPath);
      final fromTree = AudioFolders.document(rec.localPath);
      if (!fromTree && !await old.exists()) continue;
      if (tree != null && rec.localPath.startsWith('$tree/')) continue;
      final dir = await _bookDirectory(newRoot, rec.bookKey, rec.bookTitle);
      final name = cacheName(rec, rec.extension);
      if (tree == null && !fromTree && p.equals(old.parent.path, dir.path)) {
        final existing = p.basename(old.path);
        final collision = RegExp('^${RegExp.escape(p.withoutExtension(name))}'
            r' \(\d+\)'
            '${RegExp.escape(p.extension(name))}'
            r'$');
        if (existing == name || collision.hasMatch(existing)) continue;
      }
      final String target;
      if (tree != null) {
        target = await folders.store(tree, rec.localPath,
            safeName(rec.bookTitle), name, rec.fileSizeBytes);
      } else {
        target = await _availablePath(dir, name);
        if (fromTree) {
          await folders.restore(rec.localPath, target, rec.fileSizeBytes);
        } else {
          // Copy through a sibling .part file so an interrupted migration
          // cannot leave a filename that looks complete to the indexer.
          final staged = File('$target.part');
          try {
            final dest = await old.copy(staged.path);
            if (await dest.length() != await old.length()) {
              throw StateError('迁移未完成，原文件已保留');
            }
            await dest.rename(target);
          } finally {
            try {
              if (await staged.exists()) await staged.delete();
            } on FileSystemException {
              // The original remains the source of truth if cleanup fails.
            }
          }
        }
      }
      if (!AudioFolders.document(target)) {
        final stat = await File(target).stat();
        if (stat.type != FileSystemEntityType.file ||
            rec.fileSizeBytes > 0 && stat.size != rec.fileSizeBytes) {
          await folders.remove(target);
          throw StateError('迁移校验失败，原文件已保留');
        }
      }
      if (_records[entry.key] != rec) {
        await folders.remove(target);
        throw StateError('缓存已发生变化');
      }
      _records[entry.key] = rec.atPath(target);
      try {
        await _persist(records: true);
      } catch (_) {
        _records[entry.key] = rec;
        await folders.remove(target);
        rethrow;
      }
      await folders.remove(rec.localPath);
      moved++;
    }
    if (!_disposed) notifyListeners();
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
    if (!AudioFolders.document(record.localPath) && !await srcFile.exists()) {
      throw StateError('缓存文件已不存在：${record.localPath}');
    }
    if (!await targetDir.exists()) {
      await targetDir.create(recursive: true);
    }

    final rawExt = record.extension.replaceFirst('.', '');
    final ext = rawExt.isEmpty ? 'mp3' : rawExt;
    final safeTitle = safeName(record.chapterTitle);
    final sec = sectionNumber ?? (record.section > 0 ? record.section : 1);

    var fileName = '$safeTitle.$ext';
    final tpl = (filenameTemplate ?? '').trim();
    if (tpl.isNotEmpty) {
      fileName = tpl
          .replaceAll('{section:04d}', sec.toString().padLeft(4, '0'))
          .replaceAll('{section}', '$sec')
          .replaceAll('{title}', safeTitle)
          .replaceAll('{ext}', ext);
      fileName = safeName(fileName);
    }

    if (p.extension(fileName).toLowerCase() != '.$ext') {
      fileName = '${p.withoutExtension(fileName)}.$ext';
    }
    var destPath = p.join(targetDir.path, fileName);
    for (var i = 2; await File(destPath).exists(); i++) {
      destPath =
          p.join(targetDir.path, '${p.withoutExtension(fileName)} ($i).$ext');
    }
    if (AudioFolders.document(record.localPath)) {
      await folders.restore(record.localPath, destPath, record.fileSizeBytes);
    } else {
      await srcFile.copy(destPath);
    }
    return destPath;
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
    for (final job in _jobs.values) {
      job.stop();
    }
    _queue.clear();
    super.dispose();
  }
}
