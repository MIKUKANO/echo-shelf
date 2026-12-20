import 'dart:async';
import 'dart:convert';
import 'package:echo_shelf/core/download/download_manager.dart';
import 'package:echo_shelf/core/models/audiobook.dart';
import 'dart:io';
import 'dart:typed_data';

import 'package:echo_shelf/core/crypto/qmc2.dart';
import 'package:echo_shelf/core/models/chapter.dart';
import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:echo_shelf/core/source/audio_source_provider.dart';
import 'package:echo_shelf/core/source/providers/declarative_api_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _MemoryCredStore implements SourceCredentialStore {
  _MemoryCredStore([Map<String, Map<String, String>>? initial])
      : _data = initial ?? {};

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

SourceManifest _buildSampleDeclarativeManifest({bool enableDecryption = true}) {
  return SourceManifest.fromJson({
    'id': 'sample-api',
    'name': '声明式测试源',
    'version': '1.1.0',
    'lang': 'zh',
    'type': 'api_json',
    'baseUrl': 'https://api.example.com/ajax',
    'description': '通用声明式 API 音源测试清单',
    'headers': {
      'User-Agent': 'MobileTestUA',
    },
    'auth': {
      'mode': 'web_login',
      'loginUrl': 'https://api.example.com/login',
      'checkEndpoint': '/getUserInfo',
      'cookieHeader': 'Cookie',
      'expiredStatuses': [481, 482],
      'userInfoFields': {
        'nickname': 'data.nickname',
        'vipExpireMs': 'data.vipExpireTime',
      },
      'fields': [
        {'key': 'cookie', 'label': 'Cookie', 'secret': true, 'required': true},
      ],
    },
    'playback': {
      'supportsDownload': true,
      'mediaFormat': 'm4a',
      'streamRequiresCookie': false,
      'defaultQuality': 'standard',
      'qualities': [
        {
          'id': 'standard',
          'label': '标准 M4A',
          'paramValue': '1',
          'format': 'm4a',
          'default': true,
        },
        {
          'id': 'high',
          'label': '高品质加密流',
          'paramValue': '2',
          'format': 'mgg',
          'requiresDecryption': true,
        },
      ],
      'streamHeaders': {'User-Agent': 'StreamUA'},
      'decryption': {
        'enabled': enableDecryption,
        'ekeyField': 'ekey',
        'encryptedExtensions': ['mgg', 'mflac'],
        'outputFormat': 'auto',
      },
    },
    'rules': {
      'responseFormat': 'json',
      'statusField': 'status',
      'successValues': [0, '0'],
      'messageField': 'msg',
      'latest': {
        'path': '/charts?page={page}',
        'requiresAuth': false,
        'itemsPath': 'list',
        'fields': {
          'id': 'entityId',
          'title': 'name',
          'author': 'author',
          'narrator': 'announcer',
          'coverUrl': 'cover',
          'description': 'desc',
          'totalChapters': 'sections',
          'tags': 'rankingInfo',
        },
      },
      'search': {
        'path': '/searchBook?keyWord={query}&pageNum={page}',
        'requiresAuth': true,
        'itemsPath': 'list',
        'fields': {
          'id': 'id',
          'title': 'name',
          'author': 'author',
        },
      },
      'detail': {
        'path': '/getBookDetail?id={bookId}',
        'requiresAuth': false,
        'dataPath': 'data.detail',
        'fields': {
          'id': 'id',
          'title': 'name',
          'author': 'author',
          'narrator': 'announcer',
          'coverUrl': 'bestCover|cover',
          'description': 'desc',
          'totalChapters': 'sections',
          'tags': 'fatherTypeName,type',
          'openingDurationSec': 'openingDuration',
          'endingDurationSec': 'endingDuration',
        },
      },
      'chapters': {
        'path':
            '/getBookMenu?bookId={bookId}&pageNum={page}&pageSize={pageSize}',
        'requiresAuth': false,
        'pageSize': 2,
        'maxPageSize': 50,
        'itemsPath': 'list',
        'totalPath': 'sections',
        'fields': {
          'id': 'id',
          'title': 'name',
          'section': 'section',
          'durationSec': 'length',
          'requiresAuthWhenPositive': 'payType',
        },
      },
      'stream': {
        'path':
            '/getListenPath?id={bookId}&resId={chapterId}&section={section}&quality={quality}',
        'requiresAuth': true,
        'dataPath': 'data',
        'fields': {
          'url': 'path|listenPath',
          'ekey': 'ekey',
        },
        'rejectIfNonEmpty': ['ekey'],
      },
    },
  });
}

void main() {
  test('account books require a valid private list; sync-only recent is hidden',
      () async {
    final store = _MemoryCredStore();
    final requests = <Uri>[];
    DeclarativeApiSourceProvider build(String path, {bool auth = true}) {
      final source = SourceManifest.fromJson({
        'id': 'books',
        'name': '示例',
        'type': 'api_json',
        'version': '1',
        'baseUrl': 'https://example.org',
        'rules': {
          'collection': {
            'path': path,
            'itemsPath': 'data.books',
            'requiresAuth': auth,
            'fields': {'id': 'book', 'title': 'name'}
          },
          'recent': {
            'path': '/recent',
            'requiresAuth': true,
            'itemsPath': 'data.books',
            'fields': {'id': 'book', 'lastPositionSec': 'sec'}
          }
        }
      });
      return DeclarativeApiSourceProvider(
          manifest: SourceManifest.fromJson(source.toJson()),
          credentialStore: store,
          httpClient: MockClient((request) async {
            requests.add(request.url);
            return http.Response(
                '{"data":{"books":[{"book":"7","name":"Seaside"}]}}', 200);
          }));
    }

    expect(build('//example.net/library').accountFeeds, isEmpty);
    expect(build('/library', auth: false).accountFeeds, isEmpty);
    final api = build('/library?page={page}');
    final feed = api.accountFeeds.single;
    expect(feed.title, '我的收藏');
    await expectLater(
        api.browseFeed(feed), throwsA(isA<SourceAuthExpiredException>()));
    expect(requests, isEmpty);
    await store.writeCredentials('books', {'cookie': 'fixture'});
    final book = (await api.browseFeed(feed, page: 2)).single;
    expect(book.id, '7');
    expect(book.title, 'Seaside');
    expect(requests.single.queryParameters['page'], '2');
  });

  test(
      'public actions omit stored login data and foreign API origins are refused',
      () async {
    var calls = 0;
    final provider = DeclarativeApiSourceProvider(
        manifest: const SourceManifest(
            id: 'demo',
            name: '示例',
            lang: 'zh',
            version: '1',
            type: 'api_json',
            description: '',
            baseUrl: 'https://api.example.org',
            rules: SourceRulesConfig(
                latest: SourceRuleAction(path: '/list', itemsPath: 'list'),
                detail: SourceRuleAction(
                    path: 'https://other.example.org/books',
                    requiresAuth: true))),
        credentialStore: _MemoryCredStore({
          'demo': {'cookie': 'fixture'}
        }),
        httpClient: MockClient((request) async {
          calls++;
          expect(request.headers.containsKey('Cookie'), isFalse);
          return http.Response('{"list":[]}', 200);
        }));
    expect(await provider.browseLatest(), isEmpty);
    await expectLater(provider.getDetail('1'), throwsFormatException);
    expect(calls, 1);
  });

  test('discovery rules survive import and map custom chart fields and periods',
      () async {
    final manifest = SourceManifest.fromJson({
      'id': 'demo',
      'name': '示例',
      'type': 'api_json',
      'baseUrl': 'https://example.org',
      'rules': {
        'categories': [
          {'id': 'history', 'title': '历史', 'query': '中国史'},
          {'id': 'history', 'title': '重复', 'query': '历史'},
          {
            'id': 'novel',
            'title': '小说',
            'action': {'path': '/genre?id={id}', 'itemsPath': 'data.list'}
          },
        ],
        'rankings': [
          {
            'id': '新&热',
            'title': '飙升榜',
            'periods': {'week': '周榜', 'all+time': '总榜'},
            'defaultPeriod': 'all+time',
            'action': {
              'path': '/charts?id={id}&range={period}&p={page}&size={pageSize}',
              'itemsPath': 'data.list',
              'fields': {'title': 'name'},
              'pageSize': 100,
              'maxPageSize': 30
            }
          },
          {
            'id': 'bad',
            'title': '缺少周期',
            'action': {'path': '/books?q={period}'}
          },
          {
            'id': 'other',
            'title': '外站',
            'action': {'path': '//other.example.com/feed'}
          },
          {
            'id': 'broken',
            'title': '错误格式',
            'action': {'path': '/list', 'pageSize': 'abc'}
          },
        ],
      }
    });
    final restored =
        SourceManifest.fromJson(jsonDecode(jsonEncode(manifest.toJson())));
    expect(restored.rules!.categories.map((f) => f.id), ['history', 'novel']);
    final requests = <http.Request>[];
    final provider = DeclarativeApiSourceProvider(
      manifest: restored,
      credentialStore: _MemoryCredStore({
        'demo': {'cookie': 'test'}
      }),
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response(
            '{"data":{"list":[{"id":42,"name":"Story"}]}}', 200);
      }),
    );
    expect(provider.categories.single.id, 'novel');
    final chart = provider.rankings.single;
    expect(chart.title, '飙升榜');
    expect((await provider.browseFeed(chart, page: 2)).single.title, 'Story');
    expect(requests.single.url.queryParameters,
        {'id': '新&热', 'range': 'all+time', 'p': '2', 'size': '30'});
    expect(requests.single.headers.containsKey('Cookie'), isFalse);
    await expectLater(
        provider.browseFeed(chart, period: 'month'), throwsArgumentError);
    expect(requests, hasLength(1));
  });

  test(
      'DeclarativeApiSourceProvider handles latest, detail, pagination, stream, and auth',
      () async {
    final tempRoot =
        await Directory.systemTemp.createTemp('echo_shelf_qmc2_test_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final plainBytes = Uint8List.fromList([
      0x4F,
      0x67,
      0x67,
      0x53,
      0x00,
      0x02,
      0x00,
      0x00,
      ...List<int>.generate(504, (i) => (i * 13 + 5) & 0xFF),
    ]);
    final rawKey = Uint8List.fromList(
      List<int>.generate(512, (i) => (i * 31 + 7) & 0xFF),
    );
    final ekey = Qmc2Key.encodeEkey(rawKey);
    final encryptedBytes = Uint8List.fromList(plainBytes);
    Qmc2Cipher.fromKey(Qmc2Key.fromEkey(ekey)).transformAt(0, encryptedBytes);

    final manifest = _buildSampleDeclarativeManifest();
    final creds = _MemoryCredStore({
      'sample-api': {'cookie': 'uid=100; v1-fixture-token'},
    });

    final client = MockClient((request) async {
      final path = request.url.path;
      final qp = request.url.queryParameters;
      if (request.url.host == 'cdn.example.com') {
        expect(request.headers['User-Agent'], 'StreamUA');
      } else {
        expect(request.headers['User-Agent'], 'MobileTestUA');
      }

      if (path.endsWith('/charts')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'status': 0,
            'list': [
              {
                'entityId': '9001',
                'name': '大奉打更人',
                'author': '卖报小郎君',
                'announcer': '头陀渊',
                'cover': 'https://img.example.com/1.jpg',
                'desc': '<p>简介文本</p>',
                'sections': 3,
                'rankingInfo': '热播榜第一',
              },
            ],
          })),
          200,
        );
      }

      if (path.endsWith('/getBookDetail')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'status': 0,
            'data': {
              'detail': {
                'id': '9001',
                'name': '大奉打更人',
                'author': '卖报小郎君',
                'announcer': '头陀渊',
                'bestCover': '',
                'cover': 'https://img.example.com/fallback.jpg',
                'desc': '正文简介',
                'sections': 3,
                'fatherTypeName': '有声小说',
                'type': '玄幻',
                'openingDuration': 12,
                'endingDuration': 18,
              },
            },
          })),
          200,
        );
      }

      if (path.endsWith('/getBookMenu')) {
        final page = qp['pageNum'];
        if (page == '1') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'status': 0,
              'sections': 3,
              'list': [
                {
                  'id': 'c1',
                  'name': '第1集',
                  'section': 1,
                  'length': 300,
                  'payType': 0
                },
                {
                  'id': 'c2',
                  'name': '第2集',
                  'section': 2,
                  'length': 320,
                  'payType': 1
                },
              ],
            })),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'status': 0,
            'sections': 3,
            'list': [
              {
                'id': 'c3',
                'name': '第3集',
                'section': 3,
                'length': 280,
                'payType': 1
              },
            ],
          })),
          200,
        );
      }

      if (path.endsWith('/a.mgg')) {
        return http.Response.bytes(encryptedBytes, 200);
      }

      if (path.endsWith('/getListenPath')) {
        expect(request.headers['Cookie'], 'uid=100; v1-fixture-token');
        expect(qp['quality'], '1');
        if (qp['resId'] == 'c-encrypted') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'status': 0,
              'data': {
                'path': 'https://cdn.example.com/a.mgg',
                'ekey': ekey,
              },
            })),
            200,
          );
        }
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'status': 0,
            'data': {
              'path': 'https://cdn.example.com/1.m4a',
              'ekey': '',
            },
          })),
          200,
        );
      }

      if (path.endsWith('/getUserInfo')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'status': 0,
            'data': {'nickname': '听书会员', 'vipExpireTime': 1800000000000},
          })),
          200,
        );
      }

      if (path.endsWith('/searchBook')) {
        return http.Response.bytes(
          utf8.encode(jsonEncode({'status': 481, 'msg': '请先登录'})),
          200,
        );
      }

      return http.Response('Not found', 404);
    });

    final provider = DeclarativeApiSourceProvider(
      manifest: manifest,
      credentialStore: creds,
      httpClient: client,
      decryptedCacheRootResolver: () async => tempRoot,
    );

    final latest = await provider.browseLatest();
    expect(latest, hasLength(1));
    expect(latest.first.title, '大奉打更人');
    expect(latest.first.description, '简介文本');

    final detail = await provider.getDetail('9001');
    expect(detail.coverUrl, 'https://img.example.com/fallback.jpg');
    expect(detail.tags, ['有声小说', '玄幻']);
    expect(detail.defaultSkipIntroSec, 12);
    expect(detail.defaultSkipOutroSec, 18);

    final chapters = await provider.getChapters('9001');
    expect(chapters, hasLength(3));
    expect(chapters[0].index, 0);
    expect(chapters[0].requiresAuth, isFalse);
    expect(chapters[1].index, 1);
    expect(chapters[1].requiresAuth, isTrue);
    expect(chapters[2].durationMs, 280000);

    final stream = await provider.resolveStream(chapters[1]);
    expect(stream.url, 'https://cdn.example.com/1.m4a');
    expect(stream.headers['User-Agent'], 'StreamUA');
    expect(stream.headers.containsKey('Cookie'), isFalse);

    final encryptedStream = await provider.resolveStream(
      const AudioChapter(
        id: 'c-encrypted',
        bookId: '9001',
        title: '加密集',
        index: 0,
      ),
    );
    expect(encryptedStream.isLocalFile, isTrue);
    expect(encryptedStream.url.endsWith('.ogg'), isTrue);
    expect(await File(encryptedStream.url).readAsBytes(), plainBytes);

    // A client without decryption enabled keeps the old protected-stream guard.
    final legacyProvider = DeclarativeApiSourceProvider(
      manifest: _buildSampleDeclarativeManifest(enableDecryption: false),
      credentialStore: creds,
      httpClient: client,
      decryptedCacheRootResolver: () async => tempRoot,
    );
    await expectLater(
      () => legacyProvider.resolveStream(
        const AudioChapter(
          id: 'c-encrypted',
          bookId: '9001',
          title: '加密集',
          index: 0,
        ),
      ),
      throwsA(isA<StateError>()),
    );

    final userInfo = await provider.checkAuth();
    expect(userInfo['nickname'], '听书会员');

    await expectLater(
      () => provider.search('大奉'),
      throwsA(isA<SourceAuthExpiredException>()),
    );
  });

  test(
      'DeclarativeApiSourceProvider decrypts a selected encrypted quality even without a file extension',
      () async {
    final tempRoot =
        await Directory.systemTemp.createTemp('echo_shelf_qmc2_quality_');
    addTearDown(() async {
      if (await tempRoot.exists()) {
        await tempRoot.delete(recursive: true);
      }
    });

    final plainBytes = Uint8List.fromList([
      0x4F,
      0x67,
      0x67,
      0x53,
      0x00,
      0x02,
      0x00,
      0x00,
      ...List<int>.generate(504, (i) => (i * 11 + 9) & 0xFF),
    ]);
    final ekey = Qmc2Key.encodeEkey(
      List<int>.generate(512, (i) => (i * 29 + 3) & 0xFF),
    );
    final encryptedBytes = Uint8List.fromList(plainBytes);
    Qmc2Cipher.fromKey(Qmc2Key.fromEkey(ekey)).transformAt(0, encryptedBytes);

    // 音质高（requiresDecryption）且 CDN 地址没有扩展名时，必须按音质声明解密。
    final client = MockClient((request) async {
      final path = request.url.path;
      if (path == '/stream') {
        return http.Response.bytes(encryptedBytes, 200);
      }
      if (path.endsWith('/getListenPath')) {
        expect(request.url.queryParameters['quality'], '2');
        return http.Response.bytes(
          utf8.encode(jsonEncode({
            'status': 0,
            'data': {
              'path': 'https://cdn.example.com/stream?id=1',
              'ekey': ekey,
            },
          })),
          200,
        );
      }
      return http.Response('Not found', 404);
    });

    final provider = DeclarativeApiSourceProvider(
      manifest: _buildSampleDeclarativeManifest(),
      credentialStore: _MemoryCredStore({
        'sample-api': {
          'cookie': 'uid=100; v1-fixture-token',
          '_quality': 'high'
        },
      }),
      httpClient: client,
      decryptedCacheRootResolver: () async => tempRoot,
    );

    final stream = await provider.resolveStream(
      const AudioChapter(
        id: 'c-quality',
        bookId: '9001',
        title: '高音质集',
        index: 0,
      ),
    );
    expect(stream.isLocalFile, isTrue);
    expect(stream.url.endsWith('.ogg'), isTrue);
    expect(await File(stream.url).readAsBytes(), plainBytes);
  });

  test(
      'offline audio reports progress before completion and uses original format',
      () async {
    final root =
        await Directory.systemTemp.createTemp('tingyu-offline-progress-');
    addTearDown(() => root.delete(recursive: true));
    final plain = Uint8List.fromList(
        'OggS.......................................................'
            .codeUnits);
    final key = Qmc2Key.encodeEkey(List.generate(512, (i) => (i + 5) & 255));
    final bytes = Uint8List.fromList(plain);
    Qmc2Cipher.fromKey(Qmc2Key.fromEkey(key)).transformAt(0, bytes);
    final payload = StreamController<List<int>>();
    final client = MockClient.streaming((request, _) async {
      if (request.url.host == 'cdn.example.com') {
        return http.StreamedResponse(payload.stream, 200,
            contentLength: bytes.length);
      }
      expect(request.url.queryParameters['quality'], '2');
      final data = utf8.encode(jsonEncode({
        'status': 0,
        'data': {'path': 'https://cdn.example.com/song.mgg', 'ekey': key}
      }));
      return http.StreamedResponse(Stream.value(data), 200);
    });
    final provider = DeclarativeApiSourceProvider(
        manifest: _buildSampleDeclarativeManifest(),
        credentialStore: _MemoryCredStore({
          'sample-api': {'cookie': 'test-fixture'}
        }),
        httpClient: client);
    final m = DownloadManager(
        qualityLookup: (_) => 'high',
        cacheRootResolver: () async => root,
        providerLookup: (_) => provider,
        loadRecords: () => [],
        saveRecords: (_) async {},
        httpClient: client);
    addTearDown(m.dispose);
    await m.init();
    final progress = Completer<void>(), done = Completer<void>();
    m.addListener(() {
      final task = m.activeTasks.firstOrNull;
      if (!progress.isCompleted &&
          task?.receivedBytes == 25 &&
          task?.totalBytes == bytes.length) {
        progress.complete();
      }
      if (task == null && !done.isCompleted) done.complete();
    });
    await m.enqueueChapter(
        const Audiobook(id: 'b', sourceId: 'sample-api', title: '样书'),
        const AudioChapter(id: 'c', bookId: 'b', title: '第一集', index: 0));
    payload.add(bytes.sublist(0, 25));
    await progress.future.timeout(const Duration(seconds: 5));
    expect(m.allRecords, isEmpty);
    payload.add(bytes.sublist(25));
    await payload.close();
    await done.future.timeout(const Duration(seconds: 5));
    final file = File(m.allRecords.single.localPath);
    expect(file.path, endsWith('.ogg'));
    expect(await file.readAsBytes(), plain);
    expect(root.listSync(recursive: true).whereType<File>(), hasLength(1));
  });

  test('declarative POST actions render placeholders into a JSON body',
      () async {
    late http.Request captured;
    final client = MockClient((request) async {
      captured = request;
      return http.Response(jsonEncode({'status': 0, 'list': []}), 200,
          headers: {'content-type': 'application/json'});
    });
    final manifest = SourceManifest.fromJson({
      'id': 'post-source',
      'name': 'POST 测试源',
      'version': '1.0.0',
      'lang': 'zh',
      'type': 'api_json',
      'description': '',
      'baseUrl': 'https://api.example.com',
      'rules': {
        'statusField': 'status',
        'successValues': [0],
        'categories': [
          {
            'id': 'history',
            'title': '历史',
            'action': {
              'method': 'POST',
              'path': '/books',
              'body': {'genre': '{id}', 'page': '{page}', 'size': '{pageSize}'},
              'itemsPath': 'list',
              'fields': {'id': 'id', 'title': 'title'},
            },
          }
        ],
      },
    });
    final provider = DeclarativeApiSourceProvider(
      manifest: manifest,
      credentialStore: _MemoryCredStore(),
      httpClient: client,
    );
    await provider.browseFeed(provider.categories.single, page: 2);
    expect(captured.method, 'POST');
    expect(jsonDecode(captured.body), {
      'genre': 'history',
      'page': '2',
      'size': '20',
    });
  });

  test(
      'native-only login sends declarative md5 form and promotes response token',
      () async {
    final requests = <http.Request>[];
    final manifest = SourceManifest.fromJson({
      'id': 'native-login',
      'name': '原生登录测试源',
      'version': '1',
      'lang': 'zh',
      'type': 'api_json',
      'baseUrl': 'https://api.example.com',
      'auth': {
        'mode': 'native_only',
        'nativeLogin': {
          'format': 'md5_form',
          'baseUrl': 'https://auth.example.com',
          'path': '/lrts/cgi/login/accountLogin',
          'method': 'POST',
          'passwordEncoding': 'md5',
          'captchaAppId': '',
          'fields': {
            'account': 'account',
            'password': 'accountPassport',
            'ticket': 'swipeTicket',
            'random': 'randStr',
          },
          'extraFields': {
            'tempAccount': '{account}',
            'platForm': '6',
          },
          'sessionPath': 'list.token|data.token|token',
          'sessionCookieName': 'token',
        },
        'checkEndpoint': '/getUserInfo',
        'userInfoFields': {
          'userId': 'data.userId',
          'nickname': 'data.nickname'
        },
        'fields': [
          {'key': 'cookie', 'label': 'Cookie', 'secret': true, 'required': true}
        ],
      },
      'rules': {
        'statusField': 'status',
        'successValues': [0, '0'],
        'messageField': 'msg',
      },
    });
    expect(manifest.nativeLogin, isNotNull);
    expect(manifest.auth.mode, 'native_only');
    const sessionValue = 'fixture-' 'session';

    final provider = DeclarativeApiSourceProvider(
      manifest: manifest,
      credentialStore: _MemoryCredStore(),
      httpClient: MockClient((request) async {
        requests.add(request);
        if (request.url.host == 'auth.example.com') {
          expect(request.method, 'POST');
          expect(request.headers['content-type'],
              contains('application/x-www-form-urlencoded'));
          final fields = Uri.splitQueryString(request.body);
          expect(fields['account'], 'alice');
          expect(fields['tempAccount'], 'alice');
          expect(fields['platForm'], '6');
          expect(fields['swipeTicket'], 'ticket');
          expect(fields['randStr'], 'random');
          expect(fields['accountPassport'], '5ebe2294ecd0e0f08eab7690d2a6ee69');
          return http.Response(
              '{"status":0,"list":{"token":"$sessionValue"}}', 200);
        }
        expect(request.url.path, '/getUserInfo');
        expect(request.headers['Cookie'], 'token=$sessionValue');
        return http.Response.bytes(
            utf8.encode('{"status":0,"data":{"userId":7,"nickname":"原生用户"}}'),
            200);
      }),
    );

    final session = await provider.signIn(
        account: 'alice',
        password: 'secret',
        ticket: 'ticket',
        random: 'random');
    expect(session.cookie, 'token=$sessionValue');
    expect(session.profile, {'userId': '7', 'nickname': '原生用户'});
    expect(requests, hasLength(2));
  });
}
