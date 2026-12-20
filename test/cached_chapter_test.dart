import 'package:flutter_test/flutter_test.dart';

import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/models/cached_chapter.dart';

void main() {
  test('cached chapter keeps an offline book snapshot across serialization',
      () {
    const book = Audiobook(
      id: 'book-1',
      sourceId: 'source-1',
      title: '离线书籍',
      author: '作者',
      narrator: '播讲者',
      coverUrl: 'https://example.com/cover.jpg',
      description: '简介',
      tags: ['悬疑', '完结'],
      totalChapters: 24,
    );
    final record = CachedChapterRecord(
      bookKey: 'source-1::book-1',
      bookTitle: book.title,
      chapterId: 'chapter-3',
      chapterTitle: '第三章',
      localPath: '/cache/0003.mp3',
      fileSizeBytes: 128,
      downloadedAt: DateTime.utc(2026, 1, 2),
      section: 3,
      durationMs: 120000,
      mediaExtension: '.mp3',
      bookSnapshot: book,
    );

    final restored = CachedChapterRecord.fromJson(record.toJson());
    expect(restored.bookSnapshot?.toJson(), book.toJson());
    expect(restored.atPath('/new/0003.mp3').bookSnapshot?.title, '离线书籍');
  });

  test('old cached chapter records remain readable without a snapshot', () {
    final record = CachedChapterRecord.fromJson({
      'bookKey': 'source-1::book-1',
      'bookTitle': '旧缓存',
      'chapterId': 'chapter-1',
      'chapterTitle': '第一章',
      'localPath': '/cache/0001.mp3',
      'fileSizeBytes': 10,
      'downloadedAt': '2026-01-02T00:00:00.000Z',
    });
    expect(record.bookSnapshot, isNull);
    expect(record.chapterTitle, '第一章');
  });
}
