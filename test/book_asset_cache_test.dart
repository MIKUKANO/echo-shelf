import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/storage/book_asset_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const book = Audiobook(
      id: '1',
      sourceId: 'a',
      title: '长夜',
      narrator: '播讲',
      author: '作者',
      tags: ['悬疑'],
      description: '完整简介',
      totalChapters: 12,
      coverUrl: 'https://example.org/cover.jpg?token=do-not-save');
  const short = Audiobook(id: '1', sourceId: 'a', title: '长夜');
  const other = Audiobook(
      id: '1',
      sourceId: 'b',
      title: '长夜',
      author: '另一位',
      coverUrl: 'https://example.org/other');
  late Directory root;
  late List<int> png;
  late bool offline, broken;
  late int calls;
  final keep = <String>{};
  setUp(() async {
    root = await Directory.systemTemp.createTemp('tingyu-art-');
    offline = broken = false;
    calls = 0;
    keep.clear();
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(const ui.Color(0xff254365), ui.BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(16, 24);
    png = (await image.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    image.dispose();
    picture.dispose();
  });
  tearDown(() async {
    await root.delete(recursive: true);
  });
  Future<BookAssetCache> open() async {
    final cache = BookAssetCache(
        client: MockClient((request) async {
          calls++;
          expect(request.headers.containsKey('authorization'), false);
          return http.Response.bytes(
              broken ? utf8.encode('<html>unavailable</html>') : png, 200);
        }),
        offline: () => offline,
        protectedBooks: () => keep);
    await cache.init(root);
    addTearDown(cache.dispose);
    return cache;
  }

  test('cover, detailed description, and media art survive offline restart',
      () async {
    final cache = await open();
    await Future.wait(
            [cache.remember(book, detail: true), cache.ensureCover(book)])
        .timeout(const Duration(seconds: 5));
    await cache.remember(short);
    expect(calls, 1);
    expect(await File(cache.coverPath(short)!).readAsBytes(), png);
    final json = root
        .listSync(recursive: true)
        .whereType<File>()
        .singleWhere((f) => f.path.endsWith('.json'));
    expect(await json.readAsString(), isNot(contains('do-not-save')));
    offline = true;
    final restored = await open();
    await restored.ensureCover(book, refresh: true);
    final full = restored.describe(short);
    expect(full.author, '作者');
    expect(full.narrator, '播讲');
    expect(full.totalChapters, 12);
    expect(full.description, '完整简介');
    expect(full.tags, ['悬疑']);
    expect(Uri.parse(restored.mediaCover(short)!).toFilePath(),
        cache.coverPath(book));
    expect(calls, 1);
  });

  test(
      'different sources never share a cover and clearing keeps protected books',
      () async {
    final cache = await open();
    await cache.remember(book);
    await cache.remember(other);
    final a = cache.coverPath(book)!;
    final b = cache.coverPath(other)!;
    expect(a, isNot(b));
    expect(cache.describe(other).author, '另一位');
    keep.add('a::1');
    await cache.trim(clear: true);
    expect(File(a).existsSync(), isTrue);
    expect(File(b).existsSync(), isFalse);
    offline = true;
    final restored = await open();
    expect(restored.coverPath(book), a);
    expect(restored.coverPath(other), isNull);
  });

  test('invalid replacement cannot overwrite a previously verified cover',
      () async {
    final cache = await open();
    await cache.remember(book);
    final original = cache.coverPath(book);
    broken = true;
    await cache.remember(
        const Audiobook(
            id: '1',
            sourceId: 'a',
            title: '更新书名',
            coverUrl: 'https://example.org/changed'),
        detail: true);
    expect(calls, 2);
    expect(cache.coverPath(short), original);
    expect(cache.describe(short).title, '更新书名');
    await cache.remember(other);
    expect(cache.coverPath(other), isNull);
    expect(cache.describe(other).author, '另一位');
  });

  test('truncated images and malformed sidecars do not block other books',
      () async {
    final cache = await open();
    await cache.remember(book);
    await cache.remember(other);
    final image = File(cache.coverPath(short)!);
    await image.writeAsBytes([]);
    await File('${image.parent.path}/${'f' * 64}.json').writeAsString('broken');
    final restored = await open();
    expect(restored.coverPath(short), isNull);
    expect(restored.describe(short).description, '完整简介');
    expect(restored.coverPath(other), isNotNull);
    await restored.ensureCover(book);
    expect(await File(restored.coverPath(short)!).readAsBytes(), png);
  });
}
