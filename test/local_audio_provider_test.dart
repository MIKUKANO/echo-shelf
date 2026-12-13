import 'dart:io';

import 'package:echo_shelf/core/source/providers/local_audio_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test('LocalAudioSourceProvider scans folders with natural chapter sorting',
      () async {
    final tempRoot =
        await Directory.systemTemp.createTemp('echo_shelf_local_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final bookDir = Directory(p.join(tempRoot.path, '三体有声剧'));
    await bookDir.create(recursive: true);

    await File(p.join(bookDir.path, '第10章.mp3')).writeAsBytes([1, 2, 3]);
    await File(p.join(bookDir.path, '第2章.mp3')).writeAsBytes([1, 2, 3]);
    await File(p.join(bookDir.path, '第1章.m4b')).writeAsBytes([1, 2, 3]);
    await File(p.join(bookDir.path, 'cover.jpg')).writeAsBytes([0xFF, 0xD8]);
    await File(p.join(bookDir.path, 'readme.txt')).writeAsString('ignore');

    final provider = LocalAudioSourceProvider(
      foldersReader: () => [tempRoot.path],
    );

    final books = await provider.browseLatest();
    expect(books, hasLength(1));
    final book = books.first;
    expect(book.title, '三体有声剧');
    expect(book.totalChapters, 3);
    expect(book.coverUrl, p.join(bookDir.path, 'cover.jpg'));

    final chapters = await provider.getChapters(book.id);
    expect(chapters.map((c) => c.title).toList(), ['第1章', '第2章', '第10章']);

    final stream = await provider.resolveStream(chapters.first);
    expect(stream.isLocalFile, isTrue);
  });
}
