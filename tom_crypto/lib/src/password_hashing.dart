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
import 'package:tom_basics/tom_basics.dart' show TomBaseException;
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
/// - 2 iterations
/// - 64 MiB memory
/// - 1 lane
/// - 32-byte output
/// - UTF-8 of the NFKC-normalized password, peppered when
///   [TomPasswordPeppers] holds a current key
///
/// ## Native Argon2
///
/// [globalSettingArgon2Engine] computes Argon2 natively when a server installs
/// one (package `tom_core_native_crypto`): about 60 ms per verification of the
/// default instead of about 600 ms in Dart. Parameters the engine cannot
/// compute — more than one lane, for libsodium — are computed in Dart, and the
/// bytes are the same either way, so every stored hash keeps verifying.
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
  /// - Iterations: 2
  /// - Memory: 65536 KiB (64 MiB) — above OWASP's minimum of 19 MiB
  /// - Lanes: 1 — a native engine ([globalSettingArgon2Engine], libsodium)
  ///   computes one lane only, and the pure-Dart path computes lanes one after
  ///   another, so more lanes buy no speed in either
  /// - Key Length: 32 bytes
  /// - Encoding: [encodingUtf8Nfkc]
  ///
  /// With a native engine one verification takes about 60 ms on an Apple
  /// Silicon core, inside the 50–100 ms band a sign-in can spend; in pure Dart
  /// about ten times that.
  ///
  /// New hashes are made with [currentHashSpec] — this, plus the current
  /// pepper version when [TomPasswordPeppers] has one — and a hash made with
  /// any other specification is reported by [needsRehash].
  static String globalSettingDefaultHashSpec =
      'Argon2;2id,13,2,65536,1,32;$encodingUtf8Nfkc';

  /// The engine that computes Argon2 natively, or `null` for the pure-Dart
  /// implementation alone.
  ///
  /// Installed by a server that can load a native library (package
  /// `tom_core_native_crypto`, `TomNativeCrypto.install()`). An engine answers
  /// `null` for parameters it cannot compute — libsodium computes one lane
  /// only — and those are computed in Dart, so every stored hash keeps
  /// verifying whatever is installed. The result is the same bytes either way.
  static TomArgon2Engine? globalSettingArgon2Engine;

  /// The specification a new hash is made with: [globalSettingDefaultHashSpec]
  /// and, when [TomPasswordPeppers] has a current version, `;pepper=<version>`.
  static String get currentHashSpec {
    final pepper = TomPasswordPeppers.currentVersion;
    return pepper == null
        ? globalSettingDefaultHashSpec
        : '$globalSettingDefaultHashSpec;$pepperOption=$pepper';
  }

  /// The name of the specification option that records the pepper version a
  /// hash was made with: `;pepper=<version>` after the encoding.
  static const String pepperOption = 'pepper';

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
  /// [currentHashSpec], hashes it again with it.
  ///
  /// The caller stores [TomPasswordVerification.newHash] and
  /// [TomPasswordVerification.newHashSpec] when
  /// [TomPasswordVerification.needsRehash] is true — at sign-in, the one moment
  /// the plaintext is at hand. That is how hashes made with older parameters,
  /// with the old code-unit encoding or under an earlier pepper version are
  /// replaced without a password reset.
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
  /// specification other than [currentHashSpec] — other Argon2 parameters,
  /// the old code-unit encoding, or another pepper version (or none where one
  /// is current).
  static bool needsRehash(String dbHashSpec) =>
      dbHashSpec.trim() != currentHashSpec;

  // ---------------------------------------------------------------------------
  // Password Hashing
  // ---------------------------------------------------------------------------

  /// Hashes a password with [currentHashSpec].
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
    final spec = currentHashSpec;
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
  /// When the specification names a pepper version (`;pepper=<version>`),
  /// the encoded bytes are replaced by HMAC-SHA256 under that version's key
  /// from [TomPasswordPeppers]: a pepper is a secret the database does not
  /// hold, so a stolen table of hashes cannot be guessed against without it.
  ///
  /// Throws [Exception] for an encoding this version does not know, and
  /// [TomPasswordHashException] (`password.error.unknown_pepper_version`) for
  /// a pepper version [TomPasswordPeppers] has no key for: a hash it cannot
  /// reproduce must not be reported as a wrong password.
  static Uint8List passwordBytes(String password, String specification) {
    final encoded = _encoded(password, specification);
    final pepper = pepperVersionOf(specification);
    return pepper == null ? encoded : TomPasswordPeppers.apply(pepper, encoded);
  }

  static Uint8List _encoded(String password, String specification) {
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

  /// The pepper version [specification] records (`;pepper=<version>` after
  /// the encoding), or `null` for a hash made without a pepper.
  static int? pepperVersionOf(String specification) {
    final parts = specification.trim().split(';');
    for (final option in parts.skip(3)) {
      final separator = option.indexOf('=');
      if (separator < 0) continue;
      if (option.substring(0, separator).trim() != pepperOption) continue;
      final version = int.tryParse(option.substring(separator + 1).trim());
      if (version == null) {
        throw TomPasswordHashException(
          'password.error.malformed_spec',
          'The pepper option of hash spec $specification is not a number.',
          parameters: {'spec': specification},
        );
      }
      return version;
    }
    return null;
  }

  static Uint8List _derive(String password, String specification, String salt) {
    final params = makeArgon2Params(specification.trim().split(';')[1], salt);
    final bytes = passwordBytes(password, specification);
    final native = globalSettingArgon2Engine?.derive(
      TomArgon2Request(
        variant: switch (params.type) {
          Argon2Parameters.ARGON2_d => TomArgon2Variant.argon2d,
          Argon2Parameters.ARGON2_i => TomArgon2Variant.argon2i,
          _ => TomArgon2Variant.argon2id,
        },
        version: params.version,
        iterations: params.iterations,
        memoryKiB: params.memory,
        lanes: params.lanes,
        keyLength: params.desiredKeyLength,
        salt: params.salt,
        password: bytes,
      ),
    );
    if (native != null) return native;
    final derivator = buildKeyDerivator(specification, salt);
    final derived = Uint8List(derivator.keySize);
    derivator.deriveKey(bytes, 0, derived, 0);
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

// =============================================================================
// Native Argon2
// =============================================================================

/// The Argon2 variants a [TomArgon2Request] names.
enum TomArgon2Variant {
  /// Argon2d: data-dependent memory access.
  argon2d,

  /// Argon2i: data-independent memory access.
  argon2i,

  /// Argon2id: the hybrid RFC 9106 recommends for passwords.
  argon2id,
}

/// One Argon2 computation, as [TomPasswordHasher] asks a [TomArgon2Engine]
/// for it: every parameter a hash specification states, the salt, and the
/// password bytes already encoded (and peppered).
class TomArgon2Request {
  /// The variant.
  final TomArgon2Variant variant;

  /// The Argon2 version: `0x13` (1.3) or `0x10` (1.0).
  final int version;

  /// The number of passes over memory (`t`).
  final int iterations;

  /// The memory, in KiB (`m`).
  final int memoryKiB;

  /// The number of lanes (`p`).
  final int lanes;

  /// The length of the derived key, in bytes.
  final int keyLength;

  /// The salt.
  final Uint8List salt;

  /// The password bytes.
  final Uint8List password;

  /// Describes one computation.
  const TomArgon2Request({
    required this.variant,
    required this.version,
    required this.iterations,
    required this.memoryKiB,
    required this.lanes,
    required this.keyLength,
    required this.salt,
    required this.password,
  });
}

/// Computes Argon2 natively for [TomPasswordHasher]
/// ([TomPasswordHasher.globalSettingArgon2Engine]).
abstract class TomArgon2Engine {
  /// The derived key for [request], or `null` when this engine cannot compute
  /// it (another lane count, version or salt length than it supports); the
  /// hasher then computes it in Dart. The bytes must equal what the Argon2
  /// reference implementation derives for the same parameters.
  Uint8List? derive(TomArgon2Request request);
}

// =============================================================================
// Peppers
// =============================================================================

/// The pepper keys [TomPasswordHasher] mixes into a password before hashing,
/// by version.
///
/// A hash records the version it was made with (`;pepper=<version>`), so a
/// key can be rotated: install the new key as current, keep the old ones, and
/// every hash made under an old version still verifies — under its own key —
/// and is rehashed under the current one at its next sign-in
/// ([TomPasswordHasher.needsRehash]). A key may be removed once no stored hash
/// names its version.
///
/// A server installs the keys from its configuration (tom_core_server's
/// `passwordPeppers` and `passwordPepperVersion`); nothing is installed by
/// default, and then no hash is peppered.
abstract final class TomPasswordPeppers {
  static Map<int, Uint8List> _keys = const {};
  static int? _current;

  /// The version new hashes are made with, or `null` when none is installed.
  static int? get currentVersion => _current;

  /// The installed versions.
  static Iterable<int> get versions => _keys.keys;

  /// Installs [keys] (version → key bytes) and the [current] version new
  /// hashes are made with.
  ///
  /// Throws [TomPasswordHashException] (`password.error.unknown_pepper_version`)
  /// when [current] has no key, and (`password.error.empty_pepper`) for an
  /// empty key.
  static void install(Map<int, List<int>> keys, {required int current}) {
    for (final MapEntry(key: version, value: key) in keys.entries) {
      if (key.isEmpty) {
        throw TomPasswordHashException(
          'password.error.empty_pepper',
          'Pepper version $version has an empty key.',
          parameters: {'version': '$version'},
        );
      }
    }
    if (!keys.containsKey(current)) {
      throw TomPasswordHashException(
        'password.error.unknown_pepper_version',
        'The current pepper version $current has no key.',
        parameters: {'version': '$current'},
      );
    }
    _keys = {
      for (final MapEntry(key: version, value: key) in keys.entries)
        version: Uint8List.fromList(key),
    };
    _current = current;
  }

  /// Removes every key; new hashes are made without a pepper.
  static void clear() {
    _keys = const {};
    _current = null;
  }

  /// HMAC-SHA256 of [password] under the key of [version].
  ///
  /// Throws [TomPasswordHashException] (`password.error.unknown_pepper_version`)
  /// when no key of [version] is installed.
  static Uint8List apply(int version, Uint8List password) {
    final key = _keys[version];
    if (key == null) {
      throw TomPasswordHashException(
        'password.error.unknown_pepper_version',
        'A password hash was made with pepper version $version, and no key of '
            'that version is installed.',
        parameters: {'version': '$version'},
      );
    }
    final mac = HMac(SHA256Digest(), 64)..init(KeyParameter(key));
    return mac.process(password);
  }
}

/// A password hash that cannot be computed: an unknown pepper version, an
/// empty pepper key, a malformed specification.
class TomPasswordHashException extends TomBaseException {
  /// Creates the exception with a message [key] and [defaultUserMessage].
  TomPasswordHashException(
    super.key,
    super.defaultUserMessage, {
    super.parameters,
    super.stack,
    super.rootException,
    super.uuid,
  });
}
