import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:echo_shelf/app/app_controller.dart';
import 'package:echo_shelf/core/models/audiobook.dart';
import 'package:echo_shelf/core/models/chapter.dart';
import 'package:echo_shelf/core/models/listening_record.dart';
import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:echo_shelf/core/player/audio_engine.dart';
import 'package:echo_shelf/core/source/providers/declarative_api_provider.dart';
import 'package:echo_shelf/features/sources/source_config_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine extends Fake implements AudioEngine {
  @override
  Stream<AudioEngineSnapshot> get stateStream => const Stream.empty();
  @override
  void setSkipCallbacks(
      {Future<void> Function()? onSkipToPrevious,
      Future<void> Function()? onSkipToNext}) {}
  @override
  Future<void> dispose() async {}
}

const _book = Audiobook(id: '41', sourceId: 'sample', title: '故事集');
const _chapters = [
  AudioChapter(id: '10', bookId: '41', title: '一', index: 0, durationMs: 90000),
  AudioChapter(
      id: '13', bookId: '41', title: '二', index: 51, durationMs: 110000),
];

Map<String, dynamic> _spec() => {
      'id': 'sample',
      'name': '样例',
      'type': 'api_json',
      'version': '2.0.0',
      'baseUrl': 'https://audio.example.org/api',
      'auth': {
        'mode': 'web_login',
        'checkEndpoint': '/me',
        'loginUrl': 'https://audio.example.org/login',
        'userInfoFields': {
          'userId': 'id|data.id',
          'nickname': 'name|data.name',
          'feeType': 'type'
        },
        'fields': [
          {'key': 'cookie', 'label': '会话', 'secret': true, 'required': true}
        ],
        'nativeLogin': {
          'phoneCode': {
            'requestPath': '/send.action',
            'requestBaseUrl': 'https://sms.example.org',
            'requestFields': {
              'phone': 'number',
              'ticket': 'proof',
              'random': 'nonce',
              'loginKey': 'key'
            },
            'path': '/sms',
            'fields': {'phone': 'number', 'code': 'pin', 'loginKey': 'key'},
          },
          'format': 'base64_json',
          'path': '/login',
          'captchaAppId': '123456',
          'termsUrl': 'https://audio.example.org/terms',
          'privacyUrl': 'https://audio.example.org/privacy',
          'fields': {
            'account': 'user',
            'password': 'pw',
            'ticket': 'proof',
            'random': 'nonce'
          },
        },
      },
      'rules': {
        'statusField': 'status',
        'successValues': [0],
        'chapters': {'path': '/chapters', 'pageSize': 50},
        'recent': {
          'path': '/history',
          'requiresAuth': true,
          'itemsPath': 'records',
          'fields': {
            'id': 'id',
            'chapterId': 'cid',
            'lastSection': 'num',
            'lastPositionSec': 'sec',
            'updatedAt': 'date'
          },
        },
        'progressSync': {
          'path': '/save',
          'listField': 'items',
          'match': {'type': 4, 'deleted': 0},
          'fields': {
            'bookId': 'id',
            'chapterId': 'cid',
            'section': 'num',
            'page': 'page',
            'positionSec': 'sec',
            'title': 'name',
            'listenedSec': 'duration',
            'updatedAt': 'time'
          },
        },
      }
    };

http.Response _json(Map<String, dynamic> data,
        {Map<String, String>? headers}) =>
    http.Response.bytes(utf8.encode(jsonEncode(data)), 200,
        headers: headers ?? const {});

Future<AppController> _controller(SourceManifest manifest,
    Future<http.Response> Function(http.Request) handler) async {
  SharedPreferences.setMockInitialValues({});
  final dir = Directory.systemTemp.createTempSync('source_account_');
  addTearDown(() => dir.deleteSync(recursive: true));
  final app = AppController(
      httpClient: MockClient(handler),
      audioEngine: _Engine(),
      autoSyncOnInit: false,
      cacheRootResolver: () async => dir);
  addTearDown(app.dispose);
  await app.init();
  await app.installSource(manifest);
  return app;
}

void main() {
  final manifest = SourceManifest.fromJson(_spec());
  test(
      'account and progress declarations round-trip, invalid hosts fail closed',
      () {
    final restored =
        SourceManifest.fromJson(jsonDecode(jsonEncode(manifest.toJson())));
    expect(restored.nativeLogin?.path, '/login');
    expect(restored.supportsProgressSync, isTrue);
    for (final invalid in [
      {'path': '//other.example/login'},
      {'captchaAppId': 'bad'},
      {'privacyUrl': 'https://other.example.org/privacy'},
    ]) {
      final source = _spec();
      (source['auth']['nativeLogin'] as Map).addAll(invalid);
      expect(SourceManifest.fromJson(source).nativeLogin, isNull);
    }
    final insecure = _spec()..['baseUrl'] = 'http://audio.example.org/api';
    expect(SourceManifest.fromJson(insecure).supportsProgressSync, isFalse);
    expect(SourceManifest.fromJson(insecure).nativeLogin, isNull);
  });

  test('plain form login submits form fields without URL parameters', () async {
    final data = _spec();
    data['auth']['nativeLogin']['format'] = 'form';
    final source = SourceManifest.fromJson(data);
    final app = await _controller(source, (request) async {
      if (request.url.path == '/api/login') {
        expect(request.bodyFields['user'], 'reader');
        expect(request.url.query, isEmpty);
        return _json({'status': 0},
            headers: {'set-cookie': 'session=verified; Secure'});
      }
      return _json({'status': 0, 'id': 72, 'name': '测试'});
    });
    final profile = await app.signInToSource(source,
        account: 'reader',
        password: 'sample',
        ticket: 'proof',
        random: 'value');
    expect(profile['nickname'], '测试');
  });

  test('invalid optional SMS declarations leave password login available', () {
    final sms = manifest.nativeLogin!.phoneCode!;
    for (final changes in [
      {'baseUrl': 'https://name@example.org'},
      {'baseUrl': 'http://example.org'},
      {'requestPath': '//example.org/send'},
      {'path': '/a/../login'},
      {'path': '/a//login'},
      {'requestPath': '/./code'},
      {
        'requestExtraFields': {'number': 'wrong'}
      },
      {
        'extraFields': {'pin': 'wrong'}
      },
      {
        'fields': {...sms.fields, 'code': 'number'}
      },
      {
        'requestFields': {...sms.requestFields, 'random': 'proof'}
      },
    ]) {
      final source = _spec();
      source['auth']['nativeLogin']['phoneCode'].addAll(changes);
      final native = SourceManifest.fromJson(source).nativeLogin;
      expect(native?.path, '/login');
      expect(native!.phoneCode, isNull);
    }
  });

  test(
      'SMS uses one country code and preserves the challenge in a single request',
      () async {
    final spec = _spec();
    final sms = spec['auth']['nativeLogin']['phoneCode'] as Map;
    sms.remove('requestBaseUrl');
    sms['requestFields'].remove('loginKey');
    sms['requestCountryCode'] = '+86';
    sms['requestExtraFields'] = {'copy': '{phone}'};
    sms['captchaAppId'] = '123456';
    final source = SourceManifest.fromJson(spec);
    final restored =
        SourceManifest.fromJson(jsonDecode(jsonEncode(source.toJson())));
    final config = restored.nativeLogin!.phoneCode!;
    for (final input in [
      '12345678901',
      '+86-12345678901',
      '0086 123 4567 8901'
    ]) {
      expect(config.requestNumber(input), '+86-12345678901');
      expect(config.localNumber(input), '12345678901');
    }
    expect(config.requestNumber('+1-12345678901'), isEmpty);
    expect(config.requestNumber('123456'), isEmpty);
    expect(config.requestNumber('+86-+86-12345678901'), isEmpty);
    var calls = 0;
    final app = await _controller(restored, (request) async {
      calls++;
      expect(request.method, 'GET');
      expect(request.url.host, 'audio.example.org');
      expect(request.url.path, '/api/send.action');
      expect(request.url.queryParameters, {
        'number': '+86-12345678901',
        'copy': '+86-12345678901',
        'proof': 'sample+test/=',
        'nonce': 'a+b'
      });
      expect(request.followRedirects, isFalse);
      expect(request.headers.containsKey('Cookie'), isFalse);
      return _json({'status': 0});
    });
    await expectLater(
        app.requestSourcePhoneCode(restored,
            phone: '12345678901', ticket: '', random: ''),
        throwsA(isA<SourceAuthExpiredException>()));
    expect(calls, 0);
    await app.requestSourcePhoneCode(restored,
        phone: '+86 12345678901', ticket: 'sample+test/=', random: 'a+b');
    expect(calls, 1);
    expect(await app.readSourceConfig('sample'), isEmpty);
  });

  testWidgets(
      'SMS rejection keeps native form and does not start the countdown or retry',
      (tester) async {
    var requests = 0;
    final app = await _controller(manifest, (request) async {
      requests++;
      if (requests == 1) {
        return _json({'status': 483, 'msg': 'private server message'});
      }
      return _json({'status': 0});
    });
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () =>
                        showSourceConfigSheet(context, app, manifest),
                    child: const Text('配置'))))));
    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap(find.text('配置'));
    await tap(find.text('短信登录'));
    await tester.enterText(
        find.widgetWithText(TextField, '手机号'), '12345678901');
    await tap(find.byType(Checkbox));
    await tap(find.text('获取验证码'));
    await tester.pump(const Duration(seconds: 3));
    expect(requests, 1);
    expect(find.textContaining('483'), findsOneWidget);
    expect(find.textContaining('private server message'), findsNothing);
    expect(find.text('获取验证码'), findsOneWidget);
    expect(find.text('短信验证码'), findsOneWidget);
    expect(find.text('验证码已发送，请查看短信'), findsNothing);
    await tap(find.text('获取验证码'));
    expect(requests, 2);
    expect(find.textContaining('483'), findsNothing);
    expect(find.text('验证码已发送，请查看短信'), findsOneWidget);
    expect(find.text('获取验证码'), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    expect(requests, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(await app.readSourceConfig('sample'), isEmpty);
  });

  const catalog = String.fromEnvironment('SOURCE_INDEX');
  if (catalog.isNotEmpty) {
    test('installed catalog keeps SMS request mapping on rejection and retry',
        () async {
      final raw = jsonDecode(await File(catalog).readAsString());
      for (final item in raw['sources'] as List) {
        final sms = item['auth']?['nativeLogin']?['phoneCode'];
        if (sms == null ||
            sms['requestCountryCode'] != '+86' ||
            (sms['requestMethod'] ?? 'GET') != 'GET') {
          continue;
        }
        final source = SourceManifest.fromJson(item);
        final installed =
            SourceManifest.fromJson(jsonDecode(jsonEncode(source.toJson())));
        final fields = sms['requestFields'];
        final endpoint =
            (sms['requestBaseUrl'] ?? item['baseUrl']) + sms['requestPath'];
        final status = item['rules']['statusField'] as String;
        final success = item['rules']['successValues'].first;
        var calls = 0;
        const number = '+86-12345678901';
        final app = await _controller(installed, (request) async {
          calls++;
          expect(request.method, 'GET');
          expect(request.url.toString().split('?').first, endpoint);
          expect(request.url.queryParameters, {
            fields['phone']: number,
            fields['ticket']: 'proof+$calls/=',
            fields['random']: 'nonce+$calls',
            if (fields['loginKey'] != null) fields['loginKey']: '',
            for (final entry in (sms['requestExtraFields'] ?? {}).entries)
              entry.key: entry.value
                  .replaceAll('{phone}', number)
                  .replaceAll('{ticket}', 'proof+$calls/=')
                  .replaceAll('{random}', 'nonce+$calls'),
          });
          expect(request.headers.containsKey('Cookie'), isFalse);
          expect(request.followRedirects, isFalse);
          return _json({status: calls == 1 ? 483 : success});
        });
        Future<void> send(int attempt) => app.requestSourcePhoneCode(installed,
            phone: '12345678901',
            ticket: 'proof+$attempt/=',
            random: 'nonce+$attempt');
        await expectLater(
            send(1),
            throwsA(isA<SourceAuthExpiredException>()
                .having((e) => e.message, 'status', contains('483'))));
        expect(calls, 1);
        await send(2);
        expect(calls, 2);
        expect(await app.readSourceConfig(installed.id), isEmpty);
      }
    });
  }

  test('SMS uses separate endpoints and verifies the session before saving',
      () async {
    final requests = <String>[];
    final app = await _controller(manifest, (request) async {
      requests.add(request.url.path);
      expect(request.followRedirects, isFalse);
      if (request.url.path == '/send.action') {
        expect(request.url.host, 'sms.example.org');
        expect(request.url.queryParameters['number'], '123456');
        expect(request.headers.containsKey('Cookie'), isFalse);
        return _json({'status': 0});
      }
      if (request.url.path == '/api/sms') {
        expect(request.method, 'POST');
        expect(
            request.bodyFields, {'number': '123456', 'pin': '0123', 'key': ''});
        return _json({'status': 0},
            headers: {'set-cookie': 'session=verified; Secure'});
      }
      expect(request.headers['cookie'], 'session=verified');
      return _json({'status': 0, 'id': 72, 'name': '测试'});
    });
    await app.requestSourcePhoneCode(manifest,
        phone: '123456', ticket: '', random: '');
    expect(await app.readSourceConfig('sample'), isEmpty);
    await app.signInToSourceWithPhoneCode(manifest,
        phone: '123456', code: '0123');
    expect(requests, ['/send.action', '/api/sms', '/api/me']);
    expect(
        await app.readSourceConfig('sample'), {'cookie': 'session=verified'});
  });

  test('SMS and password use independent hosts and ignore unrelated cookies',
      () async {
    final spec = _spec();
    spec['auth']['nativeLogin']['phoneCode'].addAll({
      'baseUrl': 'https://auth.example.org',
      'sessionPath': 'data.session',
      'sessionCookieName': 'sid',
    });
    final source = SourceManifest.fromJson(spec);
    final restored =
        SourceManifest.fromJson(jsonDecode(jsonEncode(source.toJson())));
    expect(
        restored.nativeLogin!.phoneCode!.baseUrl, 'https://auth.example.org');
    final requests = <String>[];
    final app = await _controller(restored, (request) async {
      requests.add(request.url.toString());
      if (request.url.host == 'auth.example.org') {
        return _json({
          'status': 0,
          'data': {'session': 'example'}
        }, headers: {
          'set-cookie': 'theme=dark; Secure'
        });
      }
      expect(request.headers['cookie'], 'sid=example');
      return _json({'status': 0, 'id': 42, 'name': '读者'});
    });
    await app.signInToSourceWithPhoneCode(restored,
        phone: '123456', code: '0123');
    expect(requests,
        ['https://auth.example.org/sms', 'https://audio.example.org/api/me']);
    expect((await app.readSourceConfig('sample'))['cookie'], 'sid=example');
  });

  test('a challenge result cannot turn a rejected login into a session',
      () async {
    final app = await _controller(
        manifest,
        (request) async =>
            _json({'status': 410, 'msg': 'sensitive server reply'}));
    await expectLater(
        app.signInToSource(manifest,
            account: 'reader',
            password: 'sample',
            ticket: 'interactive',
            random: 'value'),
        throwsA(isA<SourceAuthExpiredException>().having((e) => e.message,
            'message', allOf(contains('410'), isNot(contains('sensitive'))))));
    expect(await app.readSourceConfig('sample'), isEmpty);
  });

  test(
      'a native login replaces only a verified session and never saves the form',
      () async {
    var guest = true;
    var calls = 0;
    final app = await _controller(manifest, (request) async {
      calls++;
      expect(request.followRedirects, isFalse);
      expect(request.url.host, 'audio.example.org');
      if (request.url.path == '/api/login') {
        expect(request.method, 'POST');
        expect(request.url.query, isEmpty);
        expect(request.headers.containsKey('Cookie'), isFalse);
        expect(jsonDecode(utf8.decode(request.bodyBytes)), {
          'user': 'reader',
          'pw': base64Encode(utf8.encode('sample')),
          'proof': 'interactive',
          'nonce': 'value',
        });
        return _json({
          'status': 0
        }, headers: {
          'set-cookie':
              'test=demo; Path=/; HttpOnly; Secure, expired=x; Max-Age=0, bad=x; Domain=other.example'
        });
      }
      expect(request.url.path, '/api/me');
      expect(request.headers['cookie'], 'test=demo');
      return _json({'status': 0, 'id': guest ? 0 : 72, 'name': '小书童'});
    });
    await app.saveSourceConfig(
        'sample', {'cookie': 'test=previous', '_quality': 'high'});
    Future<Map<String, String>> signIn() => app.signInToSource(manifest,
        account: ' reader ',
        password: 'sample',
        ticket: 'interactive',
        random: 'value');
    await expectLater(signIn(), throwsA(isA<SourceAuthExpiredException>()));
    expect((await app.readSourceConfig('sample'))['cookie'], 'test=previous');
    guest = false;
    expect((await signIn())['nickname'], '小书童');
    expect(await app.readSourceConfig('sample'),
        {'cookie': 'test=demo', '_quality': 'high'});
    expect(calls, 4);
  });

  test(
      'missing verification, redirects, business errors and empty cookies cannot sign in',
      () async {
    var calls = 0;
    final app = await _controller(manifest, (request) async {
      calls++;
      return switch (calls) {
        1 => http.Response('', 302,
            headers: {'location': 'https://other.example.org'}),
        2 => _json({'status': 1}, headers: {'set-cookie': 'sample=invalid'}),
        3 => _json({}, headers: {'set-cookie': 'sample=invalid'}),
        _ => _json({'status': 0}),
      };
    });
    for (int i = 0; i <= 4; i++) {
      await expectLater(
          app.signInToSource(manifest,
              account: 'demo',
              password: 'demo',
              ticket: i == 0 ? '' : 'interactive',
              random: 'nonce'),
          throwsA(isA<Exception>()));
      expect(calls, i);
      expect(await app.readSourceConfig('sample'), isEmpty);
    }
  });

  test(
      'remote progress uses dates, deletion filters, actual section IDs, clamping and opt-in',
      () async {
    var calls = 0;
    var records = <Map<String, dynamic>>[];
    final app = await _controller(manifest, (request) async {
      expect(request.headers['cookie'], 'test=demo');
      expect(request.url.path, '/api/history');
      calls++;
      return _json({'status': 0, 'records': records});
    });
    const session = {'cookie': 'test=demo'};
    await app.saveSourceConfig('sample', session);
    Future<String?> pull() => app.pullListeningProgress(_book, _chapters);
    expect(await pull(), isNull);
    expect(calls, 0);
    await app.saveSourceConfig(
        'sample', {...session, AppController.syncProgressKey: 'true'});
    final base = {
      'id': 41,
      'type': 4,
      'deleted': 0,
      'num': 52,
      'sec': 5.5,
      'date': '2025-04-01 14:30:00'
    };
    records = [
      base,
      {...base, 'type': 2, 'sec': 99},
      {...base, 'deleted': 1, 'sec': 99},
      {...base, 'id': 42},
      {...base, 'cid': 87},
      {...base, 'sec': 'NaN'}
    ];
    expect(await pull(), '已同步云端进度');
    expect(app.getSavedProgress(_book)?.chapterId, '13');
    expect(app.getSavedProgress(_book)?.positionMs, 5500);
    records = [
      {...base, 'date': '2025-03-01 14:30:00', 'sec': 20},
      {...base, 'date': '', 'sec': 40}
    ];
    expect(await pull(), isNull);
    expect(app.getSavedProgress(_book)?.positionMs, 5500);
    records = [
      {...base, 'date': '2025-05-01 14:30:00', 'cid': 10, 'sec': 950}
    ];
    expect(await pull(), '已同步云端进度');
    expect(app.getSavedProgress(_book)?.positionMs, 90000);
    await app.saveSourceConfig('sample', {
      'cookie': 'test=new',
      AppController.syncProgressKey: 'true',
      AppController.reportTimeKey: 'true'
    });
    expect(await pull(), isNull);
    expect(calls, 3);
    expect(await app.readSourceConfig('sample'), {'cookie': 'test=new'});
  });

  test('changing sessions while a read is pending cancels the merge', () async {
    final requestStarted = Completer<void>();
    final reply = Completer<http.Response>();
    final app = await _controller(manifest, (request) async {
      requestStarted.complete();
      return reply.future;
    });
    await app.saveSourceConfig('sample', {'cookie': 'test=a'});
    await app.saveSourceConfig(
        'sample', {'cookie': 'test=a', AppController.syncProgressKey: 'true'});
    final pending = app.pullListeningProgress(_book, _chapters);
    await requestStarted.future;
    await app.saveSourceConfig('sample', {'cookie': 'test=b'});
    reply.complete(_json({
      'status': 0,
      'records': [
        {'type': 4, 'deleted': 0, 'id': 41, 'num': 1, 'sec': 25}
      ]
    }));
    expect(await pending, isNull);
    expect(app.getSavedProgress(_book), isNull);
  });

  test(
      'progress uploads a single mapped record with wall-time seconds, no redirect',
      () async {
    final app = await _controller(manifest, (request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/save');
      expect(request.followRedirects, isFalse);
      expect(request.headers['cookie'], 'test=demo');
      final body = jsonDecode(utf8.decode(request.bodyBytes));
      expect(jsonDecode(body['items'])['items'].single, {
        'id': 41,
        'cid': 13,
        'num': 52,
        'page': 2,
        'type': 4,
        'deleted': 0,
        'sec': 83,
        'duration': 16,
        'time': '2025-04-01 13:14:15',
        'name': '故事集'
      });
      return _json({'status': 0});
    });
    await app.saveSourceConfig('sample', {'cookie': 'test=demo'});
    final provider = app.providerFor('sample') as DeclarativeApiSourceProvider;
    await provider.writeProgress(ListeningRecord(
        book: _book,
        chapter: _chapters.last,
        position: const Duration(milliseconds: 83990),
        listenedSeconds: 16,
        updatedAt: DateTime(2025, 4, 1, 13, 14, 15)));
  });

  testWidgets(
      'default native form, alternative web and automatic profile with opt-in switches',
      (tester) async {
    final app = await _controller(
        manifest,
        (request) async => _json({
              'status': 0,
              'data': {'id': 72, 'name': '小书童'},
              'type': 1
            }));
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: Builder(
                builder: (context) => TextButton(
                    onPressed: () =>
                        showSourceConfigSheet(context, app, manifest),
                    child: const Text('配置'))))));
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('配置');
    expect(find.text('手机号或邮箱'), findsOneWidget);
    expect(find.text('密码'), findsOneWidget);
    await tap('验证并登录');
    expect(find.text('请先阅读并同意协议'), findsOneWidget);
    expect(find.text('登录'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, '手机号或邮箱'), 'reader');
    await tap('短信登录');
    await tap('获取验证码');
    expect(find.text('请先阅读并同意协议'), findsOneWidget);
    expect(find.text('短信验证码'), findsOneWidget);
    await tap('账号密码');
    expect(find.text('reader'), findsOneWidget);
    await tap('网页登录');
    expect(find.text('打开网页登录'), findsOneWidget);
    expect(find.text('密码'), findsNothing);
    await tap('取消');
    await app.saveSourceConfig('sample', {'cookie': 'test=demo'});
    await tap('配置');
    expect(find.text('小书童'), findsOneWidget);
    expect(find.text('VIP 会员'), findsOneWidget);
    expect(find.text('上报收听时长'), findsNothing);
    await tap('同步收听进度');
    await tap('上报收听时长');
    await tap('保存配置');
    final values = await app.readSourceConfig('sample');
    expect(values[AppController.syncProgressKey], 'true');
    expect(values[AppController.reportTimeKey], 'true');
    await tap('配置');
    await tap('退出登录');
    expect(find.text('手机号或邮箱'), findsOneWidget);
    expect(await app.readSourceConfig('sample'), isEmpty);
  });
}
