import 'dart:convert';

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

SourceManifest _buildSampleDeclarativeManifest() {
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
      ],
      'streamHeaders': {'User-Agent': 'StreamUA'},
    },
    'rules': {
      'responseFormat': 'json',
      'statusField': 'status',
      'successValues': [0, '0'],
      'messageField': 'msg',
      'latest': {
        'path': '/getBookRank?page={page}',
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
        'path': '/getBookMenu?bookId={bookId}&pageNum={page}&pageSize={pageSize}',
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
        'path': '/getListenPath?id={bookId}&resId={chapterId}&section={section}&quality={quality}',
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
  test('DeclarativeApiSourceProvider handles latest, detail, pagination, stream, and auth',
      () async {
    final manifest = _buildSampleDeclarativeManifest();
    final creds = _MemoryCredStore({
      'sample-api': {'cookie': 'uid=100; token=abc'},
    });

    final client = MockClient((request) async {
      expect(request.headers['User-Agent'], 'MobileTestUA');
      final path = request.url.path;
      final qp = request.url.queryParameters;

      if (path.endsWith('/getBookRank')) {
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
                {'id': 'c1', 'name': '第1集', 'section': 1, 'length': 300, 'payType': 0},
                {'id': 'c2', 'name': '第2集', 'section': 2, 'length': 320, 'payType': 1},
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
              {'id': 'c3', 'name': '第3集', 'section': 3, 'length': 280, 'payType': 1},
            ],
          })),
          200,
        );
      }

      if (path.endsWith('/getListenPath')) {
        expect(request.headers['Cookie'], 'uid=100; token=abc');
        expect(qp['quality'], '1');
        if (qp['resId'] == 'c-encrypted') {
          return http.Response.bytes(
            utf8.encode(jsonEncode({
              'status': 0,
              'data': {
                'path': 'https://cdn.example.com/a.mgg',
                'ekey': 'ENCRYPTED_704_CHARS',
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

    await expectLater(
      () => provider.resolveStream(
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
}
