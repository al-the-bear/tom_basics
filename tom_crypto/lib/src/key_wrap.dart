/// AES key wrap (RFC 3394), AES key wrap with padding (RFC 5649) and the RSA
/// AES key wrap built on them (PKCS #11 `CKM_RSA_AES_KEY_WRAP`): how a key
/// travels to a key service that imports it, never in clear.
library;

import 'dart:typed_data';

import 'package:pointycastle/export.dart';
import 'package:tom_basics/tom_basics.dart';

import 'constant_time.dart';
import 'secure_bytes.dart';

/// A key could not be wrapped or unwrapped; the key says which.
///
/// | Key | Raised when |
/// | --- | --- |
/// | `crypto.key_wrap.invalid_key` | The wrapping key is no AES key (16, 24 or 32 bytes). |
/// | `crypto.key_wrap.invalid_input` | The key to wrap is empty, or (RFC 3394) not a multiple of 8 bytes of at least 16. |
/// | `crypto.key_wrap.integrity` | A wrapped key does not unwrap: changed, truncated, or wrapped under another key. |
class TomKeyWrapException extends TomBaseException {
  /// A failure keyed [key].
  TomKeyWrapException(super.key, super.defaultUserMessage);
}

/// AES key wrap: RFC 3394 ([wrap], [unwrap]) and RFC 5649 with padding
/// ([wrapWithPadding], [unwrapWithPadding]), the latter what the key
/// services' import formats use (`AES-KWP`, `CKM_AES_KEY_WRAP_KWP`).
abstract final class TomAesKeyWrap {
  static final Uint8List _iv3394 = Uint8List.fromList(List.filled(8, 0xa6));
  static final Uint8List _aiv5649 = Uint8List.fromList(const [
    0xa6,
    0x59,
    0x59,
    0xa6,
  ]);

  /// [key] (a multiple of 8 bytes, at least 16) wrapped under [kek] (RFC
  /// 3394).
  static Uint8List wrap(List<int> kek, List<int> key) {
    if (key.length < 16 || key.length % 8 != 0) {
      throw TomKeyWrapException(
        'crypto.key_wrap.invalid_input',
        'RFC 3394 wraps a key of a multiple of 8 bytes, at least 16.',
      );
    }
    return _wrapBlocks(_cipher(kek, true), _iv3394, Uint8List.fromList(key));
  }

  /// The key [wrapped] holds, unwrapped under [kek] (RFC 3394). Throws
  /// `crypto.key_wrap.integrity` when it does not unwrap.
  static Uint8List unwrap(List<int> kek, List<int> wrapped) {
    if (wrapped.length < 24 || wrapped.length % 8 != 0) {
      throw _integrity();
    }
    final (a, r) = _unwrapBlocks(_cipher(kek, false), wrapped);
    if (!tomConstantTimeBytesEquals(a, _iv3394)) {
      r.fillRange(0, r.length, 0);
      throw _integrity();
    }
    return r;
  }

  /// [key] (any length from 1 byte) wrapped under [kek] with padding (RFC
  /// 5649).
  static Uint8List wrapWithPadding(List<int> kek, List<int> key) {
    if (key.isEmpty) {
      throw TomKeyWrapException(
        'crypto.key_wrap.invalid_input',
        'There is no key to wrap.',
      );
    }
    final cipher = _cipher(kek, true);
    final aiv = Uint8List(8)
      ..setRange(0, 4, _aiv5649)
      ..buffer.asByteData().setUint32(4, key.length);
    final padded = Uint8List((key.length + 7) ~/ 8 * 8)
      ..setRange(0, key.length, key);
    try {
      if (padded.length == 8) {
        final block = Uint8List(16)
          ..setRange(0, 8, aiv)
          ..setRange(8, 16, padded);
        final out = Uint8List(16);
        cipher.processBlock(block, 0, out, 0);
        block.fillRange(0, 16, 0);
        return out;
      }
      return _wrapBlocks(cipher, aiv, padded);
    } finally {
      padded.fillRange(0, padded.length, 0);
    }
  }

  /// The key [wrapped] holds, unwrapped under [kek] (RFC 5649). Throws
  /// `crypto.key_wrap.integrity` when it does not unwrap.
  static Uint8List unwrapWithPadding(List<int> kek, List<int> wrapped) {
    if (wrapped.length < 16 || wrapped.length % 8 != 0) {
      throw _integrity();
    }
    final cipher = _cipher(kek, false);
    final Uint8List a;
    final Uint8List r;
    if (wrapped.length == 16) {
      final out = Uint8List(16);
      cipher.processBlock(Uint8List.fromList(wrapped), 0, out, 0);
      a = out.sublist(0, 8);
      r = out.sublist(8);
      out.fillRange(0, 16, 0);
    } else {
      (a, r) = _unwrapBlocks(cipher, wrapped);
    }
    final length = a.buffer.asByteData().getUint32(4);
    var bad = 0;
    for (var i = 0; i < 4; i++) {
      bad |= a[i] ^ _aiv5649[i];
    }
    final fits = length > r.length - 8 && length <= r.length;
    if (fits) {
      for (var i = length; i < r.length; i++) {
        bad |= r[i];
      }
    }
    if (bad != 0 || !fits) {
      r.fillRange(0, r.length, 0);
      throw _integrity();
    }
    final key = Uint8List.fromList(r.sublist(0, length));
    r.fillRange(0, r.length, 0);
    return key;
  }

  static BlockCipher _cipher(List<int> kek, bool forWrapping) {
    if (kek.length != 16 && kek.length != 24 && kek.length != 32) {
      throw TomKeyWrapException(
        'crypto.key_wrap.invalid_key',
        'An AES key wrap key has 16, 24 or 32 bytes; this has ${kek.length}.',
      );
    }
    return AESEngine()
      ..init(forWrapping, KeyParameter(Uint8List.fromList(kek)));
  }

  static Uint8List _wrapBlocks(
    BlockCipher cipher,
    Uint8List initial,
    Uint8List plain,
  ) {
    final n = plain.length ~/ 8;
    final a = Uint8List.fromList(initial);
    final r = Uint8List.fromList(plain);
    final block = Uint8List(16);
    final out = Uint8List(16);
    for (var j = 0; j <= 5; j++) {
      for (var i = 1; i <= n; i++) {
        block
          ..setRange(0, 8, a)
          ..setRange(8, 16, r, (i - 1) * 8);
        cipher.processBlock(block, 0, out, 0);
        final t = n * j + i;
        a.setRange(0, 8, out);
        _xorCounter(a, t);
        r.setRange((i - 1) * 8, i * 8, out, 8);
      }
    }
    final result = Uint8List(8 + r.length)
      ..setRange(0, 8, a)
      ..setRange(8, 8 + r.length, r);
    block.fillRange(0, 16, 0);
    out.fillRange(0, 16, 0);
    r.fillRange(0, r.length, 0);
    return result;
  }

  static (Uint8List, Uint8List) _unwrapBlocks(
    BlockCipher cipher,
    List<int> wrapped,
  ) {
    final n = wrapped.length ~/ 8 - 1;
    final a = Uint8List.fromList(wrapped.sublist(0, 8));
    final r = Uint8List.fromList(wrapped.sublist(8));
    final block = Uint8List(16);
    final out = Uint8List(16);
    for (var j = 5; j >= 0; j--) {
      for (var i = n; i >= 1; i--) {
        final t = n * j + i;
        _xorCounter(a, t);
        block
          ..setRange(0, 8, a)
          ..setRange(8, 16, r, (i - 1) * 8);
        cipher.processBlock(block, 0, out, 0);
        a.setRange(0, 8, out);
        r.setRange((i - 1) * 8, i * 8, out, 8);
      }
    }
    block.fillRange(0, 16, 0);
    out.fillRange(0, 16, 0);
    return (a, r);
  }

  static void _xorCounter(Uint8List a, int t) {
    for (var k = 7; k >= 0 && t > 0; k--) {
      a[k] ^= t & 0xff;
      t >>= 8;
    }
  }

  static TomKeyWrapException _integrity() => TomKeyWrapException(
    'crypto.key_wrap.integrity',
    'The wrapped key does not unwrap under this key.',
  );
}

/// The hash RSA-OAEP uses in [TomRsaAesKeyWrap], for the label and for MGF1.
enum TomOaepHash {
  /// SHA-1.
  sha1,

  /// SHA-256.
  sha256,
}

/// RSA AES key wrap (PKCS #11 `CKM_RSA_AES_KEY_WRAP`): a fresh AES-256 key
/// wrapped with RSA-OAEP under the recipient's public key, followed by the
/// key material wrapped with AES-KWP (RFC 5649) under that AES key. The form
/// AWS KMS (`RSA_AES_KEY_WRAP_SHA_*`), Google Cloud KMS
/// (`RSA_OAEP_*_SHA*_AES_256`), Vault Transit's import and Azure Key Vault's
/// BYOK take a key in: it never travels in clear.
abstract final class TomRsaAesKeyWrap {
  /// [material] wrapped for [recipient].
  static Uint8List wrap(
    RSAPublicKey recipient,
    List<int> material, {
    TomOaepHash hash = TomOaepHash.sha256,
  }) {
    final aesKey = TomSecureBytes.generate(32);
    try {
      final oaep = _oaep(hash)
        ..init(
          true,
          ParametersWithRandom(
            PublicKeyParameter<RSAPublicKey>(recipient),
            _random(),
          ),
        );
      final wrappedKey = oaep.process(aesKey);
      final wrappedMaterial = TomAesKeyWrap.wrapWithPadding(aesKey, material);
      return Uint8List.fromList([...wrappedKey, ...wrappedMaterial]);
    } finally {
      aesKey.fillRange(0, aesKey.length, 0);
    }
  }

  /// The material [wrapped] holds, for [privateKey] — what the key service
  /// does on import; here for tests and tools.
  static Uint8List unwrap(
    RSAPrivateKey privateKey,
    List<int> wrapped, {
    TomOaepHash hash = TomOaepHash.sha256,
  }) {
    final split = (privateKey.modulus!.bitLength + 7) ~/ 8;
    if (wrapped.length <= split) {
      throw TomKeyWrapException(
        'crypto.key_wrap.integrity',
        'The wrapped key is shorter than its RSA part.',
      );
    }
    final oaep = _oaep(hash)
      ..init(false, PrivateKeyParameter<RSAPrivateKey>(privateKey));
    final Uint8List aesKey;
    try {
      aesKey = oaep.process(Uint8List.fromList(wrapped.sublist(0, split)));
    } on Object {
      throw TomKeyWrapException(
        'crypto.key_wrap.integrity',
        'The wrapped key was not wrapped for this RSA key.',
      );
    }
    try {
      return TomAesKeyWrap.unwrapWithPadding(aesKey, wrapped.sublist(split));
    } finally {
      aesKey.fillRange(0, aesKey.length, 0);
    }
  }

  static OAEPEncoding _oaep(TomOaepHash hash) => switch (hash) {
    TomOaepHash.sha1 => OAEPEncoding.withSHA1(RSAEngine()),
    TomOaepHash.sha256 => OAEPEncoding.withSHA256(RSAEngine()),
  };

  static SecureRandom _random() =>
      FortunaRandom()..seed(KeyParameter(TomSecureBytes.generate(32)));
}
