import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../source/audio_source_provider.dart';
import 'audio_engine.dart';

/// Background audio handler integrating just_audio with Android/iOS media controls.
class EchoAudioHandler extends BaseAudioHandler with SeekHandler {
  EchoAudioHandler(this._player) {
    _eventSub = _player.playbackEventStream.listen(_broadcastPlaybackState);
    _playingSub = _player.playingStream.distinct().listen((playing) {
      _broadcastPlaybackState(_player.playbackEvent);
      _idle?.cancel();
      if (!playing && _player.processingState != ProcessingState.idle) {
        _idle = Timer(const Duration(minutes: 5), () {
          if (!_player.playing) unawaited(stop());
        });
      }
    });
    _durationSub = _player.durationStream.listen((duration) {
      final current = mediaItem.value;
      if (!switching &&
          current != null &&
          duration != null &&
          duration > Duration.zero &&
          current.duration != duration) {
        mediaItem.add(current.copyWith(duration: duration));
      }
    });
    _speedSub = _player.speedStream
        .listen((_) => _broadcastPlaybackState(_player.playbackEvent));
  }

  bool _hasPrevious = false, _hasNext = false;
  Timer? _idle;
  int rewindSeconds = 15, forwardSeconds = 30;
  late final StreamSubscription<bool> _playingSub;
  late final StreamSubscription<Duration?> _durationSub;
  late final StreamSubscription<double> _speedSub;
  final AudioPlayer _player;
  late final StreamSubscription<PlaybackEvent> _eventSub;

  Future<void> Function()? onSkipToNext;
  Future<void> Function()? onSkipToPrevious;

  bool switching = false;
  void updateNowPlaying(AudioTrackMeta meta, Duration? actualDuration) {
    _hasPrevious = meta.hasPrevious;
    _hasNext = meta.hasNext;
    final parsedArt =
        meta.artUri.trim().isNotEmpty ? Uri.tryParse(meta.artUri.trim()) : null;
    mediaItem.add(
      MediaItem(
        id: meta.id,
        album: meta.album,
        title: meta.title,
        artist: [meta.album, meta.artist]
            .where((v) => v.trim().isNotEmpty)
            .join(' · '),
        artUri: parsedArt != null && parsedArt.hasScheme ? parsedArt : null,
        duration: actualDuration ??
            (meta.duration > Duration.zero ? meta.duration : null),
      ),
    );
  }

  @override
  Future<void> play() async {
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    unawaited(_player.play().catchError((Object e) {
      debugPrint('系统播放失败 (${e.runtimeType})');
    }));
  }

  @override
  Future<void> onTaskRemoved() async {
    if (!_player.playing) await stop();
  }

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() async {
    _idle?.cancel();
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> rewind() async {
    final target = _player.position - Duration(seconds: rewindSeconds);
    await _player.seek(target < Duration.zero ? Duration.zero : target);
  }

  @override
  Future<void> fastForward() async {
    final total = _player.duration;
    var target = _player.position + Duration(seconds: forwardSeconds);
    if (total != null && target > total) {
      target = total;
    }
    await _player.seek(target);
  }

  @override
  Future<void> skipToNext() async {
    final cb = onSkipToNext;
    if (cb != null) await cb();
  }

  @override
  Future<void> skipToPrevious() async {
    final cb = onSkipToPrevious;
    if (cb != null) await cb();
  }

  @override
  Future<void> setSpeed(double speed) => _player.setSpeed(speed);

  void _broadcastPlaybackState(PlaybackEvent event) {
    if (switching) return;
    final playing = _player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          if (_hasPrevious) MediaControl.skipToPrevious,
          MediaControl.rewind,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.fastForward,
          if (_hasNext) MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices:
            _hasPrevious ? const [1, 2, 3] : const [0, 1, 2],
        processingState: const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[_player.processingState]!,
        playing: playing,
        updatePosition: _player.position,
        bufferedPosition: _player.bufferedPosition,
        speed: _player.speed,
      ),
    );
  }

  Future<void> release() async {
    _idle?.cancel();
    await _playingSub.cancel();
    await _speedSub.cancel();
    await _durationSub.cancel();
    await _eventSub.cancel();
  }
}

/// Production [AudioEngine] backed by just_audio, audio_service, and audio_session.
class JustAudioEngine implements AudioEngine, SystemSeekSteps {
  JustAudioEngine();

  final AudioPlayer _player = AudioPlayer();
  final StreamController<AudioEngineSnapshot> _stateController =
      StreamController<AudioEngineSnapshot>.broadcast();

  EchoAudioHandler? _handler;
  Future<void>? _initializing;
  int _rewind = 15, _forward = 30;

  @override
  void configureSeekSteps(int rewind, int forward) {
    _rewind = rewind;
    _forward = forward;
    _handler?.rewindSeconds = rewind;
    _handler?.forwardSeconds = forward;
  }

  bool _disposed = false;
  bool _switching = false;

  AudioEngineSnapshot _snapshot = const AudioEngineSnapshot();
  final List<StreamSubscription<dynamic>> _subs = [];
  Future<void> Function()? _onSkipToNext;
  Future<void> Function()? _onSkipToPrevious;

  @override
  Stream<AudioEngineSnapshot> get stateStream => _stateController.stream;

  @override
  void setSkipCallbacks({
    Future<void> Function()? onSkipToNext,
    Future<void> Function()? onSkipToPrevious,
  }) {
    _onSkipToNext = onSkipToNext;
    _onSkipToPrevious = onSkipToPrevious;
    _handler?.onSkipToNext = onSkipToNext;
    _handler?.onSkipToPrevious = onSkipToPrevious;
  }

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    if (_disposed) return;
    _subs.add(
      _player.playerStateStream.listen((state) {
        final buffering = state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering;
        final completed = state.processingState == ProcessingState.completed;
        _emit(
          _snapshot.copyWith(
            playing: state.playing,
            buffering: buffering,
            completed: completed,
          ),
        );
      }),
    );

    _subs.add(_player.errorStream.listen((error) {
      if (_disposed) return;
      _emit(_snapshot.copyWith(
          playing: false,
          buffering: false,
          completed: false,
          errorMessage: '音频中断，点击重试'));
    }));

    _subs.add(
      _player.positionStream.listen((_) {
        if (_player.processingState == ProcessingState.idle) return;
        // The stream can have an old tick in flight when the source changes.
        _emit(_snapshot.copyWith(position: _player.position, completed: false));
      }),
    );

    _subs.add(
      _player.durationStream.listen((dur) {
        if (dur != null) {
          _emit(_snapshot.copyWith(duration: dur));
        }
      }),
    );

    _subs.add(
      _player.speedStream.listen((speed) {
        _emit(_snapshot.copyWith(speed: speed));
      }),
    );

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
      // just_audio already handles focus interruptions and headphone removal.
    } catch (e) {
      debugPrint('音频焦点初始化失败 (${e.runtimeType})');
    }
    if (_disposed || !(Platform.isAndroid || Platform.isIOS)) return;

    try {
      _handler = await AudioService.init<EchoAudioHandler>(
        builder: () {
          final h = EchoAudioHandler(_player);
          h.forwardSeconds = _forward;
          h.rewindSeconds = _rewind;
          h.onSkipToNext = _onSkipToNext;
          h.onSkipToPrevious = _onSkipToPrevious;
          return h;
        },
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.echoshelf.app.audio',
          androidNotificationChannelName: '听屿音频播放',
          androidNotificationIcon: 'drawable/ic_stat_listening',
          androidStopForegroundOnPause: false,
          androidShowNotificationBadge: false,
          androidResumeOnClick: true,
          androidNotificationClickStartsActivity: true,
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
        ),
      );
    } catch (e) {
      debugPrint('系统媒体服务初始化失败 (${e.runtimeType})');
      _serviceUnavailable = true;
    }
  }

  bool _serviceUnavailable = false;
  bool get serviceUnavailable => _serviceUnavailable;
  int _generation = 0;
  void _start() {
    final generation = _generation;
    // play() finishes on pause or end of track, not when audio starts.
    unawaited(_player.play().catchError((Object error) {
      if (!_disposed && _generation == generation) {
        _emit(_snapshot.copyWith(
            playing: false, buffering: false, errorMessage: '播放失败，点击重试'));
      }
    }));
  }

  void _emit(AudioEngineSnapshot next) {
    if (_disposed || _switching) return;
    _snapshot = next;
    _stateController.add(next);
  }

  @override
  Future<void> loadAndPlay(
    AudioStreamSource source, {
    required AudioTrackMeta meta,
    Duration initialPosition = Duration.zero,
    double speed = 1.0,
  }) async {
    final generation = ++_generation;
    await initialize();
    if (_disposed || generation != _generation) return;
    final audioSource =
        source.isLocalFile && !source.url.startsWith('content://')
            ? AudioSource.file(source.url)
            : AudioSource.uri(
                Uri.parse(source.url),
                headers: source.headers.isEmpty ? null : source.headers,
              );

    _switching = true;
    _handler?.switching = true;
    try {
      final actualDuration = await _player.setAudioSource(
        audioSource,
        initialIndex: 0,
        initialPosition: initialPosition,
      );
      if (_disposed || generation != _generation) return;
      await _player.setSpeed(speed);
      if (_disposed || generation != _generation) return;
      _snapshot = AudioEngineSnapshot(
          loadId: meta.loadId,
          position: initialPosition,
          duration: actualDuration ?? meta.duration,
          speed: speed);
      _handler?.updateNowPlaying(meta, actualDuration);
    } finally {
      if (generation == _generation) {
        _switching = false;
        _handler?.switching = false;
      }
    }
    _emit(_snapshot);
    _start();
  }

  @override
  Future<void> play() async {
    await initialize();
    if (_player.processingState == ProcessingState.completed) {
      await _player.seek(Duration.zero);
    }
    _start();
  }

  @override
  Future<void> pause() async {
    await _player.pause();
  }

  @override
  Future<void> seek(Duration position) async {
    await _player.seek(position);
  }

  @override
  Future<void> setSpeed(double speed) async {
    await _player.setSpeed(speed);
  }

  @override
  Future<void> stop() async {
    _generation++;
    _switching = false;
    _handler?.switching = false;
    await _player.stop();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _generation++;
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    await _handler?.stop();
    await _handler?.release();
    await _player.dispose();
    await _stateController.close();
  }
}
