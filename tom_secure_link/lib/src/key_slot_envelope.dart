/// Key-slot envelopes: a file's content encrypted once under a fresh random
/// file key, the file key wrapped in key slots — under a symmetric key every
/// holder shares, or to a hybrid ML-KEM-768 + X25519 (X-Wing) public key, so
/// a writer needs only public keys. A context (the file's path) is bound in,
/// so neither a slot nor the content moves to another file unnoticed.
///
/// Three layouts, told apart by the version byte after a four-byte magic the
/// application chooses. Integers are big-endian; `lp(context)` is the
/// context's UTF-8 length (4 bytes), then its UTF-8.
///
/// **Version 1 — symmetric slots.** magic (4) | 1 | cipher (1) | slot count
/// (1) | per slot: key id (8: SHA-256 of the key, first 8 bytes), nonce,
/// wrapped file key (32), tag (16) | content nonce | ciphertext | tag (16).
///
/// **Version 2 — hybrid slots with a recovery key.** magic (4) | 2 | cipher
/// (1) | slot count (1) | recovery public key (1,216) | per slot: key id (8:
/// SHA-256 of the public key, first 8 bytes), KEM ciphertext (1,120), nonce,
/// wrapped file key (32), tag (16) | content nonce | ciphertext | tag. The
/// recovery key is a slot too, and in the header so that every rewrite
/// keeps it.
///
/// In versions 1 and 2 a slot's associated data is the bytes before the
/// first slot, its key id and `lp(context)`; the content's is the whole
/// header and `lp(context)`: changing a slot changes the content's tag, so
/// slots change only by sealing again.
///
/// **Version 3 — slots of any kind, added and removed without re-encrypting
/// the body.** magic (4) | 3 | cipher (1) | slot count (1) | per slot: kind
/// (1), flags (1), length (2) of what follows, key id (8), the kind's part
/// (empty for a symmetric slot, the KEM ciphertext for a hybrid one), nonce,
/// wrapped file key (32), tag (16) | content nonce | ciphertext | tag. A
/// slot's associated data is magic, version, cipher, its kind and key id
/// and `lp(context)`; the content's is magic, version, cipher, the content
/// nonce and `lp(context)` — not the slots, so [TomKeySlotEnvelope.addSlots]
/// and [TomKeySlotEnvelope.removeSlots] rewrite only the header, and the
/// body stays byte for byte. A slot of a kind this library does not know is
/// skipped (its length says how far). Removing a slot does not revoke what
/// its holder may have read already: revoking is sealing again under a new
/// file key.
library;

import 'dart:math';
import 'dart:typed_data';

import 'package:tom_crypto/tom_crypto.dart'
    show TomAead, TomAeadException, tomConstantTimeBytesEquals;
import 'package:tom_pqc/tom_pqc.dart';

import 'bytes.dart';

const int _keyIdLength = 8;
const int _fileKeyLength = 32;
const int _tagLength = 16;

/// The cipher of an envelope's slots and content.
enum TomEnvelopeCipher {
  /// AES-256-GCM, a 12-byte random nonce.
  aes256Gcm(1, 12),

  /// XChaCha20-Poly1305, a 24-byte random nonce.
  xchacha20Poly1305(2, 24);

  const TomEnvelopeCipher(this.id, this.nonceLength);

  /// The cipher id in the header.
  final int id;

  /// The nonce length.
  final int nonceLength;

  TomAead get _aead => switch (this) {
    aes256Gcm => TomAead.aes256Gcm,
    xchacha20Poly1305 => TomAead.xChaCha20Poly1305,
  };

  /// The cipher of header id [id], or null.
  static TomEnvelopeCipher? ofId(int id) =>
      values.where((c) => c.id == id).firstOrNull;
}

/// A file that is no envelope of this magic, of a version, cipher or layout
/// this library does not read, or that fails its authentication (altered,
/// truncated, or moved to another context).
final class TomKeySlotEnvelopeException implements Exception {
  /// A problem described by [message].
  const TomKeySlotEnvelopeException(this.message);

  /// What is wrong.
  final String message;

  @override
  String toString() => 'TomKeySlotEnvelopeException: $message';
}

/// None of the keys given has a slot in the envelope.
final class TomKeySlotMissingException implements Exception {
  /// The envelope's slots were [keyIds].
  const TomKeySlotMissingException(this.keyIds);

  /// The key ids of the envelope's slots, as hex.
  final List<String> keyIds;

  @override
  String toString() =>
      'TomKeySlotMissingException: no key given has a slot '
      '(slots ${keyIds.join(', ')})';
}

String _hexOf(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// The kinds of slot in a version-3 envelope; others are skipped.
abstract final class TomKeySlotKinds {
  /// A file key wrapped under a symmetric key.
  static const int symmetric = 1;

  /// A file key wrapped under the shared secret of an X-Wing encapsulation.
  static const int hybrid = 2;
}

/// The recovery flag of a version-3 slot: its holder is a recovery key (an
/// emergency sheet), kept by every rewrite as every slot is.
const int tomKeySlotRecoveryFlag = 0x01;

/// Who a slot is written for: a kind, a key id, and how the wrap key is
/// made — a symmetric key, or an encapsulation to a public key.
abstract interface class TomSlotRecipient {
  /// The slot kind ([TomKeySlotKinds], or an application's own above 127).
  int get kind;

  /// The 8-byte key id the slot is found by.
  Uint8List get keyId;

  /// The kind's part of the slot (written before the nonce) and the 32-byte
  /// key the file key is wrapped under.
  Future<(Uint8List part, Uint8List wrapKey)> encapsulate();
}

/// Who opens a slot: the key id it holds and how it turns the slot's part
/// back into the wrap key.
abstract interface class TomSlotOpener {
  /// The slot kind it opens.
  int get kind;

  /// The 8-byte key id of its slot.
  Uint8List get keyId;

  /// The length of the kind's part of a slot.
  int get partLength;

  /// The wrap key of a slot whose kind's part is [part].
  Future<Uint8List> decapsulate(Uint8List part);
}

/// A 32-byte symmetric key: a slot recipient and opener alike.
final class TomSymmetricSlotKey implements TomSlotRecipient, TomSlotOpener {
  TomSymmetricSlotKey._(this.bytes);

  /// The key of 32 [bytes].
  factory TomSymmetricSlotKey(List<int> bytes) {
    if (bytes.length != 32) {
      throw ArgumentError.value(bytes.length, 'bytes', 'a key is 32 bytes');
    }
    return TomSymmetricSlotKey._(Uint8List.fromList(bytes));
  }

  /// A new key from [random] (default: the OS's secure generator).
  factory TomSymmetricSlotKey.generate({Random? random}) {
    final r = random ?? Random.secure();
    return TomSymmetricSlotKey._(
      Uint8List.fromList(List.generate(32, (_) => r.nextInt(256))),
    );
  }

  /// The key's bytes.
  final Uint8List bytes;

  @override
  int get kind => TomKeySlotKinds.symmetric;

  /// The first 8 bytes of SHA-256 over the key.
  @override
  Uint8List get keyId => tomSha256(bytes).sublist(0, _keyIdLength);

  /// The key id as hex.
  String get keyIdHex => _hexOf(keyId);

  @override
  int get partLength => 0;

  @override
  Future<(Uint8List, Uint8List)> encapsulate() async =>
      (Uint8List(0), Uint8List.fromList(bytes));

  @override
  Future<Uint8List> decapsulate(Uint8List part) async =>
      Uint8List.fromList(bytes);

  /// Overwrites the key with zeros.
  void dispose() => bytes.fillRange(0, bytes.length, 0);

  @override
  String toString() => 'TomSymmetricSlotKey($keyIdHex, ***)';
}

/// A hybrid (X-Wing, ML-KEM-768 + X25519) slot public key, 1,216 bytes: a
/// slot recipient.
final class TomHybridSlotPublicKey implements TomSlotRecipient {
  TomHybridSlotPublicKey._(this.bytes);

  /// The key of [bytes].
  factory TomHybridSlotPublicKey(List<int> bytes) {
    if (bytes.length != MlKem768X25519.publicKeyLength) {
      throw ArgumentError.value(
        bytes.length,
        'bytes',
        'a slot public key is ${MlKem768X25519.publicKeyLength} bytes',
      );
    }
    return TomHybridSlotPublicKey._(Uint8List.fromList(bytes));
  }

  /// The key's bytes.
  final Uint8List bytes;

  @override
  int get kind => TomKeySlotKinds.hybrid;

  /// The first 8 bytes of SHA-256 over the key.
  @override
  Uint8List get keyId => tomSha256(bytes).sublist(0, _keyIdLength);

  /// The key id as hex.
  String get keyIdHex => _hexOf(keyId);

  @override
  Future<(Uint8List, Uint8List)> encapsulate() async {
    final sent = await MlKem768X25519.encapsulate(bytes);
    final shared = sent.sharedSecret.extractBytes();
    sent.sharedSecret.dispose();
    return (Uint8List.fromList(sent.ciphertext), shared);
  }

  @override
  bool operator ==(Object other) =>
      other is TomHybridSlotPublicKey && other.keyIdHex == keyIdHex;

  @override
  int get hashCode => keyIdHex.hashCode;

  @override
  String toString() => 'TomHybridSlotPublicKey($keyIdHex)';
}

/// A hybrid slot key pair (a 32-byte X-Wing secret): a slot opener.
final class TomHybridSlotKeyPair implements TomSlotOpener {
  TomHybridSlotKeyPair._(this.secret, this.publicKey);

  /// A new pair from the OS's secure generator.
  static Future<TomHybridSlotKeyPair> generate() async {
    final pair = await MlKem768X25519.generateKeyPair();
    try {
      return TomHybridSlotKeyPair._(
        pair.secretKey.extractBytes(),
        TomHybridSlotPublicKey(pair.publicKey),
      );
    } finally {
      pair.dispose();
    }
  }

  /// The pair of the 32-byte [secret], its public key derived.
  static Future<TomHybridSlotKeyPair> fromSecret(List<int> secret) async {
    if (secret.length != MlKem768X25519.secretKeyLength) {
      throw ArgumentError.value(
        secret.length,
        'secret',
        'a slot secret is ${MlKem768X25519.secretKeyLength} bytes',
      );
    }
    final native = SecretBytes.fromBytes(Uint8List.fromList(secret));
    try {
      return TomHybridSlotKeyPair._(
        Uint8List.fromList(secret),
        TomHybridSlotPublicKey(await MlKem768X25519.publicKey(native)),
      );
    } finally {
      native.dispose();
    }
  }

  /// The 32-byte secret.
  final Uint8List secret;

  /// The public key.
  final TomHybridSlotPublicKey publicKey;

  @override
  int get kind => TomKeySlotKinds.hybrid;

  @override
  Uint8List get keyId => publicKey.keyId;

  @override
  int get partLength => MlKem768X25519.ciphertextLength;

  @override
  Future<Uint8List> decapsulate(Uint8List part) async {
    final native = SecretBytes.fromBytes(Uint8List.fromList(secret));
    try {
      final shared = await MlKem768X25519.decapsulate(part, native);
      final bytes = shared.extractBytes();
      shared.dispose();
      return bytes;
    } finally {
      native.dispose();
    }
  }

  /// Overwrites the secret with zeros.
  void dispose() => secret.fillRange(0, secret.length, 0);

  @override
  String toString() => 'TomHybridSlotKeyPair(${publicKey.keyIdHex}, ***)';
}

/// One slot as read from an envelope.
final class TomKeySlot {
  TomKeySlot._(
    this.kind,
    this.flags,
    this.keyId,
    this.part,
    this.nonce,
    this.wrapped,
    this.tag,
    this._raw,
  );

  /// The slot kind ([TomKeySlotKinds]).
  final int kind;

  /// The flags (version 3; [tomKeySlotRecoveryFlag]); 0 in versions 1 and 2.
  final int flags;

  /// The key id.
  final Uint8List keyId;

  /// The kind's part (empty, or the KEM ciphertext).
  final Uint8List part;

  /// The nonce the file key was wrapped with.
  final Uint8List nonce;

  /// The wrapped file key.
  final Uint8List wrapped;

  /// Its tag.
  final Uint8List tag;

  // Version 3: the slot's bytes as written, kept by a rewrite.
  final Uint8List? _raw;

  /// The key id as hex.
  String get keyIdHex => _hexOf(keyId);

  /// Whether the slot is a recovery key's (version 3).
  bool get isRecovery => flags & tomKeySlotRecoveryFlag != 0;
}

/// What an envelope's header says, read without decrypting anything.
final class TomKeySlotEnvelopeInfo {
  TomKeySlotEnvelopeInfo._(
    this.version,
    this.cipher,
    this.slots,
    this.recovery,
    this._prefixLength,
    this._headerLength,
    this._contentNonce,
  );

  /// The format version (1, 2 or 3).
  final int version;

  /// The cipher.
  final TomEnvelopeCipher cipher;

  /// The slots, in order (a version-3 slot of a kind this library does not
  /// know is listed too, and opens with no opener of this library).
  final List<TomKeySlot> slots;

  /// The recovery public key (version 2), or null.
  final TomHybridSlotPublicKey? recovery;

  final int _prefixLength;
  final int _headerLength;
  final Uint8List _contentNonce;

  /// The slots' key ids, as hex.
  List<String> get keyIds => [for (final s in slots) s.keyIdHex];
}

/// A recipient of a version-3 slot, with the slot's flags.
typedef TomSlotEntry = ({TomSlotRecipient recipient, int flags});

/// Key-slot envelopes under one four-byte [magic] (see the library
/// documentation for the three versions).
final class TomKeySlotEnvelope {
  /// Envelopes whose files start with the four bytes of [magic].
  TomKeySlotEnvelope(List<int> magic) : magic = Uint8List.fromList(magic) {
    if (magic.length != 4) {
      throw ArgumentError.value(magic, 'magic', 'four bytes');
    }
  }

  /// The magic.
  final Uint8List magic;

  /// Version 1: [content] sealed for [context] with a slot for each of
  /// [keys] (1 to 255). [random] makes the file key, then each slot's nonce,
  /// then the content's nonce (default: the OS's secure generator).
  Future<Uint8List> sealSymmetric(
    List<int> content, {
    required String context,
    required List<TomSymmetricSlotKey> keys,
    TomEnvelopeCipher cipher = TomEnvelopeCipher.xchacha20Poly1305,
    Random? random,
  }) async {
    if (keys.isEmpty || keys.length > 255) {
      throw ArgumentError.value(keys.length, 'keys', '1 to 255 keys');
    }
    final r = random ?? Random.secure();
    final fileKey = _randomBytes(_fileKeyLength, r);
    final prefix = Uint8List.fromList([...magic, 1, cipher.id, keys.length]);
    try {
      final header = BytesBuilder()..add(prefix);
      for (final key in keys) {
        final box = cipher._aead.seal(
          key.bytes,
          fileKey,
          nonce: _randomBytes(cipher.nonceLength, r),
          aad: [...prefix, ...key.keyId, ...tomLps(context)],
        );
        header
          ..add(key.keyId)
          ..add(box.nonce)
          ..add(box.ciphertext)
          ..add(box.tag);
      }
      return _sealContent(header, content, fileKey, context, cipher, r);
    } finally {
      fileKey.fillRange(0, fileKey.length, 0);
    }
  }

  /// Version 2: [content] sealed for [context] with a slot for [recovery]
  /// and one for each hybrid key of [recipients] (repeats left out; at most
  /// 255 slots), the recovery public key in the header. Each slot's
  /// encapsulation comes before its nonce is drawn from [random].
  Future<Uint8List> sealHybrid(
    List<int> content, {
    required String context,
    required TomHybridSlotPublicKey recovery,
    required List<TomSlotRecipient> recipients,
    TomEnvelopeCipher cipher = TomEnvelopeCipher.xchacha20Poly1305,
    Random? random,
  }) async {
    final slots = <String, TomSlotRecipient>{recovery.keyIdHex: recovery};
    for (final recipient in recipients) {
      if (recipient.kind != TomKeySlotKinds.hybrid) {
        throw ArgumentError.value(
          recipient,
          'recipients',
          'version 2 holds hybrid slots only',
        );
      }
      slots.putIfAbsent(_hexOf(recipient.keyId), () => recipient);
    }
    if (slots.length > 255) {
      throw ArgumentError.value(slots.length, 'recipients', 'at most 254');
    }
    final r = random ?? Random.secure();
    final fileKey = _randomBytes(_fileKeyLength, r);
    final prefix = Uint8List.fromList([
      ...magic,
      2,
      cipher.id,
      slots.length,
      ...recovery.bytes,
    ]);
    try {
      final header = BytesBuilder()..add(prefix);
      for (final recipient in slots.values) {
        final (part, wrapKey) = await recipient.encapsulate();
        try {
          final box = cipher._aead.seal(
            wrapKey,
            fileKey,
            nonce: _randomBytes(cipher.nonceLength, r),
            aad: [...prefix, ...recipient.keyId, ...tomLps(context)],
          );
          header
            ..add(recipient.keyId)
            ..add(part)
            ..add(box.nonce)
            ..add(box.ciphertext)
            ..add(box.tag);
        } finally {
          wrapKey.fillRange(0, wrapKey.length, 0);
        }
      }
      return _sealContent(header, content, fileKey, context, cipher, r);
    } finally {
      fileKey.fillRange(0, fileKey.length, 0);
    }
  }

  /// Version 3: [content] sealed for [context] with a slot for each of
  /// [slots] (any kind, each with its flags; 1 to 255).
  Future<Uint8List> seal(
    List<int> content, {
    required String context,
    required List<TomSlotEntry> slots,
    TomEnvelopeCipher cipher = TomEnvelopeCipher.xchacha20Poly1305,
    Random? random,
  }) async {
    if (slots.isEmpty || slots.length > 255) {
      throw ArgumentError.value(slots.length, 'slots', '1 to 255 slots');
    }
    final r = random ?? Random.secure();
    final fileKey = _randomBytes(_fileKeyLength, r);
    try {
      final header = BytesBuilder()
        ..add([...magic, 3, cipher.id, slots.length]);
      for (final entry in slots) {
        header.add(await _v3Slot(entry, fileKey, context, cipher, r));
      }
      final contentNonce = _randomBytes(cipher.nonceLength, r);
      header.add(contentNonce);
      final box = cipher._aead.seal(
        fileKey,
        content,
        nonce: contentNonce,
        aad: _v3ContentAad(cipher, contentNonce, context),
      );
      return (BytesBuilder(copy: false)
            ..add(header.takeBytes())
            ..add(box.ciphertext)
            ..add(box.tag))
          .takeBytes();
    } finally {
      fileKey.fillRange(0, fileKey.length, 0);
    }
  }

  /// The plaintext of [file] for [context], opened with whichever of
  /// [openers] has a slot. Throws [TomKeySlotMissingException] when none
  /// does, [TomKeySlotEnvelopeException] for a file that is no envelope of
  /// this magic or fails its authentication.
  Future<Uint8List> open(
    Uint8List file, {
    required String context,
    required List<TomSlotOpener> openers,
  }) async {
    final info = inspect(file);
    final fileKey = await _fileKeyOf(file, info, context, openers);
    try {
      return _openContent(file, info, fileKey, context);
    } finally {
      fileKey.fillRange(0, fileKey.length, 0);
    }
  }

  /// Version 3: [file] with a slot added for each of [slots] (a key id it
  /// holds already is skipped), the file key read with one of [openers]
  /// after the content proved it. The body stays byte for byte. Throws as
  /// [open] does, and [TomKeySlotEnvelopeException] for another version.
  Future<Uint8List> addSlots(
    Uint8List file, {
    required String context,
    required List<TomSlotOpener> openers,
    required List<TomSlotEntry> slots,
    Random? random,
  }) async {
    final info = _v3(file);
    final fileKey = await _fileKeyOf(file, info, context, openers);
    try {
      // The file key a slot gives is only trusted once the content opens
      // under it: a forged slot must not become the key of new slots.
      _openContent(file, info, fileKey, context);
      final present = {for (final s in info.slots) s.keyIdHex};
      final added = <Uint8List>[];
      final r = random ?? Random.secure();
      for (final entry in slots) {
        if (!present.add(_hexOf(entry.recipient.keyId))) continue;
        added.add(await _v3Slot(entry, fileKey, context, info.cipher, r));
      }
      return _v3Rewrite(file, info, [
        for (final s in info.slots) s._raw!,
        ...added,
      ]);
    } finally {
      fileKey.fillRange(0, fileKey.length, 0);
    }
  }

  /// Version 3: [file] without the slots of [keyIds] (hex). No key is
  /// needed, and the body stays byte for byte. A holder of a removed slot
  /// may still hold the file key: revoking is sealing again. Throws
  /// [TomKeySlotEnvelopeException] for another version, or when no slot
  /// would be left.
  Uint8List removeSlots(Uint8List file, Iterable<String> keyIds) {
    final info = _v3(file);
    final drop = keyIds.map((k) => k.toLowerCase()).toSet();
    final kept = [
      for (final s in info.slots)
        if (!drop.contains(s.keyIdHex)) s._raw!,
    ];
    if (kept.isEmpty) {
      throw const TomKeySlotEnvelopeException('an envelope keeps one slot');
    }
    return _v3Rewrite(file, info, kept);
  }

  /// The header of [file], read without decrypting anything. Throws
  /// [TomKeySlotEnvelopeException].
  TomKeySlotEnvelopeInfo inspect(Uint8List file) {
    if (file.length < 7 ||
        !tomConstantTimeBytesEquals(file.sublist(0, 4), magic)) {
      throw const TomKeySlotEnvelopeException('not an envelope of this magic');
    }
    final version = file[4];
    final cipher = TomEnvelopeCipher.ofId(file[5]);
    if (cipher == null) {
      throw TomKeySlotEnvelopeException('unknown cipher id ${file[5]}');
    }
    final count = file[6];
    if (count == 0) {
      throw const TomKeySlotEnvelopeException('an envelope without a slot');
    }
    var at = 7;
    Uint8List take(int n) {
      if (at + n > file.length) {
        throw const TomKeySlotEnvelopeException('the envelope is truncated');
      }
      final out = Uint8List.fromList(Uint8List.sublistView(file, at, at + n));
      at += n;
      return out;
    }

    final slots = <TomKeySlot>[];
    switch (version) {
      case 1 || 2:
        final hybrid = version == 2;
        final recovery = hybrid
            ? TomHybridSlotPublicKey(take(MlKem768X25519.publicKeyLength))
            : null;
        final prefixLength = at;
        for (var i = 0; i < count; i++) {
          final keyId = take(_keyIdLength);
          final part = hybrid
              ? take(MlKem768X25519.ciphertextLength)
              : Uint8List(0);
          slots.add(
            TomKeySlot._(
              hybrid ? TomKeySlotKinds.hybrid : TomKeySlotKinds.symmetric,
              0,
              keyId,
              part,
              take(cipher.nonceLength),
              take(_fileKeyLength),
              take(_tagLength),
              null,
            ),
          );
        }
        final contentNonce = take(cipher.nonceLength);
        if (file.length < at + _tagLength) {
          throw const TomKeySlotEnvelopeException('the envelope is truncated');
        }
        return TomKeySlotEnvelopeInfo._(
          version,
          cipher,
          slots,
          recovery,
          prefixLength,
          at,
          contentNonce,
        );
      case 3:
        for (var i = 0; i < count; i++) {
          final start = at;
          final kind = take(1)[0];
          final flags = take(1)[0];
          final length = ByteData.sublistView(take(2)).getUint16(0);
          final body = take(length);
          final partLength =
              length -
              _keyIdLength -
              cipher.nonceLength -
              _fileKeyLength -
              _tagLength;
          if (partLength < 0) {
            throw const TomKeySlotEnvelopeException('a slot is too short');
          }
          var p = 0;
          Uint8List cut(int n) =>
              Uint8List.fromList(Uint8List.sublistView(body, p, p += n));
          slots.add(
            TomKeySlot._(
              kind,
              flags,
              cut(_keyIdLength),
              cut(partLength),
              cut(cipher.nonceLength),
              cut(_fileKeyLength),
              cut(_tagLength),
              Uint8List.fromList(Uint8List.sublistView(file, start, at)),
            ),
          );
        }
        final contentNonce = take(cipher.nonceLength);
        if (file.length < at + _tagLength) {
          throw const TomKeySlotEnvelopeException('the envelope is truncated');
        }
        return TomKeySlotEnvelopeInfo._(
          version,
          cipher,
          slots,
          null,
          7,
          at,
          contentNonce,
        );
      default:
        throw TomKeySlotEnvelopeException(
          'envelope version $version; this library reads 1, 2 and 3',
        );
    }
  }

  // ── Internals ──────────────────────────────────────────────────────────

  Uint8List _sealContent(
    BytesBuilder header,
    List<int> content,
    Uint8List fileKey,
    String context,
    TomEnvelopeCipher cipher,
    Random r,
  ) {
    header.add(_randomBytes(cipher.nonceLength, r));
    final head = header.takeBytes();
    final box = cipher._aead.seal(
      fileKey,
      content,
      nonce: Uint8List.sublistView(head, head.length - cipher.nonceLength),
      aad: [...head, ...tomLps(context)],
    );
    // One typed buffer: spreading a large file into a list is slow.
    return (BytesBuilder(copy: false)
          ..add(head)
          ..add(box.ciphertext)
          ..add(box.tag))
        .takeBytes();
  }

  Future<Uint8List> _v3Slot(
    TomSlotEntry entry,
    Uint8List fileKey,
    String context,
    TomEnvelopeCipher cipher,
    Random r,
  ) async {
    final recipient = entry.recipient;
    if (recipient.kind < 1 || recipient.kind > 255) {
      throw ArgumentError.value(recipient.kind, 'kind', '1 to 255');
    }
    final (part, wrapKey) = await recipient.encapsulate();
    try {
      final box = cipher._aead.seal(
        wrapKey,
        fileKey,
        nonce: _randomBytes(cipher.nonceLength, r),
        aad: _v3SlotAad(cipher, recipient.kind, recipient.keyId, context),
      );
      final body = [
        ...recipient.keyId,
        ...part,
        ...box.nonce,
        ...box.ciphertext,
        ...box.tag,
      ];
      return Uint8List.fromList([
        recipient.kind,
        entry.flags & 0xff,
        body.length >> 8,
        body.length & 0xff,
        ...body,
      ]);
    } finally {
      wrapKey.fillRange(0, wrapKey.length, 0);
    }
  }

  List<int> _v3SlotAad(
    TomEnvelopeCipher cipher,
    int kind,
    List<int> keyId,
    String context,
  ) => [...magic, 3, cipher.id, kind, ...keyId, ...tomLps(context)];

  List<int> _v3ContentAad(
    TomEnvelopeCipher cipher,
    List<int> contentNonce,
    String context,
  ) => [...magic, 3, cipher.id, ...contentNonce, ...tomLps(context)];

  TomKeySlotEnvelopeInfo _v3(Uint8List file) {
    final info = inspect(file);
    if (info.version != 3) {
      throw TomKeySlotEnvelopeException(
        'slots change without sealing again in version 3 only; this is '
        'version ${info.version}',
      );
    }
    return info;
  }

  Uint8List _v3Rewrite(
    Uint8List file,
    TomKeySlotEnvelopeInfo info,
    List<Uint8List> slots,
  ) {
    if (slots.length > 255) {
      throw ArgumentError.value(slots.length, 'slots', 'at most 255');
    }
    final out = BytesBuilder(copy: false)
      ..add([...magic, 3, info.cipher.id, slots.length]);
    for (final s in slots) {
      out.add(s);
    }
    // The content nonce, the ciphertext and its tag, as written.
    out.add(
      Uint8List.sublistView(file, info._headerLength - info.cipher.nonceLength),
    );
    return out.takeBytes();
  }

  Future<Uint8List> _fileKeyOf(
    Uint8List file,
    TomKeySlotEnvelopeInfo info,
    String context,
    List<TomSlotOpener> openers,
  ) async {
    final prefix = Uint8List.sublistView(file, 0, info._prefixLength);
    for (final slot in info.slots) {
      for (final opener in openers) {
        if (opener.kind != slot.kind ||
            opener.partLength != slot.part.length ||
            !tomConstantTimeBytesEquals(opener.keyId, slot.keyId)) {
          continue;
        }
        final wrapKey = await opener.decapsulate(slot.part);
        try {
          return info.cipher._aead.open(
            wrapKey,
            slot.wrapped,
            nonce: slot.nonce,
            tag: slot.tag,
            aad: info.version == 3
                ? _v3SlotAad(info.cipher, slot.kind, slot.keyId, context)
                : [...prefix, ...slot.keyId, ...tomLps(context)],
          );
        } on TomAeadException {
          throw TomKeySlotEnvelopeException(
            'the key slot ${slot.keyIdHex} does not open for $context',
          );
        } finally {
          wrapKey.fillRange(0, wrapKey.length, 0);
        }
      }
    }
    throw TomKeySlotMissingException(info.keyIds);
  }

  Uint8List _openContent(
    Uint8List file,
    TomKeySlotEnvelopeInfo info,
    Uint8List fileKey,
    String context,
  ) {
    final aad = info.version == 3
        ? _v3ContentAad(info.cipher, info._contentNonce, context)
        : [
            ...Uint8List.sublistView(file, 0, info._headerLength),
            ...tomLps(context),
          ];
    try {
      return info.cipher._aead.open(
        fileKey,
        Uint8List.sublistView(
          file,
          info._headerLength,
          file.length - _tagLength,
        ),
        nonce: info._contentNonce,
        tag: Uint8List.sublistView(file, file.length - _tagLength),
        aad: aad,
      );
    } on TomAeadException {
      throw TomKeySlotEnvelopeException(
        'the content does not open for $context',
      );
    }
  }

  static Uint8List _randomBytes(int n, Random random) =>
      Uint8List.fromList(List.generate(n, (_) => random.nextInt(256)));
}
