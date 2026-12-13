import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/audiobook.dart';
import '../models/source_manifest.dart';
import '../source/audio_source_provider.dart';
import '../source/source_registry.dart';
import '../theme/app_palette.dart';

/// Persisted application preferences, bookshelf, repos, and source settings.
class AppPreferences {
  AppPreferences(this._prefs);

  final SharedPreferences _prefs;

  static const _themeModeKey = 'echo_theme_mode';
  static const _accentSeedKey = 'echo_accent_seed';
  static const _bookshelfKey = 'echo_bookshelf_v1';
  static const _reposKey = 'echo_subscribed_repos_v1';
  static const _repoIndexesKey = 'echo_repo_indexes_v1';
  static const _localFoldersKey = 'echo_local_folders_v1';
  static const _credPrefix = 'echo_source_cred_';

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
      return [
        const SubscribedRepo(
          name: 'EchoShelf 官方音源仓库',
          indexUrl: SourceRegistry.defaultOfficialRepoUrl,
        ),
      ];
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
