import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/audiobook.dart';
import '../../models/chapter.dart';
import '../../models/source_manifest.dart';
import '../audio_source_provider.dart';

/// Public-domain audiobook provider powered by the official LibriVox JSON API.
class LibriVoxSourceProvider implements AudioSourceProvider {
  LibriVoxSourceProvider({
    SourceManifest? manifest,
    http.Client? httpClient,
  })  : _manifest = manifest ??
            const SourceManifest(
              id: 'librivox',
              name: 'LibriVox 公开有声书',
              version: '1.0.0',
              lang: 'en',
              type: 'api_json',
              baseUrl: 'https://librivox.org/api/feed/audiobooks',
              description: '由志愿者朗读的公版领域免费有声书库（LibriVox 官方公开 API）。',
            ),
        _httpClient = httpClient ?? http.Client();

  final SourceManifest _manifest;
  final http.Client _httpClient;
  final Map<String, Audiobook> _bookCache = {};
  final Map<String, List<AudioChapter>> _chapterCache = {};

  @override
  SourceManifest get manifest => _manifest;

  String get _baseEndpoint => _manifest.baseUrl.isNotEmpty
      ? _manifest.baseUrl
      : 'https://librivox.org/api/feed/audiobooks';

  @override
  Future<List<Audiobook>> browseLatest({int page = 1}) async {
    const limit = 20;
    final offset = (page - 1).clamp(0, 1000) * limit;
    final uri = Uri.parse(
      '$_baseEndpoint/?format=json&extended=1&limit=$limit&offset=$offset',
    );
    return _fetchBooks(uri);
  }

  @override
  Future<List<Audiobook>> search(String query, {int page = 1}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return browseLatest(page: page);
    }
    const limit = 20;
    final offset = (page - 1).clamp(0, 1000) * limit;
    final encoded = Uri.encodeQueryComponent('^$trimmed');
    final uri = Uri.parse(
      '$_baseEndpoint/?format=json&extended=1&limit=$limit&offset=$offset&title=$encoded',
    );
    return _fetchBooks(uri);
  }

  @override
  Future<Audiobook> getDetail(String bookId) async {
    final cached = _bookCache[bookId];
    if (cached != null) return cached;

    final uri = Uri.parse(
      '$_baseEndpoint/?format=json&extended=1&id=${Uri.encodeQueryComponent(bookId)}',
    );
    final books = await _fetchBooks(uri);
    if (books.isEmpty) {
      throw StateError('未找到编号为 $bookId 的 LibriVox 有声书');
    }
    return books.first;
  }

  @override
  Future<List<AudioChapter>> getChapters(String bookId) async {
    final cached = _chapterCache[bookId];
    if (cached != null && cached.isNotEmpty) {
      return cached;
    }

    final uri = Uri.parse(
      '$_baseEndpoint/?format=json&extended=1&id=${Uri.encodeQueryComponent(bookId)}',
    );
    await _fetchBooks(uri);
    return _chapterCache[bookId] ?? const [];
  }

  @override
  Future<AudioStreamSource> resolveStream(AudioChapter chapter) async {
    return AudioStreamSource(
      url: chapter.streamUrl,
      headers: chapter.headers,
    );
  }

  Future<List<Audiobook>> _fetchBooks(Uri uri) async {
    final response = await _httpClient.get(
      uri,
      headers: const {'Accept': 'application/json'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('LibriVox 请求失败 (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      return const [];
    }
    final rawBooks = decoded['books'];
    if (rawBooks is! List) {
      return const [];
    }

    final result = <Audiobook>[];
    for (final item in rawBooks) {
      if (item is! Map<String, dynamic>) continue;
      final parsed = _parseBook(item);
      if (parsed != null) {
        result.add(parsed);
      }
    }
    return result;
  }

  Audiobook? _parseBook(Map<String, dynamic> raw) {
    final id = (raw['id'] ?? '').toString().trim();
    final title = (raw['title'] ?? '').toString().trim();
    if (id.isEmpty || title.isEmpty) return null;

    final authors = <String>[];
    final rawAuthors = raw['authors'];
    if (rawAuthors is List) {
      for (final author in rawAuthors) {
        if (author is Map) {
          final first = (author['first_name'] ?? '').toString().trim();
          final last = (author['last_name'] ?? '').toString().trim();
          final full = [first, last].where((s) => s.isNotEmpty).join(' ');
          if (full.isNotEmpty) authors.add(full);
        }
      }
    }

    final sections = <AudioChapter>[];
    final rawSections = raw['sections'];
    if (rawSections is List) {
      for (var i = 0; i < rawSections.length; i++) {
        final sec = rawSections[i];
        if (sec is! Map) continue;
        final listenUrl = (sec['listen_url'] ?? '').toString().trim();
        if (listenUrl.isEmpty) continue;
        final secId = (sec['id'] ?? '${id}_$i').toString();
        final secTitle = (sec['title'] ?? 'Section ${i + 1}').toString().trim();
        final secNum = int.tryParse((sec['section_number'] ?? '').toString());
        final playtimeSec =
            int.tryParse((sec['playtime'] ?? '0').toString()) ?? 0;

        sections.add(
          AudioChapter(
            id: secId,
            bookId: id,
            title: secTitle.isEmpty ? 'Section ${i + 1}' : secTitle,
            index: secNum != null && secNum > 0 ? secNum - 1 : i,
            streamUrl: listenUrl,
            durationMs: playtimeSec * 1000,
          ),
        );
      }
    }

    final rawDesc = (raw['description'] ?? '').toString();
    final cleanDesc = rawDesc
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final lang = (raw['language'] ?? '').toString().trim();
    final cover = (raw['coverart_jpg'] ?? '').toString().trim();

    final book = Audiobook(
      id: id,
      sourceId: manifest.id,
      title: title,
      author: authors.join(' / '),
      coverUrl: cover,
      description: cleanDesc,
      tags: lang.isEmpty ? const [] : [lang],
      totalChapters: sections.length,
    );

    _bookCache[id] = book;
    if (sections.isNotEmpty) {
      _chapterCache[id] = sections;
    }
    return book;
  }
}
