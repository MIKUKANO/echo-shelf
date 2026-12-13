/// Loop / chapter-end behavior options for audiobook playback.
enum PlaybackLoopMode {
  sequential,
  repeatOne,
  stopAfterChapter,
}

/// Per-book playback configuration including skip intro/outro, speed, and loop mode.
class BookPlaybackSettings {
  const BookPlaybackSettings({
    this.skipIntroSec = 0,
    this.skipOutroSec = 0,
    this.speed = 1.0,
    this.loopMode = PlaybackLoopMode.sequential,
  });

  final int skipIntroSec;
  final int skipOutroSec;
  final double speed;
  final PlaybackLoopMode loopMode;

  BookPlaybackSettings copyWith({
    int? skipIntroSec,
    int? skipOutroSec,
    double? speed,
    PlaybackLoopMode? loopMode,
  }) {
    return BookPlaybackSettings(
      skipIntroSec: skipIntroSec ?? this.skipIntroSec,
      skipOutroSec: skipOutroSec ?? this.skipOutroSec,
      speed: speed ?? this.speed,
      loopMode: loopMode ?? this.loopMode,
    );
  }

  factory BookPlaybackSettings.fromJson(Map<String, dynamic> json) {
    final rawLoop = json['loopMode']?.toString();
    final loopMode = PlaybackLoopMode.values.firstWhere(
      (m) => m.name == rawLoop,
      orElse: () => PlaybackLoopMode.sequential,
    );

    return BookPlaybackSettings(
      skipIntroSec: ((json['skipIntroSec'] as num?)?.toInt() ?? 0).clamp(0, 600),
      skipOutroSec: ((json['skipOutroSec'] as num?)?.toInt() ?? 0).clamp(0, 600),
      speed: ((json['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 3.0),
      loopMode: loopMode,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'skipIntroSec': skipIntroSec,
      'skipOutroSec': skipOutroSec,
      'speed': speed,
      'loopMode': loopMode.name,
    };
  }
}
