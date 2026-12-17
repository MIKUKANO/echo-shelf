import 'dart:convert';

import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:echo_shelf/core/source/providers/declarative_api_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _PublicStore implements SourceCredentialStore {
  @override
  Future<Map<String, String>> readCredentials(String id) async => {};
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('Unexpected write');
}

void main() {
  test('Declarative provider parses nested books and chapters from API JSON',
      () async {
    const samplePayload = {
      'books': [
        {
          'id': '123',
          'title': 'Alice in Wonderland',
          'description': '<p>Classic <b>story</b></p>',
          'language': 'English',
          'intro': 12999,
          'outro': 1,
          'coverart_jpg': '',
          'authors': [
            {'first_name': 'Lewis', 'last_name': 'Carroll'},
          ],
          'sections': [
            {
              'id': '1001',
              'section_number': '1',
              'title': 'Chapter 1',
              'listen_url': 'https://example.com/ch1.mp3',
              'playtime': '320',
            },
            {
              'id': '1002',
              'section_number': '2',
              'title': 'Chapter 2',
              'listen_url': 'https://example.com/ch2.mp3',
              'playtime': '410',
            },
          ],
        },
      ],
    };

    final mockClient = MockClient((request) async {
      if (request.url.path == '/list') {
        expect(request.url.queryParameters['offset'], '20');
      }
      return http.Response(
        jsonEncode(samplePayload),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final provider = DeclarativeApiSourceProvider(
        httpClient: mockClient,
        credentialStore: _PublicStore(),
        manifest: const SourceManifest(
            id: 'catalog',
            name: '书库',
            type: 'api_json',
            lang: 'en',
            description: '',
            version: '1',
            baseUrl: 'https://example.org',
            rules: SourceRulesConfig(
                latest: SourceRuleAction(
                    path: '/list?offset={offset}',
                    itemsPath: 'books',
                    fields: {
                      'authors': 'authors',
                      'authorFirst': 'first_name',
                      'authorLast': 'last_name',
                      'openingDurationMs': 'intro',
                      'endingDurationMs': 'outro',
                      'chapterItems': 'sections'
                    }),
                chapters: SourceRuleAction(
                    path: '/book?id={bookId}',
                    itemsPath: 'books.0.sections',
                    pageSize: 1,
                    fields: {
                      'section': 'section_number',
                      'durationSec': 'playtime',
                      'streamUrl': 'listen_url'
                    }))));
    final books = await provider.browseLatest(page: 2);

    expect(books, hasLength(1));
    final book = books.first;
    expect(book.id, '123');
    expect(book.title, 'Alice in Wonderland');
    expect(book.author, 'Lewis Carroll');
    expect(book.description, 'Classic story');
    expect(book.totalChapters, 2);
    expect(book.defaultSkipIntroSec, 12);
    expect(book.defaultSkipOutroSec, 0);

    final chapters = await provider.getChapters('123');
    expect(chapters, hasLength(2));
    expect(chapters[0].title, 'Chapter 1');
    expect(chapters[0].durationMs, 320000);
    expect((await provider.resolveStream(chapters[1])).url,
        'https://example.com/ch2.mp3');
  });
}
