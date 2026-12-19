import 'package:path/path.dart' as p;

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
  String get extension =>
      mediaExtension.isEmpty ? p.extension(localPath) : mediaExtension;

  factory CachedChapterRecord.fromJson(Map<String, dynamic> json) {
    final rawDate = json['downloadedAt']?.toString();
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
      section: section);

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
    };
  }
}
