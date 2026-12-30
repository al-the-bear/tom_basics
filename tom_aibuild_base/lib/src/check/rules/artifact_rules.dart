/// The rules on what a commit may carry:
///
/// - `docs.runner-output` (project): no runner output is tracked under a
///   package's `doc/`, which is hand-authored only — testkit results go to
///   the gitignored `testlog/`, a rendered reference to `build/`. Ported from
///   the agent container's `_bin/check_doc_runner_output.py`.
/// - `files.machine-paths` (repository): no tracked text file names an
///   absolute path under one of the fleet's home roots (`patterns`). Such a
///   path is true on one machine only, so the file travelled from it: a
///   golden compared against a live run is green on exactly one host. Ported
///   from `_bin/check_tracked_artifact_paths.py`; its allowlist is `checks:`
///   exceptions with reasons.
/// - `files.tracked-generated` (repository): no tracked test log (a
///   `testlog/` or `testlogs/` folder) and no platform file Flutter
///   generates (the plugin registrants, `ephemeral/`, `Generated.xcconfig`,
///   `flutter_export_environment.sh`) in our own repositories: the rules for
///   pull and reconcile, rules 1 and 2 (the root's `repo_skills.md` § 2.4).
///   The registrants' patterns are the fork-only kinds of the shared
///   build-artefact list (`.tom/build_artefacts.yaml`): build artefacts in a
///   fork, whose upstream tracks them, and never tracked anywhere else.
///
/// All three read what git tracks: an artefact under a gitignored folder never
/// travels and may name whatever made it.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../model/build_artefacts.dart';
import '../rule.dart';
import 'package_docs.dart' show stringList;
import 'tracked_files.dart';

final _runFolder = RegExp(r'^[a-z]*log_');
final _baseline = RegExp(r'^baseline_\d{4}_\d{4}\.csv$');

/// Why [relative] (a path inside a package's `doc/`, relative to that
/// folder's parent, so starting with `doc/`) is runner output, or null when
/// it is a document.
String? runnerOutputReason(String relative) {
  final parts = relative.split('/');
  for (final segment in parts.sublist(1, parts.length - 1)) {
    if (_runFolder.hasMatch(segment)) return 'inside run folder `$segment/`';
  }
  final name = parts.last;
  if (name == 'metrics.txt') return 'runner summary (`metrics.txt`)';
  if (name.endsWith('.result.json')) return '`--file-reporter json` output';
  if (name.endsWith('.log.txt')) return 'captured stdout';
  if (name.endsWith('.console.log')) return 'captured console output';
  if (name == 'last_testrun.json') return 'testkit raw run';
  if (_baseline.hasMatch(name)) return 'testkit baseline';
  if (name.endsWith('.html')) {
    return 'generated HTML (an API reference belongs in build/api_doc/)';
  }
  return null;
}

/// `docs.runner-output`.
class DocsRunnerOutputRule extends CheckRule {
  const DocsRunnerOutputRule();

  @override
  String get id => 'docs.runner-output';

  @override
  int get version => 1;

  @override
  String get title => 'No runner output is tracked under a package\'s doc/';

  @override
  String get rationale =>
      'documentation_guidelines.md: doc/ is hand-authored only; testkit '
      'results belong in the gitignored testlog/, a rendered reference in '
      'build/ (_bin/check_doc_runner_output.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(fileGlobs: ['doc/**']);

  /// It asks git which files are tracked: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final dir = context.snapshot.absolute(context.scope.path);
    if (!Directory(p.join(dir, 'doc')).existsSync()) return const [];
    return [
      for (final rel in gitTrackedFiles(dir, pathspecs: const ['doc']))
        if (runnerOutputReason(rel) case final reason?)
          RuleFinding(
            'docs.runner-output.tracked',
            'runner output is tracked under doc/ ($reason): untrack it '
                '(`git rm --cached`) and let the runner write it to testlog/ '
                'or build/',
            file: scopeRelative(context, rel),
            evidence: reason,
          ),
    ];
  }
}

/// File name suffixes never read as text by `files.machine-paths`.
const _binarySuffixes = {
  '.png', '.jpg', '.jpeg', '.gif', '.pdf', '.ico', '.zip', '.jar', '.so', //
  '.dylib', '.dll', '.exe', '.ttf', '.otf', '.woff', '.woff2', '.mp4',
  '.mp3', '.wasm', '.bin', '.snapshot', '.aab', '.apk', '.class', '.pyc',
};

/// The machine paths in [text], judged by [patterns]: `(line, match)` of
/// every hit.
List<(int, String)> machinePaths(String text, List<RegExp> patterns) {
  final out = <(int, String)>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    for (final pattern in patterns) {
      for (final m in pattern.allMatches(lines[i])) {
        out.add((i + 1, m.group(0)!));
      }
    }
  }
  return out;
}

/// `files.machine-paths`.
class MachinePathsRule extends CheckRule {
  const MachinePathsRule();

  @override
  String get id => 'files.machine-paths';

  @override
  int get version => 1;

  @override
  String get title =>
      'No tracked file names a path of the machine that '
      'wrote it';

  @override
  String get rationale =>
      'a committed golden holding one host\'s absolute paths is green on '
      'that host only (tom_reflector\'s analyzer_analysis.json); untrack '
      'the artefact or make the path portable '
      '(_bin/check_tracked_artifact_paths.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  /// Forks and upstream clones carry vendored sources as upstream ships
  /// them; `_ai` records what sessions did, paths included.
  @override
  RuleTarget get target =>
      const RuleTarget(repositoryKinds: {'code', 'workspace', 'root'});

  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  static const _levels = {ConfigOrigin.workspace, ConfigOrigin.repository};

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'patterns',
      defaultValue: <String>[],
      description:
          'Regular expressions of the machine paths, e.g. '
          '`(file://)?/Users/alice/` for each home root of the fleet. '
          'Unset, the rule reads nothing: the roots are the fleet\'s.',
      levels: _levels,
    ),
    RuleParameter(
      'exclude',
      defaultValue: <String>[],
      description: 'Globs (relative to the repository) of files not read.',
      levels: _levels,
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final patterns = [
      for (final s in stringList(context.parameters['patterns'], const []))
        RegExp(s),
    ];
    if (patterns.isEmpty) return const [];
    final exclude = [
      for (final g in stringList(context.parameters['exclude'], const []))
        Glob(g, context: p.posix),
    ];
    final dir = context.snapshot.absolute(context.scope.path);
    final out = <RuleFinding>[];
    for (final rel in gitTrackedFiles(dir)) {
      if (_binarySuffixes.contains(p.extension(rel).toLowerCase()) ||
          exclude.any((g) => g.matches(rel))) {
        continue;
      }
      final text = readTrackedText(File(p.join(dir, rel)));
      if (text == null) continue;
      final hits = machinePaths(text, patterns);
      if (hits.isEmpty) continue;
      out.add(
        RuleFinding(
          'files.machine-paths.found',
          'names ${hits.length} absolute path(s) of one machine: untrack it '
              'when it is a generated artefact, else make the paths portable '
              '(package-relative, a `package:` URI)',
          file: scopeRelative(context, rel),
          line: hits.first.$1,
          evidence: hits.first.$2,
        ),
      );
    }
    return out;
  }
}

/// The folders whose files are test logs (rule 1).
const _testLogFolders = {'testlog', 'testlogs'};

/// The platform files Flutter generates besides the plugin registrants
/// (rule 2): files by name, and every file under a folder of these names.
const _platformFiles = {'Generated.xcconfig', 'flutter_export_environment.sh'};
const _platformFolders = {'ephemeral'};

/// Why the tracked [rel] (relative to its repository) breaks rule 1 or 2:
/// `(code, reason)`, or null. [forkOnly] are the build-artefact kinds that
/// are artefacts in a fork only (the plugin registrants).
(String, String)? trackedGeneratedReason(
  String rel,
  List<BuildArtefactKind> forkOnly,
) {
  final parts = rel.split('/');
  final folders = parts.sublist(0, parts.length - 1);
  final name = parts.last;
  if (folders.any(_testLogFolders.contains)) {
    return ('testlog', 'a test log (testlog/ and testlogs/ are ignored)');
  }
  if (_platformFiles.contains(name) || folders.any(_platformFolders.contains)) {
    return ('platform', 'a platform file Flutter generates');
  }
  for (final k in forkOnly) {
    if (k.matches(rel)) {
      return ('platform', '${k.title} (a build artefact in a fork only)');
    }
  }
  return null;
}

/// `files.tracked-generated`.
class TrackedGeneratedRule extends CheckRule {
  const TrackedGeneratedRule();

  @override
  String get id => 'files.tracked-generated';

  @override
  int get version => 1;

  @override
  String get title => 'No tracked test log or platform file Flutter generates';

  @override
  String get rationale =>
      'the rules for pull and reconcile, rules 1 and 2 '
      '(repo_skills.md § 2.4): a tracked test log or generated platform file changes on '
      'every run and every host, and keeps a pull from moving; the '
      'registrants are the fork-only kinds of .tom/build_artefacts.yaml';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  /// Our own repositories: a fork under xternal/ tracks what its upstream
  /// tracks (there the registrants are build artefacts); `_ai` holds no
  /// project.
  @override
  RuleTarget get target =>
      const RuleTarget(repositoryKinds: {'code', 'workspace', 'root'});

  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'exclude',
      defaultValue: <String>[],
      description:
          'Globs (relative to the repository) of files not reported, each '
          'with its reason in a comment.',
      levels: {ConfigOrigin.workspace, ConfigOrigin.repository},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final exclude = [
      for (final g in stringList(context.parameters['exclude'], const []))
        Glob(g, context: p.posix),
    ];
    final forkOnly = [
      for (final k in BuildArtefacts.load(context.snapshot.tomRoot).kinds)
        if (k.where == BuildArtefactWhere.fork) k,
    ];
    final dir = context.snapshot.absolute(context.scope.path);
    return [
      for (final rel in gitTrackedFiles(dir))
        if (!exclude.any((g) => g.matches(rel)))
          if (trackedGeneratedReason(rel, forkOnly) case (
            final code,
            final why,
          ))
            RuleFinding(
              'files.tracked-generated.$code',
              'tracked: $why. Untrack it (`git rm --cached`) and make sure '
                  'the .gitignore covers it',
              file: scopeRelative(context, rel),
              evidence: why,
            ),
    ];
  }
}
