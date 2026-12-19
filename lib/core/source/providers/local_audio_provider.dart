import 'dart:io';
import 'dart:convert';

import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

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
    author: '听屿',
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
    'cover.webp',
    'folder.jpg',
    'folder.png',
    'folder.jpeg',
    'folder.webp',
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
        .where((book) => [book.title, book.author, book.narrator, ...book.tags]
            .any((v) => v.toLowerCase().contains(q)))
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

  // Sidecars describe the book only. They cannot redirect playback or
  // point the scanner outside the selected directory.
  static String _text(Object? value) => value is String ? value.trim() : '';
  static Iterable<String> _names(Object? raw) {
    final values = raw is List ? raw : [raw];
    return values
        .map((v) => _text(v is Map ? v['name'] : v))
        .where((v) => v.isNotEmpty)
        .toSet();
  }

  static Future<String> _boundedText(File? file) async {
    if (file == null) return '';
    try {
      if (await file.length() > 1024 * 1024) return '';
      return (await file.readAsString())
          .trim()
          .replaceFirst(RegExp(r'^\uFEFF'), '');
    } on FileSystemException {
      return '';
    } on FormatException {
      return '';
    }
  }

  static Future<Map<String, dynamic>> _readMetadata(File? file) async {
    final content = await _boundedText(file);
    if (content.isEmpty) return const {};
    try {
      final data = jsonDecode(content);
      if (data is Map<String, dynamic>) {
        final nested = data['metadata'];
        return {...data, if (nested is Map<String, dynamic>) ...nested};
      }
    } on FormatException {
      // A damaged sidecar must not make the audio disappear.
    }
    return const {};
  }

  // Read only descriptive OPF elements. Ignore manifest paths and spine order:
  // audio discovery is always limited to files we already scanned.
  static Future<Map<String, dynamic>> _readOpf(File? file) async {
    final content = await _boundedText(file);
    if (content.isEmpty || content.contains('<!DOCTYPE')) return const {};
    try {
      final root = XmlDocument.parse(content).rootElement;
      final metadata = root.name.local == 'metadata'
          ? root
          : root.childElements
              .where((e) => e.name.local == 'metadata')
              .firstOrNull;
      if (metadata == null) return const {};
      final fields = <String, dynamic>{};
      final roles = <String, String>{
        for (final field in metadata.childElements)
          if (field.name.local == 'meta' &&
              field.getAttribute('property') == 'role' &&
              field.getAttribute('refines') != null)
            field.getAttribute('refines')!: field.innerText.trim().toLowerCase()
      };
      final authors = <String>[], narrators = <String>[], subjects = <String>[];
      for (final field in metadata.childElements) {
        final name = field.name.local;
        final value = field.innerText.trim();
        if (value.isEmpty) continue;
        if (name == 'title' || name == 'description') {
          fields.putIfAbsent(name, () => value);
        }
        if (name == 'subject') subjects.add(value);
        if (name != 'creator' && name != 'contributor') continue;
        final role = roles['#${field.getAttribute('id')}'] ??
            field.attributes
                .where((a) => a.name.local == 'role')
                .firstOrNull
                ?.value
                .trim()
                .toLowerCase();
        if (role == 'nrt' || role == 'narrator') {
          narrators.add(value);
        } else if (role == 'aut' ||
            role == 'author' ||
            (role == null && name == 'creator')) {
          authors.add(value);
        }
      }
      return {
        ...fields,
        'authors': authors,
        'narrators': narrators,
        'genres': subjects
      };
    } on XmlException {
      return const {};
    }
  }

  Future<Audiobook?> _scanBookDirectory(Directory dir) async {
    final audioFiles = <File>[];
    final sidecars = <String, File>{};

    await for (final entity in dir.list(followLinks: false)) {
      if (entity is! File) continue;
      final ext = p.extension(entity.path).toLowerCase();
      final base = p.basename(entity.path).toLowerCase();
      if (supportedExtensions.contains(ext)) {
        audioFiles.add(entity);
      } else if (coverFileNames.contains(base) ||
          base == 'metadata.json' ||
          base == 'metadata.opf' ||
          base == 'content.opf' ||
          base == 'desc.txt') {
        sidecars[base] = entity;
      }
    }

    if (audioFiles.isEmpty) return null;

    audioFiles.sort(
      (a, b) => naturalCompare(p.basename(a.path), p.basename(b.path)),
    );

    final bookId = dir.path;
    final coverPath = coverFileNames
            .map((name) => sidecars[name])
            .nonNulls
            .firstOrNull
            ?.path ??
        '';
    final metadata = await _readMetadata(sidecars['metadata.json']);
    var opf = await _readOpf(sidecars['metadata.opf']);
    if (opf.isEmpty) opf = await _readOpf(sidecars['content.opf']);
    String text(String key) =>
        _text(metadata[key]).isEmpty ? _text(opf[key]) : _text(metadata[key]);
    Iterable<String> names(String key, String alias) {
      final values = _names(metadata[key] ?? metadata[alias]);
      return values.isEmpty ? _names(opf[key]) : values;
    }

    final title = text('title');
    final authors = names('authors', 'author');
    final narrators = names('narrators', 'narrator');
    final tags = {
      ...names('genres', 'genre'),
      ..._names(metadata['tags']),
      '本地'
    };
    var description = text('description');
    if (description.isEmpty) {
      description = await _boundedText(sidecars['desc.txt']);
    }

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
      title: title.isEmpty ? p.basename(dir.path) : title,
      author: authors.isEmpty ? '本地音频库' : authors.join(' / '),
      narrator: narrators.join(' / '),
      coverUrl: coverPath,
      description:
          description.isEmpty ? '共 ${chapters.length} 个本地音频文件' : description,
      tags: tags.take(24).toList(),
      totalChapters: chapters.length,
    );

    _bookCache[bookId] = book;
    _chapterCache[bookId] = chapters;
    return book;
  }

  /// Compares strings with embedded numbers numerically (e.g. `第2章` < `第10章`).
  static int naturalCompare(String a, String b) {
    final tokenPattern = RegExp(r'(\d+|\D+)');
    final tokensA = tokenPattern
        .allMatches(a.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();
    final tokensB = tokenPattern
        .allMatches(b.toLowerCase())
        .map((m) => m.group(0)!)
        .toList();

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
