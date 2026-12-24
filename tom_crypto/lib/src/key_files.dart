/// Opening a passphrase-protected key file in memory: an encrypted PKCS #8
/// key (`-----BEGIN ENCRYPTED PRIVATE KEY-----` or DER) or a PKCS #12 file
/// (`.p12`, `.pfx`). The passphrase is used once and wiped; the key comes back
/// as a [TomProtectedValue] holding its PKCS #8 `PrivateKeyInfo`.
///
/// [TomKeyFiles.openKey] also opens an uploaded secret key: the secret key of
/// a PKCS #12 file (a `secretBag`, as Java's keystore writes it), a JSON Web
/// Key of type `oct`, or the raw bytes of an AES key.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:tom_basics/tom_basics.dart';

import 'constant_time.dart';
import 'protected_value.dart';

/// A key file could not be opened; the key says which.
///
/// | Key | Raised when |
/// | --- | --- |
/// | `crypto.key_file.malformed` | The bytes are no encrypted PKCS #8 key or PKCS #12 file. |
/// | `crypto.key_file.not_encrypted` | A PKCS #8 key that is not encrypted: an upload is protected by its passphrase. |
/// | `crypto.key_file.unsupported_algorithm` | An encryption, key-derivation or MAC algorithm outside the supported set. |
/// | `crypto.key_file.wrong_passphrase` | The passphrase does not open the file (the PKCS #12 MAC fails, or the decrypted key is no key). |
/// | `crypto.key_file.no_key` | A PKCS #12 file that holds no private key ([TomKeyFiles.openKey]: no key at all). |
/// | `crypto.key_file.several_keys` | A PKCS #12 file that holds more than one private key ([TomKeyFiles.openKey]: more than one key). |
/// | `crypto.key_file.passphrase_required` | [TomKeyFiles.openKey] was given an encrypted PKCS #8 key or a PKCS #12 file and no passphrase. |
/// | `crypto.key_file.unsupported_key` | [TomKeyFiles.openKey] was given a JSON Web Key that is no `oct` key with its `k`. |
class TomKeyFileException extends TomBaseException {
  /// A failure keyed [key].
  TomKeyFileException(super.key, super.defaultUserMessage, {super.parameters});
}

/// What kind of key a file held ([TomKeyFiles.openKey]).
enum TomKeyFileKind {
  /// An RSA or EC private key: its PKCS #8 `PrivateKeyInfo`.
  privateKey,

  /// A secret (symmetric) key: its raw bytes.
  secretKey,
}

/// A key [TomKeyFiles.openKey] opened: the [key] and its [kind].
final class TomOpenedKey {
  /// [key] of [kind].
  const TomOpenedKey(this.key, this.kind);

  /// The key: a PKCS #8 `PrivateKeyInfo` for [TomKeyFileKind.privateKey],
  /// the raw key bytes for [TomKeyFileKind.secretKey]. The caller disposes
  /// it.
  final TomProtectedValue key;

  /// What kind of key it is.
  final TomKeyFileKind kind;
}

/// Opens passphrase-protected key files.
///
/// Supported: PBES2 with PBKDF2 (HMAC-SHA-1, -224, -256, -384, -512) and
/// AES-128/192/256-CBC or DES-EDE3-CBC — what OpenSSL writes by default —;
/// the PKCS #12 password-based encryption `pbeWithSHAAnd3-KeyTripleDES-CBC`,
/// `pbeWithSHAAnd128BitRC2-CBC` and `pbeWithSHAAnd40BitRC2-CBC` of older
/// files; a PKCS #12 MAC with SHA-1, SHA-256, SHA-384 or SHA-512. scrypt is
/// not supported.
///
/// Every call consumes the passphrase: it is revealed once, used, and the
/// [TomProtectedValue] is disposed, so it is never stored. The decrypted key
/// is handed back as a [TomProtectedValue] and the intermediate buffers are
/// zeroed.
abstract final class TomKeyFiles {
  /// The PKCS #8 `PrivateKeyInfo` an encrypted PKCS #8 key holds: PEM
  /// (`ENCRYPTED PRIVATE KEY`) or DER [file], opened with [passphrase].
  static TomProtectedValue openPkcs8(
    List<int> file,
    TomProtectedValue passphrase,
  ) {
    try {
      final der = _derOf(file, 'ENCRYPTED PRIVATE KEY');
      return passphrase.withRevealed(
        (password) => TomProtectedValue.fromBytes(
          _decryptPrivateKeyInfo(_Der.parse(der), password),
        ),
      );
    } on TomKeyFileException {
      rethrow;
    } on Error {
      // Why: a structure that parses as DER but not as the file's ASN.1
      // reaches a missing child or a wrong type; that is a malformed file.
      throw _malformed();
    } finally {
      passphrase.dispose();
    }
  }

  /// The PKCS #8 `PrivateKeyInfo` of the one private key a PKCS #12 [file]
  /// holds, opened with [passphrase]; the file's MAC, when it has one, is
  /// checked first.
  static TomProtectedValue openPkcs12(
    List<int> file,
    TomProtectedValue passphrase,
  ) {
    try {
      return passphrase.withRevealed(
        (password) => TomProtectedValue.fromBytes(
          _openPfx(Uint8List.fromList(file), password),
        ),
      );
    } on TomKeyFileException {
      rethrow;
    } on Error {
      // Why: as in openPkcs8, a DER structure that is no PFX.
      throw _malformed();
    } finally {
      passphrase.dispose();
    }
  }

  /// The PKCS #8 key a file holds, whichever of the two forms it is: PEM
  /// `ENCRYPTED PRIVATE KEY`, or DER of either.
  static TomProtectedValue open(List<int> file, TomProtectedValue passphrase) {
    final text = _asciiOrNull(file);
    if (text != null && text.contains('-----BEGIN ENCRYPTED PRIVATE KEY')) {
      return openPkcs8(file, passphrase);
    }
    if (text != null && text.contains('-----BEGIN PRIVATE KEY')) {
      passphrase.dispose();
      throw _notEncrypted();
    }
    final Uint8List bytes = Uint8List.fromList(file);
    final _Der root;
    try {
      root = _Der.parse(bytes);
    } on TomKeyFileException {
      passphrase.dispose();
      rethrow;
    }
    // A PFX starts with its version, INTEGER 3; a plain PrivateKeyInfo with
    // its version 0 or 1; an EncryptedPrivateKeyInfo with its
    // AlgorithmIdentifier.
    if (root.children.isNotEmpty && root.children.first.tag == 0x02) {
      if (root.children.first.integer == 3) {
        return openPkcs12(bytes, passphrase);
      }
      passphrase.dispose();
      throw _notEncrypted();
    }
    return openPkcs8(bytes, passphrase);
  }

  /// The one key an uploaded [file] holds, private or secret:
  ///
  /// - a PKCS #12 file (with [passphrase]) holding one private key or one
  ///   secret key — a `secretBag` whose value is a PKCS #8 shrouded key bag
  ///   (or a plain key bag) around `SEQUENCE { INTEGER 0,
  ///   AlgorithmIdentifier, OCTET STRING key }`, which is how Java's PKCS #12
  ///   keystore stores a `SecretKey`;
  /// - an encrypted PKCS #8 key (with [passphrase]), PEM or DER: a private
  ///   key;
  /// - a JSON Web Key `{"kty": "oct", "k": ...}`: a secret key;
  /// - 16, 24 or 32 raw bytes (no PKCS #8 or PKCS #12 file is that short): a
  ///   secret key.
  ///
  /// [passphrase], when given, is consumed whatever the form. Throws
  /// [TomKeyFileException] — besides the keys of [open],
  /// `crypto.key_file.passphrase_required` and
  /// `crypto.key_file.unsupported_key`.
  static TomOpenedKey openKey(List<int> file, [TomProtectedValue? passphrase]) {
    final bytes = Uint8List.fromList(file);
    try {
      if (bytes.length == 16 || bytes.length == 24 || bytes.length == 32) {
        return TomOpenedKey(
          TomProtectedValue.fromBytes(bytes),
          TomKeyFileKind.secretKey,
        );
      }
      final text = _asciiOrNull(bytes);
      if (text != null && text.trimLeft().startsWith('{')) {
        try {
          return TomOpenedKey(_jwkSecret(text), TomKeyFileKind.secretKey);
        } finally {
          bytes.fillRange(0, bytes.length, 0);
        }
      }
      final _Der root = _Der.parse(
        text != null && text.contains('-----BEGIN')
            ? _derOf(bytes, 'ENCRYPTED PRIVATE KEY')
            : bytes,
      );
      final pfx =
          root.children.isNotEmpty &&
          root.children.first.tag == 0x02 &&
          root.children.first.integer == 3;
      if (passphrase == null) throw _passphraseRequired();
      if (!pfx) {
        return TomOpenedKey(
          openPkcs8(bytes, passphrase),
          TomKeyFileKind.privateKey,
        );
      }
      return passphrase.withRevealed((password) {
        final (private, secret) = _openPfxKeys(bytes, password);
        final all = [...private, ...secret];
        if (all.length != 1) {
          for (final key in all) {
            key.fillRange(0, key.length, 0);
          }
          throw all.isEmpty
              ? TomKeyFileException(
                  'crypto.key_file.no_key',
                  'The PKCS #12 file holds no key.',
                )
              : TomKeyFileException(
                  'crypto.key_file.several_keys',
                  'The PKCS #12 file holds ${all.length} keys; one is '
                      'expected.',
                );
        }
        return TomOpenedKey(
          TomProtectedValue.fromBytes(all.single),
          private.isEmpty
              ? TomKeyFileKind.secretKey
              : TomKeyFileKind.privateKey,
        );
      });
    } on TomKeyFileException {
      rethrow;
    } on Error {
      // Why: as in openPkcs8, a DER structure that is no key file.
      throw _malformed();
    } finally {
      passphrase?.dispose();
    }
  }

  /// The secret key of the JSON Web Key [text]; refuses another kind.
  static TomProtectedValue _jwkSecret(String text) {
    final Object? json;
    try {
      json = jsonDecode(text);
    } on FormatException {
      throw _malformed();
    }
    final k = json is Map ? json['k'] : null;
    if (json is! Map || json['kty'] != 'oct' || k is! String || k.isEmpty) {
      throw TomKeyFileException(
        'crypto.key_file.unsupported_key',
        'The JSON Web Key is no secret (`oct`) key with its `k`.',
      );
    }
    try {
      return TomProtectedValue.fromBytes(
        base64Url.decode(base64Url.normalize(k)),
      );
    } on FormatException {
      throw _malformed();
    }
  }

  // --- PKCS #8 ---------------------------------------------------------

  static Uint8List _decryptPrivateKeyInfo(_Der info, Uint8List password) {
    if (info.tag != 0x30 || info.children.length != 2) {
      if (info.tag == 0x30 &&
          info.children.isNotEmpty &&
          info.children.first.tag == 0x02) {
        throw _notEncrypted();
      }
      throw _malformed();
    }
    final plain = _decrypt(info.children[0], info.children[1].octets, password);
    _requirePrivateKeyInfo(plain);
    return plain;
  }

  static void _requirePrivateKeyInfo(Uint8List der) {
    try {
      final key = _Der.parse(der);
      if (key.tag != 0x30 ||
          key.children.length < 3 ||
          key.children[0].tag != 0x02 ||
          key.children[1].tag != 0x30 ||
          key.children[2].tag != 0x04) {
        throw _wrongPassphrase();
      }
    } on TomKeyFileException {
      der.fillRange(0, der.length, 0);
      throw _wrongPassphrase();
    }
  }

  /// [data] decrypted under the algorithm [algorithm] names.
  static Uint8List _decrypt(
    _Der algorithm,
    Uint8List data,
    Uint8List password,
  ) {
    final oid = algorithm.children.first.oid;
    final params = algorithm.children.length > 1 ? algorithm.children[1] : null;
    switch (oid) {
      case _pbes2:
        return _pbes2Decrypt(params!, data, password);
      case _pbeSha3Des:
      case _pbeSha128Rc2:
      case _pbeSha40Rc2:
        return _pkcs12PbeDecrypt(oid, params!, data, password);
      default:
        throw _unsupported(oid);
    }
  }

  static Uint8List _pbes2Decrypt(
    _Der params,
    Uint8List data,
    Uint8List password,
  ) {
    final kdf = params.children[0];
    final scheme = params.children[1];
    if (kdf.children.first.oid != _pbkdf2) {
      throw _unsupported(kdf.children.first.oid);
    }
    final kdfParams = kdf.children[1];
    final salt = kdfParams.children[0].octets;
    final iterations = _iterationsOf(kdfParams.children[1]);
    var prf = _hmacSha1;
    for (final extra in kdfParams.children.skip(2)) {
      if (extra.tag == 0x30) prf = extra.children.first.oid;
    }
    final schemeOid = scheme.children.first.oid;
    final iv = scheme.children[1].octets;
    final (cipher, keyLength) = switch (schemeOid) {
      _aes128Cbc => (AESEngine() as BlockCipher, 16),
      _aes192Cbc => (AESEngine() as BlockCipher, 24),
      _aes256Cbc => (AESEngine() as BlockCipher, 32),
      _desEde3Cbc => (DESedeEngine() as BlockCipher, 24),
      _ => throw _unsupported(schemeOid),
    };
    final digest = switch (prf) {
      _hmacSha1 => SHA1Digest() as Digest,
      _hmacSha224 => SHA224Digest(),
      _hmacSha256 => SHA256Digest(),
      _hmacSha384 => SHA384Digest(),
      _hmacSha512 => SHA512Digest(),
      _ => throw _unsupported(prf),
    };
    final derivator = PBKDF2KeyDerivator(HMac(digest, digest.byteLength))
      ..init(Pbkdf2Parameters(salt, iterations, keyLength));
    final key = derivator.process(password);
    try {
      return _cbcDecrypt(cipher, KeyParameter(key), iv, data);
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  static Uint8List _pkcs12PbeDecrypt(
    String oid,
    _Der params,
    Uint8List data,
    Uint8List password,
  ) {
    final salt = params.children[0].octets;
    final iterations = _iterationsOf(params.children[1]);
    final bmp = _bmpPassword(password);
    try {
      final generator = PKCS12ParametersGenerator(SHA1Digest())
        ..init(bmp, salt, iterations);
      final (cipher, keyLength, rc2Bits) = switch (oid) {
        _pbeSha3Des => (DESedeEngine() as BlockCipher, 24, 0),
        _pbeSha128Rc2 => (RC2Engine() as BlockCipher, 16, 128),
        _ => (RC2Engine() as BlockCipher, 5, 40),
      };
      final derived = generator.generateDerivedParametersWithIV(keyLength, 8);
      final keyBytes = (derived.parameters! as KeyParameter).key;
      final CipherParameters key = rc2Bits == 0
          ? KeyParameter(keyBytes)
          : RC2Parameters(keyBytes, bits: rc2Bits);
      try {
        return _cbcDecrypt(cipher, key, derived.iv, data);
      } finally {
        keyBytes.fillRange(0, keyBytes.length, 0);
      }
    } finally {
      bmp.fillRange(0, bmp.length, 0);
    }
  }

  static Uint8List _cbcDecrypt(
    BlockCipher engine,
    CipherParameters key,
    Uint8List iv,
    Uint8List data,
  ) {
    final cipher = CBCBlockCipher(engine)
      ..init(false, ParametersWithIV(key, iv));
    final size = cipher.blockSize;
    if (data.isEmpty || data.length % size != 0) throw _wrongPassphrase();
    final out = Uint8List(data.length);
    for (var o = 0; o < data.length; o += size) {
      cipher.processBlock(data, o, out, o);
    }
    // PKCS #7 padding, checked without branching on its bytes.
    final pad = out.last;
    var bad = (pad == 0 || pad > size) ? 1 : 0;
    final checkFrom = out.length - (pad > size ? size : pad);
    for (var i = checkFrom; i < out.length; i++) {
      bad |= out[i] ^ pad;
    }
    if (bad != 0) {
      out.fillRange(0, out.length, 0);
      throw _wrongPassphrase();
    }
    final plain = Uint8List.fromList(out.sublist(0, out.length - pad));
    out.fillRange(0, out.length, 0);
    return plain;
  }

  // --- PKCS #12 --------------------------------------------------------

  static Uint8List _openPfx(Uint8List file, Uint8List password) {
    final (keys, secrets) = _openPfxKeys(file, password);
    for (final secret in secrets) {
      secret.fillRange(0, secret.length, 0);
    }
    if (keys.isEmpty) {
      throw TomKeyFileException(
        'crypto.key_file.no_key',
        'The PKCS #12 file holds no private key.',
      );
    }
    if (keys.length > 1) {
      for (final key in keys) {
        key.fillRange(0, key.length, 0);
      }
      throw TomKeyFileException(
        'crypto.key_file.several_keys',
        'The PKCS #12 file holds ${keys.length} private keys; one is expected.',
      );
    }
    return keys.single;
  }

  /// The private keys (PKCS #8) and the secret keys (raw bytes) of the PFX
  /// [file], its MAC checked first.
  static (List<Uint8List>, List<Uint8List>) _openPfxKeys(
    Uint8List file,
    Uint8List password,
  ) {
    final pfx = _Der.parse(file);
    if (pfx.tag != 0x30 ||
        pfx.children.length < 2 ||
        pfx.children[0].integer != 3) {
      throw _malformed();
    }
    final authSafe = pfx.children[1];
    if (authSafe.children.first.oid != _data) throw _malformed();
    final content = authSafe.children[1].children.first.octets;
    if (pfx.children.length > 2) _checkMac(pfx.children[2], content, password);
    final keys = <Uint8List>[];
    final secrets = <Uint8List>[];
    for (final info in _Der.parse(content).children) {
      final type = info.children.first.oid;
      if (type == _data) {
        _collectKeys(
          _Der.parse(info.children[1].children.first.octets),
          password,
          keys,
          secrets,
        );
      } else if (type == _encryptedData) {
        final encrypted = info.children[1].children.first.children[1];
        final plain = _decrypt(
          encrypted.children[1],
          encrypted.children[2].octets,
          password,
        );
        try {
          _collectKeys(_Der.parse(plain), password, keys, secrets);
        } finally {
          plain.fillRange(0, plain.length, 0);
        }
      }
    }
    return (keys, secrets);
  }

  static void _collectKeys(
    _Der safeContents,
    Uint8List password,
    List<Uint8List> keys,
    List<Uint8List> secrets,
  ) {
    for (final bag in safeContents.children) {
      final id = bag.children.first.oid;
      final value = bag.children[1].children.first;
      if (id == _keyBag) {
        keys.add(Uint8List.fromList(value.encoded));
      } else if (id == _shroudedKeyBag) {
        keys.add(_decryptPrivateKeyInfo(value, password));
      } else if (id == _secretBag) {
        final secret = _secretOf(value, password);
        if (secret != null) secrets.add(secret);
      }
    }
  }

  /// The secret key of a `SecretBag` [bag] (`SEQUENCE { secretTypeId,
  /// [0] EXPLICIT OCTET STRING }`): Java's layout, a shrouded or plain key
  /// bag around `SEQUENCE { INTEGER 0, AlgorithmIdentifier, OCTET STRING key
  /// }`. `null` for a secret of another type, which is no key.
  static Uint8List? _secretOf(_Der bag, Uint8List password) {
    final type = bag.children[0].oid;
    final value = bag.children[1].children.first.octets;
    try {
      final Uint8List plain;
      if (type == _shroudedKeyBag) {
        final info = _Der.parse(value);
        if (info.tag != 0x30 || info.children.length != 2) throw _malformed();
        plain = _decrypt(info.children[0], info.children[1].octets, password);
      } else if (type == _keyBag) {
        plain = value;
      } else {
        return null;
      }
      try {
        final key = _Der.parse(plain);
        if (key.tag != 0x30 ||
            key.children.length < 3 ||
            key.children[0].tag != 0x02 ||
            key.children[1].tag != 0x30 ||
            key.children[2].tag != 0x04) {
          throw _wrongPassphrase();
        }
        return key.children[2].octets;
      } on TomKeyFileException {
        throw _wrongPassphrase();
      } finally {
        plain.fillRange(0, plain.length, 0);
      }
    } finally {
      value.fillRange(0, value.length, 0);
    }
  }

  static void _checkMac(_Der macData, Uint8List content, Uint8List password) {
    final digestInfo = macData.children[0];
    final algorithm = digestInfo.children[0].children.first.oid;
    final expected = digestInfo.children[1].octets;
    final salt = macData.children[1].octets;
    final iterations = macData.children.length > 2
        ? _iterationsOf(macData.children[2])
        : 1;
    final Digest Function() digest = switch (algorithm) {
      _sha1 => SHA1Digest.new,
      _sha256 => SHA256Digest.new,
      _sha384 => SHA384Digest.new,
      _sha512 => SHA512Digest.new,
      _ => throw _unsupported(algorithm),
    };
    final bmp = _bmpPassword(password);
    try {
      final size = digest().digestSize;
      final generator = PKCS12ParametersGenerator(digest())
        ..init(bmp, salt, iterations);
      final key = generator.generateDerivedMacParameters(size).key;
      final mac = HMac(digest(), digest().byteLength)..init(KeyParameter(key));
      final actual = mac.process(content);
      key.fillRange(0, key.length, 0);
      if (!tomConstantTimeBytesEquals(actual, expected)) {
        throw _wrongPassphrase();
      }
    } finally {
      bmp.fillRange(0, bmp.length, 0);
    }
  }

  /// [password] (UTF-8) as the PKCS #12 key derivation takes it: UTF-16
  /// big-endian with two terminating zero bytes.
  static Uint8List _bmpPassword(Uint8List password) {
    final units = utf8.decode(password).codeUnits;
    final out = Uint8List(units.length * 2 + 2);
    for (var i = 0; i < units.length; i++) {
      out[i * 2] = units[i] >> 8;
      out[i * 2 + 1] = units[i] & 0xff;
    }
    return out;
  }

  // --- input -----------------------------------------------------------

  static Uint8List _derOf(List<int> file, String label) {
    final text = _asciiOrNull(file);
    if (text == null || !text.contains('-----BEGIN')) {
      return Uint8List.fromList(file);
    }
    if (text.contains('-----BEGIN PRIVATE KEY')) throw _notEncrypted();
    final match = RegExp(
      '-----BEGIN $label-----([A-Za-z0-9+/=\\s]+)-----END $label-----',
    ).firstMatch(text);
    if (match == null) throw _malformed();
    try {
      return base64.decode(match.group(1)!.replaceAll(RegExp(r'\s+'), ''));
    } on FormatException {
      throw _malformed();
    }
  }

  static String? _asciiOrNull(List<int> bytes) {
    for (final b in bytes.take(64)) {
      if (b > 0x7e || (b < 0x20 && b != 0x0a && b != 0x0d && b != 0x09)) {
        return null;
      }
    }
    return ascii.decode(bytes, allowInvalid: true);
  }

  /// The most iterations a file may ask for: far above what any tool
  /// writes, low enough that a crafted file cannot keep a server busy.
  static const int maxIterations = 10000000;

  static int _iterationsOf(_Der count) {
    if (count.tag != 0x02 ||
        count.contents.isEmpty ||
        count.contents.length > 4) {
      throw _malformed();
    }
    final value = count.integer;
    if (value < 1 || value > maxIterations) throw _malformed();
    return value;
  }

  static TomKeyFileException _malformed() => TomKeyFileException(
    'crypto.key_file.malformed',
    'The file is no encrypted PKCS #8 key or PKCS #12 file.',
  );

  static TomKeyFileException _notEncrypted() => TomKeyFileException(
    'crypto.key_file.not_encrypted',
    'The key file is not protected by a passphrase.',
  );

  static TomKeyFileException _passphraseRequired() => TomKeyFileException(
    'crypto.key_file.passphrase_required',
    'The key file is protected by a passphrase, and none was given.',
  );

  static TomKeyFileException _wrongPassphrase() => TomKeyFileException(
    'crypto.key_file.wrong_passphrase',
    'The passphrase does not open the key file.',
  );

  static TomKeyFileException _unsupported(String oid) => TomKeyFileException(
    'crypto.key_file.unsupported_algorithm',
    'The key file uses the algorithm $oid, which is not supported.',
    parameters: {'algorithm': oid},
  );

  static const String _pbes2 = '1.2.840.113549.1.5.13';
  static const String _pbkdf2 = '1.2.840.113549.1.5.12';
  static const String _hmacSha1 = '1.2.840.113549.2.7';
  static const String _hmacSha224 = '1.2.840.113549.2.8';
  static const String _hmacSha256 = '1.2.840.113549.2.9';
  static const String _hmacSha384 = '1.2.840.113549.2.10';
  static const String _hmacSha512 = '1.2.840.113549.2.11';
  static const String _aes128Cbc = '2.16.840.1.101.3.4.1.2';
  static const String _aes192Cbc = '2.16.840.1.101.3.4.1.22';
  static const String _aes256Cbc = '2.16.840.1.101.3.4.1.42';
  static const String _desEde3Cbc = '1.2.840.113549.3.7';
  static const String _pbeSha3Des = '1.2.840.113549.1.12.1.3';
  static const String _pbeSha128Rc2 = '1.2.840.113549.1.12.1.5';
  static const String _pbeSha40Rc2 = '1.2.840.113549.1.12.1.6';
  static const String _data = '1.2.840.113549.1.7.1';
  static const String _encryptedData = '1.2.840.113549.1.7.6';
  static const String _keyBag = '1.2.840.113549.1.12.10.1.1';
  static const String _shroudedKeyBag = '1.2.840.113549.1.12.10.1.2';
  static const String _secretBag = '1.2.840.113549.1.12.10.1.5';
  static const String _sha1 = '1.3.14.3.2.26';
  static const String _sha256 = '2.16.840.1.101.3.4.2.1';
  static const String _sha384 = '2.16.840.1.101.3.4.2.2';
  static const String _sha512 = '2.16.840.1.101.3.4.2.3';
}

/// A minimal BER/DER reader: tag, contents and children, with
/// indefinite lengths and constructed OCTET STRINGs, which PKCS #12 files
/// may use.
class _Der {
  _Der(this.tag, this.encoded, this.contents, this.children);

  final int tag;
  final Uint8List encoded;
  final Uint8List contents;
  final List<_Der> children;

  static _Der parse(Uint8List bytes) {
    try {
      final (der, _) = _read(bytes, 0);
      return der;
    } on TomKeyFileException {
      rethrow;
    } on Object {
      throw TomKeyFileException(
        'crypto.key_file.malformed',
        'The file is no encrypted PKCS #8 key or PKCS #12 file.',
      );
    }
  }

  static (_Der, int) _read(Uint8List bytes, int offset) {
    final start = offset;
    final tag = bytes[offset++];
    var length = bytes[offset++];
    final constructed = tag & 0x20 != 0;
    final children = <_Der>[];
    Uint8List contents;
    if (length == 0x80) {
      // Indefinite length: children up to an end-of-contents marker.
      while (!(bytes[offset] == 0 && bytes[offset + 1] == 0)) {
        final (child, next) = _read(bytes, offset);
        children.add(child);
        offset = next;
      }
      contents = Uint8List.sublistView(bytes, start, offset);
      offset += 2;
    } else {
      if (length & 0x80 != 0) {
        final count = length & 0x7f;
        length = 0;
        for (var i = 0; i < count; i++) {
          length = (length << 8) | bytes[offset++];
        }
      }
      contents = Uint8List.sublistView(bytes, offset, offset + length);
      if (constructed) {
        var inner = offset;
        while (inner < offset + length) {
          final (child, next) = _read(bytes, inner);
          children.add(child);
          inner = next;
        }
      }
      offset += length;
    }
    return (
      _Der(
        tag,
        Uint8List.sublistView(bytes, start, offset),
        contents,
        children,
      ),
      offset,
    );
  }

  /// An OCTET STRING's bytes, a constructed one's joined.
  Uint8List get octets {
    if (tag & 0x20 == 0) return Uint8List.fromList(contents);
    return Uint8List.fromList([for (final c in children) ...c.octets]);
  }

  /// A small INTEGER's value.
  int get integer {
    var value = 0;
    for (final b in contents) {
      value = (value << 8) | b;
    }
    return value;
  }

  /// An OBJECT IDENTIFIER in dotted form.
  String get oid {
    if (tag != 0x06 || contents.isEmpty) {
      throw TomKeyFileException(
        'crypto.key_file.malformed',
        'The file is no encrypted PKCS #8 key or PKCS #12 file.',
      );
    }
    final arcs = <int>[contents[0] ~/ 40, contents[0] % 40];
    var value = 0;
    for (final b in contents.skip(1)) {
      value = (value << 7) | (b & 0x7f);
      if (b & 0x80 == 0) {
        arcs.add(value);
        value = 0;
      }
    }
    return arcs.join('.');
  }
}
