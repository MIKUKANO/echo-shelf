/// Per-book playback configuration including skip intro/outro and playback speed.
class BookPlaybackSettings {
  const BookPlaybackSettings({
    this.skipIntroSec = 0,
    this.skipOutroSec = 0,
    this.speed = 1.0,
  });

  final int skipIntroSec;
  final int skipOutroSec;
  final double speed;

  BookPlaybackSettings copyWith({
    int? skipIntroSec,
    int? skipOutroSec,
    double? speed,
  }) {
    return BookPlaybackSettings(
      skipIntroSec: skipIntroSec ?? this.skipIntroSec,
      skipOutroSec: skipOutroSec ?? this.skipOutroSec,
      speed: speed ?? this.speed,
    );
  }

  factory BookPlaybackSettings.fromJson(Map<String, dynamic> json) {
    return BookPlaybackSettings(
      skipIntroSec: ((json['skipIntroSec'] as num?)?.toInt() ?? 0).clamp(0, 600),
      skipOutroSec: ((json['skipOutroSec'] as num?)?.toInt() ?? 0).clamp(0, 600),
      speed: ((json['speed'] as num?)?.toDouble() ?? 1.0).clamp(0.5, 3.0),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'skipIntroSec': skipIntroSec,
      'skipOutroSec': skipOutroSec,
      'speed': speed,
    };
  }
}
