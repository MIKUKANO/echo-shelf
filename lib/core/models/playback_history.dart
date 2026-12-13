import 'audiobook.dart';

/// Persisted entry representing a recently played audiobook and chapter position.
class PlaybackHistoryEntry {
  const PlaybackHistoryEntry({
    required this.book,
    required this.chapterId,
    required this.chapterTitle,
    required this.chapterIndex,
    required this.positionMs,
    required this.playedAt,
  });

  final Audiobook book;
  final String chapterId;
  final String chapterTitle;
  final int chapterIndex;
  final int positionMs;
  final DateTime playedAt;

  String get bookKey => '${book.sourceId}::${book.id}';

  factory PlaybackHistoryEntry.fromJson(Map<String, dynamic> json) {
    final rawBook = json['book'];
    final rawDate = json['playedAt']?.toString();
    return PlaybackHistoryEntry(
      book: rawBook is Map<String, dynamic>
          ? Audiobook.fromJson(rawBook)
          : const Audiobook(id: '', sourceId: '', title: ''),
      chapterId: (json['chapterId'] ?? '').toString(),
      chapterTitle: (json['chapterTitle'] ?? '').toString(),
      chapterIndex: (json['chapterIndex'] as num?)?.toInt() ?? 0,
      positionMs: (json['positionMs'] as num?)?.toInt() ?? 0,
      playedAt: rawDate != null
          ? (DateTime.tryParse(rawDate) ?? DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'book': book.toJson(),
      'chapterId': chapterId,
      'chapterTitle': chapterTitle,
      'chapterIndex': chapterIndex,
      'positionMs': positionMs,
      'playedAt': playedAt.toIso8601String(),
    };
  }
}
