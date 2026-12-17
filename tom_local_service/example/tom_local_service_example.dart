// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

// A local service and its client in one process, as a program sets them up:
// the process hardened, the runtime directory made the user's alone, the
// single-instance lock taken, an endpoint opened, and the client's checks
// before it would send anything. Each step checks its result.
//
//   dart run example/tom_local_service_example.dart

import 'dart:io';

import 'package:tom_local_service/tom_local_service.dart';

void _check(bool ok, String what) {
  if (!ok) throw StateError('example failed: $what');
  stdout.writeln('ok: $what');
}

Future<void> main() async {
  // 1. The service hardens itself first; the report says what took.
  final achieved = tomLocalHardenProcess();
  _check(
    achieved.isNotEmpty || !(Platform.isLinux || Platform.isMacOS),
    'hardened: $achieved',
  );
  final gaps = tomLocalHardeningGaps(
    achieved,
    os: Platform.operatingSystem,
    ptraceScope: tomLocalHardenServer().ptraceScope,
  );
  stdout.writeln('gaps a server would refuse: ${gaps.map((g) => g.measure)}');

  // 2. Its runtime directory: per user, 0700 (Windows: the user and SYSTEM).
  final scratch = Directory.systemTemp.createTempSync('tlse');
  final runtime = TomLocalRuntime(
    '${scratch.path}${Platform.pathSeparator}run',
    transport: Platform.isWindows
        ? TomLocalTransport.tcp
        : TomLocalTransport.unix,
  );
  try {
    await runtime.prepare();
    await runtime.acquire();
    _check(await runtime.isLocked('service.lock'), 'single instance');
    await runtime.writeInfo({'start': DateTime.now().millisecondsSinceEpoch});

    // 3. Its endpoint, and a client's checks before it sends anything.
    final ServerSocket server;
    final Socket client;
    if (Platform.isWindows) {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) {});
      await runtime.writePort('client.port', server.port);
      final port = await runtime.readPort('client.port');
      client = await Socket.connect(InternetAddress.loopbackIPv4, port!);
    } else {
      final sock = runtime.path('client.sock');
      server = await ServerSocket.bind(
        InternetAddress(sock, type: InternetAddressType.unix),
        0,
      );
      server.listen((s) {});
      tomLocalOwnerOnly([sock]);
      tomLocalCheckFiles([
        ('runtime directory', runtime.directory, 'directory'),
        ('client socket', sock, 'socket'),
      ]);
      _check(true, 'the directory and the socket are the user\'s alone');
      client = await Socket.connect(
        InternetAddress(sock, type: InternetAddressType.unix),
        0,
      );
    }
    tomLocalCheckPeer(client);
    _check(true, 'the process answering runs as this user');
    final peer = tomLocalServicePeerOf(client);
    _check(peer?.pid == pid, 'the process answering is this one');
    client.destroy();
    await server.close();
    await runtime.release();
  } finally {
    scratch.deleteSync(recursive: true);
  }
  _check(
    tomLocalDataDirectory(name: 'DemoApp').isNotEmpty,
    'the data directory is named for this OS',
  );
}
