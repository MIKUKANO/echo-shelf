import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/download/download_manager.dart';
import '../core/models/audiobook.dart';
import '../core/models/book_playback_settings.dart';
import '../core/models/cached_chapter.dart';
import '../core/models/chapter.dart';
import '../core/models/playback_history.dart';
import '../core/models/playback_state.dart';
import '../core/models/source_manifest.dart';
import '../core/player/audio_engine.dart';
import '../core/player/just_audio_engine.dart';
import '../core/player/player_controller.dart';
import '../core/source/audio_source_provider.dart';
import '../core/source/providers/declarative_api_provider.dart';
import '../core/source/providers/librivox_provider.dart';
import '../core/source/providers/local_audio_provider.dart';
import '../core/source/providers/rss_podcast_provider.dart';
import '../core/source/source_registry.dart';
import '../core/source/source_repo_client.dart';
import '../core/storage/app_preferences.dart';
import '../core/storage/local_folder_picker.dart';
import '../core/theme/app_palette.dart';
import '../core/update/update_service.dart';

/// Central application coordinator holding preferences, bookshelf, installed sources, downloads, history, and playback.
class AppController extends ChangeNotifier {
  AppController({
    http.Client? httpClient,
    AudioEngine? audioEngine,
    Future<Directory> Function()? cacheRootResolver,
    LocalFolderPickerService? folderPicker,
    AppUpdateService? updateService,
    this.autoSyncOnInit = true,
    bool? autoCheckUpdatesOnInit,
  })  : _httpClient = httpClient ?? http.Client(),
        _audioEngine = audioEngine ?? JustAudioEngine(),
        _overrideCacheRootResolver = cacheRootResolver,
        _folderPicker = folderPicker ?? const LocalFolderPickerService(),
        _autoCheckUpdatesOnInit = autoCheckUpdatesOnInit ?? autoSyncOnInit {
    _updateService = updateService ?? AppUpdateService(httpClient: _httpClient);
    _localAudioProvider = LocalAudioSourceProvider(
      foldersReader: () => _localFolders,
    );

    downloads = DownloadManager(
      httpClient: _httpClient,
      cacheRootResolver: _resolveEffectiveCacheRoot,
      providerLookup: providerFor,
      qualityLookup: (id) {
        final manifest = registry.installedManifestFor(id);
        return manifest == null ? '' : selectedSourceQuality(manifest);
      },
      loadQueue: () => _prefs!.loadDownloadQueue(),
      saveQueue: (value) => _prefs!.saveDownloadQueue(value),
      loadRecords: () => _prefs?.loadCachedChapters() ?? const [],
      saveRecords: (records) async {
        await _prefs?.saveCachedChapters(records);
      },
    );
    downloads.addListener(_forwardChildChanges);

    player = PlayerController(
      engine: _audioEngine,
      providerLookup: providerFor,
      loadProgress: (key) => _prefs?.loadPlaybackProgress(key),
      saveProgress: (key, progress) async {
        await _prefs?.savePlaybackProgress(key, progress);
      },
      loadBookSettings: (key) =>
          _prefs?.loadBookSettings(key) ?? const BookPlaybackSettings(),
      saveBookSettings: (key, settings) async {
        await _prefs?.saveBookSettings(key, settings);
      },
      cachedFileLookup: downloads.cachedFilePath,
      onHistoryUpdated: _recordPlaybackHistory,
      onSaveSeekSteps: (rewindSec, forwardSec) async {
        await _prefs?.saveRewindSeconds(rewindSec);
        await _prefs?.saveForwardSeconds(forwardSec);
      },
    );
    player.addListener(_forwardChildChanges);
  }

  final http.Client _httpClient;
  final AudioEngine _audioEngine;
  final Future<Directory> Function()? _overrideCacheRootResolver;
  final LocalFolderPickerService _folderPicker;
  final bool autoSyncOnInit;
  final bool _autoCheckUpdatesOnInit;

  final SourceRegistry registry = SourceRegistry();
  late final LocalAudioSourceProvider _localAudioProvider;
  late final DownloadManager downloads;
  late final PlayerController player;
  late final AppUpdateService _updateService;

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
  List<PlaybackHistoryEntry> _history = [];
  String? _customCacheDir;
  UpdateCheckResult _updateState = const UpdateCheckResult();
  String? _ignoredUpdateTag;
  String _bookshelfViewMode = 'wave';
  int _gridColumns = 3;

  bool get initialized => _initialized;
  bool get isSyncingRepos => _isSyncingRepos;
  String? get syncError => _syncError;
  ThemeMode get themeMode => _themeMode;
  int get accentSeed => _accentSeed;
  List<Audiobook> get bookshelf => List.unmodifiable(_bookshelf);
  List<String> get localFolders => List.unmodifiable(_localFolders);
  List<PlaybackHistoryEntry> get history => List.unmodifiable(_history);
  List<SourceManifest> get installedSources => registry.installedSources;
  List<SourceManifest> get catalogSources => registry.catalogSources;
  String? get customCacheDir => _customCacheDir;
  UpdateCheckResult get updateState => _updateState;
  String? get ignoredUpdateTag => _ignoredUpdateTag;
  String get bookshelfViewMode => _bookshelfViewMode;
  int get gridColumns => _gridColumns;

  bool get hasUnignoredUpdate {
    if (_updateState.status != UpdateCheckStatus.updateAvailable) {
      return false;
    }
    final release = _updateState.release;
    if (release == null) return false;
    return _ignoredUpdateTag != release.tagName;
  }

  Future<Directory> _resolveDefaultCacheRoot() async {
    final override = _overrideCacheRootResolver;
    if (override != null) {
      return override();
    }
    final docs = await getApplicationDocumentsDirectory();
    return Directory(p.join(docs.path, 'echo_shelf_cache'));
  }

  Future<Directory> _resolveEffectiveCacheRoot() async {
    final custom = _customCacheDir?.trim();
    if (custom != null && custom.isNotEmpty) {
      return Directory(custom);
    }
    return _resolveDefaultCacheRoot();
  }

  Future<String> currentCacheDirectoryPath() =>
      downloads.currentCacheDirectoryPath();

  Future<String?> pickDirectoryPath({String dialogTitle = '选择目录'}) {
    return _folderPicker.pickAudioDirectory(dialogTitle: dialogTitle);
  }

  Future<int> setCustomCacheDir(
    String? newDir, {
    bool migrateExisting = false,
  }) async {
    final trimmed = newDir?.trim();
    final targetPath = (trimmed == null || trimmed.isEmpty) ? null : trimmed;

    if (targetPath != null) {
      if (!p.isAbsolute(targetPath)) throw StateError('请选择本机可写目录');
      final target = await Directory(targetPath).create(recursive:true);
      final probe = await target.createTemp('.tingyu-write-');
      await probe.delete();
    }
    var moved = 0;
    if (migrateExisting) {
      final destDir = targetPath != null
          ? Directory(targetPath)
          : await _resolveDefaultCacheRoot();
      moved = await downloads.migrateCacheTo(destDir);
    }

    _customCacheDir = targetPath;
    await _prefs?.saveCustomCacheDir(targetPath);
    notifyListeners();
    return moved;
  }

  Future<String> exportCachedChapter(
    CachedChapterRecord record,
    Directory targetDir, {
    int? sectionNumber,
  }) async {
    final parts = record.bookKey.split('::');
    final sourceId = parts.isNotEmpty ? parts.first : '';
    final manifest = registry.installedManifestFor(sourceId);
    final template = manifest?.playback?.filenameTemplate;

    return downloads.exportChapterToDirectory(
      record,
      targetDir,
      filenameTemplate: template,
      sectionNumber: sectionNumber,
    );
  }

  void _forwardChildChanges() {
    notifyListeners();
  }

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
    _history = prefs.loadPlaybackHistory();
    _customCacheDir = prefs.loadCustomCacheDir();
    _ignoredUpdateTag = prefs.loadIgnoredUpdateTag();
    _bookshelfViewMode = prefs.loadBookshelfViewMode();
    _gridColumns = prefs.loadGridColumns();

    await player.setSeekSteps(
      rewindSec: prefs.loadRewindSeconds(),
      forwardSec: prefs.loadForwardSeconds(),
    );

    registry.replaceRepos(prefs.loadSubscribedRepos());
    registry.replaceIndexes(prefs.loadRepoIndexes());
    registry.replaceInstalledSources(prefs.loadInstalledSources());

    _rebuildInstalledProviders(credStore);
    await downloads.init();

    _initialized = true;
    notifyListeners();

    if (autoSyncOnInit && registry.repoIndexes.isEmpty) {
      await refreshRepos();
    }
    if (_autoCheckUpdatesOnInit) {
      // Check updates in the background without blocking startup.
      checkForUpdates();
    }
  }

  void _rebuildInstalledProviders(SourceCredentialStore credStore) {
    for (final manifest in registry.installedSources) {
      _registerProviderForManifest(manifest, credStore);
    }
  }

  void _registerProviderForManifest(
    SourceManifest manifest,
    SourceCredentialStore credStore,
  ) {
    if (manifest.type == 'api_json' && manifest.rules != null) {
      registry.registerProvider(
        DeclarativeApiSourceProvider(
          manifest: manifest,
          credentialStore: credStore,
          httpClient: _httpClient,
        ),
      );
      return;
    }

    if (manifest.id == 'librivox') {
      registry.registerProvider(
        LibriVoxSourceProvider(
          manifest: manifest,
          httpClient: _httpClient,
        ),
      );
      return;
    }

    if (manifest.type == 'rss') {
      registry.registerProvider(
        RssPodcastSourceProvider(
          manifest: manifest,
          credentialStore: credStore,
          httpClient: _httpClient,
        ),
      );
      return;
    }
  }

  AudioSourceProvider? providerFor(String sourceId) {
    if (sourceId == LocalAudioSourceProvider.builtInManifest.id) {
      return _localAudioProvider;
    }
    return registry.providerFor(sourceId);
  }

  Future<void> installSource(SourceManifest manifest) async {
    registry.installSource(manifest);
    final store = _credentialStore;
    if (store != null) {
      _registerProviderForManifest(manifest, store);
    }
    notifyListeners();
    await _prefs?.saveInstalledSources(registry.installedSources);
  }

  Future<void> uninstallSource(String sourceId) async {
    registry.uninstallSource(sourceId);
    notifyListeners();
    await _prefs?.saveInstalledSources(registry.installedSources);
  }

  Future<Map<String, String>> checkSourceAuth(SourceManifest manifest) async {
    final provider = providerFor(manifest.id);
    if (provider is DeclarativeApiSourceProvider) {
      return provider.checkAuth();
    }
    final store = _credentialStore;
    if (manifest.type == 'api_json' &&
        manifest.rules != null &&
        store != null) {
      final tempProvider = DeclarativeApiSourceProvider(
        manifest: manifest,
        credentialStore: store,
        httpClient: _httpClient,
      );
      return tempProvider.checkAuth();
    }
    return const {};
  }

  /// Validates candidate credentials in memory without mutating persisted settings.
  Future<Map<String, String>> verifySourceCredentials(
    SourceManifest manifest,
    Map<String, String> candidateCreds,
  ) async {
    if (manifest.type != 'api_json' || manifest.rules == null) {
      return const {};
    }
    final tempStore = _InMemoryCredentialStore(candidateCreds);
    final tempProvider = DeclarativeApiSourceProvider(
      manifest: manifest,
      credentialStore: tempStore,
      httpClient: _httpClient,
    );
    return tempProvider.checkAuth();
  }

  String selectedSourceQuality(SourceManifest manifest) {
    final saved =
        (_prefs?.readSourceCredentials(manifest.id)['_quality'] ?? '').trim();
    return manifest.playback?.qualityFor(saved)?.id ?? '';
  }

  Future<void> setSourceQuality(
    SourceManifest manifest,
    String qualityId,
  ) async {
    if (selectedSourceQuality(manifest) == qualityId) return;
    final existing = await readSourceConfig(manifest.id);
    await saveSourceConfig(
      manifest.id,
      {
        ...existing,
        '_quality': qualityId.trim(),
      },
    );
    if (player.hasActiveBook &&
        player.currentBook?.sourceId == manifest.id &&
        !player.offlineOnly) {
      await player.reloadCurrentChapter(keepPosition: true);
    }
  }

  Future<void> logoutSource(SourceManifest manifest) async {
    final provider = providerFor(manifest.id);
    if (provider is DeclarativeApiSourceProvider) {
      await provider.logout();
    } else {
      await _credentialStore?.clearCredentials(manifest.id);
    }
    notifyListeners();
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

  Future<void> setBookshelfViewMode(String mode) async {
    if (mode != 'wave' && mode != 'grid' && mode != 'list') return;
    _bookshelfViewMode = mode;
    notifyListeners();
    await _prefs?.saveBookshelfViewMode(mode);
  }

  Future<void> setGridColumns(int columns) async {
    final clamped = columns.clamp(2, 4);
    _gridColumns = clamped;
    notifyListeners();
    await _prefs?.saveGridColumns(clamped);
  }

  Future<UpdateCheckResult> checkForUpdates(
      {bool userInitiated = false}) async {
    if (_updateState.status == UpdateCheckStatus.checking) {
      return _updateState;
    }
    _updateState = UpdateCheckResult(
      status: UpdateCheckStatus.checking,
      release: _updateState.release,
    );
    notifyListeners();

    final result = await _updateService.checkForUpdates();
    if (userInitiated &&
        result.status == UpdateCheckStatus.updateAvailable &&
        result.release != null &&
        _ignoredUpdateTag == result.release!.tagName) {
      _ignoredUpdateTag = null;
      await _prefs?.saveIgnoredUpdateTag(null);
    }
    _updateState = result;
    notifyListeners();
    return result;
  }

  Future<void> ignoreUpdateTag(String tag) async {
    final trimmed = tag.trim();
    if (trimmed.isEmpty) return;
    _ignoredUpdateTag = trimmed;
    notifyListeners();
    await _prefs?.saveIgnoredUpdateTag(trimmed);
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

  Future<int?> pickAndImportLocalFolder() async {
    final picked = await _folderPicker.pickAudioDirectory();
    if (picked == null) return null;
    return importLocalFolderPath(picked);
  }

  Future<int> importLocalFolderPath(String folderPath) async {
    await addLocalFolder(folderPath);
    final scanned = await _localAudioProvider.browseLatest();
    var addedCount = 0;
    for (final book in scanned) {
      if (!isInBookshelf(book.id, book.sourceId)) {
        await toggleBookshelf(book);
        addedCount++;
      }
    }
    return addedCount;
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

  PlaybackProgress? getSavedProgress(Audiobook book) {
    final key = PlayerController.bookKeyFor(book.sourceId, book.id);
    return _prefs?.loadPlaybackProgress(key);
  }

  Future<void> _recordPlaybackHistory(
    Audiobook book,
    AudioChapter chapter,
    int chapterIndex,
    int positionMs,
  ) async {
    final key = PlayerController.bookKeyFor(book.sourceId, book.id);
    final next = _history.where((e) => e.bookKey != key).toList();
    next.insert(
      0,
      PlaybackHistoryEntry(
        book: book,
        chapterId: chapter.id,
        chapterTitle: chapter.title,
        chapterIndex: chapterIndex,
        positionMs: positionMs,
        playedAt: DateTime.now(),
      ),
    );
    if (next.length > 50) {
      next.removeRange(50, next.length);
    }
    _history = next;
    await _prefs?.savePlaybackHistory(_history);
  }

  Future<void> removeHistory(String bookKey) async {
    _history = _history.where((e) => e.bookKey != bookKey).toList();
    notifyListeners();
    await _prefs?.savePlaybackHistory(_history);
  }

  Future<void> clearHistory() async {
    _history = [];
    notifyListeners();
    await _prefs?.savePlaybackHistory(const []);
  }

  Future<void> playOffline(CachedChapterRecord selected) async {
    final key = selected.bookKey;
    final split = key.indexOf('::');
    if (split < 1) throw StateError('无法识别离线书籍');
    final book = Audiobook(
        id: key.substring(split + 2),
        sourceId: key.substring(0, split),
        title: selected.bookTitle);
    final records = downloads
        .recordsForBook(key)
        .where((r) => r.qualityId == selected.qualityId)
        .toList()
      ..sort((a, b) => a.section.compareTo(b.section));
    final index = records.indexWhere((r) => r.chapterId == selected.chapterId);
    if (index < 0) throw StateError('本地音频文件已不存在');
    await player.playBook(
        book,
        [
          for (final (i, record) in records.indexed)
            AudioChapter(
                id: record.chapterId,
                bookId: book.id,
                title: record.chapterTitle,
                index: record.section > 0 ? record.section - 1 : i),
        ],
        startIndex: index,
        offlineFiles: {for (final r in records) r.chapterId: r.localPath});
  }

  Future<void> playBook(
    Audiobook book,
    List<AudioChapter> chapters, {
    int? startIndex,
    bool resumeSavedProgress = true,
  }) async {
    final key = PlayerController.bookKeyFor(book.sourceId, book.id);
    final existingSettings = _prefs?.loadBookSettings(key);
    if (existingSettings != null &&
        existingSettings.skipIntroSec == 0 &&
        existingSettings.skipOutroSec == 0 &&
        (book.defaultSkipIntroSec > 0 || book.defaultSkipOutroSec > 0)) {
      await _prefs?.saveBookSettings(
        key,
        existingSettings.copyWith(
          skipIntroSec: book.defaultSkipIntroSec,
          skipOutroSec: book.defaultSkipOutroSec,
        ),
      );
    }

    await _prefs?.saveLastPlayedBook(book);
    await player.playBook(
      book,
      chapters,
      startIndex: startIndex,
      resumeSavedProgress: resumeSavedProgress,
    );
  }

  @override
  void dispose() {
    downloads.removeListener(_forwardChildChanges);
    downloads.dispose();
    player.removeListener(_forwardChildChanges);
    player.dispose();
    super.dispose();
  }
}

class _InMemoryCredentialStore implements SourceCredentialStore {
  _InMemoryCredentialStore(Map<String, String> initial)
      : _values = Map<String, String>.from(initial);

  final Map<String, String> _values;

  @override
  Future<void> clearCredentials(String sourceId) async => _values.clear();

  @override
  Future<Map<String, String>> readCredentials(String sourceId) async =>
      Map<String, String>.from(_values);

  @override
  Future<void> writeCredentials(
    String sourceId,
    Map<String, String> values,
  ) async {
    _values
      ..clear()
      ..addAll(values);
  }
}
