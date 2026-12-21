/// Where run records are kept (DP-part-runner-3): a run over one project in
/// the project's `testlog/results/`; a run over several projects writes each
/// project's part there and the whole run into `testlog/results/` at the
/// workspace folder. In each place `last.json` names the latest run, and the
/// last [keepRuns] runs are kept. `testlog/` is ignored by git.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'result_format.dart';

/// The folder of the records below a project or a workspace folder.
const resultsFolder = 'testlog/results';

/// The file naming the latest run of a place.
const lastRunFile = 'last.json';

/// How many runs each place keeps; older ones are pruned.
const keepRuns = 20;

/// Writes and reads run records.
class ResultStore {
  const ResultStore();

  /// The results folder of [place] (a project or workspace folder).
  static String folderOf(String place) =>
      p.joinAll([place, ...resultsFolder.split('/')]);

  /// Stores [run]: each project item's part in its project's folder and,
  /// when the run covers more than one project or none, the whole run in
  /// [workspaceRoot]'s folder. Project paths are the items' scope paths,
  /// relative to [run]'s root (or absolute). Answers the files written.
  List<String> store(RunRecord run, {required String workspaceRoot}) {
    final root = run.root ?? workspaceRoot;
    final byProject = <String, List<ResultItem>>{};
    for (final item in run.items) {
      if (item.scope.kind != ResultScopeKind.project) continue;
      final dir = p.normalize(
        p.isAbsolute(item.scope.path)
            ? item.scope.path
            : p.join(root, item.scope.path),
      );
      byProject.putIfAbsent(dir, () => []).add(item);
    }
    final written = <String>[];
    final onlyProject =
        byProject.length == 1 &&
        run.items.every((i) => i.scope.kind == ResultScopeKind.project);
    for (final e in byProject.entries) {
      if (!Directory(e.key).existsSync()) continue;
      written.add(write(run.withItems(e.value), e.key));
    }
    if (!onlyProject) written.add(write(run, workspaceRoot));
    return written;
  }

  /// Writes [run] into [place]'s results folder (atomically), points
  /// `last.json` at it and prunes the oldest runs past [keepRuns].
  String write(RunRecord run, String place) {
    final dir = Directory(folderOf(place))..createSync(recursive: true);
    final file = p.join(dir.path, '${run.id}.json');
    _writeAtomically(
      file,
      '${const JsonEncoder.withIndent('  ').convert(run.toJson())}\n',
    );
    _writeAtomically(
      p.join(dir.path, lastRunFile),
      '${jsonEncode({'id': run.id, 'file': p.basename(file)})}\n',
    );
    _prune(dir);
    return file;
  }

  /// The runs stored in [place], oldest first; a file that does not read is
  /// left out.
  List<RunRecord> read(String place) {
    final dir = Directory(folderOf(place));
    if (!dir.existsSync()) return const [];
    final runs = <RunRecord>[];
    for (final f in _runFiles(dir)) {
      try {
        runs.add(
          RunRecord.fromJson(
            jsonDecode(f.readAsStringSync()) as Map<String, Object?>,
          ),
        );
      } on Object {
        continue;
      }
    }
    return runs;
  }

  /// The latest run of [place] (`last.json`), or null.
  RunRecord? last(String place) {
    final pointer = File(p.join(folderOf(place), lastRunFile));
    if (!pointer.existsSync()) return null;
    try {
      final name =
          (jsonDecode(pointer.readAsStringSync()) as Map)['file'] as String;
      final file = File(p.join(folderOf(place), name));
      return RunRecord.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, Object?>,
      );
    } on Object {
      return null;
    }
  }

  static List<File> _runFiles(Directory dir) =>
      dir
          .listSync()
          .whereType<File>()
          .where(
            (f) =>
                f.path.endsWith('.json') && p.basename(f.path) != lastRunFile,
          )
          .toList()
        ..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));

  static void _prune(Directory dir) {
    final files = _runFiles(dir);
    for (var i = 0; i < files.length - keepRuns; i++) {
      try {
        files[i].deleteSync();
      } on FileSystemException {
        // Another run pruned it first.
      }
    }
  }

  static void _writeAtomically(String path, String text) {
    final tmp = File('$path.$pid.tmp')..writeAsStringSync(text);
    tmp.renameSync(path);
  }
}
