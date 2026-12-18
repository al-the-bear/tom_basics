// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// Where a program keeps its data for one OS user, by the OS's
/// convention, and making that folder the user's alone.
library;

import 'dart:io';

import 'peer_check.dart' show tomLocalCurrentUid;
import 'windows_acl.dart';

/// The data directory of the application [name]: [overrideVariable] in the
/// environment when set; on macOS `~/Library/Application Support/<name>`;
/// on Windows `%LOCALAPPDATA%\<name>`; elsewhere
/// `$XDG_DATA_HOME/<xdgName>`, else `~/.local/share/<xdgName>` ([xdgName]
/// defaults to [name]). [environment] and [operatingSystem] default to this
/// process's.
///
/// Throws [StateError] when the variables it is built from are not set.
String tomLocalDataDirectory({
  required String name,
  String? xdgName,
  String? overrideVariable,
  Map<String, String>? environment,
  String? operatingSystem,
}) {
  final env = environment ?? Platform.environment;
  final os = operatingSystem ?? Platform.operatingSystem;
  final explicit = overrideVariable == null ? null : env[overrideVariable];
  if (explicit != null && explicit.isNotEmpty) return explicit;
  String need(String variable) {
    final value = env[variable];
    if (value == null || value.isEmpty) {
      throw StateError('no data directory: $variable is not set');
    }
    return value;
  }

  switch (os) {
    case 'macos':
      return '${need('HOME')}/Library/Application Support/$name';
    case 'windows':
      return '${need('LOCALAPPDATA')}\\$name';
    default:
      final xdg = env['XDG_DATA_HOME'];
      final folder = xdgName ?? name;
      return xdg != null && xdg.isNotEmpty
          ? '$xdg/$folder'
          : '${need('HOME')}/.local/share/$folder';
  }
}

/// A data directory that is not the user's alone and cannot be made so.
final class TomLocalDataDirectoryException implements Exception {
  /// A problem described by [message].
  TomLocalDataDirectoryException(this.message);

  /// What is wrong.
  final String message;

  @override
  String toString() => 'TomLocalDataDirectoryException: $message';
}

/// What [tomLocalPrepareDataDirectory] did.
final class TomLocalDataDirectoryState {
  /// [created] when it made the folder; [tightened] the entries (the folder
  /// included) others could reach before.
  const TomLocalDataDirectoryState({
    required this.created,
    required this.tightened,
  });

  /// Whether the folder was made.
  final bool created;

  /// How many entries others could reach before (the folder included); 0
  /// when it already was the user's alone.
  final int tightened;
}

/// Makes the data directory [path] the user's alone, as the runtime
/// directory is: a missing one is created with no access for anyone else
/// (POSIX: mode 0700; Windows: the inheritance cut, only the user and
/// SYSTEM granted, inherited by what is inside). An existing one that
/// others can reach is tightened: on POSIX group and others lose every bit
/// on the folder and on everything inside (`chmod -R go=`, so files are
/// 0600, folders 0700, the user's own bits kept); on Windows the ACL is
/// replaced as for a new one. What a program keeps there — caches, logs,
/// keys — is for no other user.
///
/// [windowsAlso] are accounts the folder may grant beside this user and
/// SYSTEM (as `tomLocalWindowsUserOnly` takes them), e.g. the account of a
/// service an installer made for this user.
///
/// Throws [TomLocalDataDirectoryException] for a path that is not a
/// folder, a folder another user owns (POSIX), or one that cannot be
/// tightened.
Future<TomLocalDataDirectoryState> tomLocalPrepareDataDirectory(
  String path, {
  Set<String> windowsAlso = const {},
}) async {
  final dir = Directory(path);
  final type = await FileSystemEntity.type(path);
  if (type != FileSystemEntityType.notFound &&
      type != FileSystemEntityType.directory) {
    throw TomLocalDataDirectoryException('$path is not a folder');
  }
  final created = type == FileSystemEntityType.notFound;
  if (created) await dir.create(recursive: true);
  try {
    return Platform.isWindows
        ? await _prepareWindows(path, created, windowsAlso)
        : await _preparePosix(path, created);
  } on FileSystemException catch (e) {
    throw TomLocalDataDirectoryException(
      'the data directory $path could not be made the user\'s alone: '
      '${e.message}',
    );
  }
}

Future<TomLocalDataDirectoryState> _preparePosix(
  String path,
  bool created,
) async {
  final owner = await _run('stat', [
    Platform.isMacOS ? '-f' : '-c',
    '%u',
    path,
  ]);
  final me = tomLocalCurrentUid();
  if (me != null && int.tryParse(owner.trim()) != me) {
    throw TomLocalDataDirectoryException(
      'the data directory $path belongs to user ${owner.trim()}, not to '
      'this user ($me)',
    );
  }
  var loose = 0;
  if ((await FileStat.stat(path)).mode & 0x3F != 0) loose++;
  await for (final entry in Directory(
    path,
  ).list(recursive: true, followLinks: false)) {
    if (entry is Link) continue;
    if ((await entry.stat()).mode & 0x3F != 0) loose++;
  }
  // Why: one chmod for the whole tree, not one process per file; the
  // user's own bits stay as they are.
  if (loose > 0) await _run('chmod', ['-R', 'go=', path]);
  return TomLocalDataDirectoryState(
    created: created,
    tightened: created ? 0 : loose,
  );
}

Future<TomLocalDataDirectoryState> _prepareWindows(
  String path,
  bool created,
  Set<String> also,
) async {
  if (created) {
    await tomLocalRestrictWindowsDirectory(path, also: also);
    return const TomLocalDataDirectoryState(created: true, tightened: 0);
  }
  if (tomLocalWindowsUserOnly(
    await tomLocalWindowsGrantees(path),
    also: also,
  )) {
    return const TomLocalDataDirectoryState(created: false, tightened: 0);
  }
  await tomLocalRestrictWindowsDirectory(path, also: also);
  if (!tomLocalWindowsUserOnly(
    await tomLocalWindowsGrantees(path),
    also: also,
  )) {
    throw TomLocalDataDirectoryException(
      'the data directory $path still grants others access',
    );
  }
  return const TomLocalDataDirectoryState(created: false, tightened: 1);
}

// Why synchronous: `stat` and `chmod` return at once, and a caller running
// in a zone that only pumps its own microtasks (a widget test, the app's
// First run under one) would never see an asynchronous process finish.
Future<String> _run(String executable, List<String> args) async {
  final result = Process.runSync(executable, args);
  if (result.exitCode != 0) {
    throw FileSystemException(
      '$executable ${args.join(' ')} failed: ${result.stderr}',
    );
  }
  return result.stdout as String;
}
