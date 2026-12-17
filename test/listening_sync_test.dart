import 'dart:async';

import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/models/chapter.dart';
import 'package:echo_shelf/core/models/listening_record.dart';
import 'package:echo_shelf/core/player/audio_engine.dart';
import 'package:echo_shelf/core/player/listening_sync.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:flutter_test/flutter_test.dart';

const book = Audiobook(id: '1', sourceId: 'sample', title: '测试');
const first = AudioChapter(id: '77', bookId: '1', title: '上', index: 0);
const next = AudioChapter(id: '78', bookId: '1', title: '下', index: 1);

void main() {
  var now = 0;
  late ListeningSync meter;
  late List<ListeningRecord> reports;
  void start(
      {bool report = true, Future<void> Function(ListeningRecord)? send}) {
    now = 0;
    reports = [];
    meter = ListeningSync(
      send: send ?? (record) async => reports.add(record),
      reportTime: report,
      elapsedMs: () => now,
    )..start(book, first, Duration.zero);
  }

  void tick(int elapsed, int position,
      {double speed = 1,
      bool playing = true,
      bool buffering = false,
      bool completed = false}) {
    now += elapsed;
    meter.observe(AudioEngineSnapshot(
        playing: playing,
        speed: speed,
        buffering: buffering,
        completed: completed,
        position: Duration(milliseconds: position)));
  }

  test(
      'seconds exclude paused time, buffering, explicit seeks and system jumps',
      () async {
    start();
    tick(0, 0, speed: 2);
    tick(5000, 10000, speed: 2);
    tick(0, 10000, buffering: true);
    tick(15000, 10000, buffering: true);
    tick(0, 10000);
    tick(2000, 12000);
    tick(0, 12000, playing: false);
    tick(30000, 12000, playing: false);
    tick(0, 12000);
    meter.seek(const Duration(seconds: 120));
    tick(50, 120000);
    tick(1500, 121500);
    tick(100, 178000);
    tick(1500, 179500);
    tick(0, 179500, playing: false);
    meter.finish();
    await meter.pending;
    expect(reports.map((r) => r.listenedSeconds), [7, 3]);
    expect(reports.last.position.inMilliseconds, 179500);
  });

  test(
      'minute and end checkpoints contain deltas and stay on the right chapter',
      () async {
    start();
    tick(0, 0, speed: .5);
    tick(60000, 30000, speed: .5);
    tick(3200, 31600, playing: false, completed: true);
    meter.start(book, next, Duration.zero);
    tick(0, 0);
    tick(1900, 1900);
    meter.finish();
    meter.finish();
    await meter.pending;
    expect(reports.map((r) => r.chapter.id), ['77', '77', '78']);
    expect(reports.map((r) => r.listenedSeconds), [60, 3, 1]);
  });

  test(
      'time reporting disabled, idle and never-started chapters send no seconds',
      () async {
    start(report: false);
    tick(1000, 0, playing: false);
    meter.finish();
    meter.start(book, next, Duration.zero);
    tick(0, 0);
    tick(10000, 10000);
    meter.finish();
    await meter.pending;
    expect(reports.single.listenedSeconds, 0);
    expect(reports.single.position.inSeconds, 10);
  });

  test('failed increments are never replayed and requests are serial',
      () async {
    final blocked = Completer<void>();
    start(send: (record) async {
      reports.add(record);
      if (reports.length == 1) {
        await blocked.future;
        throw TimeoutException('lost response');
      }
    });
    tick(0, 0);
    tick(60000, 60000);
    tick(2300, 62300, playing: false);
    await Future<void>.delayed(Duration.zero);
    expect(reports.length, 1);
    blocked.complete();
    await meter.pending;
    expect(reports.map((r) => r.listenedSeconds), [60, 2]);
  });

  test('logout and expired sessions drop queued reports', () async {
    for (final expired in [false, true]) {
      start(send: (record) async {
        reports.add(record);
        throw const SourceAuthExpiredException('expired');
      });
      tick(0, 0);
      tick(60000, 60000);
      tick(5000, 65000, playing: false);
      if (!expired) meter.close();
      await meter.pending;
      expect(reports.length, expired ? 1 : 0);
    }
  });
}
