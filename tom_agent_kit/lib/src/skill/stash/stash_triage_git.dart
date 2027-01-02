/// The git side of `buildkit :skill-stash-triage`: the port of the functions
/// of `.claude/skills/_lib/stash_triage_lib.sh` that ask git (`_tst_patch`,
/// `_tst_classify`, `_tst_substance`, `_tst_format_only`, `_tst_dart`) and of
/// `_tst_stash_branch_ok` of `tom_stash_triage.sh`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'stash_triage_decisions.dart';

/// Runs git in one repository with one environment.
class StashGit {
  /// Git in [repo] (as given: a relative path is relative to the current
  /// folder), with [environment] added to this process's.
  StashGit(this.repo, [this.environment]);

  final String repo;
  final Map<String, String>? environment;

  /// `git -C <repo> <args>`, its output as text.
  Future<ProcessResult> run(List<String> args) => Process.run(
    'git',
    ['-C', repo, ...args],
    environment: environment,
    stdoutEncoding: const Utf8Codec(allowMalformed: true),
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  );

  /// `git -C <repo> <args>`, its output as bytes.
  Future<ProcessResult> runBytes(List<String> args) => Process.run(
    'git',
    ['-C', repo, ...args],
    environment: environment,
    stdoutEncoding: null,
    stderrEncoding: const Utf8Codec(allowMalformed: true),
  );

  /// The output of [args] with its trailing newlines removed (`$(...)`).
  Future<String> out(List<String> args) async =>
      stashChomp('${(await run(args)).stdout}');

  /// Whether [args] succeed.
  Future<bool> ok(List<String> args) async => (await run(args)).exitCode == 0;
}

/// [s] without its trailing newlines, as a shell `$(...)` reads it.
String stashChomp(String s) {
  var end = s.length;
  while (end > 0 && s.codeUnitAt(end - 1) == 0x0a) {
    end--;
  }
  return s.substring(0, end);
}

/// The lines of [s] that hold at least one character (`grep -c .`).
List<String> stashNonEmptyLines(String s) => [
  for (final l in s.split('\n'))
    if (l.isNotEmpty) l,
];

/// The stash's full patch (`_tst_patch`): `git stash show -p -u`, which
/// includes the files that were untracked when the stash was made, else the
/// plain patch after it. The bytes as git wrote them.
Future<List<int>> stashPatch(StashGit git, String ref) async {
  final withUntracked = await git.runBytes(['stash', 'show', '-p', '-u', ref]);
  final first = withUntracked.stdout as List<int>;
  if (withUntracked.exitCode == 0) return first;
  final plain = await git.runBytes(['stash', 'show', '-p', ref]);
  return [...first, ...plain.stdout as List<int>];
}

/// The class of the patch at [patch] (`_tst_classify`): empty when the file
/// is missing or empty, else by `git apply --check` in both directions. The
/// path is handed to git as given, so a relative one is read from [git]'s
/// repository, as the skill reads it.
Future<String> stashClassifyPatch(StashGit git, String patch) async {
  final f = File(patch);
  if (!f.existsSync() || f.lengthSync() == 0) {
    return stashClassify(empty: true, forward: false, reverse: false);
  }
  final forward = await git.ok(['apply', '--check', patch]);
  final reverse = await git.ok(['apply', '--check', '-R', patch]);
  return stashClassify(empty: false, forward: forward, reverse: reverse);
}

/// What the stash at [sha] holds (`_tst_substance`): by its file names, else
/// `whitespace-only` when `git stash show -w -p` is empty, `format-only` when
/// [formatOnly] measures a pure reformat, else `substantive`.
Future<String> stashSubstance(
  StashGit git,
  String sha, {
  required Future<bool> Function() formatOnly,
}) async {
  final files = await git.out(['stash', 'show', '--name-only', sha]);
  final byName = stashSubstanceByName(stashNonEmptyLines(files));
  if (byName != null) return byName;
  final ws = await git.run(['stash', 'show', '-w', '-p', sha]);
  if (stashNonEmptyLines('${ws.stdout}').isEmpty) return 'whitespace-only';
  if (await formatOnly()) return 'format-only';
  return 'substantive';
}

/// Whether [path] names an executable regular file.
bool _executable(String path) {
  final stat = FileStat.statSync(path);
  return stat.type == FileSystemEntityType.file && (stat.mode & 0x49) != 0;
}

/// [name] on the `PATH` of [environment] (`command -v`), or null.
String? stashOnPath(String name, Map<String, String> environment) {
  final sep = Platform.isWindows ? ';' : ':';
  for (final dir in (environment['PATH'] ?? '').split(sep)) {
    if (dir.isEmpty) continue;
    final candidate = p.join(dir, name);
    if (_executable(candidate)) return candidate;
  }
  return null;
}

/// The dart executable to format with (`_tst_dart`): `TST_DART`, else `dart`
/// on the PATH, else the SDK beside `flutter` on the PATH; null when none.
String? stashDart(Map<String, String> environment) {
  final override = environment['TST_DART'] ?? '';
  if (override.isNotEmpty) return override;
  final dart = stashOnPath('dart', environment);
  if (dart != null) return dart;
  final flutter = stashOnPath('flutter', environment);
  if (flutter == null) return null;
  final bundled = '${p.dirname(flutter)}/cache/dart-sdk/bin/dart';
  return _executable(bundled) ? bundled : null;
}

/// Whether the stash at [sha] is a pure `dart format` reformat
/// (`_tst_format_only`): every file a `.dart` file modified on both sides,
/// both sides written to a scratch folder (under [wsRoot]`/ztmp` when it
/// exists, else the repository's git folder) and formatted by ONE
/// `dart format` call, and the results byte-identical. Any doubt answers no.
Future<bool> stashFormatOnly(
  StashGit git,
  String sha, {
  required Map<String, String> environment,
  String? wsRoot,
}) async {
  final status = await git.out(['stash', 'show', '--name-status', sha]);
  if (!stashFormatCandidate(status)) return false;
  final dart = stashDart(environment);
  if (dart == null) return false;
  final scratch = await _scratch(git, wsRoot);
  if (scratch == null) return false;
  try {
    for (final line in status.split('\n')) {
      final tab = line.indexOf('\t');
      final path = tab < 0 ? '' : line.substring(tab + 1);
      if (path.isEmpty) continue;
      if (!await _writeSide(git, '$sha^:$path', '${scratch.path}/base/$path') ||
          !await _writeSide(git, '$sha:$path', '${scratch.path}/stash/$path')) {
        return false;
      }
    }
    final version = environment['TST_DART_LANGUAGE_VERSION'] ?? '';
    final ProcessResult formatted;
    try {
      formatted = await Process.run(dart, [
        'format',
        '--language-version=${version.isEmpty ? 'latest' : version}',
        '${scratch.path}/base',
        '${scratch.path}/stash',
      ], environment: environment);
    } on ProcessException {
      return false;
    }
    return formatted.exitCode == 0 &&
        _sameTree('${scratch.path}/base', '${scratch.path}/stash');
  } finally {
    try {
      scratch.deleteSync(recursive: true);
    } on FileSystemException {
      // Left behind: the name is the tool's own.
    }
  }
}

/// The scratch folder of one format measurement, or null.
Future<Directory?> _scratch(StashGit git, String? wsRoot) async {
  var base = wsRoot == null ? '' : '$wsRoot/ztmp';
  if (base.isEmpty || !Directory(base).existsSync()) {
    final r = await git.run(['rev-parse', '--absolute-git-dir']);
    if (r.exitCode != 0) return null;
    base = stashChomp('${r.stdout}');
  }
  try {
    return Directory(base).createTempSync('stash_triage_format.');
  } on FileSystemException {
    return null;
  }
}

/// Writes `git show <spec>` to [file]; false when git fails.
Future<bool> _writeSide(StashGit git, String spec, String file) async {
  final r = await git.runBytes(['show', spec]);
  try {
    File(file)
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(r.stdout as List<int>);
  } on FileSystemException {
    return false;
  }
  return r.exitCode == 0;
}

/// The files below [dir], relative, sorted.
List<String> _files(String dir) {
  final out = <String>[
    for (final e in Directory(dir).listSync(recursive: true))
      if (e is File) p.relative(e.path, from: dir),
  ]..sort();
  return out;
}

/// Whether two folders hold the same files with the same bytes (`diff -r -q`).
bool _sameTree(String a, String b) {
  final left = _files(a);
  final right = _files(b);
  if (left.length != right.length) return false;
  for (var i = 0; i < left.length; i++) {
    if (left[i] != right[i]) return false;
    final x = File(p.join(a, left[i])).readAsBytesSync();
    final y = File(p.join(b, right[i])).readAsBytesSync();
    if (x.length != y.length) return false;
    for (var j = 0; j < x.length; j++) {
      if (x[j] != y[j]) return false;
    }
  }
  return true;
}

/// The physical path of the folder [dir], or null when it does not exist.
String? _physical(String dir) {
  try {
    return Directory(dir).resolveSymbolicLinksSync();
  } on FileSystemException {
    return null;
  }
}

/// Whether a stash made with [subject] is judged in [git]'s checkout
/// (`_tst_stash_branch_ok`): always in a repository's main checkout; in a
/// linked worktree, which shares its repository's stash list, only when it
/// was made on the branch checked out there.
Future<bool> stashBranchOk(StashGit git, String subject) async {
  final gd = await git.out(['rev-parse', '--absolute-git-dir']);
  if (gd.isEmpty) return true;
  final common = await git.out(['rev-parse', '--git-common-dir']);
  final commonDir = common.isEmpty
      ? null
      : _physical(p.isAbsolute(common) ? common : p.join(git.repo, common));
  if (_physical(gd) == commonDir) return true;
  final branch = await git.out(['symbolic-ref', '-q', '--short', 'HEAD']);
  return stashSubjectOnBranch(subject, branch);
}
