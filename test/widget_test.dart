import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:echo_shelf/app/app_controller.dart';
import 'package:echo_shelf/app/echo_shelf_app.dart';
import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/models/chapter.dart';
import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:echo_shelf/core/player/audio_engine.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:echo_shelf/core/storage/audio_folders.dart';
import 'package:echo_shelf/core/storage/local_folder_picker.dart';
import 'package:echo_shelf/core/theme/archive_wave_shelf.dart';
import 'package:echo_shelf/core/theme/book_cover_card.dart';
import 'package:echo_shelf/core/theme/glass_surface.dart';
import 'package:echo_shelf/core/update/update_service.dart';
import 'package:echo_shelf/features/book_detail/book_detail_page.dart';
import 'package:echo_shelf/features/downloads/downloads_page.dart';
import 'package:echo_shelf/features/history/history_page.dart';
import 'package:echo_shelf/features/player/full_player_page.dart';
import 'package:echo_shelf/features/settings/settings_page.dart';
import 'package:echo_shelf/features/sources/source_config_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAudioEngine implements AudioEngine {
  Duration? lastSeek;
  AudioStreamSource? loaded;
  AudioTrackMeta? track;
  Duration? startedAt;
  final StreamController<AudioEngineSnapshot> _controller =
      StreamController<AudioEngineSnapshot>.broadcast();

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
    loaded = source;
    track = meta;
    startedAt = initialPosition;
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
  Future<void> play() async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
  }

  @override
  Future<void> setSpeed(double speed) async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _DelayedBook implements AudioSourceProvider {
  final first = Completer<AudioStreamSource>();
  static const book =
      Audiobook(id: 'slow', sourceId: 'demo-api', title: '海边的故事');
  @override
  SourceManifest get manifest => const SourceManifest(
      id: 'demo-api',
      name: '听书',
      version: '1',
      lang: 'zh',
      type: 'local',
      description: '测试');
  @override
  Future<Audiobook> getDetail(String bookId) async => book;
  @override
  Future<List<AudioChapter>> getChapters(String bookId) async => List.generate(
      80,
      (i) => AudioChapter(
          id: 'c$i',
          bookId: bookId,
          title: '海岸故事 ${i + 1}',
          index: i,
          durationMs: 100000));
  @override
  Future<AudioStreamSource> resolveStream(AudioChapter chapter) async =>
      chapter.index == 0
          ? first.future
          : const AudioStreamSource(url: 'https://example.com/chapter.mp3');
  @override
  Future<List<Audiobook>> browseLatest({int page = 1}) async => [];
  @override
  Future<List<Audiobook>> search(String query, {int page = 1}) async => [];
}

class _FolderPicker extends LocalFolderPickerService {
  String? picked;
  bool denied = false;
  @override
  Future<void> requireAudioAccess() async {
    if (denied) throw StateError('权限被拒绝');
  }

  @override
  Future<String?> pickAudioDirectory({String dialogTitle = ''}) async => picked;
}

class _TestFolders extends AudioFolders {
  @override
  Future<void> check(String tree) async {
    if (tree.endsWith('slow')) throw TimeoutException('busy');
    if (tree.endsWith('denied')) throw StateError('不可写');
  }
}

void main() {
  test(
      'downloads restore narrator, duration and local media art without a shelf or source',
      () async {
    final root =
        await Directory.systemTemp.createTemp('tingyu-art-integration-');
    addTearDown(() => root.delete(recursive: true));
    final audio = File('${root.path}/01.mp3')..writeAsStringSync('ID3...');
    SharedPreferences.setMockInitialValues({
      'echo_cached_chapters_v1': jsonEncode([
        {
          'bookKey': 'demo::1',
          'bookTitle': '旧标题',
          'chapterId': 'a',
          'chapterTitle': '第一章',
          'fileSizeBytes': 6,
          'section': 1,
          'durationMs': 92000,
          'localPath': audio.path
        }
      ])
    });
    var calls = 0;
    AppController create(_TestAudioEngine engine) => AppController(
        autoSyncOnInit: false,
        audioEngine: engine,
        cacheRootResolver: () async => root,
        httpClient: MockClient((request) async {
          calls++;
          return http.Response.bytes(
              base64Decode(
                  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII='),
              200);
        }));
    final first = create(_TestAudioEngine());
    await first.init();
    await first.bookAssets.remember(
        const Audiobook(
            id: '1',
            sourceId: 'demo',
            title: '长夜',
            author: '作家',
            narrator: '主播',
            description: '本地简介',
            coverUrl: 'https://example.org/1.png'),
        detail: true);
    await first.bookAssets.trim(clear: true);
    first.dispose();
    final engine = _TestAudioEngine();
    final app = create(engine);
    addTearDown(app.dispose);
    await app.init();
    app.downloads.setNetwork(connected: false, metered: false);
    final record = app.downloads.allRecords.single;
    expect(app.cachedBook(record).description, '本地简介');
    await app.playOffline(record);
    expect(engine.track?.album, '长夜');
    expect(engine.track?.artist, '主播');
    expect(engine.track?.duration.inMilliseconds, 92000);
    expect(engine.track?.artUri, startsWith('file:'));
    expect(File.fromUri(Uri.parse(engine.track!.artUri)).existsSync(), isTrue);
    expect(calls, 1);
  });

  test('a temporary document provider timeout keeps the selected folder',
      () async {
    const uri = 'content://storage/tree/slow';
    SharedPreferences.setMockInitialValues({'echo_custom_cache_dir_v1': uri});
    final app = AppController(
        audioEngine: _TestAudioEngine(),
        autoSyncOnInit: false,
        folders: _TestFolders());
    addTearDown(app.dispose);
    await app.init();
    expect(app.documentTree, uri);
    expect(app.storageNotice, contains('保留原位置'));
    expect(
        (await SharedPreferences.getInstance())
            .getString('echo_custom_cache_dir_v1'),
        uri);
  });

  testWidgets(
      'source configuration respects insets and drags down without saving',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 18);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('tingyu-modal-');
    addTearDown(() => root.deleteSync(recursive: true));
    final app = AppController(
        audioEngine: _TestAudioEngine(),
        cacheRootResolver: () async => root,
        autoSyncOnInit: false);
    addTearDown(app.dispose);
    await app.init();
    final source = SourceManifest.fromJson({
      'id': 'sheet',
      'name': '示例音源',
      'version': '1',
      'type': 'api_json',
      'baseUrl': 'https://example.org',
      'auth': {
        'fields': [
          for (var i = 0; i < 8; i++) {'key': 'f$i', 'label': '选项$i'}
        ]
      },
      'rules': {
        'latest': {'path': '/list', 'itemsPath': 'books'}
      }
    });
    await app.installSource(source);
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (ctx) => TextButton(
                    onPressed: () => showSourceConfigSheet(ctx, app, source),
                    child: const Text('打开配置'))))));
    Future<void> open() async {
      await tester.tap(find.text('打开配置'));
      await tester.pumpAndSettle();
    }

    final grip = find.byKey(const ValueKey('source-config-grip'));
    final close = find.byTooltip('关闭音源配置');
    await open();
    expect(tester.getTopLeft(grip).dy, greaterThan(150));
    await tester.enterText(find.byType(TextField).first, '未保存');
    tester.view.viewInsets = const FakeViewPadding(bottom: 272);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(close).dy, greaterThan(48));
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(close);
    await tester.pumpAndSettle();
    expect(await app.readSourceConfig(source.id), isEmpty);
    await open();
    await tester.dragFrom(tester.getCenter(grip), const Offset(0, 410));
    await tester.pumpAndSettle();
    expect(grip, findsNothing);
    await open();
    await tester.drag(find.byType(TextField).first, const Offset(0, 285));
    await tester.pumpAndSettle();
    expect(close, findsNothing);
  });

  testWidgets('cached detail plays before a stalled network request finishes',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('tingyu-slow-');
    addTearDown(() => root.deleteSync(recursive: true));
    final audio = File('${root.path}/local.mp3')..writeAsStringSync('ID3...');
    SharedPreferences.setMockInitialValues({
      'echo_cached_chapters_v1': jsonEncode([
        {
          'bookKey': 'slow::b',
          'bookTitle': '断网演示',
          'chapterId': 'c',
          'chapterTitle': '缓存章节',
          'section': 9,
          'fileSizeBytes': 6,
          'localPath': audio.path
        }
      ])
    });
    final pending = Completer<http.Response>();
    final requests = <Uri>[];
    final engine = _TestAudioEngine();
    final app = AppController(
        audioEngine: engine,
        cacheRootResolver: () async => root,
        autoSyncOnInit: false,
        httpClient: MockClient((r) async {
          requests.add(r.url);
          return pending.future;
        }));
    addTearDown(app.dispose);
    await app.init();
    await app.installSource(SourceManifest.fromJson({
      'id': 'slow',
      'name': '慢速源',
      'version': '1',
      'type': 'api_json',
      'baseUrl': 'https://example.org',
      'rules': {
        'detail': {'path': '/detail/{bookId}'},
        'chapters': {'path': '/chapters/{bookId}'}
      }
    }));
    await tester.pumpWidget(MaterialApp(
        home: BookDetailPage(
            controller: app,
            book: const Audiobook(id: 'b', sourceId: 'slow', title: '断网演示'))));
    await tester.pump(const Duration(milliseconds: 100));
    expect(requests.single.path, '/detail/b');
    await tester.tap(find.text('播放离线章节'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(engine.loaded?.url, audio.path);
    expect(app.player.offlineOnly, true);
    expect(app.player.currentChapter?.index, 8);
    pending.completeError(const SocketException('offline'));
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsOneWidget);
    expect(requests, hasLength(1));
    expect(app.player.errorMessage, isNull);
  });

  testWidgets('cached-only catalog plays locally after online catalog loaded',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 680);
    addTearDown(tester.view.reset);
    final root = Directory.systemTemp.createTempSync('tingyu-cache-mode-');
    addTearDown(() => root.deleteSync(recursive: true));
    final audio = File('${root.path}/cached.mp3')..writeAsStringSync('ID3...');
    SharedPreferences.setMockInitialValues({
      'echo_cached_chapters_v1': jsonEncode([
        {
          'bookKey': 'online::b',
          'bookTitle': '目录切换',
          'chapterId': 'c2',
          'chapterTitle': '第二章',
          'section': 2,
          'fileSizeBytes': 6,
          'localPath': audio.path,
        }
      ])
    });
    final engine = _TestAudioEngine();
    var requests = 0;
    final app = AppController(
        audioEngine: engine,
        autoSyncOnInit: false,
        cacheRootResolver: () async => root,
        httpClient: MockClient((r) async {
          requests++;
          return http.Response.bytes(
              utf8.encode(jsonEncode({
                'items': [
                  {'id': 'c1', 'title': '第一章'},
                  {'id': 'c2', 'title': '第二章'}
                ]
              })),
              200);
        }));
    addTearDown(app.dispose);
    await app.init();
    await app.installSource(SourceManifest.fromJson({
      'id': 'online',
      'name': '目录测试',
      'type': 'api_json',
      'version': '1',
      'baseUrl': 'https://example.org',
      'rules': {
        'chapters': {'path': '/chapters/{bookId}', 'itemsPath': 'items'}
      }
    }));
    await tester.pumpWidget(MaterialApp(
        home: BookDetailPage(
            controller: app,
            book:
                const Audiobook(id: 'b', sourceId: 'online', title: '目录切换'))));
    await tester.pumpAndSettle();
    expect(find.text('章节目录 (2)'), findsOneWidget);
    await tester.ensureVisible(find.text('仅看缓存'));
    await tester.tap(find.text('仅看缓存'));
    await tester.pumpAndSettle();
    expect(find.text('已缓存目录 (1)'), findsOneWidget);
    expect(requests, 1);
    await tester.tap(find.text('完整目录'));
    await tester.pumpAndSettle();
    expect(find.text('章节目录 (2)'), findsOneWidget);
    expect(requests, 2);
    await tester.tap(find.text('仅看缓存'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('播放离线章节'));
    await tester.tap(find.text('播放离线章节'));
    await tester.pumpAndSettle();
    expect(app.player.offlineOnly, isTrue);
    expect(engine.loaded?.url, audio.path);
    expect(app.player.currentChapter?.index, 1);
    expect(requests, 2);
  });

  testWidgets(
      'shelf swipe and long press remove a single source and undo in order',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('tingyu-shelf-');
    addTearDown(() => root.deleteSync(recursive: true));
    final app = AppController(
        audioEngine: _TestAudioEngine(),
        cacheRootResolver: () async => root,
        autoSyncOnInit: false);
    await app.init();
    addTearDown(app.dispose);
    const a = Audiobook(id: 'same', sourceId: 'one', title: '第一本');
    const b = Audiobook(id: 'same', sourceId: 'two', title: '第二本');
    await app.addBooksToBookshelf([b, a]);
    await app.setBookshelfViewMode('list');
    await tester.pumpWidget(EchoShelfApp(controller: app));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书架'));
    await tester.pumpAndSettle();
    await tester.drag(find.text('第二本'), const Offset(-620, 0));
    await tester.pumpAndSettle();
    expect(app.bookshelf.map((it) => it.sourceId), ['one']);
    expect(await app.removeShelfBook(b), isNull);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(app.bookshelf.map((it) => it.sourceId), ['one', 'two']);
    await app.restoreShelfBook(b, 0);
    expect(app.bookshelf.length, 2);
    await app.setBookshelfViewMode('grid');
    await tester.pumpAndSettle();
    await tester.longPress(find.byType(BookCoverGridTile).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('移出书架'));
    await tester.pumpAndSettle();
    expect(app.bookshelf.single.sourceId, 'two');
    await app.setBookshelfViewMode('wave');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('管理 · 第二本').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('移出书架'));
    await tester.pumpAndSettle();
    expect(app.bookshelf, isEmpty);
    expect(find.text('书架还是空的'), findsOneWidget);
    await tester.tap(find.text('撤销'));
    await tester.pumpAndSettle();
    expect(app.bookshelf.single.sourceId, 'two');
  });

  testWidgets('personal feeds are opt-in, refresh on login and clear on logout',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final root = Directory.systemTemp.createTempSync('tingyu-personal-');
    addTearDown(() => root.deleteSync(recursive: true));
    final urls = <String>[];
    final app = AppController(
        audioEngine: _TestAudioEngine(),
        cacheRootResolver: () async => root,
        autoSyncOnInit: false,
        httpClient: MockClient((r) async {
          urls.add(r.url.path);
          return http.Response.bytes(
              utf8.encode(jsonEncode({
                'items': [
                  {
                    'key': '42',
                    'name': r.url.path == '/collection' ? '我的云端藏书' : '公开书目'
                  }
                ]
              })),
              200);
        }));
    addTearDown(app.dispose);
    await app.init();
    final manifest = SourceManifest.fromJson({
      'id': 'personal',
      'name': '测试音源',
      'version': '1.0.0',
      'type': 'api_json',
      'baseUrl': 'https://example.org',
      'auth': {
        'fields': [
          {'key': 'cookie', 'label': '账号', 'required': true}
        ]
      },
      'rules': {
        for (final key in ['latest', 'collection', 'recent'])
          key: {
            'path': '/$key',
            'requiresAuth': key != 'latest',
            'itemsPath': 'items',
            'fields': {'id': 'key', if (key != 'recent') 'title': 'name'}
          }
      }
    });
    await app.installSource(manifest);
    await tester.pumpWidget(EchoShelfApp(controller: app));
    await tester.pumpAndSettle();
    expect(urls, ['/latest']);
    expect(find.text('个人'), findsNothing);
    await tester.tap(find.text('书架'));
    await tester.pumpAndSettle();
    expect(find.text('最近收听'), findsNothing);
    await tester.tap(find.text('我的收藏'));
    await tester.pumpAndSettle();
    expect(find.text('登录'), findsOneWidget);
    expect(urls, ['/latest']);
    await app.saveSourceConfig('personal', {'cookie': 'fixture'});
    await tester.pumpAndSettle();
    expect(urls, ['/latest', '/collection']);
    expect(find.text('我的云端藏书'), findsWidgets);
    await app.logoutSource(manifest);
    await tester.pumpAndSettle();
    expect(find.text('我的云端藏书'), findsNothing);
    expect(find.text('登录'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('发现'));
    await tester.pumpAndSettle();
    expect(find.text('公开书目'), findsWidgets);
  });

  testWidgets(
      'offline shelf resumes without its source and skips missing or duplicate files',
      (tester) async {
    final root = Directory.systemTemp.createTempSync('tingyu-offline-');
    addTearDown(() => root.deleteSync(recursive: true));
    const book = Audiobook(id: 'b', sourceId: 'sample', title: '缓存藏书');
    final files = [
      for (final id in ['4A', '2A', '2B', '1A', '3A'])
        File('${root.path}/$id.mp3')..writeAsStringSync('ID3...')
    ];
    SharedPreferences.setMockInitialValues({
      'echo_playback_history_v1': jsonEncode([
        {
          'book': book.toJson(),
          'chapterId': '2',
          'chapterIndex': 1,
          'chapterTitle': '第二章 · 归途',
          'positionMs': 8500,
          'playedAt': '2026-01-01T08:00:00'
        }
      ]),
      'echo_book_progress_sample::b':
          jsonEncode({'bookId': 'b', 'chapterId': '2', 'positionMs': 8500}),
      'echo_cached_chapters_v1': jsonEncode([
        for (final (i, id) in ['4A', '2A', '2B', '1A', '3A'].indexed)
          {
            'bookKey': 'sample::b',
            'bookTitle': book.title,
            'chapterId': id[0],
            'chapterTitle': '章节${id[0]}',
            'qualityId': id[1],
            'section': int.parse(id[0]),
            'localPath': files[i].path,
            'fileSizeBytes': 6,
            'downloadedAt': '2026-01-0${i + 1}T08:00:00'
          }
      ])
    });
    final engine = _TestAudioEngine();
    final requests = <Uri>[];
    final app = AppController(
        audioEngine: engine,
        cacheRootResolver: () async => root,
        autoSyncOnInit: false,
        httpClient: MockClient((r) async {
          requests.add(r.url);
          throw const SocketException('offline');
        }));
    addTearDown(app.dispose);
    await app.init();
    files.last.deleteSync();
    expect(app.offlineChapters(book).map((e) => e.index), [0, 1, 3]);
    expect(app.offlineChapters(book, quality: 'A')[1].streamUrl, files[1].path);
    expect(app.downloads.playableFilePath('sample::b', '2'), files[2].path);
    await tester.pumpWidget(
        MaterialApp(home: BookDetailPage(controller: app, book: book)));
    await tester.pumpAndSettle();
    expect(find.text('已缓存目录 (3)'), findsOneWidget);
    await app.toggleBookshelf(book);
    await tester.pumpWidget(EchoShelfApp(controller: app));
    await tester.pumpAndSettle();
    expect(find.text('听已缓存的书'), findsOneWidget);
    await tester.tap(find.text('书架').last);
    await tester.pumpAndSettle();
    const playLabel = '播放 · 缓存藏书';
    expect(
        find.descendant(
            of: find.byType(ArchiveWaveShelf),
            matching: find.byTooltip(playLabel)),
        findsNothing);
    final resume = find.byTooltip('继续收听 · 缓存藏书');
    expect(find.text('00:08'), findsWidgets);
    expect(find.descendant(of: resume, matching: find.byType(BookCoverImage)),
        findsOneWidget);
    expect(tester.getSize(resume), const Size(54, 72));
    await tester.tap(resume);
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsOneWidget);
    expect(find.byType(BookDetailPage, skipOffstage: false), findsNothing);
    expect(engine.loaded?.isLocalFile, true);
    expect(engine.loaded?.url, files[2].path);
    expect(engine.startedAt, const Duration(milliseconds: 8500));
    await app.player.skipToNext();
    await tester.pump();
    expect(engine.loaded?.url, files[0].path);
    expect(engine.startedAt, Duration.zero);
    expect(app.player.currentChapter?.index, 3);
    expect(requests, isEmpty);
  });

  test('one broken subscription does not interrupt others or erase their cache',
      () async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('tingyu-repo-');
    addTearDown(() => dir.deleteSync(recursive: true));
    var fail = false;
    final controller = AppController(
        autoSyncOnInit: false,
        audioEngine: _TestAudioEngine(),
        cacheRootResolver: () async => dir,
        httpClient: MockClient((request) async {
          if (fail || request.url.host == 'bad.example') {
            return http.Response('unavailable', 503);
          }
          return http.Response(
              jsonEncode({
                'schemaVersion': 1,
                'sources': [
                  {
                    'id': 'demo',
                    'name': 'Demo',
                    'version': '1.0.0',
                    'type': 'rss'
                  }
                ]
              }),
              200);
        }));
    addTearDown(controller.dispose);
    await controller.init();
    await controller.addRepo('https://bad.example/index.json');
    await controller.addRepo('https://ok.example/index.json');
    expect(controller.syncError, isNotNull);
    final item = controller.catalogSources.single;
    await controller.installSource(item);
    await controller
        .saveSourceConfig(item.id, {'feedUrl': 'https://example.org/feed.xml'});
    fail = true;
    await controller.refreshRepos();
    expect(controller.catalogSources.single, same(item));
    await controller.removeRepo('https://ok.example/index.json');
    expect(controller.providerFor(item.id), isNotNull);
    await controller.uninstallSource(item.id);
    expect(await controller.readSourceConfig(item.id), isEmpty);
    expect(controller.providerFor(item.id), isNull);
  });

  testWidgets(
      'discovery restores chart period and ignores a late category response',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('tingyu-discover-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final slow = Completer<http.Response>();
    final urls = <Uri>[];
    http.Response book(String title) => http.Response.bytes(
        utf8.encode(jsonEncode({
          'list': [
            {'id': title, 'title': title}
          ]
        })),
        200);
    final controller = AppController(
      audioEngine: _TestAudioEngine(),
      cacheRootResolver: () async => dir,
      autoSyncOnInit: false,
      httpClient: MockClient((request) async {
        final url = request.url;
        urls.add(url);
        if (url.path == '/slow') return slow.future;
        return book(
            url.queryParameters['q'] ?? '第${url.queryParameters['p']}期');
      }),
    );
    addTearDown(controller.dispose);
    await controller.init();
    await controller.installSource(SourceManifest.fromJson({
      'id': 'books',
      'name': '听书馆',
      'version': '1.1.0',
      'type': 'api_json',
      'baseUrl': 'https://example.org',
      'rules': {
        'search': {'path': '/search?q={query}', 'itemsPath': 'list'},
        'categories': [
          {
            'id': 'stories',
            'title': '故事',
            'action': {'path': '/slow', 'itemsPath': 'list'}
          },
          {'id': 'history', 'title': '历史', 'query': '中国史'},
        ],
        'rankings': [
          for (final title in ['飙升榜', '完结榜'])
            {
              'id': title,
              'title': title,
              'periods': {'1': '周榜', '2': '月榜'},
              'action': {
                'path': '/list?id={id}&p={period}',
                'itemsPath': 'list'
              }
            },
        ]
      }
    }));
    await tester.pumpWidget(EchoShelfApp(controller: controller));
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.tap(find.text(label).first);
      await tester.pumpAndSettle();
    }

    expect(urls.single.queryParameters['id'], '飙升榜');
    await tap('月榜');
    await tester.tap(find.byTooltip('切换榜单'));
    await tester.pumpAndSettle();
    await tap('完结榜');
    expect(urls.last.queryParameters, {'id': '完结榜', 'p': '2'});
    await tap('分类');
    await tester.tap(find.text('故事'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(urls.last.path, '/slow');
    await tester.tap(find.text('分类'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tap('历史');
    slow.complete(book('过期书目'));
    await tester.pumpAndSettle();
    expect(find.text('中国史'), findsWidgets);
    expect(find.text('过期书目'), findsNothing);
    await tap('退出分类');
    expect(find.text('第2期'), findsWidgets);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '读书');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('搜索结果'), findsOneWidget);
    expect(urls.last.queryParameters['q'], '读书');
    await tester.tap(find.byTooltip('关闭搜索'));
    await tester.pumpAndSettle();
    expect(urls.last.queryParameters, {'id': '完结榜', 'p': '2'});
    expect(find.text('第2期'), findsWidgets);
  });

  testWidgets(
      'settings separate playback, cache and local books on a narrow screen',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = Directory.systemTemp.createTempSync('tingyu-settings-');
    addTearDown(() => root.deleteSync(recursive: true));
    final picker = _FolderPicker();
    final app = AppController(
        audioEngine: _TestAudioEngine(),
        autoSyncOnInit: false,
        folderPicker: picker,
        folders: _TestFolders());
    addTearDown(app.dispose);
    await app.init();
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(1.5)),
          child: child!),
      home: Scaffold(body: SettingsPage(controller: app)),
    ));
    await tester.pumpAndSettle();
    Future<void> open(String label) async {
      final target = find.text(label);
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    Future<void> back() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await open('播放设置');
    expect(find.text('自选文件夹'), findsNothing);
    await tester.tap(find.text('10 秒').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('60 秒').last);
    await tester.pumpAndSettle();
    expect(app.player.rewindSeconds, 10);
    expect(app.player.forwardSeconds, 60);
    await back();
    expect(find.text('快退 10 秒 · 快进 60 秒'), findsOneWidget);
    await open('离线缓存');
    await open('缓存位置');
    expect(find.text('每次快进'), findsNothing);
    expect(find.text('开始听书'), findsNothing);
    picker.picked = 'content://storage/tree/primary%3ADocuments%2FBooks';
    await open('自选文件夹');
    await back();
    expect(app.customCacheDir, picker.picked);
    await back();
    await open('本地有声书');
    picker.picked = null;
    await open('添加文件夹');
    expect(app.localFolders, isEmpty);
    await app.addLocalFolder(root.path);
    await tester.pumpAndSettle();
    expect(app.localFolders, [root.path]);
    await tester.tap(find.byTooltip('移除目录'));
    await tester.pumpAndSettle();
    await open('取消');
    expect(app.localFolders, [root.path]);
    await tester.tap(find.byTooltip('移除目录'));
    await tester.pumpAndSettle();
    await open('移除');
    expect(app.localFolders, isEmpty);
    expect(root.existsSync(), isTrue);
    await back();
    final restored = AppController(
        audioEngine: _TestAudioEngine(),
        autoSyncOnInit: false,
        folders: _TestFolders());
    addTearDown(restored.dispose);
    await restored.init();
    expect(restored.player.rewindSeconds, 10);
    expect(restored.player.forwardSeconds, 60);
    expect(restored.customCacheDir, app.customCacheDir);
    expect(tester.takeException(), isNull);
  });

  test('local books add a selected folder and ignore duplicate imports',
      () async {
    SharedPreferences.setMockInitialValues({});
    final root = await Directory.systemTemp.createTemp('tingyu-books-');
    addTearDown(() => root.delete(recursive: true));
    final file = await File('${root.path}/01.mp3').writeAsBytes([73, 68, 51]);
    final app = AppController(
        audioEngine: _TestAudioEngine(),
        autoSyncOnInit: false,
        folderPicker: _FolderPicker()..picked = root.path);
    addTearDown(app.dispose);
    await app.init();
    expect(await app.pickAndImportLocalFolder(), 1);
    expect(await app.pickAndImportLocalFolder(), 0);
    expect(app.localFolders, [root.path]);
    await app.removeLocalFolder(root.path);
    expect(await file.exists(), isTrue);
  });

  testWidgets(
      'custom storage commits immediately and keeps the previous grant on cancel or failure',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final picker = _FolderPicker()
      ..picked = 'content://storage/tree/primary%3ADocuments%2FAudio';
    final app = AppController(
        audioEngine: _TestAudioEngine(),
        autoSyncOnInit: false,
        enableSetup: true,
        folders: _TestFolders(),
        folderPicker: picker);
    addTearDown(app.dispose);
    await tester.pumpWidget(EchoShelfApp(controller: app));
    await tester.pumpAndSettle();
    await tester.tap(find.text('自选文件夹'));
    await tester.pumpAndSettle();
    final original = picker.picked!;
    expect(app.customCacheDir, original);
    expect(app.storageLabel, '手机存储 / 文档 / Audio');
    for (final option in [null, 'content://storage/tree/denied']) {
      picker.picked = option;
      await tester.tap(find.text('自选文件夹'));
      await tester.pumpAndSettle();
      expect(app.customCacheDir, original);
      expect(
          (await SharedPreferences.getInstance())
              .getString('echo_custom_cache_dir_v1'),
          original);
    }
    picker.denied = true;
    await expectLater(
        app.importLocalFolderPath('/example'),
        throwsA(
            isA<StateError>().having((e) => e.message, 'message', '权限被拒绝')));
    expect(app.localFolders, isEmpty);
  });

  testWidgets(
      'releasing a drag after automatic advance never seeks the next chapter',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final engine = _TestAudioEngine();
    final app = AppController(audioEngine: engine, autoSyncOnInit: false);
    addTearDown(app.dispose);
    await app.init();
    final provider = _DelayedBook();
    app.registry.registerProvider(provider);
    await app.playBook(_DelayedBook.book, await provider.getChapters('slow'),
        startIndex: 1);
    await tester.pumpWidget(MaterialApp(home: FullPlayerPage(controller: app)));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    final bounds = tester.getRect(slider);
    final drag =
        await tester.startGesture(bounds.centerRight - const Offset(32, 0));
    await drag.moveBy(const Offset(-22, 0));
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, greaterThan(70));
    engine._controller.add(const AudioEngineSnapshot(
        playing: true,
        completed: true,
        duration: Duration(seconds: 100),
        position: Duration(seconds: 100)));
    await tester.pumpAndSettle();
    expect(app.player.currentIndex, 2);
    await drag.up();
    await tester.pumpAndSettle();
    expect(engine.lastSeek, isNull);
    expect(tester.widget<Slider>(slider).value, 0);
    expect(app.getSavedProgress(_DelayedBook.book)?.positionMs, 0);
    await tester.tapAt(bounds.center);
    await tester.pumpAndSettle();
    expect(engine.lastSeek?.inSeconds, closeTo(50, 1));
  });

  testWidgets(
      'opens player while resolving, hides source IDs and locates current chapter in both orders',
      (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({});
    final app =
        AppController(audioEngine: _TestAudioEngine(), autoSyncOnInit: false);
    addTearDown(app.dispose);
    await app.init();
    final provider = _DelayedBook();
    app.registry.registerProvider(provider);
    await tester.pumpWidget(MaterialApp(
        home: BookDetailPage(book: _DelayedBook.book, controller: app)));
    await tester.pumpAndSettle();
    expect(find.text('DEMO-API'), findsNothing);
    await tester.tap(find.text('海岸故事 1'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(FullPlayerPage), findsOneWidget);
    expect(find.text('正在加载音频…'), findsOneWidget);
    expect(find.text('demo-api'), findsNothing);
    expect(provider.first.isCompleted, isFalse);
    provider.first.complete(
        const AudioStreamSource(url: 'https://example.com/first.mp3'));
    await tester.pumpAndSettle();
    await app.player.jumpToChapter(56);
    await tester.pumpAndSettle();
    await tester.tap(find.text('目录'));
    await tester.pumpAndSettle();
    expect(find.text('海岸故事 57').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('切换倒序'));
    await tester.pumpAndSettle();
    expect(find.text('海岸故事 57').hitTestable(), findsOneWidget);
    await tester.tap(find.text('海岸故事 56'));
    await tester.pumpAndSettle();
    expect(app.player.currentIndex, 55);
    await tester.tap(find.byTooltip('收起'));
    await tester.pumpAndSettle();
    expect(find.byType(BookDetailPage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'first run selects private storage once and preserves installed settings',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    AppController build() => AppController(
        enableSetup: true,
        autoSyncOnInit: false,
        audioEngine: _TestAudioEngine());
    final controller = build();
    addTearDown(controller.dispose);
    await controller.init();
    await tester.pumpWidget(EchoShelfApp(controller: controller));
    await tester.pumpAndSettle();
    expect(find.text('应用专用目录'), findsOneWidget);
    expect(find.text('自选文件夹'), findsOneWidget);
    await tester.tap(find.text('开始听书'));
    await tester.pumpAndSettle();
    expect(find.text('发现'), findsWidgets);
    final next = build();
    addTearDown(next.dispose);
    await next.init();
    expect(next.needsSetup, isFalse);
    SharedPreferences.setMockInitialValues({'echo_theme_mode': 'dark'});
    final upgraded = build();
    addTearDown(upgraded.dispose);
    await upgraded.init();
    expect(upgraded.needsSetup, isFalse);
    expect(upgraded.themeMode, ThemeMode.dark);
  });

  testWidgets(
      'cache manager restores records and failed tasks on a narrow phone',
      (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final root = Directory.systemTemp.createTempSync('tingyu-manager-');
    addTearDown(() => root.deleteSync(recursive: true));
    final audio = File('${root.path}/track.mp3')..writeAsStringSync('ID3...');
    SharedPreferences.setMockInitialValues({
      'echo_cached_chapters_v1': jsonEncode([
        {'fileSizeBytes': 'broken'},
        {
          'bookKey': 'sample::b',
          'bookTitle': '测试藏书',
          'chapterTitle': '已缓存章节',
          'chapterId': 'c',
          'localPath': audio.path,
          'fileSizeBytes': 6,
          'section': 1
        }
      ]),
      'tingyu_download_queue_v1': jsonEncode([
        {
          'book': {'sourceId': 'sample', 'id': 'b', 'title': '测试藏书'},
          'chapter': {'id': 'x', 'bookId': 'b', 'title': '失败章节', 'index': 1},
          'quality': 'high',
          'failed': true
        }
      ])
    });
    final controller = AppController(
        audioEngine: _TestAudioEngine(),
        cacheRootResolver: () async => root,
        autoSyncOnInit: false);
    addTearDown(controller.dispose);
    await controller.init();
    await tester
        .pumpWidget(MaterialApp(home: DownloadsPage(controller: controller)));
    await tester.pumpAndSettle();
    expect(find.text('失败章节'), findsOneWidget);
    expect(find.byTooltip('重试'), findsOneWidget);
    await tester.tap(find.byTooltip('取消任务'));
    await tester.pumpAndSettle();
    expect(controller.downloads.activeTasks, isEmpty);
    expect(
        (await SharedPreferences.getInstance())
            .getString('tingyu_download_queue_v1'),
        '[]');
    await tester.tap(find.text('测试藏书'));
    await tester.pumpAndSettle();
    expect(find.text('已缓存章节'), findsOneWidget);
    await tester.tap(find.byTooltip('管理缓存'));
    await tester.pumpAndSettle();
    expect(find.text('导出整本缓存'), findsOneWidget);
    expect(find.text('删除整本缓存'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'starts with zero installed sources, installs from catalog, and verifies core pages',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final tempCacheDir =
        Directory.systemTemp.createTempSync('echo_shelf_widget_cache_');
    addTearDown(() {
      if (tempCacheDir.existsSync()) {
        tempCacheDir.deleteSync(recursive: true);
      }
    });

    final offlineClient = MockClient((request) async {
      return http.Response.bytes(
        utf8.encode(jsonEncode({
          'schemaVersion': 1,
          'repoName': '听屿示例音源仓库',
          'repoUrl': 'https://example.org/repo',
          'sources': [
            {
              'id': 'public-books',
              'name': '示例 公开有声书',
              'version': '1.0.0',
              'lang': 'en',
              'type': 'api_json',
              'baseUrl': 'https://books.example.org/audio',
              'description': '公版有声书',
              'rules': {
                'latest': {'path': '/books', 'itemsPath': 'books'}
              },
              'auth': {'mode': 'none', 'fields': []},
            },
          ],
        })),
        200,
      );
    });

    final controller = AppController(
      httpClient: offlineClient,
      audioEngine: _TestAudioEngine(),
      cacheRootResolver: () async => tempCacheDir,
      autoSyncOnInit: false,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(EchoShelfApp(controller: controller));
    await tester.pumpAndSettle();

    expect(controller.installedSources, isEmpty);
    expect(find.text('听屿'), findsOneWidget);

    IndexedStack stack() =>
        tester.widget<IndexedStack>(find.byType(IndexedStack));

    // Discover starts empty when no sources are installed.
    expect(stack().index, 0);
    expect(find.text('安装音源'), findsOneWidget);

    // Jump to Sources via Discover button, sync repo, and install source.
    await tester.tap(find.text('安装音源'));
    await tester.pumpAndSettle();
    expect(stack().index, 2);
    expect(find.text('音源管理'), findsOneWidget);
    expect(find.text('本地音频库'), findsNothing);

    expect(controller.registry.repos, isEmpty);
    expect(find.text('添加仓库'), findsOneWidget);
    await tester.tap(find.text('添加仓库'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.byType(TextField), 'https://example.org/index.json');
    await tester.tap(find.text('添加并同步'));
    await tester.pumpAndSettle();
    expect(controller.registry.repos.single.indexUrl,
        'https://example.org/index.json');
    await tester.pumpAndSettle();

    final sourcesScrollable = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    );
    await tester.drag(sourcesScrollable.last, const Offset(0, -240));
    await tester.pumpAndSettle();

    expect(find.text('示例 公开有声书'), findsOneWidget);

    await tester.tap(find.text('安装'));
    await tester.pumpAndSettle();
    expect(controller.installedSources, hasLength(1));

    // Installed source now appears on Discover page.
    await tester.tap(find.text('发现'));
    await tester.pumpAndSettle();
    expect(find.text('示例 公开有声书'), findsOneWidget);

    // Verify Settings, Downloads, History, and attribution.
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(stack().index, 3);
    expect(find.text('设置'), findsOneWidget);
    expect(find.text('收听与下载'), findsOneWidget);
    expect(find.text('偏好设置'), findsOneWidget);
    expect(find.text('应用'), findsOneWidget);
    expect(find.text('陶土'), findsNothing);
    expect(find.textContaining('Wenku8_Flutter'), findsNothing);
    await tester.tap(find.text('主题外观'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('陶土'));
    await tester.pumpAndSettle();
    expect(controller.accentSeed, 0xFF9A5B47);
    expect(find.text('书架样式'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('离线缓存'));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadsPage), findsOneWidget);
    expect(find.text('缓存位置'), findsOneWidget);
    expect(find.text('更改目录'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('最近收听'));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.drag(
        find.descendant(
            of: find.byType(SettingsPage), matching: find.byType(Scrollable)),
        const Offset(0, -360));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关于听屿'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Wenku8_Flutter'), findsOneWidget);
    expect(find.text('开源许可'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    const sampleBook = Audiobook(
      id: 'sample-1',
      sourceId: 'public-books',
      title: '测试书目',
      author: '朗读者',
    );
    const sampleChapters = [
      AudioChapter(
        id: 'ch-1',
        bookId: 'sample-1',
        title: '第一章',
        index: 0,
        streamUrl: 'https://example.com/1.mp3',
        durationMs: 90000,
      ),
    ];
    await controller.playBook(sampleBook, sampleChapters);
    await tester.pumpAndSettle();

    await tester.tap(find.text('第一章'));
    await tester.pumpAndSettle();
    expect(find.byType(FullPlayerPage), findsOneWidget);
    expect(find.text('1.0倍'), findsOneWidget);
    expect(find.text('定时'), findsOneWidget);
    expect(find.text('跳过'), findsOneWidget);
    expect(find.text('目录'), findsOneWidget);
    expect(find.text('选项'), findsOneWidget);

    await tester.tap(find.text('选项'));
    await tester.pumpAndSettle();
    expect(find.text('播放选项'), findsOneWidget);
    expect(find.text('顺序连播'), findsOneWidget);
    expect(find.text('单集循环'), findsOneWidget);
  });

  testWidgets(
      'renders 3D wave shelf, supports dock drag switching, and shows update dialog',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final tempCacheDir =
        Directory.systemTemp.createTempSync('echo_shelf_ui_v2_');
    addTearDown(() {
      if (tempCacheDir.existsSync()) {
        tempCacheDir.deleteSync(recursive: true);
      }
    });

    final client = MockClient((request) async {
      if (request.url.path.contains('/releases/latest')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'tag_name': 'v0.8.0',
            'name': 'EchoShelf v0.8.0',
            'body': '新增 3D 波浪书架性能调优',
            'html_url':
                'https://github.com/MIKUKANO/echo-shelf/releases/tag/v0.8.0',
            'published_at': '2026-12-20T08:00:00Z',
            'assets': [
              {
                'name': 'app-arm64-v8a-release.apk',
                'browser_download_url':
                    'https://github.com/MIKUKANO/echo-shelf/releases/download/v0.8.0/app-arm64-v8a-release.apk',
                'size': 29000000,
              },
            ],
          })),
          200,
        );
      }
      return http.Response('{}', 200);
    });

    final controller = AppController(
      httpClient: client,
      audioEngine: _TestAudioEngine(),
      cacheRootResolver: () async => tempCacheDir,
      autoSyncOnInit: false,
      updateService: AppUpdateService(
        httpClient: client,
        currentVersion: '0.7.0',
      ),
    );
    addTearDown(controller.dispose);

    await controller.init();
    await controller.toggleBookshelf(
      const Audiobook(
        id: 'book-1',
        sourceId: 'local-audio',
        title: '沙丘有声剧',
        author: '弗兰克·赫伯特',
      ),
    );
    await controller.toggleBookshelf(
      const Audiobook(
        id: 'book-2',
        sourceId: 'local-audio',
        title: '银河帝国基地',
        author: '阿西莫夫',
      ),
    );

    await tester.pumpWidget(EchoShelfApp(controller: controller));
    await tester.pumpAndSettle();

    await tester.tap(find.text('书架'));
    await tester.pumpAndSettle();
    expect(find.byType(ArchiveWaveShelf), findsOneWidget);
    expect(find.text('全部藏书 (2)'), findsOneWidget);
    final shelf =
        tester.widget<ArchiveWaveShelf>(find.byType(ArchiveWaveShelf));
    expect(shelf.books, hasLength(2));
    await tester.drag(find.byType(ArchiveWaveShelf), const Offset(-90, 0));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ArchiveWaveShelf), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(find.text('全部书籍'), findsOneWidget);
    await tester.tap(find.text('全部书籍'));
    await tester.pumpAndSettle();
    // With a short list the viewport reaches its end before the header can align.
    final firstRow = find.byType(BookCoverListTile).first;
    expect(firstRow.hitTestable(), findsOneWidget);
    expect(Scrollable.of(tester.element(firstRow)).position.extentAfter,
        lessThan(1));
    final rows =
        tester.widgetList<BookCoverListTile>(find.byType(BookCoverListTile));
    expect(rows.map((row) => row.book.id), shelf.books.map((book) => book.id));
    await tester.drag(
        find.byType(BookCoverListTile).first, const Offset(0, 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('离线缓存管理'));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadsPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('切换视图（当前：档案波浪）'));
    await tester.pumpAndSettle();
    expect(find.byType(ArchiveWaveShelf), findsNothing);
    await tester.tap(find.text('3 列'));
    await tester.pumpAndSettle();
    expect(controller.gridColumns, 4);

    // Drag horizontally across the floating GlassDock to switch tab.
    await tester.drag(find.byType(GlassDock), const Offset(100, 0));
    await tester.pumpAndSettle();
    final stack = tester.widget<IndexedStack>(find.byType(IndexedStack));
    expect(stack.index, greaterThan(1));

    // Open Settings and trigger manual update check.
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();

    final settingsScrollable = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    );
    await tester.drag(settingsScrollable, const Offset(0, -480));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('检查更新'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('检查更新'));
    await tester.pumpAndSettle();

    expect(find.text('发现新版本'), findsOneWidget);
    expect(find.text('下载安装包'), findsOneWidget);
    expect(find.textContaining('新增 3D 波浪书架性能调优'), findsOneWidget);
  });

  testWidgets(
      'config sheet offers multi-mode login, normalized quality tiers, and handles large text scale',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final tempCacheDir =
        Directory.systemTemp.createTempSync('echo_shelf_config_ui_');
    addTearDown(() {
      if (tempCacheDir.existsSync()) {
        tempCacheDir.deleteSync(recursive: true);
      }
    });

    final client = MockClient((_) async => http.Response('{}', 200));
    final controller = AppController(
      httpClient: client,
      audioEngine: _TestAudioEngine(),
      cacheRootResolver: () async => tempCacheDir,
      autoSyncOnInit: false,
    );
    addTearDown(controller.dispose);
    await controller.init();

    const manifest = SourceManifest(
      id: 'demo-api',
      name: '样例音源',
      version: '1.2.0',
      lang: 'zh',
      type: 'api_json',
      baseUrl: 'https://audio.example.org/ajax',
      description: '测试音源描述',
      rules: SourceRulesConfig(),
      auth: SourceAuthConfig(
        mode: 'web_login',
        loginUrl: 'https://audio.example.org/login',
        checkEndpoint: '/getUserInfo',
        methods: ['qq', 'phone_sms', 'password'],
        fields: [
          SourceAuthField(
            key: 'cookie',
            label: '登录 Cookie',
            secret: true,
            required: true,
          ),
        ],
      ),
      playback: SourcePlaybackConfig(
        mediaFormat: 'm4a',
        defaultQuality: 'standard',
        qualities: [
          SourceQualityOption(
            id: 'standard',
            label: '标准音质 (48kbps M4A · 无加密直链)',
            paramValue: '1',
            format: 'm4a',
            bitrateKbps: 48,
            requiresVip: false,
            isDefault: true,
          ),
          SourceQualityOption(
            id: 'high',
            label: '高品质 (≈128kbps · QMC2 加密流，解密后为标准格式)',
            paramValue: '2',
            format: 'mgg',
            bitrateKbps: 128,
            requiresVip: true,
            requiresDecryption: true,
          ),
          SourceQualityOption(
            id: 'super',
            label: '超高品质 (≈320kbps · QMC2 加密流，解密后为标准格式)',
            paramValue: '3',
            format: 'mgg',
            bitrateKbps: 320,
            requiresVip: true,
            requiresDecryption: true,
          ),
        ],
      ),
    );

    await controller.installSource(manifest);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () =>
                      showSourceConfigSheet(ctx, controller, manifest),
                  child: const Text('打开配置'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('打开配置'));
    await tester.pumpAndSettle();

    expect(find.text('App 内登录'), findsOneWidget);
    expect(find.text('剪贴板导入'), findsOneWidget);
    expect(find.text('手动凭据'), findsOneWidget);
    expect(find.text('QQ 登录'), findsNothing);
    expect(find.text('短信登录'), findsNothing);
    expect(find.text('账号密码'), findsNothing);
    expect(find.text('App 内直接登录'), findsOneWidget);
    expect(find.text('桌面扫码视图'), findsOneWidget);

    expect(find.text('低'), findsOneWidget);
    expect(find.text('中 · VIP'), findsOneWidget);
    expect(find.text('高 · VIP'), findsOneWidget);
    expect(find.text('M4A · 48 kbps'), findsOneWidget);
    expect(find.text('约 128 kbps'), findsOneWidget);
    expect(find.textContaining('QMC2 加密流'), findsNothing);

    await tester.ensureVisible(find.text('中 · VIP'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('中 · VIP'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('保存配置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存配置'));
    await tester.pumpAndSettle();

    expect(controller.selectedSourceQuality(manifest), 'high');

    // Verify main app shell also renders cleanly under 1.3x text scale.
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.3)),
        child: EchoShelfApp(controller: controller),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('听屿'), findsOneWidget);
  });

  testWidgets('shelf paging, tap and drag stay in sync on a small display',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final books = List.generate(
        4,
        (i) => Audiobook(
            id: '$i', sourceId: 'local-audio', title: '月光航线$i', author: '读者'));
    Audiobook? opened;
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ListView(
                padding: const EdgeInsets.fromLTRB(24, 145, 24, 0),
                children: [
          ArchiveWaveShelf(books: books, onOpen: (book) => opened = book),
        ]))));
    expect(find.text('01 / 04'), findsOneWidget);
    expect(tester.getBottomLeft(find.byTooltip('下一本')).dy, lessThan(574));
    await tester.tap(find.byTooltip('上一本'));
    await tester.pumpAndSettle();
    expect(find.text('04 / 04'), findsOneWidget);
    await tester.tap(find.byTooltip('下一本'));
    await tester.pumpAndSettle();
    final center = tester.getTopLeft(find.byType(ArchiveWaveShelf)) +
        const Offset(136, 90);
    await tester.tapAt(center);
    expect(opened, books.first);
    await tester.timedDragFrom(
        center, const Offset(-52, 0), const Duration(milliseconds: 750));
    await tester.pumpAndSettle();
    expect(find.text('01 / 04'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'discover auto loads, ignores stale searches and toggles the list',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('echo-discover-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final stale = Completer<http.Response>();
    int calls = 0;
    http.Response results(String title) => http.Response.bytes(
        utf8.encode(jsonEncode({
          'books': [
            {'id': title, 'title': title}
          ]
        })),
        200);
    final client = MockClient((request) async {
      calls++;
      final q = request.url.queryParameters['title'];
      if (q == '^old') return stale.future;
      return results(q == null ? '最近更新' : '当前结果');
    });
    final controller = AppController(
        httpClient: client,
        audioEngine: _TestAudioEngine(),
        cacheRootResolver: () async => dir,
        autoSyncOnInit: false);
    addTearDown(controller.dispose);
    await controller.init();
    await controller.installSource(const SourceManifest(
        id: 'public-books',
        name: '有声书',
        version: '1',
        lang: 'zh',
        type: 'api_json',
        baseUrl: 'https://example.com',
        rules: SourceRulesConfig(
            latest: SourceRuleAction(path: '/list', itemsPath: 'books'),
            search: SourceRuleAction(
                path: '/find?title=%5E{query}', itemsPath: 'books')),
        description: ''));
    await tester.pumpWidget(EchoShelfApp(controller: controller));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.byType(ArchiveWaveShelf), findsOneWidget);
    await tester.tap(find.byTooltip('搜索'));
    await tester.pumpAndSettle();
    for (final query in ['old', 'new']) {
      await tester.enterText(find.byType(TextField), query);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
    }
    stale.complete(results('过期结果'));
    await tester.pumpAndSettle();
    expect(find.text('过期结果'), findsNothing);
    expect(find.text('当前结果'), findsWidgets);
    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('列表'));
    await tester.pumpAndSettle();
    expect(find.byType(ArchiveWaveShelf), findsNothing);
    expect(find.text('当前结果'), findsOneWidget);
    expect(calls, 3);
  });

  testWidgets(
      'rankings switch periods and the complete list starts at book one',
      (tester) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('tingyu-rank-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final queries = <Map<String, String>>[];
    final client = MockClient((request) async {
      queries.add(request.url.queryParameters);
      expect(request.headers.containsKey('Cookie'), isFalse);
      return http.Response.bytes(
          utf8.encode(jsonEncode({
            'list': [
              for (var i = 1; i <= 30; i++) {'id': '$i', 'title': '书目$i'}
            ]
          })),
          200);
    });
    final controller = AppController(
        httpClient: client,
        audioEngine: _TestAudioEngine(),
        cacheRootResolver: () async => dir,
        autoSyncOnInit: false);
    addTearDown(controller.dispose);
    await controller.init();
    await controller.installSource(const SourceManifest(
      id: 'demo-api',
      name: '样例音源',
      version: '1.2.0',
      lang: 'zh',
      type: 'api_json',
      baseUrl: 'https://audio.example.org/ajax',
      description: '',
      rules: SourceRulesConfig(
          showLatest: false,
          latest: SourceRuleAction(path: '/fallback', itemsPath: 'list'),
          rankings: [
            DiscoveryFeed(
                id: 'hot',
                title: '热播榜',
                defaultPeriod: '3',
                periods: {'1': '周榜', '2': '月榜', '3': '总榜'},
                action: SourceRuleAction(
                    path: '/chart?type={id}&span={period}', itemsPath: 'list')),
            DiscoveryFeed(
                id: 'new',
                title: '新书榜',
                action: SourceRuleAction(
                    path: '/chart?type={id}', itemsPath: 'list')),
            DiscoveryFeed(
                id: 'search',
                title: '热搜榜',
                defaultPeriod: '3',
                periods: {'1': '周榜', '2': '月榜', '3': '总榜'},
                action: SourceRuleAction(
                    path: '/chart?type={id}&span={period}', itemsPath: 'list')),
            DiscoveryFeed(
                id: 'fresh',
                title: '新书热播',
                defaultPeriod: '3',
                periods: {'1': '周榜', '2': '月榜', '3': '总榜'},
                action: SourceRuleAction(
                    path: '/chart?type={id}&span={period}', itemsPath: 'list')),
          ]),
    ));
    await tester.pumpWidget(EchoShelfApp(controller: controller));
    await tester.pumpAndSettle();
    expect(queries.single['span'], '3');
    for (final title in ['热搜榜', '月榜', '新书榜', '新书热播', '周榜']) {
      if (!['周榜', '月榜'].contains(title)) {
        await tester.tap(find.byTooltip('切换榜单'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(title));
      await tester.pumpAndSettle();
      if (title == '热搜榜') expect(queries.last['type'], 'search');
      if (title == '月榜') expect(queries.last['span'], '2');
      if (title == '新书榜') {
        expect(queries.last['type'], 'new');
        expect(queries.last['span'], isNull);
        expect(find.text('周榜'), findsNothing);
      }
    }
    expect(queries.last['type'], 'fresh');
    expect(queries.last['span'], '1');
    expect(find.byType(ArchiveWaveShelf), findsOneWidget);
    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('封面'));
    await tester.pumpAndSettle();
    expect(
        find.byWidgetPredicate((w) => w is Text && w.semanticsLabel == '第 1 名'),
        findsOneWidget);
    expect(find.text('书目1'), findsWidgets);
    expect(find.byType(ArchiveWaveShelf), findsNothing);
    await tester.tap(find.byTooltip('筛选'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('立体书架'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<ArchiveWaveShelf>(find.byType(ArchiveWaveShelf))
            .books
            .length,
        30);
    expect(find.text('01 / 30'), findsOneWidget);
    await tester.tap(find.byTooltip('上一本'));
    await tester.pumpAndSettle();
    expect(find.text('30 / 30'), findsOneWidget);
    await tester.drag(find.byType(ArchiveWaveShelf), const Offset(0, -460));
    await tester.pumpAndSettle();
    expect(find.text('全部书籍'), findsOneWidget);
    await tester.tap(find.text('全部书籍'));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('全部书籍')).dy, lessThan(100));
    expect(
        tester
            .widgetList<BookCoverListTile>(find.byType(BookCoverListTile))
            .first
            .book
            .id,
        '1');
    final rows = tester.widget<SliverList>(find.byType(SliverList).first);
    expect(rows.delegate.estimatedChildCount, 30);
    await tester.fling(
        find.byType(BookCoverListTile).first, const Offset(0, -500), 6000);
    await tester.pumpAndSettle();
    expect(
        tester
            .widgetList<BookCoverListTile>(find.byType(BookCoverListTile))
            .last
            .book
            .id,
        '30');
    expect(tester.takeException(), isNull);
  });
}
