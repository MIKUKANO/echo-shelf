import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:echo_shelf/app/app_controller.dart';
import 'package:echo_shelf/app/echo_shelf_app.dart';
import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/models/chapter.dart';
import 'package:echo_shelf/core/player/audio_engine.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:echo_shelf/features/downloads/downloads_page.dart';
import 'package:echo_shelf/features/history/history_page.dart';
import 'package:echo_shelf/features/player/full_player_page.dart';
import 'package:echo_shelf/features/settings/settings_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TestAudioEngine implements AudioEngine {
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

void main() {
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
          'repoName': 'EchoShelf 官方音源仓库',
          'repoUrl': 'https://github.com/MIKUKANO/echo-shelf-sources',
          'sources': [
            {
              'id': 'librivox',
              'name': 'LibriVox 公开有声书',
              'version': '1.0.0',
              'lang': 'en',
              'type': 'api_json',
              'baseUrl': 'https://librivox.org/api/feed/audiobooks',
              'description': '公版有声书',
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
    expect(find.text('回声书架'), findsOneWidget);

    IndexedStack stack() =>
        tester.widget<IndexedStack>(find.byType(IndexedStack));

    // Discover starts empty when no sources are installed.
    await tester.tap(find.text('发现'));
    await tester.pumpAndSettle();
    expect(stack().index, 1);
    expect(find.text('尚未安装任何音源'), findsOneWidget);

    // Jump to Sources via Discover button, sync repo, and install source.
    await tester.tap(find.text('前往音源页安装'));
    await tester.pumpAndSettle();
    expect(stack().index, 2);
    expect(find.text('音源管理'), findsOneWidget);
    expect(find.text('本地音频库'), findsNothing);

    await controller.refreshRepos();
    await tester.pumpAndSettle();

    final sourcesScrollable = find.descendant(
      of: find.byType(CustomScrollView),
      matching: find.byType(Scrollable),
    );
    await tester.drag(sourcesScrollable.last, const Offset(0, -240));
    await tester.pumpAndSettle();

    expect(find.text('LibriVox 公开有声书 (EN)'), findsOneWidget);

    await tester.tap(find.text('安装'));
    await tester.pumpAndSettle();
    expect(controller.installedSources, hasLength(1));

    // Installed source now appears on Discover page.
    await tester.tap(find.text('发现'));
    await tester.pumpAndSettle();
    expect(find.text('LibriVox 公开有声书'), findsOneWidget);

    // Verify Settings, Downloads, History, and attribution.
    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(stack().index, 3);
    expect(find.text('设置与关于'), findsOneWidget);

    await tester.tap(find.text('陶土'));
    await tester.pumpAndSettle();
    expect(controller.accentSeed, 0xFF9A5B47);

    final settingsScrollable = find.descendant(
      of: find.byType(SettingsPage),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.text('致谢 · Wenku8_Flutter'),
      120,
      scrollable: settingsScrollable,
    );

    await tester.tap(find.text('离线缓存管理'));
    await tester.pumpAndSettle();
    expect(find.byType(DownloadsPage), findsOneWidget);
    expect(find.text('缓存保存位置'), findsOneWidget);
    expect(find.text('更改目录'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('播放历史记录'));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.textContaining('mikufoxxx（mikufoxxx/Wenku8_Flutter）'),
      120,
      scrollable: settingsScrollable,
    );
    expect(
      find.textContaining('mikufoxxx（mikufoxxx/Wenku8_Flutter）'),
      findsOneWidget,
    );

    const sampleBook = Audiobook(
      id: 'sample-1',
      sourceId: 'librivox',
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
    expect(find.text('1.0x'), findsOneWidget);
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
}
