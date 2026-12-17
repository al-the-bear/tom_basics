// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// Who answers a client: the runtime directory and the socket are the
/// user's alone, and the process answering runs as the user; else the
/// endpoint is refused and nothing is sent. Demo data only.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_local_service/tom_local_service.dart';

const _own = 501;

/// Recorded facts: [files] by path (a path missing from it does not exist,
/// one mapped to null cannot be read), the peer [peer].
final class _Recorded implements TomLocalClientInspector {
  _Recorded(this.files, {this.peer = _own});

  final Map<String, TomLocalFileFacts?> files;
  final Object? peer;

  @override
  bool exists(String path) => files.containsKey(path);

  @override
  TomLocalFileFacts? lstat(String path) => files[path];

  @override
  Object? ownUser() => _own;

  @override
  Object? peerUser(Socket socket) => peer;
}

const _directory = '/tmp/demo-501';
const _socket = '/tmp/demo-501/client.sock';

const TomLocalFileFacts _dir = (owner: _own, mode: 0x1C0, type: 'directory');
const TomLocalFileFacts _sock = (owner: _own, mode: 0x180, type: 'socket');

Matcher _untrusted(String reason) => throwsA(
  isA<TomLocalUntrustedException>().having(
    (e) => e.reason.wireName,
    'reason',
    reason,
  ),
);

void main() {
  group('the files (check 1)', () {
    void check(Map<String, TomLocalFileFacts?> files) => tomLocalCheckFiles([
      ('runtime directory', _directory, 'directory'),
      ('client socket', _socket, 'socket'),
    ], inspector: _Recorded(files));

    test('the user\'s own directory (0700) and socket (0600) pass', () {
      check({_directory: _dir, _socket: _sock});
    });

    test('a missing directory or socket: nothing runs there', () {
      expect(() => check({}), throwsA(isA<TomLocalEndpointMissing>()));
      expect(
        () => check({_directory: _dir}),
        throwsA(
          isA<TomLocalEndpointMissing>().having(
            (e) => e.what,
            'what',
            'client socket',
          ),
        ),
      );
    });

    for (final (name, dir, sock, reason) in [
      (
        'a directory of another user',
        (owner: 1002, mode: 0x1C0, type: 'directory'),
        _sock,
        'owner',
      ),
      (
        'a link where the directory should be',
        (owner: _own, mode: 0x1FF, type: 'link'),
        _sock,
        'owner',
      ),
      (
        'a directory open to others (0755)',
        (owner: _own, mode: 0x1ED, type: 'directory'),
        _sock,
        'mode',
      ),
      (
        'a directory open to its group (0750)',
        (owner: _own, mode: 0x1E8, type: 'directory'),
        _sock,
        'mode',
      ),
      (
        'a socket of another user',
        _dir,
        (owner: 0, mode: 0x180, type: 'socket'),
        'owner',
      ),
      (
        'a file where the socket should be',
        _dir,
        (owner: _own, mode: 0x180, type: 'file'),
        'owner',
      ),
      (
        'a socket open to others (0666)',
        _dir,
        (owner: _own, mode: 0x1B6, type: 'socket'),
        'mode',
      ),
    ]) {
      test('$name: untrusted, $reason', () {
        expect(
          () => check({_directory: dir, _socket: sock}),
          _untrusted(reason),
        );
      });
    }

    test('a directory that cannot be read: untrusted, owner', () {
      expect(() => check({_directory: null}), _untrusted('owner'));
    });
  });

  group('the process answering (check 2)', () {
    late ServerSocket server;
    late Socket socket;

    setUp(() async {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) {});
      socket = await Socket.connect(InternetAddress.loopbackIPv4, server.port);
    });

    tearDown(() async {
      socket.destroy();
      await server.close();
    });

    test('the user\'s own process passes', () {
      tomLocalCheckPeer(socket, inspector: _Recorded({}));
    });

    test('a process of another user: untrusted, peer_user', () {
      expect(
        () => tomLocalCheckPeer(socket, inspector: _Recorded({}, peer: 0)),
        _untrusted('peer_user'),
      );
    });

    test('a peer that cannot be measured: untrusted, peer_user', () {
      expect(
        () => tomLocalCheckPeer(socket, inspector: _Recorded({}, peer: null)),
        _untrusted('peer_user'),
      );
    });
  });

  group('Windows service accounts', () {
    test('a service\'s virtual account SID is what `sc showsid` shows', () {
      // NT SERVICE\TrustedInstaller.
      expect(
        tomLocalWindowsServiceSid('TrustedInstaller'),
        'S-1-5-80-956008885-3418522649-1831038044-1853292631-2271478464',
      );
      expect(
        tomLocalWindowsAdminSids,
        contains(tomLocalWindowsServiceSid('TrustedInstaller')),
      );
    });

    test('the service an installer made for the user answers for the user, '
        'when the program names it', () {
      const user = 'S-1-5-21-1-2-3-1001';
      String name(String sid) => 'DemoService-$sid';
      final service = tomLocalWindowsServiceSid(name(user));
      expect(tomLocalPeerIsOwn(user, user), isTrue);
      expect(tomLocalPeerIsOwn(service, user), isFalse);
      expect(
        tomLocalPeerIsOwn(service, user, windowsServiceName: name),
        isTrue,
      );
      expect(
        tomLocalPeerIsOwn(
          'S-1-5-21-1-2-3-1002',
          user,
          windowsServiceName: name,
        ),
        isFalse,
      );
      expect(tomLocalPeerIsOwn(null, user), isFalse);
    });
  });

  group('this OS', () {
    test('lstat reads a directory, a link and a socket themselves', () async {
      final root = Directory.systemTemp.createTempSync('tlsp');
      addTearDown(() => root.deleteSync(recursive: true));
      Process.runSync('chmod', ['700', root.path]);
      final dir = tomLocalLstat(root.path)!;
      expect(dir.type, 'directory');
      // The permission bits (a setgid directory above may add 02000).
      expect(dir.mode & 0x1FF, 0x1C0);
      expect(dir.owner, tomLocalOwnUser());
      Link('${root.path}/link').createSync('.');
      expect(tomLocalLstat('${root.path}/link')!.type, 'link');
      final server = await ServerSocket.bind(
        InternetAddress('${root.path}/s.sock', type: InternetAddressType.unix),
        0,
      );
      addTearDown(server.close);
      expect(tomLocalLstat('${root.path}/s.sock')!.type, 'socket');
      expect(tomLocalLstat('${root.path}/missing'), isNull);
    }, testOn: '!windows');

    test('the peer of a connection to this process is this user', () async {
      final root = Directory.systemTemp.createTempSync('tlsp');
      addTearDown(() => root.deleteSync(recursive: true));
      final Socket socket;
      final ServerSocket server;
      if (Platform.isWindows) {
        server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((s) {});
        socket = await Socket.connect(
          InternetAddress.loopbackIPv4,
          server.port,
        );
      } else {
        final address = InternetAddress(
          '${root.path}/s.sock',
          type: InternetAddressType.unix,
        );
        server = await ServerSocket.bind(address, 0);
        server.listen((s) {});
        socket = await Socket.connect(address, 0);
      }
      addTearDown(() async {
        socket.destroy();
        await server.close();
      });
      expect(tomLocalPeerUser(socket), isNotNull);
      expect(tomLocalPeerUser(socket), tomLocalOwnUser());
      tomLocalCheckPeer(socket);
    });

    test('a runtime directory open to others is refused before anything is '
        'sent; closed again, it passes', () async {
      final root = Directory.systemTemp.createTempSync('tlsp');
      addTearDown(() => root.deleteSync(recursive: true));
      final sock = '${root.path}/client.sock';
      final server = await ServerSocket.bind(
        InternetAddress(sock, type: InternetAddressType.unix),
        0,
      );
      addTearDown(server.close);
      var connections = 0;
      server.listen((s) {
        connections++;
        s.destroy();
      });
      Process.runSync('chmod', ['600', sock]);
      final files = [
        ('runtime directory', root.path, 'directory'),
        ('client socket', sock, 'socket'),
      ];
      Process.runSync('chmod', ['755', root.path]);
      expect(() => tomLocalCheckFiles(files), _untrusted('mode'));
      expect(connections, 0);
      Process.runSync('chmod', ['700', root.path]);
      tomLocalCheckFiles(files);
    }, testOn: '!windows');
  });
}
