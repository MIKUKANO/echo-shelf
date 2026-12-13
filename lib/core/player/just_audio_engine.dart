import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';

import '../source/audio_source_provider.dart';
import 'audio_engine.dart';

/// Background audio handler integrating just_audio with Android/iOS media controls.
class EchoAudioHandler extends BaseAudioHandler with SeekHandler {
  EchoAudioHandler(this._player) {
    _eventSub = _player.playbackEventStream.listen(_broadcastPlaybackState);
  }

  final AudioPlayer _player;
  late final StreamSubscription<PlaybackEvent> _eventSub;

  Future<void> Function()? onSkipToNext;
  Future<void> Function()? onSkipToPrevious;

  void updateNowPlaying(AudioTrackMeta meta) {
    final parsedArt =
        meta.artUri.trim().isNotEmpty ? Uri.tryParse(meta.artUri.trim()) : null;
    mediaItem.add(
      MediaItem(
        id: meta.id,
        album: meta.album,
        title: meta.title,
        artist: meta.artist.isEmpty ? 'EchoShelf' : meta.artist,
        artUri: parsedArt != null && parsedArt.hasScheme ? parsedArt : null,
        duration: meta.duration > Duration.zero ? meta.duration : null,
      ),
    );
  }

  @override
  Future<void> play() => _player.play();

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  @override
  Future<void> stop() async {
    await _player.stop();
    await super.stop();
  }

  @override
  Future<void> rewind() async {
    final target = _player.position - const Duration(seconds: 15);
    await _player.seek(target < Duration.zero ? Duration.zero : target);
  }

  @override
  Future<void> fastForward() async {
    final total = _player.duration;
    var target = _player.position + const Duration(seconds: 30);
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
    final playing = _player.playing;
    playbackState.add(
      playbackState.value.copyWith(
        controls: [
          MediaControl.skipToPrevious,
          MediaControl.rewind,
          if (playing) MediaControl.pause else MediaControl.play,
          MediaControl.fastForward,
          MediaControl.skipToNext,
        ],
        systemActions: const {
          MediaAction.seek,
          MediaAction.seekForward,
          MediaAction.seekBackward,
        },
        androidCompactActionIndices: const [1, 2, 3],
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
        queueIndex: 0,
      ),
    );
  }

  Future<void> release() async {
    await _eventSub.cancel();
  }
}

/// Production [AudioEngine] backed by just_audio, audio_service, and audio_session.
class JustAudioEngine implements AudioEngine {
  JustAudioEngine();

  final AudioPlayer _player = AudioPlayer();
  final StreamController<AudioEngineSnapshot> _stateController =
      StreamController<AudioEngineSnapshot>.broadcast();

  EchoAudioHandler? _handler;
  bool _initialized = false;
  bool _disposed = false;
  bool _resumeAfterInterruption = false;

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

  Future<void> _ensureInitialized() async {
    if (_initialized || _disposed) return;
    _initialized = true;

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

    _subs.add(
      _player.positionStream.listen((pos) {
        _emit(_snapshot.copyWith(position: pos, completed: false));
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
      _subs.add(
        session.becomingNoisyEventStream.listen((_) {
          _player.pause();
        }),
      );
      _subs.add(
        session.interruptionEventStream.listen((event) {
          if (event.begin) {
            if (event.type == AudioInterruptionType.duck) {
              _player.setVolume(0.35);
            } else if (_player.playing) {
              _resumeAfterInterruption = true;
              _player.pause();
            }
          } else {
            if (event.type == AudioInterruptionType.duck) {
              _player.setVolume(1.0);
            } else if (_resumeAfterInterruption &&
                event.type == AudioInterruptionType.pause) {
              _resumeAfterInterruption = false;
              _player.play();
            }
          }
        }),
      );
    } catch (_) {
      // AudioSession may be unavailable on non-mobile targets.
    }

    try {
      _handler = await AudioService.init<EchoAudioHandler>(
        builder: () {
          final h = EchoAudioHandler(_player);
          h.onSkipToNext = _onSkipToNext;
          h.onSkipToPrevious = _onSkipToPrevious;
          return h;
        },
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.echoshelf.app.audio',
          androidNotificationChannelName: 'EchoShelf 音频播放',
          androidNotificationOngoing: true,
          androidStopForegroundOnPause: true,
        ),
      );
    } catch (_) {
      // Fall back to direct AudioPlayer control when platform service isn't registered.
    }
  }

  void _emit(AudioEngineSnapshot next) {
    if (_disposed) return;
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
    await _ensureInitialized();
    _handler?.updateNowPlaying(meta);

    final audioSource = source.isLocalFile
        ? AudioSource.file(source.url)
        : AudioSource.uri(
            Uri.parse(source.url),
            headers: source.headers.isEmpty ? null : source.headers,
          );

    await _player.setAudioSource(
      audioSource,
      initialPosition: initialPosition,
    );
    await _player.setSpeed(speed);
    await _player.play();
  }

  @override
  Future<void> play() async {
    await _ensureInitialized();
    await _player.play();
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
    await _player.stop();
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    for (final sub in _subs) {
      await sub.cancel();
    }
    _subs.clear();
    await _handler?.release();
    await _player.dispose();
    await _stateController.close();
  }
}
