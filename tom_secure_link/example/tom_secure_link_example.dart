// Tom Secure Link in one program: two devices pair by a short code, then
// open a KK link with the keys they exchanged while pairing — over real TCP
// sockets on the loopback interface — and talk through it.
//
// Run from the package folder:
//
//   dart run example/tom_secure_link_example.dart

import 'dart:convert';
import 'dart:io';

import 'package:tom_secure_link/io.dart';
import 'package:tom_secure_link/tom_secure_link.dart';

const _linkProtocol = 'demo-link-v1_KK-hybrid_25519+MLKEM768_ChaChaPoly_SHA256';

Future<void> main() async {
  final pairing = TomPairingProtocol(
    labels: TomHybridLabels.fromPrefix('demo-pair'),
  );
  final deskKey = await TomLinkKey.generate();
  final laptopKey = await TomLinkKey.generate();

  // --- Pairing: the desk shows a code, the laptop's user types it ----------
  final code = TomPairingCode.generate();
  print('pairing code       : $code'); // e.g. 417-orbit-maple
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final deskSide = server.first.then((socket) async {
    final paired = await tomPairingGive(
      TomFramedChannel(TomSocketChannel(socket)),
      protocol: pairing,
      code: code,
      device: 'desk',
    );
    // The payload is the application's: the desk sends its link key.
    paired.io.seal(paired.session.key, 'B', {
      'op': 'keys',
      'link': deskKey.publicKey.toJson(),
    });
    final answer = await paired.io.sealed(paired.session.key, 'A', 'keys');
    return TomLinkPublicKey.fromJson(
      (answer['link']! as Map).cast<String, Object?>(),
    );
  });
  final laptopChannel = await tomConnectSocket('127.0.0.1', server.port);
  final paired = await tomPairingReceive(
    TomFramedChannel(laptopChannel),
    protocol: pairing,
    code: TomPairingCode.parse(code.text),
    device: 'laptop',
  );
  final keys = await paired.io.sealed(paired.session.key, 'B', 'keys');
  final deskPublic = TomLinkPublicKey.fromJson(
    (keys['link']! as Map).cast<String, Object?>(),
  );
  paired.io.seal(paired.session.key, 'A', {
    'op': 'keys',
    'link': laptopKey.publicKey.toJson(),
  });
  final laptopPublic = await deskSide;
  await laptopChannel.close();
  await server.close();
  print('paired with        : ${paired.peer}'); // desk
  print('desk key words     : ${tomKeyWords(deskPublic.x25519, count: 4)}');

  // --- A KK link between the paired devices --------------------------------
  final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final accepted = listener.first.then(
    (socket) => TomKkLink.accept(
      TomSocketChannel(socket),
      me: deskKey,
      candidates: [laptopPublic],
      protocolName: _linkProtocol,
      answer: (_, payload) => utf8.encode('desk'),
    ),
  );
  final link = await TomKkLink.connect(
    await tomConnectSocket('127.0.0.1', listener.port),
    me: laptopKey,
    peer: deskPublic,
    protocolName: _linkProtocol,
    payload: utf8.encode('laptop'),
  );
  final desk = await accepted;
  await link.send(utf8.encode('hello over KK'));
  print('desk received      : ${utf8.decode(await desk.messages.first)}');
  // hello over KK
  await link.close();
  await desk.close();
  await listener.close();
  deskKey.dispose();
  laptopKey.dispose();
}
