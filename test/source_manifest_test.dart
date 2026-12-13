import 'dart:convert';

import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses Mihon-style SourceRepoIndex JSON with auth fields', () {
    const rawJson = '''
{
  "schemaVersion": 1,
  "repoName": "EchoShelf Official Sources",
  "repoUrl": "https://github.com/MIKUKANO/echo-shelf-sources",
  "sources": [
    {
      "id": "librivox",
      "name": "LibriVox 公开有声书",
      "version": "1.0.0",
      "lang": "en",
      "type": "api_json",
      "baseUrl": "https://librivox.org/api/feed/audiobooks",
      "description": "Public domain audiobooks",
      "author": "EchoShelf",
      "nsfw": false,
      "auth": {
        "mode": "none",
        "fields": []
      },
      "endpoints": {
        "latest": "/?format=json"
      }
    },
    {
      "id": "custom-webdav",
      "name": "Private WebDAV",
      "version": "1.0.0",
      "lang": "zh",
      "type": "webdav",
      "description": "Account-authenticated WebDAV source",
      "auth": {
        "mode": "basic",
        "fields": [
          {
            "key": "username",
            "label": "Username",
            "secret": false,
            "required": true
          },
          {
            "key": "password",
            "label": "Password",
            "secret": true,
            "required": true
          }
        ]
      }
    }
  ]
}
''';

    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final index = SourceRepoIndex.fromJson(decoded);

    expect(index.schemaVersion, 1);
    expect(index.repoName, 'EchoShelf Official Sources');
    expect(index.sources, hasLength(2));

    final librivox = index.sources[0];
    expect(librivox.id, 'librivox');
    expect(librivox.auth.requiresCredentials, isFalse);
    expect(librivox.endpoints['latest'], '/?format=json');

    final webdav = index.sources[1];
    expect(webdav.id, 'custom-webdav');
    expect(webdav.auth.requiresCredentials, isTrue);
    expect(webdav.auth.mode, 'basic');
    expect(webdav.auth.fields, hasLength(2));
    expect(webdav.auth.fields[1].secret, isTrue);
  });
}
