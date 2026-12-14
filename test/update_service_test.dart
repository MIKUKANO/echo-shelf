import 'dart:convert';
import 'dart:io';

import 'package:echo_shelf/core/update/app_version.dart';
import 'package:echo_shelf/core/update/update_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('update checker version matches the packaged application', () {
    final lines = File('pubspec.yaml').readAsLinesSync();
    expect(lines,
        contains('version: ${AppVersion.version}+${AppVersion.buildNumber}'));
  });

  group('AppVersion.compareSemVer', () {
    test('compares versions with v prefix and build metadata', () {
      expect(AppVersion.compareSemVer('v0.8.0', '0.7.0'), greaterThan(0));
      expect(AppVersion.compareSemVer('0.7.0+7', 'v0.7.0'), 0);
      expect(AppVersion.compareSemVer('0.6.9', '0.7.0'), lessThan(0));
      expect(AppVersion.compareSemVer('v1.0.0-beta', '0.9.9'), greaterThan(0));
    });
  });

  group('AppUpdateService', () {
    test('detects newer GitHub release and picks arm64-v8a APK first',
        () async {
      final client = MockClient((request) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'tag_name': 'v0.8.0',
            'name': 'EchoShelf v0.8.0',
            'body': '新增播放睡眠定时记忆',
            'html_url':
                'https://github.com/MIKUKANO/echo-shelf/releases/tag/v0.8.0',
            'published_at': '2026-12-20T08:00:00Z',
            'assets': [
              {
                'name': 'app-armeabi-v7a-release.apk',
                'browser_download_url': 'https://example.com/v7a.apk',
                'size': 21000000,
              },
              {
                'name': 'app-arm64-v8a-release.apk',
                'browser_download_url': 'https://example.com/arm64.apk',
                'size': 24000000,
              },
            ],
          })),
          200,
        );
      });

      final service = AppUpdateService(
        httpClient: client,
        currentVersion: '0.7.0',
      );
      final result = await service.checkForUpdates();

      expect(result.status, UpdateCheckStatus.updateAvailable);
      expect(result.release, isNotNull);
      expect(result.release!.tagName, 'v0.8.0');
      final asset = result.release!.preferredAndroidAsset();
      expect(asset, isNotNull);
      expect(asset!.name, 'app-arm64-v8a-release.apk');
    });

    test('returns upToDate when latest matches current version', () async {
      final client = MockClient((_) async {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'tag_name': 'v0.7.0',
            'name': 'EchoShelf v0.7.0',
            'html_url':
                'https://github.com/MIKUKANO/echo-shelf/releases/tag/v0.7.0',
            'assets': [],
          })),
          200,
        );
      });

      final service = AppUpdateService(
        httpClient: client,
        currentVersion: '0.7.0',
      );
      final result = await service.checkForUpdates();
      expect(result.status, UpdateCheckStatus.upToDate);
      expect(result.noReleasePublished, isFalse);
    });

    test('uses the direct release manifest on rate limiting', () async {
      final client = MockClient((request) async {
        if (request.url.host == 'api.github.com') {
          return http.Response('rate limit', 403);
        }
        expect(request.url.toString(),
            '${AppVersion.releasesPageUrl}/latest/download/tingyu-update.json');
        return http.Response(
            jsonEncode({'tag_name': 'v1.0.0', 'assets': []}), 200);
      });
      final result =
          await AppUpdateService(httpClient: client, currentVersion: '0.8.0')
              .checkForUpdates();
      expect(result.status, UpdateCheckStatus.updateAvailable);
      expect(result.release!.version, '1.0.0');
    });

    test('handles 404 when no release is published yet', () async {
      final client = MockClient((_) async => http.Response('Not Found', 404));
      final service = AppUpdateService(
        httpClient: client,
        currentVersion: '0.7.0',
      );
      final result = await service.checkForUpdates();
      expect(result.status, UpdateCheckStatus.upToDate);
      expect(result.noReleasePublished, isTrue);
    });

    test('returns error state when request throws', () async {
      final client = MockClient((_) async => throw Exception('offline'));
      final service = AppUpdateService(
        httpClient: client,
        currentVersion: '0.7.0',
      );
      final result = await service.checkForUpdates();
      expect(result.status, UpdateCheckStatus.error);
      expect(result.errorMessage, contains('offline'));
    });
  });
}
