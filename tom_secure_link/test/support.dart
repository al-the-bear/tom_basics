/// What the suites share: fixtures, hex, fixed randomness for the vectors,
/// and channels between two ends in one process.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
// ignore: implementation_imports
import 'package:tom_pqc/src/pqc_backend.dart' show pqcBackend;
import 'package:tom_pqc/tom_pqc.dart';
import 'package:tom_secure_link/io.dart';
import 'package:tom_secure_link/tom_secure_link.dart';

/// A fixture of `test/fixtures/` as JSON.
Map<String, Object?> fixture(String name) =>
    (jsonDecode(File('test/fixtures/$name').readAsStringSync()) as Map)
        .cast<String, Object?>();

/// [bytes] as lower-case hex.
String hexOf(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Base64 of a fixture member.
Uint8List b64(Object? value) => base64.decode(value! as String);

/// Fixed randomness: the ephemeral keys from seeds, each encapsulation
/// from the next of [coins] (the tom_pqc backend's known-answer hook).
final class FixedLinkRandom implements TomLinkRandom {
  /// The randomness of the seeds and coins.
  FixedLinkRandom({
    required this.x25519Seed,
    this.mlKemSeed,
    required List<Uint8List> coins,
  }) : _coins = [...coins];

  /// The ephemeral X25519 key's seed.
  final Uint8List x25519Seed;

  /// The ephemeral ML-KEM key's seed, if this side makes one.
  final Uint8List? mlKemSeed;

  final List<Uint8List> _coins;

  @override
  Future<SimpleKeyPair> ephemeralX25519() =>
      X25519().newKeyPairFromSeed(x25519Seed);

  @override
  MlKem768KeyPair ephemeralMlKem() =>
      MlKem768.keyPairFromSeed(SecretBytes.fromBytes(mlKemSeed!));

  @override
  MlKem768Encapsulation encapsulate(Uint8List publicKey) =>
      pqcBackend.mlKem768Encapsulate(publicKey, coins: _coins.removeAt(0));
}

/// An encapsulation from fixed [coins].
MlKem768Encapsulation Function(Uint8List ek) fixedEncapsulation(
  Uint8List coins,
) =>
    (ek) => pqcBackend.mlKem768Encapsulate(ek, coins: coins);

/// Two connected TCP channels on the loopback interface.
Future<(TomSocketChannel, TomSocketChannel)> socketPair() async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = server.first;
  final client = await tomConnectSocket('127.0.0.1', server.port);
  final other = TomSocketChannel(await accepted);
  await server.close();
  return (client, other);
}

/// Two connected WebSockets on the loopback interface.
Future<(WebSocket, WebSocket)> webSocketPair() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final upgraded = Completer<WebSocket>();
  server.listen((request) async {
    upgraded.complete(await WebSocketTransformer.upgrade(request));
  });
  final client = await WebSocket.connect('ws://127.0.0.1:${server.port}/');
  final other = await upgraded.future;
  unawaited(server.close());
  return (client, other);
}

/// A composite identity key that signs as a server holding an invitation.
final class TestIdentity {
  TestIdentity._(this.pair);

  /// A fresh identity.
  static Future<TestIdentity> generate() async =>
      TestIdentity._(await MlDsa65Ed25519.generateKeyPair());

  /// The key pair.
  final MlDsa65Ed25519KeyPair pair;

  /// The public key.
  Uint8List get publicKey => pair.publicKey;

  /// The signature of [message] under [context].
  Future<Uint8List> sign(Uint8List message, String context) =>
      MlDsa65Ed25519.sign(
        message,
        pair.secretKey,
        context: Uint8List.fromList(utf8.encode(context)),
      );
}

/// One end of an in-process frame pipe; [sent] records every frame.
final class MemoryFrames implements TomHandshakeFrames {
  MemoryFrames._();

  /// Two connected ends.
  static (MemoryFrames, MemoryFrames) pair() {
    final a = MemoryFrames._();
    final b = MemoryFrames._();
    a._peer = b;
    b._peer = a;
    return (a, b);
  }

  late MemoryFrames _peer;
  final List<Uint8List> _pending = [];
  Completer<Uint8List?>? _waiting;

  /// The frames this end sent, in order.
  final List<Uint8List> sent = [];

  @override
  void send(Uint8List frame) {
    sent.add(frame);
    final waiting = _peer._waiting;
    if (waiting != null) {
      _peer._waiting = null;
      waiting.complete(frame);
    } else {
      _peer._pending.add(frame);
    }
  }

  @override
  Future<Uint8List?> next(Duration timeout) {
    if (_pending.isNotEmpty) return Future.value(_pending.removeAt(0));
    final c = _waiting = Completer<Uint8List?>();
    return c.future.timeout(timeout, onTimeout: () => null);
  }
}
