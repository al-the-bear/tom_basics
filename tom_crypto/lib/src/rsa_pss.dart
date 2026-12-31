/// RSASSA-PSS signature verification (RFC 8017 § 8.1.2, EMSA-PSS-VERIFY of
/// § 9.1.2) and the `RSASSA-PSS-params` of an X.509 signature algorithm
/// (RFC 4055 § 3.1).
///
/// The hash and the MGF1 hash are chosen apart, the salt length is given;
/// SHA-1 is not offered, so a signature whose parameters name it — or leave
/// it as their default — is refused, never checked.
library;

import 'dart:typed_data';

import 'package:pointycastle/export.dart' as pc;

import 'der.dart';
import 'x509.dart';

/// A hash RSASSA-PSS takes, as the message hash or MGF1's.
enum TomRsaPssHash {
  /// SHA-224 (`id-sha224`).
  sha224('2.16.840.1.101.3.4.2.4', 28),

  /// SHA-256 (`id-sha256`).
  sha256('2.16.840.1.101.3.4.2.1', 32),

  /// SHA-384 (`id-sha384`).
  sha384('2.16.840.1.101.3.4.2.2', 48),

  /// SHA-512 (`id-sha512`).
  sha512('2.16.840.1.101.3.4.2.3', 64);

  const TomRsaPssHash(this.oid, this.length);

  /// The hash's object identifier.
  final String oid;

  /// The digest's length in bytes.
  final int length;

  /// SHA-1's object identifier: named in a refusal, never used.
  static const String sha1Oid = '1.3.14.3.2.26';

  /// The hash of [oid], or null when it is none of these.
  static TomRsaPssHash? byOid(String oid) {
    for (final h in values) {
      if (h.oid == oid) return h;
    }
    return null;
  }

  /// [data]'s digest.
  Uint8List digest(Uint8List data) => _digest().process(data);

  pc.Digest _digest() => switch (this) {
    sha224 => pc.SHA224Digest(),
    sha256 => pc.SHA256Digest(),
    sha384 => pc.SHA384Digest(),
    sha512 => pc.SHA512Digest(),
  };
}

/// The parameters of an RSASSA-PSS signature: its [hash], MGF1's hash
/// ([mgfHash]) and the salt's length in bytes ([saltLength]). The trailer
/// field is always `0xbc` (RFC 4055's `trailerFieldBC`).
final class TomRsaPssParameters {
  /// Parameters as given.
  const TomRsaPssParameters({
    required this.hash,
    required this.mgfHash,
    required this.saltLength,
  });

  /// The message hash.
  final TomRsaPssHash hash;

  /// MGF1's hash.
  final TomRsaPssHash mgfHash;

  /// The salt's length in bytes.
  final int saltLength;

  /// `id-RSASSA-PSS`.
  static const String oid = '1.2.840.113549.1.1.10';

  /// `id-mgf1`.
  static const String mgf1Oid = '1.2.840.113549.1.1.8';

  /// The parameters of an X.509 `id-RSASSA-PSS` signature algorithm: [der]
  /// is the DER of its `RSASSA-PSS-params` (null when the AlgorithmIdentifier
  /// holds none).
  ///
  /// Throws [TomX509Exception]: `x509.unsupported_algorithm` for SHA-1 as the
  /// hash or MGF1's — RFC 4055's defaults, so for absent parameters too —, a
  /// hash this reader does not offer, a mask generation function other than
  /// MGF1, or a trailer field other than 1; `x509.malformed` for parameters
  /// that are no `RSASSA-PSS-params`.
  static TomRsaPssParameters fromDer(Uint8List? der) {
    final (hashOid, mgfHashOid, salt, trailer) = _read(der);
    TomRsaPssHash take(String hashOid, String role) {
      final hash = TomRsaPssHash.byOid(hashOid);
      if (hash != null) return hash;
      throw TomX509Exception(
        TomX509Exception.unsupportedAlgorithm,
        hashOid == TomRsaPssHash.sha1Oid
            ? 'An RSASSA-PSS signature with SHA-1 as its $role (the '
                  "parameters' default when they name none) is not supported."
            : 'An RSASSA-PSS signature with the $role $hashOid is not '
                  'supported.',
        parameters: {'algorithm': oid, 'role': role, 'hash': hashOid},
      );
    }

    final hash = take(hashOid, 'hash');
    final mgfHash = take(mgfHashOid, 'MGF1 hash');
    if (trailer != 1) {
      throw TomX509Exception(
        TomX509Exception.unsupportedAlgorithm,
        'An RSASSA-PSS signature with the trailer field $trailer is not '
        'supported.',
        parameters: {'algorithm': oid, 'trailerField': trailer},
      );
    }
    return TomRsaPssParameters(hash: hash, mgfHash: mgfHash, saltLength: salt);
  }

  /// The hash, MGF1 hash, salt length and trailer field of [der], RFC 4055's
  /// defaults where it names none.
  static (String, String, int, int) _read(Uint8List? der) {
    var hash = TomRsaPssHash.sha1Oid;
    var mgfHash = TomRsaPssHash.sha1Oid;
    var salt = 20;
    var trailer = 1;
    if (der == null) return (hash, mgfHash, salt, trailer);
    try {
      final fields = TomDerElement.readAll(
        der,
      ).expect(TomDerTag.sequence, 'RSASSA-PSS-params').children;
      for (final f in fields) {
        if (!f.isConstructed) throw TomDerException('an RSASSA-PSS field');
        final value = f.children.single;
        if (f.isContext(0)) {
          hash = _algorithm(value).$1;
        } else if (f.isContext(1)) {
          final (mgf, parameters) = _algorithm(value);
          if (mgf != mgf1Oid) {
            throw TomX509Exception(
              TomX509Exception.unsupportedAlgorithm,
              'An RSASSA-PSS signature with the mask generation function '
              '$mgf is not supported.',
              parameters: {'algorithm': oid, 'maskGenAlgorithm': mgf},
            );
          }
          if (parameters == null) throw TomDerException('MGF1 without a hash');
          mgfHash = _algorithm(parameters).$1;
        } else if (f.isContext(2)) {
          final s = value.integer;
          if (s.isNegative || s.bitLength > 31) {
            throw TomDerException('a salt length of $s');
          }
          salt = s.toInt();
        } else if (f.isContext(3)) {
          final t = value.integer;
          trailer = t.bitLength > 31 ? -1 : t.toInt();
        } else {
          throw TomDerException('an RSASSA-PSS field [${f.tag & 0x1f}]');
        }
      }
    } on TomX509Exception {
      rethrow;
    } on Object catch (e) {
      throw TomX509Exception(
        TomX509Exception.malformed,
        'Not RSASSA-PSS parameters this reader understands.',
        rootException: e,
      );
    }
    return (hash, mgfHash, salt, trailer);
  }

  /// An AlgorithmIdentifier's object identifier and its parameters (null
  /// when absent or NULL).
  static (String, TomDerElement?) _algorithm(TomDerElement algorithm) {
    final parts = algorithm.expect(TomDerTag.sequence).children;
    if (parts.isEmpty || parts.length > 2) {
      throw TomDerException('an AlgorithmIdentifier');
    }
    final parameters = parts.length == 2 && parts[1].tag != TomDerTag.nullValue
        ? parts[1]
        : null;
    return (parts[0].objectIdentifier, parameters);
  }

  @override
  String toString() =>
      'RSASSA-PSS(${hash.name}, MGF1 ${mgfHash.name}, salt $saltLength)';
}

/// Whether the RSASSA-PSS [signature] holds over [message] under [key] with
/// [parameters] (RFC 8017 § 8.1.2: the signature raised to the public
/// exponent, then EMSA-PSS-VERIFY).
///
/// The signature must be exactly as long as the modulus. Answers false for
/// any signature that does not hold; it never throws for one.
bool tomVerifyRsaPss(
  pc.RSAPublicKey key,
  Uint8List message,
  Uint8List signature,
  TomRsaPssParameters parameters,
) {
  final n = key.modulus!;
  final e = key.publicExponent!;
  final modBits = n.bitLength;
  final k = (modBits + 7) >> 3;
  if (signature.length != k) return false;
  final s = _toBigInt(signature);
  if (s >= n) return false;
  final m = s.modPow(e, n);
  final emBits = modBits - 1;
  final emLen = (emBits + 7) >> 3;
  if (m.bitLength > emLen * 8) return false;
  final em = _toBytes(m, emLen);
  return _emsaPssVerify(message, em, emBits, parameters);
}

bool _emsaPssVerify(
  Uint8List message,
  Uint8List em,
  int emBits,
  TomRsaPssParameters p,
) {
  final hLen = p.hash.length;
  final sLen = p.saltLength;
  final emLen = em.length;
  if (emLen < hLen + sLen + 2) return false;
  if (em[emLen - 1] != 0xbc) return false;
  final dbLen = emLen - hLen - 1;
  final maskedDb = Uint8List.sublistView(em, 0, dbLen);
  final h = Uint8List.sublistView(em, dbLen, dbLen + hLen);
  final zeroBits = 8 * emLen - emBits;
  final topMask = (0xff << (8 - zeroBits)) & 0xff;
  if (maskedDb[0] & topMask != 0) return false;
  final dbMask = _mgf1(h, dbLen, p.mgfHash);
  final db = Uint8List(dbLen);
  for (var i = 0; i < dbLen; i++) {
    db[i] = maskedDb[i] ^ dbMask[i];
  }
  db[0] &= 0xff >> zeroBits;
  final padEnd = emLen - hLen - sLen - 2;
  for (var i = 0; i < padEnd; i++) {
    if (db[i] != 0) return false;
  }
  if (db[padEnd] != 0x01) return false;
  final salt = Uint8List.sublistView(db, dbLen - sLen);
  final mPrime = Uint8List(8 + hLen + sLen)
    ..setRange(8, 8 + hLen, p.hash.digest(message))
    ..setRange(8 + hLen, 8 + hLen + sLen, salt);
  final hPrime = p.hash.digest(mPrime);
  var diff = 0;
  for (var i = 0; i < hLen; i++) {
    diff |= h[i] ^ hPrime[i];
  }
  return diff == 0;
}

/// MGF1 (RFC 8017 § B.2.1): [length] bytes from [seed] with [hash].
Uint8List _mgf1(Uint8List seed, int length, TomRsaPssHash hash) {
  final out = Uint8List(length);
  final input = Uint8List(seed.length + 4)..setRange(0, seed.length, seed);
  var offset = 0;
  for (var counter = 0; offset < length; counter++) {
    input[seed.length] = counter >> 24;
    input[seed.length + 1] = counter >> 16;
    input[seed.length + 2] = counter >> 8;
    input[seed.length + 3] = counter;
    final block = hash.digest(input);
    final take = length - offset < block.length
        ? length - offset
        : block.length;
    out.setRange(offset, offset + take, block);
    offset += take;
  }
  return out;
}

BigInt _toBigInt(Uint8List bytes) {
  var v = BigInt.zero;
  for (final b in bytes) {
    v = (v << 8) | BigInt.from(b);
  }
  return v;
}

Uint8List _toBytes(BigInt v, int length) {
  final out = Uint8List(length);
  var x = v;
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (x & BigInt.from(0xff)).toInt();
    x = x >> 8;
  }
  return out;
}
