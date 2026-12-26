/// ECDSA signature verification over NIST P-256 and P-384.
library;

import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;
import 'package:pointycastle/ecc/ecc_fp.dart' as fp;

import 'der.dart';

/// The curves [TomEcdsa] verifies over.
enum TomEcCurve {
  /// NIST P-256 (secp256r1, prime256v1).
  p256('secp256r1', '1.2.840.10045.3.1.7', 32),

  /// NIST P-384 (secp384r1).
  p384('secp384r1', '1.3.132.0.34', 48);

  const TomEcCurve(this.domainName, this.oid, this.fieldBytes);

  /// pointycastle's name of the curve.
  final String domainName;

  /// The curve's object identifier (SEC 2), as an `EcpkParameters` names it.
  final String oid;

  /// The size of a field element (a coordinate, an `r` or `s`) in bytes.
  final int fieldBytes;

  /// The curve's domain parameters.
  pc.ECDomainParameters get domain => pc.ECDomainParameters(domainName);

  /// The curve named by [oid], or null for any other.
  static TomEcCurve? byOid(String oid) {
    for (final curve in values) {
      if (curve.oid == oid) return curve;
    }
    return null;
  }
}

/// The digests [TomEcdsa] hashes a message with.
enum TomEcdsaHash {
  /// SHA-256.
  sha256,

  /// SHA-384.
  sha384,

  /// SHA-512.
  sha512;

  pc.Digest _digest() => switch (this) {
    sha256 => pc.SHA256Digest(),
    sha384 => pc.SHA384Digest(),
    sha512 => pc.SHA512Digest(),
  };
}

/// An EC public key on a [TomEcCurve]: a point checked to lie on the curve.
final class TomEcPublicKey {
  TomEcPublicKey._(this.curve, this.x, this.y);

  /// The curve.
  final TomEcCurve curve;

  /// The point's x coordinate.
  final BigInt x;

  /// The point's y coordinate.
  final BigInt y;

  /// The key at ([x], [y]); throws [TomDerException] unless the point lies on
  /// [curve] (and is not the point at infinity).
  factory TomEcPublicKey.fromCoordinates(TomEcCurve curve, BigInt x, BigInt y) {
    if (!_onCurve(curve, x, y)) {
      throw TomDerException(
        'a point not on ${curve.name}',
        key: TomEcdsa.invalidPoint,
      );
    }
    return TomEcPublicKey._(curve, x, y);
  }

  /// The key in [point], a SEC 1 encoding: uncompressed (`04 || x || y`) or
  /// compressed (`02`/`03 || x`). Throws [TomDerException] for another length
  /// or a point not on [curve].
  factory TomEcPublicKey.fromPoint(TomEcCurve curve, Uint8List point) {
    final n = curve.fieldBytes;
    if (point.length == 1 + 2 * n && point[0] == 0x04) {
      return TomEcPublicKey.fromCoordinates(
        curve,
        _unsigned(point.sublist(1, 1 + n)),
        _unsigned(point.sublist(1 + n)),
      );
    }
    if (point.length == 1 + n && (point[0] == 0x02 || point[0] == 0x03)) {
      final pc.ECPoint? decoded;
      try {
        decoded = curve.domain.curve.decodePoint(point);
      } on Object catch (e) {
        throw TomDerException(
          'a compressed point not on ${curve.name}',
          key: TomEcdsa.invalidPoint,
          rootException: e,
        );
      }
      final x = decoded?.x?.toBigInteger();
      final y = decoded?.y?.toBigInteger();
      if (x == null || y == null) {
        throw TomDerException(
          'the point at infinity',
          key: TomEcdsa.invalidPoint,
        );
      }
      return TomEcPublicKey.fromCoordinates(curve, x, y);
    }
    throw TomDerException(
      'an EC point of ${point.length} bytes for ${curve.name}',
      key: TomEcdsa.invalidPoint,
    );
  }

  /// The key as pointycastle's.
  pc.ECPublicKey get pointyCastle {
    final domain = curve.domain;
    return pc.ECPublicKey(domain.curve.createPoint(x, y), domain);
  }

  /// The uncompressed SEC 1 encoding, `04 || x || y`.
  Uint8List get uncompressed => Uint8List.fromList([
    0x04,
    ..._fixed(x, curve.fieldBytes),
    ..._fixed(y, curve.fieldBytes),
  ]);

  static bool _onCurve(TomEcCurve curve, BigInt x, BigInt y) {
    final c = curve.domain.curve as fp.ECCurve;
    final p = c.q!;
    if (x.sign < 0 || y.sign < 0 || x >= p || y >= p) return false;
    final a = c.a!.toBigInteger()!;
    final b = c.b!.toBigInteger()!;
    final left = (y * y) % p;
    final right = (x * x * x + a * x + b) % p;
    return left == right;
  }
}

/// ECDSA verification (FIPS 186-4) over [TomEcCurve]s.
///
/// [verifyDer] takes the signature as an X.509 or WebAuthn signature carries
/// it — a DER `Ecdsa-Sig-Value`, `SEQUENCE { r INTEGER, s INTEGER }`, read
/// strictly (an encoding DER does not allow is a failed signature, not a
/// lenient read); [verifyRaw] the JOSE / IEEE P1363 form, `r || s` at the
/// curve's size. Both answer false for any signature that does not hold —
/// malformed, out of range or wrong — and never throw for one.
abstract final class TomEcdsa {
  /// The key of an EC point that is not on its curve.
  static const String invalidPoint = 'ecdsa.invalid_point';

  /// Whether [signature] (DER `Ecdsa-Sig-Value`) is [key]'s over [message]
  /// hashed with [hash].
  static bool verifyDer(
    TomEcPublicKey key,
    Uint8List message,
    Uint8List signature, {
    TomEcdsaHash hash = TomEcdsaHash.sha256,
  }) {
    final rs = parseDerSignature(signature);
    if (rs == null) return false;
    return _verify(key, message, rs.$1, rs.$2, hash);
  }

  /// Whether [signature] (`r || s`, each [TomEcCurve.fieldBytes] long) is
  /// [key]'s over [message] hashed with [hash].
  static bool verifyRaw(
    TomEcPublicKey key,
    Uint8List message,
    Uint8List signature, {
    TomEcdsaHash hash = TomEcdsaHash.sha256,
  }) {
    final n = key.curve.fieldBytes;
    if (signature.length != 2 * n) return false;
    return _verify(
      key,
      message,
      _unsigned(signature.sublist(0, n)),
      _unsigned(signature.sublist(n)),
      hash,
    );
  }

  /// `r` and `s` of a DER `Ecdsa-Sig-Value`, or null when [der] is not one:
  /// a `SEQUENCE` of exactly two positive, minimally encoded `INTEGER`s and
  /// nothing after it.
  static (BigInt, BigInt)? parseDerSignature(Uint8List der) {
    try {
      final sequence = TomDerElement.readAll(der).expect(TomDerTag.sequence);
      final parts = sequence.children;
      if (parts.length != 2) return null;
      return (parts[0].positiveInteger, parts[1].positiveInteger);
    } on TomDerException {
      return null;
    }
  }

  /// [r] and [s] as a DER `Ecdsa-Sig-Value`.
  static Uint8List encodeDerSignature(BigInt r, BigInt s) {
    List<int> integer(BigInt v) {
      final bytes = _minimal(v);
      return [0x02, ..._length(bytes.length), ...bytes];
    }

    final body = [...integer(r), ...integer(s)];
    return Uint8List.fromList([0x30, ..._length(body.length), ...body]);
  }

  static bool _verify(
    TomEcPublicKey key,
    Uint8List message,
    BigInt r,
    BigInt s,
    TomEcdsaHash hash,
  ) {
    final n = key.curve.domain.n;
    if (r.sign <= 0 || s.sign <= 0 || r >= n || s >= n) return false;
    try {
      final signer = pc.ECDSASigner(hash._digest())
        ..init(false, pc.PublicKeyParameter<pc.ECPublicKey>(key.pointyCastle));
      return signer.verifySignature(message, pc.ECSignature(r, s));
    } on Object {
      return false;
    }
  }
}

BigInt _unsigned(List<int> bytes) {
  var value = BigInt.zero;
  for (final b in bytes) {
    value = (value << 8) | BigInt.from(b);
  }
  return value;
}

List<int> _fixed(BigInt v, int size) {
  final out = List<int>.filled(size, 0);
  var x = v;
  for (var i = size - 1; i >= 0; i--) {
    out[i] = (x & BigInt.from(0xff)).toInt();
    x >>= 8;
  }
  return out;
}

List<int> _minimal(BigInt v) {
  var hex = v.toRadixString(16);
  if (hex.length.isOdd) hex = '0$hex';
  final bytes = [
    for (var i = 0; i < hex.length; i += 2)
      int.parse(hex.substring(i, i + 2), radix: 16),
  ];
  if (bytes.first & 0x80 != 0) bytes.insert(0, 0);
  return bytes;
}

List<int> _length(int n) {
  if (n < 0x80) return [n];
  final bytes = <int>[];
  for (var x = n; x > 0; x >>= 8) {
    bytes.insert(0, x & 0xff);
  }
  return [0x80 | bytes.length, ...bytes];
}
