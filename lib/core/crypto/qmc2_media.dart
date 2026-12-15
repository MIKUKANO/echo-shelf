import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import 'qmc2.dart';

/// Result of downloading and decrypting one QMC2-protected audio stream.
class DecryptedMedia {
  const DecryptedMedia({required this.file, required this.extension});

  final File file;
  final String extension;
}

/// Downloads a QMC2-encrypted stream and writes the decrypted standard audio
/// container (`.mp3`, `.ogg`, `.flac` or `.m4a`) to [outputDir].
///
/// The implementation is offset-based, so it can process the response chunk by
/// chunk without buffering the whole file in memory. A `musicex` footer, when
/// present, is stripped from the output.
class Qmc2MediaDownloader {
  const Qmc2MediaDownloader({required http.Client client}) : _client = client;

  final http.Client _client;

  Future<DecryptedMedia> downloadAndDecrypt({
    required Uri uri,
    required Map<String, String> headers,
    required String ekey,
    required Directory outputDir,
    required String fileStem,
    void Function(int received, int total)? onProgress,
    Future<void>? abortTrigger,
  }) async {
    await outputDir.create(recursive: true);
    final cipher = Qmc2Cipher.fromKey(Qmc2Key.fromEkey(ekey));
    final partFile = File(p.join(outputDir.path, '$fileStem.part'));
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final request =
        http.AbortableRequest('GET', uri, abortTrigger: abortTrigger);
    request.headers.addAll(headers);
    final response =
        await _client.send(request).timeout(const Duration(seconds: 25));
    if (response.statusCode != HttpStatus.ok) {
      await response.stream.listen(null).cancel();
      throw Qmc2Exception('下载加密音频失败 (HTTP ${response.statusCode})');
    }

    final totalBytes = response.contentLength ?? 0;
    final sink = await partFile.open(mode: FileMode.write);
    final sniff = <int>[];
    final rawTail = <int>[];
    var extension = '';
    var written = 0;

    try {
      await for (final chunk
          in response.stream.timeout(const Duration(seconds: 30))) {
        if (chunk.isEmpty) continue;
        final decrypted = Uint8List.fromList(chunk);
        cipher.transformAt(written, decrypted);

        if (extension.isEmpty) {
          sniff.addAll(decrypted.take(16 - sniff.length));
          if (sniff.length >= 16) {
            extension = detectAudioExtension(sniff);
            if (extension.isEmpty) {
              throw const Qmc2Exception(
                '解密后未识别到标准音频头：ekey 无效或该流不是受支持的 QMC2 加密音频',
              );
            }
          }
        }

        await sink.writeFrom(decrypted);
        written += decrypted.length;
        onProgress?.call(written, totalBytes);

        // Keep the raw (still encrypted) tail so a plaintext `musicex` footer
        // can be detected and removed after the response completes.
        rawTail.addAll(chunk);
        if (rawTail.length > 2048) {
          rawTail.removeRange(0, rawTail.length - 2048);
        }
      }

      await sink.flush();
      await sink.close();

      if (totalBytes > 0 && written != totalBytes) {
        throw const Qmc2Exception('下载内容不完整');
      }
      if (extension.isEmpty) {
        throw const Qmc2Exception('加密音频为空或长度不足以识别格式');
      }

      final audioLength = _audioLength(
        Uint8List.fromList(rawTail),
        written,
      );
      if (audioLength < written) {
        final file = await partFile.open(mode: FileMode.append);
        await file.truncate(audioLength);
        await file.close();
      }

      final target = File(p.join(outputDir.path, '$fileStem$extension'));
      if (await target.exists()) {
        await target.delete();
      }
      await partFile.rename(target.path);
      return DecryptedMedia(file: target, extension: extension);
    } catch (_) {
      try {
        await sink.close();
      } catch (_) {
        // Ignore double-close errors.
      }
      if (await partFile.exists()) {
        await partFile.delete();
      }
      rethrow;
    }
  }

  static bool _endsWithAscii(Uint8List data, String suffix) {
    if (data.length < suffix.length) return false;
    final offset = data.length - suffix.length;
    for (var i = 0; i < suffix.length; i++) {
      if (data[offset + i] != suffix.codeUnitAt(i)) return false;
    }
    return true;
  }

  static bool _endsWithBytes(Uint8List data, List<int> suffix) {
    if (data.length < suffix.length) return false;
    final offset = data.length - suffix.length;
    for (var i = 0; i < suffix.length; i++) {
      if (data[offset + i] != suffix[i]) return false;
    }
    return true;
  }

  /// ASCII `musicex` followed by a NUL byte.
  static const List<int> _musicexMagic = [
    0x6D,
    0x75,
    0x73,
    0x69,
    0x63,
    0x65,
    0x78,
    0x00,
  ];

  /// Strips the plaintext footer that TME appends after the encrypted audio.
  ///
  /// Two layouts are recognised:
  /// * `[audio][176B meta][u32le footer_size][u32le version=1]["musicex\0"]`
  /// * `[audio][ekey,song_id,ver][u32be meta_size]["QTag"]`
  ///
  /// The legacy V1 footer (last 4 bytes = key length) is intentionally not
  /// guessed here: without a magic marker a plain audio tail could be
  /// mistaken for a footer and truncated.
  static int _audioLength(Uint8List tail, int written) {
    if (tail.length >= 16 && _endsWithBytes(tail, _musicexMagic)) {
      final footerSize = ByteData.sublistView(
        tail,
        tail.length - 16,
        tail.length - 12,
      ).getUint32(0, Endian.little);
      if (footerSize >= 192 && footerSize < written) {
        return written - footerSize;
      }
    }
    if (tail.length >= 12 && _endsWithAscii(tail, 'QTag')) {
      final metaSize = ByteData.sublistView(
        tail,
        tail.length - 8,
        tail.length - 4,
      ).getUint32(0, Endian.big);
      final trailer = metaSize + 8;
      if (metaSize > 0 && trailer < written) {
        return written - trailer;
      }
    }
    return written;
  }
}
