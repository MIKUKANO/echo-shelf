import 'dart:io';

import 'package:path/path.dart' as p;

import '../../models/audiobook.dart';
import '../../models/chapter.dart';
import '../../models/source_manifest.dart';
import '../audio_source_provider.dart';

/// Built-in local folder scanner supporting MP3, M4A, M4B, FLAC, OGG, OPUS, and WAV.
class LocalAudioSourceProvider implements AudioSourceProvider {
  LocalAudioSourceProvider({
    required List<String> Function() foldersReader,
  }) : _foldersReader = foldersReader;

  static const SourceManifest builtInManifest = SourceManifest(
    id: 'local-audio',
    name: '本地音频库',
    version: '1.0.0',
    lang: 'zh',
    type: 'local',
    description: 'App 内置本地音频目录扫描（MP3 / M4A / M4B / FLAC）。',
    author: 'EchoShelf',
  );

  static const Set<String> supportedExtensions = {
    '.mp3',
    '.m4a',
    '.m4b',
    '.flac',
    '.ogg',
    '.opus',
    '.wav',
  };

  static const List<String> coverFileNames = [
    'cover.jpg',
    'cover.jpeg',
    'cover.png',
    'folder.jpg',
    'folder.png',
  ];

  final List<String> Function() _foldersReader;
  final Map<String, Audiobook> _bookCache = {};
  final Map<String, List<AudioChapter>> _chapterCache = {};

  @override
  SourceManifest get manifest => builtInManifest;

  @override
  Future<List<Audiobook>> browseLatest({int page = 1}) async {
    if (page > 1) return const [];
    final folders = _foldersReader();
    final books = <Audiobook>[];
    final seenPaths = <String>{};

    for (final rootPath in folders) {
      final rootDir = Directory(rootPath);
      if (!await rootDir.exists()) continue;

      final rootBook = await _scanBookDirectory(rootDir);
      if (rootBook != null && seenPaths.add(rootBook.id)) {
        books.add(rootBook);
      }

      await for (final entity in rootDir.list(followLinks: false)) {
        if (entity is Directory) {
          final subBook = await _scanBookDirectory(entity);
          if (subBook != null && seenPaths.add(subBook.id)) {
            books.add(subBook);
          }
        }
      }
    }

    books.sort((a, b) => naturalCompare(a.title, b.title));
    return books;
  }

  @override
  Future<List<Audiobook>> search(String query, {int page = 1}) async {
    final all = await browseLatest(page: page);
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .where((book) => book.title.toLowerCase().contains(q))
        .toList();
  }

  @override
  Future<Audiobook> getDetail(String bookId) async {
    final cached = _bookCache[bookId];
    if (cached != null) return cached;
    final dir = Directory(bookId);
    if (!await dir.exists()) {
      throw StateError('本地有声书目录不存在：$bookId');
    }
    final scanned = await _scanBookDirectory(dir);
    if (scanned == null) {
      throw StateError('目录中未找到音频文件：$bookId');
    }
    return scanned;
  }

  @override
  Future<List<AudioChapter>> getChapters(String bookId) async {
    final cached = _chapterCache[bookId];
    if (cached != null) return cached;
    await getDetail(bookId);
    return _chapterCache[bookId] ?? const [];
  }

  @override
  Future<AudioStreamSource> resolveStream(AudioChapter chapter) async {
    return AudioStreamSource(
      url: chapter.streamUrl,
      isLocalFile: true,
    );
  }

  Future<Audiobook?> _scanBookDirectory(Directory dir) async {
    final audioFiles = <File>[];
    String coverPath = '';

    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final ext = p.extension(entity.path).toLowerCase();
      final base = p.basename(entity.path).toLowerCase();
      if (supportedExtensions.contains(ext)) {
        audioFiles.add(entity);
      } else if (coverPath.isEmpty && coverFileNames.contains(base)) {
        coverPath = entity.path;
      }
    }

    if (audioFiles.isEmpty) return null;

    audioFiles.sort(
      (a, b) => naturalCompare(p.basename(a.path), p.basename(b.path)),
    );

    final bookId = dir.path;
    final title = p.basename(dir.path);
    final chapters = List<AudioChapter>.generate(audioFiles.length, (i) {
      final file = audioFiles[i];
      return AudioChapter(
        id: file.path,
        bookId: bookId,
        title: p.basenameWithoutExtension(file.path),
        index: i,
        streamUrl: file.path,
      );
    });

    final book = Audiobook(
      id: bookId,
      sourceId: manifest.id,
      title: title,
      author: '本地音频库',
      coverUrl: coverPath,
      description: '共 ${chapters.length} 个本地音频文件 · $bookId',
      tags: const ['本地'],
      totalChapters: chapters.length,
    );

    _bookCache[bookId] = book;
    _chapterCache[bookId] = chapters;
    return book;
  }

  /// Compares strings with embedded numbers numerically (e.g. `第2章` < `第10章`).
  static int naturalCompare(String a, String b) {
    final tokenPattern = RegExp(r'(\d+|\D+)');
    final tokensA =
        tokenPattern.allMatches(a.toLowerCase()).map((m) => m.group(0)!).toList();
    final tokensB =
        tokenPattern.allMatches(b.toLowerCase()).map((m) => m.group(0)!).toList();

    final minLen =
        tokensA.length < tokensB.length ? tokensA.length : tokensB.length;
    for (var i = 0; i < minLen; i++) {
      final ta = tokensA[i];
      final tb = tokensB[i];
      final na = int.tryParse(ta);
      final nb = int.tryParse(tb);
      if (na != null && nb != null) {
        final cmp = na.compareTo(nb);
        if (cmp != 0) return cmp;
      } else {
        final cmp = ta.compareTo(tb);
        if (cmp != 0) return cmp;
      }
    }
    return tokensA.length.compareTo(tokensB.length);
  }
}
