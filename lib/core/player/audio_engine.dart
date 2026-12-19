import '../source/audio_source_provider.dart';

/// Metadata passed to the platform media notification and audio engine.
class AudioTrackMeta {
  const AudioTrackMeta({
    required this.id,
    this.loadId = 0,
    required this.album,
    required this.title,
    this.artist = '',
    this.artUri = '',
    this.hasPrevious = false,
    this.hasNext = false,
    this.duration = Duration.zero,
  });

  final String id;
  final int loadId;
  final String album;
  final String title;
  final String artist;
  final String artUri;
  final bool hasPrevious;
  final bool hasNext;
  final Duration duration;
}

/// Snapshot of current playback engine state.
class AudioEngineSnapshot {
  const AudioEngineSnapshot({
    this.loadId,
    this.playing = false,
    this.buffering = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.speed = 1.0,
    this.completed = false,
    this.errorMessage,
  });

  final int? loadId;
  final bool playing;
  final bool buffering;
  final Duration position;
  final Duration duration;
  final double speed;
  final bool completed;
  final String? errorMessage;

  AudioEngineSnapshot copyWith({
    bool? playing,
    bool? buffering,
    Duration? position,
    Duration? duration,
    double? speed,
    bool? completed,
    String? errorMessage,
  }) {
    return AudioEngineSnapshot(
      loadId: loadId,
      playing: playing ?? this.playing,
      buffering: buffering ?? this.buffering,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      speed: speed ?? this.speed,
      completed: completed ?? this.completed,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Abstract audio engine interface separating playback implementation from UI/tests.
abstract class AudioEngine {
  Stream<AudioEngineSnapshot> get stateStream;

  void setSkipCallbacks({
    Future<void> Function()? onSkipToNext,
    Future<void> Function()? onSkipToPrevious,
  });

  Future<void> loadAndPlay(
    AudioStreamSource source, {
    required AudioTrackMeta meta,
    Duration initialPosition = Duration.zero,
    double speed = 1.0,
  });

  Future<void> play();

  Future<void> pause();

  Future<void> seek(Duration position);

  Future<void> setSpeed(double speed);

  Future<void> stop();

  Future<void> dispose();
}

abstract interface class SystemSeekSteps {
  void configureSeekSteps(int rewind, int forward);
}

/// System transport and audio focus events share the controller's playback intent.
enum AudioCommand { play, pause, stop, interrupt, regain, loss, unplug }

abstract interface class AudioCommandSource {
  void setCommandHandler(Future<void> Function(AudioCommand)? handler);
}

abstract interface class SystemQueueControls {
  void setSystemSeek(Future<void> Function(Duration)? seek);
  void updateNavigation({required bool previous, required bool next});
}
