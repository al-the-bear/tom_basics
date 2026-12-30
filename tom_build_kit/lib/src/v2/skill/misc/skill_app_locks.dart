/// `tom_app_locks` (`.claude/skills/tom_app_locks/tom_app_locks.sh` and its
/// rule `_lib/app_locks.py`): the tracked `pubspec.lock` files kept to the
/// derived rule — application packages track their lock, libraries keep it
/// ignored — over the root and this host's cloned entries of kind code and
/// fork (`each_repo --kind code,fork`, deepest first, the root last).
///
/// The rule (which packages are applications, the exclusions, the library
/// exceptions, the re-include line) is the shared lock library of
/// tom_aibuild_base that buildkit's `:locks` judges by, and the pub runs go
/// through `:locks`' runner ([LocksProcessRunner]); the walk, the modes and
/// the texts are the skill's. What differs from `:locks` is listed in
/// [skillAppLocksDifferences].
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

import 'package:tom_build_kit_base/commands.dart';
import '../code/skill_repo_steps.dart';

/// The skill's name in its messages.
const skillAppLocksName = 'tom_app_locks';

/// The modes of `tom_app_locks`.
enum SkillAppLocksMode { check, apply, enforce, refresh, upgradeFor }

/// How `tom_app_locks` differs from `buildkit :locks` (the comparison the
/// port was made on), one line each.
const skillAppLocksDifferences = [
  'walk: the skill walks the root and the cloned code/fork/workspace '
      'entries FOR THIS HOST (each_repo, hosts: honoured), deepest first by '
      'segment count then path, the root last; :locks walks every cloned '
      'code/fork/workspace entry of the composed view (no hosts: filter), '
      'longest path first',
  'texts: the summary lines start `tom_app_locks <mode>:`, :locks writes '
      '`buildkit :locks <mode>:`; the check problem says `(run --apply)`, '
      ':locks `(run :locks --apply)`; the enforce summary counts '
      '`re-included` (always 0), :locks `refreshed`',
  '--check: the skill judges only that each application tracks its lock; '
      ':locks also judges the tracked locks against pub.dev (STALE / HELD '
      'lines, NOT MEASURED without network, exit 2)',
  '--apply --dry-run: the skill writes (app_locks.py gets --dry-run only '
      'for upgrade-for); :locks --apply honours --dry-run',
  'the failure line of a pub run: the skill keeps the last non-blank '
      'output line as written, :locks trims it',
  'modes: the skill takes several mode flags, the last one wins; :locks '
      'refuses two modes (exit 2). The skill has no --upgrade, '
      '--commit-dirty, --consumers-of, --all, --path, --host, --test, '
      '--target-version',
  '--upgrade-for: the skill resolves a relative path against the folder '
      'it is started in and refuses a folder without pubspec.yaml with '
      '`tom_app_locks: --upgrade-for needs a Dart package folder ...` '
      '(exit 2) before anything else; :locks resolves it against the '
      'current folder, else the root, and answers `FAIL  <dir>: no '
      'pubspec.yaml - not a Dart package` (exit 2)',
  'preamble: the skill stops without a fleet setup naming this machine '
      '(exit 2) and in an unguarded test tree (exit 2); :locks has neither',
  'unknown arguments: the skill answers `tom_app_locks: unknown argument '
      "'X'` (exit 2); under buildkit the parser refuses an undeclared "
      'option',
];

/// The repositories `tom_app_locks` walks: this host's cloned entries of
/// kind code (with the workspaces) and fork, deepest first, then the root,
/// each with symbolic links resolved (`os.path.realpath`).
List<String> skillAppLocksRepositories(SkillRepoSteps steps) => [
  for (final r in steps.eachRepo(kinds: const ['code', 'fork']))
    if (r.cloned) _real(r.abs),
  _real(steps.root),
];

String _real(String path) {
  try {
    return Directory(path).resolveSymbolicLinksSync();
  } on FileSystemException {
    return p.normalize(p.absolute(path));
  }
}

/// `"/tom_ai/xternal/" in repo + "/"`: a fork that keeps its upstream's
/// rules (the absolute path is tested, as app_locks.py tests it).
bool skillAppLocksXternal(String repo) =>
    '${repo.replaceAll(r'\', '/')}/'.contains('/tom_ai/xternal/');

/// app_locks.py's `pub`: the last non-blank line of the output as written,
/// or the exit code.
String skillAppLocksLastLine(String output, int code) {
  final lines = [
    for (final l in output.split(RegExp(r'\r?\n')))
      if (l.trim().isNotEmpty) l,
  ];
  return lines.isEmpty ? '$code' : lines.last;
}

/// One run of app_locks.py's modes on the Tom root [ws] over [repos].
class SkillAppLocks {
  SkillAppLocks({
    required String ws,
    required this.repos,
    required this.out,
    LocksProcessRunner? runner,
  }) : ws = _real(ws),
       runner = runner ?? runLocksProcess;

  /// The root, resolved.
  final String ws;

  /// The walked repositories, resolved ([skillAppLocksRepositories]).
  final List<String> repos;

  /// Where app_locks.py prints (stdout).
  final StringSink out;

  /// How a pub command runs (tests: a stub).
  final LocksProcessRunner runner;

  String _rel(String path) {
    final r = p.relative(path, from: ws).replaceAll(r'\', '/');
    return r;
  }

  String _relRoot(String repo) => p.isWithin(ws, repo) ? _rel(repo) : '';

  bool _git(String repo, List<String> args) =>
      Process.runSync('git', ['-C', repo, ...args]).exitCode == 0;

  String _gitOut(String repo, List<String> args) =>
      '${Process.runSync('git', ['-C', repo, ...args]).stdout}';

  /// The modes check, apply, enforce and refresh: 0 or 1.
  Future<int> run(SkillAppLocksMode mode) async {
    final problems = <String>[];
    final changed = <String>[];
    final skipped = <String>[];
    var checked = 0;
    for (final repo in repos) {
      if (skillAppLocksXternal(repo)) continue;
      final left = <SkippedLibrary>[];
      for (final a in applicationsOf(
        repo,
        rootRelative: _relRoot(repo),
        skipped: left,
      )) {
        checked++;
        await _one(mode, a, problems, changed);
      }
      for (final s in left) {
        final dir = s.path.isEmpty ? repo : p.join(repo, s.path);
        skipped.add(
          'skipped ${s.name}: library with an executable (${s.reason}) - '
          '${_rel(dir)}',
        );
      }
    }
    if (mode == SkillAppLocksMode.check || mode == SkillAppLocksMode.apply) {
      skipped.forEach(out.writeln);
    }
    final word = mode == SkillAppLocksMode.refresh
        ? 'refreshed'
        : 're-included';
    for (final c in changed) {
      out.writeln('$word pubspec.lock: $c');
    }
    for (final pr in problems) {
      out.writeln('FAIL  $pr');
    }
    out.writeln(
      'tom_app_locks ${mode.name}: $checked application package(s), '
      '${changed.length} $word, ${problems.length} problem(s)',
    );
    return problems.isEmpty ? 0 : 1;
  }

  Future<void> _one(
    SkillAppLocksMode mode,
    ApplicationPackage a,
    List<String> problems,
    List<String> changed,
  ) async {
    final label = _rel(a.directory);
    final lockRel = a.lockPath;
    final ignored = _git(a.repository, ['check-ignore', '-q', lockRel]);
    switch (mode) {
      case SkillAppLocksMode.apply:
        if (ignored) {
          final gi = File(p.join(a.directory, '.gitignore'));
          final text = gi.existsSync() ? gi.readAsStringSync() : '';
          if (!text.contains(lockReincludeMarker)) {
            final sep = text.isEmpty || text.endsWith('\n') ? '' : '\n';
            gi.writeAsStringSync(
              '$sep$lockReincludeMarker\n!/pubspec.lock\n',
              mode: FileMode.append,
            );
            changed.add(label);
          }
          if (_git(a.repository, ['check-ignore', '-q', lockRel])) {
            problems.add(
              '$label: still ignored after the re-include (a parent rule '
              'wins?)',
            );
          }
        }
        if (!File(p.join(a.directory, 'pubspec.lock')).existsSync()) {
          problems.add(
            '$label: no pubspec.lock on this machine - run `${a.tool} pub '
            'get` there',
          );
        }
      case SkillAppLocksMode.check:
        final tracked = _gitOut(a.repository, [
          'ls-files',
          '--',
          lockRel,
        ]).trim().isNotEmpty;
        if (ignored) {
          problems.add(
            '$label: application, but its pubspec.lock is ignored (run '
            '--apply)',
          );
        } else if (!tracked) {
          problems.add(
            '$label: application, pubspec.lock not tracked (git add it)',
          );
        }
      case SkillAppLocksMode.enforce || SkillAppLocksMode.refresh:
        await _enforce(mode, a, label, problems, changed);
      case SkillAppLocksMode.upgradeFor:
        break;
    }
  }

  Future<void> _enforce(
    SkillAppLocksMode mode,
    ApplicationPackage a,
    String label,
    List<String> problems,
    List<String> changed,
  ) async {
    if (_gitOut(a.repository, ['ls-files', '--', a.lockPath]).trim().isEmpty) {
      return;
    }
    final tool = a.tool;
    var (rc, msg) = await runner([
      tool,
      'pub',
      'get',
      '--enforce-lockfile',
    ], a.directory);
    if (rc == 0) {
      out.writeln('ok    $label');
    } else if (mode == SkillAppLocksMode.refresh) {
      (rc, msg) = await runner([tool, 'pub', 'get'], a.directory);
      if (rc == 0) {
        changed.add(label);
      } else {
        problems.add(
          '$label: `$tool pub get` failed: ${skillAppLocksLastLine(msg, rc)}',
        );
      }
    } else {
      problems.add(
        '$label: `$tool pub get --enforce-lockfile` failed: '
        '${skillAppLocksLastLine(msg, rc)}',
      );
    }
  }

  String? _read(String path) {
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  /// `_depends_on`: its pubspec names [name] (a dependency section's key)
  /// or its lock holds it.
  bool dependsOn(String dir, String name) {
    final key = RegExp('^[ \t]+${RegExp.escape(name)}:', multiLine: true);
    for (final f in const ['pubspec.yaml', 'pubspec.lock']) {
      final text = _read(p.join(dir, f));
      if (text != null && text.isNotEmpty && key.hasMatch(text)) return true;
    }
    return false;
  }

  /// `_repo_of`: the deepest walked repository holding [path].
  String? repoOf(String path) {
    String? best;
    for (final r in repos) {
      if (path == r || path.startsWith('$r${Platform.pathSeparator}')) {
        if (best == null || r.length > best.length) best = r;
      }
    }
    return best;
  }

  /// The mode upgrade-for on [target] (a package folder): 0, 1, or 2 for a
  /// folder without pubspec.yaml.
  Future<int> upgradeFor(String target, {required bool dryRun}) async {
    final t = _real(target);
    final pubspec = _read(p.join(t, 'pubspec.yaml'));
    if (pubspec == null) {
      out.writeln('FAIL  $t: no pubspec.yaml - not a Dart package');
      return 2;
    }
    final name = pubspecName(pubspec) ?? p.basename(t);
    final todo = <(String, String?, bool)>[
      (t, repoOf(t), isFlutterPubspec(pubspec)),
    ];
    for (final repo in repos) {
      if (skillAppLocksXternal(repo)) continue;
      for (final a in applicationsOf(repo, rootRelative: _relRoot(repo))) {
        final d = _real(a.directory);
        if (d != t && dependsOn(d, name)) todo.add((d, repo, a.isFlutter));
      }
    }
    final problems = <String>[];
    final listed = <(String, String)>[];
    for (final (d, repo, flutter) in todo) {
      final tool = flutter ? 'flutter' : 'dart';
      if (dryRun) {
        out.writeln('would upgrade  ${_rel(d)}  ($tool pub upgrade)');
        continue;
      }
      final lock = p.join(d, 'pubspec.lock');
      final before = _read(lock);
      final (rc, msg) = await runner([tool, 'pub', 'upgrade'], d);
      if (rc != 0) {
        problems.add(
          '${_rel(d)}: `$tool pub upgrade` failed: '
          '${skillAppLocksLastLine(msg, rc)}',
        );
        continue;
      }
      out.writeln('upgraded  ${_rel(d)}');
      if (repo == null || _read(lock) == before) continue;
      final lockRel = p.relative(lock, from: repo).replaceAll(r'\', '/');
      if (_gitOut(repo, ['ls-files', '--', lockRel]).trim().isNotEmpty) {
        listed.add((repo != ws ? _rel(repo) : '.', lockRel));
      }
    }
    for (final (repo, lockRel) in listed) {
      out.writeln('LOCK $repo\t$lockRel');
    }
    for (final pr in problems) {
      out.writeln('FAIL  $pr');
    }
    if (!dryRun) {
      out.writeln(
        'tom_app_locks upgrade-for $name: ${todo.length} package(s) upgraded '
        '(${todo.length - 1} dependent application(s)), ${listed.length} '
        'tracked lock(s) changed - commit them with the todo once its checks '
        'pass; ${problems.length} problem(s)',
      );
    }
    return problems.isEmpty ? 0 : 1;
  }
}
