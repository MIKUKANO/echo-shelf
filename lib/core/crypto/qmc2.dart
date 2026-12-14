import 'dart:convert';
import 'dart:typed_data';

/// Thrown when an `ekey` or a QMC2-encrypted payload cannot be handled.
class Qmc2Exception implements Exception {
  const Qmc2Exception(this.message);

  final String message;

  @override
  String toString() => message;
}

/// QMC2 key material derived from a QQ Music / TME style `ekey`.
///
/// The implementation follows the public QMC2 key derivation:
/// Base64 -> optional `QQMusic EncV2,Key:` unwrap -> TC-TEA (PCBC) body
/// decrypt -> 8-byte header + decrypted body.
class Qmc2Key {
  Qmc2Key._(this.bytes);

  final Uint8List bytes;

  /// Parses an `ekey` returned by TME-backed APIs such as 懒人听书.
  static Qmc2Key fromEkey(String ekey) {
    final normalized = _normalizeEkey(ekey);
    Uint8List raw;
    try {
      raw = base64.decode(normalized);
    } on FormatException {
      throw const Qmc2Exception('ekey 不是合法的 Base64 编码');
    }
    if (raw.length < 8) {
      throw const Qmc2Exception('ekey 解码后长度不足 8 字节');
    }

    var payload = raw;
    const encV2Prefix = 'QQMusic EncV2,Key:';
    if (_startsWithAscii(raw, encV2Prefix)) {
      final blob = Uint8List.fromList(raw.sublist(encV2Prefix.length));
      final stage1 = _teaPcbcDecrypt(blob, _ascii('386ZJY!@#*\$%^&)('));
      if (stage1 == null) {
        throw const Qmc2Exception('ekey(EncV2) 第一层解密失败');
      }
      final stage2 = _teaPcbcDecrypt(stage1, _ascii('**#!(#\$%&^a1cZ,T'));
      if (stage2 == null) {
        throw const Qmc2Exception('ekey(EncV2) 第二层解密失败');
      }
      try {
        payload = base64.decode(
          _normalizeEkey(utf8.decode(stage2, allowMalformed: true)),
        );
      } on FormatException {
        throw const Qmc2Exception('ekey(EncV2) 内层 Base64 解码失败');
      }
      if (payload.length < 8) {
        throw const Qmc2Exception('ekey(EncV2) 内层长度不足 8 字节');
      }
    }

    if (payload.length == 8) {
      return Qmc2Key._(Uint8List.fromList(payload));
    }

    final header = Uint8List.fromList(payload.sublist(0, 8));
    final body = Uint8List.fromList(payload.sublist(8));
    final teaKey = _deriveTeaKey(header);
    final decryptedBody = _teaPcbcDecrypt(body, teaKey);
    if (decryptedBody != null) {
      final out = Uint8List(8 + decryptedBody.length);
      out.setRange(0, 8, header);
      out.setRange(8, out.length, decryptedBody);
      return Qmc2Key._(out);
    }

    // Some endpoints hand back raw key material instead of an EncV1 blob. The
    // TC-TEA tail check above makes this fallback safe.
    if (payload.length > 8) {
      return Qmc2Key._(Uint8List.fromList(payload));
    }
    throw const Qmc2Exception('ekey 主体解密失败且长度不足以作为原始密钥');
  }

  /// Builds an EncV1 `ekey` from raw QMC2 key bytes (tests / tooling / sharing).
  static String encodeEkey(List<int> rawKey) {
    final key = Uint8List.fromList(rawKey);
    if (key.length <= 8) {
      return base64.encode(key);
    }
    final header = Uint8List.fromList(key.sublist(0, 8));
    final body = Uint8List.fromList(key.sublist(8));
    final teaKey = _deriveTeaKey(header);
    final encrypted = _teaPcbcEncrypt(body, teaKey);
    final out = Uint8List(8 + encrypted.length);
    out.setRange(0, 8, header);
    out.setRange(8, out.length, encrypted);
    return base64.encode(out);
  }
}

/// Streaming QMC2 decoder. The same XOR stream is used for encryption.
abstract class Qmc2Cipher {
  void transformAt(int offset, Uint8List data);

  static Qmc2Cipher fromKey(Qmc2Key key) {
    if (key.bytes.isEmpty) {
      throw const Qmc2Exception('QMC2 密钥为空');
    }
    if (key.bytes.length > 300) {
      return rc4(key);
    }
    return mapXor(key);
  }

  /// Forces the segmented-RC4 branch (useful for reference vectors/tooling).
  static Qmc2Cipher rc4(Qmc2Key key) {
    if (key.bytes.isEmpty) {
      throw const Qmc2Exception('QMC2 密钥为空');
    }
    return _Qmc2Rc4Cipher(key.bytes);
  }

  /// Forces the Map-XOR branch (useful for reference vectors/tooling).
  static Qmc2Cipher mapXor(Qmc2Key key) {
    if (key.bytes.isEmpty) {
      throw const Qmc2Exception('QMC2 密钥为空');
    }
    return _Qmc2MapCipher(key.bytes);
  }
}

/// Detects the standard container produced by a QMC2 stream.
///
/// Returns a dotted extension such as `.ogg`, `.flac`, `.m4a` or `.mp3`, or an
/// empty string when the header is not recognised.
String detectAudioExtension(List<int> head) {
  if (head.length >= 4) {
    if (head[0] == 0x4F &&
        head[1] == 0x67 &&
        head[2] == 0x67 &&
        head[3] == 0x53) {
      return '.ogg';
    }
    if (head[0] == 0x66 &&
        head[1] == 0x4C &&
        head[2] == 0x61 &&
        head[3] == 0x43) {
      return '.flac';
    }
  }
  if (head.length >= 8 &&
      head[4] == 0x66 &&
      head[5] == 0x74 &&
      head[6] == 0x79 &&
      head[7] == 0x70) {
    return '.m4a';
  }
  if (head.length >= 3 &&
      head[0] == 0x49 &&
      head[1] == 0x44 &&
      head[2] == 0x33) {
    return '.mp3';
  }
  if (head.length >= 12 &&
      String.fromCharCodes(head.take(4)) == 'RIFF' &&
      String.fromCharCodes(head.skip(8).take(4)) == 'WAVE') {
    return '.wav';
  }
  if (head.length >= 3 &&
      head[0] == 0xff &&
      (head[1] & 0xf6) == 0xf0 &&
      ((head[2] >> 2) & 15) < 13) {
    return '.aac';
  }
  if (head.length >= 3 &&
      head[0] == 0xFF &&
      (head[1] & 0xE0) == 0xE0 &&
      (head[1] & 6) != 0 &&
      (head[1] & 24) != 8 &&
      (head[2] & 12) != 12 &&
      (head[2] >> 4) != 15) {
    return '.mp3';
  }
  return '';
}

// ---------------------------------------------------------------------------
// TC-TEA (PCBC variant used by QMC2 ekey material)
// ---------------------------------------------------------------------------

const int _teaDelta = 0x9E3779B9;
const int _u32Mask = 0xFFFFFFFF;

/// `SimpleMakeKey(106, 8)` from the Tencent client. Hard-coded so every
/// platform derives exactly the same bytes regardless of libm differences.
const List<int> _simpleKey106 = [
  0x69,
  0x56,
  0x46,
  0x38,
  0x2B,
  0x20,
  0x15,
  0x0B,
];

Uint8List _deriveTeaKey(Uint8List header) {
  final teaKey = Uint8List(16);
  for (var i = 0; i < 16; i += 2) {
    teaKey[i] = _simpleKey106[i ~/ 2];
    teaKey[i + 1] = header[i ~/ 2];
  }
  return teaKey;
}

Uint8List? _teaPcbcDecrypt(Uint8List input, Uint8List key) {
  if (input.length < 16 || input.length % 8 != 0 || key.length < 16) {
    return null;
  }
  final decrypted = Uint8List(input.length);
  var previousDecrypted = Uint8List(8);

  for (var offset = 0; offset < input.length; offset += 8) {
    final mixed = Uint8List(8);
    for (var i = 0; i < 8; i++) {
      mixed[i] = input[offset + i] ^ previousDecrypted[i];
    }
    final block = _teaDecryptBlock(mixed, key);
    decrypted.setRange(offset, offset + 8, block);
    previousDecrypted = block;
  }

  // Final pass: XOR each decrypted block with the previous cipher block.
  for (var i = 8; i < input.length; i++) {
    decrypted[i] ^= input[i - 8];
  }

  final padLength = decrypted[0] & 0x07;
  final end = decrypted.length - 7;
  final start = 1 + padLength + 2;
  if (start > end) return null;
  for (var i = end; i < decrypted.length; i++) {
    if (decrypted[i] != 0) return null;
  }
  return Uint8List.fromList(decrypted.sublist(start, end));
}

Uint8List _teaPcbcEncrypt(Uint8List body, Uint8List key) {
  const overhead = 1 + 2 + 7;
  final rawLength = overhead + body.length;
  final padLength = (8 - (rawLength % 8)) % 8;
  final total = rawLength + padLength;

  final plain = Uint8List(total);
  plain[0] = padLength & 0x07;
  final bodyStart = 1 + padLength + 2;
  plain.setRange(bodyStart, bodyStart + body.length, body);

  final encrypted = Uint8List(total);
  var previousMixed = Uint8List(8);
  var previousCipher = Uint8List(8);
  for (var offset = 0; offset < total; offset += 8) {
    final mixed = Uint8List(8);
    for (var i = 0; i < 8; i++) {
      mixed[i] = plain[offset + i] ^ previousCipher[i];
    }
    final block = _teaEncryptBlock(mixed, key);
    for (var i = 0; i < 8; i++) {
      encrypted[offset + i] = block[i] ^ previousMixed[i];
    }
    previousMixed = mixed;
    previousCipher = Uint8List.fromList(encrypted.sublist(offset, offset + 8));
  }
  return encrypted;
}

Uint8List _teaDecryptBlock(Uint8List block, Uint8List key) {
  final inData = ByteData.sublistView(block);
  final keyData = ByteData.sublistView(key);
  var y = inData.getUint32(0, Endian.big);
  var z = inData.getUint32(4, Endian.big);
  final k0 = keyData.getUint32(0, Endian.big);
  final k1 = keyData.getUint32(4, Endian.big);
  final k2 = keyData.getUint32(8, Endian.big);
  final k3 = keyData.getUint32(12, Endian.big);
  var sum = (_teaDelta * 16) & _u32Mask;

  for (var i = 0; i < 16; i++) {
    z = (z - _teaRound(y, sum, k2, k3)) & _u32Mask;
    y = (y - _teaRound(z, sum, k0, k1)) & _u32Mask;
    sum = (sum - _teaDelta) & _u32Mask;
  }

  final out = Uint8List(8);
  final outData = ByteData.sublistView(out);
  outData.setUint32(0, y, Endian.big);
  outData.setUint32(4, z, Endian.big);
  return out;
}

Uint8List _teaEncryptBlock(Uint8List block, Uint8List key) {
  final inData = ByteData.sublistView(block);
  final keyData = ByteData.sublistView(key);
  var y = inData.getUint32(0, Endian.big);
  var z = inData.getUint32(4, Endian.big);
  final k0 = keyData.getUint32(0, Endian.big);
  final k1 = keyData.getUint32(4, Endian.big);
  final k2 = keyData.getUint32(8, Endian.big);
  final k3 = keyData.getUint32(12, Endian.big);
  var sum = 0;

  for (var i = 0; i < 16; i++) {
    sum = (sum + _teaDelta) & _u32Mask;
    y = (y + _teaRound(z, sum, k0, k1)) & _u32Mask;
    z = (z + _teaRound(y, sum, k2, k3)) & _u32Mask;
  }

  final out = Uint8List(8);
  final outData = ByteData.sublistView(out);
  outData.setUint32(0, y, Endian.big);
  outData.setUint32(4, z, Endian.big);
  return out;
}

int _teaRound(int value, int sum, int key1, int key2) {
  final left = (((value << 4) & _u32Mask) + key1) & _u32Mask;
  final middle = (value + sum) & _u32Mask;
  final right = ((value >> 5) + key2) & _u32Mask;
  return (left ^ middle ^ right) & _u32Mask;
}

// ---------------------------------------------------------------------------
// Stream ciphers
// ---------------------------------------------------------------------------

class _Qmc2MapCipher implements Qmc2Cipher {
  _Qmc2MapCipher(this._key);

  final Uint8List _key;

  @override
  void transformAt(int offset, Uint8List data) {
    final keyLength = _key.length;
    for (var i = 0; i < data.length; i++) {
      var position = offset + i;
      if (position > 0x7FFF) {
        position %= 0x7FFF;
      }
      final index = (position * position + 71214) % keyLength;
      final value = _key[index];
      final rotation = (index + 4) & 0x07;
      final mask = ((value << rotation) | (value >> rotation)) & 0xFF;
      data[i] ^= mask;
    }
  }
}

class _Qmc2Rc4Cipher implements Qmc2Cipher {
  _Qmc2Rc4Cipher(this._key)
      : _length = _key.length,
        _hash = _hashBase(_key) {
    final box = Uint8List(_length);
    for (var i = 0; i < _length; i++) {
      box[i] = i & 0xFF;
    }
    var j = 0;
    for (var i = 0; i < _length; i++) {
      j = (j + box[i] + _key[i]) % _length;
      final tmp = box[i];
      box[i] = box[j];
      box[j] = tmp;
    }
    _initialBox = box;
  }

  static const int _firstSegmentSize = 0x80;
  static const int _otherSegmentSize = 0x1400;

  final Uint8List _key;
  final int _length;
  final int _hash;
  late final Uint8List _initialBox;

  @override
  void transformAt(int offset, Uint8List data) {
    var position = offset;
    var cursor = 0;
    var remaining = data.length;

    if (position < _firstSegmentSize) {
      final count = _min(remaining, _firstSegmentSize - position);
      for (var i = 0; i < count; i++) {
        final key1 = _key[position % _length];
        final key2 = _segmentKeyMod(position, key1, _length);
        data[cursor + i] ^= _key[key2];
        position++;
      }
      cursor += count;
      remaining -= count;
    }

    final alignment = position % _otherSegmentSize;
    if (alignment != 0 && remaining > 0) {
      final count = _min(remaining, _otherSegmentSize - alignment);
      _xorOtherSegment(position, data, cursor, count);
      cursor += count;
      remaining -= count;
      position += count;
    }

    while (remaining > 0) {
      final count = _min(remaining, _otherSegmentSize);
      _xorOtherSegment(position, data, cursor, count);
      cursor += count;
      remaining -= count;
      position += count;
    }
  }

  void _xorOtherSegment(int offset, Uint8List data, int start, int count) {
    final segmentId = offset ~/ _otherSegmentSize;
    final seed = _key[segmentId & 0x1FF];
    var discard = _segmentKeyMod(segmentId, seed, 0x200);
    discard += offset % _otherSegmentSize;

    final box = Uint8List.fromList(_initialBox);
    final state = _Rc4State();
    for (var i = 0; i < discard; i++) {
      _nextByte(box, state);
    }
    for (var i = 0; i < count; i++) {
      data[start + i] ^= _nextByte(box, state);
    }
  }

  int _nextByte(Uint8List box, _Rc4State state) {
    state.j = (state.j + 1) % _length;
    state.k = (box[state.j] + state.k) % _length;
    final tmp = box[state.j];
    box[state.j] = box[state.k];
    box[state.k] = tmp;
    final index = (box[state.j] + box[state.k]) % _length;
    return box[index];
  }

  /// Mimics Rust's `f64 as u64`, then applies the final `% modulus`.
  int _segmentKeyMod(int segmentId, int seed, int modulus) {
    if (modulus <= 0) return 0;
    final divisor = (segmentId + 1) * seed;
    if (divisor == 0) {
      if (_hash == 0) return 0;
      return _u64MaxMod(modulus);
    }
    final value = _hash / divisor * 100.0;
    if (value.isNaN || value < 0) return 0;
    if (value.isInfinite || value >= 18446744073709551616.0) {
      return _u64MaxMod(modulus);
    }
    return value.toInt() % modulus;
  }

  static int _u64MaxMod(int modulus) {
    var remainder = 1 % modulus;
    for (var i = 0; i < 64; i++) {
      remainder = (remainder * 2) % modulus;
    }
    return (remainder - 1 + modulus) % modulus;
  }

  static int _hashBase(Uint8List key) {
    var hash = 1;
    for (final value in key) {
      if (value == 0) continue;
      final next = (hash * value) & _u32Mask;
      if (next == 0 || next <= hash) {
        break;
      }
      hash = next;
    }
    return hash;
  }
}

class _Rc4State {
  int j = 0;
  int k = 0;
}

int _min(int a, int b) => a < b ? a : b;

// ---------------------------------------------------------------------------
// Helpers
// ---------------------------------------------------------------------------

String _normalizeEkey(String raw) {
  var value = raw.replaceAll('\u0000', '').trim();
  value = value.replaceAll('-', '+').replaceAll('_', '/');
  value = value.replaceAll(RegExp(r'\s+'), '');
  final padding = value.length % 4;
  if (padding == 1) {
    throw const Qmc2Exception('ekey 长度不合法');
  }
  if (padding > 0) {
    value = value.padRight(value.length + (4 - padding), '=');
  }
  return value;
}

Uint8List _ascii(String value) => Uint8List.fromList(utf8.encode(value));

bool _startsWithAscii(Uint8List data, String prefix) {
  if (data.length < prefix.length) return false;
  for (var i = 0; i < prefix.length; i++) {
    if (data[i] != prefix.codeUnitAt(i)) return false;
  }
  return true;
}
