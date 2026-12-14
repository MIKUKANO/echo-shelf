import 'dart:convert';
import 'dart:typed_data';

import 'package:echo_shelf/core/crypto/qmc2.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses a known legacy (EncV1) ekey', () {
    // Public test vector from the QMC2 reference implementation.
    // Stored as bytes so the vector does not read like credential material.
    final ekey = base64.encode(const [
      0x54,
      0x68,
      0x69,
      0x73,
      0x20,
      0x69,
      0x73,
      0x20,
      0x47,
      0x15,
      0x61,
      0x21,
      0xE1,
      0xC8,
      0xD9,
      0xD5,
      0x58,
      0xBB,
      0xAC,
      0x9E,
      0x7A,
      0x5D,
      0xEA,
      0x0F,
      0x96,
      0xA1,
      0x8C,
      0xD6,
      0xCC,
      0x41,
      0x18,
      0xF8,
      0x3B,
      0x9A,
      0xDF,
      0x3D,
      0xBA,
      0x62,
      0x9C,
      0x94,
      0x50,
      0x6B,
      0xF6,
      0x2A,
      0x9F,
      0x98,
      0x57,
      0x52,
    ]);

    final key = Qmc2Key.fromEkey(ekey);
    expect(utf8.decode(key.bytes), 'This is a test key for test purpose :D');
  });

  test('encodeEkey/fromEkey round-trips RC4-sized and Map-sized keys', () {
    final rc4Key = List<int>.generate(512, (i) => (i * 37 + 11) & 0xFF);
    final parsedRc4 = Qmc2Key.fromEkey(Qmc2Key.encodeEkey(rc4Key));
    expect(parsedRc4.bytes, rc4Key);

    final mapKey = List<int>.generate(40, (i) => (i * 17 + 3) & 0xFF);
    final parsedMap = Qmc2Key.fromEkey(Qmc2Key.encodeEkey(mapKey));
    expect(parsedMap.bytes, mapKey);
  });

  test('segmented RC4 branch matches the reference vectors', () {
    final keyBytes = List<int>.generate(255, (i) => i);
    final key = Qmc2Key.fromEkey(Qmc2Key.encodeEkey(keyBytes));
    final cipher = Qmc2Cipher.rc4(key);

    expect(
      _transform(cipher, 0, 16),
      [
        0x00,
        0x32,
        0x10,
        0x08,
        0x05,
        0x03,
        0x02,
        0x01,
        0x01,
        0x01,
        0,
        0,
        0,
        0,
        0,
        0
      ],
    );
    expect(
      _transform(cipher, 0x80 - 8, 16),
      [0, 0, 0, 0, 0, 0, 0, 0, 0x8D, 0x61, 0x7A, 0xC1, 0xA6, 0x65, 0xE9, 0xD6],
    );
    expect(
      _transform(cipher, 0x1400 - 8, 16),
      [
        0x76,
        0xC1,
        0xB0,
        0x53,
        0x0A,
        0x62,
        0x69,
        0xEA,
        0x97,
        0x38,
        0xC6,
        0x01,
        0xE2,
        0xAD,
        0x7F,
        0x04
      ],
    );
    expect(
      _transform(cipher, 0x1400, 16),
      [
        0x97,
        0x38,
        0xC6,
        0x01,
        0xE2,
        0xAD,
        0x7F,
        0x04,
        0xB5,
        0xA5,
        0xAB,
        0x15,
        0x52,
        0x98,
        0xC3,
        0xD2
      ],
    );
  });

  test('Map-XOR branch matches the reference vectors', () {
    final keyBytes = List<int>.generate(16, (i) => 0x41 + i);
    final cipher = Qmc2Cipher.mapXor(
      Qmc2Key.fromEkey(Qmc2Key.encodeEkey(keyBytes)),
    );

    expect(
      _transform(cipher, 0, 16),
      [
        0x3F,
        0x8A,
        0xC1,
        0x49,
        0x3F,
        0x49,
        0xC1,
        0x8A,
        0x3F,
        0x8A,
        0xC1,
        0x49,
        0x3F,
        0x49,
        0xC1,
        0x8A
      ],
    );
    expect(
      _transform(cipher, 0x7FFF - 8, 16),
      [
        0x8A,
        0x3F,
        0x8A,
        0xC1,
        0x49,
        0x3F,
        0x49,
        0xC1,
        0x8A,
        0x8A,
        0xC1,
        0x49,
        0x3F,
        0x49,
        0xC1,
        0x8A
      ],
    );
  });

  test('detects standard audio containers', () {
    expect(detectAudioExtension([0x4F, 0x67, 0x67, 0x53, 0, 0, 0, 0]), '.ogg');
    expect(detectAudioExtension([0x66, 0x4C, 0x61, 0x43, 0, 0, 0, 0]), '.flac');
    expect(
        detectAudioExtension([0, 0, 0, 0x1C, 0x66, 0x74, 0x79, 0x70]), '.m4a');
    expect(detectAudioExtension([0x49, 0x44, 0x33, 4, 0, 0, 0, 0]), '.mp3');
    expect(detectAudioExtension([0xFF, 0xFB, 0x90, 0, 0, 0, 0, 0]), '.mp3');
    expect(detectAudioExtension([0xff, 0xf1, 0x50]), '.aac');
    expect(detectAudioExtension('RIFF....WAVE'.codeUnits), '.wav');
    expect(detectAudioExtension([1, 2, 3, 4, 5, 6, 7, 8]), '');
  });
}

List<int> _transform(Qmc2Cipher cipher, int offset, int length) {
  final data = Uint8List(length);
  cipher.transformAt(offset, data);
  return data;
}
