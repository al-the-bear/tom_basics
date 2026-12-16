/// A native signer behind JWT signing and verification.
///
/// `dart_jsonwebtoken` computes RS256 and ES256 in pure Dart (pointycastle):
/// an RS256 signature with a 3072-bit key costs about 4.7 ms on an Apple
/// Silicon core, an ES256 signature 4.3 ms and its verification 6.4 ms —
/// natively, 1.5 ms, 0.04 ms and 0.09 ms. A [TomJwsSigner] installed as
/// [TomJws.globalSettingSigner] computes the signatures instead, and the
/// token around them is built exactly as before: [TomJws.algorithm] wraps the
/// configured algorithm, so `dart_jsonwebtoken` still writes the header and
/// the payload.
///
/// The signer is installed by a server that can load a native library
/// (package `tom_core_native_crypto`, `TomNativeCrypto.install()`). Without
/// one — on the web, or in a program that installs none — every token is
/// signed and verified in Dart, as before, and the tokens are the same.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;

/// Computes JWS signatures natively.
abstract class TomJwsSigner {
  /// The signature over [body] with [key] under the algorithm named
  /// [algorithm] (`RS256`, `ES256`), in its JWS form (an ES256 signature is
  /// the raw `r ‖ s`, 64 bytes), or `null` when this signer does not handle
  /// the algorithm or the key; the caller then signs in Dart.
  Uint8List? sign(String algorithm, jwt.JWTKey key, Uint8List body);

  /// Whether [signature] is a valid signature over [body] with [key] under
  /// the algorithm named [algorithm], or `null` when this signer does not
  /// handle the algorithm or the key.
  bool? verify(
    String algorithm,
    jwt.JWTKey key,
    Uint8List body,
    Uint8List signature,
  );
}

/// The installed [TomJwsSigner] and the helpers that route through it.
abstract final class TomJws {
  /// The native signer, or `null` for `dart_jsonwebtoken`'s Dart
  /// implementation alone.
  static TomJwsSigner? globalSettingSigner;

  /// [algorithm], signing through [globalSettingSigner] when one is installed
  /// and handles it — for `JWT.sign`, which then builds the token as always.
  static jwt.JWTAlgorithm algorithm(jwt.JWTAlgorithm algorithm) =>
      globalSettingSigner == null ? algorithm : _NativeAlgorithm(algorithm);

  /// Whether the signature of the compact JWS [token] verifies with [key]
  /// under [algorithm], computed by [globalSettingSigner]; `null` when no
  /// signer is installed or it does not handle the algorithm or the key, so
  /// the caller verifies in Dart.
  ///
  /// Checks only the signature and that the header names [algorithm] and
  /// type `JWT`; the claims are the caller's. A token that is not three
  /// base64url parts answers `false`.
  static bool? verifySignature(
    String token,
    jwt.JWTKey key,
    jwt.JWTAlgorithm algorithm,
  ) {
    final signer = globalSettingSigner;
    if (signer == null) return null;
    final parts = token.split('.');
    if (parts.length != 3) return false;
    final Object? header;
    final Uint8List signature;
    try {
      header = jsonDecode(utf8.decode(base64Url.decode(_padded(parts[0]))));
      signature = base64Url.decode(_padded(parts[2]));
    } on FormatException {
      return false;
    }
    if (header is! Map ||
        header['alg'] != algorithm.name ||
        header['typ'] != 'JWT') {
      return false;
    }
    return signer.verify(
      algorithm.name,
      key,
      Uint8List.fromList(utf8.encode('${parts[0]}.${parts[1]}')),
      signature,
    );
  }

  static String _padded(String part) =>
      part.padRight((part.length + 3) ~/ 4 * 4, '=');
}

/// [base], with signing and verification through the installed signer when
/// it handles them.
class _NativeAlgorithm extends jwt.JWTAlgorithm {
  const _NativeAlgorithm(this.base);

  final jwt.JWTAlgorithm base;

  @override
  String get name => base.name;

  @override
  Uint8List sign(jwt.JWTKey key, Uint8List body) =>
      TomJws.globalSettingSigner?.sign(name, key, body) ?? base.sign(key, body);

  @override
  bool verify(jwt.JWTKey key, Uint8List body, Uint8List signature) =>
      TomJws.globalSettingSigner?.verify(name, key, body, signature) ??
      base.verify(key, body, signature);
}
