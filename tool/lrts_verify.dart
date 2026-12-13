// 懒人听书加密音质联调工具。
//
// 用真实账号 Cookie 请求 getListenPath，按 manifest 同样的规则判断是否需要
// QMC2 解密，并输出可直接用播放器/ffprobe 检查的标准音频文件。
//
// 用法：
//   dart run tool/lrts_verify.dart --cookie "<m.lrts.me 的 Cookie>" --book 123456
//   dart run tool/lrts_verify.dart --cookie "..." --book 123456 --quality 3 --out runs
//
// 说明：本工具只读取接口返回的地址与 ekey，不保存 Cookie。

import 'dart:convert';
import 'dart:io';

import 'package:echo_shelf/core/crypto/qmc2_media.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

const _apiBase = 'https://m.lrts.me/ajax';
const _userAgent = 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
    'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 '
    'Safari/604.1';

Future<void> main(List<String> argv) async {
  final args = _parseArgs(argv);
  final cookie = args['cookie'];
  final bookId = args['book'];
  final quality = args['quality'] ?? '2';
  final outDir = Directory(args['out'] ?? 'runs');

  if (cookie == null || cookie.isEmpty) {
    stderr.writeln('缺少 --cookie（m.lrts.me 登录后的完整 Cookie 头）');
    exitCode = 2;
    return;
  }
  if (bookId == null || bookId.isEmpty) {
    stderr.writeln('缺少 --book（书籍 id）');
    exitCode = 2;
    return;
  }

  final headers = <String, String>{
    'User-Agent': _userAgent,
    'Referer': 'https://m.lrts.me/',
    'Accept': 'application/json, text/plain, */*',
    'Cookie': cookie,
  };
  final client = http.Client();
  try {
    final chapters = await _fetchChapters(client, headers, bookId);
    if (chapters.isEmpty) {
      stderr.writeln('接口未返回章节列表（Cookie 可能已过期）');
      exitCode = 1;
      return;
    }
    final sectionArg = args['section'];
    final chapter = sectionArg == null
        ? chapters.first
        : chapters.firstWhere(
            (c) => c.section == int.tryParse(sectionArg),
            orElse: () => chapters.first,
          );
    stdout.writeln(
      '章节：#${chapter.section} ${chapter.title}（id=${chapter.id}）',
    );

    final info = await _fetchListenPath(
      client,
      headers,
      bookId: bookId,
      chapter: chapter,
      quality: quality,
    );
    final url = info.url;
    if (url.isEmpty) {
      stderr.writeln('接口未返回播放地址：${info.raw}');
      exitCode = 1;
      return;
    }

    final urlExtension = _extensionOf(url);
    final encrypted = info.ekey.isNotEmpty &&
        (const {'mgg', 'mflac', 'mmp4'}.contains(urlExtension) ||
            !const {
              'mp3',
              'm4a',
              'm4b',
              'aac',
              'ogg',
              'oga',
              'flac',
              'opus',
              'wav'
            }.contains(urlExtension));

    stdout.writeln(
      'quality=$quality url=…${url.length > 60 ? url.substring(url.length - 60) : url}',
    );
    stdout.writeln(
      'ekey=${info.ekey.isEmpty ? '(空)' : '${info.ekey.length} 字符'} '
      '→ ${encrypted ? '需要 QMC2 解密' : '明文音频，直接下载'}',
    );

    await outDir.create(recursive: true);
    if (!encrypted) {
      final plain =
          File(p.join(outDir.path, 'lrts_${chapter.id}_q$quality.bin'));
      final res = await client.get(Uri.parse(url), headers: headers);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        stderr.writeln('下载失败 HTTP ${res.statusCode}');
        exitCode = 1;
        return;
      }
      await plain.writeAsBytes(res.bodyBytes);
      stdout.writeln('已保存明文音频：${plain.path}（${res.bodyBytes.length} 字节）');
      return;
    }

    final media = await Qmc2MediaDownloader(client: client).downloadAndDecrypt(
      uri: Uri.parse(url),
      headers: headers,
      ekey: info.ekey,
      outputDir: outDir,
      fileStem: 'lrts_${chapter.id}_q$quality',
      onProgress: (received, total) {
        if (total > 0 && received % (512 * 1024) < 64 * 1024) {
          stdout.write('\r下载 ${(received / total * 100).toStringAsFixed(1)}%');
        }
      },
    );
    stdout.writeln(
      '\n解密完成：${media.file.path}（${await media.file.length()} 字节，'
      '${media.extension}）',
    );
    await _probe(media.file.path);
  } finally {
    client.close();
  }
}

class _Chapter {
  const _Chapter(
      {required this.id, required this.section, required this.title});

  final String id;
  final int? section;
  final String title;
}

class _ListenInfo {
  const _ListenInfo({required this.url, required this.ekey, required this.raw});

  final String url;
  final String ekey;
  final String raw;
}

Future<List<_Chapter>> _fetchChapters(
  http.Client client,
  Map<String, String> headers,
  String bookId,
) async {
  final uri = Uri.parse(
    '$_apiBase/getBookMenu?bookId=$bookId&pageNum=1&pageSize=50&sortType=0',
  );
  final body = await _getJson(client, uri, headers);
  final data = _unwrap(body);
  final rawList = data['list'] ?? data['data'] ?? data['menu'];
  final items = rawList is List ? rawList : const [];
  return items
      .whereType<Map>()
      .map((item) {
        return _Chapter(
          id: (item['id'] ?? item['resId'] ?? '').toString(),
          section: int.tryParse((item['section'] ?? '').toString()),
          title: (item['title'] ?? item['name'] ?? '').toString(),
        );
      })
      .where((c) => c.id.isNotEmpty)
      .toList();
}

Future<_ListenInfo> _fetchListenPath(
  http.Client client,
  Map<String, String> headers, {
  required String bookId,
  required _Chapter chapter,
  required String quality,
}) async {
  final section = chapter.section ?? 1;
  final uri = Uri.parse(
    '$_apiBase/getListenPath?entityId=$bookId&entityType=1'
    '&resId=${chapter.id}&section=$section&opType=0&quality=$quality',
  );
  final raw = await client.get(uri, headers: headers).then((r) => r.body);
  Map<String, dynamic> json;
  try {
    json = jsonDecode(raw) as Map<String, dynamic>;
  } catch (_) {
    return _ListenInfo(url: '', ekey: '', raw: _clip(raw));
  }
  final data = _unwrap(json);
  final url = (data['path'] ?? data['listenPath'] ?? '').toString();
  final ekey = (data['ekey'] ?? '').toString().trim();
  return _ListenInfo(url: url, ekey: ekey, raw: _clip(raw));
}

Future<Map<String, dynamic>> _getJson(
  http.Client client,
  Uri uri,
  Map<String, String> headers,
) async {
  final res = await client.get(uri, headers: headers);
  final body = jsonDecode(res.body);
  if (body is! Map<String, dynamic>) {
    throw StateError('接口响应不是 JSON 对象：${_clip(res.body)}');
  }
  return body;
}

Map<String, dynamic> _unwrap(Map<String, dynamic> body) {
  final status = body['apiStatus'] ?? body['status'];
  if (status is int && status != 0 && status != 200) {
    throw StateError('接口返回 status=$status msg=${body['msg']}');
  }
  final data = body['data'];
  if (data is Map<String, dynamic>) return data;
  if (data is String && data.isNotEmpty) {
    final decoded = jsonDecode(data);
    if (decoded is Map<String, dynamic>) return decoded;
  }
  return const {};
}

String _extensionOf(String url) {
  final path = Uri.tryParse(url)?.path ?? url;
  final ext = p.extension(path).toLowerCase();
  return ext.startsWith('.') ? ext.substring(1) : ext;
}

String _clip(String value) =>
    value.length > 300 ? '${value.substring(0, 300)}…' : value;

Future<void> _probe(String path) async {
  try {
    final result = await Process.run('ffprobe', [
      '-v',
      'error',
      '-show_entries',
      'format=format_name,duration,bit_rate',
      '-of',
      'default=nw=1',
      path,
    ]);
    if (result.exitCode == 0) {
      stdout.writeln('ffprobe:\n${result.stdout}'.trimRight());
    } else {
      stdout.writeln('ffprobe 未通过：${result.stderr}'.trimRight());
    }
  } on ProcessException {
    stdout.writeln('（未安装 ffprobe，跳过音频校验）');
  }
}

Map<String, String> _parseArgs(List<String> argv) {
  final result = <String, String>{};
  for (var i = 0; i < argv.length; i++) {
    final arg = argv[i];
    if (!arg.startsWith('--')) continue;
    final value =
        i + 1 < argv.length && !argv[i + 1].startsWith('--') ? argv[++i] : '';
    result[arg.substring(2)] = value;
  }
  return result;
}
