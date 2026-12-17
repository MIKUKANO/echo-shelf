import 'dart:convert';
import 'package:echo_shelf/core/models/source_manifest.dart';

import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:echo_shelf/core/source/providers/rss_podcast_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemoryCredStore implements SourceCredentialStore {
  _MemoryCredStore(this._data);

  final Map<String, Map<String, String>> _data;

  @override
  Future<void> clearCredentials(String sourceId) async {
    _data.remove(sourceId);
  }

  @override
  Future<Map<String, String>> readCredentials(String sourceId) async {
    return _data[sourceId] ?? const {};
  }

  @override
  Future<void> writeCredentials(
    String sourceId,
    Map<String, String> values,
  ) async {
    _data[sourceId] = values;
  }
}

void main() {
  test('RssPodcastSourceProvider parses RSS 2.0 channel and episodes',
      () async {
    const sampleXml = '''
<?xml version="1.0" encoding="UTF-8"?>
<rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
  <channel>
    <title>夜读声栈</title>
    <description><![CDATA[<p>深夜有声电台</p>]]></description>
    <itunes:author>EchoHost</itunes:author>
    <itunes:image href="https://example.com/cover.jpg" />
    <item>
      <title>第 1 期：初遇</title>
      <guid>ep-1</guid>
      <enclosure url="https://example.com/ep1.mp3" type="audio/mpeg" />
      <itunes:duration>12:34</itunes:duration>
    </item>
    <item>
      <title>第 2 期：归途</title>
      <guid>ep-2</guid>
      <enclosure url="https://example.com/ep2.m4a" type="audio/mp4" />
      <itunes:duration>01:02:03</itunes:duration>
    </item>
  </channel>
</rss>
''';

    final mockClient = MockClient((request) async {
      return http.Response.bytes(
        utf8.encode(sampleXml),
        200,
        headers: {'content-type': 'application/xml; charset=utf-8'},
      );
    });

    final store = _MemoryCredStore({
      'feed-demo': {'feedUrl': 'https://example.com/feed.xml'},
    });

    final provider = RssPodcastSourceProvider(
      manifest: const SourceManifest(
          id: 'feed-demo',
          name: '播客',
          lang: 'zh',
          type: 'rss',
          version: '1',
          description: ''),
      credentialStore: store,
      httpClient: mockClient,
    );

    final books = await provider.browseLatest();
    expect(books, hasLength(1));
    final book = books.first;
    expect(book.title, '夜读声栈');
    expect(book.author, 'EchoHost');
    expect(book.coverUrl, 'https://example.com/cover.jpg');
    expect(book.description, '深夜有声电台');
    expect(book.totalChapters, 2);

    final chapters = await provider.getChapters(book.id);
    expect(chapters, hasLength(2));
    expect(chapters[0].title, '第 1 期：初遇');
    expect(chapters[0].durationMs, (12 * 60 + 34) * 1000);
    expect(chapters[1].durationMs, (3600 + 2 * 60 + 3) * 1000);
  });
}
