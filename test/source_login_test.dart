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
    final base = Uri.parse('https://audio.example.org');
    final qq = Uri.parse('mqqapi://openmobile/oauth');
    for (final page in [
      'https://audio.example.org/login',
      'https://graph.qq.com/oauth2.0/authorize',
      'https://xui.ptlogin2.qq.com/'
    ]) {
      expect(LoginNavigation.canOpenQQ(Uri.parse(page), qq, base), isTrue);
    }
    for (final page in [
      'http://audio.example.org',
      'https://audio.example.org.example.org',
      'https://fakegraph.qq.com',
      'https://example.org'
    ]) {
      expect(LoginNavigation.canOpenQQ(Uri.parse(page), qq, base), isFalse);
    }
    expect(
        LoginNavigation.canOpenQQ(Uri.parse('https://audio.example.org/login'),
            Uri.parse('intent://other'), base),
        isFalse);
  });

  test('external login needs the declared method, scheme and top-level origin',
      () {
    bool allow(String page, String scheme,
            {bool main = true,
            List<String> methods = const ['qq', 'wechat', 'weibo'],
            bool declared = true}) =>
        LoginNavigation.canOpenExternal(
            page: Uri.parse(page),
            target: Uri.parse('$scheme://login/start'),
            mainFrame: main,
            methods: methods,
            base: Uri.parse('https://audio.example.org/api'),
            schemes: declared ? ['$scheme://'] : []);
    const login = 'https://audio.example.org/login';
    for (final scheme in [
      ...LoginNavigation.qqSchemes,
      'weixin',
      'wechat',
      'sinaweibo'
    ]) {
      expect(allow(login, scheme), isTrue);
      expect(allow(login, scheme, main: false), isFalse);
      expect(allow(login, scheme, methods: []), isFalse);
      expect(allow(login, scheme, declared: false), isFalse);
      expect(allow('https://unknown.example.org', scheme), isFalse);
    }
    expect(allow('https://open.weixin.qq.com', 'weixin'), isTrue);
    expect(allow('https://open.weixin.qq.com', 'mqqapi'), isFalse);
    expect(allow('https://open.weixin.qq.com.evil.example', 'wechat'), isFalse);
    expect(allow(login, 'intent'), isFalse);
  });

  test('partner shortcuts only list methods with a supported app link', () {
    expect(
        LoginNavigation.availablePartners(['qq', 'wechat', 'weibo'],
            ['mqqapi://', 'mqq://', 'weixin://', 'other://']),
        ['QQ', '微信']);
    expect(LoginNavigation.availablePartners([], ['weixin://']), isEmpty);
  });

  test('guest replies cannot be saved as completed sign-ins', () async {
    const manifest = SourceManifest(
        id: 'demo-api',
        name: '样例音源',
        version: '1',
        lang: 'zh',
        type: 'api_json',
        baseUrl: 'https://audio.example.org/ajax',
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
