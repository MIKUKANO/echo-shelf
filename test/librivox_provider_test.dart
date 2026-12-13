import 'dart:convert';

import 'package:echo_shelf/core/source/providers/librivox_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('LibriVoxSourceProvider parses books and chapters from API JSON',
      () async {
    const samplePayload = {
      'books': [
        {
          'id': '123',
          'title': 'Alice in Wonderland',
          'description': '<p>Classic <b>story</b></p>',
          'language': 'English',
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
      return http.Response(
        jsonEncode(samplePayload),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      );
    });

    final provider = LibriVoxSourceProvider(httpClient: mockClient);
    final books = await provider.browseLatest();

    expect(books, hasLength(1));
    final book = books.first;
    expect(book.id, '123');
    expect(book.title, 'Alice in Wonderland');
    expect(book.author, 'Lewis Carroll');
    expect(book.description, 'Classic story');
    expect(book.totalChapters, 2);

    final chapters = await provider.getChapters('123');
    expect(chapters, hasLength(2));
    expect(chapters[0].title, 'Chapter 1');
    expect(chapters[0].durationMs, 320000);
    expect(chapters[1].streamUrl, 'https://example.com/ch2.mp3');
  });
}
