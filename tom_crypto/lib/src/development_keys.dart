/// The development keys of this user and machine: generated at the first
/// development fallback, kept in a file only the user can read, shared by
/// every development server of the user.
library;

import 'dart:convert';
import 'dart:math';

import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart' as jwt;
import 'package:pointycastle/asymmetric/api.dart';

import 'development_keys_exception.dart';
import 'development_keys_store_stub.dart'
    if (dart.library.io) 'development_keys_store_io.dart';
import 'rsa_tools.dart';

export 'development_keys_exception.dart';

/// The keys a development fallback signs and encrypts with: an HS256 secret
/// and an RSA pair, generated per user and machine.
///
/// Nothing useful is committed: the first time a process of this user needs a
/// development key ([current]) the set is generated with a secure random
/// source and written to [fileName] in [directory] — `~/.tom/dev_keys/` by
/// default (`%USERPROFILE%\.tom\dev_keys\` on Windows), the folder owner-only
/// (700) with a `.gitignore` ignoring everything, the file owner-only (600).
/// Every later process of the user reads that file, so two development
/// servers of one machine — the advanced sample's auth server signing, its
/// app server verifying — agree without configuration, and every machine has
/// keys of its own.
///
/// They are still development keys: tom_crypto refuses them outside a
/// development or test runtime and outside development mode, like any
/// fallback (`TomJwtConfiguration.isDummy`). On the web there is no file
/// system, so there are no development keys ([TomDevelopmentKeysException],
/// `development_keys.unavailable`): configure real keys.
///
/// Tests that need fixed keys use keys of their own (tom_core_test_support's
/// `TomTestKeys`), never these.
final class TomDevelopmentKeys {
  TomDevelopmentKeys._(this.hmacSecret, this.rsaPrivateKey, this.rsaPublicKey);

  /// The HS256 secret: 32 random bytes, base64url.
  final String hmacSecret;

  /// The RSA private key (2048 bits).
  final RSAPrivateKey rsaPrivateKey;

  /// The RSA public key of [rsaPrivateKey].
  final RSAPublicKey rsaPublicKey;

  /// [hmacSecret] as a `dart_jsonwebtoken` key.
  jwt.SecretKey get hmacKey => jwt.SecretKey(hmacSecret);

  /// The file of the JWT keys in [directory].
  static const String fileName = 'jwt_keys.json';

  /// The format the file is written in; a file of another format is refused
  /// ([TomDevelopmentKeysException.unreadable]).
  static const int format = 1;

  /// The folder the development keys live in, replacing the default
  /// `~/.tom/dev_keys/` — for a test that must not touch the user's home.
  static String? globalSettingDirectory;

  /// The folder the development keys live in: [globalSettingDirectory], else
  /// `~/.tom/dev_keys/`; null when the process has no home directory (or runs
  /// on the web).
  static String? get directory =>
      globalSettingDirectory ?? tomDefaultDevelopmentKeysDirectory();

  static TomDevelopmentKeys? _current;
  static bool _lookedForExisting = false;

  /// This user's development keys, read from the file or generated into it
  /// on first use (an RSA generation, a second or two).
  ///
  /// Throws [TomDevelopmentKeysException] when there is nowhere to keep them
  /// or the file is not a development keys file.
  static TomDevelopmentKeys get current {
    final cached = _current;
    if (cached != null) return cached;
    final dir = directory;
    if (dir == null) {
      throw TomDevelopmentKeysException(
        TomDevelopmentKeysException.unavailable,
        'There is no home directory to keep the development keys in. Set '
        'HOME, or configure real keys.',
      );
    }
    final content = tomReadOrCreateDevelopmentFile(dir, fileName, _generate);
    return _current = _parse(content, dir);
  }

  /// This user's development keys when they were generated already, else
  /// null — never generates. What [isDevelopmentKey] compares with, so a
  /// production process does not create keys to find out it holds none.
  static TomDevelopmentKeys? get existing {
    if (_current != null || _lookedForExisting) return _current;
    _lookedForExisting = true;
    final dir = directory;
    if (dir == null) return null;
    try {
      final content = tomReadExistingDevelopmentFile(dir, fileName);
      if (content == null) return null;
      return _current = _parse(content, dir);
    } on TomDevelopmentKeysException {
      return null;
    }
  }

  /// Whether [key] is one of this user's development keys — the HS256 secret,
  /// or the modulus of the RSA pair, however the key is wrapped (a
  /// `dart_jsonwebtoken` key or a pointycastle one). False when no development
  /// keys were generated on this machine.
  static bool isDevelopmentKey(Object? key) {
    if (key == null) return false;
    final keys = existing;
    if (keys == null) return false;
    final modulus = keys.rsaPrivateKey.modulus;
    return switch (key) {
      jwt.SecretKey(:final key) => key == keys.hmacSecret,
      jwt.RSAPrivateKey(:final key) => key.modulus == modulus,
      jwt.RSAPublicKey(:final key) => key.modulus == modulus,
      RSAPrivateKey(modulus: final m?) => m == modulus,
      RSAPublicKey(modulus: final m?) => m == modulus,
      _ => false,
    };
  }

  /// Forgets the keys read in this process, so the next use reads the file
  /// again (a test that changed [globalSettingDirectory]).
  static void reset() {
    _current = null;
    _lookedForExisting = false;
  }

  /// Reads [name] in [directory] when it exists, else writes what [create]
  /// makes, owner-only, as [current] does for the JWT keys — the store other
  /// development material (tom_core_server's TLS pair) shares.
  ///
  /// Throws [TomDevelopmentKeysException] when there is no [directory].
  static String readOrCreate(String name, String Function() create) {
    final dir = directory;
    if (dir == null) {
      throw TomDevelopmentKeysException(
        TomDevelopmentKeysException.unavailable,
        'There is no home directory to keep development material in. Set '
        'HOME, or configure real material.',
      );
    }
    return tomReadOrCreateDevelopmentFile(dir, name, create);
  }

  static String _generate() {
    final random = Random.secure();
    final secret = base64Url
        .encode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final pair = getRsaKeyPair(RsaKeyHelper.getSecureRandom());
    final private = pair.privateKey as RSAPrivateKey;
    return const JsonEncoder.withIndent('  ').convert({
      'format': format,
      'generator': 'tom_crypto TomDevelopmentKeys',
      'hmacSecret': secret,
      'rsaPrivateKey': RsaKeyHelper.encodePrivateKeyToPemPKCS1(private),
    });
  }

  static TomDevelopmentKeys _parse(String content, String dir) {
    try {
      final json = jsonDecode(content) as Map<String, dynamic>;
      if (json['format'] != format) throw const FormatException('format');
      final private = RsaKeyHelper.parsePrivateKeyFromPem(
        json['rsaPrivateKey'] as String,
      );
      final public = RSAPublicKey(private.modulus!, private.publicExponent!);
      return TomDevelopmentKeys._(
        json['hmacSecret'] as String,
        private,
        public,
      );
    } on Object catch (e) {
      throw TomDevelopmentKeysException(
        TomDevelopmentKeysException.unreadable,
        'The development keys file $fileName in $dir is not one this version '
        'reads. Delete it to generate a new set.',
        parameters: {'directory': dir},
        rootException: e,
      );
    }
  }
}
