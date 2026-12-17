// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// Who answers on a local endpoint: what a client measures of a local
/// service before it sends anything, and the judgement of its files. The
/// runtime directory and the endpoint (a Unix socket) must be the user's
/// alone, and the process answering must run as the user; a check that
/// fails refuses the endpoint before a byte is sent. The executable of the
/// process answering is checked by `service_trust.dart`.
library;

import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha1;
import 'package:ffi/ffi.dart';

/// Why an endpoint is not trusted (its [wireName] is what a refusal carries).
enum TomLocalUntrustedReason {
  /// The runtime directory or the socket belongs to another user, or is no
  /// directory / socket.
  owner('owner'),

  /// The runtime directory or the socket is open to others.
  mode('mode'),

  /// The process answering runs as another user, or cannot be measured.
  peerUser('peer_user'),

  /// The process answering is not the executable expected here.
  peerExecutable('peer_executable');

  const TomLocalUntrustedReason(this.wireName);

  /// The reason as a refusal carries it.
  final String wireName;
}

/// A file as the check reads it: its owner's numeric id, its permission
/// bits and what it is.
typedef TomLocalFileFacts = ({int owner, int mode, String type});

/// A verdict against an endpoint: the reason and a sentence for the user.
typedef TomLocalUntrusted = ({TomLocalUntrustedReason reason, String message});

/// Why [file] (the [what], on Linux or macOS) is not [ownUser]'s alone, or
/// null when it is: it is a [type] itself (no link to one), belongs to the
/// user and gives group and others nothing.
TomLocalUntrusted? tomLocalJudgeFile(
  String what,
  TomLocalFileFacts? file,
  String type,
  Object? ownUser,
) {
  if (file == null) {
    return (
      reason: TomLocalUntrustedReason.owner,
      message: 'the $what cannot be read',
    );
  }
  if (file.type != type) {
    return (
      reason: TomLocalUntrustedReason.owner,
      message: 'the $what is no $type (${file.type})',
    );
  }
  if (ownUser == null || file.owner != ownUser) {
    return (
      reason: TomLocalUntrustedReason.owner,
      message:
          'the $what belongs to user ${file.owner}, not to this user '
          '($ownUser)',
    );
  }
  if (file.mode & 0x3F != 0) {
    return (
      reason: TomLocalUntrustedReason.mode,
      message:
          'the $what is open to others (mode '
          '${(file.mode & 0x1FF).toRadixString(8)})',
    );
  }
  return null;
}

/// The numeric id of this process's user (POSIX `getuid`); null on
/// Windows.
int? tomLocalCurrentUid() {
  if (Platform.isWindows) return null;
  final getuid = DynamicLibrary.process()
      .lookupFunction<Uint32 Function(), int Function()>('getuid');
  return getuid();
}

/// This process's OS user: a number on Linux and macOS, a SID string on
/// Windows; null when it cannot be read.
Object? tomLocalOwnUser() {
  try {
    return Platform.isWindows
        ? tomLocalWindowsProcessSid(pid)
        : tomLocalCurrentUid();
  } on Object {
    return null;
  }
}

/// The facts of [path] itself (a link is not followed), read with
/// `lstat`, or null when it cannot be read (also when it does not exist).
TomLocalFileFacts? tomLocalLstat(String path) {
  final viaCall = _lstatCall(path);
  if (viaCall != _unavailable) return viaCall as TomLocalFileFacts?;
  return _statCommand(path);
}

const Object _unavailable = Object();

/// `lstat` through the C library: the facts, null when it fails, or
/// [_unavailable] when this platform's layout of `struct stat` is not known
/// here (then the `stat` command reads it).
Object? _lstatCall(String path) {
  if (Platform.isMacOS) {
    // struct stat (64-bit inodes): st_dev i32 @0, st_mode u16 @4,
    // st_nlink u16 @6, st_ino u64 @8, st_uid u32 @16.
    final call = _lookupLstat(['lstat\$INODE64', 'lstat']);
    if (call == null) return _unavailable;
    return _lstatWith(
      path,
      (p, b) => call(p, b),
      modeAt: 4,
      modeBytes: 2,
      uidAt: 16,
    );
  }
  if (Platform.isLinux) {
    final ({int modeAt, int uidAt, int version})? layout =
        switch (Abi.current()) {
          // x86_64: st_dev u64, st_ino u64, st_nlink u64, st_mode u32 @24,
          // st_uid u32 @28.
          Abi.linuxX64 => (modeAt: 24, uidAt: 28, version: 1),
          // The generic layout (aarch64, riscv64): st_dev u64, st_ino u64,
          // st_mode u32 @16, st_nlink u32, st_uid u32 @24.
          Abi.linuxArm64 ||
          Abi.linuxRiscv64 => (modeAt: 16, uidAt: 24, version: 0),
          _ => null,
        };
    if (layout == null) return _unavailable;
    final call = _lookupLstat(['lstat']);
    if (call != null) {
      return _lstatWith(
        path,
        (p, b) => call(p, b),
        modeAt: layout.modeAt,
        modeBytes: 4,
        uidAt: layout.uidAt,
      );
    }
    // glibc before 2.33 exports only __lxstat(version, path, buf).
    final DynamicLibrary libc = DynamicLibrary.process();
    if (!libc.providesSymbol('__lxstat')) return _unavailable;
    final lxstat = libc
        .lookupFunction<
          Int32 Function(Int32, Pointer<Utf8>, Pointer<Uint8>),
          int Function(int, Pointer<Utf8>, Pointer<Uint8>)
        >('__lxstat');
    return _lstatWith(
      path,
      (p, b) => lxstat(layout.version, p, b),
      modeAt: layout.modeAt,
      modeBytes: 4,
      uidAt: layout.uidAt,
    );
  }
  return _unavailable;
}

int Function(Pointer<Utf8>, Pointer<Uint8>)? _lookupLstat(List<String> names) {
  final libc = DynamicLibrary.process();
  for (final name in names) {
    if (libc.providesSymbol(name)) {
      return libc.lookupFunction<
        Int32 Function(Pointer<Utf8>, Pointer<Uint8>),
        int Function(Pointer<Utf8>, Pointer<Uint8>)
      >(name);
    }
  }
  return null;
}

TomLocalFileFacts? _lstatWith(
  String path,
  int Function(Pointer<Utf8>, Pointer<Uint8>) call, {
  required int modeAt,
  required int modeBytes,
  required int uidAt,
}) {
  final name = path.toNativeUtf8();
  final buf = calloc<Uint8>(512);
  try {
    if (call(name, buf) != 0) return null;
    final data = ByteData.sublistView(buf.asTypedList(512));
    final raw = modeBytes == 2
        ? data.getUint16(modeAt, Endian.host)
        : data.getUint32(modeAt, Endian.host);
    return (
      owner: data.getUint32(uidAt, Endian.host),
      mode: raw & 0xFFF,
      type: _typeOf(raw),
    );
  } finally {
    calloc
      ..free(name)
      ..free(buf);
  }
}

String _typeOf(int raw) => switch (raw & 0xF000) {
  // S_IFMT: S_IFDIR 0x4000, S_IFSOCK 0xC000, S_IFLNK 0xA000, S_IFREG 0x8000.
  0x4000 => 'directory',
  0xC000 => 'socket',
  0xA000 => 'link',
  0x8000 => 'file',
  _ => 'other',
};

/// Owner, permission bits and type (`directory`, `socket`, `link`, `file`,
/// `other`) of each of [paths] itself (a link is not followed,
/// [tomLocalLstat]); a path that cannot be read is left out.
Map<String, TomLocalFileFacts> tomLocalStatFiles(List<String> paths) => {
  for (final path in paths) path: ?tomLocalLstat(path),
};

/// [path] read with the `stat` command, where `lstat` cannot be called
/// here; null when it cannot be read.
TomLocalFileFacts? _statCommand(String path) {
  // Why synchronous: `stat` returns at once, and a caller in a zone that
  // pumps only its own microtasks (a widget test) would never see an
  // asynchronous process finish. The raw mode in hex, not the type in
  // words: those follow the user's language.
  final result = Process.runSync(
    'stat',
    Platform.isMacOS ? ['-f', '%u %Xp', path] : ['-c', '%u %f', path],
  );
  if (result.exitCode != 0) return null;
  return tomLocalParseStat((result.stdout as String).trim());
}

/// A line `<uid> <raw mode in hex>` of `stat` (`st_mode`: the file type
/// and the permission bits) as the facts, or null.
TomLocalFileFacts? tomLocalParseStat(String line) {
  final parts = line.split(RegExp(r'\s+'));
  if (parts.length != 2) return null;
  final owner = int.tryParse(parts[0]);
  final raw = int.tryParse(parts[1], radix: 16);
  if (owner == null || raw == null) return null;
  return (owner: owner, mode: raw & 0xFFF, type: _typeOf(raw));
}

/// The OS user of the process at the other end of [socket], a connection
/// this process opened: a number on Linux and macOS (a Unix domain socket:
/// `SO_PEERCRED`, `LOCAL_PEERCRED`), a SID string on Windows (a localhost
/// TCP connection: the owner of its other end, `GetExtendedTcpTable`, and
/// its token's user); null when the OS names none.
Object? tomLocalPeerUser(Socket socket) {
  try {
    if (Platform.isLinux) {
      // SO_PEERCRED (SOL_SOCKET 1, option 17): struct ucred {pid, uid, gid}.
      final raw = socket.getRawOption(RawSocketOption(1, 17, Uint8List(12)));
      final data = ByteData.sublistView(raw);
      if (data.getInt32(0, Endian.host) <= 0) return null;
      return data.getUint32(4, Endian.host);
    }
    if (Platform.isMacOS) {
      // LOCAL_PEERCRED (SOL_LOCAL 0, option 1): struct xucred {cr_version,
      // cr_uid, ...}.
      final cred = socket.getRawOption(RawSocketOption(0, 1, Uint8List(76)));
      return ByteData.sublistView(cred).getUint32(4, Endian.host);
    }
    if (Platform.isWindows) {
      final owner = tomLocalWindowsTcpOwner(
        localPort: socket.remotePort,
        remotePort: socket.port,
      );
      return owner == null ? null : tomLocalWindowsProcessSid(owner);
    }
  } on Object {
    return null;
  }
  return null;
}

/// The SID of the virtual account `NT SERVICE\<serviceName>` a Windows
/// service runs as: `S-1-5-80` and the SHA-1 of the upper-cased name in
/// UTF-16LE, read as five little-endian 32-bit numbers (what `sc showsid`
/// shows).
String tomLocalWindowsServiceSid(String serviceName) {
  final units = serviceName.toUpperCase().codeUnits;
  final bytes = Uint8List(units.length * 2);
  for (var i = 0; i < units.length; i++) {
    bytes[2 * i] = units[i] & 0xff;
    bytes[2 * i + 1] = units[i] >> 8;
  }
  final digest = ByteData.sublistView(
    Uint8List.fromList(sha1.convert(bytes).bytes),
  );
  return 'S-1-5-80-${[for (var i = 0; i < 5; i++) digest.getUint32(4 * i, Endian.little)].join('-')}';
}

/// Whether a peer running as [peer] answers for this process's user [own]:
/// the same user, or on Windows the virtual account of the service
/// [windowsServiceName] names for that user (a Windows service an
/// installer made for each user, which only an administrator can create).
bool tomLocalPeerIsOwn(
  Object? peer,
  Object? own, {
  String Function(String userSid)? windowsServiceName,
}) {
  if (peer == null || own == null) return false;
  if (peer == own) return true;
  return windowsServiceName != null &&
      own is String &&
      peer is String &&
      own.startsWith('S-1-5-') &&
      peer == tomLocalWindowsServiceSid(windowsServiceName(own));
}

/// What a client measures of the endpoint it is about to use. The
/// system's, [TomLocalSystemClientInspector], is the default; a test
/// replaces it.
abstract interface class TomLocalClientInspector {
  /// Whether [path] exists (a link counts, whatever it points to).
  bool exists(String path);

  /// The facts of [path] itself, or null when it cannot be read.
  TomLocalFileFacts? lstat(String path);

  /// This process's OS user (a number, or a SID string on Windows).
  Object? ownUser();

  /// The OS user of the process at the other end of [socket], or null.
  Object? peerUser(Socket socket);
}

/// The inspector of this OS.
final class TomLocalSystemClientInspector implements TomLocalClientInspector {
  /// The inspector.
  const TomLocalSystemClientInspector();

  @override
  bool exists(String path) =>
      FileSystemEntity.typeSync(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  @override
  TomLocalFileFacts? lstat(String path) => tomLocalLstat(path);

  @override
  Object? ownUser() => tomLocalOwnUser();

  @override
  Object? peerUser(Socket socket) => tomLocalPeerUser(socket);
}

/// A local endpoint whose file is not there: nothing runs there.
final class TomLocalEndpointMissing implements Exception {
  /// The [what] at [path] is missing.
  const TomLocalEndpointMissing(this.what, this.path);

  /// What is missing (`runtime directory`, `client socket`, ...).
  final String what;

  /// Where it was looked for.
  final String path;

  @override
  String toString() => 'TomLocalEndpointMissing: no $what $path';
}

/// An endpoint that is not this user's: [reason], said by [message], about
/// [path] (null: the process answering). Nothing was sent to it.
final class TomLocalUntrustedException implements Exception {
  /// The refusal of [why] about [path].
  TomLocalUntrustedException(TomLocalUntrusted why, [this.path])
    : reason = why.reason,
      message = why.message;

  /// Why.
  final TomLocalUntrustedReason reason;

  /// For people.
  final String message;

  /// The file judged, or null for the process answering.
  final String? path;

  @override
  String toString() =>
      'TomLocalUntrustedException(${reason.wireName}): $message'
      '${path == null ? '' : ' ($path)'}';
}

/// The first check before a client connects on Linux or macOS: each of
/// [files] — `(what, path, type)`, e.g. `('runtime directory', dir,
/// 'directory')` and `('client socket', sock, 'socket')` — is there and the
/// user's alone. Throws [TomLocalEndpointMissing] when one is missing,
/// [TomLocalUntrustedException] when one is not the user's own.
void tomLocalCheckFiles(
  List<(String, String, String)> files, {
  TomLocalClientInspector inspector = const TomLocalSystemClientInspector(),
}) {
  final own = inspector.ownUser();
  for (final (what, path, type) in files) {
    if (!inspector.exists(path)) throw TomLocalEndpointMissing(what, path);
    final why = tomLocalJudgeFile(what, inspector.lstat(path), type, own);
    if (why != null) throw TomLocalUntrustedException(why, path);
  }
}

/// The second check, once connected and before anything is sent: the
/// process answering on [socket] runs as this process's user (or, on
/// Windows, as the service [windowsServiceName] names for the user). Throws
/// [TomLocalUntrustedException] (`peer_user`) when it does not or cannot be
/// read.
void tomLocalCheckPeer(
  Socket socket, {
  TomLocalClientInspector inspector = const TomLocalSystemClientInspector(),
  String Function(String userSid)? windowsServiceName,
}) {
  final own = inspector.ownUser();
  final peer = inspector.peerUser(socket);
  if (tomLocalPeerIsOwn(peer, own, windowsServiceName: windowsServiceName)) {
    return;
  }
  throw TomLocalUntrustedException((
    reason: TomLocalUntrustedReason.peerUser,
    message: peer == null
        ? 'the user of the process answering cannot be read'
        : 'the process answering runs as user $peer, not as this user '
              '($own)',
  ));
}

// ── Windows ──────────────────────────────────────────────────────────────

const int _processQueryLimitedInformation = 0x1000;

DynamicLibrary get _kernel32 => DynamicLibrary.open('kernel32.dll');
DynamicLibrary get _advapi32 => DynamicLibrary.open('advapi32.dll');

int _openProcess(int access, int pid) =>
    _kernel32.lookupFunction<
      IntPtr Function(Uint32, Int32, Uint32),
      int Function(int, int, int)
    >('OpenProcess')(access, 0, pid);

void _closeHandle(int handle) =>
    _kernel32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
      'CloseHandle',
    )(handle);

/// Windows: the PID owning the localhost TCP connection end whose local
/// port is [localPort] and whose remote port is [remotePort]
/// (`GetExtendedTcpTable`, `TCP_TABLE_OWNER_PID_CONNECTIONS`), or null.
int? tomLocalWindowsTcpOwner({
  required int localPort,
  required int remotePort,
}) {
  final getTable = DynamicLibrary.open('iphlpapi.dll')
      .lookupFunction<
        Uint32 Function(
          Pointer<Void>,
          Pointer<Uint32>,
          Int32,
          Uint32,
          Uint32,
          Uint32,
        ),
        int Function(Pointer<Void>, Pointer<Uint32>, int, int, int, int)
      >('GetExtendedTcpTable');
  const afInet = 2;
  const ownerPidConnections = 4;
  final size = calloc<Uint32>();
  try {
    getTable(nullptr, size, 0, afInet, ownerPidConnections, 0);
    final buf = calloc<Uint8>(size.value + 1024);
    try {
      size.value += 1024;
      if (getTable(buf.cast(), size, 0, afInet, ownerPidConnections, 0) != 0) {
        return null;
      }
      final data = ByteData.sublistView(buf.asTypedList(size.value));
      final count = data.getUint32(0, Endian.little);
      int port(int dw) => ((dw & 0xff) << 8) | ((dw >> 8) & 0xff);
      for (var r = 0; r < count; r++) {
        // MIB_TCPROW_OWNER_PID: state, localAddr, localPort, remoteAddr,
        // remotePort, owningPid; 24 bytes.
        final o = 4 + r * 24;
        if (port(data.getUint32(o + 8, Endian.little)) == localPort &&
            port(data.getUint32(o + 16, Endian.little)) == remotePort) {
          return data.getUint32(o + 20, Endian.little);
        }
      }
      return null;
    } finally {
      calloc.free(buf);
    }
  } finally {
    calloc.free(size);
  }
}

/// Windows: the user SID of process [pid]'s token, as a string, or null.
String? tomLocalWindowsProcessSid(int pid) {
  final handle = _openProcess(_processQueryLimitedInformation, pid);
  if (handle == 0) return null;
  final openToken = _advapi32
      .lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer<IntPtr>),
        int Function(int, int, Pointer<IntPtr>)
      >('OpenProcessToken');
  final getInfo = _advapi32
      .lookupFunction<
        Int32 Function(IntPtr, Int32, Pointer<Void>, Uint32, Pointer<Uint32>),
        int Function(int, int, Pointer<Void>, int, Pointer<Uint32>)
      >('GetTokenInformation');
  final toString = _advapi32
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Pointer<Utf16>>),
        int Function(Pointer<Void>, Pointer<Pointer<Utf16>>)
      >('ConvertSidToStringSidW');
  final localFree = _kernel32
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>),
        Pointer<Void> Function(Pointer<Void>)
      >('LocalFree');
  final token = calloc<IntPtr>();
  final buf = calloc<Uint8>(256);
  final length = calloc<Uint32>();
  final text = calloc<Pointer<Utf16>>();
  try {
    if (openToken(handle, 0x0008, token) == 0) return null; // TOKEN_QUERY
    try {
      // TokenUser (1): TOKEN_USER {SID_AND_ATTRIBUTES {PSID, attributes}}.
      if (getInfo(token.value, 1, buf.cast(), 256, length) == 0) return null;
      final sid = buf.cast<Pointer<Void>>().value;
      if (toString(sid, text) == 0) return null;
      final result = text.value.toDartString();
      localFree(text.value.cast());
      return result;
    } finally {
      _closeHandle(token.value);
    }
  } finally {
    _closeHandle(handle);
    calloc
      ..free(token)
      ..free(buf)
      ..free(length)
      ..free(text);
  }
}

/// Windows: the image path of process [pid], or null.
String? tomLocalWindowsProcessImage(int pid) {
  final handle = _openProcess(_processQueryLimitedInformation, pid);
  if (handle == 0) return null;
  final query = _kernel32
      .lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer<Utf16>, Pointer<Uint32>),
        int Function(int, int, Pointer<Utf16>, Pointer<Uint32>)
      >('QueryFullProcessImageNameW');
  final buf = calloc<Uint16>(32768);
  final size = calloc<Uint32>()..value = 32768;
  try {
    if (query(handle, 0, buf.cast(), size) == 0) return null;
    return buf.cast<Utf16>().toDartString(length: size.value);
  } finally {
    _closeHandle(handle);
    calloc
      ..free(buf)
      ..free(size);
  }
}
