/// A generator step that fails leaves nothing behind: the files it wrote in
/// its project are put back as they were before the step.
///
/// A generator writes its output before it verifies it (d4rtgen analyzes the
/// bridges it wrote; VERIFY FAILED exits 1), so a failed run leaves rejected
/// files in the project. The binaries build commits what changed during the
/// run, and the generated-newer-wins merge driver would carry those files to
/// every host: the step restores them instead, so the failure is the only
/// trace (the build reports it, and its commit finds nothing new).
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// The state of a project's files in git before a step: which paths were
/// changed or untracked, and the content of those (a step may write over a
/// file that was changed already).
class StepSnapshot {
  StepSnapshot._(this.repository, this.projectPath, this._before);

  /// The git repository holding the project (absolute).
  final String repository;

  /// The project folder (absolute).
  final String projectPath;

  /// The paths (repository-relative) changed or untracked before the step,
  /// with their content then (null: the file did not exist).
  final Map<String, List<int>?> _before;

  /// The snapshot of [projectPath], or null when it is in no git repository
  /// (nothing can be restored there).
  static StepSnapshot? take(String projectPath) {
    final root = Process.runSync('git', [
      'rev-parse',
      '--show-toplevel',
    ], workingDirectory: projectPath);
    if (root.exitCode != 0) return null;
    final repository = p.normalize('${root.stdout}'.trim());
    final before = <String, List<int>?>{};
    for (final path in changedPaths(repository, projectPath)) {
      final file = File(p.join(repository, path));
      before[path] = file.existsSync() ? file.readAsBytesSync() : null;
    }
    return StepSnapshot._(repository, projectPath, before);
  }

  /// Puts every file of the project the step changed back as it was before
  /// the step: a file that was unchanged returns to HEAD, a file the step
  /// created is deleted, a file that was changed already gets its earlier
  /// content back. Answers the restored paths (repository-relative), sorted.
  List<String> restore() {
    final restored = <String>{};
    final toHead = <String>[];
    for (final path in changedPaths(repository, projectPath)) {
      if (_before.containsKey(path)) continue;
      if (_inHead(path)) {
        toHead.add(path);
      } else {
        final file = File(p.join(repository, path));
        if (file.existsSync()) file.deleteSync();
      }
      restored.add(path);
    }
    if (toHead.isNotEmpty) {
      Process.runSync('git', [
        'checkout',
        'HEAD',
        '--',
        ...toHead,
      ], workingDirectory: repository);
    }
    for (final MapEntry(key: path, value: content) in _before.entries) {
      final file = File(p.join(repository, path));
      final exists = file.existsSync();
      if (content == null) {
        if (!exists) continue;
        file.deleteSync();
      } else {
        if (exists && _same(file.readAsBytesSync(), content)) continue;
        file
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync(content);
      }
      restored.add(path);
    }
    return restored.toList()..sort();
  }

  bool _inHead(String path) =>
      Process.runSync('git', [
        'cat-file',
        '-e',
        'HEAD:$path',
      ], workingDirectory: repository).exitCode ==
      0;

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// The paths (relative to [repository]) under [projectPath] that git reports
/// changed, staged or untracked; ignored files are not listed.
Set<String> changedPaths(String repository, String projectPath) {
  final r = Process.runSync('git', [
    'status',
    '--porcelain=v1',
    '-z',
    '--untracked-files=all',
    '--',
    '.',
  ], workingDirectory: projectPath);
  if (r.exitCode != 0) return const {};
  final out = <String>{};
  final parts = '${r.stdout}'.split('\u0000');
  for (var i = 0; i < parts.length; i++) {
    final e = parts[i];
    if (e.length < 4) continue;
    out.add(e.substring(3));
    // A rename names its source next: skip it.
    if (e[0] == 'R' || e[0] == 'C') i++;
  }
  return out;
}
