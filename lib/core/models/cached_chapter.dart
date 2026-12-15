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
      fileSizeBytes: fileSizeBytes,
      downloadedAt: downloadedAt,
      qualityId: qualityId,
      section: section);

  Map<String, dynamic> toJson() {
    return {
      'bookKey': bookKey,
      'bookTitle': bookTitle,
      'chapterId': chapterId,
      'chapterTitle': chapterTitle,
      'localPath': localPath,
      'fileSizeBytes': fileSizeBytes,
      'downloadedAt': downloadedAt.toIso8601String(),
      'qualityId': qualityId,
      'section': section,
    };
  }
}
