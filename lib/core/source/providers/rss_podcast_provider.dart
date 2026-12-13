import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:xml/xml.dart';

import '../../models/audiobook.dart';
import '../../models/chapter.dart';
import '../../models/source_manifest.dart';
import '../audio_source_provider.dart';

/// Standard RSS 2.0 / Podcast 2.0 feed provider reading user-configured URLs.
class RssPodcastSourceProvider implements AudioSourceProvider {
  RssPodcastSourceProvider({
    required SourceCredentialStore credentialStore,
    SourceManifest? manifest,
    http.Client? httpClient,
  })  : _credentialStore = credentialStore,
        _manifest = manifest ??
            const SourceManifest(
              id: 'podcast-rss',
              name: 'RSS 播客订阅',
              version: '1.0.0',
              lang: 'zh',
              type: 'rss',
              description: '通用标准 RSS / Podcast 2.0 音频订阅源，支持导入任意公开或个人订阅 Feed。',
              auth: SourceAuthConfig(
                mode: 'none',
                fields: [
                  SourceAuthField(
                    key: 'feedUrl',
                    label: 'RSS 订阅地址',
                    required: true,
                    placeholder: 'https://example.com/feed.xml',
                  ),
                ],
              ),
            ),
        _httpClient = httpClient ?? http.Client();

  final SourceCredentialStore _credentialStore;
  final SourceManifest _manifest;
  final http.Client _httpClient;

  final Map<String, Audiobook> _bookCache = {};
  final Map<String, List<AudioChapter>> _chapterCache = {};

  @override
  SourceManifest get manifest => _manifest;

  Future<List<String>> _configuredFeedUrls() async {
    final creds = await _credentialStore.readCredentials(manifest.id);
    final raw = (creds['feedUrl'] ?? '').trim();
    if (raw.isEmpty) return const [];
    return raw
        .split(RegExp(r'[\n,;]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  @override
  Future<List<Audiobook>> browseLatest({int page = 1}) async {
    if (page > 1) return const [];
    final urls = await _configuredFeedUrls();
    if (urls.isEmpty) return const [];

    final books = <Audiobook>[];
    for (final url in urls) {
      final parsed = await _fetchAndParseFeed(url);
      if (parsed != null) books.add(parsed);
    }
    return books;
  }

  @override
  Future<List<Audiobook>> search(String query, {int page = 1}) async {
    final all = await browseLatest(page: page);
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return all;
    return all
        .where(
          (b) =>
              b.title.toLowerCase().contains(q) ||
              b.author.toLowerCase().contains(q) ||
              b.description.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Future<Audiobook> getDetail(String bookId) async {
    final cached = _bookCache[bookId];
    if (cached != null) return cached;
    final parsed = await _fetchAndParseFeed(bookId);
    if (parsed == null) {
      throw StateError('无法加载 RSS 订阅：$bookId');
    }
    return parsed;
  }

  @override
  Future<List<AudioChapter>> getChapters(String bookId) async {
    final cached = _chapterCache[bookId];
    if (cached != null) return cached;
    await _fetchAndParseFeed(bookId);
    return _chapterCache[bookId] ?? const [];
  }

  @override
  Future<AudioStreamSource> resolveStream(AudioChapter chapter) async {
    return AudioStreamSource(
      url: chapter.streamUrl,
      headers: chapter.headers,
    );
  }

  Future<Audiobook?> _fetchAndParseFeed(String feedUrl) async {
    final uri = Uri.tryParse(feedUrl);
    if (uri == null || !uri.hasScheme) {
      throw FormatException('RSS 地址无效：$feedUrl');
    }

    final response = await _httpClient.get(
      uri,
      headers: const {'Accept': 'application/rss+xml, application/xml, text/xml'},
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('RSS 订阅请求失败 (HTTP ${response.statusCode})');
    }

    final document = XmlDocument.parse(utf8.decode(response.bodyBytes));
    final channel = document.findAllElements('channel').firstOrNull;
    if (channel == null) {
      throw const FormatException('RSS 内容缺少 channel 节点');
    }

    final title = _directChildText(channel, 'title') ?? uri.host;
    final description = _stripHtml(
      _directChildText(channel, 'description') ??
          _directChildText(channel, 'subtitle') ??
          '',
    );
    final author = _directChildText(channel, 'author') ??
        _directChildText(channel, 'managingEditor') ??
        '';
    final cover = _extractChannelCover(channel);

    final chapters = <AudioChapter>[];
    final items = channel.childElements.where((e) => e.name.local == 'item');
    var idx = 0;
    for (final item in items) {
      final enclosure = item.childElements
          .where((e) => e.name.local == 'enclosure')
          .firstOrNull;
      final audioUrl = enclosure?.getAttribute('url')?.trim() ?? '';
      if (audioUrl.isEmpty) continue;

      final epTitle = _directChildText(item, 'title') ?? '第 ${idx + 1} 集';
      final guid = _directChildText(item, 'guid') ?? audioUrl;
      final durationText = _directChildText(item, 'duration') ?? '';

      chapters.add(
        AudioChapter(
          id: guid,
          bookId: feedUrl,
          title: epTitle.trim(),
          index: idx,
          streamUrl: audioUrl,
          durationMs: parseDurationMs(durationText),
        ),
      );
      idx++;
    }

    final book = Audiobook(
      id: feedUrl,
      sourceId: manifest.id,
      title: title.trim().isEmpty ? uri.host : title.trim(),
      author: author.trim(),
      coverUrl: cover,
      description: description,
      tags: const ['RSS'],
      totalChapters: chapters.length,
    );

    _bookCache[feedUrl] = book;
    _chapterCache[feedUrl] = chapters;
    return book;
  }

  String? _directChildText(XmlElement parent, String localName) {
    final el =
        parent.childElements.where((e) => e.name.local == localName).firstOrNull;
    if (el == null) return null;
    final text = el.innerText.trim();
    return text.isEmpty ? null : text;
  }

  String _extractChannelCover(XmlElement channel) {
    for (final el in channel.childElements) {
      if (el.name.local == 'image') {
        final href = el.getAttribute('href')?.trim();
        if (href != null && href.isNotEmpty) return href;
        final urlChild = _directChildText(el, 'url');
        if (urlChild != null && urlChild.isNotEmpty) return urlChild;
      }
    }
    return '';
  }

  String _stripHtml(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  /// Parses `HH:MM:SS`, `MM:SS`, or plain seconds into milliseconds.
  static int parseDurationMs(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return 0;

    final plainSeconds = int.tryParse(trimmed);
    if (plainSeconds != null) {
      return plainSeconds.clamp(0, 864000) * 1000;
    }

    final parts = trimmed.split(':').map((p) => int.tryParse(p.trim())).toList();
    if (parts.any((p) => p == null)) return 0;

    if (parts.length == 2) {
      return ((parts[0]! * 60) + parts[1]!) * 1000;
    }
    if (parts.length == 3) {
      return ((parts[0]! * 3600) + (parts[1]! * 60) + parts[2]!) * 1000;
    }
    return 0;
  }
}
