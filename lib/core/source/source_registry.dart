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

/// Registry managing subscribed source repositories, catalog manifests, and user-installed sources.
class SourceRegistry {
  static const String defaultOfficialRepoUrl =
      'https://raw.githubusercontent.com/MIKUKANO/echo-shelf-sources/main/index.min.json';

  final List<SubscribedRepo> _repos = [
    const SubscribedRepo(
      name: 'EchoShelf 官方音源仓库',
      indexUrl: defaultOfficialRepoUrl,
    ),
  ];

  final Map<String, SourceRepoIndex> _repoIndexes = {};
  final List<SourceManifest> _installedSources = [];
  final Map<String, AudioSourceProvider> _providers = {};

  List<SubscribedRepo> get repos => List.unmodifiable(_repos);

  Map<String, SourceRepoIndex> get repoIndexes =>
      Map.unmodifiable(_repoIndexes);

  /// User-installed remote audio sources (empty by default).
  List<SourceManifest> get installedSources =>
      List.unmodifiable(_installedSources);

  /// Catalog of available remote sources discovered from subscribed repo indexes.
  List<SourceManifest> get catalogSources {
    final merged = <String, SourceManifest>{};
    for (final repo in _repos) {
      if (!repo.enabled) continue;
      final index = _repoIndexes[repo.indexUrl];
      if (index == null) continue;
      for (final source in index.sources) {
        merged[source.id] = source;
      }
    }
    return merged.values.toList();
  }

  bool isInstalled(String sourceId) {
    return _installedSources.any((s) => s.id == sourceId);
  }

  SourceManifest? installedManifestFor(String sourceId) {
    for (final s in _installedSources) {
      if (s.id == sourceId) return s;
    }
    return null;
  }

  bool hasUpdate(SourceManifest candidate) {
    final current = installedManifestFor(candidate.id);
    if (current == null) return false;
    return current.version != candidate.version;
  }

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

  void replaceInstalledSources(List<SourceManifest> sources) {
    _installedSources
      ..clear()
      ..addAll(sources);
  }

  void installSource(SourceManifest manifest) {
    final idx = _installedSources.indexWhere((s) => s.id == manifest.id);
    if (idx >= 0) {
      _installedSources[idx] = manifest;
    } else {
      _installedSources.add(manifest);
    }
  }

  void uninstallSource(String sourceId) {
    _installedSources.removeWhere((s) => s.id == sourceId);
    _providers.remove(sourceId);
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
