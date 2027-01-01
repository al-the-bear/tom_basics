/// The lock protocol of the files every window and tool may write at once
/// (`@WriteDiscipline(lockedRevision)`: the quest configuration layers,
/// release-todo runs, partner placements) — the same protocol as the
/// extension's `lockedConfigWrite.ts` and the TypeScript API's `fileLock.ts`,
/// so the extension, agentkit and the runtime can write the same file at
/// once:
///
/// 1. the file is resolved to its real path first ([realTargetOf]: a link is
///    followed, so the rename replaces the file and not the link; a new
///    file's folder is resolved);
/// 2. the lock `<real file>.lock` is taken by exclusive create, holding the
///    pid, host, time and a token; a lock older than [fileLockStale] is a
///    crashed writer's and is taken over, a fresh one is waited for;
/// 3. the caller re-reads the file under the lock and applies only its
///    change;
/// 4. the file is written atomically and the lock removed — only while it is
///    still this caller's (its token).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// A lock older than this (by its modification time) is a crashed writer's.
const fileLockStale = Duration(seconds: 5);

/// A fresh lock another writer holds longer than the caller waits.
class FileLockHeldException implements Exception {
  FileLockHeldException(this.lockFile, this.holder);

  final String lockFile;

  /// What the lock file holds (`pid`, `host`, `at`, `token`); null when it
  /// does not read.
  final Map<String, Object?>? holder;

  @override
  String toString() =>
      'the lock $lockFile is held'
      '${holder == null ? '' : ' by pid ${holder!['pid']} on ${holder!['host']} since ${holder!['at']}'}';
}

/// The lock file of the file at the real path [realFile].
String lockFileOf(String realFile) => '$realFile.lock';

/// The lock record [lockFile] holds, or null when there is none or it does
/// not read.
Map<String, Object?>? readFileLock(String lockFile) {
  try {
    final json = jsonDecode(File(lockFile).readAsStringSync());
    return json is Map<String, Object?> ? json : null;
  } on Object {
    return null;
  }
}

/// [filePath] at its real path: a link followed; a file that does not exist
/// yet named in its folder's real path.
String realTargetOf(String filePath) {
  final abs = p.normalize(p.absolute(filePath));
  try {
    return File(abs).resolveSymbolicLinksSync();
  } on FileSystemException {
    final dir = p.dirname(abs);
    return dir == abs ? abs : p.join(realTargetOf(dir), p.basename(abs));
  }
}

var _tokens = 0;

/// Takes the lock of [realFile] (its real path, [realTargetOf]) for [host];
/// answers the function that releases it. Throws [FileLockHeldException]
/// when a fresh lock is not released within [maxWait] (default twice the
/// stale time and a second).
void Function() acquireFileLock(
  String realFile, {
  required String host,
  Duration stale = fileLockStale,
  Duration? maxWait,
}) {
  final wait = maxWait ?? stale * 2 + const Duration(seconds: 1);
  final lockFile = lockFileOf(realFile);
  final token = '$pid-${DateTime.now().millisecondsSinceEpoch}-${++_tokens}';
  final record = jsonEncode({
    'pid': pid,
    'host': host,
    'at': DateTime.now().toUtc().toIso8601String(),
    'token': token,
  });
  Directory(p.dirname(realFile)).createSync(recursive: true);
  final started = DateTime.now();
  for (var attempt = 0; ; attempt++) {
    if (_createExclusive(lockFile, record)) {
      return () {
        if (readFileLock(lockFile)?['token'] != token) return;
        try {
          File(lockFile).deleteSync();
        } on FileSystemException {
          // Already gone.
        }
      };
    }
    final DateTime modified;
    try {
      modified = File(lockFile).lastModifiedSync();
    } on FileSystemException {
      continue; // Released meanwhile.
    }
    if (DateTime.now().difference(modified) > stale) {
      try {
        File(lockFile).deleteSync();
      } on FileSystemException {
        // Another writer took it over first.
      }
      continue;
    }
    if (DateTime.now().difference(started) > wait) {
      throw FileLockHeldException(lockFile, readFileLock(lockFile));
    }
    sleep(Duration(milliseconds: (5 + attempt * 2).clamp(5, 25)));
  }
}

/// Creates [lockFile] holding [record] only when no file of that name
/// exists (an exclusive create); false when it does.
bool _createExclusive(String lockFile, String record) {
  final file = File(lockFile);
  try {
    file.createSync(exclusive: true);
  } on FileSystemException {
    return false;
  }
  file.writeAsStringSync(record, flush: true);
  return true;
}

/// Runs [body] with the lock of [realFile] held; the lock is released
/// however [body] ends.
T withFileLock<T>(
  String realFile,
  T Function() body, {
  required String host,
  Duration stale = fileLockStale,
  Duration? maxWait,
}) {
  final release = acquireFileLock(
    realFile,
    host: host,
    stale: stale,
    maxWait: maxWait,
  );
  try {
    return body();
  } finally {
    release();
  }
}
