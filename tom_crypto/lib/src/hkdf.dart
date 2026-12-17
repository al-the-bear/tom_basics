/// HKDF (RFC 5869): a key derivation function over HMAC, in its two steps —
/// extract a pseudorandom key from input keying material and a salt, expand
/// it into as many bytes as asked, bound to an `info` context.
library;

import 'dart:typed_data';

import 'package:pointycastle/api.dart' show Digest, KeyParameter;
import 'package:pointycastle/digests/sha256.dart';
import 'package:pointycastle/digests/sha512.dart';
import 'package:pointycastle/macs/hmac.dart';

/// HKDF over one hash: [sha256] or [sha512].
///
/// ```dart
/// final key = TomHkdf.sha256.derive(
///   sharedSecret,
///   salt: salt,
///   info: utf8.encode('my-protocol v1 key'),
///   length: 32,
/// );
/// ```
final class TomHkdf {
  const TomHkdf._(this.name, this.hashLength, this._digest, this._blockLength);

  /// HKDF-SHA-256: a 32-byte pseudorandom key, at most 8160 bytes of output.
  static const TomHkdf sha256 = TomHkdf._('sha256', 32, _newSha256, 64);

  /// HKDF-SHA-512: a 64-byte pseudorandom key, at most 16320 bytes of output.
  static const TomHkdf sha512 = TomHkdf._('sha512', 64, _newSha512, 128);

  static Digest _newSha256() => SHA256Digest();
  static Digest _newSha512() => SHA512Digest();

  /// The hash's name, `sha256` or `sha512`.
  final String name;

  /// The hash's output length: the pseudorandom key's length.
  final int hashLength;

  final Digest Function() _digest;
  final int _blockLength;

  /// The most bytes [expand] answers: 255 blocks of the hash.
  int get maxLength => 255 * hashLength;

  /// The pseudorandom key of [ikm] under [salt] (RFC 5869 2.2): HMAC(salt,
  /// ikm). An empty or absent salt is [hashLength] zero bytes.
  Uint8List extract(List<int> ikm, {List<int>? salt}) =>
      _hmac(salt == null || salt.isEmpty ? Uint8List(hashLength) : salt, ikm);

  /// [length] bytes expanded from the pseudorandom key [prk] for [info]
  /// (RFC 5869 2.3). Throws [ArgumentError] for a [prk] shorter than
  /// [hashLength], [RangeError] for a [length] outside 0..[maxLength].
  Uint8List expand(
    List<int> prk, {
    List<int> info = const [],
    required int length,
  }) {
    if (prk.length < hashLength) {
      throw ArgumentError.value(
        prk.length,
        'prk',
        'a pseudorandom key has at least $hashLength bytes',
      );
    }
    if (length < 0 || length > maxLength) {
      throw RangeError.range(length, 0, maxLength, 'length');
    }
    final out = Uint8List(length);
    var previous = Uint8List(0);
    for (var i = 1, at = 0; at < length; i++) {
      previous = _hmac(prk, [...previous, ...info, i]);
      final take = length - at < hashLength ? length - at : hashLength;
      out.setRange(at, at + take, previous);
      at += take;
    }
    return out;
  }

  /// [extract] then [expand]: [length] bytes from [ikm], [salt] and [info].
  Uint8List derive(
    List<int> ikm, {
    List<int>? salt,
    List<int> info = const [],
    required int length,
  }) => expand(
    extract(ikm, salt: salt),
    info: info,
    length: length,
  );

  Uint8List _hmac(List<int> key, List<int> data) {
    final mac = HMac(_digest(), _blockLength)
      ..init(KeyParameter(Uint8List.fromList(key)));
    return mac.process(Uint8List.fromList(data));
  }
}
