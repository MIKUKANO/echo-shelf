import 'package:path/path.dart' as p;

import 'audiobook.dart';

/// Persisted metadata for an offline-cached audio chapter file.
class CachedChapterRecord {
  const CachedChapterRecord({
    required this.bookKey,
    required this.bookTitle,
    required this.chapterId,
    required this.chapterTitle,
    required this.localPath,
    required this.fileSizeBytes,
    required this.downloadedAt,
    this.qualityId = '',
    this.section = 0,
    this.durationMs = 0,
    this.mediaExtension = '',
    this.bookSnapshot,
  });

  final String bookKey;
  final String bookTitle;
  final String chapterId;
  final String chapterTitle;
  final String localPath;
  final int fileSizeBytes;
  final DateTime downloadedAt;
  final String qualityId;
  final int section;
  final int durationMs;
  final String mediaExtension;

  /// Metadata captured when the chapter was downloaded. It lets the offline
  /// library render a book after its source has been removed or is unreachable.
  final Audiobook? bookSnapshot;
  String get extension =>
      mediaExtension.isEmpty ? p.extension(localPath) : mediaExtension;

  factory CachedChapterRecord.fromJson(Map<String, dynamic> json) {
    final rawDate = json['downloadedAt']?.toString();
    final rawBook = json['bookSnapshot'];
    return CachedChapterRecord(
      bookKey: (json['bookKey'] ?? '').toString(),
      bookTitle: (json['bookTitle'] ?? '').toString(),
      chapterId: (json['chapterId'] ?? '').toString(),
      chapterTitle: (json['chapterTitle'] ?? '').toString(),
      localPath: (json['localPath'] ?? '').toString(),
      fileSizeBytes: (json['fileSizeBytes'] as num?)?.toInt() ?? 0,
      qualityId: (json['qualityId'] ?? '').toString(),
      mediaExtension: json['mediaExtension']?.toString() ?? '',
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      section: (json['section'] as num?)?.toInt() ?? 0,
      downloadedAt: rawDate != null
          ? (DateTime.tryParse(rawDate) ??
              DateTime.fromMillisecondsSinceEpoch(0))
          : DateTime.fromMillisecondsSinceEpoch(0),
      bookSnapshot: rawBook is Map
          ? Audiobook.fromJson(Map<String, dynamic>.from(rawBook))
          : null,
    );
  }

  CachedChapterRecord atPath(String path) => CachedChapterRecord(
      bookKey: bookKey,
      bookTitle: bookTitle,
      chapterId: chapterId,
      chapterTitle: chapterTitle,
      localPath: path,
      mediaExtension: extension,
      fileSizeBytes: fileSizeBytes,
      downloadedAt: downloadedAt,
      qualityId: qualityId,
      durationMs: durationMs,
      section: section,
      bookSnapshot: bookSnapshot);

  Map<String, dynamic> toJson() {
    return {
      'bookKey': bookKey,
      'bookTitle': bookTitle,
      'chapterId': chapterId,
      'chapterTitle': chapterTitle,
      'localPath': localPath,
      'mediaExtension': extension,
      'fileSizeBytes': fileSizeBytes,
      'downloadedAt': downloadedAt.toIso8601String(),
      'qualityId': qualityId,
      'section': section,
      if (durationMs > 0) 'durationMs': durationMs,
      if (bookSnapshot != null) 'bookSnapshot': bookSnapshot!.toJson(),
    };
  }
}
