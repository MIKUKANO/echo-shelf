import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../models/audiobook.dart';

/// Local presentation data, independent of signed audio URLs and the download
/// queue. A remote book is identified by source and book ID, never by title.
class BookAssetCache extends ChangeNotifier {
  BookAssetCache(
      {required http.Client client,
      required this.offline,
      required this.protectedBooks,
      this.browseLimit = 240})
      : _client = client;

  final http.Client _client;
  final bool Function() offline;
  final Set<String> Function() protectedBooks;
  final int browseLimit;
  static const _maxImage = 5 * 1024 * 1024;
  static const _maxBrowseBytes = 64 * 1024 * 1024;
  static const _fresh = Duration(days: 7);
  final _books = <String, Audiobook>{};
  final _covers = <String, _Cover>{};
  final _inflight = <String, Future<void>>{};
  final _failures = <String, DateTime>{};
  final _slots = Queue<Completer<void>>();
  int _running = 0;
  bool _disposed = false;
  Directory? _dir;
  bool get available => _dir != null && !_disposed;
  Future<void> _writes = Future.value();

  static String _digest(String value) =>
      sha256.convert(utf8.encode(value)).toString();
  static String _key(Audiobook book) => '${book.sourceId}::${book.id}';
  File _file(String name) => File(p.join(_dir!.path, name));

  Future<void> init(Directory parent) async {
    if (_disposed || _dir != null) return;
    final dir = Directory(p.join(parent.path, '.tingyu-books-v1'));
    _dir = dir;
    if (!dir.existsSync()) {
      notifyListeners();
      return;
    }
    final allowed = RegExp(r'^[0-9a-f]{64}\.json$');
    await for (final file in dir.list(followLinks: false)) {
      if (_disposed) return;
      if (file is! File || !allowed.hasMatch(p.basename(file.path))) continue;
      try {
        if (await file.length() > 512 * 1024) continue;
        final row =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        final key = row['key'] as String;
        final id = _digest(key);
        if (p.basename(file.path) != '$id.json') continue;
        if (row['book'] is Map<String, dynamic>) {
          final book = Audiobook.fromJson(row['book']);
          if (_key(book) == key) _books.putIfAbsent(key, () => book);
        }
        if (row['cover'] != null) {
          final hash = row['cover'] as String;
          if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hash)) continue;
          final image = _file('$id-$hash.img');
          final stat = await image.stat();
          if (stat.type != FileSystemEntityType.file ||
              stat.size <= 0 ||
              stat.size != row['size']) {
            continue;
          }
          _covers[key] = _Cover(
              image,
              hash,
              row['urlHash'] as String,
              stat.size,
              DateTime.fromMillisecondsSinceEpoch(row['updated'] as int));
        }
      } catch (_) {
        // A damaged sidecar affects only this book.
      }
    }
    if (!_disposed) notifyListeners();
  }

  Audiobook describe(Audiobook fallback) {
    final cached = _books[_key(fallback)];
    if (cached == null) return fallback;
    return _merge(cached, fallback);
  }

  static Audiobook _merge(Audiobook preferred, Audiobook other) => Audiobook(
      id: preferred.id,
      sourceId: preferred.sourceId,
      title: preferred.title.isEmpty ? other.title : preferred.title,
      author: preferred.author.isEmpty ? other.author : preferred.author,
      narrator:
          preferred.narrator.isEmpty ? other.narrator : preferred.narrator,
      description: preferred.description.isEmpty
          ? other.description
          : preferred.description,
      tags: preferred.tags.isEmpty ? other.tags : preferred.tags,
      coverUrl:
          preferred.coverUrl.isEmpty ? other.coverUrl : preferred.coverUrl,
      totalChapters: preferred.totalChapters > 0
          ? preferred.totalChapters
          : other.totalChapters,
      defaultSkipIntroSec: preferred.defaultSkipIntroSec > 0
          ? preferred.defaultSkipIntroSec
          : other.defaultSkipIntroSec,
      defaultSkipOutroSec: preferred.defaultSkipOutroSec > 0
          ? preferred.defaultSkipOutroSec
          : other.defaultSkipOutroSec);

  String? coverPath(Audiobook book) => _covers[_key(book)]?.file.path;

  String? mediaCover(Audiobook book) {
    final path = coverPath(book);
    if (path != null) return Uri.file(path).toString();
    if (p.isAbsolute(book.coverUrl)) return Uri.file(book.coverUrl).toString();
    return null;
  }

  Future<void> remember(Audiobook book, {bool detail = false}) async {
    if (!available || book.sourceId == 'local-audio') return;
    final key = _key(book);
    final old = _books[key];
    final merged = old == null
        ? book
        : detail
            ? _merge(book, old)
            : _merge(old, book);
    // Never persist request URLs, tokens, or headers in the sidecar.
    final fields = merged.toJson()..remove('coverUrl');
    if (utf8.encode(jsonEncode(fields)).length < 480 * 1024) {
      _books[key] = Audiobook.fromJson(fields);
    }
    final pending = _save(key);
    await Future.wait([pending, ensureCover(book, refresh: detail)]);
  }

  Future<void> ensureCover(Audiobook book, {bool refresh = false}) {
    if (!available || offline()) return Future.value();
    final uri = Uri.tryParse(book.coverUrl.trim());
    if (uri == null ||
        !['https', 'http'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      return Future.value();
    }
    final key = _key(book);
    final cover = _covers[key];
    if (cover != null &&
        DateTime.now().difference(cover.updated) < _fresh &&
        (!refresh || cover.urlHash == _digest(uri.toString()))) {
      return Future.value();
    }
    final failed = _failures[key];
    if (failed != null &&
        DateTime.now().difference(failed) < const Duration(minutes: 2)) {
      return Future.value();
    }
    return _inflight.putIfAbsent(
        key,
        () => _fetch(key, uri).whenComplete(() {
              _inflight.remove(key);
            }));
  }

  Future<void> _fetch(String key, Uri uri) async {
    if (_running >= 4) {
      final slot = Completer<void>();
      _slots.add(slot);
      await slot.future;
    } else {
      _running++;
    }
    try {
      if (!available || offline()) return;
      final request = http.Request('GET', uri)..maxRedirects = 3;
      final response =
          await _client.send(request).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > _maxImage) {
        await response.stream.listen(null).cancel();
        throw const FormatException();
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 8))) {
        if (_disposed || bytes.length + chunk.length > _maxImage) {
          throw const FormatException();
        }
        bytes.add(chunk);
      }
      if (bytes.isEmpty ||
          response.contentLength != null &&
              response.contentLength != bytes.length &&
              !response.headers.containsKey('content-encoding')) {
        throw const FormatException();
      }
      final data = bytes.takeBytes();
      final buffer = await ui.ImmutableBuffer.fromUint8List(data);
      try {
        final descriptor = await ui.ImageDescriptor.encoded(buffer);
        try {
          if (descriptor.width * descriptor.height > 16000000) {
            throw const FormatException();
          }
          final codec = await descriptor.instantiateCodec(
              targetWidth: 1, targetHeight: 1);
          try {
            (await codec.getNextFrame()).image.dispose();
          } finally {
            codec.dispose();
          }
        } finally {
          descriptor.dispose();
        }
      } finally {
        buffer.dispose();
      }
      if (!available) return;
      final hash = sha256.convert(data).toString();
      final file = _file('${_digest(key)}-$hash.img');
      final old = _covers[key];
      await _atomic(file, data);
      if (_disposed) return;
      _covers[key] = _Cover(
          file, hash, _digest(uri.toString()), data.length, DateTime.now());
      _failures.remove(key);
      if (await _save(key)) {
        if (old != null && old.file.path != file.path) await _delete(old.file);
      }
      if (!_disposed) notifyListeners();
      if (_covers.length > browseLimit ||
          _covers.values.fold<int>(0, (n, v) => n + v.size) > _maxBrowseBytes) {
        await trim();
      }
    } catch (_) {
      _failures[key] = DateTime.now();
      if (_failures.length > 500) _failures.remove(_failures.keys.first);
    } finally {
      if (_slots.isNotEmpty) {
        _slots.removeFirst().complete();
      } else {
        _running--;
      }
    }
  }

  Future<bool> _save(String key) {
    final task = _writes.then((_) async {
      if (_disposed) return false;
      final cover = _covers[key];
      final book = _books[key];
      final file = _file('${_digest(key)}.json');
      if (book == null && cover == null) {
        await _delete(file);
        return true;
      }
      final data = utf8.encode(jsonEncode({
        'key': key,
        if (book != null) 'book': book.toJson()..remove('coverUrl'),
        if (cover != null) ...{
          'cover': cover.hash,
          'updated': cover.updated.millisecondsSinceEpoch,
          'size': cover.size,
          'urlHash': cover.urlHash
        },
      }));
      await _atomic(file, data);
      return true;
    }).catchError((Object _) => false);
    _writes = task.then((_) {});
    return task;
  }

  static Future<void> _atomic(File file, List<int> bytes) async {
    final temp = File('${file.path}.part');
    try {
      await file.parent.create(recursive: true);
      await temp.writeAsBytes(bytes, flush: true);
      await temp.rename(file.path);
    } finally {
      await _delete(temp);
    }
  }

  static Future<void> _delete(File f) async {
    try {
      if (await f.exists()) await f.delete();
    } on FileSystemException {
      return;
    }
  }

  bool get hasEntries => _covers.isNotEmpty || _books.isNotEmpty;
  int get coverBytes => _covers.values.fold<int>(0, (n, c) => n + c.size);
  Future<void> trim({bool clear = false}) async {
    if (!available) return;
    final keep = protectedBooks();
    final candidates = {..._covers.keys, ..._books.keys}
        .where((key) => !keep.contains(key))
        .toList()
      ..sort((a, b) => (_covers[b]?.updated.millisecondsSinceEpoch ?? 0)
          .compareTo(_covers[a]?.updated.millisecondsSinceEpoch ?? 0));
    var size = 0;
    var changed = false;
    for (final (i, key) in candidates.indexed) {
      size += _covers[key]?.size ?? 0;
      if (!clear && i < browseLimit && size <= _maxBrowseBytes) continue;
      if (_inflight.containsKey(key)) continue;
      final removed = _covers.remove(key);
      _books.remove(key);
      if (await _save(key) && removed != null) await _delete(removed.file);
      changed = true;
    }
    if (changed && !_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class _Cover {
  const _Cover(this.file, this.hash, this.urlHash, this.size, this.updated);
  final File file;
  final String hash, urlHash;
  final int size;
  final DateTime updated;
}
