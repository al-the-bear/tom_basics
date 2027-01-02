/// Native v2 executor for `:locks`: the lock policy's command (workspace
/// tooling, overlap "Lock policy"). It does what `tom_app_locks` /
/// `app_locks.py`, `upgrade_consumer_locks.py`, `check_frozen_locks.py` and
/// tom_d4rt_ast's `stale_locks.dart` / `upgrade_stale_locks.dart` did, on
/// the shared lock library of tom_aibuild_base (the rules `locks.tracked`
/// and `locks.current` judge the same way).
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The name of the command.
const String locksCommandName = 'locks';

/// Runs [command] in [cwd]: its exit code and output (stderr, then
/// stdout). Tests hand a stub.
typedef LocksProcessRunner = Future<(int, String)> Function(
  List<String> command,
  String cwd,
);

/// Runs a pub (or testkit) command; on Windows through the shell, where
/// `dart` and `flutter` are `.bat` files.
Future<(int, String)> runLocksProcess(List<String> command, String cwd) async {
  try {
    final r = await Process.run(
      command.first,
      command.sublist(1),
      workingDirectory: cwd,
      runInShell: Platform.isWindows,
    );
    return (r.exitCode, '${r.stderr}\n${r.stdout}');
  } on ProcessException catch (e) {
    return (127, e.message);
  }
}

/// The last meaningful line of a command's output.
String lastLine(String output, int code) {
  final lines = [
    for (final l in output.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  return lines.isEmpty ? '$code' : lines.last;
}

/// `passed`, `failed (<n>)`, `failed (exit <code>)` or `unknown` from a
/// testkit run: the `Tests:` line first (it names how many failed); a
/// non-zero exit without a failing test is `failed (exit <code>)`.
String suiteVerdict(int code, String output) {
  final m = RegExp(r'Tests: \d+ \((\d+) passed, (\d+) failed')
      .allMatches(output)
      .toList();
  final failed = m.isEmpty ? 0 : int.parse(m.last.group(2)!);
  if (failed > 0) return 'failed ($failed)';
  if (code != 0) return 'failed (exit $code)';
  return m.isEmpty ? 'unknown' : 'passed';
}

/// A package whose lock resolves an older hosted version of the released
/// package (`--consumers-of`).
class LockConsumer {
  LockConsumer(this.path, this.before);

  /// The package folder, absolute.
  final String path;
  final String before;
  String? after;

  /// `upgraded`, `raised` (its constraint raised to the release), `held`
  /// or `failed`; a path consumer `refreshed` or `failed`.
  String outcome = 'pending';
  String detail = '';

  /// `passed`, `failed (...)`, `unknown` or `none` (with `--test`).
  String tests = '';
}

/// Runs `:locks`; one mode per run (`--check` the default).
class LocksExecutor extends CommandExecutor {
  LocksExecutor({
    this.out,
    LocksProcessRunner? runner,
    this.index,
    this.environment,
  }) : runner = runner ?? runLocksProcess;

  /// Where the report goes (tests); default stdout.
  final StringSink? out;
  final LocksProcessRunner runner;

  /// Where the published versions come from; default pub.dev with the day
  /// cache.
  final PubDevIndex? index;

  /// The environment the pub cache is found in (`PUB_CACHE`, ...); default
  /// the process's.
  final Map<String, String>? environment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':locks walks the repositories itself (--path narrows it)',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final o = args.optionsFor(locksCommandName);
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final model = await _discover(start);
    final run = _LocksRun(
      model: model,
      sink: sink,
      runner: runner,
      index: index ?? HttpPubDevIndex(),
      dryRun: args.dryRun,
      within: _resolvePath(o['path'], model.root.path),
      environment: environment,
    );
    final modes = [
      for (final m in [
        'apply',
        'enforce',
        'refresh',
        'upgrade',
        'commit-dirty',
      ])
        if (o[m] == true) m,
      if (_value(o['upgrade-for']) != null) 'upgrade-for',
      if (_value(o['consumers-of']) != null) 'consumers-of',
    ];
    if (modes.length > 1) {
      return ToolResult.failure(
        ':locks: one mode at a time (${modes.join(', ')} given)',
        exitCode: 2,
      );
    }
    if (o['libraries-only'] == true && !modes.contains('upgrade')) {
      return ToolResult.failure(
        ':locks: --libraries-only goes with --upgrade',
        exitCode: 2,
      );
    }
    final code = switch (modes.isEmpty ? 'check' : modes.single) {
      'apply' => await run.apply(),
      'enforce' => await run.enforce(refresh: false),
      'refresh' => await run.enforce(refresh: true),
      'upgrade' => await run.upgradeStale(
        includeTracked: o['libraries-only'] != true,
      ),
      'commit-dirty' => await run.commitDirty(
        _value(o['host']) ?? Platform.localHostname,
      ),
      'upgrade-for' => await run.upgradeFor(
        _resolvePath(o['upgrade-for'], model.root.path)!,
      ),
      'consumers-of' => await run.consumersOf(
        _value(o['consumers-of'])!,
        targetVersion: _value(o['target-version']),
        withTests: o['test'] == true,
        raise: o['no-raise'] != true,
      ),
      _ => await run.check(everyLock: o['all'] == true),
    };
    return code == 0
        ? const ToolResult.success()
        : ToolResult.failure(':locks: exit $code', exitCode: code);
  }

  /// The workspace model of the tree [start] (absolute) belongs to.
  static Future<WorkspaceModel> _discover(String start) {
    final root = findWorkspaceRootOrNull(start) ?? start;
    return WorkspaceModel.discover(root, projectRoot: root, log: (_) {});
  }

  static String? _value(Object? v) => switch (v) {
    final List<dynamic> l when l.isNotEmpty => '${l.last}',
    final String s when s.isNotEmpty => s,
    _ => null,
  };

  /// [v] absolute, relative to the current folder when it exists there,
  /// else relative to the Tom root (as the rules' findings name paths).
  static String? _resolvePath(Object? v, String tomRoot) {
    final s = _value(v);
    if (s == null) return null;
    if (p.isAbsolute(s)) return p.normalize(s);
    final here = p.normalize(p.absolute(s));
    if (FileSystemEntity.typeSync(here) != FileSystemEntityType.notFound) {
      return here;
    }
    return p.normalize(p.join(tomRoot, s));
  }
}

/// The folder holding `.tom/tom_root.yaml` at or above [start], or null.
String? findTomRoot(String start) {
  var dir = p.normalize(p.absolute(start));
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}

/// The pub cache's version listing of [name]
/// (`<cache>/hosted/pub.dev/.cache/<name>-versions.json`), the cache from
/// [environment] (`PUB_CACHE`, `%LOCALAPPDATA%/Pub/Cache`, `~/.pub-cache`).
String pubCacheVersionsFile(String name, {Map<String, String>? environment}) =>
    p.join(
      PubCacheIntegrity.defaultPubCachePath(environment: environment),
      'hosted',
      'pub.dev',
      '.cache',
      '$name-versions.json',
    );

/// After [name] [version] is on pub.dev:
/// `:locks --consumers-of <name> --target-version <version>` over the Tom
/// root [tomRoot], in process, its report to [sink]: the pub cache's version
/// listing of [name] dropped, every lock below that resolves an older hosted
/// version moved onto the release, and `LOCK <repository> TAB <lock>` for
/// each tracked lock it changed.
/// Exit 0, 1 when a consumer is held or failed.
Future<int> moveConsumers({
  required String tomRoot,
  required String name,
  required String version,
  required StringSink sink,
  LocksProcessRunner runner = runLocksProcess,
  PubDevIndex? index,
  Map<String, String>? environment,
  bool raise = true,
}) async {
  final model = await LocksExecutor._discover(p.normalize(p.absolute(tomRoot)));
  return _LocksRun(
    model: model,
    sink: sink,
    runner: runner,
    index: index ?? HttpPubDevIndex(),
    dryRun: false,
    environment: environment,
  ).consumersOf(name, targetVersion: version, withTests: false, raise: raise);
}

class _LocksRun {
  _LocksRun({
    required this.model,
    required this.sink,
    required this.runner,
    required this.index,
    required this.dryRun,
    this.within,
    this.environment,
  });

  final WorkspaceModel model;
  final StringSink sink;
  final LocksProcessRunner runner;
  final PubDevIndex index;
  final bool dryRun;

  /// `--path`: only packages at or below it.
  final String? within;

  /// Where the pub cache is found; default the process's environment.
  final Map<String, String>? environment;

  String get tomRoot => model.root.path;

  String rel(String abs) {
    final r = p.split(p.relative(abs, from: tomRoot)).join('/');
    return r == '.' ? '.' : r;
  }

  bool _inside(String dir) =>
      within == null || dir == within || p.isWithin(within!, dir);

  /// The repositories walked for applications: the root and the cloned
  /// entries of kind code, fork and workspace (a workspace folder tracks
  /// packages of its own), deepest first; the forks under
  /// `tom_ai/xternal` keep their upstream's rules.
  List<Repository> get repositories {
    final out = [
      for (final r in model.repositories)
        if ((r.isRoot ||
                r.entry?.kind == RepoKind.code ||
                r.entry?.kind == RepoKind.fork ||
                r.entry?.kind == RepoKind.workspace) &&
            !isXternalFork(r.path) &&
            FileSystemEntity.typeSync(p.join(r.absolutePath, '.git')) !=
                FileSystemEntityType.notFound)
          r,
    ];
    out.sort((a, b) => b.path.length.compareTo(a.path.length));
    return out;
  }

  /// Every application of the walked repositories (inside `--path`), and
  /// the libraries with an executable left out.
  ({List<ApplicationPackage> apps, List<String> skipped}) applications() {
    final apps = <ApplicationPackage>[];
    final skipped = <String>[];
    for (final repo in repositories) {
      final left = <SkippedLibrary>[];
      for (final a in applicationsOf(
        repo.absolutePath,
        rootRelative: repo.path,
        skipped: left,
      )) {
        if (_inside(a.directory)) apps.add(a);
      }
      for (final s in left) {
        final dir = s.path.isEmpty
            ? repo.absolutePath
            : p.join(repo.absolutePath, s.path);
        if (!_inside(dir)) continue;
        skipped.add(
          'skipped ${s.name}: library with an executable (${s.reason}) - '
          '${rel(dir)}',
        );
      }
    }
    return (apps: apps, skipped: skipped);
  }

  bool _tracked(ApplicationPackage a) => Process.runSync('git', [
    '-C',
    a.repository,
    'ls-files',
    '--',
    a.lockPath,
  ]).stdout.toString().trim().isNotEmpty;

  String? _read(String path) {
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  /// `--check`: every application tracks its lock, and the tracked locks
  /// (with `--all`, every lock below the walk) are not behind pub.dev.
  Future<int> check({required bool everyLock}) async {
    final (:apps, :skipped) = applications();
    skipped.forEach(sink.writeln);
    final problems = <String>[];
    final locks = <String>[];
    for (final a in apps) {
      final label = rel(a.directory);
      if (isIgnored(a.repository, a.lockPath)) {
        problems.add(
          '$label: application, but its pubspec.lock is ignored '
          '(run :locks --apply)',
        );
      } else if (!_tracked(a)) {
        problems.add(
          '$label: application, pubspec.lock not tracked (git add it)',
        );
      } else {
        locks.add(a.directory);
      }
    }
    if (everyLock) {
      final walk = walkLocks(within ?? tomRoot);
      locks
        ..clear()
        ..addAll(walk.packages);
      if (walk.orphans.isNotEmpty) {
        sink.writeln(
          'skipped ${walk.orphans.length} lock(s) with no pubspec.yaml beside '
          'them (not packages, nothing to upgrade):',
        );
        for (final o in walk.orphans) {
          sink.writeln('    ${rel(o)}');
        }
      }
    }
    var stale = 0, held = 0;
    // A path entry recorded at a version its path package no longer
    // declares makes `pub get --enforce-lockfile` refuse a tracked lock
    // (build_tom pathlocks1). Judged for the tracked application locks only,
    // with or without --all, and without pub.dev.
    for (final a in apps) {
      if (isIgnored(a.repository, a.lockPath) || !_tracked(a)) continue;
      final lockText = _read(p.join(a.directory, 'pubspec.lock'));
      if (lockText == null) continue;
      for (final e in stalePathEntries(a.directory, lockText)) {
        stale++;
        final label = rel(a.directory);
        sink.writeln(
          'STALE $label: ${e.name} ${e.locked} -> ${e.current} (path; '
          'repair: buildkit :locks --upgrade --path $label, or pub get there)',
        );
      }
    }
    String? notMeasured;
    for (final dir in locks) {
      final lockText = _read(p.join(dir, 'pubspec.lock'));
      if (lockText == null) continue;
      final List<LockResolution> found;
      try {
        found = await assessLock(
          lockText: lockText,
          pubspecText: _read(p.join(dir, 'pubspec.yaml')),
          index: index,
        );
      } on PubDevUnavailable catch (e) {
        notMeasured = '$e';
        break;
      }
      for (final r in found) {
        if (r.verdict == LockVerdict.stale) {
          stale++;
          sink.writeln(
            'STALE ${rel(dir)}: ${r.name} ${r.locked} -> ${r.newest} on pub.dev',
          );
        } else {
          held++;
          sink.writeln(
            'HELD  ${rel(dir)}: ${r.name} ${r.locked} -> ${r.newest} needs '
            '${r.blocker}',
          );
        }
      }
    }
    for (final pr in problems) {
      sink.writeln('FAIL  $pr');
    }
    if (notMeasured != null) {
      sink.writeln(
        'NOT MEASURED: $notMeasured; the locks\' currency is not judged',
      );
    }
    sink.writeln(
      'buildkit :locks check: ${apps.length} application package(s), '
      '${locks.length} lock(s) judged, ${problems.length} problem(s), '
      '$stale stale, $held held'
      '${stale > 0 ? ' - run :locks --upgrade (--path <package>) and commit '
                'the tracked locks it changes' : ''}',
    );
    if (problems.isNotEmpty || stale > 0) return 1;
    return notMeasured != null ? 2 : 0;
  }

  /// `--apply`: the anchored re-include in each application's `.gitignore`
  /// where its lock is ignored. Commits nothing.
  Future<int> apply() async {
    final (:apps, :skipped) = applications();
    skipped.forEach(sink.writeln);
    final problems = <String>[];
    final changed = <String>[];
    for (final a in apps) {
      final label = rel(a.directory);
      if (isIgnored(a.repository, a.lockPath)) {
        final gi = File(p.join(a.directory, '.gitignore'));
        final text = gi.existsSync() ? gi.readAsStringSync() : '';
        if (!text.contains(lockReincludeMarker)) {
          final sep = text.isEmpty || text.endsWith('\n') ? '' : '\n';
          if (!dryRun) {
            gi.writeAsStringSync(
              '$text$sep$lockReincludeMarker\n!/pubspec.lock\n',
            );
          }
          changed.add(label);
        }
        if (!dryRun && isIgnored(a.repository, a.lockPath)) {
          problems.add(
            '$label: still ignored after the re-include (a parent rule wins?)',
          );
        }
      }
      if (!File(p.join(a.directory, 'pubspec.lock')).existsSync()) {
        problems.add(
          '$label: no pubspec.lock on this machine - run `${a.tool} pub get` '
          'there',
        );
      }
    }
    for (final c in changed) {
      sink.writeln('re-included pubspec.lock: $c');
    }
    for (final pr in problems) {
      sink.writeln('FAIL  $pr');
    }
    sink.writeln(
      'buildkit :locks apply: ${apps.length} application package(s), '
      '${changed.length} re-included, ${problems.length} problem(s)',
    );
    return problems.isEmpty ? 0 : 1;
  }

  /// `--enforce`: `<tool> pub get --enforce-lockfile` in each application
  /// with a tracked lock. `--refresh`: where it fails, `pub get` (never
  /// upgrades) and name the lock it rewrote.
  Future<int> enforce({required bool refresh}) async {
    final (:apps, skipped: _) = applications();
    final problems = <String>[];
    final changed = <String>[];
    for (final a in apps) {
      if (!_tracked(a)) continue;
      final label = rel(a.directory);
      var (code, output) = await runner([
        a.tool,
        'pub',
        'get',
        '--enforce-lockfile',
      ], a.directory);
      if (code == 0) {
        sink.writeln('ok    $label');
        continue;
      }
      if (!refresh) {
        problems.add(
          '$label: `${a.tool} pub get --enforce-lockfile` failed: '
          '${lastLine(output, code)}',
        );
        continue;
      }
      (code, output) = await runner([a.tool, 'pub', 'get'], a.directory);
      if (code == 0) {
        changed.add(label);
      } else {
        problems.add(
          '$label: `${a.tool} pub get` failed: ${lastLine(output, code)}',
        );
      }
    }
    for (final c in changed) {
      sink.writeln('refreshed pubspec.lock: $c');
    }
    for (final pr in problems) {
      sink.writeln('FAIL  $pr');
    }
    final mode = refresh ? 'refresh' : 'enforce';
    sink.writeln(
      'buildkit :locks $mode: ${apps.length} application package(s), '
      '${changed.length} refreshed, ${problems.length} problem(s)',
    );
    return problems.isEmpty ? 0 : 1;
  }

  /// Whether the package at [dir] depends on [name]: its pubspec names it,
  /// or its lock holds it (a dependency of a dependency).
  bool _dependsOn(String dir, String name) {
    final key = RegExp('^[ \t]+${RegExp.escape(name)}:', multiLine: true);
    for (final f in ['pubspec.yaml', 'pubspec.lock']) {
      final text = _read(p.join(dir, f));
      if (text != null && key.hasMatch(text)) return true;
    }
    return false;
  }

  /// The lock of the package at [dir] as a `LOCK` line names it, when git
  /// tracks it (an application's lock): its repository below the Tom root
  /// (`.` for the root itself) and the lock below the repository. The
  /// repository is the clone git finds for [dir] (a nested clone the
  /// manifest does not list included), else the deepest repository of the
  /// model holding it. Null for an ignored or untracked lock.
  (String, String)? trackedLock(String dir) {
    final at = repositoryFile(dir, 'pubspec.lock');
    if (at == null) return null;
    final (repoName, lockRel, repoAbs) = at;
    final tracked = Process.runSync('git', [
      '-C',
      repoAbs,
      'ls-files',
      '--',
      lockRel,
    ]).stdout.toString().trim();
    return tracked.isEmpty ? null : (repoName, lockRel);
  }

  /// The repository holding [file] of the package at [dir]: its name (the
  /// root-relative path, `.` the root), [file]'s path in it with `/`, and
  /// its folder; null outside every repository of the walk.
  (String, String, String)? repositoryFile(String dir, String file) {
    final real = _realPath(dir);
    final realRoot = _realPath(tomRoot);
    String? top;
    final r = Process.runSync('git', [
      '-C',
      dir,
      'rev-parse',
      '--show-toplevel',
    ]);
    if (r.exitCode == 0) {
      final t = _realPath(r.stdout.toString().trim());
      if (t == realRoot || p.isWithin(realRoot, t)) top = t;
    }
    final String repoAbs;
    final String repoName;
    if (top != null) {
      repoAbs = top;
      repoName = p.split(p.relative(top, from: realRoot)).join('/');
    } else {
      final repo = _repositoryOf(dir);
      if (repo == null) return null;
      repoAbs = _realPath(repo.absolutePath);
      repoName = repo.path.isEmpty ? '.' : repo.path;
    }
    final rel = p
        .split(p.relative(p.join(real, file), from: repoAbs))
        .join('/');
    return (repoName, rel, repoAbs);
  }

  /// `LOCK <repository> TAB <lock>` per entry of [locks], each once.
  void writeLockLines(Iterable<(String, String)> locks) {
    for (final (repo, lockRel) in {...locks}) {
      sink.writeln('LOCK $repo\t$lockRel');
    }
  }

  static String _realPath(String path) {
    try {
      return Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return p.normalize(p.absolute(path));
    }
  }

  /// The deepest walked repository holding [path].
  Repository? _repositoryOf(String path) {
    Repository? best;
    for (final r in model.repositories) {
      if (path == r.absolutePath || p.isWithin(r.absolutePath, path)) {
        if (best == null || r.absolutePath.length > best.absolutePath.length) {
          best = r;
        }
      }
    }
    return best;
  }

  /// `--upgrade-for <package>`: the step a todo that modified a Dart
  /// package runs before its checks: `pub upgrade` (never
  /// `--major-versions`) in the package and in every application of the
  /// walked repositories that depends on it, then each tracked lock the run
  /// changed, `LOCK <repository> TAB <lock>`, for the todo's commit. A
  /// library's lock is upgraded and never listed.
  Future<int> upgradeFor(String target) async {
    final pubspec = _read(p.join(target, 'pubspec.yaml'));
    if (pubspec == null) {
      sink.writeln('FAIL  $target: no pubspec.yaml - not a Dart package');
      return 2;
    }
    final name = pubspecName(pubspec) ?? p.basename(target);
    final real = Directory(target).resolveSymbolicLinksSync();
    final todo = <(String, bool)>[(target, isFlutterPubspec(pubspec))];
    for (final repo in repositories) {
      for (final a in applicationsOf(
        repo.absolutePath,
        rootRelative: repo.path,
      )) {
        if (Directory(a.directory).resolveSymbolicLinksSync() != real &&
            _dependsOn(a.directory, name)) {
          todo.add((a.directory, a.isFlutter));
        }
      }
    }
    final problems = <String>[];
    final listed = <(String, String)>[];
    for (final (dir, flutter) in todo) {
      final tool = flutter ? 'flutter' : 'dart';
      if (dryRun) {
        sink.writeln('would upgrade  ${rel(dir)}  ($tool pub upgrade)');
        continue;
      }
      final lock = p.join(dir, 'pubspec.lock');
      final before = _read(lock);
      final (code, output) = await runner([tool, 'pub', 'upgrade'], dir);
      if (code != 0) {
        problems.add(
          '${rel(dir)}: `$tool pub upgrade` failed: ${lastLine(output, code)}',
        );
        continue;
      }
      sink.writeln('upgraded  ${rel(dir)}');
      if (_read(lock) == before) continue;
      final tracked = trackedLock(dir);
      if (tracked != null) listed.add(tracked);
    }
    writeLockLines(listed);
    for (final pr in problems) {
      sink.writeln('FAIL  $pr');
    }
    if (!dryRun) {
      sink.writeln(
        'buildkit :locks upgrade-for $name: ${todo.length} package(s) upgraded '
        '(${todo.length - 1} dependent application(s)), ${listed.length} '
        'tracked lock(s) changed - commit them with the todo once its checks '
        'pass; ${problems.length} problem(s)',
      );
    }
    return problems.isEmpty ? 0 : 1;
  }

  /// The newest published version of [name] pub would select (no
  /// pre-release, not retracted), or null.
  Future<String?> _latest(String name) async {
    final pkg = await index.package(name);
    if (pkg == null) return null;
    for (final v in pkg.versions.reversed) {
      if (!v.retracted && !isPreRelease(v.version)) return v.version;
    }
    return null;
  }

  /// `--consumers-of <package>`: after a release, move every lock below the
  /// walk that resolves an older hosted version of it onto the new one
  /// (`pub upgrade --unlock-transitive`, which moves it and what it needs to
  /// move, nothing else); a lock still below is tried once more after the
  /// walk (pub's listing can lag a release), then reported held. Before the
  /// upgrade the pub cache's version listing of the package is dropped;
  /// after it, `LOCK <repository> TAB <lock>` for each upgraded consumer
  /// whose lock git tracks (an application's), for the publishing agent's
  /// commit. With `--test`, testkit in each upgraded package.
  Future<int> consumersOf(
    String name, {
    String? targetVersion,
    required bool withTests,
    bool raise = true,
  }) async {
    var target = targetVersion;
    var source = '--target-version';
    if (target == null) {
      try {
        target = await _latest(name);
      } on PubDevUnavailable catch (e) {
        sink.writeln('NOT MEASURED: $e, and no --target-version given');
        return 2;
      }
      source = 'pub.dev';
    }
    if (target == null) {
      sink.writeln(
        'NOT MEASURED: no version of $name on pub.dev, and no '
        '--target-version given',
      );
      return 2;
    }
    final consumers = <LockConsumer>[];
    var level = 0;
    for (final dir in walkLocks(within ?? tomRoot).packages) {
      final hit = parseLock(_read(p.join(dir, 'pubspec.lock')) ?? '')[name];
      if (hit == null || !hit.isHosted) continue;
      if (comparePubVersions(hit.version, target) < 0) {
        consumers.add(LockConsumer(dir, hit.version));
      } else {
        level++;
      }
    }
    sink.writeln('$name: target $target ($source)');
    sink.writeln(
      '$level lock(s) already at the target, ${consumers.length} behind',
    );
    final pathConsumers = _pathConsumers(name);
    if (pathConsumers.isNotEmpty) {
      sink.writeln(
        '${pathConsumers.length} lock(s) take $name by path at a version '
        'its pubspec no longer declares',
      );
    }
    if (dryRun) {
      for (final c in consumers) {
        final own = raise ? _excludingConstraint(c.path, name, target) : null;
        sink.writeln(
          own == null
              ? '    would upgrade ${rel(c.path)}: ${c.before}'
              : '    would raise ${rel(c.path)}: $name $own -> ^$target '
                    '(its constraint excludes the release; kept if analyze '
                    'passes)',
        );
      }
      for (final (dir, e) in pathConsumers) {
        sink.writeln(
          '    would refresh ${rel(dir)}: ${e.locked} -> ${e.current} '
          '(path; pub get)',
        );
      }
      return 0;
    }
    dropVersionsCache(name);
    await upgradeConsumers(consumers, name, target, withTests: withTests);
    if (raise) {
      final raised = <(String, String)>[];
      for (final c in consumers.where((c) => c.outcome == 'held')) {
        final line = await _raiseConsumer(c, name, target);
        if (line != null) raised.add(line);
      }
      for (final (repo, pubspec) in {...raised}) {
        sink.writeln('RAISED $repo\t$pubspec');
      }
    }
    final refreshed = await _refreshPathConsumers(pathConsumers, name);
    writeLockLines([
      for (final c in consumers)
        if (c.outcome == 'upgraded' || c.outcome == 'raised')
          ?trackedLock(c.path),
      for (final r in refreshed)
        if (r.outcome == 'refreshed') ?trackedLock(r.path),
    ]);
    consumers.addAll(refreshed);
    final counts = <String, int>{};
    for (final c in consumers) {
      counts[c.outcome] = (counts[c.outcome] ?? 0) + 1;
    }
    final badSuites = consumers
        .where((c) => c.tests.startsWith('failed') || c.tests == 'unknown')
        .length;
    final parts = [
      for (final k in counts.keys.toList()..sort()) '${counts[k]} $k',
      if (badSuites > 0) '$badSuites suite(s) failed or unread',
    ];
    sink.writeln(
      'summary: ${parts.isEmpty ? 'nothing to do' : parts.join(', ')}',
    );
    final bad = consumers.where(
      (c) =>
          !const {'upgraded', 'refreshed', 'raised'}.contains(c.outcome) ||
          c.tests.startsWith('failed') ||
          c.tests == 'unknown',
    );
    return bad.isEmpty ? 0 : 1;
  }

  /// The consumer's own constraint on [name] when it excludes [target]
  /// (`^0.9.0` against 0.10.1, `^1.4.0` against 2.0.0), else null: such a
  /// consumer is held by its own constraint, and only a raise moves it.
  String? _excludingConstraint(String dir, String name, String target) {
    final own = directConstraints(
      _read(p.join(dir, 'pubspec.yaml')) ?? '',
    )[name];
    return own != null && !allows(own, target) ? own : null;
  }

  /// A dependency line of [name] with its constraint on the same line
  /// (`  tom_x: ^0.9.0`, quoted or not, a comment after it kept).
  static RegExp _constraintLine(String name) => RegExp(
    '^(\\s+${RegExp.escape(name)}:[ \\t]*)([\'"]?)([^\'"#\\n]+?)\\2([ \\t]*(?:#.*)?)\$',
    multiLine: true,
  );

  /// Raises [c]'s constraint on [name] to `^<target>` when it is held by
  /// that constraint alone (build_tom pathlocks2, lockraise1): the pubspec
  /// rewritten (format kept), `pub upgrade --unlock-transitive <name>`, then
  /// `dart|flutter analyze --no-fatal-warnings`; the raise is kept when the
  /// upgrade reaches [target] and analyze reports no error, else pubspec
  /// and lock are put back and [c] stays held with the first failure. On a
  /// 0.x package every minor is breaking by convention (on 1.x every major),
  /// so a held consumer needs this to move at all. Returns the `RAISED`
  /// entry (repository, pubspec) of a kept raise, else null.
  Future<(String, String)?> _raiseConsumer(
    LockConsumer c,
    String name,
    String target,
  ) async {
    final own = _excludingConstraint(c.path, name, target);
    if (own == null) return null;
    final pubspecPath = p.join(c.path, 'pubspec.yaml');
    final lockPath = p.join(c.path, 'pubspec.lock');
    final pubspecBefore = _read(pubspecPath) ?? '';
    final lockBefore = _read(lockPath);
    final re = _constraintLine(name);
    final m = re.firstMatch(pubspecBefore);
    if (m == null) {
      c.detail =
          'its constraint $own excludes $target and is not written on one '
          'line; raise it by hand';
      sink.writeln('    held     ${rel(c.path)}: ${c.detail}');
      return null;
    }
    final raisedTo = '^$target';
    final pubspecAfter = pubspecBefore.replaceRange(
      m.start,
      m.end,
      '${m[1]}${m[2]}$raisedTo${m[2]}${m[4]}',
    );
    File(pubspecPath).writeAsStringSync(pubspecAfter);
    final flutter = isFlutterPubspec(pubspecBefore);
    final tool = flutter ? 'flutter' : 'dart';
    void putBack() {
      File(pubspecPath).writeAsStringSync(pubspecBefore);
      if (lockBefore != null) File(lockPath).writeAsStringSync(lockBefore);
    }

    var (code, output) = await runner([
      tool,
      'pub',
      'upgrade',
      '--unlock-transitive',
      name,
    ], c.path);
    final after = parseLock(_read(lockPath) ?? '')[name]?.version;
    String? why;
    if (code != 0) {
      why = 'pub upgrade failed: ${lastLine(output, code)}';
    } else if (after == null || comparePubVersions(after, target) < 0) {
      why = 'pub upgrade left $name at $after';
    } else {
      (code, output) = await runner([
        tool,
        'analyze',
        '--no-fatal-warnings',
      ], c.path);
      if (code != 0) {
        final error = output
            .split('\n')
            .map((l) => l.trim())
            .firstWhere(
              (l) => l.startsWith('error') || l.contains(' error - '),
              orElse: () => lastLine(output, code),
            );
        why = 'analyze failed: $error';
      }
    }
    if (why != null) {
      putBack();
      c.detail = 'raised to $raisedTo, but $why; put back';
      sink.writeln('    held     ${rel(c.path)}: ${c.detail}');
      return null;
    }
    c
      ..after = after
      ..outcome = 'raised'
      ..detail = '$name $own -> $raisedTo';
    final published = !RegExp(
      r'^publish_to:\s*["\x27]?none',
      multiLine: true,
    ).hasMatch(pubspecBefore);
    sink.writeln(
      '    raised   ${rel(c.path)}: ${c.before} -> $after  ($own -> $raisedTo'
      '${published ? '; needs release' : ''})',
    );
    final at = repositoryFile(c.path, 'pubspec.yaml');
    return at == null ? null : (at.$1, at.$2);
  }

  /// The locks below the walk that take [name] by path (a path dependency
  /// or a `pubspec_overrides.yaml`: the lock records it with `source:
  /// path`) at a version its pubspec no longer declares (build_tom
  /// pathlocks1): after a release `pub get --enforce-lockfile` refuses them.
  ///
  /// A frozen fixture is exempt by its place, as for the lock policy: a lock
  /// in a test, example or template folder, a `zom_` fixture or a fork
  /// under `tom_ai/xternal` is left as it is.
  List<(String, StalePathEntry)> _pathConsumers(String name) => [
    for (final dir in walkLocks(within ?? tomRoot).packages)
      if (!_exemptPlace(dir))
        for (final e in stalePathEntries(
          dir,
          _read(p.join(dir, 'pubspec.lock')) ?? '',
        ))
          if (e.name == name) (dir, e),
  ];

  bool _exemptPlace(String dir) {
    final r = p.split(p.relative(dir, from: tomRoot)).join('/');
    return isLockExcludedPath(r) || isXternalFork(r);
  }

  /// `pub get` in each of [found] (it writes the path package's version and
  /// moves nothing else), one line per lock as `refreshed` or `failed`.
  /// Returns the results as consumers: `refreshed` ones are listed for the
  /// commit, failed ones make the run fail.
  Future<List<LockConsumer>> _refreshPathConsumers(
    List<(String, StalePathEntry)> found,
    String name,
  ) async {
    final out = <LockConsumer>[];
    for (final (dir, e) in found) {
      final tool = isFlutterPubspec(_read(p.join(dir, 'pubspec.yaml')) ?? '')
          ? 'flutter'
          : 'dart';
      final c = LockConsumer(dir, e.locked);
      final (code, output) = await runner([tool, 'pub', 'get'], dir);
      final left = stalePathEntries(
        dir,
        _read(p.join(dir, 'pubspec.lock')) ?? '',
      ).where((x) => x.name == name);
      if (code != 0) {
        c
          ..outcome = 'failed'
          ..detail = lastLine(output, code);
      } else if (left.isEmpty) {
        c
          ..outcome = 'refreshed'
          ..after = e.current
          ..detail = 'path';
      } else {
        c
          ..outcome = 'failed'
          ..detail = 'pub get left $name at ${left.first.locked}';
      }
      final line = StringBuffer(
        '    ${c.outcome.padRight(8)} ${rel(dir)}: ${e.locked} -> '
        '${c.after ?? e.current}',
      );
      line.write('  (${c.detail})');
      sink.writeln(line);
      out.add(c);
    }
    return out;
  }

  /// pub keeps a package's version listing in the pub cache for a while, so
  /// a consumer's upgrade right after a release would not see the new
  /// version: that one entry is dropped (never the whole cache).
  void dropVersionsCache(String name) {
    final file = File(pubCacheVersionsFile(name, environment: environment));
    try {
      if (file.existsSync()) {
        file.deleteSync();
        sink.writeln('dropped the pub cache\'s version listing of $name');
      }
    } on FileSystemException catch (e) {
      sink.writeln(
        'could not drop ${file.path} (${e.osError?.message ?? e.message}); '
        'an upgrade may not see $name yet',
      );
    }
  }

  /// The upgrade of `--consumers-of`, one line per consumer as it finishes.
  Future<void> upgradeConsumers(
    List<LockConsumer> consumers,
    String name,
    String target, {
    required bool withTests,
  }) async {
    Future<void> once(LockConsumer c) async {
      final tool = isFlutterPubspec(_read(p.join(c.path, 'pubspec.yaml')) ?? '')
          ? 'flutter'
          : 'dart';
      final (code, output) = await runner([
        tool,
        'pub',
        'upgrade',
        '--unlock-transitive',
        name,
      ], c.path);
      c.after = parseLock(
        _read(p.join(c.path, 'pubspec.lock')) ?? '',
      )[name]?.version;
      if (code != 0) {
        c
          ..outcome = 'failed'
          ..detail = lastLine(output, code);
      } else if (c.after != null && comparePubVersions(c.after!, target) >= 0) {
        c
          ..outcome = 'upgraded'
          ..detail = '';
      } else {
        c
          ..outcome = 'held'
          ..detail = 'a constraint in its graph keeps it below the target';
      }
      if (withTests && c.outcome == 'upgraded') c.tests = await _tests(c.path);
    }

    void report(LockConsumer c) {
      final line = StringBuffer(
        '    ${c.outcome.padRight(8)} ${rel(c.path)}: ${c.before} -> ${c.after}',
      );
      if (c.detail.isNotEmpty) line.write('  (${c.detail})');
      if (c.tests.isNotEmpty) line.write('  tests: ${c.tests}');
      sink.writeln(line);
    }

    for (final c in consumers) {
      await once(c);
      if (c.outcome != 'held') report(c);
    }
    // Right after a release the first resolve of a run can still see pub's
    // old listing: a lock held on the first attempt is tried once more.
    for (final c in consumers.where((c) => c.outcome == 'held').toList()) {
      await once(c);
      report(c);
    }
  }

  Future<String> _tests(String dir) async {
    if (!Directory(p.join(dir, 'test')).existsSync()) return 'none';
    var (code, output) = await runner(['testkit', ':test'], dir);
    if (output.contains('No tracking file found')) {
      (code, output) = await runner(['testkit', ':baseline'], dir);
    }
    return suiteVerdict(code, output);
  }

  /// `--upgrade`: the targeted repair (tom_aibuild_base `repairLocksBelow`)
  /// of every lock below the walk, tracked ones included: a lock with stale
  /// `tom_*` resolutions gets `pub upgrade --unlock-transitive` of them, and
  /// nothing else moves; a package that reaches a moved one by `path:`
  /// follows. A tracked lock that changed is listed (`LOCK`) for the commit.
  /// Without [includeTracked] (`--libraries-only`) only the ignored locks
  /// move; the tracked ones are counted as left as committed.
  Future<int> upgradeStale({bool includeTracked = true}) async {
    final report = await repairLocksBelow(
      within ?? tomRoot,
      index: index,
      runner: runner,
      includeTracked: includeTracked,
      dryRun: dryRun,
    );
    if (report.notMeasured != null) {
      sink.writeln('NOT MEASURED: ${report.notMeasured}; nothing upgraded');
      return 2;
    }
    if (!includeTracked) {
      try {
        await _plainUpgradeHeld(report);
      } on PubDevUnavailable catch (e) {
        sink.writeln('NOT MEASURED: $e; the held library locks not retried');
        return 2;
      }
    }
    final problems = <String>[];
    var stale = 0;
    for (final r in report.results) {
      final label = rel(r.directory);
      final why = r.follows != null
          ? 'reaches ${rel(r.follows!)} by path'
          : r.reason;
      if (r.follows == null && r.command.isNotEmpty) stale++;
      switch (r.outcome) {
        case LockRepairOutcome.wouldMove:
          sink.writeln('would upgrade  $label  (${r.command.join(' ')}; $why)');
        case LockRepairOutcome.moved:
          final what = r.moved.isEmpty ? why : r.moved.join(', ');
          final plain = _isPlain(r) ? '; plain pub upgrade' : '';
          sink.writeln(
            'upgraded  $label  ($what${r.follows != null ? '; $why' : ''}'
            '$plain)',
          );
        case LockRepairOutcome.unchanged:
          sink.writeln('unchanged $label  ($why)');
        case LockRepairOutcome.held:
          final moved = r.moved.isEmpty
              ? ''
              : ' (moved by a plain pub upgrade: ${r.moved.join(', ')})';
          sink.writeln('HELD  $label: ${r.held.join('; ')}$moved');
        case LockRepairOutcome.failed:
          problems.add('$label: `${r.command.join(' ')}` failed: ${r.detail}');
      }
    }
    writeLockLines([
      for (final r in report.results)
        if (r.lockChanged && r.tracked) ?trackedLock(r.directory),
    ]);
    for (final pr in problems) {
      sink.writeln('FAIL  $pr');
    }
    final changed = report.results.where((r) => r.lockChanged).length;
    if (!includeTracked && report.skippedTracked.isNotEmpty) {
      sink.writeln(
        '${report.skippedTracked.toSet().length} tracked lock(s) left as '
        'committed (--libraries-only)',
      );
    }
    sink.writeln(report.summary);
    sink.writeln(
      'buildkit :locks upgrade: $stale lock(s) stale, '
      '$changed changed, ${problems.length} problem(s)',
    );
    return problems.isEmpty ? 0 : 1;
  }

  /// Whether [r] ran (or plans) the plain `pub upgrade` of a held library
  /// lock.
  static bool _isPlain(LockRepairResult r) =>
      r.follows == null && r.command.length == 3 && r.command.last == 'upgrade';

  /// Why a held resolution of [held] (a `LockResolution` text) cannot move
  /// whatever its own lock resolves: the package's own constraint keeps it.
  static bool _heldByOwnConstraint(String held) =>
      held.contains("held by the package's constraint");

  /// `--libraries-only`: an ignored lock with a resolution held by something
  /// its own lock resolves (a locked third-party package such as `test`, not
  /// the package's own constraint) gets a plain `pub upgrade` (never
  /// `--major-versions`): the lock is host-local and never committed, and
  /// a plain upgrade gives it what a fresh clone's `pub get` gives. The lock
  /// is then assessed again: what moved is reported as moved, what is still
  /// behind stays HELD. A resolution held by the package's own constraint
  /// cannot move either way; it stays HELD.
  Future<void> _plainUpgradeHeld(LockRepairReport report) async {
    for (final r in report.results) {
      if (r.tracked || r.follows != null) continue;
      if (r.outcome != LockRepairOutcome.held) continue;
      if (!r.held.any((h) => !_heldByOwnConstraint(h))) continue;
      final dir = r.directory;
      final lockPath = p.join(dir, 'pubspec.lock');
      final pubspec = _read(p.join(dir, 'pubspec.yaml')) ?? '';
      final before = _read(lockPath) ?? '';
      final command = [
        isFlutterPubspec(pubspec) ? 'flutter' : 'dart',
        'pub',
        'upgrade',
      ];
      final ownHeld = [
        for (final h in r.held)
          if (!_heldByOwnConstraint(h)) h,
      ];
      r.reason =
          'held by its own lock (${ownHeld.join('; ')}): plain pub upgrade';
      if (dryRun) {
        r
          ..command = command
          ..outcome = LockRepairOutcome.wouldMove;
        continue;
      }
      final (code, output) = await runner(command, dir);
      final after = _read(lockPath) ?? '';
      r
        ..command = command
        ..lockChanged = after != before;
      if (code != 0) {
        final lines = output.trim().split('\n');
        r
          ..outcome = LockRepairOutcome.failed
          ..detail = lines.isEmpty ? 'exit $code' : lines.last;
        continue;
      }
      final old = parseLock(before);
      final now = parseLock(after);
      for (final e in now.values) {
        final was = old[e.name];
        if (!isOwnedPackage(e.name) || was == null || !e.isHosted) continue;
        if (comparePubVersions(e.version, was.version) > 0) {
          r.moved.add('${e.name} ${was.version} -> ${e.version}');
        }
      }
      final still = await assessLock(
        lockText: after,
        pubspecText: pubspec,
        index: index,
      );
      r.held
        ..clear()
        ..addAll([for (final x in still) '$x']);
      r.outcome = r.held.isEmpty
          ? LockRepairOutcome.moved
          : LockRepairOutcome.held;
    }
  }

  static const _operations = [
    'MERGE_HEAD',
    'CHERRY_PICK_HEAD',
    'REVERT_HEAD',
    'rebase-merge',
    'rebase-apply',
  ];

  /// The repositories of the lock safety net: [repositories] and the forks
  /// under `tom_ai/xternal` it leaves out, deepest first.
  List<Repository> get _lockNetRepositories {
    final out = [
      for (final r in model.repositories)
        if ((r.isRoot ||
                r.entry?.kind == RepoKind.code ||
                r.entry?.kind == RepoKind.fork ||
                r.entry?.kind == RepoKind.workspace) &&
            FileSystemEntity.typeSync(p.join(r.absolutePath, '.git')) !=
                FileSystemEntityType.notFound)
          r,
    ];
    out.sort((a, b) => b.path.length.compareTo(a.path.length));
    return out;
  }

  /// The packages of [repo] whose modified tracked lock the safety net
  /// commits: in a fork every package that tracks its lock; elsewhere the
  /// applications, then the example packages that track theirs.
  List<ApplicationPackage> _lockNetPackages(Repository repo) {
    final fork = repo.entry?.kind == RepoKind.fork || isXternalFork(repo.path);
    final apps = fork
        ? const <ApplicationPackage>[]
        : applicationsOf(repo.absolutePath, rootRelative: repo.path);
    final seen = {for (final a in apps) a.path};
    return [
      ...apps,
      for (final t in trackedLockPackagesOf(
        repo.absolutePath,
        rootRelative: repo.path,
        fork: fork,
      ))
        if (seen.add(t.path)) t,
    ];
  }

  /// `--commit-dirty`: the safety net of push, reconcile and the dirty
  /// scans: each modified tracked lock of an application whose `pub get
  /// --enforce-lockfile` passes is committed, by path, the passing locks of
  /// a repository together as `Locks: refresh (<host>)`. A lock that does
  /// not resolve stays uncommitted and is named; a conflicted, new or
  /// deleted lock and every lock of a repository in the middle of a merge,
  /// rebase or cherry-pick are not touched. A lock whose package's
  /// `pubspec.yaml` has uncommitted changes goes with them and is named
  /// (`LOCKHELD`). The dirty work's usual rules, rule 2 (the root's
  /// `repo_skills.md` § 2.5): every repository kind - the applications, the
  /// tracked locks of example packages, and in a fork every tracked lock.
  Future<int> commitDirty(String host) async {
    for (final repo in _lockNetRepositories) {
      final gitDir = Process.runSync('git', [
        '-C',
        repo.absolutePath,
        'rev-parse',
        '--absolute-git-dir',
      ]).stdout.toString().trim();
      if (gitDir.isNotEmpty &&
          _operations.any(
            (o) =>
                FileSystemEntity.typeSync(p.join(gitDir, o)) !=
                FileSystemEntityType.notFound,
          )) {
        continue;
      }
      final passing = <(String, String)>[];
      final label = repo.path.isEmpty ? '.' : repo.path;
      for (final a in _lockNetPackages(repo)) {
        if (!_inside(a.directory)) continue;
        final status = Process.runSync('git', [
          '-C',
          repo.absolutePath,
          'status',
          '--porcelain',
          '--',
          a.lockPath,
        ]).stdout.toString();
        if (status.length < 2) continue;
        final xy = status.substring(0, 2);
        if (xy.trim().isEmpty ||
            'UA?'.contains(xy[0]) ||
            'UA?'.contains(xy[1]) ||
            xy.contains('D')) {
          continue;
        }
        // Why: `--enforce-lockfile` checks the lock against the working
        // tree's pubspec; committing the lock alone would leave HEAD with a
        // lock its committed pubspec does not allow.
        final spec = p.posix.join(p.posix.dirname(a.lockPath), 'pubspec.yaml');
        final specStatus = Process.runSync('git', [
          '-C',
          repo.absolutePath,
          'status',
          '--porcelain',
          '--',
          spec,
        ]).stdout.toString();
        if (specStatus.trim().isNotEmpty) {
          sink.writeln(
            'LOCKHELD $label\t${a.lockPath}\tits pubspec.yaml has '
            'uncommitted changes',
          );
          continue;
        }
        final (code, output) = await runner([
          a.tool,
          'pub',
          'get',
          '--enforce-lockfile',
        ], a.directory);
        if (code == 0) {
          passing.add((a.path.isEmpty ? '.' : a.path, a.lockPath));
        } else {
          sink.writeln(
            'LOCKFAIL $label\t${a.lockPath}\t`${a.tool} pub get '
            '--enforce-lockfile` failed: ${lastLine(output, code)}',
          );
        }
      }
      if (passing.isEmpty) continue;
      final names = passing.map((x) => x.$1).join(', ');
      if (dryRun) {
        sink.writeln('WOULDCOMMIT $label\t-\t$names');
        continue;
      }
      final body =
          'The application locks below resolve (`pub get --enforce-lockfile` '
          'passes); committed by the lock safety net (al_the_bear '
          'lockflow2):\n\n${passing.map((x) => '- ${x.$1}').join('\n')}';
      final locks = [for (final x in passing) x.$2];
      final r = Process.runSync('git', [
        '-C',
        repo.absolutePath,
        'commit',
        '-q',
        '--only',
        '-m',
        'Locks: refresh ($host)',
        '-m',
        body,
        '--',
        ...locks,
      ]);
      if (r.exitCode != 0) {
        sink.writeln(
          'LOCKFAIL $label\t${locks.join(', ')}\tthe commit failed: '
          '${'${r.stderr}${r.stdout}'.trim()}',
        );
        continue;
      }
      final sha = Process.runSync('git', [
        '-C',
        repo.absolutePath,
        'rev-parse',
        '--short',
        'HEAD',
      ]).stdout.toString().trim();
      sink.writeln('LOCKCOMMIT $label\t$sha\t$names');
    }
    return 0;
  }
}
