/// Secure password hashing using Argon2 for TomBase.
///
/// This library provides password hashing and verification using the Argon2
/// algorithm, which is the winner of the Password Hashing Competition and
/// recommended for secure password storage.
///
/// ## Features
///
/// - Argon2i, Argon2d, and Argon2id variants
/// - Configurable memory, iterations, and parallelism
/// - Automatic salt generation
/// - Hash specification storage for future algorithm changes, with
///   [TomPasswordHasher.needsRehash] and [TomPasswordHasher.verifyAndRehash]
/// - Passwords hashed as UTF-8 of their NFKC normalization
/// - Constant-time hash comparison
///
/// ## Usage
///
/// ```dart
/// // Hash a password
/// final (hash, spec) = TomPasswordHasher.hashPassword('user-password');
/// // Store both hash and spec in your database
///
/// // Verify a password
/// final isValid = TomPasswordHasher.verifyPassword(
///   'user-password',
///   hash,
///   spec,
/// );
/// ```
///
/// ## Storage Format
///
/// The hash is stored as `salt$hash` where both are hex-encoded.
/// The spec is stored as
/// `Argon2;variant,version,iterations,memory,lanes,keyLength;encoding`; a spec
/// without the encoding segment was made by tom_crypto 1.6 or earlier and is
/// verified under the code-unit encoding it was made with.
library;

// =============================================================================
// Dart SDK Imports
// =============================================================================

import 'dart:convert';
import 'dart:typed_data';

// =============================================================================
// Package Imports
// =============================================================================

import 'package:pointycastle/export.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

// =============================================================================
// Relative Imports
// =============================================================================

import 'secure_bytes.dart';

// =============================================================================
// Password Hasher
// =============================================================================

/// The outcome of [TomPasswordHasher.verifyAndRehash]: whether the password
/// matched, and — when it did and the stored hash is out of date — the hash to
/// store in its place.
class TomPasswordVerification {
  /// Whether the password matched the stored hash.
  final bool verified;

  /// The new `salt$hash` value to store, or `null` when nothing is to be
  /// replaced (the password did not match, or the stored hash is current).
  final String? newHash;

  /// The specification [newHash] was made with; `null` exactly when [newHash]
  /// is.
  final String? newHashSpec;

  /// Creates a verification outcome.
  const TomPasswordVerification({
    required this.verified,
    this.newHash,
    this.newHashSpec,
  });

  /// Whether the caller should store [newHash] and [newHashSpec].
  bool get needsRehash => newHash != null;
}

/// Secure password hashing and verification using Argon2.
///
/// [TomPasswordHasher] provides static methods for hashing passwords and
/// verifying them against stored hashes. It uses the Argon2 algorithm with
/// configurable parameters.
///
/// ## Security Considerations
///
/// - Always store both the hash and specification together
/// - The specification allows future algorithm upgrades: [needsRehash] says
///   when a stored hash was made with anything but the current default, and
///   [verifyAndRehash] verifies and hands back its replacement in one step
/// - Hashes are compared in constant time
/// - Default parameters are tuned for security; adjust for your hardware
///
/// ## How the password becomes bytes
///
/// The password is normalized to Unicode NFKC and encoded as UTF-8
/// ([encodingUtf8Nfkc]), so every character counts in full and the same
/// password typed with composed or decomposed characters (`é` as one code
/// point or as `e` plus a combining accent) is one password. The encoding is
/// recorded as the specification's third segment.
///
/// A specification without that segment was made by tom_crypto 1.6 and
/// earlier, which took each UTF-16 code unit's low 8 bits
/// ([encodingLegacyCodeUnits]): every character above U+00FF lost its upper
/// bits, so two passwords differing only there hashed alike. Such hashes still
/// verify, under the encoding they were made with, and [needsRehash] answers
/// `true` for them, so they are replaced at the next successful sign-in.
///
/// ## Default Configuration
///
/// The default configuration uses:
/// - Argon2id variant (RFC 9106's recommendation for password hashing)
/// - Version 1.3
/// - 4 iterations
/// - 64 MB memory
/// - 4 parallel lanes
/// - 128-byte output
/// - UTF-8 of the NFKC-normalized password
///
/// ## Example
///
/// ```dart
/// // Hash a new password
/// final (hash, spec) = TomPasswordHasher.hashPassword('mySecurePassword123');
///
/// // Later, verify it, replacing the stored hash when it is out of date
/// final result = TomPasswordHasher.verifyAndRehash(
///   'mySecurePassword123',
///   hash,
///   spec,
/// );
/// if (result.verified) {
///   if (result.needsRehash) {
///     // store result.newHash and result.newHashSpec
///   }
/// }
/// ```
class TomPasswordHasher {
  // ---------------------------------------------------------------------------
  // Global Settings
  // ---------------------------------------------------------------------------

  /// Default salt length in bytes.
  ///
  /// A 16-byte (128-bit) salt is recommended minimum for security.
  static int globalSettingDefaultSaltLength = 16;

  /// The password encoding of every new hash: UTF-8 of the NFKC-normalized
  /// password. Recorded as the specification's third segment.
  static const String encodingUtf8Nfkc = 'utf8-nfkc';

  /// The encoding of a specification without a third segment: the low 8 bits
  /// of each UTF-16 code unit, as tom_crypto 1.6 and earlier hashed. Read only,
  /// to verify hashes made then; never used for a new hash.
  static const String encodingLegacyCodeUnits = 'codeunits';

  /// Default hash specification string.
  ///
  /// Format: `Argon2;variant,version,iterations,memory,lanes,keyLength;encoding`
  ///
  /// Default values:
  /// - Variant: 2id (Argon2id)
  /// - Version: 13 (v1.3)
  /// - Iterations: 4
  /// - Memory: 65536 KB (64 MB)
  /// - Lanes: 4 (parallelism)
  /// - Key Length: 128 bytes
  /// - Encoding: [encodingUtf8Nfkc]
  ///
  /// A hash made with any other specification is reported by [needsRehash].
  static String globalSettingDefaultHashSpec =
      'Argon2;2id,13,4,65536,4,128;$encodingUtf8Nfkc';

  // ---------------------------------------------------------------------------
  // Password Verification
  // ---------------------------------------------------------------------------

  /// Verifies a password against a stored hash.
  ///
  /// [password] is the plaintext password to verify.
  /// [dbHash] is the stored hash in format `salt$hash`.
  /// [dbHashSpec] is the hash specification used to create the hash.
  ///
  /// Returns true if the password matches, false otherwise. The comparison
  /// takes the same time however much of the hash matches.
  ///
  /// To also replace an out-of-date hash, use [verifyAndRehash].
  ///
  /// ## Example
  ///
  /// ```dart
  /// // Retrieve hash and spec from database
  /// final storedHash = user.passwordHash;
  /// final storedSpec = user.hashSpec;
  ///
  /// if (TomPasswordHasher.verifyPassword(inputPassword, storedHash, storedSpec)) {
  ///   // Password is correct
  /// }
  /// ```
  static bool verifyPassword(
    String password,
    String dbHash,
    String dbHashSpec,
  ) {
    final separator = dbHash.indexOf(r'$');
    if (separator < 0) return false;
    final salt = dbHash.substring(0, separator);
    final hash = dbHash.substring(separator + 1);
    final derived = _derive(password, dbHashSpec, salt);
    return constantTimeEquals(toHexString(derived), hash);
  }

  /// Verifies a password and, when it matches a hash made with anything but
  /// [globalSettingDefaultHashSpec], hashes it again with the default.
  ///
  /// The caller stores [TomPasswordVerification.newHash] and
  /// [TomPasswordVerification.newHashSpec] when
  /// [TomPasswordVerification.needsRehash] is true — at sign-in, the one moment
  /// the plaintext is at hand. That is how hashes made with older parameters or
  /// with the old code-unit encoding are replaced without a password reset.
  static TomPasswordVerification verifyAndRehash(
    String password,
    String dbHash,
    String dbHashSpec,
  ) {
    if (!verifyPassword(password, dbHash, dbHashSpec)) {
      return const TomPasswordVerification(verified: false);
    }
    if (!needsRehash(dbHashSpec)) {
      return const TomPasswordVerification(verified: true);
    }
    final (newHash, newSpec) = hashPassword(password);
    return TomPasswordVerification(
      verified: true,
      newHash: newHash,
      newHashSpec: newSpec,
    );
  }

  /// Whether a hash made with [dbHashSpec] should be replaced: true for every
  /// specification other than [globalSettingDefaultHashSpec] — other Argon2
  /// parameters, or the old code-unit encoding.
  static bool needsRehash(String dbHashSpec) =>
      dbHashSpec.trim() != globalSettingDefaultHashSpec;

  // ---------------------------------------------------------------------------
  // Password Hashing
  // ---------------------------------------------------------------------------

  /// Hashes a password using the default configuration.
  ///
  /// [password] is the plaintext password to hash.
  ///
  /// Returns a tuple of (hash, specification):
  /// - `hash`: The salt and hash in format `salt$hash` (hex-encoded)
  /// - `specification`: The algorithm specification for verification
  ///
  /// Both values should be stored together in the database.
  ///
  /// ## Example
  ///
  /// ```dart
  /// final (hash, spec) = TomPasswordHasher.hashPassword('userPassword123');
  /// // Store in database:
  /// // user.passwordHash = hash;
  /// // user.hashSpec = spec;
  /// ```
  static (String, String) hashPassword(String password) {
    final salt = generateSalt(globalSettingDefaultSaltLength);
    final spec = globalSettingDefaultHashSpec;
    final derived = _derive(password, spec, salt);
    return ('$salt\$${toHexString(derived)}', spec);
  }

  // ---------------------------------------------------------------------------
  // Password Encoding
  // ---------------------------------------------------------------------------

  /// The bytes [password] is hashed as under [specification]'s encoding.
  ///
  /// [encodingUtf8Nfkc]: UTF-8 of the NFKC-normalized password.
  /// [encodingLegacyCodeUnits] (a specification without an encoding segment):
  /// the low 8 bits of each UTF-16 code unit, which is how the hashes of
  /// tom_crypto 1.6 and earlier were made.
  ///
  /// Throws [Exception] for an encoding this version does not know: a hash it
  /// cannot reproduce must not be reported as a wrong password.
  static Uint8List passwordBytes(String password, String specification) {
    final encoding = encodingOf(specification);
    switch (encoding) {
      case encodingUtf8Nfkc:
        return Uint8List.fromList(utf8.encode(unorm.nfkc(password)));
      case encodingLegacyCodeUnits:
        // Uint8List truncates each code unit to its low 8 bits — the defect
        // this encoding exists to keep verifying, never to make a new hash.
        return Uint8List.fromList(password.codeUnits);
      default:
        throw Exception(
          'Unknown password encoding "$encoding" in hash spec $specification',
        );
    }
  }

  /// The password encoding [specification] names: its third `;` segment, or
  /// [encodingLegacyCodeUnits] when it has none.
  static String encodingOf(String specification) {
    final parts = specification.trim().split(';');
    return parts.length < 3 ? encodingLegacyCodeUnits : parts[2].trim();
  }

  static Uint8List _derive(String password, String specification, String salt) {
    final derivator = buildKeyDerivator(specification, salt);
    final derived = Uint8List(derivator.keySize);
    derivator.deriveKey(passwordBytes(password, specification), 0, derived, 0);
    return derived;
  }

  /// Compares two strings in time that depends on their length only, never on
  /// how many leading characters agree — so a hash comparison does not tell an
  /// attacker how close a guess came. The length is not hidden: a hash's
  /// length is part of its specification.
  static bool constantTimeEquals(String a, String b) {
    final left = utf8.encode(a);
    final right = utf8.encode(b);
    if (left.length != right.length) return false;
    var difference = 0;
    for (var i = 0; i < left.length; i++) {
      difference |= left[i] ^ right[i];
    }
    return difference == 0;
  }

  // ---------------------------------------------------------------------------
  // Salt Generation
  // ---------------------------------------------------------------------------

  /// Generates a cryptographically secure random salt.
  ///
  /// [length] is the number of random bytes to generate.
  ///
  /// Returns a hex-encoded string of the salt.
  ///
  /// Uses [TomSecureBytes] for cryptographically strong randomness.
  static String generateSalt(int length) =>
      toHexString(TomSecureBytes.generate(length));

  // ---------------------------------------------------------------------------
  // Key Derivation
  // ---------------------------------------------------------------------------

  /// Builds a key derivator from a specification string.
  ///
  /// [specs] is the algorithm specification (e.g., "Argon2;2i,13,4,65536,4,128").
  /// [salt] is the hex-encoded salt to use (generates new salt if null).
  ///
  /// Returns an initialized [KeyDerivator] ready for password hashing.
  ///
  /// Throws [Exception] if the specification is invalid or unsupported.
  static KeyDerivator buildKeyDerivator([String? specs, String? salt]) {
    String specification = specs ?? globalSettingDefaultHashSpec;
    String saltHexString = salt ?? generateSalt(globalSettingDefaultSaltLength);
    var specParts = specification.split(";");
    if (specParts[0] == "Argon2") {
      var params = makeArgon2Params(specParts[1], saltHexString);
      KeyDerivator result = Argon2BytesGenerator();
      result.init(params);
      return result;
    }
    throw Exception("Invalid key derivator spec $specification");
  }

  /// Creates Argon2 parameters from a specification string.
  ///
  /// [specification] is the parameter string in format:
  /// `variant,version,iterations,memory,lanes,keyLength`
  ///
  /// [saltHexString] is the hex-encoded salt.
  ///
  /// Supported variants:
  /// - `2i`: Argon2i (data-independent)
  /// - `2d`: Argon2d (data-dependent, faster but less secure)
  /// - `2id`: Argon2id (hybrid, RFC 9106's recommendation for passwords)
  ///
  /// Supported versions:
  /// - `13`: Version 1.3 (current)
  /// - `10`: Version 1.0 (legacy)
  static Argon2Parameters makeArgon2Params(
    String specification,
    String saltHexString,
  ) {
    var saltBytes = toUint8List(saltHexString);

    var parts = specification.split(",");

    // An unknown variant or version is refused rather than read as 0, which
    // pointycastle takes for Argon2d / version 1.0: a hash would silently be
    // made or checked with parameters nobody chose.
    final algoType = switch (parts[0].trim()) {
      '2i' => Argon2Parameters.ARGON2_i,
      '2d' => Argon2Parameters.ARGON2_d,
      '2id' => Argon2Parameters.ARGON2_id,
      final other => throw Exception('Unknown Argon2 variant "$other"'),
    };
    final algoVersion = switch (parts[1].trim()) {
      '13' => Argon2Parameters.ARGON2_VERSION_13,
      '10' => Argon2Parameters.ARGON2_VERSION_10,
      final other => throw Exception('Unknown Argon2 version "$other"'),
    };

    return Argon2Parameters(
      algoType,
      saltBytes,
      version: algoVersion,
      iterations: int.parse(parts[2]),
      memory: int.parse(parts[3]),
      lanes: int.parse(parts[4]),
      desiredKeyLength: int.parse(parts[5]),
    );
  }

  /// Converts Argon2 parameters back to a specification string.
  ///
  /// [params] is the Argon2Parameters object to convert.
  ///
  /// Returns a tuple of (specification, salt) both as strings.
  ///
  /// This is useful for storing the parameters alongside the hash
  /// for future verification.
  static (String, String) parameterString(Argon2Parameters params) {
    final variant = switch (params.type) {
      Argon2Parameters.ARGON2_d => '2d',
      Argon2Parameters.ARGON2_id => '2id',
      _ => '2i',
    };
    final version = params.version == Argon2Parameters.ARGON2_VERSION_10
        ? '10'
        : '13';
    final specification = [
      variant,
      version,
      params.iterations,
      params.memory,
      params.lanes,
      params.desiredKeyLength,
    ].join(',');
    return (specification, toHexString(params.salt));
  }

  // ---------------------------------------------------------------------------
  // Hex Encoding Utilities
  // ---------------------------------------------------------------------------

  /// Converts a byte list to a hex-encoded string.
  ///
  /// [list] is the byte array to convert.
  ///
  /// Returns a lowercase hex string (e.g., "0a1b2c3d").
  static String toHexString(Uint8List list) {
    StringBuffer b = StringBuffer();
    for (var byte in list) {
      if (byte < 16) {
        b.write("0${byte.toRadixString(16)}");
      } else {
        b.write(byte.toRadixString(16));
      }
    }
    var result = b.toString();
    return result;
  }

  /// Converts a hex-encoded string to a byte list.
  ///
  /// [hexString] is the hex string to convert (must have even length).
  ///
  /// Returns a [Uint8List] of the decoded bytes.
  static Uint8List toUint8List(String hexString) {
    var result = Uint8List(hexString.length ~/ 2);
    for (int i = 0; i < result.length; i++) {
      result[i] = int.parse(hexString.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return result;
  }
}
