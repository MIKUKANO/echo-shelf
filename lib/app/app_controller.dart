import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/storage/audio_folders.dart';
import '../core/storage/book_asset_cache.dart';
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
import '../core/player/listening_sync.dart';
import '../core/player/player_controller.dart';
import '../core/source/audio_source_provider.dart';
import '../core/source/providers/declarative_api_provider.dart';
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
    this.folders = const AudioFolders(),
    AudioEngine? audioEngine,
    Future<Directory> Function()? cacheRootResolver,
    LocalFolderPickerService? folderPicker,
    AppUpdateService? updateService,
    this.autoSyncOnInit = true,
    this.enableSetup,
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

    bookAssets = BookAssetCache(
        client: _httpClient,
        offline: () => downloads.offline,
        protectedBooks: () => {
              for (final b in _bookshelf)
                PlayerController.bookKeyFor(b.sourceId, b.id),
              for (final item in _history) item.bookKey,
              for (final r in downloads.allRecords) r.bookKey,
              for (final t in downloads.activeTasks) t.bookKey,
              if (player.currentBook case final b?)
                PlayerController.bookKeyFor(b.sourceId, b.id),
            });
    downloads = DownloadManager(
      onBookQueued: (book) => unawaited(bookAssets.remember(book)),
      httpClient: _httpClient,
      cacheRootResolver: _resolveEffectiveCacheRoot,
      folders: folders,
      documentTree: () => documentTree,
      onStorageFallback: _markStorageAccessLost,
      onTemporaryStorageFallback: () {
        storageNotice = '未能写入$storageLabel，部分章节已保存在应用专用目录。可稍后点「整理到当前目录」。';
        notifyListeners();
      },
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
      networkOffline: () => downloads.offline,
      cachedArt: bookAssets.mediaCover,
      onSaveInterruptions: (resume, rewind) async {
        await _prefs?.saveInterruptions(resume, rewind);
      },
      cachedFileLookup: downloads.playableFilePath,
      onCacheUnavailable: downloads.unavailable,
      onHistoryUpdated: _recordPlaybackHistory,
      listeningSyncFor: _listeningSyncFor,
      onSaveSeekSteps: (rewindSec, forwardSec) async {
        await _prefs?.saveRewindSeconds(rewindSec);
        await _prefs?.saveForwardSeconds(forwardSec);
      },
    );
    player.addListener(_forwardChildChanges);
  }

  final http.Client _httpClient;
  final AudioEngine _audioEngine;
  StreamSubscription<dynamic>? _network;
  final Map<String, ListeningSync> _syncs = {};
  static const syncProgressKey = '_syncProgress';
  static const reportTimeKey = '_reportListeningTime';
  final Future<Directory> Function()? _overrideCacheRootResolver;
  final LocalFolderPickerService _folderPicker;
  final bool autoSyncOnInit;
  final bool? enableSetup;
  bool _needsSetup = false;
  bool get needsSetup => _needsSetup;
  Future<void> completeSetup() async {
    await _prefs!.finishSetup();
    _needsSetup = false;
    notifyListeners();
  }

  final bool _autoCheckUpdatesOnInit;

  final SourceRegistry registry = SourceRegistry();
  late final LocalAudioSourceProvider _localAudioProvider;
  late final DownloadManager downloads;
  late final BookAssetCache bookAssets;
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
  final AudioFolders folders;
  String? _customCacheDir;
  bool _storageAccessSuspended = false;
  String? storageNotice;
  String? get documentTree =>
      !_storageAccessSuspended && AudioFolders.document(_customCacheDir)
          ? _customCacheDir
          : null;
  String get storageLabel => AudioFolders.label(_customCacheDir);

  Future<void> _markStorageAccessLost() async {
    if (_storageAccessSuspended) return;
    _storageAccessSuspended = true;
    storageNotice = '无法访问 $storageLabel，已暂存到应用专用目录。请重新选择文件夹后再整理缓存。';
    await _prefs?.saveStorageAccessSuspended(true);
    notifyListeners();
  }

  Future<String?> chooseCacheLocation() => Platform.isAndroid
      ? folders.pick()
      : pickDirectoryPath(dialogTitle: '选择缓存文件夹');

  Future<void> _checkLocation(String path) async {
    if (AudioFolders.document(path)) {
      await folders.check(path);
      return;
    }
    // Earlier Android versions of the app stored raw paths. Being able to
    // create a directory does not grant access to write audio files there.
    if (Platform.isAndroid) throw StateError('请重新选择缓存文件夹并允许访问');
    if (!p.isAbsolute(path)) throw StateError('请选择可写目录');
    final target = await Directory(path).create(recursive: true);
    final probe = await target.createTemp('.tingyu-write-');
    await probe.delete();
  }

  Future<int> organizeDownloads() async {
    final tree = documentTree;
    final count = await downloads
        .migrateCacheTo(await _resolveEffectiveCacheRoot(), tree: tree);
    if (tree != null && documentTree == tree && storageNotice != null) {
      storageNotice = null;
      notifyListeners();
    }
    return count;
  }

  UpdateCheckResult _updateState = const UpdateCheckResult();
  String? _ignoredUpdateTag;
  String _bookshelfViewMode = 'wave';
  int _gridColumns = 3;

  bool get mediaServiceUnavailable =>
      _audioEngine is JustAudioEngine && _audioEngine.serviceUnavailable;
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
    if (!Platform.isAndroid &&
        custom != null &&
        custom.isNotEmpty &&
        !AudioFolders.document(custom)) {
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

    if (targetPath != null) await _checkLocation(targetPath);
    var moved = 0;
    if (migrateExisting) {
      final tree = AudioFolders.document(targetPath) ? targetPath : null;
      final dest = targetPath != null && tree == null
          ? Directory(targetPath)
          : await _resolveDefaultCacheRoot();
      moved = await downloads.migrateCacheTo(dest, tree: tree);
    }
    await _prefs?.saveCustomCacheDir(targetPath);
    _storageAccessSuspended = false;
    await _prefs?.saveStorageAccessSuspended(false);
    storageNotice = null;
    _customCacheDir = targetPath;
    if (AudioFolders.document(targetPath)) downloads.reauthorized(targetPath!);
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

  Future<void> _loadBookAssets() async {
    try {
      final root = await _resolveDefaultCacheRoot();
      if (_closed) return;
      await bookAssets.init(root);
      if (_closed) return;
      _bookshelf = _bookshelf.map(bookAssets.describe).toList();
      if (_initialized) notifyListeners();
      await bookAssets.trim();
    } catch (_) {
      // Library and playback do not depend on the optional image cache.
    }
  }

  Future<void> init() async {
    if (_initialized) return;

    final sharedPrefs = await SharedPreferences.getInstance();
    final prefs = AppPreferences(sharedPrefs);
    _prefs = prefs;
    final firstNetwork = Completer<void>();
    void ready() {
      if (!firstNetwork.isCompleted) firstNetwork.complete();
    }

    if (Platform.isAndroid && !_closed && _network == null) {
      _network = const EventChannel('com.echoshelf.echo_shelf/network')
          .receiveBroadcastStream()
          .distinct()
          .listen((event) {
        downloads.setNetwork(
            connected: event != 'offline', metered: event == 'metered');
        ready();
      }, onError: (Object _) {
        downloads.setNetwork(connected: true, metered: false);
        ready();
      }, onDone: ready);
    } else {
      ready();
    }
    _needsSetup = (enableSetup ?? Platform.isAndroid) && prefs.needsSetup;
    if (_needsSetup) await prefs.beginSetup();

    final credStore = PrefsCredentialStore(prefs);
    _credentialStore = credStore;

    _themeMode = prefs.loadThemeMode();
    _accentSeed = prefs.loadAccentSeed();
    _bookshelf = prefs.loadBookshelf();
    _localFolders = prefs.loadLocalFolders();
    _history = prefs.loadPlaybackHistory();
    _customCacheDir = prefs.loadCustomCacheDir();
    _storageAccessSuspended = prefs.loadStorageAccessSuspended();
    if (_customCacheDir != null) {
      try {
        await _checkLocation(_customCacheDir!)
            .timeout(const Duration(seconds: 5));
      } on TimeoutException {
        storageNotice = '缓存目录响应较慢，已保留原位置';
      } on PlatformException catch (error) {
        if (error.code == 'access') {
          await _markStorageAccessLost();
        } else {
          storageNotice = '缓存目录暂时无法访问，已保留原位置';
        }
      } catch (_) {
        await _markStorageAccessLost();
      }
    }
    _ignoredUpdateTag = prefs.loadIgnoredUpdateTag();
    _bookshelfViewMode = prefs.loadBookshelfViewMode();
    _gridColumns = prefs.loadGridColumns();

    await player.configureInterruptions(
        resume: prefs.resumeAfterInterruption,
        rewind: prefs.rewindAfterInterruption,
        persist: false);
    await player.setSeekSteps(
      rewindSec: prefs.loadRewindSeconds(),
      forwardSec: prefs.loadForwardSeconds(),
    );

    registry.replaceRepos(prefs.loadSubscribedRepos());
    registry.replaceIndexes(prefs.loadRepoIndexes());
    final installed = prefs.loadInstalledSources();
    registry.replaceInstalledSources(installed,
        origins: prefs.installedOrigins);
    if (registry.origins.length > prefs.installedOrigins.length) {
      await prefs.saveInstalledSources(installed, origins: registry.origins);
    }

    _rebuildInstalledProviders(credStore);
    if (prefs.loadDownloadQueue() != '[]') {
      await firstNetwork.future
          .timeout(const Duration(milliseconds: 400), onTimeout: () {});
    }
    await downloads.init();
    if (_overrideCacheRootResolver != null) {
      await _loadBookAssets();
    } else {
      unawaited(_loadBookAssets());
    }

    _initialized = true;
    notifyListeners();

    if (autoSyncOnInit &&
        registry.repos.isNotEmpty &&
        registry.repoIndexes.isEmpty) {
      unawaited(refreshRepos());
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
    if (!registry.isInstalled(manifest.id) && registry.canInstall(manifest)) {
      await _credentialStore?.clearCredentials(manifest.id);
    }
    registry.installSource(manifest);
    final store = _credentialStore;
    if (store != null) {
      _registerProviderForManifest(manifest, store);
    }
    _accountVersions[manifest.id] = accountVersion(manifest.id) + 1;
    _resetListeningSync(manifest.id);
    notifyListeners();
    await _prefs?.saveInstalledSources(registry.installedSources,
        origins: registry.origins);
  }

  Future<void> uninstallSource(String sourceId) async {
    registry.uninstallSource(sourceId);
    _resetListeningSync(sourceId);
    await _credentialStore?.clearCredentials(sourceId);
    notifyListeners();
    await _prefs?.saveInstalledSources(registry.installedSources,
        origins: registry.origins);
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
    final store = _credentialStore;
    if (store == null) throw StateError('应用尚未初始化');
    final tempProvider = DeclarativeApiSourceProvider(
      manifest: manifest,
      credentialStore: store,
      httpClient: _httpClient,
    );
    return tempProvider.checkAuth(candidate: candidateCreds);
  }

  Future<Map<String, String>> signInToSource(
    SourceManifest manifest, {
    required String account,
    required String password,
    required String ticket,
    required String random,
  }) async {
    final provider = providerFor(manifest.id);
    if (provider is! DeclarativeApiSourceProvider ||
        provider.manifest.baseUrl != manifest.baseUrl ||
        provider.manifest.version != manifest.version) {
      throw StateError('请重新打开已安装音源的配置');
    }
    final previous = await readSourceConfig(manifest.id);
    final session = await provider.signIn(
        account: account, password: password, ticket: ticket, random: random);
    final current = await readSourceConfig(manifest.id);
    if (!identical(providerFor(manifest.id), provider) ||
        current['cookie'] != previous['cookie']) {
      throw StateError('音源或账号已切换，请重新登录');
    }
    await saveSourceConfig(manifest.id, {
      if (current.containsKey('_quality')) '_quality': current['_quality']!,
      'cookie': session.cookie,
    });
    return session.profile;
  }

  Future<void> requestSourcePhoneCode(
    SourceManifest manifest, {
    required String phone,
    required String ticket,
    required String random,
  }) async {
    final provider = providerFor(manifest.id);
    if (provider is! DeclarativeApiSourceProvider ||
        provider.manifest.baseUrl != manifest.baseUrl ||
        provider.manifest.version != manifest.version) {
      throw StateError('请重新打开已安装音源的配置');
    }
    await provider.requestPhoneCode(
        phone: phone, ticket: ticket, random: random);
  }

  Future<Map<String, String>> signInToSourceWithPhoneCode(
    SourceManifest manifest, {
    required String phone,
    required String code,
  }) async {
    final provider = providerFor(manifest.id);
    if (provider is! DeclarativeApiSourceProvider ||
        provider.manifest.baseUrl != manifest.baseUrl ||
        provider.manifest.version != manifest.version) {
      throw StateError('请重新打开已安装音源的配置');
    }
    final previous = await readSourceConfig(manifest.id);
    final session = await provider.signInWithPhoneCode(phone: phone, code: code);
    final current = await readSourceConfig(manifest.id);
    if (!identical(providerFor(manifest.id), provider) ||
        current['cookie'] != previous['cookie']) {
      throw StateError('音源或账号已切换，请重新登录');
    }
    await saveSourceConfig(manifest.id, {
      if (current.containsKey('_quality')) '_quality': current['_quality']!,
      'cookie': session.cookie,
    });
    return session.profile;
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

  final _accountVersions = <String, int>{};
  int accountVersion(String id) => _accountVersions[id] ?? 0;

  Future<void> logoutSource(SourceManifest manifest) async {
    final provider = providerFor(manifest.id);
    _syncs.remove(manifest.id)?.close();
    if (provider is DeclarativeApiSourceProvider) {
      await provider.logout();
    } else {
      await _credentialStore?.clearCredentials(manifest.id);
    }
    _accountVersions[manifest.id] = accountVersion(manifest.id) + 1;
    _resetListeningSync(manifest.id);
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

  /// Removing a shelf entry never deletes its files, history or playback position.
  Future<int?> removeShelfBook(Audiobook book) async {
    final index = _bookshelf.indexWhere(
        (b) => b.id == book.id && b.sourceId == book.sourceId);
    if (index < 0) return null;
    final previous = _bookshelf;
    final next = List<Audiobook>.of(previous)..removeAt(index);
    await _replaceShelf(previous, next);
    return index;
  }

  Future<void> restoreShelfBook(Audiobook book, int index) async {
    if (isInBookshelf(book.id, book.sourceId)) return;
    final next = List<Audiobook>.of(_bookshelf)
      ..insert(index.clamp(0, _bookshelf.length), bookAssets.describe(book));
    await _replaceShelf(_bookshelf, next);
  }

  Future<void> _replaceShelf(List<Audiobook> previous, List<Audiobook> next) async {
    _bookshelf = next;
    notifyListeners();
    try {
      await _prefs?.saveBookshelf(next);
    } catch (_) {
      if (identical(_bookshelf, next)) {
        _bookshelf = previous;
        notifyListeners();
      }
      rethrow;
    }
  }

  Future<bool> toggleBookshelf(Audiobook book) async {
    final existingIndex = _bookshelf.indexWhere(
      (b) => b.id == book.id && b.sourceId == book.sourceId,
    );
    final added = existingIndex < 0;
    if (added) {
      unawaited(bookAssets.remember(book));
      _bookshelf = [bookAssets.describe(book), ..._bookshelf];
    } else {
      final next = List<Audiobook>.from(_bookshelf);
      next.removeAt(existingIndex);
      _bookshelf = next;
    }
    notifyListeners();
    await _prefs?.saveBookshelf(_bookshelf);
    return added;
  }

  /// Adds a batch of source books to the local bookshelf in one persistence
  /// operation. This keeps an account feed useful offline without coupling the
  /// bookshelf to a particular source implementation.
  Future<int> addBooksToBookshelf(Iterable<Audiobook> books) async {
    final next = List<Audiobook>.from(_bookshelf);
    var added = 0;
    for (final book in books) {
      if (next.any(
          (item) => item.id == book.id && item.sourceId == book.sourceId)) {
        continue;
      }
      unawaited(bookAssets.remember(book));
      next.insert(0, bookAssets.describe(book));
      added++;
    }
    if (added == 0) return 0;
    _bookshelf = next;
    notifyListeners();
    await _prefs?.saveBookshelf(_bookshelf);
    return added;
  }

  Future<int?> pickAndImportLocalFolder() async {
    final picked = await _folderPicker.pickAudioDirectory();
    if (picked == null) return null;
    return _importReadableFolder(picked);
  }

  Future<int> importLocalFolderPath(String folderPath) async {
    await _folderPicker.requireAudioAccess();
    return _importReadableFolder(folderPath.trim());
  }

  Future<int> _importReadableFolder(String folderPath) async {
    if (!p.isAbsolute(folderPath) || !await Directory(folderPath).exists()) {
      throw StateError('目录不存在或无法访问，请重新选择音频文件夹');
    }
    await addLocalFolder(folderPath);
    final scanned = await _localAudioProvider.browseLatest();
    var addedCount = 0;
    for (final book in scanned) {
      if (!isInBookshelf(book.id, book.sourceId)) {
        await toggleBookshelf(book);
        addedCount++;
      } else {
        final i = _bookshelf
            .indexWhere((b) => b.sourceId == book.sourceId && b.id == book.id);
        _bookshelf[i] = book;
      }
    }
    await _prefs?.saveBookshelf(_bookshelf);
    notifyListeners();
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
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      _syncError = '请输入完整的仓库索引地址';
      notifyListeners();
      return;
    }
    registry.addRepo(SubscribedRepo(name: uri.host, indexUrl: trimmed));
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

  bool _closed = false;
  Future<void> refreshRepos() async {
    if (_isSyncingRepos) return;
    _isSyncingRepos = true;
    _syncError = null;
    notifyListeners();

    try {
      final failures = <String>[];
      for (final repo in List<SubscribedRepo>.from(registry.repos)) {
        if (!repo.enabled) continue;
        try {
          final index = await _repoClient.fetchIndex(repo.indexUrl);
          registry.updateRepoIndex(repo.indexUrl, index);
        } catch (error) {
          failures.add('${repo.name}（$error）');
        }
      }
      if (failures.isNotEmpty) _syncError = failures.join('、');
      await _prefs?.saveSubscribedRepos(registry.repos);
      await _prefs?.saveRepoIndexes(registry.repoIndexes);
    } catch (err) {
      _syncError = err.toString();
    } finally {
      _isSyncingRepos = false;
      if (!_closed) notifyListeners();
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
    final old = await store.readCredentials(sourceId);
    final config = Map<String, String>.from(values);
    final changedAccount = old['cookie'] != config['cookie'];
    if (changedAccount || (config['cookie'] ?? '').isEmpty) {
      config.remove(syncProgressKey);
    }
    if (config[syncProgressKey] != 'true') config.remove(reportTimeKey);
    final reset = changedAccount ||
        old[syncProgressKey] != config[syncProgressKey] ||
        old[reportTimeKey] != config[reportTimeKey];
    if (reset) _syncs.remove(sourceId)?.close();
    await store.writeCredentials(sourceId, config);
    final fields =
        registry.installedManifestFor(sourceId)?.auth.fields ?? const [];
    if (changedAccount ||
        fields.any((field) => old[field.key] != config[field.key])) {
      _accountVersions[sourceId] = accountVersion(sourceId) + 1;
    }
    if (reset) _resetListeningSync(sourceId);
    notifyListeners();
  }

  void _resetListeningSync(String sourceId) {
    _syncs.remove(sourceId)?.close();
    player.refreshListeningSync(sourceId);
  }

  ListeningSync? _listeningSyncFor(String id) {
    final provider = providerFor(id);
    if (provider is! DeclarativeApiSourceProvider ||
        !provider.manifest.supportsProgressSync) {
      return null;
    }
    final values = _prefs?.readSourceCredentials(id);
    if (values == null ||
        values[syncProgressKey] != 'true' ||
        (values['cookie'] ?? '').isEmpty) {
      return null;
    }
    return _syncs.putIfAbsent(
        id,
        () => ListeningSync(
              send: provider.writeProgress,
              reportTime: values[reportTimeKey] == 'true',
            ));
  }

  String? lastSyncResult(String id) => _syncs[id]?.lastResult;

  /// Called once the directory is available. Never move an active player or
  /// let a late network response overwrite a newer local checkpoint.
  Future<String?> pullListeningProgress(
      Audiobook book, List<AudioChapter> chapters) async {
    final id = book.sourceId;
    final sync = _listeningSyncFor(id);
    final provider = providerFor(id);
    bool active() =>
        player.currentBook?.sourceId == id && player.currentBook?.id == book.id;
    if (sync == null ||
        provider is! DeclarativeApiSourceProvider ||
        chapters.isEmpty ||
        active()) {
      return null;
    }
    try {
      final remote = await provider.readProgress(book.id, chapters);
      if (!identical(_syncs[id], sync) || remote == null || active()) {
        return null;
      }
      final local = getSavedProgress(book);
      if (local != null &&
          (local.updatedAt == null ||
              remote.updatedAt == null ||
              !remote.updatedAt!.isAfter(local.updatedAt!))) {
        return null;
      }
      final key = PlayerController.bookKeyFor(id, book.id);
      await _prefs!
          .savePlaybackProgress(key, remote.copyWith(speed: local?.speed));
      if (!identical(_syncs[id], sync)) return null;
      notifyListeners();
      return '已同步云端进度';
    } on SourceAuthExpiredException {
      return '登录已失效，使用本机进度';
    } catch (_) {
      return '暂时无法同步，使用本机进度';
    }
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

  int _coverPlayTicket = 0;
  int beginCoverPlay() => ++_coverPlayTicket;
  int get coverPlayTicket => _coverPlayTicket;

  void rememberDetail(Audiobook book) {
    unawaited(bookAssets.remember(book, detail: true));
    final i = _bookshelf
        .indexWhere((b) => b.sourceId == book.sourceId && b.id == book.id);
    if (i >= 0) {
      _bookshelf[i] = bookAssets.describe(book);
      unawaited(_prefs?.saveBookshelf(_bookshelf));
      notifyListeners();
    }
  }

  Audiobook cachedBook(CachedChapterRecord record) {
    final key = record.bookKey;
    final split = key.indexOf('::');
    if (split < 1) throw StateError('无法识别离线书籍');
    final snapshot = record.bookSnapshot;
    if (snapshot != null && snapshot.id == key.substring(split + 2)) {
      return bookAssets.describe(snapshot);
    }
    return bookAssets.describe([
          ..._bookshelf,
          ..._history.map((entry) => entry.book)
        ]
            .where((book) =>
                PlayerController.bookKeyFor(book.sourceId, book.id) == key)
            .firstOrNull ??
        Audiobook(
            id: key.substring(split + 2),
            sourceId: key.substring(0, split),
            title: record.bookTitle));
  }

  List<AudioChapter> offlineChapters(Audiobook book, {String? quality}) {
    final records = downloads.playableRecords(
        PlayerController.bookKeyFor(book.sourceId, book.id),
        quality: quality);
    return [
      for (final (i, record) in records.indexed)
        AudioChapter(
            id: record.chapterId,
            bookId: book.id,
            title: record.chapterTitle,
            index: record.section > 0 ? record.section - 1 : i,
            durationMs: record.durationMs,
            streamUrl: record.localPath)
    ];
  }

  Future<void> playOffline(CachedChapterRecord selected,
      {bool resumeBook = false}) {
    final book = cachedBook(selected);
    return startOffline(book,
        chapterId: resumeBook ? null : selected.chapterId,
        quality: resumeBook ? null : selected.qualityId);
  }

  Future<void> startOffline(Audiobook book,
      {String? chapterId, String? quality}) {
    final chapters = offlineChapters(book, quality: quality);
    final saved = getSavedProgress(book);
    if (chapterId == null &&
        saved != null &&
        !chapters.any((c) => c.id == saved.chapterId)) {
      throw StateError('上次收听的章节未缓存，请展开列表选择章节');
    }
    final index = chapterId == null
        ? null
        : chapters.indexWhere((chapter) => chapter.id == chapterId);
    if (chapters.isEmpty || (index != null && index < 0)) {
      throw StateError('缓存不可用，请检查文件或重新授权目录');
    }
    return Future.wait([
      player.playBook(bookAssets.describe(book), chapters,
          startIndex: index,
          offlineFiles: {
            for (final chapter in chapters) chapter.id: chapter.streamUrl
          }),
      if (_prefs != null) _prefs!.saveLastPlayedBook(book),
    ]).then((_) {});
  }

  /// Quick play starts from disk. Only the normal cover action may upgrade
  /// to the complete queue. Explicit offline playback never requests a catalog.
  Future<void> playCachedFirst(Audiobook book) async {
    final playing = startOffline(book);
    final load = player.activeLoad;
    await playing;
    if (_closed ||
        player.activeLoad != load ||
        downloads.offline ||
        player.errorMessage != null ||
        !player.offlineOnly) {
      return;
    }
    final provider = providerFor(book.sourceId);
    if (provider == null) return;
    unawaited(_extendQueue(book, provider, load));
  }

  Future<void> _extendQueue(
      Audiobook book, AudioSourceProvider provider, int load) async {
    try {
      final catalog = await provider.getChapters(book.id);
      if (_closed ||
          downloads.offline ||
          !identical(provider, providerFor(book.sourceId))) {
        return;
      }
      player.attachCatalog(load, catalog);
    } catch (_) {
      // A failed refresh must leave the local queue intact.
    }
  }

  Future<void> playBook(
    Audiobook book,
    List<AudioChapter> chapters, {
    int? startIndex,
    bool resumeSavedProgress = true,
  }) async {
    unawaited(bookAssets.remember(book));
    // Selecting a chapter updates the player synchronously, even on a slow network.
    await Future.wait([
      player.playBook(book, chapters,
          startIndex: startIndex, resumeSavedProgress: resumeSavedProgress),
      if (_prefs != null) _prefs!.saveLastPlayedBook(book),
    ]);
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_network?.cancel());
    downloads.removeListener(_forwardChildChanges);
    bookAssets.dispose();
    downloads.dispose();
    player.removeListener(_forwardChildChanges);
    player.dispose();
    _syncs.clear();
    super.dispose();
  }
}
