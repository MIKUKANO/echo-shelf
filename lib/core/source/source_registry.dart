import '../models/source_manifest.dart';
import 'audio_source_provider.dart';

/// Subscribed repository entry modeled after Mihon source repos.
class SubscribedRepo {
  const SubscribedRepo({
    required this.name,
    required this.indexUrl,
    this.enabled = true,
  });

  final String name;
  final String indexUrl;
  final bool enabled;
}

/// Registry for built-in sources and subscribed Mihon-style repositories.
class SourceRegistry {
  static const String defaultOfficialRepoUrl =
      'https://raw.githubusercontent.com/MIKUKANO/echo-shelf-sources/main/index.min.json';

  final List<SubscribedRepo> _repos = [
    const SubscribedRepo(
      name: 'EchoShelf Official Sources',
      indexUrl: defaultOfficialRepoUrl,
    ),
  ];

  final Map<String, AudioSourceProvider> _providers = {};
  final List<SourceManifest> _subscribedCatalog = [
    const SourceManifest(
      id: 'librivox',
      name: 'LibriVox 公开有声书',
      version: '1.0.0',
      lang: 'en',
      type: 'api_json',
      baseUrl: 'https://librivox.org/api/feed/audiobooks',
      description: '由志愿者朗读的公版领域免费有声书库（LibriVox 官方公开 API）。',
      author: 'EchoShelf',
    ),
    const SourceManifest(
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

  List<SubscribedRepo> get repos => List.unmodifiable(_repos);

  List<SourceManifest> get availableSources =>
      List.unmodifiable(_subscribedCatalog);

  List<AudioSourceProvider> get activeProviders =>
      List.unmodifiable(_providers.values);

  void addRepo(SubscribedRepo repo) {
    if (_repos.any((item) => item.indexUrl == repo.indexUrl)) {
      return;
    }
    _repos.add(repo);
  }

  void registerProvider(AudioSourceProvider provider) {
    _providers[provider.manifest.id] = provider;
  }
}
