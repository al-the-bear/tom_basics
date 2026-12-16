/// JWT token generation and verification for TomBase.
///
/// This library provides secure JWT token handling with support for:
/// - HMAC-based token signing (HS256, HS384, HS512)
/// - RSA-based token signing (RS256, RS384, RS512)
/// - Encrypted payload sections for sensitive data
/// - Configurable expiration and validity windows
///
/// ## Usage
///
/// ```dart
/// // Create a server-side token
/// final token = TomServerJwtToken(
///   {'userId': '123', 'role': 'admin'},
///   encryptedData: {'permissions': ['read', 'write']},
///   expiresIn: Duration(hours: 24),
/// );
/// final jwtString = token.getJWT('my-issuer');
///
/// // Parse a client-side token
/// final clientToken = TomClientJwtToken(jwtString);
/// print(clientToken.payload); // Access public claims
/// print(clientToken.secretData); // Access decrypted data
/// ```
library;

// =============================================================================
// Dart SDK Imports
// =============================================================================

import 'dart:convert';

// =============================================================================
// Package Imports
// =============================================================================

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;
import 'package:pointycastle/asymmetric/api.dart';
import 'package:tom_basics/tom_basics.dart';

import 'jws_signer.dart';
import 'rsa_encryption.dart';
import 'rsa_tools.dart';

// =============================================================================
// Exceptions
// =============================================================================

/// Exception thrown when JWT token operations fail.
///
/// This includes errors during token creation, signing, decryption,
/// or validation.
///
/// ## Example
///
/// ```dart
/// throw TomJwtTokenException(
///   'jwt_token.error.expired',
///   'The token has expired',
/// );
/// ```
class TomJwtTokenException extends TomBaseException {
  /// Creates a new JWT token exception.
  ///
  /// [key] is the unique error identifier for localization.
  /// [defaultUserMessage] is the human-readable error message.
  TomJwtTokenException(
    super.key,
    super.defaultUserMessage, {
    super.parameters,
    super.stack,
    super.rootException,
    super.uuid,
  });
}

// =============================================================================
// JWT Configuration
// =============================================================================

/// Configuration for JWT token signing and encryption.
///
/// [TomJwtConfiguration] holds the cryptographic keys and algorithms used
/// for signing JWT tokens and encrypting sensitive payload data.
///
/// ## The default configuration and the sample keys
///
/// [defaultSignConfiguration] is what [TomServerJwtToken] and
/// [TomClientJwtToken] use when they are given no configuration. An
/// application installs its own before it issues or reads tokens.
///
/// tom_crypto ships sample keys ([sampleHmacKey], [sampleRsaPrivateKey],
/// [sampleRsaPublicKey]) for tests and examples. They are published in these
/// sources, so a token signed with them can be forged by anyone. Outside a
/// development or test runtime, and outside development mode
/// ([TomDevMode.permitsDevelopmentFallbacks]), tom_crypto refuses them:
///
/// - reading [defaultSignConfiguration] before one is installed throws a
///   [TomJwtTokenException] (`jwt_token.error.not_configured`); in a
///   development or test runtime, or in development mode, it answers
///   [sampleConfiguration];
/// - signing, encrypting or decrypting with a configuration that holds a
///   sample key ([isDummy]) throws a [TomJwtTokenException]
///   (`jwt_token.error.sample_keys`); in a development or test runtime, or in
///   development mode, it logs one warning per process and goes on.
///
/// ## Encryption
///
/// The configuration supports RSA encryption for sensitive data within tokens.
/// Data marked as "encrypted" in the token payload is encrypted with the
/// RSA public key and can only be decrypted with the corresponding private key.
///
/// ## Usage
///
/// ```dart
/// // Create custom configuration
/// final config = TomJwtConfiguration(
///   SecretKey(mySecret),
///   JWTAlgorithm.HS256,
///   myPrivateKey,
///   myPublicKey,
/// );
///
/// // Install it as the default
/// TomJwtConfiguration.defaultSignConfiguration = config;
/// ```
class TomJwtConfiguration {
  // ---------------------------------------------------------------------------
  // Sample keys (published: tests and examples only)
  // ---------------------------------------------------------------------------

  /// The sample HMAC secret for HS256/HS384/HS512, for tests and examples.
  ///
  /// **Published in these sources:** a token signed with it can be forged by
  /// anyone. tom_crypto refuses it outside a development or test runtime and
  /// outside development mode (see the class documentation).
  static final sampleHmacKey = jwt.SecretKey(_sampleHmacSecret);

  static const String _sampleHmacSecret = 'development-passphrase';

  /// The sample RSA private key, for tests and examples.
  ///
  /// **Published in these sources:** refused like [sampleHmacKey].
  static final sampleRsaPrivateKey = RsaKeyHelper.parsePrivateKeyFromPem('''
-----BEGIN PRIVATE KEY-----
MIIFowIBAAKCAQEApobMwJj9SxpZbk0fcG8Awv9PCiO4/GsPimeH398D+Qt1kUrrMqvm5+AYLh1PcIgE/V+QiFTgBv9Fpuu5YtrnF+oi/dg23MUKPA0yXzHjTyshm3P2uhIRN4c6fVru5HF3HXGh5POR1A6kGW9IGbeKhLCG1yyoNDGzHdrdwNEREw3N6KEKAN4swXOMau7rhaRXTkOWTSyPwhAEI+ZrwTnHBIDsVouqPQ0yAX7vTGK1UFNPGmh7itLECj8WgbxgElyrPgtDknmXmfCzrn3DMJeGbuq9dzl0z5DZysrR3nEqIQB8xnDLkkejjnmn1YOflaZMql3mKSJeJ9KxPUZ+u+6DcwKCAQAvUp9dHBze+t3vOnt0uBa/U05i00P+d24zJri2Jeo7G8aNQ30TKUa1HjnA4RNyJzVDy6SHGZeQZXqltNc6AHsrkJ3hBVCR7Gy8JAPsiYDPPrKOOqYiun+qCAPXG8BHqvbupxwatBz85iw8DiOvKzlx+7hV7ZrfOkBse4YJBWCUySF/T+ZVdM3kqoMtfegnGa2AWmGa09qDoCBt1TAHVtNDAu/1UnbvjlHTJ6NFfboibortCRBicmhAu1jcbW6dn9/J9naXlkYxRK22uItXKunv/dqmDQ+lRE9KuKArexYweenHd3yuExuXGOR9XM8vJtgZqTR8WYRDbeWgNQMwXSoBAoIBAC9Sn10cHN763e86e3S4Fr9TTmLTQ/53bjMmuLYl6jsbxo1DfRMpRrUeOcDhE3InNUPLpIcZl5BleqW01zoAeyuQneEFUJHsbLwkA+yJgM8+so46piK6f6oIA9cbwEeq9u6nHBq0HPzmLDwOI68rOXH7uFXtmt86QGx7hgkFYJTJIX9P5lV0zeSqgy196CcZrYBaYZrT2oOgIG3VMAdW00MC7/VSdu+OUdMno0V9uiJuiu0JEGJyaEC7WNxtbp2f38n2dpeWRjFErba4i1cq6e/92qYND6VET0q4oCt7FjB56cd3fK4TG5cY5H1czy8m2BmpNHxZhENt5aA1AzBdKgECgYEA5QjshbsxGUmtMLSFXPn3Y2KW9e2K0r2itb5A2PRB+28aDiFArPmWVhvRujS8KG78NUBwWq/c2c8bET/6j1y0qIsy/2ZBWmoKTSyIbrxybzalMpOWQ5Y37CKypG73EQtigHmuZ6TN0Tr9vkY/q+o+wilVF+EIzcj39WAherAKHwcCgYEAuiHin+jukcxVNKy4bz8dRkHHbmCoCv12fNSihhemfrE/daCWCY1J+VkCrB1a5iuOx6huDAYHXMWl3jjfkvoTX1/YQjhb5f2bMqrHjkyw86k1j6yMdgfO+AG3sqhIz3fszMaVd6UfE7mwwaqE4QfppAJWBvKS9SQaY7KNN2+8cTUCgYB3qPHp7KL6U0Po7me+69oUUq4MTs74y5r22S+IKhVPB/zU5QqlVMD2vBIW9vZXKaUbLU+GEduQ8GNz37lIrWa1qAQ862+5jS1UpK+jK1GeSS6F/hXDuff9pyMuRctPXGNaPDiibbgaWHe5sXoSl4+yYWXT0/6FhToHOPJE5zRigQKBgQCpx2zTFgI+xVZXNNEK0FQgmLGT0eCWHbpthPs2Ou5ok77hyXfyAImgQvu4CRK37rVPEyhGGV2v1q1EdTYh96+iCGfXh1b0A48D+VkLSJMDvq2XfvmkU90KxW5NLUk0zRwXcXA28UvWj0NWc/a+2JvaOTNFJRC9QJA9rkk3btlBnQKBgQCTT4oMD16jRtyxwK+cczzxPX3P4FtZHuppBetUmuq+2xFTvdB/ivUARXcYhibG09+AC1heYtImy+pRXxMPnKXimFFvimJMT4edBq0w2XA33VDoG+xeYM6G0c3bHbk53DTNk+lr4GirKMSe6kYFV3Fo9kmnvW0N9ttLfFQqds+LUg==
-----END PRIVATE KEY-----
''');

  /// The sample RSA public key (the pair of [sampleRsaPrivateKey]), for tests
  /// and examples.
  ///
  /// **Published in these sources:** refused like [sampleHmacKey].
  static final sampleRsaPublicKey = RsaKeyHelper.parsePublicKeyFromPem('''
-----BEGIN PUBLIC KEY-----
MIIBCgKCAQEApobMwJj9SxpZbk0fcG8Awv9PCiO4/GsPimeH398D+Qt1kUrrMqvm5+AYLh1PcIgE/V+QiFTgBv9Fpuu5YtrnF+oi/dg23MUKPA0yXzHjTyshm3P2uhIRN4c6fVru5HF3HXGh5POR1A6kGW9IGbeKhLCG1yyoNDGzHdrdwNEREw3N6KEKAN4swXOMau7rhaRXTkOWTSyPwhAEI+ZrwTnHBIDsVouqPQ0yAX7vTGK1UFNPGmh7itLECj8WgbxgElyrPgtDknmXmfCzrn3DMJeGbuq9dzl0z5DZysrR3nEqIQB8xnDLkkejjnmn1YOflaZMql3mKSJeJ9KxPUZ+u+6DcwIDAQAB
-----END PUBLIC KEY-----
''');

  // ---------------------------------------------------------------------------
  // Names before 1.6.0
  // ---------------------------------------------------------------------------
  //
  // Why: published packages that accept tom_crypto 1.6 still use them
  // (tom_core_server 1.3.0 to 1.7.0), and pub resolves those together with it.
  // They are the sample keys under their old names and refused like them.

  /// The sample HMAC key under its name before 1.6.0: [sampleHmacKey].
  @Deprecated('Use sampleHmacKey; refused like it outside development.')
  static jwt.SecretKey get hmacKey => sampleHmacKey;

  /// The sample RSA private key under its name before 1.6.0:
  /// [sampleRsaPrivateKey].
  @Deprecated('Use sampleRsaPrivateKey; refused like it outside development.')
  static RSAPrivateKey get rsaPrivKey => sampleRsaPrivateKey;

  /// The sample RSA public key under its name before 1.6.0:
  /// [sampleRsaPublicKey].
  @Deprecated('Use sampleRsaPublicKey; refused like it outside development.')
  static RSAPublicKey get rsaPubKey => sampleRsaPublicKey;

  // ---------------------------------------------------------------------------
  // The default configuration
  // ---------------------------------------------------------------------------

  /// A configuration of the sample keys (HS256), for tests and examples.
  ///
  /// Using it is refused like any configuration holding a sample key; see the
  /// class documentation.
  static TomJwtConfiguration get sampleConfiguration => TomJwtConfiguration(
    sampleHmacKey,
    jwt.JWTAlgorithm.HS256,
    sampleRsaPrivateKey,
    sampleRsaPublicKey,
  );

  /// The configuration [TomServerJwtToken] and [TomClientJwtToken] use when
  /// they are given none.
  ///
  /// The one installed by assigning it. Before one is installed it is
  /// [sampleConfiguration] in a development or test runtime or in development
  /// mode ([TomDevMode.permitsDevelopmentFallbacks]), and anywhere else
  /// reading it throws a [TomJwtTokenException]
  /// (`jwt_token.error.not_configured`): a program that never installed keys
  /// must not sign with keys anyone can read.
  static TomJwtConfiguration get defaultSignConfiguration {
    final installed = installedSignConfiguration;
    if (installed != null) return installed;
    if (!TomDevMode.permitsDevelopmentFallbacks) {
      throw TomJwtTokenException(
        'jwt_token.error.not_configured',
        'No JWT configuration is installed. Install one with '
            'TomJwtConfiguration.defaultSignConfiguration = '
            'TomJwtConfiguration(...), or pass one to the token. The bundled '
            'sample keys are published and are used only in a development or '
            'test runtime or in development mode (TOM_DEV_MODE=TRUE).',
      );
    }
    return sampleConfiguration;
  }

  /// Installs [configuration] as the default.
  static set defaultSignConfiguration(TomJwtConfiguration configuration) {
    installedSignConfiguration = configuration;
  }

  /// The installed default, or null when none is installed: what
  /// [defaultSignConfiguration] answers without its fallback. Assigning null
  /// removes the installed one (a test restoring the state it found).
  static TomJwtConfiguration? installedSignConfiguration;

  /// Whether [key] is one of the published sample keys: [sampleHmacKey]'s
  /// secret, or the modulus of the sample RSA pair, however the key is
  /// wrapped (a `dart_jsonwebtoken` key or a pointycastle one).
  static bool isSampleKey(Object? key) {
    final modulus = sampleRsaPrivateKey.modulus;
    return switch (key) {
      jwt.SecretKey(:final key) => key == _sampleHmacSecret,
      jwt.RSAPrivateKey(:final key) => key.modulus == modulus,
      jwt.RSAPublicKey(:final key) => key.modulus == modulus,
      RSAPrivateKey(:final modulus?) => modulus == sampleRsaPrivateKey.modulus,
      RSAPublicKey(:final modulus?) => modulus == sampleRsaPrivateKey.modulus,
      _ => false,
    };
  }

  static final Set<String> _warned = {};

  /// Refuses [operation] with a sample key outside a development or test
  /// runtime and outside development mode; inside them warns once per
  /// operation and process.
  void _guardSampleKeys(String operation) {
    if (!isDummy) return;
    if (!TomDevMode.permitsDevelopmentFallbacks) {
      throw TomJwtTokenException(
        'jwt_token.error.sample_keys',
        'Refusing to $operation with tom_crypto\'s published sample keys: '
            'anyone can read them, so a token made with them can be forged. '
            'Install your own keys (TomJwtConfiguration.defaultSignConfiguration '
            '= TomJwtConfiguration(...)); the sample keys are allowed only in a '
            'development or test runtime or in development mode '
            '(TOM_DEV_MODE=TRUE).',
        parameters: {'operation': operation},
      );
    }
    if (_warned.add(operation)) {
      tomLog.warn(
        'tom_crypto: ${operation}ing with the published sample keys, allowed '
        'only because this is a development or test runtime or development '
        'mode. Never use them for real tokens.',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Instance Fields
  // ---------------------------------------------------------------------------

  /// RSA private key for decrypting encrypted payload sections.
  RSAPrivateKey rsaPrivateKey;

  /// RSA public key for encrypting payload sections.
  RSAPublicKey rsaPublicKey;

  /// Whether this configuration holds one of the published sample keys
  /// ([isSampleKey]): its signing [key] or its RSA pair.
  bool get isDummy =>
      isSampleKey(key) ||
      isSampleKey(rsaPrivateKey) ||
      isSampleKey(rsaPublicKey);

  /// The secret key used for HMAC-based signing.
  jwt.JWTKey key;

  /// The algorithm used for token signing.
  jwt.JWTAlgorithm algorithm;

  /// The id of the signing [key], written as the `kid` header of every token
  /// signed with this configuration; `null` writes none.
  ///
  /// A verifier that holds several keys — one being retired beside its
  /// successor — uses it to pick the key a token was signed with, and a JSON
  /// Web Key Set publishes each key under the same id.
  String? keyId;

  // ---------------------------------------------------------------------------
  // Constructors
  // ---------------------------------------------------------------------------

  /// Creates a new JWT configuration.
  ///
  /// [key] is the secret key for HMAC signing.
  /// [algorithm] is the signing algorithm to use.
  /// [rsaPrivateKey] is the RSA private key for decryption.
  /// [rsaPublicKey] is the RSA public key for encryption.
  ///
  /// A fifth positional argument, the `isDummy` flag of the constructor before
  /// 1.6.0, is accepted and ignored: [isDummy] is derived from the keys. Why:
  /// published packages that accept tom_crypto 1.6 still pass it
  /// (tom_core_server 1.3.0 to 1.7.0).
  TomJwtConfiguration(
    this.key,
    this.algorithm,
    this.rsaPrivateKey,
    this.rsaPublicKey, [
    @Deprecated('Ignored: isDummy is derived from the keys.') bool? isDummy,
  ]);

  // ---------------------------------------------------------------------------
  // Encryption Methods
  // ---------------------------------------------------------------------------

  /// Encrypts a string using RSA encryption.
  ///
  /// The input [s] is encrypted using the [rsaPublicKey] and returned as
  /// a base64-encoded string.
  ///
  /// With a sample key ([isDummy]) it throws a [TomJwtTokenException]
  /// (`jwt_token.error.sample_keys`) outside a development or test runtime and
  /// outside development mode, and warns once inside them.
  ///
  /// ## Example
  ///
  /// ```dart
  /// final encrypted = config.encrypt(jsonEncode({'secret': 'data'}));
  /// ```
  String encrypt(String s) {
    _guardSampleKeys('encrypt');
    return base64Encode(rsaEncrypt(rsaPublicKey, utf8.encode(s)).toList());
  }

  /// Decrypts a base64-encoded RSA-encrypted string.
  ///
  /// The input [s] must be a base64-encoded string that was encrypted
  /// with the corresponding [rsaPublicKey].
  ///
  /// With a sample key ([isDummy]) it throws a [TomJwtTokenException]
  /// (`jwt_token.error.sample_keys`) outside a development or test runtime and
  /// outside development mode, and warns once inside them.
  ///
  /// ## Example
  ///
  /// ```dart
  /// final decrypted = config.decrypt(encryptedBase64String);
  /// final data = jsonDecode(decrypted);
  /// ```
  String decrypt(String s) {
    _guardSampleKeys('decrypt');
    return utf8.decode(rsaDecrypt(rsaPrivateKey, base64Decode(s)));
  }
}

// =============================================================================
// Server-Side JWT Token
// =============================================================================

/// Server-side JWT token generator.
///
/// [TomServerJwtToken] creates signed JWT tokens with both public and
/// encrypted payload sections. Use this class on the server to generate
/// tokens for client authentication.
///
/// ## Token Structure
///
/// The generated token contains:
/// - **Public claims**: Visible to anyone who can decode the token
/// - **Encrypted claims**: RSA-encrypted, only readable with the private key
/// - **validUntil**: Expiration timestamp
/// - **validFrom**: Start of validity window
///
/// ## Usage
///
/// ```dart
/// final token = TomServerJwtToken(
///   {'userId': '123', 'role': 'user'},
///   encryptedData: {'sessionSecret': 'abc123'},
///   expiresIn: Duration(hours: 24),
/// );
///
/// final jwtString = token.getJWT('my-issuer');
/// // Send jwtString to the client
/// ```
class TomServerJwtToken {
  // ---------------------------------------------------------------------------
  // Instance Fields
  // ---------------------------------------------------------------------------

  /// The signing configuration to use for this token: the one given, else
  /// [TomJwtConfiguration.defaultSignConfiguration], read when the token is
  /// first signed.
  late TomJwtConfiguration signingConfiguration =
      TomJwtConfiguration.defaultSignConfiguration;

  /// Public claims visible in the token payload.
  Map<String, Object?> publicData;

  /// Sensitive data that will be RSA-encrypted in the token.
  Map<String, Object?> encryptedData;

  /// How long until the token expires.
  Duration expiresIn;

  /// Delay before the token becomes valid.
  Duration notBefore;

  /// Whether to omit the "issued at" claim.
  bool noIssueAt;

  /// The `aud` claim: the service this token is meant for, or `null` for
  /// none.
  String? audience;

  // ---------------------------------------------------------------------------
  // Constructors
  // ---------------------------------------------------------------------------

  /// Creates a new server-side JWT token.
  ///
  /// [publicData] contains claims visible in the token payload.
  /// [encryptedData] contains sensitive claims that will be RSA-encrypted.
  /// [expiresIn] is how long until the token expires (default: 2 hours).
  /// [notBefore] is the delay before the token becomes valid (default: 0).
  /// [noIssueAt] whether to omit the "iat" claim (default: false).
  /// [audience] the `aud` claim, when the token is meant for one service.
  /// [signingConfiguration] optional custom configuration for signing.
  TomServerJwtToken(
    this.publicData, {
    this.encryptedData = const {},
    this.expiresIn = const Duration(hours: 2),
    this.notBefore = const Duration(seconds: 0),
    this.noIssueAt = false,
    this.audience,
    TomJwtConfiguration? signingConfiguration,
  }) {
    if (signingConfiguration != null) {
      this.signingConfiguration = signingConfiguration;
    }
  }

  // ---------------------------------------------------------------------------
  // Token Generation
  // ---------------------------------------------------------------------------

  /// Generates the token payload with public and encrypted data.
  ///
  /// Returns a map containing all public claims plus:
  /// - `encrypted`: RSA-encrypted JSON string of [encryptedData] (if not empty)
  /// - `validUntil`: ISO 8601 expiration timestamp
  /// - `validFrom`: ISO 8601 validity start timestamp
  Map<String, Object?> _generateLoad() {
    Map<String, Object?> load = {};
    load.addAll(publicData);
    if (encryptedData.isNotEmpty) {
      load["encrypted"] = signingConfiguration.encrypt(
        jsonEncode(encryptedData),
      );
    }
    // One clock read, not two — of `TomClock.current`, so a test installation
    // that moves its clock mints tokens at the time it set. Both claims are
    // offsets from the *same* moment of issue, and reading the clock twice makes them offsets from two
    // moments a few microseconds apart -- so the window between them is never
    // quite `expiresIn - notBefore`, and `validFrom` for the default
    // `notBefore` of zero lands just after the instant it is supposed to name.
    //
    // UTC, and truncated to whole seconds. Both are what make `validUntil` and
    // the registered `exp` claim the *same instant* rather than two spellings
    // of nearly the same one:
    //
    //   * `exp` and `nbf` are epoch seconds, so anything finer than a second
    //     cannot survive the encoding. Truncating here rather than letting the
    //     two forms round independently is what keeps them equal.
    //   * An ISO string without an offset means whatever the *reader's* zone
    //     says it means, so a token minted in one zone and read in another was
    //     off by the difference between them. `toUtc()` gives the string a `Z`
    //     and takes the question away.
    final issuedAt = DateTime.fromMillisecondsSinceEpoch(
      (TomClock.current.now().millisecondsSinceEpoch ~/ 1000) * 1000,
      isUtc: true,
    );
    final validUntil = issuedAt.add(expiresIn);
    final validFrom = issuedAt.add(notBefore);
    load["validUntil"] = validUntil.toIso8601String();
    load["validFrom"] = validFrom.toIso8601String();
    // Written here rather than left to `sign`'s `expiresIn` / `notBefore`,
    // which compute their own `DateTime.now()`. Two clock reads is exactly how
    // the pair drifts apart, and a consumer choosing between them then has to
    // know which one it is choosing.
    load["exp"] = validUntil.millisecondsSinceEpoch ~/ 1000;
    load["nbf"] = validFrom.millisecondsSinceEpoch ~/ 1000;
    return load;
  }

  /// Generates and signs the JWT token string.
  ///
  /// [issuer] is the "iss" claim identifying the token issuer.
  ///
  /// Returns the signed JWT token as a string.
  ///
  /// ## Example
  ///
  /// ```dart
  /// final token = TomServerJwtToken({'userId': '123'});
  /// final jwt = token.getJWT('my-auth-server');
  /// ```
  ///
  /// Signing with a sample key ([TomJwtConfiguration.isDummy]) throws a
  /// [TomJwtTokenException] (`jwt_token.error.sample_keys`) outside a
  /// development or test runtime and outside development mode.
  String getJWT(String issuer) {
    signingConfiguration._guardSampleKeys('sign');
    final keyId = signingConfiguration.keyId;
    final jwtToken = jwt.JWT(
      _generateLoad(),
      issuer: issuer,
      audience: audience == null ? null : jwt.Audience.one(audience!),
      header: keyId == null ? null : {'kid': keyId},
    );
    // `expiresIn` / `notBefore` are deliberately not passed: the library would
    // recompute `exp` and `nbf` from its own clock read, and the payload
    // already carries them derived from the one `_generateLoad` took. Passing
    // both would put the two claims a few microseconds apart again, which is
    // the drift `_generateLoad` exists to remove.
    // Through TomJws.algorithm, so an installed native signer computes the
    // signature; dart_jsonwebtoken still builds the header and the payload.
    final token = jwtToken.sign(
      signingConfiguration.key,
      algorithm: TomJws.algorithm(signingConfiguration.algorithm),
      noIssueAt: noIssueAt,
    );
    return token;
  }
}

// =============================================================================
// Client-Side JWT Token
// =============================================================================

/// Client-side JWT token parser and validator.
///
/// [TomClientJwtToken] decodes and optionally decrypts JWT tokens received
/// from a server. Use this class to access token claims and encrypted data.
///
/// ## Token Decryption
///
/// If the token contains an "encrypted" claim, it is automatically decrypted
/// using the configured RSA private key and made available via [secretData].
///
/// ## Usage
///
/// ```dart
/// final token = TomClientJwtToken(jwtString);
/// print(token.issuer);     // Token issuer
/// print(token.payload);    // Public claims
/// print(token.secretData); // Decrypted claims (if any)
/// ```
///
/// ## Disable Decryption
///
/// If you don't need to access encrypted data:
/// ```dart
/// final token = TomClientJwtToken(jwtString, decrypt: false);
/// ```
class TomClientJwtToken {
  // ---------------------------------------------------------------------------
  // Instance Fields
  // ---------------------------------------------------------------------------

  /// Whether to decrypt the "encrypted" payload section.
  final bool decrypt;

  /// The configuration used for decryption: the one given, else
  /// [TomJwtConfiguration.defaultSignConfiguration], read when the token is
  /// first decrypted (never when [decrypt] is false).
  late TomJwtConfiguration signingConfiguration =
      TomJwtConfiguration.defaultSignConfiguration;

  /// The decoded JWT token.
  late jwt.JWT token;

  /// The original JWT string.
  late String tokenString;

  // ---------------------------------------------------------------------------
  // Computed Properties
  // ---------------------------------------------------------------------------

  /// Decrypted secret data from the "encrypted" payload section.
  Map<String, dynamic>? secretData;

  /// The "iss" (issuer) claim.
  String? get issuer => token.issuer;

  /// The "sub" (subject) claim.
  String? get subject => token.subject;

  /// The "jti" (JWT ID) claim.
  String? get jwtId => token.jwtId;

  /// The "aud" (audience) claim.
  jwt.Audience? get audience => token.audience;

  /// The full token payload as a map — an **unmodifiable view**.
  ///
  /// A copy rather than the decoded map itself, because the decoded map is the
  /// token's own state and this getter is how every consumer reaches it. Handing
  /// out the live map made editing a claim a single statement
  /// (`token.payload!['role'] = 'admin'`), and a claim edited in place is
  /// indistinguishable afterwards from one the issuer wrote — the object no
  /// longer knows what it decoded.
  ///
  /// That is not, on its own, the thing that stops a client forging a claim:
  /// only checking the signature does that, and on the server that is
  /// `verifyBearerToken`'s job. This is the narrower guarantee that a *reader*
  /// of a token cannot quietly become a writer of it, which is what makes the
  /// signature check mean something for the whole lifetime of the value rather
  /// than only at the moment it was checked.
  ///
  /// Shallow: a nested map reached through this one is still the decoded map's
  /// own. Deep-copying every access would cost every reader for a hazard no
  /// call site in this workspace has, and the shallow guarantee is the one that
  /// matches the claims consumers actually read.
  Map<String, dynamic>? get payload => token.payload is Map
      ? Map<String, dynamic>.unmodifiable(token.payload as Map)
      : token.payload as Map<String, dynamic>?;

  // ---------------------------------------------------------------------------
  // Constructors
  // ---------------------------------------------------------------------------

  /// Creates a new client-side JWT token from a token string.
  ///
  /// [token] is the JWT token string to decode.
  /// [signingConfiguration] optional custom configuration for decryption.
  /// [decrypt] whether to decrypt the "encrypted" section (default: true).
  ///
  /// Throws [TomJwtTokenException] if decryption fails.
  TomClientJwtToken(
    String token, {
    TomJwtConfiguration? signingConfiguration,
    this.decrypt = true,
  }) {
    if (signingConfiguration != null) {
      this.signingConfiguration = signingConfiguration;
    }
    tokenString = token;
    this.token = jwt.JWT.decode(token);
    if (decrypt) _unwrapToken();
  }

  // ---------------------------------------------------------------------------
  // Private Methods
  // ---------------------------------------------------------------------------

  /// Decrypts the "encrypted" section of the token payload.
  ///
  /// If the payload contains an "encrypted" key, its value is decrypted
  /// using RSA and parsed as JSON into [secretData].
  void _unwrapToken() {
    if (token.payload is Map && token.payload["encrypted"] != null) {
      String? decrypted;
      if (token.payload["encrypted"] is! String) {
        tomLog.warn("Token encrypted data was not of type String. Ignoring.");
        return;
      }
      // Outside the try: a refusal of the sample keys is that refusal, not a
      // decryption failure.
      signingConfiguration._guardSampleKeys('decrypt');
      try {
        decrypted = signingConfiguration.decrypt(
          token.payload["encrypted"] as String,
        );
        secretData = jsonDecode(decrypted);
      } catch (e, s) {
        throw TomJwtTokenException(
          "jwt_token.error.decryption_failed",
          "Failed to decrypt token encrypted data $e",
          rootException: e,
          stack: s,
        );
      }
    }
  }

  // ---------------------------------------------------------------------------
  // Static Settings
  // ---------------------------------------------------------------------------

  /// When true, [toString] includes the full payload and secret data.
  ///
  /// Set to false in production to avoid logging sensitive information.
  static bool globalSettingShowContentInToString = true;

  // ---------------------------------------------------------------------------
  // Object Overrides
  // ---------------------------------------------------------------------------

  @override
  String toString() =>
      "TomClientJwtToken I: ${token.issuer} ID: ${token.jwtId} A: ${token.audience} H: ${token.header} S: ${token.subject} P: ${globalSettingShowContentInToString ? token.payload : ''} S: ${globalSettingShowContentInToString ? secretData : ''}";
}
