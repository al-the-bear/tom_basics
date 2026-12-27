// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// The runtime directory of a local service: per OS user, the user's alone
/// (mode 0700; on Windows an ACL of the user and SYSTEM), checked for owner
/// and mode at every start; its single-instance locks, its info file and
/// its endpoint files.
library;

import 'dart:convert';
import 'dart:io';

import 'peer_check.dart';
import 'windows_acl.dart';

/// A runtime directory that is not the user's alone, or cannot be made.
final class TomLocalRuntimeException implements Exception {
  /// A problem described by [message].
  TomLocalRuntimeException(this.message);

  /// What is wrong.
  final String message;

  @override
  String toString() => 'TomLocalRuntimeException: $message';
}

/// Another instance already holds the lock: a starter attaches to it.
final class TomLocalAlreadyRunning implements Exception {
  /// The running instance's info file, when it could be read.
  TomLocalAlreadyRunning(this.info);

  /// The info file of the running instance, or null.
  final Map<String, Object?>? info;

  @override
  String toString() => 'TomLocalAlreadyRunning';
}

/// How a local service offers its endpoints: Unix domain sockets (Linux,
/// macOS) or localhost TCP ports, which have no owner on disk, so a client
/// token travels beside them (Windows).
enum TomLocalTransport {
  /// Unix domain sockets in the runtime directory.
  unix,

  /// Localhost TCP ports, named by port files in the runtime directory.
  tcp,
}

/// The runtime directory of the application [name] a service makes and
/// binds in: the first of [tomLocalRuntimeDirectories]. Null on Windows
/// without either variable.
String? tomLocalRuntimeDirectory({
  required String name,
  String? windowsName,
  String? overrideVariable,
  Map<String, String>? environment,
  String? operatingSystem,
  int? Function()? uid,
  String runUserDirectory = '/run/user',
  TomLocalFileFacts? Function(String path)? lstat,
}) => tomLocalRuntimeDirectories(
  name: name,
  windowsName: windowsName,
  overrideVariable: overrideVariable,
  environment: environment,
  operatingSystem: operatingSystem,
  uid: uid,
  runUserDirectory: runUserDirectory,
  lstat: lstat,
).firstOrNull;

/// The candidate runtime directories of the application [name], in order
/// (empty on Windows without either variable):
///
/// - [overrideVariable] in [environment] when set and not empty: the
///   directories it lists, separated by `:` (`;` on Windows), and nothing
///   else;
/// - Windows: `%LOCALAPPDATA%\<windowsName>\run` (`%USERPROFILE%\AppData\
///   Local` when `LOCALAPPDATA` is not set);
/// - macOS: `$TMPDIR/<name>` (a folder of the user's own) when `TMPDIR` is
///   an absolute path, then `/tmp/<name>-<uid>`;
/// - Linux: `$XDG_RUNTIME_DIR/<name>` when it is an absolute path, then
///   `<runUserDirectory>/<uid>/<name>` when `<runUserDirectory>/<uid>` (the
///   folder logind makes at a login, also without `XDG_RUNTIME_DIR` in the
///   environment, e.g. an SSH session or a system service) is a directory
///   of the user's own, closed to everyone else, then `/tmp/<name>-<uid>`.
///
/// A service binds in the first ([tomLocalRuntimeDirectory]); a client
/// takes the first that holds the endpoint it looks for, else the first
/// ([tomLocalFindRuntimeDirectory]), so both meet whichever folders their
/// environments name. [lstat] reads a path itself (tests; default
/// [tomLocalLstat]).
List<String> tomLocalRuntimeDirectories({
  required String name,
  String? windowsName,
  String? overrideVariable,
  Map<String, String>? environment,
  String? operatingSystem,
  int? Function()? uid,
  String runUserDirectory = '/run/user',
  TomLocalFileFacts? Function(String path)? lstat,
}) {
  final env = environment ?? Platform.environment;
  final os = operatingSystem ?? Platform.operatingSystem;
  final windows = os == 'windows';
  final sep = windows ? r'\' : '/';
  final override = overrideVariable == null ? '' : env[overrideVariable] ?? '';
  if (override.isNotEmpty) {
    return _unique([
      for (final entry in override.split(windows ? ';' : ':'))
        if (entry.isNotEmpty) _strip(entry, sep),
    ]);
  }
  if (windows) {
    final local = env['LOCALAPPDATA'] ?? '';
    final profile = env['USERPROFILE'] ?? '';
    final String base;
    if (local.isNotEmpty) {
      base = _strip(local, r'\');
    } else if (profile.isNotEmpty) {
      base = '${_strip(profile, r'\')}\\AppData\\Local';
    } else {
      return const [];
    }
    return ['$base\\${windowsName ?? name}\\run'];
  }
  final user = (uid ?? tomLocalCurrentUid)();
  final candidates = <String>[];
  final variable = os == 'macos' ? 'TMPDIR' : 'XDG_RUNTIME_DIR';
  final value = env[variable] ?? '';
  if (value.startsWith('/')) candidates.add('${_strip(value, '/')}/$name');
  if (os == 'linux' && user != null) {
    final run = '${_strip(runUserDirectory, '/')}/$user';
    final facts = (lstat ?? tomLocalLstat)(run);
    if (facts != null &&
        facts.type == 'directory' &&
        facts.owner == user &&
        facts.mode & 0x3F == 0) {
      candidates.add('$run/$name');
    }
  }
  candidates.add('/tmp/$name-$user');
  return _unique(candidates);
}

/// The first of [candidates] holding [endpoint] (a socket or port file, a
/// link not followed), else the first; null when there is none. A client
/// checks the directory it took as always (owner, mode, the peer).
String? tomLocalFindRuntimeDirectory(
  List<String> candidates,
  String endpoint, {
  String separator = '/',
}) {
  for (final directory in candidates) {
    if (FileSystemEntity.typeSync(
          '$directory$separator$endpoint',
          followLinks: false,
        ) !=
        FileSystemEntityType.notFound) {
      return directory;
    }
  }
  return candidates.firstOrNull;
}

List<String> _unique(List<String> paths) {
  final seen = <String>{};
  return [
    for (final p in paths)
      if (seen.add(p)) p,
  ];
}

String _strip(String path, String sep) {
  var end = path.length;
  while (end > 0 &&
      (path[end - 1] == '/' || (sep == r'\' && path[end - 1] == r'\'))) {
    end--;
  }
  return end == 0 ? path : path.substring(0, end);
}

/// The port of a port file's [text] (decimal 1-65535, no sign or leading
/// zero, at most one trailing LF or CR LF), or null when it is unreadable.
int? tomLocalReadPortFile(String text) {
  final body = text.endsWith('\r\n')
      ? text.substring(0, text.length - 2)
      : text.endsWith('\n')
      ? text.substring(0, text.length - 1)
      : text;
  if (!_port.hasMatch(body)) return null;
  final port = int.parse(body);
  return port <= 65535 ? port : null;
}

final RegExp _port = RegExp(r'^[1-9][0-9]{0,4}$');

/// The runtime directory of this OS user.
final class TomLocalRuntime {
  /// The runtime directory at [directory], its endpoints offered over
  /// [transport]; its files joined with [separator] (default this
  /// platform's).
  TomLocalRuntime(
    this.directory, {
    required this.transport,
    String? separator,
    this.windowsGrantees,
    this.windowsAlso = const {},
  }) : separator = separator ?? Platform.pathSeparator;

  /// The runtime directory of the application [name] for this process (or
  /// [environment] and [operatingSystem]): Unix sockets except on Windows.
  /// Without [endpoint] the one a service binds in
  /// ([tomLocalRuntimeDirectory]); with it the first candidate holding that
  /// file, else the first ([tomLocalFindRuntimeDirectory]). Throws
  /// [TomLocalRuntimeException] when no directory can be named.
  factory TomLocalRuntime.forApp(
    String name, {
    String? windowsName,
    String? overrideVariable,
    Map<String, String>? environment,
    String? operatingSystem,
    Set<String> windowsAlso = const {},
    String? endpoint,
  }) {
    final os = operatingSystem ?? Platform.operatingSystem;
    final candidates = tomLocalRuntimeDirectories(
      name: name,
      windowsName: windowsName,
      overrideVariable: overrideVariable,
      environment: environment,
      operatingSystem: os,
    );
    final directory = endpoint == null
        ? candidates.firstOrNull
        : tomLocalFindRuntimeDirectory(
            candidates,
            endpoint,
            separator: os == 'windows' ? r'\' : '/',
          );
    if (directory == null) {
      throw TomLocalRuntimeException(
        'no runtime directory: neither LOCALAPPDATA nor USERPROFILE is set',
      );
    }
    return TomLocalRuntime(
      directory,
      transport: os == 'windows'
          ? TomLocalTransport.tcp
          : TomLocalTransport.unix,
      // The paths of the OS asked for, not of the one this runs on.
      separator: os == 'windows' ? r'\' : '/',
      windowsAlso: windowsAlso,
    );
  }

  /// A Windows service running as an account of its own: the SIDs the
  /// directory may grant (the user, SYSTEM and the service's account),
  /// checked by SID; the installer made the directory. Null: the directory
  /// is this process's user's alone.
  final Set<String>? windowsGrantees;

  /// Accounts a directory of this user's may grant on Windows beside the
  /// user and SYSTEM (by name, as `tomLocalWindowsUserOnly` takes them),
  /// e.g. the account of a service an installer made for this user: kept
  /// when the directory is made the user's alone, accepted when it is
  /// checked.
  final Set<String> windowsAlso;

  /// The directory.
  final String directory;

  /// How the endpoints are offered.
  final TomLocalTransport transport;

  /// The path separator its files are joined with.
  final String separator;

  /// The file [name] in the directory.
  String path(String name) => '$directory$separator$name';

  /// The default single-instance lock, `service.lock`.
  String get lockFile => path('service.lock');

  /// The info file, `service.json`.
  String get infoFile => path('service.json');

  /// Makes the directory the user's alone when missing, then checks it:
  /// owned by this user with no access for anyone else (POSIX: mode 0700;
  /// Windows: the inheritance cut and only the user and SYSTEM granted).
  /// A directory of someone else, or one others can read, is refused.
  Future<void> prepare() async {
    final dir = Directory(directory);
    if (windowsGrantees != null && !await dir.exists()) {
      throw TomLocalRuntimeException(
        'the runtime directory $directory is missing: the installer makes it',
      );
    }
    if (!await dir.exists()) {
      await dir.create(recursive: true);
      if (Platform.isWindows) {
        await tomLocalRestrictWindowsDirectory(directory, also: windowsAlso);
      } else {
        final result = Process.runSync('chmod', ['700', directory]);
        if (result.exitCode != 0) {
          throw TomLocalRuntimeException('chmod 700 failed: ${result.stderr}');
        }
      }
    }
    await check();
  }

  /// Checks owner and mode (see [prepare]): a directory that exists but is
  /// not this user's own is refused, never used or changed.
  Future<void> check() async {
    if (Platform.isWindows && windowsGrantees != null) {
      final acl = tomLocalWindowsAclOf(directory);
      if (acl == null) {
        throw TomLocalRuntimeException(
          'the runtime directory\'s access list cannot be read',
        );
      }
      final others = {
        for (final e in acl.aces)
          if (e.allow && !windowsGrantees!.contains(e.sid)) e.sid,
      };
      if (others.isNotEmpty) {
        throw TomLocalRuntimeException(
          'the runtime directory grants ${others.join(', ')} access',
        );
      }
      return;
    }
    if (Platform.isWindows) {
      for (final who in await tomLocalWindowsGrantees(directory)) {
        if (!tomLocalWindowsUserOnly({who}, also: windowsAlso)) {
          throw TomLocalRuntimeException(
            'the runtime directory grants $who access',
          );
        }
      }
      return;
    }
    // The directory itself, not what a link there points to: in `/tmp`
    // another user can leave a link, or the directory, first.
    final why = tomLocalJudgeFile(
      'runtime directory',
      tomLocalStatFiles([directory])[directory],
      'directory',
      tomLocalCurrentUid(),
    );
    if (why != null) throw TomLocalRuntimeException(why.message);
  }

  final Map<String, RandomAccessFile> _locks = {};

  // POSIX record locks belong to the process: a second lock of the same file
  // from this process would succeed, so the locks held here are remembered.
  static final Set<String> _held = {};

  /// Takes the exclusive lock on the file [name] (default `service.lock`);
  /// the OS releases it when the process dies. Throws
  /// [TomLocalAlreadyRunning] (with the info file when [name] is the
  /// default lock) when another instance — another process, or this one —
  /// holds it.
  Future<void> acquire([String name = 'service.lock']) async {
    final file = path(name);
    final key = File(file).absolute.path;
    final info = name == 'service.lock';
    if (_held.contains(key)) {
      throw TomLocalAlreadyRunning(info ? await readInfo() : null);
    }
    final handle = await File(file).open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.exclusive);
    } on FileSystemException {
      await handle.close();
      throw TomLocalAlreadyRunning(info ? await readInfo() : null);
    }
    _locks[name] = handle;
    _held.add(key);
  }

  /// Releases the lock on the file [name] (default `service.lock`).
  Future<void> release([String name = 'service.lock']) async {
    final handle = _locks.remove(name);
    if (handle == null) return;
    _held.remove(File(path(name)).absolute.path);
    await handle.unlock();
    await handle.close();
  }

  /// Whether the lock on the file [name] is held now, by this process or
  /// another: how a program learns that an instance runs which opens no
  /// endpoint.
  Future<bool> isLocked(String name) async {
    final file = path(name);
    if (_held.contains(File(file).absolute.path)) return true;
    if (!await File(file).exists()) return false;
    final RandomAccessFile handle;
    try {
      handle = await File(file).open(mode: FileMode.append);
    } on FileSystemException {
      return false;
    }
    try {
      await handle.lock(FileLock.exclusive);
      await handle.unlock();
      return false;
    } on FileSystemException {
      return true;
    } finally {
      await handle.close();
    }
  }

  /// Deletes the files [names] (endpoint files a dead instance left; only
  /// after [acquire]). A socket is not a `File` to `exists`; its type is
  /// asked instead.
  Future<void> removeFiles(Iterable<String> names) async {
    for (final name in names) {
      final file = path(name);
      if (await FileSystemEntity.type(file, followLinks: false) !=
          FileSystemEntityType.notFound) {
        await File(file).delete();
      }
    }
  }

  /// Writes the info file: [info] with this process's `pid`; never a secret.
  Future<void> writeInfo(Map<String, Object?> info) =>
      writeFile(infoFile, jsonEncode({'pid': pid, ...info}));

  /// The info file, or null.
  Future<Map<String, Object?>?> readInfo() async {
    try {
      return (jsonDecode(await File(infoFile).readAsString()) as Map)
          .cast<String, Object?>();
    } on Object {
      return null;
    }
  }

  /// Writes [text] to the file [file] through a temporary file and a
  /// rename, so a reader sees the old content or the new, never a part.
  Future<void> writeFile(String file, String text) async {
    final temp = File('$file.tmp');
    await temp.writeAsString(text, flush: true);
    await temp.rename(file);
  }

  /// Writes the port file [name] (a localhost TCP endpoint).
  Future<void> writePort(String name, int port) =>
      writeFile(path(name), '$port\n');

  /// The port of the port file [name], or null when it is missing or
  /// unreadable.
  Future<int?> readPort(String name) async {
    try {
      return tomLocalReadPortFile(await File(path(name)).readAsString());
    } on FileSystemException {
      return null;
    }
  }
}
