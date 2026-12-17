/// The byte encodings the protocols share: length-prefixed fields, RFC 4648
/// base32, hashes and HMAC.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as crypto;

/// `lp(bytes)`: the length as 4 bytes big-endian, then [bytes].
Uint8List tomLp(List<int> bytes) {
  final out = Uint8List(4 + bytes.length);
  ByteData.sublistView(out).setUint32(0, bytes.length);
  out.setRange(4, out.length, bytes);
  return out;
}

/// `lps(text)`: [tomLp] of the text's UTF-8.
Uint8List tomLps(String text) => tomLp(utf8.encode(text));

/// A list of texts: the item count as 4 bytes big-endian, then [tomLps] of
/// each item.
Uint8List tomLpList(List<String> items) {
  final out = BytesBuilder()
    ..add((ByteData(4)..setUint32(0, items.length)).buffer.asUint8List());
  for (final item in items) {
    out.add(tomLps(item));
  }
  return out.toBytes();
}

/// RFC 4648 base32 of [bytes] without padding, upper case (or [lower]).
String tomBase32(List<int> bytes, {bool lower = false}) {
  final alphabet = lower
      ? 'abcdefghijklmnopqrstuvwxyz234567'
      : 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';
  final out = StringBuffer();
  var buffer = 0;
  var bits = 0;
  for (final b in bytes) {
    buffer = ((buffer << 8) | b) & 0xffff;
    bits += 8;
    while (bits >= 5) {
      out.write(alphabet[(buffer >> (bits - 5)) & 31]);
      bits -= 5;
    }
  }
  if (bits > 0) out.write(alphabet[(buffer << (5 - bits)) & 31]);
  return out.toString();
}

/// SHA-256 of [data].
Uint8List tomSha256(List<int> data) =>
    Uint8List.fromList(crypto.sha256.convert(data).bytes);

/// HMAC-SHA-256 of [data] under [key].
Uint8List tomHmacSha256(List<int> key, List<int> data) =>
    Uint8List.fromList(crypto.Hmac(crypto.sha256, key).convert(data).bytes);

/// The SHA-256 fingerprint of [publicKey]: 64 lower-case hex digits.
String tomKeyFingerprint(List<int> publicKey) =>
    crypto.sha256.convert(publicKey).toString();

/// [bytes] as an unsigned big-endian integer.
BigInt tomBigEndian(List<int> bytes) {
  var v = BigInt.zero;
  for (final b in bytes) {
    v = (v << 8) | BigInt.from(b);
  }
  return v;
}

/// [value] as [length] bytes big-endian.
Uint8List tomFixedBigEndian(BigInt value, int length) {
  final out = Uint8List(length);
  var v = value;
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xff)).toInt();
    v >>= 8;
  }
  return out;
}

/// [text] (hex digits, two per byte) as bytes.
Uint8List tomHex(String text) => Uint8List.fromList([
  for (var i = 0; i < text.length; i += 2)
    int.parse(text.substring(i, i + 2), radix: 16),
]);
