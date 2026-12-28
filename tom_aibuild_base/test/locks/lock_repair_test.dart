/// The targeted lock repair (lock_currency_proposal § 4.1): a lock with a
/// stale `tom_*` resolution gets `pub upgrade --unlock-transitive <the stale
/// packages>`, nothing else; held resolutions are reported, not tried; a
/// tracked lock only on request; offline nothing runs. pub is a stub that
/// rewrites the lock as pub would.
///
/// Test IDs: AIBBAS-LRP-1..8.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

import 'lock_policy_test.dart' show git, lock, pkg;

/// tom_x 1.0.0 -> 1.2.0 can move; tom_h 1.0.0 -> 1.1.0 needs analyzer ^14.
List<PubPackage> index() => [
  pkg('tom_x', {'1.0.0': {}, '1.2.0': {}}),
  pkg('tom_h', {
    '1.0.0': {},
    '1.1.0': {'analyzer': '^14.0.0'},
  }),
  pkg('tom_ok', {'2.0.0': {}}),
];

String pubspec(String name, {bool flutter = false}) =>
    'name: $name\n'
    'environment:\n  sdk: ^3.0.0\n'
    '${flutter ? 'dependencies:\n  flutter:\n    sdk: flutter\n' : ''}';

/// A package folder below [root] with [entries] locked.
String package(
  String root,
  String rel,
  Map<String, (String, String)> entries, {
  bool flutter = false,
}) {
  final dir = Directory(p.join(root, rel))..createSync(recursive: true);
  File(
    p.join(dir.path, 'pubspec.yaml'),
  ).writeAsStringSync(pubspec(p.basename(rel), flutter: flutter));
  File(p.join(dir.path, 'pubspec.lock')).writeAsStringSync(lock(entries));
  return dir.path;
}

/// A pub stub: records each command, and moves the named packages of the
/// lock to [moveTo] (as `pub upgrade --unlock-transitive` would), or fails
/// with [fail].
class FakePub {
  FakePub({this.moveTo = const {}, this.fail});

  final Map<String, String> moveTo;
  final String? fail;
  final calls = <(String, List<String>)>[];

  Future<(int, String)> call(List<String> command, String cwd) async {
    calls.add((cwd, command));
    if (fail != null) return (1, fail!);
    final names = command.skip(4).toSet();
    final f = File(p.join(cwd, 'pubspec.lock'));
    var text = f.readAsStringSync();
    for (final n in names) {
      final to = moveTo[n];
      if (to == null) continue;
      text = text.replaceFirstMapped(
        RegExp('(  $n:\\n(?:    .*\\n)*?    version: )"[^"]*"'),
        (m) => '${m[1]}"$to"',
      );
    }
    f.writeAsStringSync(text);
    return (0, 'Changed ${names.length} dependencies!');
  }
}

class _Offline implements PubDevIndex {
  @override
  Future<PubPackage?> package(String name) async =>
      throw const PubDevUnavailable('offline');
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('lock_repair_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('AIBBAS-LRP-1: a stale tom_* resolution gets pub upgrade '
      '--unlock-transitive of the stale packages only [2026-12-28]', () async {
    final dir = package(tmp.path, 'a', {
      'analyzer': ('hosted', '10.0.0'),
      'tom_x': ('hosted', '1.0.0'),
      'tom_ok': ('hosted', '2.0.0'),
    });
    final pub = FakePub(moveTo: {'tom_x': '1.2.0'});
    final report = await repairLocks(
      packages: [dir],
      index: MapPubDevIndex(index()),
      runner: pub.call,
    );
    expect(pub.calls.single.$2, [
      'dart',
      'pub',
      'upgrade',
      '--unlock-transitive',
      'tom_x',
    ]);
    final r = report.results.single;
    expect(r.outcome, LockRepairOutcome.moved);
    expect(r.moved, ['tom_x 1.0.0 -> 1.2.0']);
    expect(r.lockChanged, isTrue);
    expect(report.summary, 'locks: 1 moved, 0 held');
  });

  test('AIBBAS-LRP-2: a held resolution is reported and not tried; a lock '
      'without a stale or held one is no result [2026-12-28]', () async {
    final held = package(tmp.path, 'h', {
      'analyzer': ('hosted', '10.0.0'),
      'tom_h': ('hosted', '1.0.0'),
    });
    final fine = package(tmp.path, 'f', {'tom_ok': ('hosted', '2.0.0')});
    final pub = FakePub();
    final report = await repairLocks(
      packages: [held, fine],
      index: MapPubDevIndex(index()),
      runner: pub.call,
    );
    expect(pub.calls, isEmpty);
    final r = report.results.single;
    expect(r.directory, held);
    expect(r.outcome, LockRepairOutcome.held);
    expect(r.held.single, startsWith('tom_h 1.0.0 -> 1.1.0 needs analyzer'));
    expect(report.summary, 'locks: 0 moved, 1 held');
  });

  test('AIBBAS-LRP-3: a resolution pub does not move is held; a failing pub '
      'is failed with its last line [2026-12-28]', () async {
    final stuck = package(tmp.path, 's', {'tom_x': ('hosted', '1.0.0')});
    var report = await repairLocks(
      packages: [stuck],
      index: MapPubDevIndex(index()),
      runner: FakePub().call,
    );
    expect(report.results.single.outcome, LockRepairOutcome.held);
    expect(report.results.single.held.single, contains('did not move'));
    report = await repairLocks(
      packages: [stuck],
      index: MapPubDevIndex(index()),
      runner: FakePub(fail: 'Because x...\nversion solving failed.').call,
    );
    final r = report.results.single;
    expect(r.outcome, LockRepairOutcome.failed);
    expect(r.detail, 'version solving failed.');
    expect(report.summary, 'locks: 0 moved, 0 held, 1 failed');
  });

  test('AIBBAS-LRP-4: a tracked lock is left alone unless asked for; '
      'tracked is named on the result [2026-12-28]', () async {
    final dir = package(tmp.path, 'app', {'tom_x': ('hosted', '1.0.0')});
    git(tmp.path, ['init', '-q']);
    git(tmp.path, ['add', '-f', 'app/pubspec.lock', 'app/pubspec.yaml']);
    git(tmp.path, ['commit', '-qm', 'app']);
    final pub = FakePub(moveTo: {'tom_x': '1.2.0'});
    var report = await repairLocks(
      packages: [dir],
      index: MapPubDevIndex(index()),
      runner: pub.call,
    );
    expect(report.results, isEmpty);
    expect(report.skippedTracked, [dir]);
    expect(pub.calls, isEmpty);
    report = await repairLocks(
      packages: [dir],
      index: MapPubDevIndex(index()),
      runner: pub.call,
      includeTracked: true,
    );
    expect(report.results.single.tracked, isTrue);
    expect(report.results.single.outcome, LockRepairOutcome.moved);
  });

  test('AIBBAS-LRP-5: a dry run plans and runs nothing; a Flutter package '
      'is upgraded with flutter [2026-12-28]', () async {
    final dir = package(tmp.path, 'fl', {
      'tom_x': ('hosted', '1.0.0'),
    }, flutter: true);
    final pub = FakePub(moveTo: {'tom_x': '1.2.0'});
    var report = await repairLocks(
      packages: [dir],
      index: MapPubDevIndex(index()),
      runner: pub.call,
      dryRun: true,
    );
    expect(pub.calls, isEmpty);
    final r = report.results.single;
    expect(r.outcome, LockRepairOutcome.wouldMove);
    expect(r.command, [
      'flutter',
      'pub',
      'upgrade',
      '--unlock-transitive',
      'tom_x',
    ]);
    expect(report.summary, 'locks: 1 to move, 0 held (dry run)');
    report = await repairLocks(
      packages: [dir],
      index: MapPubDevIndex(index()),
      runner: pub.call,
    );
    expect(pub.calls.single.$2.first, 'flutter');
  });

  test('AIBBAS-LRP-6: offline nothing runs and the report says the locks '
      'were not measured [2026-12-28]', () async {
    final dir = package(tmp.path, 'a', {'tom_x': ('hosted', '1.0.0')});
    final pub = FakePub();
    final report = await repairLocks(
      packages: [dir],
      index: _Offline(),
      runner: pub.call,
    );
    expect(pub.calls, isEmpty);
    expect(report.notMeasured, contains('pub.dev cannot be read'));
    expect(report.summary, startsWith('locks: not measured'));
  });

  test('AIBBAS-LRP-7: below a scope: every package with a lock, and a '
      'package that reaches a moved one by path follows with the names it '
      'locks [2026-12-28]', () async {
    final host = package(tmp.path, 'repo/host', {'tom_x': ('hosted', '1.0.0')});
    final fixture = package(tmp.path, 'repo/host/test/fx', {
      'tom_x': ('hosted', '1.2.0'),
      'tom_ok': ('hosted', '2.0.0'),
    });
    File(p.join(fixture, 'pubspec.yaml')).writeAsStringSync(
      '${pubspec('fx')}dependencies:\n  host:\n    path: ../..\n',
    );
    final pub = FakePub(moveTo: {'tom_x': '1.2.0'});
    final report = await repairLocksBelow(
      p.join(tmp.path, 'repo'),
      index: MapPubDevIndex(index()),
      runner: pub.call,
    );
    expect(pub.calls.map((c) => c.$1), [host, fixture]);
    expect(pub.calls.last.$2, [
      'dart',
      'pub',
      'upgrade',
      '--unlock-transitive',
      'tom_x',
    ]);
    final follow = report.results.firstWhere((r) => r.directory == fixture);
    expect(follow.reason, contains('reaches'));
    expect(follow.follows, host);
    expect(follow.outcome, LockRepairOutcome.unchanged);
    expect(report.summary, 'locks: 1 moved, 0 held');
  });

  test('AIBBAS-LRP-8: never a deleted lock or --major-versions: a package '
      'without a lock is no result [2026-12-28]', () async {
    final dir = Directory(p.join(tmp.path, 'nolock'))..createSync();
    File(p.join(dir.path, 'pubspec.yaml')).writeAsStringSync(pubspec('n'));
    final pub = FakePub(moveTo: {'tom_x': '1.2.0'});
    final report = await repairLocks(
      packages: [dir.path],
      index: MapPubDevIndex(index()),
      runner: pub.call,
    );
    expect(report.results, isEmpty);
    expect(pub.calls, isEmpty);
    expect(File(p.join(dir.path, 'pubspec.lock')).existsSync(), isFalse);
  });
}
