/// The hybrid session of a password-authenticated exchange: SPAKE2 turns a
/// short code into a key; inside a channel under that key the two sides run
/// an ML-KEM-768 exchange; the session key mixes both secrets with the hash
/// of the whole exchange, so it holds if either SPAKE2 or ML-KEM holds.
/// Every frame before the keys stand is a plain JSON object, every one
/// after them a sealed XChaCha20-Poly1305 box.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:tom_crypto/tom_crypto.dart'
    show TomAead, TomHkdf, tomConstantTimeBytesEquals;
import 'package:tom_pqc/tom_pqc.dart';

import 'bytes.dart';
import 'channel.dart';
import 'errors.dart';
import 'spake2.dart';

/// The labels of one protocol built on the hybrid session. Every label is
/// the protocol's own, so two protocols never accept each other's frames.
final class TomHybridLabels {
  /// Each label given.
  const TomHybridLabels({
    required this.aad,
    required this.codeSalt,
    required this.channel,
    required this.session,
    required this.confirmA,
    required this.confirmB,
  });

  /// The labels of one [prefix] (e.g. `acme-pair`): `<prefix>-v1` the
  /// SPAKE2 associated data, `<prefix>-code-v1` the salt the code's password
  /// scalar is derived under, `<prefix>-channel-v1` and `<prefix>-session-v1`
  /// the channel and session key labels, `<prefix>-confirm-A` and
  /// `<prefix>-confirm-B` the session confirmations.
  TomHybridLabels.fromPrefix(String prefix)
    : aad = '$prefix-v1',
      codeSalt = '$prefix-code-v1',
      channel = '$prefix-channel-v1',
      session = '$prefix-session-v1',
      confirmA = '$prefix-confirm-A',
      confirmB = '$prefix-confirm-B';

  /// SPAKE2's associated data: the protocol and its version (RFC 9382 §3.2).
  final String aad;

  /// The HKDF salt of the code's password scalar.
  final String codeSalt;

  /// The HKDF info of the channel key under SPAKE2's Ke.
  final String channel;

  /// The HKDF info of the session key.
  final String session;

  /// The prefix of side A's session confirmation.
  final String confirmA;

  /// The prefix of side B's session confirmation.
  final String confirmB;
}

/// A 32-byte key derived from [key] with HKDF-SHA-256 under the info
/// [label] and no salt.
Uint8List tomHybridDeriveKey(List<int> key, String label) =>
    TomHkdf.sha256.derive(key, info: utf8.encode(label), length: 32);

/// SHA-256 of SPAKE2's transcript [tt], the ML-KEM-768 encapsulation key
/// [ek] and the [ciphertext]: the hash of the whole exchange.
Uint8List tomHybridTranscriptHash(
  List<int> tt,
  List<int> ek,
  List<int> ciphertext,
) => tomSha256([...tt, ...ek, ...ciphertext]);

/// The session of a finished hybrid exchange.
final class TomHybridSession {
  /// The session of SPAKE2's [spake] keys, the encapsulation key [ek], the
  /// [ciphertext] and the ML-KEM shared [secret] (overwritten), under
  /// [labels]: HKDF-SHA-256 over Ke || secret, the salt the transcript
  /// hash, the info [TomHybridLabels.session].
  factory TomHybridSession(
    TomHybridLabels labels,
    TomSpake2Keys spake,
    List<int> ek,
    List<int> ciphertext,
    Uint8List secret,
  ) {
    final th = tomHybridTranscriptHash(spake.tt, ek, ciphertext);
    final key = TomHkdf.sha256.derive(
      [...spake.ke, ...secret],
      salt: th,
      info: utf8.encode(labels.session),
      length: 32,
    );
    secret.fillRange(0, secret.length, 0);
    return TomHybridSession._(labels, th, key);
  }

  TomHybridSession._(this._labels, this.transcriptHash, this.key);

  final TomHybridLabels _labels;

  /// SHA-256(TT || encapsulation key || ciphertext).
  final Uint8List transcriptHash;

  /// The session key.
  final Uint8List key;

  /// Side A's session confirmation: HMAC(key, confirmA || transcript hash).
  Uint8List get confirmA =>
      tomHmacSha256(key, [...utf8.encode(_labels.confirmA), ...transcriptHash]);

  /// Side B's session confirmation.
  Uint8List get confirmB =>
      tomHmacSha256(key, [...utf8.encode(_labels.confirmB), ...transcriptHash]);
}

/// The sealed frames of one exchange: JSON objects in XChaCha20-Poly1305
/// boxes (24-byte random nonce, ciphertext, 16-byte tag), each with its
/// sender's role and that role's counter as associated data (`A0`, `B0`,
/// `A1`, ...), so a frame replayed, reordered or reflected does not open.
final class TomSealedFrames {
  final Map<String, int> _counter = {'A': 0, 'B': 0};

  String _next(String role) {
    final counter = _counter[role];
    if (counter == null) throw ArgumentError.value(role, 'role', 'A or B');
    _counter[role] = counter + 1;
    return '$role$counter';
  }

  /// [message] sealed under [key] as the next frame of [role].
  Uint8List seal(List<int> key, String role, Map<String, Object?> message) =>
      TomAead.xChaCha20Poly1305.sealCombined(
        key,
        utf8.encode(jsonEncode(message)),
        aad: utf8.encode(_next(role)),
      );

  /// The object in [frame], the next frame of [role] under [key]. Throws
  /// [FormatException] when it does not open or is no JSON object.
  Map<String, Object?> open(List<int> key, String role, List<int> frame) {
    final aad = utf8.encode(_next(role));
    try {
      final clear = TomAead.xChaCha20Poly1305.openCombined(
        key,
        frame,
        aad: aad,
      );
      return (jsonDecode(utf8.decode(clear)) as Map).cast<String, Object?>();
    } on Object {
      throw const FormatException('a frame did not open under the key');
    }
  }
}

/// The frames of one exchange on either side: plain JSON objects before
/// the keys stand, then [TomSealedFrames]. An `{op: error}` frame from the
/// other side is turned into an exception by [refusal].
final class TomHandshakeIo {
  /// The exchange over [frames], each frame waited for at most [timeout];
  /// [refusal] reads the other side's `error` frame.
  TomHandshakeIo(this.frames, {required this.timeout, required this.refusal});

  /// The frames.
  final TomHandshakeFrames frames;

  /// How long one frame is waited for.
  final Duration timeout;

  /// The exception an `{op: error, reason, ...}` frame stands for.
  final TomSecureLinkException Function(Map<String, Object?> error) refusal;

  final TomSealedFrames _sealed = TomSealedFrames();

  /// Sends [message] as a plain JSON frame.
  void sendPlain(Map<String, Object?> message) =>
      frames.send(Uint8List.fromList(utf8.encode(jsonEncode(message))));

  Future<Uint8List> _next() async {
    final frame = await frames.next(timeout);
    if (frame == null) {
      throw const TomSecureLinkException.protocol(
        'the other side closed the exchange or did not answer in time',
      );
    }
    return frame;
  }

  /// The next plain frame, which must be [op]. Throws
  /// [TomSecureLinkException]: the other side's refusal, or a frame that
  /// does not fit.
  Future<Map<String, Object?>> plain(String op) async {
    final Object? m;
    try {
      m = jsonDecode(utf8.decode(await _next()));
    } on FormatException {
      throw const TomSecureLinkException.protocol('a frame is no JSON');
    }
    if (m is! Map) {
      throw const TomSecureLinkException.protocol('a frame is no object');
    }
    final map = m.cast<String, Object?>();
    if (map['op'] == 'error') throw refusal(map);
    if (map['op'] != op) {
      throw TomSecureLinkException.protocol('expected $op, got ${map['op']}');
    }
    return map;
  }

  /// Sends [message] sealed under [key] as the next frame of [role].
  void seal(List<int> key, String role, Map<String, Object?> message) =>
      frames.send(_sealed.seal(key, role, message));

  /// The next sealed frame of [role] under [key], which must be [op] (any
  /// op when null). Throws [TomSecureLinkException].
  Future<Map<String, Object?>> sealed(
    List<int> key,
    String role,
    String? op,
  ) async {
    final frame = await _next();
    final Map<String, Object?> m;
    try {
      m = _sealed.open(key, role, frame);
    } on FormatException {
      throw const TomSecureLinkException.protocol(
        'a frame did not open under the exchange key',
      );
    }
    if (op != null && m['op'] != op) {
      throw TomSecureLinkException.protocol('expected $op, got ${m['op']}');
    }
    return m;
  }
}

/// The bytes of the base64 member [value]. Throws [TomSecureLinkException].
Uint8List tomBase64Member(Object? value) {
  if (value is! String) {
    throw const TomSecureLinkException.protocol('a byte field is missing');
  }
  try {
    return base64.decode(value);
  } on FormatException {
    throw const TomSecureLinkException.protocol('a byte field is no base64');
  }
}

/// SPAKE2's keys from the peer's [message] (base64). Throws
/// [TomSecureLinkException] for a message that is no point.
TomSpake2Keys tomSpake2Finish(TomSpake2 spake, Object? message) {
  try {
    return spake.finish(tomBase64Member(message));
  } on FormatException catch (e) {
    throw TomSecureLinkException.protocol(e.message);
  }
}

/// Side A's ML-KEM exchange and session confirmation, once SPAKE2's [keys]
/// are confirmed: under the channel key A sends `{op: kem,
/// encapsulationKey}`, reads `{op: kem, ciphertext}`, then sends its session
/// confirmation and checks B's. [kemSeed] fixes A's ML-KEM key (tests).
/// Throws [TomSecureLinkException].
Future<TomHybridSession> tomHybridSideA(
  TomHandshakeIo io,
  TomSpake2Keys keys,
  TomHybridLabels labels, {
  Uint8List? kemSeed,
}) async {
  final channelKey = tomHybridDeriveKey(keys.ke, labels.channel);
  final pair = kemSeed == null
      ? MlKem768.generateKeyPair()
      : MlKem768.keyPairFromSeed(SecretBytes.fromBytes(kemSeed));
  final TomHybridSession session;
  try {
    io.seal(channelKey, 'A', {
      'op': 'kem',
      'encapsulationKey': base64.encode(pair.publicKey),
    });
    final kem = await io.sealed(channelKey, 'B', 'kem');
    final ciphertext = tomBase64Member(kem['ciphertext']);
    final Uint8List secret;
    try {
      final shared = MlKem768.decapsulate(ciphertext, pair.secretKey);
      secret = shared.extractBytes();
      shared.dispose();
    } on Object {
      throw const TomSecureLinkException.protocol(
        'an ML-KEM ciphertext does not decapsulate',
      );
    }
    session = TomHybridSession(
      labels,
      keys,
      pair.publicKey,
      ciphertext,
      secret,
    );
  } finally {
    pair.dispose();
  }
  io.seal(session.key, 'A', {
    'op': 'confirm',
    'mac': base64.encode(session.confirmA),
  });
  final got = await io.sealed(session.key, 'B', 'confirm');
  if (!tomConstantTimeBytesEquals(
    tomBase64Member(got['mac']),
    session.confirmB,
  )) {
    throw const TomSecureLinkException.protocol(
      'the session key does not match',
    );
  }
  return session;
}

/// Side B's part of [tomHybridSideA]: reads A's encapsulation key, answers
/// the ciphertext, checks A's session confirmation and sends its own.
/// [encapsulate] fixes the encapsulation (tests). Throws
/// [TomSecureLinkException].
Future<TomHybridSession> tomHybridSideB(
  TomHandshakeIo io,
  TomSpake2Keys keys,
  TomHybridLabels labels, {
  MlKem768Encapsulation Function(Uint8List ek)? encapsulate,
}) async {
  final channelKey = tomHybridDeriveKey(keys.ke, labels.channel);
  final kem = await io.sealed(channelKey, 'A', 'kem');
  final ek = tomBase64Member(kem['encapsulationKey']);
  if (ek.length != MlKem768.publicKeyLength || !MlKem768.isValidPublicKey(ek)) {
    throw const TomSecureLinkException.protocol(
      'not an ML-KEM-768 encapsulation key',
    );
  }
  final sent = (encapsulate ?? MlKem768.encapsulate)(ek);
  io.seal(channelKey, 'B', {
    'op': 'kem',
    'ciphertext': base64.encode(sent.ciphertext),
  });
  final secret = sent.sharedSecret.extractBytes();
  sent.sharedSecret.dispose();
  final session = TomHybridSession(labels, keys, ek, sent.ciphertext, secret);
  final got = await io.sealed(session.key, 'A', 'confirm');
  if (!tomConstantTimeBytesEquals(
    tomBase64Member(got['mac']),
    session.confirmA,
  )) {
    throw const TomSecureLinkException.protocol(
      'the session key does not match',
    );
  }
  io.seal(session.key, 'B', {
    'op': 'confirm',
    'mac': base64.encode(session.confirmB),
  });
  return session;
}
