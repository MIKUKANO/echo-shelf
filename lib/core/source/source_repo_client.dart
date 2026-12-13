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
    if (uri == null || !uri.hasScheme) {
      throw const FormatException('仓库地址格式无效');
    }

    final response = await _httpClient.get(
      uri,
      headers: const {'Accept': 'application/json'},
    );

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('拉取音源仓库失败 (HTTP ${response.statusCode})');
    }

    final decoded = jsonDecode(utf8.decode(response.bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('音源仓库索引不是有效的 JSON 对象');
    }

    return SourceRepoIndex.fromJson(decoded);
  }
}
