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
typedef LocksProcessRunner =
    Future<(int, String)> Function(List<String> command, String cwd);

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
  final m = RegExp(
    r'Tests: \d+ \((\d+) passed, (\d+) failed',
  ).allMatches(output).toList();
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

  /// `upgraded`, `held` or `failed`.
  String outcome = 'pending';
  String detail = '';

  /// `passed`, `failed (...)`, `unknown` or `none` (with `--test`).
  String tests = '';
}

/// Runs `:locks`; one mode per run (`--check` the default).
class LocksExecutor extends CommandExecutor {
  LocksExecutor({this.out, LocksProcessRunner? runner, this.index})
    : runner = runner ?? runLocksProcess;

  /// Where the report goes (tests); default stdout.
  final StringSink? out;
  final LocksProcessRunner runner;

  /// Where the published versions come from; default pub.dev with the day
  /// cache.
  final PubDevIndex? index;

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
    final root = findWorkspaceRootOrNull(start) ?? start;
    final model = await WorkspaceModel.discover(
      root,
      projectRoot: root,
      log: (_) {},
    );
    final run = _LocksRun(
      model: model,
      sink: sink,
      runner: runner,
      index: index ?? HttpPubDevIndex(),
      dryRun: args.dryRun,
      within: _resolvePath(o['path'], model.root.path),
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
    final code = switch (modes.isEmpty ? 'check' : modes.single) {
      'apply' => await run.apply(),
      'enforce' => await run.enforce(refresh: false),
      'refresh' => await run.enforce(refresh: true),
      'upgrade' => await run.upgradeStale(),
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
      ),
      _ => await run.check(everyLock: o['all'] == true),
    };
    return code == 0
        ? const ToolResult.success()
        : ToolResult.failure(':locks: exit $code', exitCode: code);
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

class _LocksRun {
  _LocksRun({
    required this.model,
    required this.sink,
    required this.runner,
    required this.index,
    required this.dryRun,
    this.within,
  });

  final WorkspaceModel model;
  final StringSink sink;
  final LocksProcessRunner runner;
  final PubDevIndex index;
  final bool dryRun;

  /// `--path`: only packages at or below it.
  final String? within;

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
      final repo = _repositoryOf(dir);
      if (repo == null || _read(lock) == before) continue;
      final lockRel = p
          .split(p.relative(lock, from: repo.absolutePath))
          .join('/');
      final tracked = Process.runSync('git', [
        '-C',
        repo.absolutePath,
        'ls-files',
        '--',
        lockRel,
      ]).stdout.toString().trim();
      if (tracked.isNotEmpty) {
        listed.add((repo.path.isEmpty ? '.' : repo.path, lockRel));
      }
    }
    for (final (repo, lockRel) in listed) {
      sink.writeln('LOCK $repo\t$lockRel');
    }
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
  /// walk (pub's listing can lag a release), then reported held. With
  /// `--test`, testkit in each upgraded package.
  Future<int> consumersOf(
    String name, {
    String? targetVersion,
    required bool withTests,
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
    if (dryRun) {
      for (final c in consumers) {
        sink.writeln('    would upgrade ${rel(c.path)}: ${c.before}');
      }
      return 0;
    }
    await upgradeConsumers(consumers, name, target, withTests: withTests);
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
          c.outcome != 'upgraded' ||
          c.tests.startsWith('failed') ||
          c.tests == 'unknown',
    );
    return bad.isEmpty ? 0 : 1;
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

  /// `--upgrade`: every lock below the walk with a stale `tom_*` resolution
  /// gets `pub upgrade`; then the packages that reach an upgraded package by
  /// `path:` are upgraded too (a fixture compiles its host's new `lib/`
  /// against its own resolution, so it moves with it). A tracked lock that
  /// changed is listed (`LOCK`) for the commit.
  Future<int> upgradeStale() async {
    final walk = walkLocks(within ?? tomRoot).packages;
    final stale = <String, List<LockResolution>>{};
    try {
      for (final dir in walk) {
        final lockText = _read(p.join(dir, 'pubspec.lock'));
        if (lockText == null) continue;
        final found = [
          for (final r in await assessLock(
            lockText: lockText,
            pubspecText: _read(p.join(dir, 'pubspec.yaml')),
            index: index,
          ))
            if (r.verdict == LockVerdict.stale) r,
        ];
        if (found.isNotEmpty) stale[dir] = found;
      }
    } on PubDevUnavailable catch (e) {
      sink.writeln('NOT MEASURED: $e; nothing upgraded');
      return 2;
    }
    final problems = <String>[];
    final changed = <String>[];
    Future<void> upgrade(String dir, String why) async {
      final tool = isFlutterPubspec(_read(p.join(dir, 'pubspec.yaml')) ?? '')
          ? 'flutter'
          : 'dart';
      if (dryRun) {
        sink.writeln('would upgrade  ${rel(dir)}  ($tool pub upgrade; $why)');
        return;
      }
      final lock = p.join(dir, 'pubspec.lock');
      final before = _read(lock);
      final (code, output) = await runner([tool, 'pub', 'upgrade'], dir);
      if (code != 0) {
        problems.add(
          '${rel(dir)}: `$tool pub upgrade` failed: ${lastLine(output, code)}',
        );
        return;
      }
      sink.writeln('upgraded  ${rel(dir)}  ($why)');
      if (_read(lock) != before) changed.add(dir);
    }

    for (final e in stale.entries) {
      await upgrade(
        e.key,
        e.value.map((r) => '${r.name} ${r.locked} -> ${r.newest}').join(', '),
      );
    }
    if (!dryRun) {
      final moved = {for (final d in changed) p.normalize(d)};
      for (final dir in walk) {
        if (moved.contains(dir) || stale.containsKey(dir)) continue;
        final host = _pathDependencyOn(dir, moved);
        if (host != null) await upgrade(dir, 'reaches ${rel(host)} by path');
      }
    }
    for (final dir in changed) {
      final repo = _repositoryOf(dir);
      if (repo == null) continue;
      final lockRel = p
          .split(
            p.relative(p.join(dir, 'pubspec.lock'), from: repo.absolutePath),
          )
          .join('/');
      final tracked = Process.runSync('git', [
        '-C',
        repo.absolutePath,
        'ls-files',
        '--',
        lockRel,
      ]).stdout.toString().trim();
      if (tracked.isNotEmpty) {
        sink.writeln('LOCK ${repo.path.isEmpty ? '.' : repo.path}\t$lockRel');
      }
    }
    for (final pr in problems) {
      sink.writeln('FAIL  $pr');
    }
    sink.writeln(
      'buildkit :locks upgrade: ${stale.length} lock(s) stale, '
      '${changed.length} changed, ${problems.length} problem(s)',
    );
    return problems.isEmpty ? 0 : 1;
  }

  /// The package of [moved] the package at [dir] depends on by `path:`, or
  /// null.
  String? _pathDependencyOn(String dir, Set<String> moved) {
    final text = _read(p.join(dir, 'pubspec.yaml'));
    if (text == null) return null;
    for (final m in RegExp(
      r'''^\s+path:\s*['"]?([^'"\n#]+?)['"]?\s*$''',
      multiLine: true,
    ).allMatches(text)) {
      final target = p.normalize(p.join(dir, m.group(1)!.trim()));
      if (moved.contains(target)) return target;
    }
    return null;
  }

  static const _operations = [
    'MERGE_HEAD',
    'CHERRY_PICK_HEAD',
    'REVERT_HEAD',
    'rebase-merge',
    'rebase-apply',
  ];

  /// `--commit-dirty`: the safety net of push, reconcile and the dirty
  /// scans: each modified tracked lock of an application whose `pub get
  /// --enforce-lockfile` passes is committed, by path, the passing locks of
  /// a repository together as `Locks: refresh (<host>)`. A lock that does
  /// not resolve stays uncommitted and is named; a conflicted, new or
  /// deleted lock and every lock of a repository in the middle of a merge,
  /// rebase or cherry-pick are not touched. A lock whose package's
  /// `pubspec.yaml` has uncommitted changes goes with them and is named
  /// (`LOCKHELD`).
  Future<int> commitDirty(String host) async {
    for (final repo in repositories) {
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
      for (final a in applicationsOf(
        repo.absolutePath,
        rootRelative: repo.path,
      )) {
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
