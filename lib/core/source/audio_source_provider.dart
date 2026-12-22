import '../models/audiobook.dart';
import '../models/chapter.dart';
import '../models/source_manifest.dart';

/// Resolved stream target ready for playback.
class AudioStreamSource {
  const AudioStreamSource({
    required this.url,
    this.headers = const {},
    this.isLocalFile = false,
  });

  final String url;
  final Map<String, String> headers;
  final bool isLocalFile;
}

/// Abstract local store for per-source user configuration and credentials.
abstract class SourceCredentialStore {
  Future<Map<String, String>> readCredentials(String sourceId);
  Future<void> writeCredentials(String sourceId, Map<String, String> values);
  Future<void> clearCredentials(String sourceId);
}

/// Unified modular provider interface implemented by all local and remote sources.
abstract class AudioSourceProvider {
  SourceManifest get manifest;

  Future<List<Audiobook>> search(String query, {int page = 1});

  Future<List<Audiobook>> browseLatest({int page = 1});

  Future<Audiobook> getDetail(String bookId);

  Future<List<AudioChapter>> getChapters(String bookId);

  Future<AudioStreamSource> resolveStream(AudioChapter chapter);
}

/// A transient upstream failure. Never retry permission or login errors.
class TemporarySourceException implements Exception {
  const TemporarySourceException(this.status);
  final int status;
  @override
  String toString() => '服务暂时不可用 (HTTP $status)';
}

/// Thrown when a source requires login or its saved session has expired.
class SourceAuthExpiredException implements Exception {
  const SourceAuthExpiredException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Safe, client-authored diagnostics for an interactive login attempt.
class SourceLoginFailure extends SourceAuthExpiredException {
  const SourceLoginFailure(super.message);
}

/// Optional catalog capabilities, independent of the transport and source ID.
abstract interface class DiscoveryProvider implements AudioSourceProvider {
  bool get hasLatest;
  bool get hasSearch;
  List<DiscoveryFeed> get categories;
  List<DiscoveryFeed> get rankings;
  Future<List<Audiobook>> browseFeed(DiscoveryFeed feed,
      {String? period, int page = 1});
}

/// Optional book lists associated with a signed-in account. Never auto-selected.
abstract interface class AccountLibraryProvider implements DiscoveryProvider {
  List<DiscoveryFeed> get accountFeeds;
}
