import 'dart:async';
import 'package:echo_shelf/core/storage/audio_folders.dart';
import 'dart:io';

import 'package:echo_shelf/core/download/download_manager.dart';
import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/models/book_playback_settings.dart';
import 'package:echo_shelf/core/models/cached_chapter.dart';
import 'package:echo_shelf/core/models/chapter.dart';
import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:echo_shelf/core/player/audio_engine.dart';
import 'package:echo_shelf/core/player/player_controller.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Documents extends AudioFolders {
  bool denied = false;
  bool unavailable = false;
  final data = <String, List<int>>{};
  @override
  Future<String> store(
      String tree, String source, String folder, String name, int size) async {
    if (denied) throw PlatformException(code: 'access');
    if (unavailable) throw PlatformException(code: 'io');
    final uri = '$tree/document/7';
    final bytes = await File(source).readAsBytes();
    expect(bytes.length, size);
    data[uri] = bytes;
    return uri;
  }

  @override
  Future<void> restore(String source, String target, int size) async {
    await File(target).writeAsBytes(data[source]!);
  }

  @override
  Future<void> remove(String source) async {
    if (data.remove(source) == null) await super.remove(source);
  }
}

class _RestorableProvider extends _StubRemoteProvider {
  @override
  Future<List<AudioChapter>> getChapters(String bookId) async => [
        AudioChapter(
            id: 'first',
            bookId: bookId,
            title: 'one',
            index: 0,
            streamUrl: 'https://example.com/audio/1.mp3')
      ];
}

class _StubRemoteProvider implements AudioSourceProvider {
  int resolveCalls = 0;

  @override
  SourceManifest get manifest => const SourceManifest(
        id: 'stub-remote',
        name: 'StubRemote',
        version: '1.0.0',
        lang: 'zh',
        type: 'api_json',
        description: 'Stub remote provider',
      );

  @override
  Future<List<Audiobook>> browseLatest({int page = 1}) async => const [];

  @override
  Future<List<AudioChapter>> getChapters(String bookId) async => const [];

  @override
  Future<Audiobook> getDetail(String bookId) async =>
      throw UnimplementedError();

  @override
  Future<AudioStreamSource> resolveStream(AudioChapter chapter) async {
    resolveCalls++;
    return AudioStreamSource(
      url: chapter.streamUrl,
      headers: const {'X-Test': '1'},
    );
  }

  @override
  Future<List<Audiobook>> search(String query, {int page = 1}) async =>
      const [];
}

class _RefreshProvider extends _StubRemoteProvider {
  _RefreshProvider(this.chapters);
  final List<AudioChapter> chapters;
  @override
  Future<List<AudioChapter>> getChapters(String bookId) async => chapters;
}

class _StubLocalProvider extends _StubRemoteProvider {
  _StubLocalProvider(this.localPath);

  final String localPath;

  @override
  Future<AudioStreamSource> resolveStream(AudioChapter chapter) async {
    return AudioStreamSource(url: localPath, isLocalFile: true);
  }
}

class _CaptureAudioEngine implements AudioEngine {
  final StreamController<AudioEngineSnapshot> _controller =
      StreamController<AudioEngineSnapshot>.broadcast();

  AudioStreamSource? lastSource;

  @override
  Stream<AudioEngineSnapshot> get stateStream => _controller.stream;

  @override
  void setSkipCallbacks({
    Future<void> Function()? onSkipToNext,
    Future<void> Function()? onSkipToPrevious,
  }) {}

  @override
  Future<void> loadAndPlay(
    AudioStreamSource source, {
    required AudioTrackMeta meta,
    Duration initialPosition = Duration.zero,
    double speed = 1.0,
  }) async {
    lastSource = source;
    _controller.add(
      AudioEngineSnapshot(
        playing: true,
        position: initialPosition,
        duration: meta.duration,
        speed: speed,
      ),
    );
  }

  @override
  Future<void> pause() async {}

  @override
  Future<void> play() async {}

  @override
  Future<void> seek(Duration position) async {}

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

Future<void> _waitForDownloads(DownloadManager manager) async {
  final done = Completer<void>();
  void check() {
    if (!done.isCompleted &&
        !manager.activeTasks.any((task) =>
            task.status == DownloadStatus.queued ||
            task.status == DownloadStatus.downloading)) {
      done.complete();
    }
  }

  manager.addListener(check);
  try {
    check();
    await done.future.timeout(const Duration(seconds: 10));
  } finally {
    manager.removeListener(check);
  }
}

void main() {
  const book = Audiobook(
    id: 'book-1',
    sourceId: 'stub-remote',
    title: '离线测试书籍',
  );
  const ch1 = AudioChapter(
    id: 'ch-1',
    bookId: 'book-1',
    title: '第一章',
    index: 0,
    streamUrl: 'https://example.com/audio/ch1.mp3',
  );
  const chFail = AudioChapter(
    id: 'ch-fail',
    bookId: 'book-1',
    title: '失败章',
    index: 1,
    streamUrl: 'https://example.com/audio/fail.mp3',
  );

  test('retry temporary errors once and requeue failed tasks as a batch',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-retry-');
    addTearDown(() => root.delete(recursive: true));
    final provider = _StubRemoteProvider();
    var attempts = 0;
    final manager = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient: MockClient((request) async {
          attempts++;
          if (attempts == 1) return http.Response('', 503);
          if (attempts <= 3) return http.Response('', 403);
          return http.Response('ID3...', 200);
        }));
    addTearDown(manager.dispose);
    await manager.init();
    await manager.enqueueAll(book, [ch1, chFail]);
    await manager.whenIdle;
    expect(attempts, 3);
    expect(manager.activeTasks.map((t) => t.status),
        everyElement(DownloadStatus.failed));
    await manager.retryFailed();
    await manager.whenIdle;
    expect(attempts, 5);
    expect(manager.allRecords, hasLength(2));
    final record = manager.allRecords.first;
    final file = File(record.localPath);
    expect(manager.isPlayableRecord(record), isTrue);
    file.writeAsStringSync('ID3');
    expect(manager.playableFilePath(record.bookKey, record.chapterId), isNull);
    file.writeAsStringSync('');
    expect(manager.isCached(record.bookKey, record.chapterId), isFalse);
    expect(manager.allRecords, hasLength(2));
    await manager.enqueueChapter(book, ch1);
    await manager.whenIdle;
    expect(manager.isCached(record.bookKey, ch1.id), isTrue);
  });

  test('offline queue waits and auto resumes without retrying failed tasks',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-net-');
    addTearDown(() => root.delete(recursive: true));
    final provider = _StubRemoteProvider();
    var requests = 0;
    final manager = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient: MockClient((request) async {
          requests++;
          return http.Response(
              'ID3...', request.url.path.contains('fail') ? 403 : 200);
        }));
    addTearDown(manager.dispose);
    await manager.init();
    await manager.enqueueChapter(book, chFail);
    await manager.whenIdle;
    manager.setNetwork(connected: false, metered: false);
    await manager.enqueueChapter(book, ch1);
    await manager.whenIdle;
    expect(requests, 1);
    expect(manager.activeTasks.last.status, DownloadStatus.waiting);
    manager.setNetwork(connected: true, metered: true);
    await manager.whenIdle;
    expect(manager.waitingForUnmetered, isTrue);
    expect(requests, 1);
    manager.setNetwork(connected: true, metered: false);
    await manager.whenIdle;
    expect(requests, 2);
    expect(manager.activeTasks.single.status, DownloadStatus.failed);
    expect(manager.allRecords.single.chapterId, ch1.id);
  });

  test('restart on a metered network keeps restored downloads queued',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-metered-');
    addTearDown(() => root.delete(recursive: true));
    final provider = _RestorableProvider();
    var requests = 0;
    var queue = '[]';
    DownloadManager build() => DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        loadRecords: () => [],
        saveRecords: (_) async {},
        loadQueue: () => queue,
        saveQueue: (v) async {
          queue = v;
        },
        httpClient: MockClient((r) async {
          requests++;
          return http.Response('ID3...', 200);
        }));
    final first = build()..setNetwork(connected: false, metered: false);
    await first.init();
    await first.enqueueChapter(
        book, (await provider.getChapters(book.id)).single);
    await first.whenIdle;
    first.dispose();
    final restored = build()..setNetwork(connected: true, metered: true);
    addTearDown(restored.dispose);
    await restored.init();
    await restored.whenIdle;
    expect(requests, 0);
    expect(restored.activeTasks.single.status, DownloadStatus.waiting);
    expect(restored.waitingForUnmetered, isTrue);
    await restored.resumeWaiting();
    await restored.whenIdle;
    expect(requests, 1);
    expect(restored.activeTasks, isEmpty);
  });

  test('offline batch holds remaining chapters until retry', () async {
    final root = await Directory.systemTemp.createTemp('tingyu-hold-');
    addTearDown(() => root.delete(recursive: true));
    final provider = _StubRemoteProvider();
    var offline = true;
    var attempts = 0;
    final manager = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient: MockClient((request) async {
          attempts++;
          if (offline) throw const SocketException('offline');
          return http.Response('ID3...', 200);
        }));
    addTearDown(manager.dispose);
    await manager.init();
    await manager.enqueueAll(book, [
      ch1,
      chFail,
      const AudioChapter(
          id: 'third',
          bookId: 'book-1',
          title: '第三章',
          index: 2,
          streamUrl: 'https://example.com/3.mp3')
    ]);
    await manager.whenIdle;
    expect(manager.activeTasks.last.status, DownloadStatus.waiting);
    expect(manager.activeTasks.last.errorMessage, contains('连续连接失败'));
    expect(attempts, 4);
    offline = false;
    await manager.retryFailed();
    await manager.whenIdle;
    expect(attempts, 7);
    expect(manager.allRecords, hasLength(3));
  });

  test('cancelling during download backoff does not resurrect the job',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-delay-');
    addTearDown(() => root.delete(recursive: true));
    final provider = _StubRemoteProvider();
    var attempts = 0;
    final manager = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient: MockClient((request) async {
          attempts++;
          throw const SocketException('offline');
        }));
    addTearDown(manager.dispose);
    await manager.init();
    final waiting = Completer<void>();
    manager.addListener(() {
      if (!waiting.isCompleted &&
          manager.activeTasks
              .any((t) => t.errorMessage?.contains('正在重试') == true)) {
        waiting.complete();
      }
    });
    await manager.enqueueChapter(book, ch1);
    await waiting.future.timeout(const Duration(seconds: 2));
    await manager.cancelAllTasks();
    await manager.whenIdle;
    expect(manager.activeTasks, isEmpty);
    expect(attempts, 1);
  });

  test('downloads, caches, plays offline without network, and cleans up',
      () async {
    final tempRoot =
        await Directory.systemTemp.createTemp('echo_shelf_dl_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final provider = _StubRemoteProvider();
    var persisted = <CachedChapterRecord>[];

    final payloadBytes = List<int>.generate(2048, (i) => i % 256);
    final mockClient = MockClient.streaming((request, bodyStream) async {
      if (request.url.path.endsWith('fail.mp3')) {
        return http.StreamedResponse(
          Stream.fromIterable([
            [1, 2, 3],
          ]),
          500,
        );
      }
      return http.StreamedResponse(
        Stream.fromIterable([payloadBytes]),
        200,
        contentLength: payloadBytes.length,
      );
    });

    final manager = DownloadManager(
      httpClient: mockClient,
      cacheRootResolver: () async => tempRoot,
      providerLookup: (_) => provider,
      loadRecords: () => persisted,
      saveRecords: (records) async => persisted = records,
    );
    await manager.init();

    await manager.enqueueChapter(book, ch1);
    await _waitForDownloads(manager);

    final bKey = DownloadManager.bookKeyFor(book.sourceId, book.id);
    expect(manager.isCached(bKey, ch1.id), isTrue);
    expect(manager.totalCacheBytes, payloadBytes.length);
    expect(persisted, hasLength(1));

    final cachedPath = manager.cachedFilePath(bKey, ch1.id)!;
    expect(File(cachedPath).existsSync(), isTrue);

    // PlayerController should use the cached local file without calling resolveStream again.
    final resolveCallsBeforePlay = provider.resolveCalls;
    final engine = _CaptureAudioEngine();
    final player = PlayerController(
      engine: engine,
      providerLookup: (_) => provider,
      loadProgress: (_) => null,
      saveProgress: (_, __) async {},
      loadBookSettings: (_) => const BookPlaybackSettings(),
      saveBookSettings: (_, __) async {},
      cachedFileLookup: manager.cachedFilePath,
    );
    await player.playBook(book, [ch1]);
    expect(engine.lastSource?.isLocalFile, isTrue);
    expect(engine.lastSource?.url, cachedPath);
    expect(provider.resolveCalls, resolveCallsBeforePlay);
    player.dispose();

    // Failed download should clean up .part files and mark status failed.
    await manager.enqueueChapter(book, chFail);
    await _waitForDownloads(manager);
    expect(manager.isCached(bKey, chFail.id), isFalse);
    expect(
      manager.taskStateFor(bKey, chFail.id)?.status,
      DownloadStatus.failed,
    );

    // Cleanup removes file from disk and updates persisted records.
    await manager.deleteBookCache(bKey);
    expect(manager.isCached(bKey, ch1.id), isFalse);
    expect(File(cachedPath).existsSync(), isFalse);
    expect(manager.totalCacheBytes, 0);

    // Re-download and verify migration to custom cache dir + templated export.
    await manager.enqueueChapter(book, ch1);
    await _waitForDownloads(manager);
    final customDir =
        await Directory.systemTemp.createTemp('echo_shelf_custom_cache_');
    final exportDir =
        await Directory.systemTemp.createTemp('echo_shelf_export_');
    addTearDown(() async {
      if (await customDir.exists()) await customDir.delete(recursive: true);
      if (await exportDir.exists()) await exportDir.delete(recursive: true);
    });

    final movedCount = await manager.migrateCacheTo(customDir);
    expect(movedCount, 1);
    final migratedPath = manager.cachedFilePath(bKey, ch1.id)!;
    expect(migratedPath.startsWith(customDir.path), isTrue);
    expect(File(migratedPath).existsSync(), isTrue);

    final exportedPath = await manager.exportChapterToDirectory(
      manager.allRecords.first,
      exportDir,
      filenameTemplate: '{section:04d}_{title}.{ext}',
      sectionNumber: 7,
    );
    expect(exportedPath.endsWith('0007_第一章.mp3'), isTrue);
    expect(File(exportedPath).existsSync(), isTrue);

    manager.dispose();
  });

  test('imports provider-produced local decrypted audio into the cache',
      () async {
    final tempRoot =
        await Directory.systemTemp.createTemp('echo_shelf_local_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final decryptedBytes = List<int>.generate(640, (i) => (i * 7 + 3) & 0xFF);
    final sourceFile = File('${tempRoot.path}/chapter.ogg');
    await sourceFile.writeAsBytes(decryptedBytes);

    final provider = _StubLocalProvider(sourceFile.path);
    const book = Audiobook(
      id: 'book-local',
      sourceId: 'stub-remote',
      title: '解密导入测试',
    );
    const chapter = AudioChapter(
      id: 'ch-local',
      bookId: 'book-local',
      title: '解密章',
      index: 0,
    );

    var persisted = <CachedChapterRecord>[];
    final manager = DownloadManager(
      cacheRootResolver: () async => tempRoot,
      providerLookup: (_) => provider,
      loadRecords: () => persisted,
      saveRecords: (records) async => persisted = records,
    );
    await manager.init();

    await manager.enqueueChapter(book, chapter);
    await _waitForDownloads(manager);

    final bookKey = DownloadManager.bookKeyFor(book.sourceId, book.id);
    expect(manager.isCached(bookKey, chapter.id), isTrue);
    final cachedPath = manager.cachedFilePath(bookKey, chapter.id)!;
    expect(cachedPath.endsWith('.ogg'), isTrue);
    expect(await File(cachedPath).readAsBytes(), decryptedBytes);
    expect(persisted, hasLength(1));

    manager.dispose();
  });
  test('different tiers survive restart, export and separate removal',
      () async {
    final dir = await Directory.systemTemp.createTemp('tingyu-tiers-');
    addTearDown(() => dir.delete(recursive: true));
    const item = Audiobook(id: 'one', sourceId: 'demo-api', title: '书');
    const track = AudioChapter(
        id: 'a',
        bookId: 'one',
        title: '第九章',
        index: 8,
        streamUrl: 'https://example.com/unknown.mp3');
    final provider = _StubRemoteProvider();
    var quality = 'standard';
    final payloads = [
      '....ftypM4A .....',
      'OggS.............',
      'fLaC.............'
    ];
    int count = 0;
    var saved = <CachedChapterRecord>[];
    DownloadManager manager() => DownloadManager(
        qualityLookup: (_) => quality,
        cacheRootResolver: () async => dir,
        providerLookup: (_) => provider,
        loadRecords: () => saved,
        saveRecords: (records) async => saved = records
            .map((r) => CachedChapterRecord.fromJson(r.toJson()))
            .toList(),
        httpClient:
            MockClient((_) async => http.Response(payloads[count++], 200)));
    final m = manager();
    await m.init();
    for (final q in ['standard', 'high', 'super']) {
      quality = q;
      await m.enqueueChapter(item, track);
    }
    await _waitForDownloads(m);
    expect(m.activeTasks, isEmpty);
    expect(count, 3);
    m.dispose();
    final n = manager();
    addTearDown(n.dispose);
    await n.init();
    expect(n.allRecords.length, 3);
    for (final pair
        in {'standard': '.m4a', 'high': '.ogg', 'super': '.flac'}.entries) {
      quality = pair.key;
      expect(n.cachedFilePath('demo-api::one', 'a'), endsWith(pair.value));
      await n.enqueueChapter(item, track);
    }
    expect(count, 3);
    final record = n.allRecords.last;
    final dest = await n.exportChapterToDirectory(record, dir,
        filenameTemplate: '{section:04d}_{title}.{ext}');
    expect(dest, endsWith('0009_第九章.flac'));
    await n.deleteChapterCache('demo-api::one', 'a', qualityId: 'high');
    expect(n.isCached('demo-api::one', 'a'), isTrue);
    quality = 'high';
    expect(n.isCached('demo-api::one', 'a'), isFalse);
    expect(n.allRecords.length, 2);
  });

  test('offline playlist never needs the remote provider', () async {
    final dir = await Directory.systemTemp.createTemp('tingyu-offline-');
    addTearDown(() => dir.delete(recursive: true));
    final path = File('${dir.path}/track.ogg')..writeAsStringSync('OggS...');
    final engine = _CaptureAudioEngine();
    final player = PlayerController(
        engine: engine,
        providerLookup: (_) => throw StateError('network'),
        loadBookSettings: (_) => const BookPlaybackSettings(),
        saveBookSettings: (_, __) async {},
        loadProgress: (_) => null,
        saveProgress: (_, __) async {});
    addTearDown(player.dispose);
    await player.playBook(book, [ch1], offlineFiles: {ch1.id: path.path});
    expect(engine.lastSource?.url, path.path);
    expect(player.isPlayingFromCache, isTrue);
    expect(player.offlineOnly, isTrue);
  });

  test('interrupted queue survives restart with original tier and fresh links',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-resume-');
    addTearDown(() => root.delete(recursive: true));
    var queue = '[]';
    var saved = <CachedChapterRecord>[];
    var quality = 'super';
    final provider = _RefreshProvider([ch1, chFail]);
    final pending = Completer<http.StreamedResponse>();
    final started = Completer<void>();
    var restart = false;
    final client = MockClient.streaming((request, _) async {
      if (!restart) {
        started.complete();
        return pending.future;
      }
      return http.StreamedResponse(
          Stream.value('ID3..................'.codeUnits), 200);
    });
    DownloadManager create() => DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        qualityLookup: (_) => quality,
        httpClient: client,
        loadQueue: () => queue,
        saveQueue: (s) async => queue = s,
        loadRecords: () => saved,
        saveRecords: (s) async => saved = s);
    final old = create();
    await old.init();
    await old.enqueueAll(book, [ch1, chFail, ch1]);
    await started.future.timeout(const Duration(seconds: 3));
    expect(queue, isNot(contains('example.com')));
    expect(old.activeTasks, hasLength(2));
    old.dispose();
    pending.complete(http.StreamedResponse(const Stream.empty(), 200));
    restart = true;
    quality = 'standard';
    final next = create();
    addTearDown(next.dispose);
    await next.init();
    await _waitForDownloads(next);
    expect(next.activeTasks, isEmpty);
    expect(saved.map((r) => r.qualityId), ['super', 'super']);
    expect(queue, '[]');
    expect(saved.first.localPath, contains('离线测试书籍'));
    expect(saved.first.localPath, endsWith('0001_第一章 [super].mp3'));
    final other = File('${root.path}/other.txt')..writeAsStringSync('keep');
    await next.clearAllCache();
    expect(other.readAsStringSync(), 'keep');
  });

  test(
      'stalled response times out, next chapter completes and failed task retries',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-timeout-');
    addTearDown(() => root.delete(recursive: true));
    var attempt = 0;
    final stalled = StreamController<List<int>>();
    addTearDown(stalled.close);
    final provider = _StubRemoteProvider();
    final m = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        idleTimeout: const Duration(milliseconds: 100),
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient: MockClient.streaming((request, _) async {
          if (attempt++ == 0) return http.StreamedResponse(stalled.stream, 200);
          if (attempt == 2) throw TimeoutException('still offline');
          return http.StreamedResponse(Stream.value('ID3...'.codeUnits), 200);
        }));
    addTearDown(m.dispose);
    await m.init();
    await m.enqueueAll(book, [ch1, chFail]);
    await _waitForDownloads(m);
    expect(m.activeTasks.single.errorMessage, contains('超时'));
    expect(m.allRecords.single.chapterId, chFail.id);
    await m.retry(m.activeTasks.single);
    await _waitForDownloads(m);
    expect(m.allRecords, hasLength(2));
    expect(
        root.listSync(recursive: true).where((e) => e.path.endsWith('.part')),
        isEmpty);
  });

  test('cancel active and queued downloads without resurrecting tasks',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-cancel-');
    addTearDown(() => root.delete(recursive: true));
    final provider = _StubRemoteProvider();
    final stream = StreamController<List<int>>();
    final progress = Completer<void>();
    final finished = Completer<void>();
    stream.onCancel = () => finished.complete();
    final m = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient: MockClient.streaming((req, _) async {
          stream.add([1, 2, 3]);
          return http.StreamedResponse(stream.stream, 200, contentLength: 6);
        }));
    addTearDown(m.dispose);
    m.addListener(() {
      if (!progress.isCompleted && m.activeTasks.firstOrNull?.progress == 0.5) {
        progress.complete();
      }
    });
    await m.init();
    await m.enqueueAll(book, [ch1, chFail]);
    await progress.future.timeout(const Duration(seconds: 3));
    await m.cancel(m.activeTasks.last);
    await m.cancel(m.activeTasks.single);
    stream.add([4, 5, 6]);
    await finished.future.timeout(const Duration(seconds: 3));
    await stream.close();
    await m.whenIdle.timeout(const Duration(seconds: 3));
    expect(root.listSync(recursive: true).whereType<File>(), isEmpty);
    expect(m.activeTasks, isEmpty);
    expect(m.allRecords, isEmpty);
    expect(provider.resolveCalls, 1);
  });

  test('same titles do not overwrite, legacy migration preserves other files',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-names-');
    addTearDown(() => root.delete(recursive: true));
    final old = File('${root.path}/legacy.mp3')..writeAsStringSync('ID3legacy');
    final existing = File('${root.path}/同名/0001_第一章.mp3')
      ..createSync(recursive: true)
      ..writeAsStringSync('untouched');
    final oldRecord = CachedChapterRecord(
        bookKey: 'stub-remote::book-1',
        bookTitle: '同名',
        chapterId: 'one',
        chapterTitle: '第一章',
        section: 1,
        localPath: old.path,
        fileSizeBytes: 9,
        downloadedAt: DateTime.now());
    var saved = [oldRecord];
    final provider = _StubRemoteProvider();
    final m = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        loadRecords: () => saved,
        saveRecords: (s) async => saved = s,
        httpClient: MockClient((r) async => http.Response('ID3new', 200)));
    addTearDown(m.dispose);
    await m.init();
    expect(await m.migrateCacheTo(root), 1);
    expect(await m.migrateCacheTo(root), 0);
    expect(File(saved.single.localPath).readAsStringSync(), 'ID3legacy');
    expect(saved.single.localPath, endsWith('0001_第一章 (2).mp3'));
    expect(old.existsSync(), isFalse);
    await m.enqueueChapter(
        const Audiobook(id: 'book-1', sourceId: 'stub-remote', title: '同名'),
        ch1);
    await m.enqueueChapter(
        const Audiobook(id: 'book-2', sourceId: 'stub-remote', title: '同名'),
        ch1);
    await _waitForDownloads(m);
    expect(m.allRecords.map((r) => r.localPath).toSet(), hasLength(3));
    expect(m.allRecords.last.localPath, contains('同名 (2)'));
    expect(m.allRecords[1].localPath, endsWith('第一章 (3).mp3'));
    expect(DownloadManager.safeName('../书名:上下册'), '_书名_上下册');
    await m.clearAllCache();
    expect(existing.readAsStringSync(), 'untouched');
  });

  test('lost folder permission keeps the completed chapter in private storage',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-revoked-');
    addTearDown(() => root.delete(recursive: true));
    final docs = _Documents()..denied = true;
    String? tree = 'content://storage/tree/books';
    final provider = _StubRemoteProvider();
    final manager = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        folders: docs,
        documentTree: () => tree,
        onStorageFallback: () async {
          tree = null;
        },
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient:
            MockClient((_) async => http.Response('ID3...sample', 200)));
    addTearDown(manager.dispose);
    await manager.init();
    await manager.enqueueChapter(book, ch1);
    await manager.whenIdle.timeout(const Duration(seconds: 3));
    expect(tree, isNull);
    expect(provider.resolveCalls, 1);
    expect(File(manager.allRecords.single.localPath).readAsStringSync(),
        'ID3...sample');
  });

  test(
      'a temporary document write failure preserves the download and folder, then migrates without fetching again',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-provider-');
    addTearDown(() => root.delete(recursive: true));
    final docs = _Documents()..unavailable = true;
    const tree = 'content://storage/tree/books';
    final provider = _StubRemoteProvider();
    var notices = 0;
    final manager = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        folders: docs,
        documentTree: () => tree,
        onStorageFallback: () async => fail('the grant is still valid'),
        onTemporaryStorageFallback: () => notices++,
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient:
            MockClient((_) async => http.Response('ID3...sample', 200)));
    addTearDown(manager.dispose);
    await manager.init();
    await manager.enqueueChapter(book, ch1);
    await manager.whenIdle;
    expect(notices, 1);
    expect(manager.activeTasks, isEmpty);
    final local = File(manager.allRecords.single.localPath);
    expect(await local.readAsString(), 'ID3...sample');
    docs.unavailable = false;
    expect(await manager.migrateCacheTo(root, tree: tree), 1);
    expect(manager.allRecords.single.localPath, startsWith('$tree/'));
    expect(await local.exists(), isFalse);
    expect(String.fromCharCodes(docs.data.values.single), 'ID3...sample');
    expect(provider.resolveCalls, 1);
  });

  test('source rejection does not clear folder permission and can be retried',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-retry-');
    addTearDown(() => root.delete(recursive: true));
    final docs = _Documents();
    final provider = _StubRemoteProvider();
    var rejected = true;
    final manager = DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        folders: docs,
        documentTree: () => 'content://storage/tree/books',
        onStorageFallback: () async => fail('not a storage failure'),
        onTemporaryStorageFallback: () => fail('no partial cache'),
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient: MockClient((_) async => rejected
            ? http.Response('forbidden', 403)
            : http.Response('ID3...sample', 200)));
    addTearDown(manager.dispose);
    await manager.init();
    await manager.enqueueChapter(book, ch1);
    await manager.whenIdle;
    final failed = manager.activeTasks.single;
    expect(failed.errorMessage, contains('音源拒绝下载（HTTP 403）'));
    expect(manager.allRecords, isEmpty);
    rejected = false;
    await manager.retry(failed);
    await manager.whenIdle;
    expect(manager.activeTasks, isEmpty);
    expect(manager.allRecords.single.localPath, docs.data.keys.single);
  });

  test('document folder cache survives restart and returns to private storage',
      () async {
    final root = await Directory.systemTemp.createTemp('tingyu-saf-');
    addTearDown(() => root.delete(recursive: true));
    final docs = _Documents();
    final provider = _StubRemoteProvider();
    var saved = <CachedChapterRecord>[];
    DownloadManager create() => DownloadManager(
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        folders: docs,
        documentTree: () => 'content://storage/tree/primary%3A听书',
        loadRecords: () => saved,
        saveRecords: (r) async => saved =
            r.map((e) => CachedChapterRecord.fromJson(e.toJson())).toList(),
        httpClient:
            MockClient((_) async => http.Response('ID3...sample', 200)));
    final m = create();
    await m.init();
    await m.enqueueChapter(book, ch1);
    await _waitForDownloads(m);
    m.dispose();
    final n = create();
    addTearDown(n.dispose);
    await n.init();
    expect(saved.single.extension, '.mp3');
    expect(
        n.cachedFilePath(saved.single.bookKey, ch1.id), docs.data.keys.single);
    final path = docs.data.keys.single;
    n.unavailable(path);
    expect(n.isCached(saved.single.bookKey, ch1.id), isFalse);
    n.reauthorized('content://storage/tree/primary%3A听书');
    expect(n.isCached(saved.single.bookKey, ch1.id), isTrue);
    expect(await n.migrateCacheTo(root), 1);
    expect(docs.data, isEmpty);
    expect(File(saved.single.localPath).readAsStringSync(), 'ID3...sample');
    expect(saved.single.localPath, endsWith('第一章.mp3'));
  });
}
