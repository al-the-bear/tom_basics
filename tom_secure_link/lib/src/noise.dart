/// Noise handshakes with every Diffie-Hellman paired with an ML-KEM-768
/// encapsulation (the X25519 + ML-KEM-768 hybrid), ChaCha20-Poly1305 and
/// SHA-256: KK, where both sides know each other's static key, and NK,
/// where an anonymous initiator knows the responder's. The protocol name a
/// handshake starts from is the caller's; the transport is one cipher per
/// direction with a counter nonce and Noise's REKEY.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart'
    show KeyPairType, SimpleKeyPair, SimplePublicKey, X25519;
import 'package:tom_crypto/tom_crypto.dart'
    show TomAead, TomAeadException, tomConstantTimeBytesEquals;
import 'package:tom_pqc/tom_pqc.dart';

import 'bytes.dart';
import 'errors.dart';

/// The length of an ML-KEM-768 encapsulation key.
const int _ekLength = 1184;

/// The length of an ML-KEM-768 ciphertext.
const int _ctLength = 1088;

/// Noise's HKDF with HMAC-SHA-256: two 32-byte outputs.
(Uint8List, Uint8List) tomNoiseHkdf(List<int> chainingKey, List<int> ikm) {
  final temp = tomHmacSha256(chainingKey, ikm);
  final out1 = tomHmacSha256(temp, [1]);
  final out2 = tomHmacSha256(temp, [...out1, 2]);
  return (out1, out2);
}

/// The ChaCha20-Poly1305 nonce of counter [n]: 4 zero bytes, then [n] as 8
/// bytes little-endian.
Uint8List _nonce(int n) {
  final nonce = Uint8List(12);
  var v = n;
  for (var i = 4; i < 12; i++) {
    nonce[i] = v & 0xff;
    v >>= 8;
  }
  return nonce;
}

Uint8List _encrypt(List<int> key, int n, List<int> ad, List<int> plaintext) {
  final box = TomAead.chaCha20Poly1305.seal(
    key,
    plaintext,
    nonce: _nonce(n),
    aad: ad,
  );
  return Uint8List.fromList([...box.ciphertext, ...box.tag]);
}

Uint8List _decrypt(List<int> key, int n, List<int> ad, List<int> ciphertext) {
  if (ciphertext.length < 16) {
    throw const TomSecureLinkException.protocol('a frame is too short');
  }
  try {
    return TomAead.chaCha20Poly1305.open(
      key,
      ciphertext.sublist(0, ciphertext.length - 16),
      nonce: _nonce(n),
      tag: ciphertext.sublist(ciphertext.length - 16),
      aad: ad,
    );
  } on TomAeadException {
    throw const TomSecureLinkException.protocol('a frame does not decrypt');
  }
}

/// Noise's REKEY: the first 32 bytes of ENCRYPT(k, 2^64 - 1, empty, zeros).
Uint8List tomNoiseRekey(List<int> key) => Uint8List.fromList(
  TomAead.chaCha20Poly1305
      .seal(
        key,
        Uint8List(32),
        nonce: Uint8List.fromList([0, 0, 0, 0, ...List.filled(8, 255)]),
      )
      .ciphertext
      .sublist(0, 32),
);

/// Noise's symmetric state with SHA-256.
final class _SymmetricState {
  _SymmetricState(String protocolName) {
    final name = utf8.encode(protocolName);
    // A name of at most 32 bytes is padded, a longer one hashed (Noise 5.2).
    h = name.length <= 32
        ? Uint8List.fromList([...name, ...Uint8List(32 - name.length)])
        : tomSha256(name);
    ck = Uint8List.fromList(h);
  }

  late Uint8List h;
  late Uint8List ck;
  Uint8List? k;
  int n = 0;

  void mixHash(List<int> data) => h = tomSha256([...h, ...data]);

  void mixKey(List<int> ikm) {
    final (newCk, tempK) = tomNoiseHkdf(ck, ikm);
    ck = newCk;
    k = tempK;
    n = 0;
  }

  Uint8List encryptAndHash(List<int> plaintext) {
    final c = _encrypt(k!, n++, h, plaintext);
    mixHash(c);
    return c;
  }

  Uint8List decryptAndHash(List<int> ciphertext) {
    final p = _decrypt(k!, n++, h, ciphertext);
    mixHash(ciphertext);
    return p;
  }

  (Uint8List, Uint8List) split() => tomNoiseHkdf(ck, const []);
}

// ── Keys ─────────────────────────────────────────────────────────────────

/// The public half of a link key: X25519 and ML-KEM-768.
final class TomLinkPublicKey {
  /// The key of [x25519] (32 bytes) and [mlKem768] (1,184 bytes).
  const TomLinkPublicKey(this.x25519, this.mlKem768);

  /// The key of an X-Wing public key (1,216 bytes: ML-KEM-768, then X25519).
  factory TomLinkPublicKey.fromXWing(List<int> key) {
    if (key.length != _ekLength + 32) {
      throw ArgumentError.value(key.length, 'key', 'an X-Wing key is 1216');
    }
    return TomLinkPublicKey(
      Uint8List.fromList(key.sublist(_ekLength)),
      Uint8List.fromList(key.sublist(0, _ekLength)),
    );
  }

  /// From [toJson].
  factory TomLinkPublicKey.fromJson(Map<String, Object?> json) =>
      TomLinkPublicKey(
        base64.decode(json['x25519']! as String),
        base64.decode(json['mlKem768']! as String),
      );

  /// The X25519 public key.
  final Uint8List x25519;

  /// The ML-KEM-768 encapsulation key.
  final Uint8List mlKem768;

  /// The X-Wing form: ML-KEM-768, then X25519.
  Uint8List toXWing() => Uint8List.fromList([...mlKem768, ...x25519]);

  /// `{x25519, mlKem768}` in base64.
  Map<String, Object?> toJson() => {
    'x25519': base64.encode(x25519),
    'mlKem768': base64.encode(mlKem768),
  };

  /// Whether both halves are [other]'s (compared in constant time).
  bool sameAs(TomLinkPublicKey other) =>
      tomConstantTimeBytesEquals(x25519, other.x25519) &&
      tomConstantTimeBytesEquals(mlKem768, other.mlKem768);
}

/// A static link key: X25519 and ML-KEM-768.
final class TomLinkKey {
  TomLinkKey._(this._x25519, this._mlKem, this.publicKey);

  final SimpleKeyPair _x25519;
  final MlKem768KeyPair _mlKem;

  /// The public half.
  final TomLinkPublicKey publicKey;

  /// The key of [x25519Seed] (32 bytes) and [mlKemSeed] (FIPS 203's 64
  /// bytes, d || z).
  static Future<TomLinkKey> fromSeeds(
    List<int> x25519Seed,
    List<int> mlKemSeed,
  ) async {
    final x = await X25519().newKeyPairFromSeed(x25519Seed);
    final xp = Uint8List.fromList((await x.extractPublicKey()).bytes);
    final kem = MlKem768.keyPairFromSeed(
      SecretBytes.fromBytes(Uint8List.fromList(mlKemSeed)),
    );
    return TomLinkKey._(x, kem, TomLinkPublicKey(xp, kem.publicKey));
  }

  /// The key of a 32-byte X-Wing [seed], its halves expanded as X-Wing
  /// does: SHAKE256 of the seed, 64 bytes for ML-KEM-768, 32 for X25519.
  /// Its public key's X-Wing form ([TomLinkPublicKey.toXWing]) is the X-Wing
  /// public key of the seed.
  static Future<TomLinkKey> fromXWingSeed(List<int> seed) async {
    if (seed.length != 32) {
      throw ArgumentError.value(seed.length, 'seed', 'a seed is 32 bytes');
    }
    final secret = SecretBytes.fromBytes(Uint8List.fromList(seed));
    final expanded = Sha3.shake256Secret(secret, 96);
    secret.dispose();
    final mlKemSeed = expanded.sublist(0, 64);
    final xSeed = expanded.sublist(64);
    expanded.dispose();
    final mlKem = mlKemSeed.extractBytes();
    final x = xSeed.extractBytes();
    mlKemSeed.dispose();
    xSeed.dispose();
    try {
      return await fromSeeds(x, mlKem);
    } finally {
      mlKem.fillRange(0, mlKem.length, 0);
      x.fillRange(0, x.length, 0);
    }
  }

  /// A new key from the OS's secure generator.
  static Future<TomLinkKey> generate() async {
    final x = await X25519().newKeyPair();
    final xp = Uint8List.fromList((await x.extractPublicKey()).bytes);
    final kem = MlKem768.generateKeyPair();
    return TomLinkKey._(x, kem, TomLinkPublicKey(xp, kem.publicKey));
  }

  /// Forgets the secret halves.
  void dispose() {
    _mlKem.dispose();
    _x25519.destroy();
  }
}

/// The randomness of a handshake: the system's by default; tests give fixed
/// seeds and coins to reproduce vectors.
abstract interface class TomLinkRandom {
  /// A fresh ephemeral X25519 key.
  Future<SimpleKeyPair> ephemeralX25519();

  /// A fresh ephemeral ML-KEM-768 key.
  MlKem768KeyPair ephemeralMlKem();

  /// An encapsulation to [publicKey].
  MlKem768Encapsulation encapsulate(Uint8List publicKey);
}

/// The system's randomness.
final class TomSystemLinkRandom implements TomLinkRandom {
  /// The randomness.
  const TomSystemLinkRandom();

  @override
  Future<SimpleKeyPair> ephemeralX25519() => X25519().newKeyPair();

  @override
  MlKem768KeyPair ephemeralMlKem() => MlKem768.generateKeyPair();

  @override
  MlKem768Encapsulation encapsulate(Uint8List publicKey) =>
      MlKem768.encapsulate(publicKey);
}

Future<Uint8List> _dh(SimpleKeyPair mine, List<int> theirs) async {
  if (theirs.length != 32) {
    throw const TomSecureLinkException.protocol(
      'an X25519 key is not 32 bytes',
    );
  }
  final secret = await X25519().sharedSecretKey(
    keyPair: mine,
    remotePublicKey: SimplePublicKey(theirs, type: KeyPairType.x25519),
  );
  final bytes = Uint8List.fromList(await secret.extractBytes());
  if (bytes.every((b) => b == 0)) {
    throw const TomSecureLinkException.protocol('a low-order X25519 point');
  }
  return bytes;
}

Uint8List _decapsulate(Uint8List ciphertext, MlKem768KeyPair key) {
  try {
    final secret = MlKem768.decapsulate(ciphertext, key.secretKey);
    final bytes = secret.extractBytes();
    secret.dispose();
    return bytes;
  } on Object {
    throw const TomSecureLinkException.protocol(
      'an ML-KEM ciphertext does not decapsulate',
    );
  }
}

Uint8List _shared(MlKem768Encapsulation sent) {
  final bytes = sent.sharedSecret.extractBytes();
  sent.sharedSecret.dispose();
  return bytes;
}

/// What a finished handshake yields.
final class TomLinkKeys {
  TomLinkKeys._(
    this.initiatorToResponder,
    this.responderToInitiator,
    this.handshakeHash,
  );

  /// The initiator-to-responder transport key.
  final Uint8List initiatorToResponder;

  /// The responder-to-initiator transport key.
  final Uint8List responderToInitiator;

  /// The final handshake hash: unique to this session, bound to both keys.
  final Uint8List handshakeHash;
}

void _mixStatic(_SymmetricState s, TomLinkPublicKey key) => s
  ..mixHash(key.x25519)
  ..mixHash(key.mlKem768);

// ── KK ──────────────────────────────────────────────────────────────────

/// The initiator of a KK hybrid handshake: it knows the responder's static
/// key and proves its own.
///
/// Message 1: e (32) || ephemeral ML-KEM key (1,184) || ciphertext to the
/// responder's static ML-KEM key (1,088) || the encrypted payload.
final class TomKkInitiator {
  /// [me] connecting to the responder whose recorded key is [responder],
  /// under [protocolName] (hashed into the handshake: two protocols with
  /// different names never complete as each other).
  TomKkInitiator(
    this.me,
    this.responder, {
    required this.protocolName,
    this.random = const TomSystemLinkRandom(),
    this.prologue,
  }) : _state = _SymmetricState(protocolName);

  /// Bytes both sides hash after the static keys (`MixHash`), binding the
  /// session to a context only the two sides know (an application's
  /// realm); null: none. A responder with other bytes cannot complete.
  final List<int>? prologue;

  /// This side's static key.
  final TomLinkKey me;

  /// The responder's recorded public key.
  final TomLinkPublicKey responder;

  /// The Noise protocol name.
  final String protocolName;

  /// The randomness.
  final TomLinkRandom random;

  final _SymmetricState _state;
  late SimpleKeyPair _e;
  late MlKem768KeyPair _eKem;

  /// The handshake hash so far.
  Uint8List get handshakeHash => _state.h;

  /// Message 1 carrying [payload].
  Future<Uint8List> writeMessage1(List<int> payload) async {
    _mixStatic(_state, me.publicKey);
    _mixStatic(_state, responder);
    if (prologue case final p?) _state.mixHash(p);
    _e = await random.ephemeralX25519();
    final ePub = (await _e.extractPublicKey()).bytes;
    _state.mixHash(ePub);
    _eKem = random.ephemeralMlKem();
    _state
      ..mixHash(_eKem.publicKey)
      ..mixKey(await _dh(_e, responder.x25519))
      ..mixKey(await _dh(me._x25519, responder.x25519));
    final sent = random.encapsulate(responder.mlKem768);
    _state
      ..mixHash(sent.ciphertext)
      ..mixKey(_shared(sent));
    final c = _state.encryptAndHash(payload);
    return Uint8List.fromList([
      ...ePub,
      ..._eKem.publicKey,
      ...sent.ciphertext,
      ...c,
    ]);
  }

  /// Reads message 2: its payload and the session keys. Throws
  /// [TomSecureLinkException] when it does not come from the responder.
  Future<(Uint8List, TomLinkKeys)> readMessage2(Uint8List message) async {
    const fixed = 32 + _ctLength + _ctLength;
    if (message.length < fixed + 16) {
      throw const TomSecureLinkException.protocol(
        'message 2 has a wrong length',
      );
    }
    final re = message.sublist(0, 32);
    _state
      ..mixHash(re)
      ..mixKey(await _dh(_e, re))
      ..mixKey(await _dh(me._x25519, re));
    final c1 = message.sublist(32, 32 + _ctLength);
    _state
      ..mixHash(c1)
      ..mixKey(_decapsulate(c1, _eKem));
    final c2 = message.sublist(32 + _ctLength, fixed);
    _state
      ..mixHash(c2)
      ..mixKey(_decapsulate(c2, me._mlKem));
    final payload = _state.decryptAndHash(message.sublist(fixed));
    final (i2r, r2i) = _state.split();
    _eKem.dispose();
    return (payload, TomLinkKeys._(i2r, r2i, _state.h));
  }
}

/// The responder of a KK hybrid handshake.
///
/// Message 2: e (32) || ciphertext to the initiator's ephemeral ML-KEM key
/// (1,088) || ciphertext to its static ML-KEM key (1,088) || the encrypted
/// payload.
final class TomKkResponder {
  /// [me] answering the initiator whose recorded key is [initiator].
  TomKkResponder(
    this.me,
    this.initiator, {
    required this.protocolName,
    this.random = const TomSystemLinkRandom(),
    this.prologue,
  }) : _state = _SymmetricState(protocolName);

  /// The bytes hashed after the static keys, as the initiator's
  /// ([TomKkInitiator.prologue]); null: none.
  final List<int>? prologue;

  /// This side's static key.
  final TomLinkKey me;

  /// The initiator's recorded public key.
  final TomLinkPublicKey initiator;

  /// The Noise protocol name.
  final String protocolName;

  /// The randomness.
  final TomLinkRandom random;

  final _SymmetricState _state;
  late Uint8List _re;
  late Uint8List _reKem;

  /// The handshake hash so far.
  Uint8List get handshakeHash => _state.h;

  /// Reads message 1: its payload. Throws [TomSecureLinkException] when it
  /// does not come from [initiator].
  Future<Uint8List> readMessage1(Uint8List message) async {
    const fixed = 32 + _ekLength + _ctLength;
    if (message.length < fixed + 16) {
      throw const TomSecureLinkException.protocol(
        'message 1 has a wrong length',
      );
    }
    _mixStatic(_state, initiator);
    _mixStatic(_state, me.publicKey);
    if (prologue case final p?) _state.mixHash(p);
    _re = message.sublist(0, 32);
    _reKem = message.sublist(32, 32 + _ekLength);
    final c = message.sublist(32 + _ekLength, fixed);
    _state
      ..mixHash(_re)
      ..mixHash(_reKem)
      ..mixKey(await _dh(me._x25519, _re))
      ..mixKey(await _dh(me._x25519, initiator.x25519))
      ..mixHash(c)
      ..mixKey(_decapsulate(c, me._mlKem));
    return _state.decryptAndHash(message.sublist(fixed));
  }

  /// Message 2 carrying [payload]; and the session keys.
  Future<(Uint8List, TomLinkKeys)> writeMessage2(List<int> payload) async {
    if (!MlKem768.isValidPublicKey(_reKem)) {
      throw const TomSecureLinkException.protocol('not an ML-KEM-768 key');
    }
    final e = await random.ephemeralX25519();
    final ePub = (await e.extractPublicKey()).bytes;
    _state
      ..mixHash(ePub)
      ..mixKey(await _dh(e, _re))
      ..mixKey(await _dh(e, initiator.x25519));
    final s1 = random.encapsulate(_reKem);
    _state
      ..mixHash(s1.ciphertext)
      ..mixKey(_shared(s1));
    final s2 = random.encapsulate(initiator.mlKem768);
    _state
      ..mixHash(s2.ciphertext)
      ..mixKey(_shared(s2));
    final c = _state.encryptAndHash(payload);
    final (i2r, r2i) = _state.split();
    return (
      Uint8List.fromList([...ePub, ...s1.ciphertext, ...s2.ciphertext, ...c]),
      TomLinkKeys._(i2r, r2i, _state.h),
    );
  }
}

// ── NK ──────────────────────────────────────────────────────────────────

/// The initiator of an NK hybrid handshake: anonymous, it knows the
/// responder's static key.
///
/// Message 1: e (32) || ephemeral ML-KEM key (1,184) || ciphertext to the
/// responder's static ML-KEM key (1,088) || the encrypted payload.
final class TomNkInitiator {
  /// A handshake to the responder whose key is [responder].
  TomNkInitiator(
    this.responder, {
    required this.protocolName,
    this.random = const TomSystemLinkRandom(),
  }) : _state = _SymmetricState(protocolName);

  /// The responder's public key.
  final TomLinkPublicKey responder;

  /// The Noise protocol name.
  final String protocolName;

  /// The randomness.
  final TomLinkRandom random;

  final _SymmetricState _state;
  late SimpleKeyPair _e;
  late MlKem768KeyPair _eKem;

  /// The handshake hash so far.
  Uint8List get handshakeHash => _state.h;

  /// Message 1 carrying [payload].
  Future<Uint8List> writeMessage1(List<int> payload) async {
    _mixStatic(_state, responder);
    _e = await random.ephemeralX25519();
    final ePub = (await _e.extractPublicKey()).bytes;
    _eKem = random.ephemeralMlKem();
    _state
      ..mixHash(ePub)
      ..mixHash(_eKem.publicKey)
      ..mixKey(await _dh(_e, responder.x25519));
    final sent = random.encapsulate(responder.mlKem768);
    _state
      ..mixHash(sent.ciphertext)
      ..mixKey(_shared(sent));
    final c = _state.encryptAndHash(payload);
    return Uint8List.fromList([
      ...ePub,
      ..._eKem.publicKey,
      ...sent.ciphertext,
      ...c,
    ]);
  }

  /// Reads message 2: its payload and the session keys.
  Future<(Uint8List, TomLinkKeys)> readMessage2(Uint8List message) async {
    const fixed = 32 + _ctLength;
    if (message.length < fixed + 16) {
      throw const TomSecureLinkException.protocol(
        'message 2 has a wrong length',
      );
    }
    final re = message.sublist(0, 32);
    _state
      ..mixHash(re)
      ..mixKey(await _dh(_e, re));
    final c1 = message.sublist(32, fixed);
    _state
      ..mixHash(c1)
      ..mixKey(_decapsulate(c1, _eKem));
    final payload = _state.decryptAndHash(message.sublist(fixed));
    final (i2r, r2i) = _state.split();
    _eKem.dispose();
    return (payload, TomLinkKeys._(i2r, r2i, _state.h));
  }
}

/// The responder of an NK hybrid handshake.
///
/// Message 2: e (32) || ciphertext to the initiator's ephemeral ML-KEM key
/// (1,088) || the encrypted payload.
final class TomNkResponder {
  /// A handshake answered with this side's static key [me].
  TomNkResponder(
    this.me, {
    required this.protocolName,
    this.random = const TomSystemLinkRandom(),
  }) : _state = _SymmetricState(protocolName);

  /// This side's static key.
  final TomLinkKey me;

  /// The Noise protocol name.
  final String protocolName;

  /// The randomness.
  final TomLinkRandom random;

  final _SymmetricState _state;
  late Uint8List _re;
  late Uint8List _reKem;

  /// The handshake hash so far.
  Uint8List get handshakeHash => _state.h;

  /// Reads message 1: its payload.
  Future<Uint8List> readMessage1(Uint8List message) async {
    const fixed = 32 + _ekLength + _ctLength;
    if (message.length < fixed + 16) {
      throw const TomSecureLinkException.protocol(
        'message 1 has a wrong length',
      );
    }
    _mixStatic(_state, me.publicKey);
    _re = message.sublist(0, 32);
    _reKem = message.sublist(32, 32 + _ekLength);
    final c0 = message.sublist(32 + _ekLength, fixed);
    _state
      ..mixHash(_re)
      ..mixHash(_reKem)
      ..mixKey(await _dh(me._x25519, _re))
      ..mixHash(c0)
      ..mixKey(_decapsulate(c0, me._mlKem));
    return _state.decryptAndHash(message.sublist(fixed));
  }

  /// Message 2 carrying [payload]; and the session keys.
  Future<(Uint8List, TomLinkKeys)> writeMessage2(List<int> payload) async {
    if (!MlKem768.isValidPublicKey(_reKem)) {
      throw const TomSecureLinkException.protocol('not an ML-KEM-768 key');
    }
    final e = await random.ephemeralX25519();
    final ePub = (await e.extractPublicKey()).bytes;
    _state
      ..mixHash(ePub)
      ..mixKey(await _dh(e, _re));
    final s1 = random.encapsulate(_reKem);
    _state
      ..mixHash(s1.ciphertext)
      ..mixKey(_shared(s1));
    final c = _state.encryptAndHash(payload);
    final (i2r, r2i) = _state.split();
    return (
      Uint8List.fromList([...ePub, ...s1.ciphertext, ...c]),
      TomLinkKeys._(i2r, r2i, _state.h),
    );
  }
}

// ── Transport ───────────────────────────────────────────────────────────

/// One direction of the transport: ChaCha20-Poly1305 with a counter nonce,
/// empty associated data, Noise's REKEY on demand.
final class TomLinkCipher {
  /// A cipher under [key].
  TomLinkCipher(List<int> key) : key = Uint8List.fromList(key);

  /// The current key.
  Uint8List key;

  /// The counter: the nonce of the next message.
  int n = 0;

  /// The ciphertext of [plaintext] (its length plus a 16-byte tag).
  Uint8List encrypt(List<int> plaintext) =>
      _encrypt(key, n++, const [], plaintext);

  /// The plaintext of [ciphertext]. Throws [TomSecureLinkException] when it
  /// does not decrypt — replayed, reordered, altered or under another key.
  Uint8List decrypt(List<int> ciphertext) =>
      _decrypt(key, n++, const [], ciphertext);

  /// Replaces the key by Noise's REKEY; the counter goes on.
  void rekey() => key = tomNoiseRekey(key);
}
