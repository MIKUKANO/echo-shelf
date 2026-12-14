import 'dart:convert';
import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:echo_shelf/core/source/providers/declarative_api_provider.dart';
import 'package:echo_shelf/features/sources/login_navigation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Fixture implements SourceCredentialStore {
  @override
  Future<Map<String, String>> readCredentials(String id) async =>
      {'cookie': 'fixture=1'};
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('unexpected save');
}

void main() {
  test('only the official mobile page and QQ sign-in pages can open QQ', () {
    final qq = Uri.parse('mqqapi://openmobile/oauth');
    for (final page in [
      'https://m.lrts.me/login',
      'https://graph.qq.com/oauth2.0/authorize',
      'https://xui.ptlogin2.qq.com/'
    ]) {
      expect(LoginNavigation.canOpenQQ(Uri.parse(page), qq), isTrue);
    }
    for (final page in [
      'http://m.lrts.me',
      'https://m.lrts.me.example.org',
      'https://fakegraph.qq.com',
      'https://example.org'
    ]) {
      expect(LoginNavigation.canOpenQQ(Uri.parse(page), qq), isFalse);
    }
    expect(
        LoginNavigation.canOpenQQ(
            Uri.parse('https://m.lrts.me/login'), Uri.parse('intent://other')),
        isFalse);
  });

  test('guest replies cannot be saved as completed sign-ins', () async {
    const manifest = SourceManifest(
        id: 'lrts',
        name: '懒人听书',
        version: '1',
        lang: 'zh',
        type: 'api_json',
        baseUrl: 'https://m.lrts.me/ajax',
        description: '',
        rules: SourceRulesConfig(),
        auth: SourceAuthConfig(
            mode: 'web_login',
            checkEndpoint: '/getUserInfo',
            userInfoFields: {'userId': 'data.userId'}));
    Object? uid;
    final provider = DeclarativeApiSourceProvider(
        manifest: manifest,
        credentialStore: _Fixture(),
        httpClient: MockClient((r) async {
          expect(r.url.path, '/ajax/getUserInfo');
          return http.Response(
              jsonEncode({
                'status': 0,
                'data': {'userId': uid}
              }),
              200);
        }));
    for (final value in [null, 0, '-1', '']) {
      uid = value;
      await expectLater(
          provider.checkAuth(), throwsA(isA<SourceAuthExpiredException>()));
    }
    uid = 42;
    expect(await provider.checkAuth(), {'userId': '42'});
  });
}
