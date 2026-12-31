/// The targeted lock repair (lock_currency_proposal § 4.1, the repair class
/// of `checks_and_scripts.md` § 3): a lock with stale `tom_*` resolutions
/// ([assessLock] against pub.dev) gets
/// `dart|flutter pub upgrade --unlock-transitive <the stale packages>`,
/// which moves them and what they need, nothing else: never a plain
/// `pub upgrade` (third-party churn), never `--major-versions`, never a
/// deleted lock. Held resolutions are reported, not tried. Library locks
/// (untracked) by default; a tracked application lock only on request, as
/// moving one means a commit.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'applications.dart';
import 'lock_currency.dart';
import 'path_entries.dart';
import 'pub_dev.dart';
import 'pub_lock.dart';

/// Runs [command] in [cwd]: its exit code and output.
typedef LockRepairRunner =
    Future<(int, String)> Function(List<String> command, String cwd);

/// What happened to one package's lock.
enum LockRepairOutcome {
  /// The stale packages moved (all of them).
  moved,

  /// Nothing could move: held resolutions, or a stale one pub left behind.
  held,

  /// pub failed.
  failed,

  /// A dry run: the command that would run.
  wouldMove,

  /// A package that follows a moved one by `path:` and whose lock stayed.
  unchanged,
}

/// One package's repair.
class LockRepairResult {
  LockRepairResult(this.directory, {required this.tracked});

  /// The package folder, absolute.
  final String directory;

  /// Whether its `pubspec.lock` is tracked by git.
  final bool tracked;

  LockRepairOutcome outcome = LockRepairOutcome.held;

  /// The pub command run (or planned); empty when nothing ran.
  List<String> command = const [];

  /// `name from -> to` of each resolution that moved.
  final List<String> moved = [];

  /// `name locked -> newest needs ...` of each resolution left behind.
  final List<String> held = [];

  /// pub's last line, for a failure.
  String detail = '';

  /// Why it ran: the stale resolutions, or the package it follows by path.
  String reason = '';

  /// Whether the lock file's text changed.
  bool lockChanged = false;

  /// The package (absolute folder) it follows by `path:`, for a follower.
  String? follows;
}

/// The repair over a set of packages.
class LockRepairReport {
  final List<LockRepairResult> results = [];

  /// Tracked locks left alone (no `includeTracked`), absolute folders.
  final List<String> skippedTracked = [];

  /// Why pub.dev could not be read; nothing ran then.
  String? notMeasured;

  bool dryRun = false;

  int _count(LockRepairOutcome o) =>
      results.where((r) => r.outcome == o).length;

  int get movedCount =>
      _count(dryRun ? LockRepairOutcome.wouldMove : LockRepairOutcome.moved);
  int get heldCount => _count(LockRepairOutcome.held);
  int get failedCount => _count(LockRepairOutcome.failed);

  /// The one summary line: `locks: <n> moved, <m> held` (and failures).
  String get summary {
    if (notMeasured != null) {
      return 'locks: not measured ($notMeasured); nothing repaired';
    }
    final failed = failedCount > 0 ? ', $failedCount failed' : '';
    return dryRun
        ? 'locks: $movedCount to move, $heldCount held$failed (dry run)'
        : 'locks: $movedCount moved, $heldCount held$failed';
  }
}

/// Whether [dir]'s `pubspec.lock` is tracked by git (false outside a
/// repository).
bool isLockTracked(String dir) {
  try {
    final r = Process.runSync('git', [
      '-C',
      dir,
      'ls-files',
      '--',
      'pubspec.lock',
    ]);
    return r.exitCode == 0 && '${r.stdout}'.trim().isNotEmpty;
  } on ProcessException {
    return false;
  }
}

String? _read(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

String _lastLine(String output, int code) {
  final lines = [
    for (final l in output.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
  return lines.isEmpty ? 'exit $code' : lines.last;
}

/// The targeted repair of [packages] (package folders with a lock). Each
/// lock with stale `tom_*` resolutions gets one `pub upgrade
/// --unlock-transitive` of them; then each package of [followers] (default
/// none) that depends by `path:` on a package whose lock moved gets the
/// same for the moved names it locks (a fixture compiles its host's new
/// `lib/` against its own resolution). [isTracked] decides tracked locks
/// (default git), left alone unless [includeTracked]. Offline nothing runs
/// ([LockRepairReport.notMeasured]).
Future<LockRepairReport> repairLocks({
  required List<String> packages,
  required PubDevIndex index,
  required LockRepairRunner runner,
  bool includeTracked = false,
  bool dryRun = false,
  List<String> followers = const [],
  bool Function(String dir) isTracked = isLockTracked,
}) async {
  final report = LockRepairReport()..dryRun = dryRun;
  final plans = <(LockRepairResult, List<LockResolution>)>[];
  try {
    for (final dir in packages) {
      final lockText = _read(p.join(dir, 'pubspec.lock'));
      if (lockText == null) continue;
      final tracked = isTracked(dir);
      if (tracked && !includeTracked) {
        report.skippedTracked.add(dir);
        continue;
      }
      final found = await assessLock(
        lockText: lockText,
        pubspecText: _read(p.join(dir, 'pubspec.yaml')),
        index: index,
      );
      if (found.isEmpty) continue;
      plans.add((LockRepairResult(dir, tracked: tracked), found));
    }
  } on PubDevUnavailable catch (e) {
    report.notMeasured = '$e';
    return report;
  }

  final movedNames = <String, Set<String>>{};
  for (final (result, found) in plans) {
    report.results.add(result);
    final stale = [
      for (final r in found)
        if (r.verdict == LockVerdict.stale) r,
    ];
    for (final r in found) {
      if (r.verdict == LockVerdict.held) result.held.add('$r');
    }
    if (stale.isEmpty) continue;
    result.reason = stale.join(', ');
    final names = [for (final r in stale) r.name];
    await _upgrade(result, names, runner, dryRun);
    if (result.outcome == LockRepairOutcome.failed || dryRun) continue;
    final after = parseLock(
      _read(p.join(result.directory, 'pubspec.lock')) ?? '',
    );
    for (final r in stale) {
      final now = after[r.name]?.version;
      if (now != null && comparePubVersions(now, r.locked) > 0) {
        result.moved.add('${r.name} ${r.locked} -> $now');
      } else {
        result.held.add(
          '${r.name} ${r.locked} -> ${r.newest} did not move '
          '(a constraint in its graph keeps it)',
        );
      }
    }
    result.outcome = result.held.isEmpty
        ? LockRepairOutcome.moved
        : LockRepairOutcome.held;
    if (result.moved.isNotEmpty) {
      movedNames[p.normalize(result.directory)] = {
        for (final m in result.moved) m.substring(0, m.indexOf(' ')),
      };
    }
  }

  if (!dryRun && movedNames.isNotEmpty) {
    final done = {for (final (r, _) in plans) p.normalize(r.directory)};
    for (final dir in followers) {
      if (done.contains(p.normalize(dir))) continue;
      final host = _pathDependencyOn(dir, movedNames.keys.toSet());
      if (host == null) continue;
      final locked = parseLock(_read(p.join(dir, 'pubspec.lock')) ?? '');
      final names = [
        for (final n in movedNames[host]!)
          if (locked[n]?.isHosted ?? false) n,
      ]..sort();
      if (names.isEmpty) continue;
      final tracked = isTracked(dir);
      if (tracked && !includeTracked) {
        report.skippedTracked.add(dir);
        continue;
      }
      final result = LockRepairResult(dir, tracked: tracked)
        ..reason = 'reaches $host by path'
        ..follows = host;
      report.results.add(result);
      await _upgrade(result, names, runner, false);
      if (result.outcome == LockRepairOutcome.failed) continue;
      result.outcome = result.lockChanged
          ? LockRepairOutcome.moved
          : LockRepairOutcome.unchanged;
    }
  }
  await _repairPathEntries(
    report,
    packages: packages,
    runner: runner,
    includeTracked: includeTracked,
    dryRun: dryRun,
    isTracked: isTracked,
  );
  return report;
}

/// The path entries of every lock of [packages] (build_tom pathlocks1): an
/// entry whose recorded version is not the path package's pubspec version
/// gets `pub get` (it writes the current version and moves nothing else).
/// A lock the hosted pass already upgraded is read again first: `pub
/// upgrade` refreshes the path entries too. The entries that moved are
/// listed as `<name> <old> -> <new> (path)`; a run that leaves one behind
/// is held with the entry named.
Future<void> _repairPathEntries(
  LockRepairReport report, {
  required List<String> packages,
  required LockRepairRunner runner,
  required bool includeTracked,
  required bool dryRun,
  required bool Function(String dir) isTracked,
}) async {
  final byDir = {for (final r in report.results) p.normalize(r.directory): r};
  for (final dir in packages) {
    final lockPath = p.join(dir, 'pubspec.lock');
    final before = _read(lockPath);
    if (before == null) continue;
    final stale = stalePathEntries(dir, before);
    if (stale.isEmpty) continue;
    final tracked = isTracked(dir);
    if (tracked && !includeTracked) continue;
    final existing = byDir[p.normalize(dir)];
    final result = existing ?? LockRepairResult(dir, tracked: tracked);
    final note = stale.join(', ');
    result.reason = result.reason.isEmpty ? note : '${result.reason}; $note';
    final command = [
      isFlutterPubspec(_read(p.join(dir, 'pubspec.yaml')) ?? '')
          ? 'flutter'
          : 'dart',
      'pub',
      'get',
    ];
    if (existing == null) report.results.add(result);
    if (dryRun) {
      if (existing == null || existing.command.isEmpty) {
        result
          ..command = command
          ..outcome = LockRepairOutcome.wouldMove;
      }
      continue;
    }
    if (existing != null && existing.outcome == LockRepairOutcome.failed) {
      continue;
    }
    final (code, output) = await runner(command, dir);
    if (existing == null || existing.command.isEmpty) result.command = command;
    final after = _read(lockPath);
    if (after != before) result.lockChanged = true;
    if (code != 0) {
      result
        ..outcome = LockRepairOutcome.failed
        ..detail = _lastLine(output, code);
      continue;
    }
    final left = stalePathEntries(dir, after ?? '');
    final leftNames = {for (final e in left) e.name};
    for (final e in stale) {
      if (!leftNames.contains(e.name)) result.moved.add('$e');
    }
    for (final e in left) {
      result.held.add('$e did not move');
    }
    // A hosted resolution the earlier pass held stays held; otherwise the
    // path repair decides.
    final hostedHeld =
        existing != null && existing.outcome == LockRepairOutcome.held;
    result.outcome = left.isNotEmpty || hostedHeld
        ? LockRepairOutcome.held
        : LockRepairOutcome.moved;
  }
}

/// [repairLocks] over every package with a lock below [scope] (a package or
/// repository folder; `tom_skip.yaml` and the build folders are skipped).
Future<LockRepairReport> repairLocksBelow(
  String scope, {
  required PubDevIndex index,
  required LockRepairRunner runner,
  bool includeTracked = false,
  bool dryRun = false,
  bool Function(String dir) isTracked = isLockTracked,
}) {
  final walk = walkLocks(scope).packages;
  return repairLocks(
    packages: walk,
    index: index,
    runner: runner,
    includeTracked: includeTracked,
    dryRun: dryRun,
    followers: walk,
    isTracked: isTracked,
  );
}

Future<void> _upgrade(
  LockRepairResult result,
  List<String> names,
  LockRepairRunner runner,
  bool dryRun,
) async {
  final dir = result.directory;
  final tool = isFlutterPubspec(_read(p.join(dir, 'pubspec.yaml')) ?? '')
      ? 'flutter'
      : 'dart';
  result.command = [tool, 'pub', 'upgrade', '--unlock-transitive', ...names];
  if (dryRun) {
    result.outcome = LockRepairOutcome.wouldMove;
    return;
  }
  final lock = p.join(dir, 'pubspec.lock');
  final before = _read(lock);
  final (code, output) = await runner(result.command, dir);
  result.lockChanged = _read(lock) != before;
  if (code != 0) {
    result
      ..outcome = LockRepairOutcome.failed
      ..detail = _lastLine(output, code);
  }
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
