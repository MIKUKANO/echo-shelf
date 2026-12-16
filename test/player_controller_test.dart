import 'dart:async';

import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/models/book_playback_settings.dart';
import 'package:echo_shelf/core/models/chapter.dart';
import 'package:echo_shelf/core/models/playback_state.dart';
import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:echo_shelf/core/player/audio_engine.dart';
import 'package:echo_shelf/core/player/player_controller.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAudioEngine implements AudioEngine {
  final StreamController<AudioEngineSnapshot> _controller =
      StreamController<AudioEngineSnapshot>.broadcast();

  AudioTrackMeta? lastMeta;
  Future<void> Function()? systemNext, systemPrevious;
  AudioStreamSource? lastLoadedSource;
  Duration? lastInitialPosition;
  double lastSpeed = 1.0;
  int pauseCount = 0;
  Duration? lastSeek;

  @override
  Stream<AudioEngineSnapshot> get stateStream => _controller.stream;

  @override
  void setSkipCallbacks({
    Future<void> Function()? onSkipToNext,
    Future<void> Function()? onSkipToPrevious,
  }) {
    systemNext = onSkipToNext;
    systemPrevious = onSkipToPrevious;
  }

  @override
  Future<void> loadAndPlay(
    AudioStreamSource source, {
    required AudioTrackMeta meta,
    Duration initialPosition = Duration.zero,
    double speed = 1.0,
  }) async {
    lastMeta = meta;
    lastLoadedSource = source;
    lastInitialPosition = initialPosition;
    lastSpeed = speed;
    _controller.add(
      AudioEngineSnapshot(
        playing: true,
        position: initialPosition,
        duration: meta.duration > Duration.zero
            ? meta.duration
            : const Duration(minutes: 5),
        speed: speed,
      ),
    );
  }

  void emitSnapshot(AudioEngineSnapshot snapshot) {
    _controller.add(snapshot);
  }

  @override
  Future<void> play() async {}

  @override
  Future<void> pause() async {
    pauseCount++;
    _controller.add(
      AudioEngineSnapshot(
        playing: false,
        position: lastSeek ?? lastInitialPosition ?? Duration.zero,
        duration: const Duration(minutes: 5),
        speed: lastSpeed,
      ),
    );
  }

  @override
  Future<void> seek(Duration position) async {
    lastSeek = position;
  }

  @override
  Future<void> setSpeed(double speed) async {
    lastSpeed = speed;
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _StubProvider implements AudioSourceProvider {
  @override
  SourceManifest get manifest => const SourceManifest(
        id: 'stub',
        name: 'Stub',
        version: '1.0.0',
        lang: 'zh',
        type: 'local',
        description: 'Stub provider',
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
    return AudioStreamSource(url: chapter.streamUrl);
  }

  @override
  Future<List<Audiobook>> search(String query, {int page = 1}) async =>
      const [];
}

class _SlowProvider extends _StubProvider {
  final first = Completer<AudioStreamSource>();
  @override
  Future<AudioStreamSource> resolveStream(AudioChapter chapter) =>
      chapter.index == 0 ? first.future : super.resolveStream(chapter);
}

void main() {
  const book = Audiobook(
    id: 'b1',
    sourceId: 'stub',
    title: '测试有声书',
    author: '测试作者',
  );
  const chapters = [
    AudioChapter(
      id: 'c1',
      bookId: 'b1',
      title: '第1章',
      index: 0,
      streamUrl: 'https://example.com/1.mp3',
      durationMs: 120000,
    ),
    AudioChapter(
      id: 'c2',
      bookId: 'b1',
      title: '第2章',
      index: 1,
      streamUrl: 'https://example.com/2.mp3',
      durationMs: 120000,
    ),
  ];

  test(
      'late position and completion from chapter one cannot advance chapter two',
      () async {
    final engine = _FakeAudioEngine();
    PlaybackProgress? saved;
    final player = PlayerController(
        engine: engine,
        providerLookup: (_) => _StubProvider(),
        loadProgress: (_) => saved,
        saveProgress: (_, progress) async => saved = progress,
        loadBookSettings: (_) =>
            const BookPlaybackSettings(skipIntroSec: 3, skipOutroSec: 2),
        saveBookSettings: (_, __) async {});
    addTearDown(player.dispose);
    await player.playBook(book, [
      ...chapters,
      const AudioChapter(id: 'c3', bookId: 'b1', title: '第三章', index: 2)
    ]);
    final oldLoad = engine.lastMeta!.loadId;
    final nearEnd = AudioEngineSnapshot(
        loadId: oldLoad,
        playing: true,
        position: const Duration(seconds: 119),
        duration: const Duration(seconds: 120));
    engine.emitSnapshot(nearEnd);
    await Future<void>.delayed(Duration.zero);
    expect(player.currentIndex, 1);
    expect(engine.lastMeta!.loadId, isNot(oldLoad));
    engine.emitSnapshot(nearEnd.copyWith(completed: true));
    await Future<void>.delayed(Duration.zero);
    expect(player.currentIndex, 1);
    expect(player.position, const Duration(seconds: 3));
    expect(saved?.chapterId, 'c2');
    expect(saved?.positionMs, 3000);
  });

  test(
      'media controls update chapter metadata and save progress on headset pause',
      () async {
    final engine = _FakeAudioEngine();
    PlaybackProgress? saved;
    final player = PlayerController(
        engine: engine,
        providerLookup: (_) => _StubProvider(),
        loadProgress: (_) => saved,
        saveProgress: (_, progress) async => saved = progress,
        loadBookSettings: (_) => const BookPlaybackSettings(),
        saveBookSettings: (_, __) async {});
    addTearDown(player.dispose);
    await player.playBook(book, chapters);
    await Future<void>.delayed(Duration.zero);
    expect(engine.lastMeta?.album, book.title);
    expect(engine.lastMeta?.artist, book.author);
    expect(engine.lastMeta?.hasPrevious, isFalse);
    expect(engine.lastMeta?.hasNext, isTrue);
    engine.emitSnapshot(
        const AudioEngineSnapshot(position: Duration(seconds: 37)));
    await Future<void>.delayed(Duration.zero);
    expect(saved?.positionMs, 37000);
    await engine.systemNext!();
    expect(engine.lastMeta?.title, chapters.last.title);
    expect(engine.lastMeta?.hasNext, isFalse);
    expect(engine.lastMeta?.hasPrevious, isTrue);
    await engine.systemPrevious!();
    expect(player.currentIndex, 0);
  });

  test('slow first chapter never replaces the most recently selected chapter',
      () async {
    final engine = _FakeAudioEngine();
    final provider = _SlowProvider();
    final player = PlayerController(
        engine: engine,
        providerLookup: (_) => provider,
        loadProgress: (_) => null,
        saveProgress: (_, __) async {},
        loadBookSettings: (_) => const BookPlaybackSettings(),
        saveBookSettings: (_, __) async {});
    addTearDown(player.dispose);
    final first = player.playBook(book, chapters);
    expect(player.isBuffering, isTrue);
    await player.jumpToChapter(1);
    provider.first.complete(AudioStreamSource(url: chapters.first.streamUrl));
    await first;
    expect(engine.lastLoadedSource?.url, chapters.last.streamUrl);
    expect(player.currentIndex, 1);
  });

  test(
      'offline Android documents are passed to the engine without file path conversion',
      () async {
    final engine = _FakeAudioEngine();
    final player = PlayerController(
        engine: engine,
        providerLookup: (_) => null,
        loadProgress: (_) => null,
        saveProgress: (_, __) async {},
        loadBookSettings: (_) => const BookPlaybackSettings(),
        saveBookSettings: (_, __) async {});
    addTearDown(player.dispose);
    const uri = 'content://local/tree/main/document/track1';
    await player.playBook(book, chapters, offlineFiles: {'c1': uri});
    expect(engine.lastLoadedSource?.url, uri);
    expect(player.isPlayingFromCache, isTrue);
  });

  test('applies skip intro, persists resume progress, and clamps seek',
      () async {
    final engine = _FakeAudioEngine();
    final savedProgress = <String, PlaybackProgress>{};
    final savedSettings = <String, BookPlaybackSettings>{
      'stub::b1': const BookPlaybackSettings(skipIntroSec: 15, speed: 1.5),
    };

    final controller = PlayerController(
      engine: engine,
      providerLookup: (_) => _StubProvider(),
      loadProgress: (k) => savedProgress[k],
      saveProgress: (k, p) async => savedProgress[k] = p,
      loadBookSettings: (k) => savedSettings[k] ?? const BookPlaybackSettings(),
      saveBookSettings: (k, s) async => savedSettings[k] = s,
    );

    await controller.playBook(book, chapters);
    expect(engine.lastInitialPosition, const Duration(seconds: 15));
    expect(engine.lastSpeed, 1.5);

    await controller.seekRelative(const Duration(seconds: 40));
    expect(engine.lastSeek, const Duration(seconds: 55));
    expect(savedProgress['stub::b1']?.positionMs, 55000);

    await controller.seekRelative(const Duration(seconds: -200));
    expect(engine.lastSeek, Duration.zero);

    // Save a non-zero checkpoint and verify re-opening resumes from it.
    await controller.seekTo(const Duration(seconds: 48));
    await controller.playBook(book, chapters);
    expect(engine.lastInitialPosition, const Duration(seconds: 48));

    controller.dispose();
  });

  test('skips outro to next chapter and honors end-of-chapter sleep timer',
      () async {
    final engine = _FakeAudioEngine();
    final savedProgress = <String, PlaybackProgress>{};
    final savedSettings = <String, BookPlaybackSettings>{
      'stub::b1': const BookPlaybackSettings(skipIntroSec: 5, skipOutroSec: 20),
    };

    final controller = PlayerController(
      engine: engine,
      providerLookup: (_) => _StubProvider(),
      loadProgress: (k) => savedProgress[k],
      saveProgress: (k, p) async => savedProgress[k] = p,
      loadBookSettings: (k) => savedSettings[k] ?? const BookPlaybackSettings(),
      saveBookSettings: (k, s) async => savedSettings[k] = s,
    );

    await controller.playBook(book, chapters, startIndex: 0);
    await Future<void>.delayed(Duration.zero);
    expect(controller.currentIndex, 0);

    // Reaching position 105s in a 120s chapter with skipOutroSec=20 advances to chapter 2.
    engine.emitSnapshot(
      const AudioEngineSnapshot(
        playing: true,
        position: Duration(seconds: 105),
        duration: Duration(seconds: 120),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.currentIndex, 1);
    expect(engine.lastInitialPosition, const Duration(seconds: 5));

    // Set end-of-chapter sleep timer and emit completion.
    controller.setSleepEndOfChapter();
    final pausesBefore = engine.pauseCount;
    engine.emitSnapshot(
      const AudioEngineSnapshot(
        playing: false,
        position: Duration(seconds: 120),
        duration: Duration(seconds: 120),
        completed: true,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(engine.pauseCount, greaterThan(pausesBefore));
    expect(controller.sleepMode, SleepTimerMode.off);

    controller.dispose();
  });

  test('supports repeatOne, stopAfterChapter loop modes and custom seek steps',
      () async {
    final engine = _FakeAudioEngine();
    final savedProgress = <String, PlaybackProgress>{};
    final savedSettings = <String, BookPlaybackSettings>{
      'stub::b1': const BookPlaybackSettings(skipIntroSec: 8),
    };
    int savedRewind = 15;
    int savedForward = 30;

    final controller = PlayerController(
      engine: engine,
      providerLookup: (_) => _StubProvider(),
      loadProgress: (k) => savedProgress[k],
      saveProgress: (k, p) async => savedProgress[k] = p,
      loadBookSettings: (k) => savedSettings[k] ?? const BookPlaybackSettings(),
      saveBookSettings: (k, s) async => savedSettings[k] = s,
      onSaveSeekSteps: (r, f) async {
        savedRewind = r;
        savedForward = f;
      },
    );

    await controller.setSeekSteps(rewindSec: 10, forwardSec: 60);
    expect(controller.rewindSeconds, 10);
    expect(controller.forwardSeconds, 60);
    expect(savedRewind, 10);
    expect(savedForward, 60);

    await controller.playBook(book, chapters, startIndex: 0);
    await controller.setLoopMode(PlaybackLoopMode.repeatOne);
    expect(savedSettings['stub::b1']?.loopMode, PlaybackLoopMode.repeatOne);

    engine.emitSnapshot(
      const AudioEngineSnapshot(
        playing: false,
        position: Duration(seconds: 120),
        duration: Duration(seconds: 120),
        completed: true,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.currentIndex, 0);
    expect(engine.lastSeek, const Duration(seconds: 8));

    await controller.setLoopMode(PlaybackLoopMode.stopAfterChapter);
    final pausesBefore = engine.pauseCount;
    engine.emitSnapshot(
      const AudioEngineSnapshot(
        playing: false,
        position: Duration(seconds: 120),
        duration: Duration(seconds: 120),
        completed: true,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(controller.currentIndex, 0);
    expect(engine.pauseCount, greaterThan(pausesBefore));

    controller.dispose();
  });
}
