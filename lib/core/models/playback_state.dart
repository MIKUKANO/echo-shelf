/// Tracks playback position and speed per book/chapter.
class PlaybackProgress {
  const PlaybackProgress({
    required this.bookId,
    required this.chapterId,
    this.positionMs = 0,
    this.speed = 1.0,
    this.updatedAt,
  });

  final String bookId;
  final String chapterId;
  final int positionMs;
  final double speed;
  final DateTime? updatedAt;

  PlaybackProgress copyWith({
    String? chapterId,
    int? positionMs,
    double? speed,
    DateTime? updatedAt,
  }) {
    return PlaybackProgress(
      bookId: bookId,
      chapterId: chapterId ?? this.chapterId,
      positionMs: positionMs ?? this.positionMs,
      speed: speed ?? this.speed,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory PlaybackProgress.fromJson(Map<String, dynamic> json) {
    final rawUpdatedAt = json['updatedAt']?.toString();
    return PlaybackProgress(
      bookId: (json['bookId'] ?? '').toString(),
      chapterId: (json['chapterId'] ?? '').toString(),
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      speed: (json['speed'] as num?)?.toDouble() ?? 1.0,
      updatedAt: rawUpdatedAt != null && rawUpdatedAt.isNotEmpty
          ? DateTime.tryParse(rawUpdatedAt)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'bookId': bookId,
      'chapterId': chapterId,
      'positionMs': positionMs,
      'speed': speed,
      'updatedAt': updatedAt?.toIso8601String(),
    };
  }
}
