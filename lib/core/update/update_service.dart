import 'dart:convert';

import 'package:http/http.dart' as http;

import 'app_version.dart';

/// Downloadable release asset metadata from GitHub Releases.
class ReleaseAsset {
  const ReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
    this.digest = '',
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;
  final String digest;

  factory ReleaseAsset.fromJson(Map<String, dynamic> json) {
    return ReleaseAsset(
      name: (json['name'] ?? '').toString(),
      downloadUrl: (json['browser_download_url'] ?? '').toString(),
      digest: (json['digest'] ?? '').toString().toLowerCase(),
      sizeBytes: (json['size'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Parsed GitHub Release summary for update presentation.
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.version,
    required this.name,
    required this.body,
    required this.htmlUrl,
    required this.assets,
    this.publishedAt,
  });

  final String tagName;
  final String version;
  final String name;
  final String body;
  final String htmlUrl;
  final DateTime? publishedAt;
  final List<ReleaseAsset> assets;

  /// Prefer the ABI of the running app, keeping Flutter split version codes consistent.
  ReleaseAsset? preferredAndroidAsset({String abi = 'arm64-v8a'}) {
    ReleaseAsset? universal;
    for (final asset in assets) {
      final name = asset.name.toLowerCase();
      if (asset.downloadUrl.isEmpty ||
          !name.endsWith('.apk') ||
          name.contains('debug')) {
        continue;
      }
      if (name.contains(abi)) return asset;
      if (name.contains('universal') || name == 'app-release.apk') {
        universal = asset;
      }
    }
    return universal;
  }

  factory AppReleaseInfo.fromGitHubJson(Map<String, dynamic> json) {
    final rawTag = (json['tag_name'] ?? '').toString().trim();
    final version = rawTag.startsWith('v') || rawTag.startsWith('V')
        ? rawTag.substring(1)
        : rawTag;
    final rawName = (json['name'] ?? '').toString().trim();
    final rawPublished = (json['published_at'] ?? '').toString().trim();
    final rawAssets = json['assets'];
    final assets = rawAssets is List
        ? rawAssets
            .whereType<Map<String, dynamic>>()
            .map(ReleaseAsset.fromJson)
            .toList()
        : const <ReleaseAsset>[];

    return AppReleaseInfo(
      tagName: rawTag,
      version: version,
      name: rawName.isNotEmpty ? rawName : rawTag,
      body: (json['body'] ?? '').toString().trim(),
      htmlUrl: (json['html_url'] ?? AppVersion.releasesPageUrl).toString(),
      publishedAt:
          rawPublished.isEmpty ? null : DateTime.tryParse(rawPublished),
      assets: assets,
    );
  }
}

enum UpdateCheckStatus {
  idle,
  checking,
  upToDate,
  updateAvailable,
  error,
}

/// Snapshot of an app update check against GitHub Releases.
class UpdateCheckResult {
  const UpdateCheckResult({
    this.status = UpdateCheckStatus.idle,
    this.release,
    this.errorMessage,
    this.noReleasePublished = false,
    this.checkedAt,
  });

  final UpdateCheckStatus status;
  final AppReleaseInfo? release;
  final String? errorMessage;
  final bool noReleasePublished;
  final DateTime? checkedAt;
}

/// Queries GitHub Releases API to detect newer EchoShelf versions.
class AppUpdateService {
  AppUpdateService({
    http.Client? httpClient,
    this.currentVersion = AppVersion.version,
    this.apiUrl = AppVersion.latestReleaseApiUrl,
  }) : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;
  final String currentVersion;
  final String apiUrl;

  Future<UpdateCheckResult> checkForUpdates() async {
    final now = DateTime.now();
    try {
      var response = await _httpClient.get(
        Uri.parse(apiUrl),
        headers: {
          'Accept': 'application/vnd.github+json',
          'User-Agent': 'EchoShelf/$currentVersion',
        },
      ).timeout(const Duration(seconds: 12));

      // GitHub API quotas are shared by everyone on the same public IP.
      if (apiUrl == AppVersion.latestReleaseApiUrl &&
          (response.statusCode == 403 || response.statusCode == 429)) {
        final manifest = await _httpClient
            .get(
              Uri.parse(
                  '${AppVersion.releasesPageUrl}/latest/download/tingyu-update.json'),
            )
            .timeout(const Duration(seconds: 12));
        if (manifest.statusCode == 200) response = manifest;
      }

      if (response.statusCode == 404) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          noReleasePublished: true,
          checkedAt: now,
        );
      }

      if (response.statusCode != 200) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.error,
          errorMessage: 'HTTP ${response.statusCode}',
          checkedAt: now,
        );
      }

      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map<String, dynamic>) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.error,
          errorMessage: '发布响应格式无效',
          checkedAt: now,
        );
      }

      final release = AppReleaseInfo.fromGitHubJson(decoded);
      if (release.version.isEmpty) {
        return UpdateCheckResult(
          status: UpdateCheckStatus.upToDate,
          noReleasePublished: true,
          checkedAt: now,
        );
      }

      final hasUpdate =
          AppVersion.compareSemVer(release.version, currentVersion) > 0;
      return UpdateCheckResult(
        status: hasUpdate
            ? UpdateCheckStatus.updateAvailable
            : UpdateCheckStatus.upToDate,
        release: release,
        checkedAt: now,
      );
    } catch (err) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.error,
        errorMessage: err.toString(),
        checkedAt: now,
      );
    }
  }
}
