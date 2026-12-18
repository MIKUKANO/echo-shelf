import 'dart:convert';
import 'dart:io';

import 'package:echo_shelf/core/models/source_manifest.dart';
import 'package:echo_shelf/core/source/source_registry.dart';
import 'package:echo_shelf/core/source/source_repo_client.dart';
import 'package:echo_shelf/core/storage/app_preferences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const first =
    SubscribedRepo(name: '一', indexUrl: 'https://one.example/index.json');
const second =
    SubscribedRepo(name: '二', indexUrl: 'https://two.example/index.json');
SourceManifest source(String version,
        {String base = 'https://api.example', String id = 'demo'}) =>
    SourceManifest(
        id: id,
        name: '书库',
        type: 'api_json',
        lang: 'zh',
        version: version,
        description: '',
        baseUrl: base,
        rules: const SourceRulesConfig(
            latest: SourceRuleAction(path: '/books', itemsPath: 'list')));
SourceRepoIndex indexOf(SourceManifest item) => SourceRepoIndex(
    schemaVersion: 1, repoName: '示例', repoUrl: '', sources: [item]);

void main() {
  test('new profiles have no subscriptions or remote providers', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    expect(prefs.loadSubscribedRepos(), isEmpty);
    expect(prefs.loadInstalledSources(), isEmpty);
    expect(SourceRegistry().repos, isEmpty);
  });

  test('source identity is pinned to the original repository across restarts',
      () async {
    final a = source('1.0.0'), b = source('9.0.0');
    final registry = SourceRegistry()
      ..addRepo(first)
      ..addRepo(second)
      ..updateRepoIndex(first.indexUrl, indexOf(a))
      ..updateRepoIndex(second.indexUrl, indexOf(b));
    expect(registry.catalogSources.single, same(a));
    registry.installSource(a);
    expect(registry.hasUpdate(b), isFalse);
    expect(() => registry.installSource(b), throwsStateError);
    SharedPreferences.setMockInitialValues({});
    final prefs = AppPreferences(await SharedPreferences.getInstance());
    await prefs.saveInstalledSources(registry.installedSources,
        origins: registry.origins);
    final restored = SourceRegistry()
      ..addRepo(second)
      ..updateRepoIndex(second.indexUrl, indexOf(b));
    final installed = prefs.loadInstalledSources();
    restored.replaceInstalledSources(installed,
        origins: prefs.installedOrigins);
    expect(restored.catalogSources, isEmpty);
    expect(restored.hasUpdate(b), isFalse);
    restored.addRepo(first);
    for (final candidate in [
      source('0.9.9'),
      source('2.0.0', base: 'https://new.example')
    ]) {
      restored.updateRepoIndex(first.indexUrl, indexOf(candidate));
      expect(restored.hasUpdate(candidate), isFalse);
    }
    final newer = source('1.10.0');
    restored.updateRepoIndex(first.indexUrl, indexOf(newer));
    expect(restored.hasUpdate(newer), isTrue);
    restored.installSource(newer);
    restored.removeRepo(first.indexUrl);
    expect(restored.catalogSources, isEmpty);
    expect(restored.installedSources.single.version, '1.10.0');
  });

  test(
      'legacy cached catalogs recover the original owner without changing book keys',
      () {
    final old =
        SourceManifest.fromJson(source('1.0.0').toJson()..remove('rules'));
    final registry = SourceRegistry()
      ..addRepo(first)
      ..updateRepoIndex(first.indexUrl, indexOf(old))
      ..replaceInstalledSources([old]);
    expect(registry.origins[old.id], first.indexUrl);
    expect(old.supported, isFalse);
    final updated = source('1.1.0');
    registry.updateRepoIndex(first.indexUrl, indexOf(updated));
    expect(registry.hasUpdate(updated), isTrue);
    registry.installSource(updated);
    expect(registry.installedSources.single.id, old.id);
  });

  test('delisting keeps the installed copy pinned to its original repository',
      () {
    final removed = source('1.0.0');
    final otherRepoCopy = source('2.0.0');
    final remaining = source('1.0.0', id: 'remaining');
    final registry = SourceRegistry()
      ..addRepo(first)
      ..updateRepoIndex(first.indexUrl, indexOf(removed))
      ..installSource(removed)
      ..addRepo(second)
      ..updateRepoIndex(second.indexUrl, indexOf(otherRepoCopy))
      ..updateRepoIndex(first.indexUrl, indexOf(remaining));

    expect(registry.catalogSources.single, same(remaining));
    expect(registry.installedManifestFor(removed.id), same(removed));
    expect(registry.origins[removed.id], first.indexUrl);
    expect(registry.hasUpdate(otherRepoCopy), isFalse);
    expect(() => registry.installSource(otherRepoCopy), throwsStateError);
  });

  test('invalid catalog cannot shadow local audio or duplicate source IDs',
      () async {
    for (final data in [
      indexOf(source('1', id: 'local-audio')).toJson(),
      indexOf(source('1')).toJson()..['schemaVersion'] = 2,
      indexOf(source('1')).toJson()
        ..['sources'] = [source('1').toJson(), source('2').toJson()],
    ]) {
      final client = SourceRepoClient(
          httpClient: MockClient((_) async =>
              http.Response.bytes(utf8.encode(jsonEncode(data)), 200)));
      await expectLater(
          client.fetchIndex(first.indexUrl), throwsFormatException);
    }
  });

  const file = String.fromEnvironment('SOURCE_INDEX');
  const previous = String.fromEnvironment('SOURCE_PREVIOUS_INDEX');
  if (file.isNotEmpty && previous.isNotEmpty) {
    test('existing subscriptions update in place using the earlier index',
        () async {
      Future<SourceRepoIndex> parse(String path) async =>
          SourceRepoIndex.fromJson(jsonDecode(await File(path).readAsString()));
      final old = await parse(previous);
      final next = await parse(file);
      final registry = SourceRegistry()
        ..addRepo(first)
        ..updateRepoIndex(first.indexUrl, old)
        ..replaceInstalledSources(old.sources)
        ..updateRepoIndex(first.indexUrl, next);
      final listedIds = next.sources.map((s) => s.id).toSet();
      for (final current in old.sources) {
        if (!listedIds.contains(current.id)) {
          expect(registry.catalogSources.map((s) => s.id),
              isNot(contains(current.id)));
          expect(registry.installedManifestFor(current.id), same(current));
          expect(registry.origins[current.id], first.indexUrl);
          continue;
        }
        final candidate =
            registry.catalogSources.singleWhere((s) => s.id == current.id);
        if (current.version != candidate.version) {
          expect(registry.hasUpdate(candidate), isTrue, reason: current.id);
          registry.installSource(candidate);
        }
        expect(registry.installedManifestFor(current.id)!.supported, isTrue);
        expect(registry.origins[current.id], first.indexUrl);
      }
    });
  }
  if (file.isNotEmpty) {
    test('external catalog is installable after preferences round trip',
        () async {
      final bytes = await File(file).readAsBytes();
      final client = SourceRepoClient(
          httpClient: MockClient((_) async => http.Response.bytes(bytes, 200)));
      final index = await client.fetchIndex(first.indexUrl);
      final registry = SourceRegistry()
        ..addRepo(first)
        ..updateRepoIndex(first.indexUrl, index);
      expect(registry.catalogSources, isNotEmpty);
      for (final item in registry.catalogSources) {
        registry.installSource(item);
        final restored =
            SourceManifest.fromJson(jsonDecode(jsonEncode(item.toJson())));
        expect(restored.toJson(), item.toJson());
        final rules = restored.rules;
        if (rules != null) {
          final source = (jsonDecode(utf8.decode(bytes))['sources'] as List)
              .singleWhere((e) => e['id'] == item.id);
          final raw = source['rules'];
          if (source['auth']?['nativeLogin'] != null) {
            expect(
                restored.nativeLogin?.toJson(), source['auth']['nativeLogin']);
          }
          if (raw['progressSync'] != null) {
            expect(restored.supportsProgressSync, isTrue);
            expect(rules.progressSync?.toJson(), raw['progressSync']);
          }
          expect(rules.categories.length, raw['categories']?.length ?? 0);
          expect(rules.rankings.length, raw['rankings']?.length ?? 0);
        }
      }
      expect(registry.installedSources, hasLength(index.sources.length));
    });
  }
}
