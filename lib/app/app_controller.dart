import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/models/audiobook.dart';
import '../core/models/chapter.dart';
import '../core/models/source_manifest.dart';
import '../core/source/audio_source_provider.dart';
import '../core/source/providers/librivox_provider.dart';
import '../core/source/providers/local_audio_provider.dart';
import '../core/source/providers/rss_podcast_provider.dart';
import '../core/source/source_registry.dart';
import '../core/source/source_repo_client.dart';
import '../core/storage/app_preferences.dart';
import '../core/theme/app_palette.dart';

/// Central application coordinator holding persisted preferences, bookshelf, and sources.
class AppController extends ChangeNotifier {
  AppController({
    http.Client? httpClient,
    this.autoSyncOnInit = true,
  }) : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;
  final bool autoSyncOnInit;

  final SourceRegistry registry = SourceRegistry();

  AppPreferences? _prefs;
  SourceCredentialStore? _credentialStore;
  late final SourceRepoClient _repoClient =
      SourceRepoClient(httpClient: _httpClient);

  bool _initialized = false;
  bool _isSyncingRepos = false;
  String? _syncError;

  ThemeMode _themeMode = ThemeMode.system;
  int _accentSeed = AppPalette.defaultSeed;
  List<Audiobook> _bookshelf = [];
  List<String> _localFolders = [];

  Audiobook? _currentBook;
  AudioChapter? _currentChapter;
  bool _isPlayingPreview = false;

  bool get initialized => _initialized;
  bool get isSyncingRepos => _isSyncingRepos;
  String? get syncError => _syncError;
  ThemeMode get themeMode => _themeMode;
  int get accentSeed => _accentSeed;
  List<Audiobook> get bookshelf => List.unmodifiable(_bookshelf);
  List<String> get localFolders => List.unmodifiable(_localFolders);
  Audiobook? get currentBook => _currentBook;
  AudioChapter? get currentChapter => _currentChapter;
  bool get isPlayingPreview => _isPlayingPreview;

  Future<void> init() async {
    if (_initialized) return;

    final sharedPrefs = await SharedPreferences.getInstance();
    final prefs = AppPreferences(sharedPrefs);
    _prefs = prefs;
    final credStore = PrefsCredentialStore(prefs);
    _credentialStore = credStore;

    _themeMode = prefs.loadThemeMode();
    _accentSeed = prefs.loadAccentSeed();
    _bookshelf = prefs.loadBookshelf();
    _localFolders = prefs.loadLocalFolders();

    registry.replaceRepos(prefs.loadSubscribedRepos());
    registry.replaceIndexes(prefs.loadRepoIndexes());

    _registerBuiltInProviders(credStore);

    _initialized = true;
    notifyListeners();

    if (autoSyncOnInit && registry.repoIndexes.isEmpty) {
      await refreshRepos();
    }
  }

  void _registerBuiltInProviders(SourceCredentialStore credStore) {
    registry.registerProvider(
      LocalAudioSourceProvider(foldersReader: () => _localFolders),
    );
    registry.registerProvider(
      LibriVoxSourceProvider(httpClient: _httpClient),
    );
    registry.registerProvider(
      RssPodcastSourceProvider(
        credentialStore: credStore,
        httpClient: _httpClient,
      ),
    );
  }

  AudioSourceProvider? providerFor(String sourceId) {
    return registry.providerFor(sourceId);
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await _prefs?.saveThemeMode(mode);
  }

  Future<void> setAccentSeed(int seed) async {
    _accentSeed = seed;
    notifyListeners();
    await _prefs?.saveAccentSeed(seed);
  }

  bool isInBookshelf(String bookId, String sourceId) {
    return _bookshelf.any((b) => b.id == bookId && b.sourceId == sourceId);
  }

  Future<bool> toggleBookshelf(Audiobook book) async {
    final existingIndex = _bookshelf.indexWhere(
      (b) => b.id == book.id && b.sourceId == book.sourceId,
    );
    final added = existingIndex < 0;
    if (added) {
      _bookshelf = [book, ..._bookshelf];
    } else {
      final next = List<Audiobook>.from(_bookshelf);
      next.removeAt(existingIndex);
      _bookshelf = next;
    }
    notifyListeners();
    await _prefs?.saveBookshelf(_bookshelf);
    return added;
  }

  Future<void> addLocalFolder(String folderPath) async {
    final trimmed = folderPath.trim();
    if (trimmed.isEmpty || _localFolders.contains(trimmed)) return;
    _localFolders = [..._localFolders, trimmed];
    notifyListeners();
    await _prefs?.saveLocalFolders(_localFolders);
  }

  Future<void> removeLocalFolder(String folderPath) async {
    _localFolders = _localFolders.where((f) => f != folderPath).toList();
    notifyListeners();
    await _prefs?.saveLocalFolders(_localFolders);
  }

  Future<void> addRepo(String indexUrl) async {
    final trimmed = indexUrl.trim();
    if (trimmed.isEmpty) return;
    registry.addRepo(SubscribedRepo(name: '订阅源仓库', indexUrl: trimmed));
    notifyListeners();
    await _prefs?.saveSubscribedRepos(registry.repos);
    await refreshRepos();
  }

  Future<void> removeRepo(String indexUrl) async {
    registry.removeRepo(indexUrl);
    notifyListeners();
    await _prefs?.saveSubscribedRepos(registry.repos);
    await _prefs?.saveRepoIndexes(registry.repoIndexes);
  }

  Future<void> refreshRepos() async {
    if (_isSyncingRepos) return;
    _isSyncingRepos = true;
    _syncError = null;
    notifyListeners();

    try {
      for (final repo in List<SubscribedRepo>.from(registry.repos)) {
        if (!repo.enabled) continue;
        final index = await _repoClient.fetchIndex(repo.indexUrl);
        registry.updateRepoIndex(repo.indexUrl, index);
      }
      await _prefs?.saveSubscribedRepos(registry.repos);
      await _prefs?.saveRepoIndexes(registry.repoIndexes);
    } catch (err) {
      _syncError = err.toString();
    } finally {
      _isSyncingRepos = false;
      notifyListeners();
    }
  }

  Future<Map<String, String>> readSourceConfig(String sourceId) async {
    final store = _credentialStore;
    if (store == null) return {};
    return store.readCredentials(sourceId);
  }

  Future<void> saveSourceConfig(
    String sourceId,
    Map<String, String> values,
  ) async {
    final store = _credentialStore;
    if (store == null) return;
    await store.writeCredentials(sourceId, values);
    notifyListeners();
  }

  bool isSourceConfigured(SourceManifest manifest) {
    if (manifest.auth.fields.isEmpty) return true;
    final creds = _prefs?.readSourceCredentials(manifest.id) ?? {};
    final requiredFields = manifest.auth.fields.where((f) => f.required);
    if (requiredFields.isEmpty) return true;
    return requiredFields.every((f) => (creds[f.key] ?? '').trim().isNotEmpty);
  }

  void selectChapter(Audiobook book, AudioChapter chapter) {
    _currentBook = book;
    _currentChapter = chapter;
    _isPlayingPreview = true;
    notifyListeners();
  }

  void togglePreviewPlayback() {
    if (_currentChapter == null) return;
    _isPlayingPreview = !_isPlayingPreview;
    notifyListeners();
  }
}
