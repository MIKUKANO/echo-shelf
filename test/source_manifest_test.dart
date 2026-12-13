import 'dart:convert';

import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses SourceRepoIndex JSON with v1.1 auth, playback, and rules', () {
    const rawJson = '''
{
  "schemaVersion": 1,
  "repoName": "EchoShelf 官方音源仓库",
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
      "id": "declarative-sample",
      "name": "Declarative Sample",
      "version": "1.1.0",
      "lang": "zh",
      "type": "api_json",
      "baseUrl": "https://example.com/ajax",
      "description": "Declarative source",
      "headers": {
        "User-Agent": "MobileUA"
      },
      "auth": {
        "mode": "web_login",
        "loginUrl": "https://example.com/login",
        "expiredStatuses": [481, "482"],
        "webView": {
          "allowExternalSchemes": ["mqqapi://"],
          "cookieDomains": ["https://example.com"],
          "successUrlPatterns": ["/user"],
          "interceptRedirectHosts": ["www.example.com"]
        },
        "fields": [
          {
            "key": "cookie",
            "label": "Cookie",
            "secret": true,
            "required": true
          }
        ]
      },
      "playback": {
        "supportsDownload": true,
        "mediaFormat": "m4a",
        "defaultQuality": "standard",
        "qualities": [
          {
            "id": "standard",
            "label": "48kbps M4A",
            "paramValue": "1",
            "format": "m4a",
            "default": true
          }
        ]
      },
      "rules": {
        "responseFormat": "json",
        "statusField": "status",
        "successValues": [0],
        "latest": {
          "path": "/latest?page={page}",
          "itemsPath": "list",
          "fields": {
            "id": "id",
            "title": "name"
          }
        }
      }
    }
  ]
}
''';

    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final index = SourceRepoIndex.fromJson(decoded);

    expect(index.schemaVersion, 1);
    expect(index.repoName, 'EchoShelf 官方音源仓库');
    expect(index.sources, hasLength(2));

    final sample = index.sources[1];
    expect(sample.headers['User-Agent'], 'MobileUA');
    expect(sample.auth.mode, 'web_login');
    expect(sample.auth.expiredStatuses, ['481', '482']);
    expect(sample.auth.webView?.allowExternalSchemes, ['mqqapi://']);
    expect(sample.playback?.mediaFormat, 'm4a');
    expect(sample.playback?.qualities.first.paramValue, '1');
    expect(sample.rules?.latest?.itemsPath, 'list');

    final roundTrip = SourceRepoIndex.fromJson(index.toJson());
    expect(roundTrip.sources[1].rules?.latest?.path, '/latest?page={page}');
  });
}
