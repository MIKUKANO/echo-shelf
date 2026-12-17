import 'dart:math' as math;

import '../models/audiobook.dart';
import '../models/chapter.dart';
import '../models/listening_record.dart';
import '../source/audio_source_provider.dart';
import 'audio_engine.dart';

/// One serial writer per signed-in source. Keep playback independent of the
/// network, and never retry a duration increment after an ambiguous response.
class ListeningSync {
  ListeningSync({
    required this.send,
    required this.reportTime,
    int Function()? elapsedMs,
  }) : _elapsedMs = elapsedMs ?? _monotonicClock();

  static int Function() _monotonicClock() {
    final clock = Stopwatch()..start();
    return () => clock.elapsedMilliseconds;
  }

  final Future<void> Function(ListeningRecord) send;
  final bool reportTime;
  final int Function() _elapsedMs;
  Future<void> _pending = Future.value();
  Future<void> get pending => _pending;
  String? lastResult;
  bool _closed = false;
  Audiobook? _book;
  AudioChapter? _chapter;
  Duration _position = Duration.zero;
  int _unreportedMs = 0;
  int? _lastTick;
  double _speed = 1;
  bool _dirty = false;

  void start(Audiobook book, AudioChapter chapter, Duration initialPosition) {
    finish();
    if (_closed) return;
    _book = book;
    _chapter = chapter;
    _position = initialPosition;
  }

  void seek(Duration position) {
    _position = position;
    _lastTick = null;
  }

  void observe(AudioEngineSnapshot snapshot) {
    if (_closed || _book == null || snapshot.position.isNegative) return;
    final now = _elapsedMs();
    final previous = _lastTick;
    final running = snapshot.playing &&
        !snapshot.buffering &&
        !snapshot.completed &&
        snapshot.errorMessage == null;
    if (previous != null && snapshot.errorMessage == null) {
      final elapsed = now - previous;
      final moved = (snapshot.position - _position).inMilliseconds;
      // A seek (including a headset / system seek) is not listening time.
      if (elapsed > 0 &&
          moved > 0 &&
          _speed.isFinite &&
          _speed > 0 &&
          moved <= elapsed * _speed + 350) {
        _unreportedMs += math.min(elapsed, (moved / _speed).round());
        _dirty = true;
      }
    }
    _position = snapshot.position;
    _speed = snapshot.speed;
    _lastTick = running ? now : null;
    if (_unreportedMs >= 60000 ||
        !snapshot.playing ||
        snapshot.completed ||
        snapshot.errorMessage != null) {
      _flush();
    }
  }

  void _flush() {
    if (_closed || !_dirty || _book == null || _chapter == null) return;
    final record = ListeningRecord(
      book: _book!,
      chapter: _chapter!,
      position: _position,
      listenedSeconds: reportTime ? _unreportedMs ~/ 1000 : 0,
      updatedAt: DateTime.now(),
    );
    _dirty = false;
    _unreportedMs %= 1000;
    _pending = _pending.then((_) async {
      if (_closed) return;
      try {
        await send(record);
        lastResult = '上次提交已被音源接受';
      } on SourceAuthExpiredException {
        lastResult = '登录已失效，请重新登录';
        close();
      } catch (_) {
        lastResult = '上次提交失败，进度已保留在本机';
      }
    });
  }

  void finish() {
    _flush();
    _book = null;
    _chapter = null;
    _dirty = false;
    _lastTick = null;
    _unreportedMs = 0;
  }

  /// Drop outstanding reports on logout, account change or opt-out.
  void close() {
    _closed = true;
    finish();
  }
}
