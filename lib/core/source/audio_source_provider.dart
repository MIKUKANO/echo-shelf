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
