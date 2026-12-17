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
  final List<SubscribedRepo> _repos = [];
  // A repository cannot claim another repository's installed source ID.
  final Map<String, String> _origins = {};
  Map<String, String> get origins => Map.unmodifiable(_origins);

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
        if (!source.validId) continue;
        final owner = _origins[source.id];
        if (owner != null && owner != repo.indexUrl) continue;
        merged.putIfAbsent(source.id, () => source);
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
    if (!canInstall(candidate)) return false;
    final old = current.version.split('.').map(int.tryParse).toList();
    final next = candidate.version.split('.').map(int.tryParse).toList();
    if (old.contains(null) || next.contains(null)) return false;
    for (var i = 0; i < old.length || i < next.length; i++) {
      final a = i < old.length ? old[i]! : 0;
      final b = i < next.length ? next[i]! : 0;
      if (a != b) return b > a;
    }
    return false;
  }

  String? _repoOf(SourceManifest candidate) {
    for (final repo in _repos) {
      if (repo.enabled &&
          _repoIndexes[repo.indexUrl]?.sources.contains(candidate) == true) {
        return repo.indexUrl;
      }
    }
    return null;
  }

  bool canInstall(SourceManifest candidate) {
    if (!candidate.validId || !candidate.supported) return false;
    final current = installedManifestFor(candidate.id);
    if (current == null) return true;
    final owner = _origins[candidate.id];
    return (owner == null || owner == _repoOf(candidate)) &&
        current.type == candidate.type &&
        current.baseUrl == candidate.baseUrl;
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

  void replaceInstalledSources(List<SourceManifest> sources,
      {Map<String, String> origins = const {}}) {
    _origins.clear();
    for (final source in sources) {
      final saved = origins[source.id];
      if (saved != null) {
        _origins[source.id] = saved;
        continue;
      }
      // Older installs stored the manifest and downloaded indexes separately.
      final matches = _repos.where((repo) =>
          _repoIndexes[repo.indexUrl]?.sources.any((m) =>
              m.id == source.id &&
              m.type == source.type &&
              m.baseUrl == source.baseUrl) ==
          true);
      if (matches.length == 1) _origins[source.id] = matches.single.indexUrl;
    }
    _installedSources
      ..clear()
      ..addAll(sources.where((source) => source.validId));
  }

  void installSource(SourceManifest manifest) {
    if (!canInstall(manifest) ||
        (isInstalled(manifest.id) && !hasUpdate(manifest))) {
      throw StateError('音源不可用，或与已安装版本不兼容');
    }
    final owner = _repoOf(manifest);
    if (owner != null) _origins[manifest.id] = owner;
    _providers.remove(manifest.id);
    final idx = _installedSources.indexWhere((s) => s.id == manifest.id);
    if (idx >= 0) {
      _installedSources[idx] = manifest;
    } else {
      _installedSources.add(manifest);
    }
  }

  void uninstallSource(String sourceId) {
    _origins.remove(sourceId);
    _installedSources.removeWhere((s) => s.id == sourceId);
    _providers.remove(sourceId);
  }

  void updateRepoIndex(String indexUrl, SourceRepoIndex index) {
    if (!_repos.any((r) => r.indexUrl == indexUrl)) return;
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
