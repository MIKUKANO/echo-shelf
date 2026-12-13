import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:echo_shelf/core/crypto/qmc2.dart';
import 'package:echo_shelf/core/crypto/qmc2_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory tempRoot;
  late Uint8List plainBytes;
  late String ekey;
  late Uint8List encryptedBytes;

  setUp(() async {
    tempRoot = await Directory.systemTemp.createTemp('echo_shelf_media_');
    plainBytes = Uint8List.fromList([
      0x4F,
      0x67,
      0x67,
      0x53,
      0x00,
      0x02,
      0x00,
      0x00,
      ...List<int>.generate(1016, (i) => (i * 19 + 1) & 0xFF),
    ]);
    ekey = Qmc2Key.encodeEkey(
      List<int>.generate(512, (i) => (i * 23 + 5) & 0xFF),
    );
    encryptedBytes = Uint8List.fromList(plainBytes);
    Qmc2Cipher.fromKey(Qmc2Key.fromEkey(ekey)).transformAt(0, encryptedBytes);
  });

  tearDown(() async {
    if (await tempRoot.exists()) {
      await tempRoot.delete(recursive: true);
    }
  });

  test('strips the musicex footer and keeps only the audio bytes', () async {
    final footer = _musicexFooter();
    final body = Uint8List.fromList([...encryptedBytes, ...footer]);
    final client =
        MockClient((request) async => http.Response.bytes(body, 200));

    final media = await Qmc2MediaDownloader(client: client).downloadAndDecrypt(
      uri: Uri.parse('https://cdn.example.com/song.mgg'),
      headers: const {},
      ekey: ekey,
      outputDir: tempRoot,
      fileStem: 'song',
    );

    expect(media.extension, '.ogg');
    expect(await media.file.readAsBytes(), plainBytes);
  });

  test('strips a QTag footer and keeps only the audio bytes', () async {
    final meta = utf8.encode('ZmFrZS1la2V5=,1234567,2');
    final metaSize = ByteData(4)..setUint32(0, meta.length, Endian.big);
    final body = Uint8List.fromList([
      ...encryptedBytes,
      ...meta,
      ...metaSize.buffer.asUint8List(),
      ...ascii.encode('QTag'),
    ]);
    final client =
        MockClient((request) async => http.Response.bytes(body, 200));

    final media = await Qmc2MediaDownloader(client: client).downloadAndDecrypt(
      uri: Uri.parse('https://cdn.example.com/song.mgg'),
      headers: const {},
      ekey: ekey,
      outputDir: tempRoot,
      fileStem: 'qtag',
    );

    expect(media.extension, '.ogg');
    expect(await media.file.readAsBytes(), plainBytes);
  });

  test('keeps every byte when the stream has no footer', () async {
    final client = MockClient(
      (request) async => http.Response.bytes(encryptedBytes, 200),
    );

    final media = await Qmc2MediaDownloader(client: client).downloadAndDecrypt(
      uri: Uri.parse('https://cdn.example.com/plain.mgg'),
      headers: const {},
      ekey: ekey,
      outputDir: tempRoot,
      fileStem: 'plain',
    );

    expect(media.extension, '.ogg');
    expect(await media.file.readAsBytes(), plainBytes);
  });
}

Uint8List _musicexFooter() {
  final footer = Uint8List(192);
  final data = ByteData.sublistView(footer);
  data.setUint32(176, 192, Endian.little);
  data.setUint32(180, 1, Endian.little);
  footer.setRange(
      184, 192, const [0x6D, 0x75, 0x73, 0x69, 0x63, 0x65, 0x78, 0x00]);
  return footer;
}
