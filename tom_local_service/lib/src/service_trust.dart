// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// Who answers on a service's endpoint, before a client sends anything
/// that matters (a password, a key):
///
/// - the runtime directory and the endpoint socket belong to this user and
///   are closed to everyone else (0700 / 0600; on Windows the directory's
///   ACL grants only the user and SYSTEM);
/// - the process at the other end runs as this user (`SO_PEERCRED` on
///   Linux, `LOCAL_PEERPID` and `LOCAL_PEERCRED` on macOS, on Windows the
///   owner of the TCP connection's other end, `GetExtendedTcpTable`, and
///   its token's SID);
/// - that process is one of the service executables expected here.
///
/// What is measured ([TomLocalEndpointFacts]) is kept apart from the
/// decision ([tomLocalJudgeService]), which is tested with recorded facts.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'peer_check.dart';
import 'windows_acl.dart';

/// What the user can do about an endpoint refused for [reason] (a
/// [TomLocalUntrustedReason.wireName]), in a sentence or two; the refusal's
/// message says what is wrong. [service] names the service in it.
String tomLocalUntrustedAdvice(String? reason, {String service = 'service'}) =>
    switch (reason) {
      'owner' =>
        'Another user\'s directory or file is where this user\'s $service '
            'would be. Nothing was sent. Point the runtime directory at one '
            'of your own, or have the one named removed, then start the '
            '$service again.',
      'mode' =>
        'Others can reach the $service\'s directory or socket. Nothing was '
            'sent. Close them to others and run this again: chmod 700 on '
            'the runtime directory and chmod 600 on its sockets; on Windows '
            'only you and SYSTEM in the directory\'s access list.',
      'peer_user' =>
        'A process of another user answers where this user\'s $service '
            'would. Nothing was sent. Find out what runs there (`ss -xp` on '
            'Linux, `lsof -U` on macOS, `netstat -ano` on Windows) and start '
            'your own $service once it is gone.',
      'peer_executable' =>
        'Something other than the $service that belongs to this program '
            'answers. If it is a $service you installed elsewhere, name its '
            'executable; else stop that process and start the $service '
            'again.',
      _ =>
        'Nothing was sent. Stop whatever answers there and start the '
            '$service.',
    };

/// The process at the other end of a connection to a service.
final class TomLocalServicePeer {
  /// The peer [pid] of [user] running [executable].
  const TomLocalServicePeer({
    required this.pid,
    required this.user,
    required this.executable,
    this.executableHidden = false,
  });

  /// Its process id.
  final int pid;

  /// Its OS user (a number on Linux and macOS, a SID string on Windows), or
  /// null when it could not be read.
  final Object? user;

  /// Its executable's real path, or null when it could not be read.
  final String? executable;

  /// Whether the OS refuses to show the executable of this process to its
  /// own user: Linux, for a process that made itself not dumpable (as the
  /// service does at its start, so no process of the user reads its
  /// memory). Such a peer's executable cannot be checked.
  final bool executableHidden;
}

/// What was measured of an endpoint.
final class TomLocalEndpointFacts {
  /// The facts.
  const TomLocalEndpointFacts({
    required this.operatingSystem,
    required this.ownUser,
    required this.ownPid,
    this.directory,
    this.socket,
    this.directoryGrantees,
    this.peer,
  });

  /// `linux`, `macos` or `windows`.
  final String operatingSystem;

  /// This process's OS user (as [TomLocalServicePeer.user]), or null.
  final Object? ownUser;

  /// This process's id.
  final int ownPid;

  /// Linux and macOS: the runtime directory itself (not what a link there
  /// points to), or null when it could not be read.
  final TomLocalFileFacts? directory;

  /// Linux and macOS: the endpoint socket, or null when it could not be
  /// read.
  final TomLocalFileFacts? socket;

  /// Windows: who the runtime directory's ACL grants, or null when it could
  /// not be read.
  final Set<String>? directoryGrantees;

  /// The process at the other end, or null when it could not be measured.
  final TomLocalServicePeer? peer;
}

/// Why the endpoint of [facts] is not this user's service, or null when it
/// is: its files ([tomLocalJudgeEndpointFiles]), then the process
/// answering ([tomLocalJudgeServicePeer]).
TomLocalUntrusted? tomLocalJudgeService(
  TomLocalEndpointFacts facts, {
  required Set<String> executables,
  bool Function(Set<String> grantees) userOnly = tomLocalWindowsUserOnly,
  String Function(String userSid)? windowsServiceName,
  String? hint,
}) =>
    tomLocalJudgeEndpointFiles(facts, userOnly: userOnly) ??
    tomLocalJudgeServicePeer(
      facts,
      executables: executables,
      windowsServiceName: windowsServiceName,
      hint: hint,
    );

/// Why the files of [facts]' endpoint are not this user's alone (the
/// runtime directory and the endpoint socket; on Windows the directory's
/// ACL, [userOnly] saying whether its grantees are only this user and
/// SYSTEM), or null when they are. Judged before the connection is opened.
TomLocalUntrusted? tomLocalJudgeEndpointFiles(
  TomLocalEndpointFacts facts, {
  bool Function(Set<String> grantees) userOnly = tomLocalWindowsUserOnly,
  String socketName = 'endpoint socket',
}) {
  if (facts.operatingSystem == 'windows') {
    final grantees = facts.directoryGrantees;
    if (grantees == null) {
      return (
        reason: TomLocalUntrustedReason.owner,
        message: 'the runtime directory\'s access list cannot be read',
      );
    }
    if (!userOnly(grantees)) {
      return (
        reason: TomLocalUntrustedReason.mode,
        message:
            'the runtime directory grants others access '
            '(${grantees.join(', ')})',
      );
    }
  } else {
    for (final (what, file, type) in [
      ('runtime directory', facts.directory, 'directory'),
      (socketName, facts.socket, 'socket'),
    ]) {
      final why = tomLocalJudgeFile(what, file, type, facts.ownUser);
      if (why != null) return why;
    }
  }
  return null;
}

/// Why the process answering on [facts]' endpoint is not the service
/// expected, or null when it is: it runs as this user (or on Windows as the
/// service [windowsServiceName] names for the user) and is one of
/// [executables] (real paths). Judged once connected, before anything is
/// sent. [hint] ends a `peer_executable` refusal (how to name another
/// executable).
TomLocalUntrusted? tomLocalJudgeServicePeer(
  TomLocalEndpointFacts facts, {
  required Set<String> executables,
  String Function(String userSid)? windowsServiceName,
  String? hint,
}) {
  final windows = facts.operatingSystem == 'windows';
  final peer = facts.peer;
  if (peer == null) {
    return (
      reason: TomLocalUntrustedReason.peerUser,
      message: 'the process answering on the endpoint cannot be read',
    );
  }
  // The user's own process, or on Windows the account of the service an
  // installer made for this user.
  if (!tomLocalPeerIsOwn(
    peer.user,
    facts.ownUser,
    windowsServiceName: windowsServiceName,
  )) {
    return (
      reason: TomLocalUntrustedReason.peerUser,
      message:
          'the process answering (pid ${peer.pid}) runs as '
          '${peer.user ?? 'a user that cannot be read'}, not as this user',
    );
  }
  // This very process serves the endpoint (a service run in-process).
  if (peer.pid == facts.ownPid) return null;
  final exe = peer.executable;
  if (exe == null) {
    // The one case the OS hides it from its own user (see
    // TomLocalServicePeer.executableHidden): nothing to compare.
    if (peer.executableHidden) return null;
    return (
      reason: TomLocalUntrustedReason.peerExecutable,
      message:
          'the executable of the process answering (pid ${peer.pid}) '
          'cannot be read',
    );
  }
  bool same(String a, String b) =>
      windows ? a.toLowerCase() == b.toLowerCase() : a == b;
  if (!executables.any((e) => same(e, exe))) {
    return (
      reason: TomLocalUntrustedReason.peerExecutable,
      message:
          'the process answering (pid ${peer.pid}) is $exe, not the '
          'service expected '
          '(${executables.isEmpty ? 'none found' : executables.join(', ')})'
          '${hint == null ? '' : '. $hint'}',
    );
  }
  return null;
}

/// [path] with its links resolved, or as it is when it does not exist.
String tomLocalRealExecutable(String path) {
  try {
    return File(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return path;
  }
}

/// Reads the facts of an endpoint.
abstract interface class TomLocalEndpointInspector {
  /// The facts of the runtime [directory] and the endpoint [socket] (Linux
  /// and macOS) before the connection is opened.
  TomLocalEndpointFacts files(String directory, {String? socket});

  /// [facts] with the process at the other end of [socket].
  TomLocalEndpointFacts withPeer(TomLocalEndpointFacts facts, Socket socket);
}

/// The inspector of this OS.
final class TomLocalSystemEndpointInspector
    implements TomLocalEndpointInspector {
  /// The inspector.
  const TomLocalSystemEndpointInspector();

  @override
  TomLocalEndpointFacts files(String directory, {String? socket}) {
    final own = tomLocalOwnUser();
    if (Platform.isWindows) {
      Set<String>? grantees;
      try {
        grantees = tomLocalWindowsGranteesSync(directory);
      } on FileSystemException {
        grantees = null;
      }
      return TomLocalEndpointFacts(
        operatingSystem: 'windows',
        ownUser: own,
        ownPid: pid,
        directoryGrantees: grantees,
      );
    }
    final stats = tomLocalStatFiles([directory, ?socket]);
    return TomLocalEndpointFacts(
      operatingSystem: Platform.operatingSystem,
      ownUser: own,
      ownPid: pid,
      directory: stats[directory],
      socket: socket == null ? null : stats[socket],
    );
  }

  @override
  TomLocalEndpointFacts withPeer(TomLocalEndpointFacts facts, Socket socket) {
    TomLocalServicePeer? peer;
    try {
      peer = tomLocalServicePeerOf(socket);
    } on Object {
      peer = null;
    }
    return TomLocalEndpointFacts(
      operatingSystem: facts.operatingSystem,
      ownUser: facts.ownUser,
      ownPid: facts.ownPid,
      directory: facts.directory,
      socket: facts.socket,
      directoryGrantees: facts.directoryGrantees,
      peer: peer,
    );
  }
}

/// The process at the other end of [socket], a connection this process
/// opened; null when the OS names none.
TomLocalServicePeer? tomLocalServicePeerOf(Socket socket) {
  if (Platform.isLinux) {
    // SO_PEERCRED (SOL_SOCKET 1, option 17): struct ucred {pid, uid, gid}.
    final raw = socket.getRawOption(RawSocketOption(1, 17, Uint8List(12)));
    final data = ByteData.sublistView(raw);
    final peer = data.getInt32(0, Endian.host);
    if (peer <= 0) return null;
    String? exe;
    var hidden = false;
    try {
      exe = tomLocalRealExecutable(Link('/proc/$peer/exe').targetSync());
    } on FileSystemException catch (e) {
      // EACCES (13) / EPERM (1): the process is not dumpable.
      final code = e.osError?.errorCode;
      hidden = code == 13 || code == 1;
    }
    return TomLocalServicePeer(
      pid: peer,
      user: data.getUint32(4, Endian.host),
      executable: exe,
      executableHidden: hidden,
    );
  }
  if (Platform.isMacOS) {
    // LOCAL_PEERPID (SOL_LOCAL 0, option 2) and LOCAL_PEERCRED (option 1):
    // struct xucred {cr_version, cr_uid, ...}.
    final pidRaw = socket.getRawOption(RawSocketOption(0, 2, Uint8List(4)));
    final peer = ByteData.sublistView(pidRaw).getInt32(0, Endian.host);
    if (peer <= 0) return null;
    final cred = socket.getRawOption(RawSocketOption(0, 1, Uint8List(76)));
    final path = _macPath(peer);
    return TomLocalServicePeer(
      pid: peer,
      user: ByteData.sublistView(cred).getUint32(4, Endian.host),
      executable: path == null ? null : tomLocalRealExecutable(path),
    );
  }
  if (Platform.isWindows) {
    // The other end's row: its local port is the service's, its remote
    // port this connection's.
    final peer = tomLocalWindowsTcpOwner(
      localPort: socket.remotePort,
      remotePort: socket.port,
    );
    if (peer == null) return null;
    final path = tomLocalWindowsProcessImage(peer);
    return TomLocalServicePeer(
      pid: peer,
      user: tomLocalWindowsProcessSid(peer),
      executable: path == null ? null : tomLocalRealExecutable(path),
    );
  }
  return null;
}

// ── macOS ────────────────────────────────────────────────────────────────

String? _macPath(int pid) {
  final procPidPath = DynamicLibrary.process()
      .lookupFunction<
        Int32 Function(Int32, Pointer<Uint8>, Uint32),
        int Function(int, Pointer<Uint8>, int)
      >('proc_pidpath');
  final buf = calloc<Uint8>(4096);
  try {
    final n = procPidPath(pid, buf, 4096);
    return n <= 0 ? null : utf8.decode(buf.asTypedList(n));
  } finally {
    calloc.free(buf);
  }
}
