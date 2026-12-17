import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/source_manifest.dart';

/// Fetches and parses subscribed source repository indexes (`index.min.json`).
class SourceRepoClient {
  SourceRepoClient({http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;

  Future<SourceRepoIndex> fetchIndex(String indexUrl) async {
    final uri = Uri.tryParse(indexUrl.trim());
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('仓库地址格式无效');
    }

    final response = await _httpClient.get(
      uri,
      headers: const {'Accept': 'application/json'},
    ).timeout(const Duration(seconds: 15));

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('拉取音源仓库失败 (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('音源仓库索引不是有效的 JSON 对象');
    }

    if (decoded['schemaVersion'] != 1 || decoded['sources'] is! List) {
      throw const FormatException('仓库索引版本或音源列表不正确');
    }
    final index = SourceRepoIndex.fromJson(decoded);
    final ids = <String>{};
    if (index.sources.length != (decoded['sources'] as List).length ||
        index.sources.any((s) =>
            !s.validId ||
            !ids.add(s.id) ||
            s.name.trim().isEmpty ||
            s.version.trim().isEmpty)) {
      throw const FormatException('音源标识重复、保留或清单信息不完整');
    }
    return index;
  }
}
