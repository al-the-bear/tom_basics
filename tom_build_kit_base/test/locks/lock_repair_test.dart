/// The targeted lock repair: a lock with a
/// stale `tom_*` resolution gets `pub upgrade --unlock-transitive <the stale
/// packages>`, nothing else; held resolutions are reported, not tried; a
/// tracked lock only on request; offline nothing runs. pub is a stub that
/// rewrites the lock as pub would.
///
/// Test IDs: AIBBAS-LRP-1..9.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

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
  final calls = <(String, List<String>)>[];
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

  test('AIBBAS-LRP-9: a path entry recorded at a version the path package '
      'no longer declares gets pub get, and is reported as moved; a dry run '
      'plans it; a current entry, a path package without a pubspec, an '
      'absolute path and a tracked lock without includeTracked are handled '
      '[2026-12-31]', () async {
    Directory(p.join(tmp.path, 'two')).createSync();
    File(
      p.join(tmp.path, 'two', 'pubspec.yaml'),
    ).writeAsStringSync('name: tom_two\nversion: 2.1.0\n');
    String pathEntry(
      String name,
      String path,
      String version, {
      bool relative = true,
    }) =>
        '  $name:\n    dependency: "direct overridden"\n    description:\n'
        '      path: "$path"\n      relative: $relative\n'
        '    source: path\n    version: "$version"\n';
    String lockWith(String entries) => lock({
      'tom_ok': ('hosted', '2.0.0'),
    }).replaceFirst('packages:\n', 'packages:\n$entries');
    final stale = package(tmp.path, 'a', const {});
    File(p.join(stale, 'pubspec.lock')).writeAsStringSync(
      lockWith(
        pathEntry('tom_two', '../two', '2.0.0') +
            pathEntry('tom_gone', '../nowhere', '0.1.0'),
      ),
    );
    final current = package(tmp.path, 'b', const {});
    File(p.join(current, 'pubspec.lock')).writeAsStringSync(
      lockWith(
        pathEntry('tom_two', p.join(tmp.path, 'two'), '2.1.0', relative: false),
      ),
    );
    final absolute = package(tmp.path, 'c', const {});
    File(p.join(absolute, 'pubspec.lock')).writeAsStringSync(
      lockWith(
        pathEntry('tom_two', p.join(tmp.path, 'two'), '2.0.0', relative: false),
      ),
    );
    expect(
      [
        for (final e in stalePathEntries(
          stale,
          File(p.join(stale, 'pubspec.lock')).readAsStringSync(),
        ))
          '$e',
      ],
      ['tom_two 2.0.0 -> 2.1.0 (path)'],
    );

    // pub get writes the path package's version into the lock.
    Future<(int, String)> pubGet(List<String> command, String cwd) async {
      calls.add((cwd, command));
      final f = File(p.join(cwd, 'pubspec.lock'));
      f.writeAsStringSync(
        f.readAsStringSync().replaceAllMapped(
          RegExp(
            r'(  tom_two:\n(?:    .*\n|      .*\n)*?    version: )"[^"]*"',
          ),
          (m) => '${m[1]}"2.1.0"',
        ),
      );
      return (0, 'Got dependencies!');
    }

    calls.clear();
    var report = await repairLocks(
      packages: [stale, current, absolute],
      index: MapPubDevIndex(index()),
      runner: pubGet,
      dryRun: true,
    );
    expect(calls, isEmpty);
    expect(
      [for (final r in report.results) p.basename(r.directory)],
      ['a', 'c'],
    );
    expect(report.results.first.outcome, LockRepairOutcome.wouldMove);
    expect(report.results.first.command, ['dart', 'pub', 'get']);
    expect(report.results.first.reason, 'tom_two 2.0.0 -> 2.1.0 (path)');

    report = await repairLocks(
      packages: [stale, current, absolute],
      index: MapPubDevIndex(index()),
      runner: pubGet,
    );
    expect([for (final c in calls) p.basename(c.$1)], ['a', 'c']);
    for (final r in report.results) {
      expect(r.outcome, LockRepairOutcome.moved);
      expect(r.moved, ['tom_two 2.0.0 -> 2.1.0 (path)']);
      expect(r.lockChanged, isTrue);
    }
    expect(report.summary, 'locks: 2 moved, 0 held');

    // A tracked lock is left alone unless asked for.
    final tracked = package(tmp.path, 't', const {});
    File(
      p.join(tracked, 'pubspec.lock'),
    ).writeAsStringSync(lockWith(pathEntry('tom_two', '../two', '2.0.0')));
    calls.clear();
    report = await repairLocks(
      packages: [tracked],
      index: MapPubDevIndex(index()),
      runner: pubGet,
      isTracked: (_) => true,
    );
    expect(calls, isEmpty);
    expect(report.results, isEmpty);
    report = await repairLocks(
      packages: [tracked],
      index: MapPubDevIndex(index()),
      runner: pubGet,
      includeTracked: true,
      isTracked: (_) => true,
    );
    expect(report.results.single.moved, ['tom_two 2.0.0 -> 2.1.0 (path)']);
  });
}
