import 'dart:io';

import 'package:echo_shelf/core/source/providers/local_audio_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
      'OPF fills missing fields using author and narrator roles without reordering audio',
      () async {
    final dir = await Directory.systemTemp.createTemp('tingyu-opf-');
    addTearDown(() => dir.delete(recursive: true));
    await File(p.join(dir.path, '01.mp3')).writeAsString('audio');
    await File(p.join(dir.path, 'metadata.json'))
        .writeAsString('{"title":"本地书名"}');
    await File(p.join(dir.path, 'metadata.opf')).writeAsString('<metadata>');
    await File(p.join(dir.path, 'content.opf')).writeAsString('''
    <package xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
      <metadata>
        <dc:title>另一个书名</dc:title>
        <dc:creator opf:role="aut">作者甲</dc:creator>
        <dc:contributor id="n">主播乙</dc:contributor>
        <meta property="role" refines="#n">nrt</meta>
        <dc:subject>科幻</dc:subject>
        <dc:description>远方</dc:description>
      </metadata>
    </package>''');
    final source = LocalAudioSourceProvider(foldersReader: () => [dir.path]);
    final book = (await source.browseLatest()).single;
    expect(book.title, '本地书名');
    expect(book.author, '作者甲');
    expect(book.narrator, '主播乙');
    expect(book.tags, contains('科幻'));
    expect(book.description, '远方');
    expect(book.totalChapters, 1);
  });

  test(
      'local metadata is optional and never overrides audio paths or file order',
      () async {
    final dir = await Directory.systemTemp.createTemp('tingyu-local-');
    addTearDown(() => dir.delete(recursive: true));
    Future<File> put(String name, String text) =>
        File(p.join(dir.path, name)).writeAsString(text);
    await put('10.mp3', 'test');
    await put('2.mp3', 'test');
    await put('folder.png', 'a');
    await put('Cover.JPG', 'b');
    final metadata = await put('metadata.json',
        '{"title":"长夜","authors":["甲","乙"],"narrators":["丙"],"description":"简介","genres":["悬疑"],"tags":["悬疑","广播剧"],"cover":"../other.jpg","chapters":[{"start":0}]}');
    final source = LocalAudioSourceProvider(foldersReader: () => [dir.path]);
    final book = (await source.search('丙')).single;
    expect(book.title, '长夜');
    expect(book.author, '甲 / 乙');
    expect(book.narrator, '丙');
    expect(book.coverUrl, p.join(dir.path, 'Cover.JPG'));
    expect(book.tags, ['悬疑', '广播剧', '本地']);
    expect(
        (await source.getChapters(book.id)).map((c) => c.title), ['2', '10']);
    await metadata
        .writeAsString('{"metadata":{"title":"旧版","authors":[{"name":"作者"}]}}');
    expect((await source.browseLatest()).single.author, '作者');
    await metadata.writeAsString('broken');
    await put('desc.txt', '本地说明');
    final fallback = (await source.browseLatest()).single;
    expect(fallback.description, '本地说明');
    expect(fallback.title, p.basename(dir.path));
  });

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
