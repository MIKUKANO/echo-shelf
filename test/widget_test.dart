import 'dart:async';
import 'dart:convert';

import 'package:echo_shelf/app/app_controller.dart';
import 'package:echo_shelf/app/echo_shelf_app.dart';
import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/models/chapter.dart';
import 'package:echo_shelf/core/player/audio_engine.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:echo_shelf/features/player/full_player_page.dart';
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
  testWidgets('renders EchoShelfApp, attribution, tabs, and FullPlayerPage',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    final offlineClient = MockClient((request) async {
      return http.Response(
        jsonEncode({
          'schemaVersion': 1,
          'repoName': 'EchoShelf 官方音源仓库',
          'repoUrl': 'https://github.com/MIKUKANO/echo-shelf-sources',
          'sources': [],
        }),
        200,
      );
    });

    final controller = AppController(
      httpClient: offlineClient,
      audioEngine: _TestAudioEngine(),
      autoSyncOnInit: false,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(EchoShelfApp(controller: controller));
    await tester.pumpAndSettle();

    expect(find.text('回声书架'), findsOneWidget);
    expect(find.text('书架还是空的'), findsOneWidget);

    IndexedStack stack() =>
        tester.widget<IndexedStack>(find.byType(IndexedStack));

    expect(stack().index, 0);

    await tester.tap(find.text('音源'));
    await tester.pumpAndSettle();
    expect(stack().index, 2);
    expect(find.text('音源订阅'), findsOneWidget);
    expect(find.text('EchoShelf 官方音源仓库'), findsOneWidget);

    await tester.tap(find.text('我的'));
    await tester.pumpAndSettle();
    expect(stack().index, 3);
    expect(find.text('设置与关于'), findsOneWidget);
    expect(find.textContaining('mikufoxxx（mikufoxxx/Wenku8_Flutter）'),
        findsOneWidget);

    await tester.tap(find.text('陶土'));
    await tester.pumpAndSettle();
    expect(controller.accentSeed, 0xFF9A5B47);

    // Load a sample book into player and open FullPlayerPage.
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
  });
}
