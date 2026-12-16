/// Raw signature algorithms by name: what a device signs a challenge or a
/// request with, verified by the server against the device's public key.
///
/// [TomSignatures] is a registry. Ed25519 is built in, computed in pure Dart
/// (the implementation `dart_jsonwebtoken` signs EdDSA tokens with), so it
/// works on every platform and in a program compiled with `dart compile exe`.
/// Algorithms that need native code register themselves: package
/// `tom_core_pqc` registers ML-DSA-65 and the composite ML-DSA-65 + Ed25519
/// with `TomPqcSignatures.install()`, keeping its build hook out of every
/// program that never uses them.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;

/// One signature algorithm, verifying a signature over a message with a public
/// key, each as raw bytes in the algorithm's own encoding.
abstract class TomSignatureAlgorithm {
  /// The name it is registered and looked up under, e.g. `ed25519`.
  String get name;

  /// Whether [signature] is a valid signature of [message] under [publicKey].
  ///
  /// Malformed input — a key or a signature of the wrong length or encoding —
  /// is an invalid signature, never an error.
  Future<bool> verify(
    Uint8List publicKey,
    Uint8List message,
    Uint8List signature,
  );
}

/// A private key that signs: what makes the signatures a
/// [TomSignatureAlgorithm] of the same [algorithm] verifies under [publicKey].
///
/// Ed25519 is built in ([TomEd25519Signer]); package `tom_core_pqc` adds the
/// ML-DSA-65 and composite signers. Signing is asynchronous because the
/// composite's Ed25519 half is.
abstract class TomSigner {
  /// The algorithm's registered name, e.g. `ed25519`.
  String get algorithm;

  /// The public key the signatures verify under.
  Uint8List get publicKey;

  /// The signature of [message].
  Future<Uint8List> sign(Uint8List message);
}

/// An Ed25519 [TomSigner] over a 32-byte [seed].
class TomEd25519Signer implements TomSigner {
  /// A signer over [seed]; throws [ArgumentError] for a seed of another
  /// length.
  TomEd25519Signer(Uint8List seed)
    : _seed = Uint8List.fromList(seed),
      publicKey = seed.length == TomEd25519Signature.seedLength
          ? TomEd25519Signature.publicKeyOf(seed)
          : throw ArgumentError.value(
              seed.length,
              'seed',
              'an Ed25519 seed has ${TomEd25519Signature.seedLength} bytes',
            );

  /// A signer over a fresh random seed.
  factory TomEd25519Signer.generate() =>
      TomEd25519Signer(TomEd25519Signature.generateSeed());

  final Uint8List _seed;

  @override
  final Uint8List publicKey;

  @override
  String get algorithm => TomSignatures.ed25519;

  @override
  Future<Uint8List> sign(Uint8List message) async =>
      TomEd25519Signature.sign(_seed, message);
}

/// The registry of [TomSignatureAlgorithm]s, by name.
abstract final class TomSignatures {
  /// Ed25519 (RFC 8032): 32-byte public keys, 64-byte signatures. Built in.
  static const String ed25519 = 'ed25519';

  /// ML-DSA-65 (FIPS 204). Registered by package `tom_core_pqc`.
  static const String mlDsa65 = 'ml-dsa-65';

  /// The composite ML-DSA-65 + Ed25519 (RFC 10073): both halves must verify.
  /// Registered by package `tom_core_pqc`.
  static const String mlDsa65Ed25519 = 'ml-dsa-65-ed25519';

  static final Map<String, TomSignatureAlgorithm> _registered = {
    ed25519: const TomEd25519Signature(),
  };

  /// Registers [algorithm] under its name, replacing one registered before.
  static void register(TomSignatureAlgorithm algorithm) =>
      _registered[algorithm.name] = algorithm;

  /// The algorithm registered as [name], or `null`.
  static TomSignatureAlgorithm? lookup(String name) => _registered[name];

  /// The names of every registered algorithm.
  static Iterable<String> get names => _registered.keys;

  /// Whether [signature] is a valid [algorithm] signature of [message] under
  /// [publicKey]; `false` when no algorithm of that name is registered.
  static Future<bool> verify(
    String algorithm,
    Uint8List publicKey,
    Uint8List message,
    Uint8List signature,
  ) async {
    final registered = lookup(algorithm);
    return registered != null &&
        await registered.verify(publicKey, message, signature);
  }

  /// Removes every algorithm but the built-in ones. Test support.
  static void reset() => _registered
    ..clear()
    ..[ed25519] = const TomEd25519Signature();
}

/// Ed25519 in pure Dart.
class TomEd25519Signature implements TomSignatureAlgorithm {
  /// The algorithm.
  const TomEd25519Signature();

  /// The length of a public key.
  static const int publicKeyLength = 32;

  /// The length of a seed, the private key.
  static const int seedLength = 32;

  /// The length of a signature.
  static const int signatureLength = 64;

  @override
  String get name => TomSignatures.ed25519;

  @override
  Future<bool> verify(
    Uint8List publicKey,
    Uint8List message,
    Uint8List signature,
  ) async {
    if (publicKey.length != publicKeyLength ||
        signature.length != signatureLength) {
      return false;
    }
    try {
      return jwt.JWTAlgorithm.EdDSA.verify(
        jwt.EdDSAPublicKey(publicKey),
        message,
        signature,
      );
    } on Object {
      // A key that is no point on the curve: not a valid signature.
      return false;
    }
  }

  /// A fresh random seed — the private key.
  static Uint8List generateSeed() {
    final random = Random.secure();
    return Uint8List.fromList([
      for (var i = 0; i < seedLength; i++) random.nextInt(256),
    ]);
  }

  /// The public key of [seed].
  static Uint8List publicKeyOf(Uint8List seed) {
    final x = jwt.EdDSAPrivateKey(seed).toJWK()['x'] as String;
    return base64Url.decode(base64Url.normalize(x));
  }

  /// The signature of [message] with [seed].
  static Uint8List sign(Uint8List seed, Uint8List message) =>
      jwt.JWTAlgorithm.EdDSA.sign(jwt.EdDSAPrivateKey(seed), message);
}
