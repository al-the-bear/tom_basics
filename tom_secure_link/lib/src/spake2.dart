/// SPAKE2 (RFC 9382) over P-256 with SHA-256, HKDF and HMAC, the RFC's M
/// and N points and key confirmation: a short shared password becomes a
/// strong key, and a wrong password shows only as a failed confirmation.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/ecc/curves/secp256r1.dart';
import 'package:tom_crypto/tom_crypto.dart' show TomHkdf;

import 'bytes.dart';

final ECDomainParameters _p256 = ECCurve_secp256r1();

/// The order of P-256's group: a password scalar is reduced mod it.
final BigInt tomSpake2Order = _p256.n;

final ECPoint _m = _p256.curve.decodePoint(
  tomHex('02886e2f97ace46e55ba9dd7242579f2993b64e16ef3dcab95afd497333d8fa12f'),
)!;
final ECPoint _n = _p256.curve.decodePoint(
  tomHex('03d8bbd6c639c62937b04d997f38c3770719c629d7014d49a24b4f98baa1292b49'),
)!;

/// The password scalar w of [password] (RFC 9382 §3.2): HKDF-SHA-256 over
/// it with [salt] and no info, 40 bytes — 64 bits more than the group
/// order's, so the reduction has no visible bias — mod the order.
///
/// A password a person types is short and used once; an attacker gets one
/// guess per exchange, so no memory-hard function is needed.
BigInt tomSpake2PasswordScalar(List<int> password, String salt) =>
    tomBigEndian(
      TomHkdf.sha256.derive(password, salt: utf8.encode(salt), length: 40),
    ) %
    tomSpake2Order;

/// What SPAKE2 derives (RFC 9382 §4): the shared secret [ke], the
/// transcript [tt], and both confirmation MACs.
final class TomSpake2Keys {
  TomSpake2Keys._(this.ke, this.tt, this.confirmA, this.confirmB);

  /// Ke, the shared secret (16 bytes).
  final Uint8List ke;

  /// TT, the transcript.
  final Uint8List tt;

  /// cA = MAC(KcA, TT).
  final Uint8List confirmA;

  /// cB = MAC(KcB, TT).
  final Uint8List confirmB;
}

/// One side of SPAKE2-P256-SHA256-HKDF-HMAC: A (uses M) or B (uses N).
final class TomSpake2 {
  TomSpake2._(this._isA, this._w, this._scalar, this._a, this._b, this._aad);

  /// Side A with password scalar [w], identities [a] and [b], and the
  /// associated data [aad] (the protocol and its version, RFC 9382 §3.2;
  /// the RFC's own vectors use none). [x] is A's secret scalar: random when
  /// not given, given only by tests.
  factory TomSpake2.a(
    BigInt w, {
    required List<int> a,
    required List<int> b,
    required String aad,
    BigInt? x,
  }) => TomSpake2._(true, w, x ?? _randomScalar(), a, b, aad);

  /// Side B; see [TomSpake2.a].
  factory TomSpake2.b(
    BigInt w, {
    required List<int> a,
    required List<int> b,
    required String aad,
    BigInt? y,
  }) => TomSpake2._(false, w, y ?? _randomScalar(), a, b, aad);

  final bool _isA;
  final BigInt _w;
  final BigInt _scalar;
  final List<int> _a;
  final List<int> _b;
  final String _aad;

  /// This side's message: pA = w*M + x*P, or pB = w*N + y*P (uncompressed,
  /// 65 bytes).
  Uint8List get message =>
      (((_isA ? _m : _n) * _w)! + (_p256.G * _scalar))!.getEncoded(false);

  /// The keys from the peer's message [peer] (pB on A, pA on B). Throws
  /// [FormatException] for a message that is no point of the curve or is
  /// the identity.
  TomSpake2Keys finish(List<int> peer) {
    // Only an uncompressed point on the curve is taken: a point off it would
    // let a peer confine the result to a weak group (an invalid-curve
    // attack), and the decoder does not check that.
    if (!_onCurve(peer)) {
      throw const FormatException('the SPAKE2 message is no point of P-256');
    }
    final point = _p256.curve.decodePoint(peer)!;
    if (point.isInfinity) {
      throw const FormatException('the SPAKE2 message is the identity');
    }
    // K = h*x*(pB - w*N) on A, h*y*(pA - w*M) on B; h is 1 on P-256.
    final k = (point - ((_isA ? _n : _m) * _w)!)! * _scalar;
    if (k == null || k.isInfinity) {
      throw const FormatException('SPAKE2 gave the identity');
    }
    final mine = message;
    final pA = _isA ? mine : Uint8List.fromList(peer);
    final pB = _isA ? Uint8List.fromList(peer) : mine;
    final kBytes = k.getEncoded(false);
    final wBytes = tomFixedBigEndian(_w, 32);
    final transcript =
        (BytesBuilder()
              ..add(_len(_a))
              ..add(_a)
              ..add(_len(_b))
              ..add(_b)
              ..add(_len(pA))
              ..add(pA)
              ..add(_len(pB))
              ..add(pB)
              ..add(_len(kBytes))
              ..add(kBytes)
              ..add(_len(wBytes))
              ..add(wBytes))
            .toBytes();
    final hash = tomSha256(transcript);
    final kc = TomHkdf.sha256.derive(
      hash.sublist(16, 32),
      info: [...utf8.encode('ConfirmationKeys'), ...utf8.encode(_aad)],
      length: 32,
    );
    return TomSpake2Keys._(
      Uint8List.fromList(hash.sublist(0, 16)),
      transcript,
      tomHmacSha256(kc.sublist(0, 16), transcript),
      tomHmacSha256(kc.sublist(16, 32), transcript),
    );
  }
}

// The field prime and the coefficient b of P-256 (SEC 2; a = p - 3).
final BigInt _fieldP = BigInt.parse(
  'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
  radix: 16,
);
final BigInt _curveB = BigInt.parse(
  '5ac635d8aa3a93e7b3ebbd55769886bc651d06b0cc53b0f63bce3c3e27d2604b',
  radix: 16,
);

/// Whether [encoded] is an uncompressed point of P-256: `04 || x || y` with
/// x, y below the field prime and y^2 = x^3 - 3x + b.
bool _onCurve(List<int> encoded) {
  if (encoded.length != 65 || encoded[0] != 4) return false;
  final x = tomBigEndian(encoded.sublist(1, 33));
  final y = tomBigEndian(encoded.sublist(33));
  if (x >= _fieldP || y >= _fieldP) return false;
  final left = (y * y) % _fieldP;
  final right = (x * x * x - BigInt.from(3) * x + _curveB) % _fieldP;
  return left == right;
}

/// A length as 8 bytes little-endian (RFC 9382's transcript encoding).
Uint8List _len(List<int> bytes) {
  final out = ByteData(8)..setUint64(0, bytes.length, Endian.little);
  return out.buffer.asUint8List();
}

BigInt _randomScalar() {
  final r = Random.secure();
  // 64 bits more than the order, reduced: no visible bias.
  return tomBigEndian(List.generate(40, (_) => r.nextInt(256))) % _p256.n;
}
