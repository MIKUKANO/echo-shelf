import '../models/source_manifest.dart';
import 'audio_source_provider.dart';

/// Subscribed repository entry modeled after external source indexes.
class SubscribedRepo {
  const SubscribedRepo({
    required this.name,
    required this.indexUrl,
    this.enabled = true,
    this.lastSyncedAt,
  });

  final String name;
  final String indexUrl;
  final bool enabled;
  final DateTime? lastSyncedAt;

  SubscribedRepo copyWith({
    String? name,
    String? indexUrl,
    bool? enabled,
    DateTime? lastSyncedAt,
  }) {
    return SubscribedRepo(
      name: name ?? this.name,
      indexUrl: indexUrl ?? this.indexUrl,
      enabled: enabled ?? this.enabled,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
    );
  }

  factory SubscribedRepo.fromJson(Map<String, dynamic> json) {
    final rawSynced = json['lastSyncedAt']?.toString();
    return SubscribedRepo(
      name: (json['name'] ?? '').toString(),
      indexUrl: (json['indexUrl'] ?? '').toString(),
      enabled: json['enabled'] != false,
      lastSyncedAt: rawSynced != null && rawSynced.isNotEmpty
          ? DateTime.tryParse(rawSynced)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'indexUrl': indexUrl,
      'enabled': enabled,
      'lastSyncedAt': lastSyncedAt?.toIso8601String(),
    };
  }
}

/// Registry for built-in sources and subscribed remote repositories.
class SourceRegistry {
  static const String defaultOfficialRepoUrl =
      'https://raw.githubusercontent.com/MIKUKANO/echo-shelf-sources/main/index.min.json';

  static const SourceManifest localAudioManifest = SourceManifest(
    id: 'local-audio',
    name: '本地音频库',
    version: '1.0.0',
    lang: 'zh',
    type: 'local',
    description: '扫描设备本机文件夹内的 MP3 / M4A / M4B / FLAC 有声书。',
    author: 'EchoShelf',
  );

  static const List<SourceManifest> builtInRemoteFallbacks = [
    SourceManifest(
      id: 'librivox',
      name: 'LibriVox 公开有声书',
      version: '1.0.0',
      lang: 'en',
      type: 'api_json',
      baseUrl: 'https://librivox.org/api/feed/audiobooks',
      description: '由志愿者朗读的公版领域免费有声书库（LibriVox 官方公开 API）。',
      author: 'EchoShelf',
    ),
    SourceManifest(
      id: 'podcast-rss',
      name: 'RSS 播客订阅',
      version: '1.0.0',
      lang: 'zh',
      type: 'rss',
      description: '通用标准 RSS / Podcast 2.0 音频订阅源，支持导入任意公开或个人订阅 Feed。',
      author: 'EchoShelf',
      auth: SourceAuthConfig(
        mode: 'none',
        fields: [
          SourceAuthField(
            key: 'feedUrl',
            label: 'RSS 订阅地址',
            required: true,
            placeholder: 'https://example.com/feed.xml',
          ),
        ],
      ),
    ),
  ];

  final List<SubscribedRepo> _repos = [
    const SubscribedRepo(
      name: 'EchoShelf 官方音源仓库',
      indexUrl: defaultOfficialRepoUrl,
    ),
  ];

  final Map<String, SourceRepoIndex> _repoIndexes = {};
  final Map<String, AudioSourceProvider> _providers = {};

  List<SubscribedRepo> get repos => List.unmodifiable(_repos);

  Map<String, SourceRepoIndex> get repoIndexes =>
      Map.unmodifiable(_repoIndexes);

  List<SourceManifest> get availableSources {
    final merged = <String, SourceManifest>{
      localAudioManifest.id: localAudioManifest,
    };
    for (final repo in _repos) {
      if (!repo.enabled) continue;
      final index = _repoIndexes[repo.indexUrl];
      if (index != null) {
        for (final source in index.sources) {
          merged[source.id] = source;
        }
      }
    }
    if (_repoIndexes.isEmpty) {
      for (final fallback in builtInRemoteFallbacks) {
        merged.putIfAbsent(fallback.id, () => fallback);
      }
    }
    return merged.values.toList();
  }

  List<AudioSourceProvider> get activeProviders =>
      List.unmodifiable(_providers.values);

  void replaceRepos(List<SubscribedRepo> repos) {
    _repos
      ..clear()
      ..addAll(repos);
  }

  void replaceIndexes(Map<String, SourceRepoIndex> indexes) {
    _repoIndexes
      ..clear()
      ..addAll(indexes);
  }

  void updateRepoIndex(String indexUrl, SourceRepoIndex index) {
    _repoIndexes[indexUrl] = index;
    final idx = _repos.indexWhere((r) => r.indexUrl == indexUrl);
    if (idx >= 0) {
      _repos[idx] = _repos[idx].copyWith(
        name: index.repoName.isNotEmpty ? index.repoName : _repos[idx].name,
        lastSyncedAt: DateTime.now(),
      );
    }
  }

  void addRepo(SubscribedRepo repo) {
    if (_repos.any((item) => item.indexUrl == repo.indexUrl)) {
      return;
    }
    _repos.add(repo);
  }

  void removeRepo(String indexUrl) {
    _repos.removeWhere((item) => item.indexUrl == indexUrl);
    _repoIndexes.remove(indexUrl);
  }

  void registerProvider(AudioSourceProvider provider) {
    _providers[provider.manifest.id] = provider;
  }

  AudioSourceProvider? providerFor(String sourceId) => _providers[sourceId];
}
