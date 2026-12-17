// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

// Who answers on a service's endpoint: the decision with recorded facts (a
// directory or socket of another owner or mode, a peer of another user, a
// peer that is not the service executable, a hidden executable, Windows'
// grantees), `stat`'s lines, and on Linux and macOS the real thing: a Unix
// socket served by another process, its directory and socket loosened. In
// every refusal nothing was sent. Demo data only.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_local_service/tom_local_service.dart';

const _service = '/opt/demo/bin/demo_service';

TomLocalEndpointFacts _posix({
  int me = 1000,
  TomLocalFileFacts? directory = (owner: 1000, mode: 448, type: 'directory'),
  TomLocalFileFacts? socket = (owner: 1000, mode: 384, type: 'socket'),
  TomLocalServicePeer? peer = const TomLocalServicePeer(
    pid: 4711,
    user: 1000,
    executable: _service,
  ),
}) => TomLocalEndpointFacts(
  operatingSystem: 'linux',
  ownUser: me,
  ownPid: 100,
  directory: directory,
  socket: socket,
  peer: peer,
);

TomLocalEndpointFacts _windows({
  Set<String>? grantees = const {'demo', 'system'},
  TomLocalServicePeer? peer = const TomLocalServicePeer(
    pid: 4711,
    user: 'S-1-5-21-1-2-3-1001',
    executable: r'C:\Tools\demo\bin\demo_service.exe',
  ),
}) => TomLocalEndpointFacts(
  operatingSystem: 'windows',
  ownUser: 'S-1-5-21-1-2-3-1001',
  ownPid: 100,
  directoryGrantees: grantees,
  peer: peer,
);

String? _why(
  TomLocalEndpointFacts facts, {
  Set<String> executables = const {_service},
}) => tomLocalJudgeService(
  facts,
  executables: executables,
  userOnly: (g) => g.every((x) => x == 'demo' || x == 'system'),
)?.reason.wireName;

void main() {
  group('the decision, with recorded facts', () {
    test('this user\'s directory, socket and service pass', () {
      expect(_why(_posix()), isNull);
      expect(
        _why(_windows(), executables: {r'c:\tools\demo\bin\DEMO_SERVICE.EXE'}),
        isNull,
        reason: 'Windows paths compare without case',
      );
    });

    test('a directory or socket of another owner: owner', () {
      expect(
        _why(_posix(directory: (owner: 1001, mode: 448, type: 'directory'))),
        'owner',
      );
      expect(
        _why(_posix(socket: (owner: 0, mode: 384, type: 'socket'))),
        'owner',
      );
      // What is there is not what is expected: a link in /tmp, a file.
      expect(
        _why(_posix(directory: (owner: 1000, mode: 511, type: 'link'))),
        'owner',
      );
      expect(
        _why(_posix(socket: (owner: 1000, mode: 384, type: 'file'))),
        'owner',
      );
      expect(_why(_posix(directory: null)), 'owner');
      expect(_why(_posix(socket: null)), 'owner');
    });

    test('a directory or socket open to others: mode', () {
      // 0750, 0701, 0660.
      for (final mode in [488, 449]) {
        expect(
          _why(_posix(directory: (owner: 1000, mode: mode, type: 'directory'))),
          'mode',
          reason: mode.toRadixString(8),
        );
      }
      expect(
        _why(_posix(socket: (owner: 1000, mode: 432, type: 'socket'))),
        'mode',
      );
      expect(_why(_windows(grantees: {'demo', 'system', 'users'})), 'mode');
      expect(_why(_windows(grantees: null)), 'owner');
    });

    test('a peer of another user, or one that cannot be read: peer_user', () {
      expect(
        _why(
          _posix(
            peer: const TomLocalServicePeer(
              pid: 4711,
              user: 1001,
              executable: _service,
            ),
          ),
        ),
        'peer_user',
      );
      expect(_why(_posix(peer: null)), 'peer_user');
      expect(
        _why(
          _windows(
            peer: const TomLocalServicePeer(
              pid: 4711,
              user: null,
              executable: r'C:\Tools\demo\bin\demo_service.exe',
            ),
          ),
        ),
        'peer_user',
      );
    });

    test('a peer that is not the service executable: peer_executable', () {
      const impostor = TomLocalServicePeer(
        pid: 4711,
        user: 1000,
        executable: '/tmp/x/demo_service',
      );
      final verdict = tomLocalJudgeService(
        _posix(peer: impostor),
        executables: {_service},
      )!;
      expect(verdict.reason, TomLocalUntrustedReason.peerExecutable);
      expect(verdict.message, contains('/tmp/x/demo_service'));
      expect(verdict.message, isNot(contains('null')));
      // No executable read, and not because the OS hides it.
      expect(
        _why(
          _posix(
            peer: const TomLocalServicePeer(
              pid: 4711,
              user: 1000,
              executable: null,
            ),
          ),
        ),
        'peer_executable',
      );
      expect(_why(_posix(), executables: const {}), 'peer_executable');
    });

    test('Linux hides a hardened service\'s executable from its own user: '
        'the user is checked, the executable cannot be', () {
      const hidden = TomLocalServicePeer(
        pid: 4711,
        user: 1000,
        executable: null,
        executableHidden: true,
      );
      expect(_why(_posix(peer: hidden)), isNull);
      expect(
        _why(
          _posix(
            peer: const TomLocalServicePeer(
              pid: 4711,
              user: 1001,
              executable: null,
              executableHidden: true,
            ),
          ),
        ),
        'peer_user',
      );
    });

    test('this very process serving the endpoint passes', () {
      expect(
        _why(
          _posix(
            peer: const TomLocalServicePeer(
              pid: 100,
              user: 1000,
              executable: '/usr/bin/dart',
            ),
          ),
        ),
        isNull,
      );
    });

    test('the files are judged before the peer', () {
      final facts = _posix(
        directory: (owner: 1001, mode: 448, type: 'directory'),
        peer: null,
      );
      expect(tomLocalJudgeEndpointFiles(facts)!.reason.wireName, 'owner');
      expect(tomLocalJudgeEndpointFiles(_posix(peer: null)), isNull);
    });
  });

  test('stat\'s lines: the owner and the raw mode in hex', () {
    expect(tomLocalParseStat('501 41c0'), (
      owner: 501,
      mode: 448,
      type: 'directory',
    ));
    expect(tomLocalParseStat('501 c180'), (
      owner: 501,
      mode: 384,
      type: 'socket',
    ));
    expect(tomLocalParseStat('1000 a1ff')!.type, 'link');
    expect(tomLocalParseStat('1000 81a4'), (
      owner: 1000,
      mode: 420,
      type: 'file',
    ));
    // /tmp itself (1777): open to others.
    expect(tomLocalParseStat('0 43ff')!.mode % 64, isNot(0));
    expect(tomLocalParseStat('0 21b6')!.type, 'other');
    expect(tomLocalParseStat('x c180'), isNull);
    expect(tomLocalParseStat('501 zz'), isNull);
    expect(tomLocalParseStat('501 c180 Socket'), isNull);
    expect(tomLocalParseStat(''), isNull);
  });

  test('a hint ends a peer_executable refusal', () {
    final verdict = tomLocalJudgeService(
      _posix(
        peer: const TomLocalServicePeer(
          pid: 4711,
          user: 1000,
          executable: '/tmp/x/demo_service',
        ),
      ),
      executables: {_service},
      hint: 'name it in DEMO_SERVICE',
    )!;
    expect(verdict.message, endsWith('. name it in DEMO_SERVICE'));
  });

  test('Windows: the service an installer made for the user answers for '
      'it, when the program names it', () {
    String name(String sid) => 'DemoService-$sid';
    final facts = _windows(
      peer: TomLocalServicePeer(
        pid: 4711,
        user: tomLocalWindowsServiceSid(name('S-1-5-21-1-2-3-1001')),
        executable: r'C:\Tools\demo\bin\demo_service.exe',
      ),
    );
    expect(_why(facts), 'peer_user');
    expect(
      tomLocalJudgeService(
        facts,
        executables: {r'C:\Tools\demo\bin\demo_service.exe'},
        userOnly: (g) => g.every((x) => x == 'demo' || x == 'system'),
        windowsServiceName: name,
      ),
      isNull,
    );
  });

  test('every reason has its advice', () {
    expect(tomLocalUntrustedAdvice('mode'), contains('chmod 700'));
    expect(
      tomLocalUntrustedAdvice('owner', service: 'demo service'),
      contains('demo service'),
    );
    for (final reason in TomLocalUntrustedReason.values) {
      expect(tomLocalUntrustedAdvice(reason.wireName), isNotEmpty);
    }
  });

  group('a real endpoint', () {
    late Directory dir;
    late String sock;

    setUp(() {
      // A short path: a Unix socket's is limited to about 100 bytes.
      dir = Directory.systemTemp.createTempSync('tls');
      Process.runSync('chmod', ['700', dir.path]);
      sock = '${dir.path}/admin.sock';
    });

    tearDown(() {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    Future<(Process, List<String>)> impostor({bool hardened = false}) async {
      final script = File('${dir.path}/impostor.dart')
        ..writeAsStringSync(_impostor);
      final process = await Process.start(Platform.resolvedExecutable, [
        script.path,
        sock,
        if (hardened) 'hardened',
      ]);
      addTearDown(process.kill);
      final lines = <String>[];
      final ready = Completer<void>();
      process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            if (line == 'ready') {
              ready.complete();
            } else {
              lines.add(line);
            }
          });
      await ready.future.timeout(const Duration(seconds: 60));
      return (process, lines);
    }

    /// The facts of the endpoint as a client measures them, connected.
    Future<TomLocalEndpointFacts> measure() async {
      const inspector = TomLocalSystemEndpointInspector();
      final files = inspector.files(dir.path, socket: sock);
      final socket = await Socket.connect(
        InternetAddress(sock, type: InternetAddressType.unix),
        0,
      );
      try {
        return inspector.withPeer(files, socket);
      } finally {
        socket.destroy();
      }
    }

    test('another process answering in the service\'s place: '
        'peer_executable; named as expected, it passes', () async {
      final (process, lines) = await impostor();
      final facts = await measure();
      expect(tomLocalJudgeEndpointFiles(facts), isNull);
      final verdict = tomLocalJudgeService(facts, executables: {_service})!;
      expect(verdict.reason, TomLocalUntrustedReason.peerExecutable);
      expect(verdict.message, contains('pid ${process.pid}'));
      // The executable measured: the Dart VM the `dart` command started.
      final measured = facts.peer!.executable!;
      expect(File(measured).existsSync(), isTrue);
      expect(tomLocalJudgeService(facts, executables: {measured}), isNull);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(lines, isEmpty, reason: 'nothing was sent');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('its files loosened: mode, before anything is sent', () async {
      await impostor();
      Process.runSync('chmod', ['644', sock]);
      expect(
        tomLocalJudgeEndpointFiles(
          const TomLocalSystemEndpointInspector().files(dir.path, socket: sock),
        )!.reason.wireName,
        'mode',
      );
      Process.runSync('chmod', ['755', dir.path]);
      expect(
        tomLocalJudgeEndpointFiles(
          const TomLocalSystemEndpointInspector().files(dir.path, socket: sock),
        )!.reason.wireName,
        'mode',
      );
    }, timeout: const Timeout(Duration(minutes: 2)));

    test(
      'Linux: a process that made itself not dumpable hides its executable '
      'from its own user; its user is still checked',
      () async {
        await impostor(hardened: true);
        final facts = await measure();
        expect(facts.peer!.user, tomLocalOwnUser());
        expect(facts.peer!.executable, isNull);
        expect(facts.peer!.executableHidden, isTrue);
        expect(tomLocalJudgeService(facts, executables: {_service}), isNull);
      },
      testOn: 'linux',
      timeout: const Timeout(Duration(minutes: 2)),
    );
  }, testOn: '!windows');

  test('the service\'s own check at its start (TomLocalRuntime.check): a '
      'directory open to others, and a link where the directory should be '
      '(as another user could leave in /tmp), are refused and left as they '
      'are', () async {
    final dir = Directory.systemTemp.createTempSync('tls');
    addTearDown(() => dir.deleteSync(recursive: true));
    final real = Directory('${dir.path}/real')..createSync();
    Process.runSync('chmod', ['700', real.path]);
    await TomLocalRuntime(real.path, transport: TomLocalTransport.unix).check();

    final link = Link('${dir.path}/link')..createSync(real.path);
    await expectLater(
      TomLocalRuntime(link.path, transport: TomLocalTransport.unix).prepare(),
      throwsA(
        isA<TomLocalRuntimeException>().having(
          (e) => e.message,
          'message',
          contains('is no directory (link)'),
        ),
      ),
    );
    expect(link.existsSync(), isTrue, reason: 'left as it is');

    Process.runSync('chmod', ['755', real.path]);
    await expectLater(
      TomLocalRuntime(real.path, transport: TomLocalTransport.unix).prepare(),
      throwsA(
        isA<TomLocalRuntimeException>().having(
          (e) => e.message,
          'message',
          contains('open to others (mode 755)'),
        ),
      ),
    );
    expect(FileStat.statSync(real.path).mode % 512, 493, reason: 'not changed');
  }, testOn: '!windows');
}

/// A process that serves the socket as a service would, printing every
/// message it is sent; with a second argument it first makes itself not
/// dumpable, as a hardened service does on Linux.
const _impostor = r"""
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

void main(List<String> args) async {
  if (args.length > 1) {
    DynamicLibrary.process().lookupFunction<
      Int32 Function(Int32, Uint64, Uint64, Uint64, Uint64),
      int Function(int, int, int, int, int)
    >('prctl')(4, 0, 0, 0, 0);
  }
  final server = await ServerSocket.bind(
    InternetAddress(args.first, type: InternetAddressType.unix),
    0,
  );
  Process.runSync('chmod', ['600', args.first]);
  print('ready');
  server.listen((socket) {
    socket.done.catchError((Object _) => socket);
    socket.listen((bytes) {
      print(utf8.decode(bytes, allowMalformed: true));
      socket.destroy();
    }, onError: (Object _) {});
  });
}
""";
