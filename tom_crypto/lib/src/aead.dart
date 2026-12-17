/// Authenticated encryption with associated data (AEAD): AES-256-GCM
/// (NIST SP 800-38D), ChaCha20-Poly1305 (RFC 8439) and XChaCha20-Poly1305
/// (draft-irtf-cfrg-xchacha), synchronous, over package:cryptography's pure
/// Dart ciphers. The ChaCha tags are computed by [TomPoly1305], which is
/// several times faster than the package's own on large messages and gives
/// the same bytes.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart'
    show
        Mac,
        MacAlgorithm,
        SecretBox,
        SecretBoxAuthenticationError,
        SecretKeyData;
import 'package:cryptography/dart.dart'
    show DartAesGcm, DartChacha20, DartXchacha20;
import 'package:tom_basics/tom_basics.dart';

import 'constant_time.dart';
import 'poly1305.dart';

/// Thrown when an AEAD refuses to open a box: its tag does not match the
/// key, nonce, ciphertext and associated data
/// (`crypto.aead.authentication_failed`), or a combined box is shorter than
/// a nonce and a tag (`crypto.aead.malformed`). Nothing is decrypted then.
class TomAeadException extends TomBaseException {
  /// Creates the exception with a message [key] and [defaultUserMessage].
  TomAeadException(
    super.key,
    super.defaultUserMessage, {
    super.parameters,
    super.stack,
    super.rootException,
    super.uuid,
  });

  /// The key of a tag that does not match.
  static const String authenticationFailedKey =
      'crypto.aead.authentication_failed';

  /// The key of a combined box too short to hold a nonce and a tag.
  static const String malformedKey = 'crypto.aead.malformed';
}

/// A sealed message: the [nonce] it was sealed under, the [ciphertext]
/// (as long as the plaintext) and the detached authentication [tag].
final class TomAeadBox {
  /// A box of its three parts.
  const TomAeadBox({
    required this.nonce,
    required this.ciphertext,
    required this.tag,
  });

  /// The nonce; never used twice under one key.
  final Uint8List nonce;

  /// The encrypted message.
  final Uint8List ciphertext;

  /// The authentication tag over the ciphertext and the associated data.
  final Uint8List tag;

  /// The combined form: nonce ‖ ciphertext ‖ tag.
  Uint8List toBytes() {
    final out = Uint8List(nonce.length + ciphertext.length + tag.length)
      ..setRange(0, nonce.length, nonce)
      ..setRange(nonce.length, nonce.length + ciphertext.length, ciphertext);
    out.setRange(nonce.length + ciphertext.length, out.length, tag);
    return out;
  }
}

/// An AEAD: seals a plaintext under a key and a nonce into a ciphertext and
/// a tag that authenticates it together with associated data, and opens
/// only what was sealed so.
///
/// Three implementations: [aes256Gcm], [chaCha20Poly1305] and
/// [xChaCha20Poly1305]. Each takes a 32-byte key and gives a 16-byte tag;
/// the nonce is 12 bytes, 24 for XChaCha20, whose nonce is long enough to be
/// chosen at random for any number of messages under one key. With a
/// 12-byte nonce, a random nonce is safe for about 2^32 messages per key.
///
/// ```dart
/// final aead = TomAead.xChaCha20Poly1305;
/// final sealed = aead.sealCombined(key, utf8.encode('hello'), aad: header);
/// final opened = aead.openCombined(key, sealed, aad: header);
/// ```
abstract class TomAead {
  /// Const constructor for implementations.
  const TomAead();

  /// AES-256-GCM.
  static const TomAead aes256Gcm = TomAes256Gcm();

  /// ChaCha20-Poly1305 (RFC 8439).
  static const TomAead chaCha20Poly1305 = TomChaCha20Poly1305();

  /// XChaCha20-Poly1305.
  static const TomAead xChaCha20Poly1305 = TomXChaCha20Poly1305();

  static final Random _random = Random.secure();

  /// The algorithm's name: `aes-256-gcm`, `chacha20-poly1305` or
  /// `xchacha20-poly1305`.
  String get name;

  /// The key length in bytes: 32.
  int get keyLength => 32;

  /// The nonce length in bytes.
  int get nonceLength;

  /// The tag length in bytes: 16.
  int get tagLength => 16;

  /// A random nonce of [nonceLength] bytes from a secure source.
  Uint8List newNonce() {
    final nonce = Uint8List(nonceLength);
    for (var i = 0; i < nonce.length; i++) {
      nonce[i] = _random.nextInt(256);
    }
    return nonce;
  }

  /// [plaintext] sealed under [key] and [nonce] (a fresh random one when
  /// absent), [aad] authenticated with it. Throws [ArgumentError] for a key
  /// or nonce of the wrong length.
  TomAeadBox seal(
    List<int> key,
    List<int> plaintext, {
    List<int>? nonce,
    List<int> aad = const [],
  }) {
    _checkKey(key);
    final n = nonce == null ? newNonce() : Uint8List.fromList(nonce);
    _checkNonce(n);
    return sealChecked(key, plaintext, n, aad);
  }

  /// The plaintext of [ciphertext] sealed under [key] and [nonce] with [tag]
  /// and [aad]. Throws [TomAeadException] (`crypto.aead.authentication_failed`)
  /// when the tag does not match, [ArgumentError] for a key or nonce of the
  /// wrong length.
  Uint8List open(
    List<int> key,
    List<int> ciphertext, {
    required List<int> nonce,
    required List<int> tag,
    List<int> aad = const [],
  }) {
    _checkKey(key);
    _checkNonce(nonce);
    final opened = tag.length == tagLength
        ? openChecked(key, ciphertext, nonce, tag, aad)
        : null;
    if (opened == null) {
      throw TomAeadException(
        TomAeadException.authenticationFailedKey,
        'The message was not sealed under this key, or was changed',
        parameters: {'algorithm': name},
      );
    }
    return opened;
  }

  /// [box] opened, as [open] does.
  Uint8List openBox(
    List<int> key,
    TomAeadBox box, {
    List<int> aad = const [],
  }) => open(key, box.ciphertext, nonce: box.nonce, tag: box.tag, aad: aad);

  /// [plaintext] sealed as [seal] does, in the combined form nonce ‖
  /// ciphertext ‖ tag.
  Uint8List sealCombined(
    List<int> key,
    List<int> plaintext, {
    List<int>? nonce,
    List<int> aad = const [],
  }) => seal(key, plaintext, nonce: nonce, aad: aad).toBytes();

  /// The plaintext of [sealed], the combined form [sealCombined] writes.
  /// Throws [TomAeadException]: `crypto.aead.malformed` when it is shorter
  /// than a nonce and a tag, `crypto.aead.authentication_failed` when its
  /// tag does not match.
  Uint8List openCombined(
    List<int> key,
    List<int> sealed, {
    List<int> aad = const [],
  }) {
    if (sealed.length < nonceLength + tagLength) {
      throw TomAeadException(
        TomAeadException.malformedKey,
        'Too short for a sealed message',
        parameters: {'algorithm': name, 'length': sealed.length},
      );
    }
    final bytes = sealed is Uint8List ? sealed : Uint8List.fromList(sealed);
    final tagAt = bytes.length - tagLength;
    return open(
      key,
      Uint8List.sublistView(bytes, nonceLength, tagAt),
      nonce: Uint8List.sublistView(bytes, 0, nonceLength),
      tag: Uint8List.sublistView(bytes, tagAt),
      aad: aad,
    );
  }

  /// Seals with a key and nonce of the right lengths.
  TomAeadBox sealChecked(
    List<int> key,
    List<int> plaintext,
    Uint8List nonce,
    List<int> aad,
  );

  /// Opens with a key, nonce and tag of the right lengths; null when the tag
  /// does not match.
  Uint8List? openChecked(
    List<int> key,
    List<int> ciphertext,
    List<int> nonce,
    List<int> tag,
    List<int> aad,
  );

  void _checkKey(List<int> key) {
    if (key.length != keyLength) {
      throw ArgumentError.value(key.length, 'key', 'must be $keyLength bytes');
    }
  }

  void _checkNonce(List<int> nonce) {
    if (nonce.length != nonceLength) {
      throw ArgumentError.value(
        nonce.length,
        'nonce',
        'must be $nonceLength bytes',
      );
    }
  }
}

Uint8List _bytes(List<int> list) =>
    list is Uint8List ? list : Uint8List.fromList(list);

/// AES-256-GCM: a 32-byte key, a 12-byte nonce, a 16-byte tag.
final class TomAes256Gcm extends TomAead {
  /// The algorithm; use [TomAead.aes256Gcm].
  const TomAes256Gcm();

  static final DartAesGcm _gcm = DartAesGcm.with256bits(nonceLength: 12);

  @override
  String get name => 'aes-256-gcm';

  @override
  int get nonceLength => 12;

  @override
  TomAeadBox sealChecked(
    List<int> key,
    List<int> plaintext,
    Uint8List nonce,
    List<int> aad,
  ) {
    final box = _gcm.encryptSync(
      plaintext,
      secretKeyData: SecretKeyData(key),
      nonce: nonce,
      aad: aad,
    );
    return TomAeadBox(
      nonce: nonce,
      ciphertext: _bytes(box.cipherText),
      tag: _bytes(box.mac.bytes),
    );
  }

  @override
  Uint8List? openChecked(
    List<int> key,
    List<int> ciphertext,
    List<int> nonce,
    List<int> tag,
    List<int> aad,
  ) {
    try {
      return _bytes(
        _gcm.decryptSync(
          SecretBox(ciphertext, nonce: nonce, mac: Mac(tag)),
          secretKeyData: SecretKeyData(key),
          aad: aad,
        ),
      );
    } on SecretBoxAuthenticationError {
      return null;
    }
  }
}

/// The ChaCha20-Poly1305 construction (RFC 8439 2.8) over a ChaCha20
/// [_stream]: the Poly1305 key is the first 32 bytes of the key stream, the
/// message is encrypted from its second block (byte 64), and the tag covers
/// the associated data and the ciphertext.
abstract final class _ChaChaPoly1305 extends TomAead {
  const _ChaChaPoly1305();

  _Stream get _stream;

  Uint8List _macKey(List<int> key, List<int> nonce) =>
      _stream(Uint8List(32), key, nonce, 0);

  @override
  TomAeadBox sealChecked(
    List<int> key,
    List<int> plaintext,
    Uint8List nonce,
    List<int> aad,
  ) {
    final macKey = _macKey(key, nonce);
    try {
      final ciphertext = _stream(plaintext, key, nonce, 64);
      return TomAeadBox(
        nonce: nonce,
        ciphertext: ciphertext,
        tag: TomPoly1305.aeadTag(macKey, aad, ciphertext),
      );
    } finally {
      macKey.fillRange(0, macKey.length, 0);
    }
  }

  @override
  Uint8List? openChecked(
    List<int> key,
    List<int> ciphertext,
    List<int> nonce,
    List<int> tag,
    List<int> aad,
  ) {
    final macKey = _macKey(key, nonce);
    try {
      final expected = TomPoly1305.aeadTag(macKey, aad, ciphertext);
      if (!tomConstantTimeBytesEquals(expected, tag)) return null;
    } finally {
      macKey.fillRange(0, macKey.length, 0);
    }
    return _stream(ciphertext, key, nonce, 64);
  }
}

/// [input] XORed with the key stream of [key] and [nonce] from byte [from].
typedef _Stream =
    Uint8List Function(
      List<int> input,
      List<int> key,
      List<int> nonce,
      int from,
    );

/// ChaCha20-Poly1305 (RFC 8439): a 32-byte key, a 12-byte nonce, a 16-byte
/// tag.
final class TomChaCha20Poly1305 extends _ChaChaPoly1305 {
  /// The algorithm; use [TomAead.chaCha20Poly1305].
  const TomChaCha20Poly1305();

  static const DartChacha20 _cipher = DartChacha20(
    macAlgorithm: MacAlgorithm.empty,
  );

  @override
  String get name => 'chacha20-poly1305';

  @override
  int get nonceLength => 12;

  @override
  _Stream get _stream => _chacha;

  static Uint8List _chacha(
    List<int> input,
    List<int> key,
    List<int> nonce,
    int from,
  ) => _bytes(
    _cipher
        .encryptSync(
          input,
          secretKey: SecretKeyData(key),
          nonce: nonce,
          keyStreamIndex: from,
        )
        .cipherText,
  );
}

/// XChaCha20-Poly1305 (draft-irtf-cfrg-xchacha): a 32-byte key, a 24-byte
/// nonce — long enough to be chosen at random — and a 16-byte tag.
final class TomXChaCha20Poly1305 extends _ChaChaPoly1305 {
  /// The algorithm; use [TomAead.xChaCha20Poly1305].
  const TomXChaCha20Poly1305();

  static final DartXchacha20 _cipher = DartXchacha20(
    macAlgorithm: MacAlgorithm.empty,
  );

  @override
  String get name => 'xchacha20-poly1305';

  @override
  int get nonceLength => 24;

  @override
  _Stream get _stream => _xchacha;

  static Uint8List _xchacha(
    List<int> input,
    List<int> key,
    List<int> nonce,
    int from,
  ) => _bytes(
    _cipher
        .encryptSync(
          input,
          secretKey: SecretKeyData(key),
          nonce: nonce,
          keyStreamIndex: from,
        )
        .cipherText,
  );
}
