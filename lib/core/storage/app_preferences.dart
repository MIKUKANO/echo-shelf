import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/audiobook.dart';
import '../models/book_playback_settings.dart';
import '../models/cached_chapter.dart';
import '../models/playback_history.dart';
import '../models/playback_state.dart';
import '../models/source_manifest.dart';
import '../source/audio_source_provider.dart';
import '../source/source_registry.dart';
import '../theme/app_palette.dart';

/// Persisted application preferences, bookshelf, repos, and source settings.
class AppPreferences {
  AppPreferences(this._prefs);

  final SharedPreferences _prefs;

  static const _setupKey = 'tingyu_setup_v1';
  bool get needsSetup =>
      _prefs.getBool(_setupKey) ??
      !_prefs.getKeys().any((key) =>
          key.startsWith('echo_') || key == 'tingyu_download_queue_v1');
  Future<void> beginSetup() async {
    // Keep the guide visible if the app closes during the first repository sync.
    if (_prefs.getBool(_setupKey) == null) {
      await _prefs.setBool(_setupKey, true);
    }
  }

  Future<void> finishSetup() async {
    if (!await _prefs.setBool(_setupKey, false)) throw StateError('设置保存失败');
  }

  static const _themeModeKey = 'echo_theme_mode';
  static const _accentSeedKey = 'echo_accent_seed';
  static const _bookshelfKey = 'echo_bookshelf_v1';
  static const _reposKey = 'echo_subscribed_repos_v1';
  static const _repoIndexesKey = 'echo_repo_indexes_v1';
  static const _localFoldersKey = 'echo_local_folders_v1';
  static const _credPrefix = 'echo_source_cred_';
  static const _progressPrefix = 'echo_book_progress_';
  static const _bookSettingsPrefix = 'echo_book_settings_';
  static const _lastBookKey = 'echo_last_played_book_v1';
  static const _downloadQueueKey = 'tingyu_download_queue_v1';
  static const _cachedChaptersKey = 'echo_cached_chapters_v1';
  static const _historyKey = 'echo_playback_history_v1';
  static const _installedSourcesKey = 'echo_installed_sources_v1';
  static const _rewindSecKey = 'echo_seek_rewind_sec_v1';
  static const _forwardSecKey = 'echo_seek_forward_sec_v1';
  static const _customCacheDirKey = 'echo_custom_cache_dir_v1';
  static const _storageAccessSuspendedKey = 'echo_storage_access_suspended_v1';
  static const _ignoredUpdateTagKey = 'echo_ignored_update_tag_v1';
  static const _bookshelfViewModeKey = 'echo_bookshelf_view_mode_v1';
  static const _gridColumnsKey = 'echo_grid_columns_v1';

  ThemeMode loadThemeMode() {
    final raw = _prefs.getString(_themeModeKey);
    return ThemeMode.values.firstWhere(
      (mode) => mode.name == raw,
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> saveThemeMode(ThemeMode mode) async {
    await _prefs.setString(_themeModeKey, mode.name);
  }

  int loadAccentSeed() {
    return _prefs.getInt(_accentSeedKey) ?? AppPalette.defaultSeed;
  }

  Future<void> saveAccentSeed(int seed) async {
    await _prefs.setInt(_accentSeedKey, seed);
  }

  List<Audiobook> loadBookshelf() {
    final raw = _prefs.getString(_bookshelfKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return list
          .whereType<Map<String, dynamic>>()
          .map(Audiobook.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveBookshelf(List<Audiobook> books) async {
    final encoded = jsonEncode(books.map((b) => b.toJson()).toList());
    await _prefs.setString(_bookshelfKey, encoded);
  }

  List<SubscribedRepo> loadSubscribedRepos() {
    final raw = _prefs.getString(_reposKey);
    if (raw == null || raw.isEmpty) {
      return [];
    }
    try {
      final list = jsonDecode(raw);
      if (list is! List) return [];
      return list
          .whereType<Map<String, dynamic>>()
          .map(SubscribedRepo.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveSubscribedRepos(List<SubscribedRepo> repos) async {
    final encoded = jsonEncode(repos.map((r) => r.toJson()).toList());
    await _prefs.setString(_reposKey, encoded);
  }

  Map<String, SourceRepoIndex> loadRepoIndexes() {
    final raw = _prefs.getString(_repoIndexesKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return {};
      final result = <String, SourceRepoIndex>{};
      for (final entry in map.entries) {
        final value = entry.value;
        if (value is Map<String, dynamic>) {
          result[entry.key.toString()] = SourceRepoIndex.fromJson(value);
        }
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveRepoIndexes(Map<String, SourceRepoIndex> indexes) async {
    final encoded = jsonEncode(
      indexes.map((key, value) => MapEntry(key, value.toJson())),
    );
    await _prefs.setString(_repoIndexesKey, encoded);
  }

  List<String> loadLocalFolders() {
    return _prefs.getStringList(_localFoldersKey) ?? [];
  }

  Future<void> saveLocalFolders(List<String> folders) async {
    await _prefs.setStringList(_localFoldersKey, folders);
  }

  Map<String, String> readSourceCredentials(String sourceId) {
    final raw = _prefs.getString('$_credPrefix$sourceId');
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
    } catch (_) {
      return {};
    }
  }

  Future<void> writeSourceCredentials(
    String sourceId,
    Map<String, String> values,
  ) async {
    await _prefs.setString('$_credPrefix$sourceId', jsonEncode(values));
  }

  Future<void> clearSourceCredentials(String sourceId) async {
    await _prefs.remove('$_credPrefix$sourceId');
  }

  PlaybackProgress? loadPlaybackProgress(String bookKey) {
    final raw = _prefs.getString('$_progressPrefix$bookKey');
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return PlaybackProgress.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> savePlaybackProgress(
    String bookKey,
    PlaybackProgress progress,
  ) async {
    await _prefs.setString(
      '$_progressPrefix$bookKey',
      jsonEncode(progress.toJson()),
    );
  }

  BookPlaybackSettings loadBookSettings(String bookKey) {
    final raw = _prefs.getString('$_bookSettingsPrefix$bookKey');
    if (raw == null || raw.isEmpty) return const BookPlaybackSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) {
        return const BookPlaybackSettings();
      }
      return BookPlaybackSettings.fromJson(decoded);
    } catch (_) {
      return const BookPlaybackSettings();
    }
  }

  Future<void> saveBookSettings(
    String bookKey,
    BookPlaybackSettings settings,
  ) async {
    await _prefs.setString(
      '$_bookSettingsPrefix$bookKey',
      jsonEncode(settings.toJson()),
    );
  }

  Audiobook? loadLastPlayedBook() {
    final raw = _prefs.getString(_lastBookKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      return Audiobook.fromJson(decoded);
    } catch (_) {
      return null;
    }
  }

  Future<void> saveLastPlayedBook(Audiobook book) async {
    await _prefs.setString(_lastBookKey, jsonEncode(book.toJson()));
  }

  String loadDownloadQueue() => _prefs.getString(_downloadQueueKey) ?? '[]';

  Future<void> saveDownloadQueue(String value) async {
    if (!await _prefs.setString(_downloadQueueKey, value)) {
      throw StateError('无法保存下载队列');
    }
  }

  List<CachedChapterRecord> loadCachedChapters() {
    final raw = _prefs.getString(_cachedChaptersKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final result = <CachedChapterRecord>[];
      for (final row in decoded.whereType<Map<String, dynamic>>()) {
        try {
          result.add(CachedChapterRecord.fromJson(row));
        } catch (_) {
          // An invalid entry must not hide every other cached book.
        }
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveCachedChapters(List<CachedChapterRecord> records) async {
    final encoded = jsonEncode(records.map((r) => r.toJson()).toList());
    if (!await _prefs.setString(_cachedChaptersKey, encoded)) {
      throw StateError('无法保存缓存记录');
    }
  }

  List<PlaybackHistoryEntry> loadPlaybackHistory() {
    final raw = _prefs.getString(_historyKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(PlaybackHistoryEntry.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> savePlaybackHistory(List<PlaybackHistoryEntry> entries) async {
    final encoded = jsonEncode(entries.map((e) => e.toJson()).toList());
    await _prefs.setString(_historyKey, encoded);
  }

  final installedOrigins = <String, String>{};

  List<SourceManifest> loadInstalledSources() {
    installedOrigins.clear();
    final raw = _prefs.getString(_installedSourcesKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map<String, dynamic>>().map((row) {
        final source = SourceManifest.fromJson(row);
        final origin = row['_installedFrom'];
        if (origin is String && origin.isNotEmpty) {
          installedOrigins[source.id] = origin;
        }
        return source;
      }).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveInstalledSources(List<SourceManifest> sources,
      {Map<String, String> origins = const {}}) async {
    final encoded = jsonEncode([
      for (final source in sources)
        {
          ...source.toJson(),
          if (origins.containsKey(source.id))
            '_installedFrom': origins[source.id],
        }
    ]);
    await _prefs.setString(_installedSourcesKey, encoded);
  }

  bool get resumeAfterInterruption =>
      _prefs.getBool('echo_resume_interruption') ?? true;
  bool get rewindAfterInterruption =>
      _prefs.getBool('echo_rewind_interruption') ?? true;

  Future<void> saveInterruptions(bool resume, bool rewind) async {
    await _prefs.setBool('echo_resume_interruption', resume);
    await _prefs.setBool('echo_rewind_interruption', rewind);
  }

  int loadRewindSeconds() {
    return (_prefs.getInt(_rewindSecKey) ?? 15).clamp(5, 120);
  }

  Future<void> saveRewindSeconds(int seconds) async {
    await _prefs.setInt(_rewindSecKey, seconds.clamp(5, 120));
  }

  int loadForwardSeconds() {
    return (_prefs.getInt(_forwardSecKey) ?? 30).clamp(5, 120);
  }

  Future<void> saveForwardSeconds(int seconds) async {
    await _prefs.setInt(_forwardSecKey, seconds.clamp(5, 120));
  }

  String? loadCustomCacheDir() {
    final raw = _prefs.getString(_customCacheDirKey)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<void> saveCustomCacheDir(String? path) async {
    final trimmed = path?.trim();
    final saved = trimmed == null || trimmed.isEmpty
        ? await _prefs.remove(_customCacheDirKey)
        : await _prefs.setString(_customCacheDirKey, trimmed);
    if (!saved) throw StateError('缓存位置保存失败，请重试');
  }

  bool loadStorageAccessSuspended() =>
      _prefs.getBool(_storageAccessSuspendedKey) ?? false;

  Future<void> saveStorageAccessSuspended(bool value) async {
    if (!await _prefs.setBool(_storageAccessSuspendedKey, value)) {
      throw StateError('缓存目录状态保存失败，请重试');
    }
  }

  String? loadIgnoredUpdateTag() {
    final raw = _prefs.getString(_ignoredUpdateTagKey)?.trim();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<void> saveIgnoredUpdateTag(String? tag) async {
    final trimmed = tag?.trim();
    if (trimmed == null || trimmed.isEmpty) {
      await _prefs.remove(_ignoredUpdateTagKey);
    } else {
      await _prefs.setString(_ignoredUpdateTagKey, trimmed);
    }
  }

  String loadBookshelfViewMode() {
    final raw = _prefs.getString(_bookshelfViewModeKey);
    if (raw == 'wave' || raw == 'grid' || raw == 'list') {
      return raw!;
    }
    return 'wave';
  }

  Future<void> saveBookshelfViewMode(String mode) async {
    await _prefs.setString(_bookshelfViewModeKey, mode);
  }

  int loadGridColumns() {
    return (_prefs.getInt(_gridColumnsKey) ?? 3).clamp(2, 4);
  }

  Future<void> saveGridColumns(int columns) async {
    await _prefs.setInt(_gridColumnsKey, columns.clamp(2, 4));
  }
}

/// SharedPreferences-backed implementation of [SourceCredentialStore].
class PrefsCredentialStore implements SourceCredentialStore {
  PrefsCredentialStore(this._preferences);

  final AppPreferences _preferences;

  @override
  Future<Map<String, String>> readCredentials(String sourceId) async {
    return _preferences.readSourceCredentials(sourceId);
  }

  @override
  Future<void> writeCredentials(
    String sourceId,
    Map<String, String> values,
  ) async {
    await _preferences.writeSourceCredentials(sourceId, values);
  }

  @override
  Future<void> clearCredentials(String sourceId) async {
    await _preferences.clearSourceCredentials(sourceId);
  }
}
