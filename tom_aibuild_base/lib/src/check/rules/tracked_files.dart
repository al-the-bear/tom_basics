/// What the rules that judge committed files read: the files git tracks in a
/// folder, and their text.
///
/// A generated artefact under a gitignored folder never travels, so these
/// rules ask git, not the directory: `git ls-files` lists what a commit
/// carries, and stops at a nested repository on its own.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../rule.dart';

/// The files git tracks in [dir] (absolute), relative to it with `/`,
/// limited to [pathspecs] when given. Throws [RuleCannotRun] when [dir] is
/// in no repository: a rule that read nothing must not pass.
List<String> gitTrackedFiles(String dir, {List<String> pathspecs = const []}) {
  final r = Process.runSync('git', [
    '-C',
    dir,
    'ls-files',
    '-z',
    if (pathspecs.isNotEmpty) '--',
    ...pathspecs,
  ]);
  if (r.exitCode != 0) {
    throw RuleCannotRun('`git ls-files` failed in $dir: ${r.stderr}'.trim());
  }
  return [
    for (final f in '${r.stdout}'.split('\x00'))
      if (f.isNotEmpty) f,
  ];
}

const _maxBytes = 4 * 1024 * 1024;

/// The text of [file], null for a binary (a NUL in its first 8 KB), a
/// symlink, a missing file or one over 4 MB.
String? readTrackedText(File file) {
  try {
    if (FileSystemEntity.isLinkSync(file.path) || !file.existsSync()) {
      return null;
    }
    if (file.lengthSync() > _maxBytes) return null;
    final bytes = file.readAsBytesSync();
    final head = bytes.length > 8192 ? bytes.sublist(0, 8192) : bytes;
    if (head.contains(0)) return null;
    return utf8.decode(bytes, allowMalformed: true);
  } on FileSystemException {
    return null;
  }
}

/// [rel] (relative to the scope) as a path relative to the Tom root.
String scopeRelative(RuleContext context, String rel) =>
    context.scope.path.isEmpty ? rel : p.posix.join(context.scope.path, rel);
