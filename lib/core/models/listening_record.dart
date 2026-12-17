import 'audiobook.dart';
import 'chapter.dart';

/// A checkpoint contains the media position and the new wall-clock listening
/// time since the last checkpoint. They differ after a seek or speed change.
class ListeningRecord {
  const ListeningRecord({
    required this.book,
    required this.chapter,
    required this.position,
    required this.listenedSeconds,
    required this.updatedAt,
  });

  final Audiobook book;
  final AudioChapter chapter;
  final Duration position;
  final int listenedSeconds;
  final DateTime updatedAt;
}
