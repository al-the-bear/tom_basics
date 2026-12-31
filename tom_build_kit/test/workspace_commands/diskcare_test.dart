/// `:diskcare` on fixtures: every deleting rule keeps what a process holds
/// and what git tracks, never touches a place outside its list, deletes
/// nothing on a dry run; the day-over-day comparison; Docker images removed
/// by name with a fake docker on the PATH.
///
/// Test IDs: BK-DC-1..10.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base.dart' show TomAttention;
import 'package:tom_build_kit/src/v2/workspace_commands/diskcare/diskcare.dart';

const _gb = 1000 * 1000 * 1000;

/// The machine as a fixture: what is open, what runs, sizes by path, the
/// free space, and a log of the commands and deletions.
class _FakeSystem implements DiskcareSystem {
  _FakeSystem(this.clock);

  DateTime clock;
  final open = <String>[];
  final running = <String>[];
  final sized = <String, int>{};
  int? free = 500 * _gb;
  final ran = <String>[];
  final deleted = <String>[];

  /// Answers per command line prefix.
  final answers = <String, DiskcareRun>{};

  @override
  DateTime now() => clock;

  @override
  Future<OpenPaths> openPaths() async => OpenPaths(open);

  @override
  Future<List<String>> processes() async => running;

  @override
  Future<int?> freeBytes(String path) async => free;

  @override
  Future<Map<String, int>> sizes(List<String> paths) async => {
    for (final x in paths) x: sized[x] ?? 1000,
  };

  @override
  Future<DiskcareRun> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    final line = [executable, ...arguments].join(' ');
    ran.add(line);
    for (final e in answers.entries) {
      if (line.startsWith(e.key)) return e.value;
    }
    // git, go and docker are absent unless a test answers for them.
    return const DiskcareRun(1, '', 'not here');
  }

  @override
  void delete(String path) {
    deleted.add(path);
    LocalDiskcareSystem().delete(path);
  }
}

void main() {
  late Directory tmp;
  late String root;
  late _FakeSystem system;
  final now = DateTime(2026, 12, 31, 12);

  void write(String rel, [String text = 'x']) {
    File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  /// Sets every file and folder at or below [rel] to [days] days ago.
  void age(String rel, int days) {
    final t = now.subtract(Duration(days: days));
    final path = p.join(root, rel);
    final entries = FileSystemEntity.isDirectorySync(path)
        ? [...Directory(path).listSync(recursive: true), Directory(path)]
        : [File(path)];
    for (final e in entries) {
      if (e is File) e.setLastModifiedSync(t);
      Process.runSync('touch', ['-h', '-t', _touch(t), e.path]);
    }
  }

  Diskcare diskcare({TomAttention? attention}) => Diskcare(
    root: root,
    system: system,
    historyFile: p.join(tmp.path, 'history.json'),
    attention: attention,
  );

  bool exists(String rel) =>
      FileSystemEntity.typeSync(p.join(root, rel), followLinks: false) !=
      FileSystemEntityType.notFound;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bk_diskcare_');
    root = p.join(tmp.resolveSymbolicLinksSync(), 'root');
    Directory(root).createSync();
    write('.tom/tom_root.yaml', 'root: true\n');
    write('_ai/quests/alpha/todos.alpha.todo.yaml', '''
todos:
  - id: open7_abcd-something
    status: in-progress
    description: see ztmp/alpha_261201_referenced
  - id: done3_abcd-old
    status: completed
''');
    system = _FakeSystem(now);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test('BK-DC-1: a dry run deletes nothing and records nothing, and lists '
      'what it would delete [2026-12-31]', () async {
    write('ztmp/alpha_261201_old/x.log');
    age('ztmp/alpha_261201_old', 10);
    final r = await diskcare().run(dryRun: true);
    expect(exists('ztmp/alpha_261201_old'), isTrue);
    expect(system.deleted, isEmpty);
    expect(File(p.join(tmp.path, 'history.json')).existsSync(), isFalse);
    expect(r.deleted.map((a) => a.target), [
      p.join(root, 'ztmp/alpha_261201_old'),
    ]);
    expect(r.toText(), contains('would delete: 1'));
  });

  test('BK-DC-2: the ztmp rule keeps tracked, held, open-todo, referenced '
      'and recent entries, deletes old tool-named and rule-named ones, and '
      'asks about the rest [2026-12-31]', () async {
    for (final name in [
      'tracked_thing',
      'held_thing',
      'something_open7a_x',
      'alpha_261201_referenced',
      'alpha_261230_recent',
      'tom_reconcile_code_20261201_101010.log',
      'alpha_261201_done3',
      '261201_scratch',
      'mystery',
    ]) {
      write('ztmp/$name/f.txt');
      age('ztmp/$name', 10);
    }
    age('ztmp/alpha_261230_recent', 1);
    system.answers['git -C $root ls-files'] = DiskcareRun(
      0,
      'ztmp/tracked_thing/f.txt\n',
      '',
    );
    write('.git/HEAD', 'ref: refs/heads/main\n');
    system.open.add(p.join(root, 'ztmp/held_thing/f.txt'));
    final r = await diskcare().run(dryRun: false);
    String decision(String name) => r.actions
        .firstWhere((a) => a.target == p.join(root, 'ztmp', name))
        .decision
        .name;
    expect(decision('tracked_thing'), 'keep');
    expect(decision('held_thing'), 'keep');
    expect(decision('something_open7a_x'), 'keep');
    expect(decision('alpha_261201_referenced'), 'keep');
    expect(decision('alpha_261230_recent'), 'keep');
    expect(decision('tom_reconcile_code_20261201_101010.log'), 'delete');
    expect(decision('alpha_261201_done3'), 'delete');
    expect(decision('261201_scratch'), 'delete');
    expect(decision('mystery'), 'ask');
    for (final kept in [
      'tracked_thing',
      'held_thing',
      'something_open7a_x',
      'alpha_261201_referenced',
      'alpha_261230_recent',
      'mystery',
    ]) {
      expect(exists('ztmp/$kept'), isTrue, reason: kept);
    }
    expect(exists('ztmp/alpha_261201_done3'), isFalse);
    expect(exists('ztmp/261201_scratch'), isFalse);
  });

  test('BK-DC-3: a folder outside the list is never touched, however old '
      'and large [2026-12-31]', () async {
    write('data/big.bin');
    write('pkg/lib/a.dart');
    write('pkg/pubspec.yaml', 'name: pkg\n');
    write('pkg/assets/big.bin');
    age('data', 400);
    age('pkg', 400);
    system.sized[p.join(root, 'data')] = 900 * _gb;
    final r = await diskcare().run(dryRun: false);
    expect(exists('data/big.bin'), isTrue);
    expect(exists('pkg/lib/a.dart'), isTrue);
    expect(exists('pkg/assets/big.bin'), isTrue);
    expect(
      r.actions.where((a) => a.target.contains('${p.separator}data')),
      isEmpty,
    );
  });

  test('BK-DC-4: a Dart project\'s build and .dart_tool go after 2 days '
      'without a source change; recent sources, tracked output and a held '
      'folder stay [2026-12-31]', () async {
    for (final pkg in ['idle', 'busy', 'held', 'tracked']) {
      write('$pkg/pubspec.yaml', 'name: $pkg\n');
      write('$pkg/lib/a.dart');
      write('$pkg/build/out.bin');
      write('$pkg/.dart_tool/package_config.json', '{}');
      age(pkg, 5);
    }
    age('busy/lib/a.dart', 0);
    system.open.add(p.join(root, 'held/build/out.bin'));
    write('tracked/.git/HEAD', 'ref: refs/heads/main\n');
    system.answers['git -C ${p.join(root, 'tracked')} ls-files'] =
        const DiskcareRun(0, 'build/out.bin\n', '');
    final r = await diskcare().run(dryRun: false);
    expect(
      exists('idle/build'),
      isFalse,
      reason: r.actions
          .where((a) => a.target.contains('idle'))
          .map((a) => '${a.target} ${a.decision.name} ${a.reason}')
          .join('\n'),
    );
    expect(exists('idle/.dart_tool'), isFalse);
    expect(exists('idle/lib/a.dart'), isTrue);
    expect(exists('busy/build'), isTrue);
    expect(exists('held/build'), isTrue);
    expect(exists('tracked/build'), isTrue);
    expect(exists('tracked/.dart_tool'), isFalse);
  });

  test('BK-DC-5: a Rust target above 10 GB goes, not while cargo runs; one '
      'within the limit stays [2026-12-31]', () async {
    write('crate/Cargo.toml', '[package]\nname = "c"\n');
    write('crate/target/debug/x');
    write('small/Cargo.toml', '[package]\nname = "s"\n');
    write('small/target/debug/x');
    system.sized[p.join(root, 'crate/target')] = 11 * _gb;
    system.running.add('/usr/local/bin/cargo test --no-fail-fast');
    var r = await diskcare().run(dryRun: false);
    expect(exists('crate/target'), isTrue);
    expect(
      r.actions
          .firstWhere((a) => a.target == p.join(root, 'crate/target'))
          .reason,
      'cargo or rustc runs',
    );
    system.running.clear();
    r = await diskcare().run(dryRun: false);
    expect(exists('crate/target'), isFalse);
    expect(exists('small/target'), isTrue);
  });

  test('BK-DC-6: the Go cache above its limit is cleaned with go clean '
      '-cache, not while a go build runs [2026-12-31]', () async {
    final cache = p.join(tmp.path, 'go-build');
    system.answers['go env GOCACHE'] = DiskcareRun(0, '$cache\n', '');
    system.answers['go clean -cache'] = const DiskcareRun(0, '', '');
    system.sized[cache] = 40 * _gb;
    system.running.add('go test ./...');
    await diskcare().run(dryRun: false);
    expect(system.ran, isNot(contains('go clean -cache')));
    system.running.clear();
    await diskcare().run(dryRun: true);
    expect(system.ran, isNot(contains('go clean -cache')));
    await diskcare().run(dryRun: false);
    expect(system.ran, contains('go clean -cache'));
  });

  test('BK-DC-7: Docker images unused for 7 days are removed by name with a '
      'fake docker on the PATH; never a prune or -f; images a container '
      'uses, recent ones, ones pulled by digest and ones seen for the first '
      'time stay [2026-12-31]', () async {
    final bin = Directory(p.join(tmp.path, 'bin'))..createSync();
    final log = p.join(tmp.path, 'docker.log');
    File(p.join(bin.path, 'docker'))
      ..writeAsStringSync('''#!/bin/bash
echo "\$*" >> "$log"
case "\$1 \$2" in
  "info --format") echo id ;;
  "ps -a") echo c1 ;;
  "inspect -f") echo sha256:used ;;
  "image ls") printf '%s\\n' \\
    'sha256:old\told/app\t1.0\t2026-11-01 10:00:00 +0100 CET' \\
    'sha256:used\tused/app\t2.0\t2026-11-01 10:00:00 +0100 CET' \\
    'sha256:new\tnew/app\t3.0\t2026-12-30 10:00:00 +0100 CET' \\
    'sha256:dig\tkindest/node\t<none>\t2026-08-01 10:00:00 +0100 CET' \\
    'sha256:dangling\t<none>\t<none>\t2026-11-01 10:00:00 +0100 CET' \\
    'sha256:first\tfirst/app\t1.0\t2026-11-01 10:00:00 +0100 CET' ;;
esac
exit 0
''')
      ..createSync();
    Process.runSync('chmod', ['+x', p.join(bin.path, 'docker')]);
    // Only the fake docker and the system's own tools: the real docker,
    // in /usr/local/bin or /opt/homebrew/bin, is out of reach.
    final local = LocalDiskcareSystem(
      environment: {
        'HOME': tmp.path,
        'PATH': '${bin.path}:/usr/bin:/bin:/usr/sbin:/sbin',
      },
    );
    expect(
      (await local.run('docker', ['info', '--format', '{{.ID}}'])).stdout,
      'id\n',
      reason: 'the fake docker answers, not a real one',
    );
    File(log).deleteSync();
    // The history saw these two weeks ago; first/app it has never seen.
    DiskcareHistory(
      dockerSeen: {
        'sha256:old': '2026-12-01',
        'sha256:dangling': '2026-12-01',
        'sha256:used': '2026-12-01',
        'sha256:new': '2026-12-01',
        'sha256:dig': '2026-12-01',
      },
    ).save(p.join(tmp.path, 'history.json'));
    final run = Diskcare(
      root: root,
      system: _Clocked(local, now),
      historyFile: p.join(tmp.path, 'history.json'),
    );
    await run.run(dryRun: false);
    final calls = File(log).readAsLinesSync();
    final rmi = calls.where((c) => c.startsWith('rmi')).toList()..sort();
    expect(rmi, ['rmi old/app:1.0', 'rmi sha256:dangling']);
    expect(calls.where((c) => c.contains('image prune')), isEmpty);
    expect(calls.where((c) => c.contains('system prune')), isEmpty);
    expect(
      calls.where((c) => c.split(' ').contains('-f') && c.startsWith('rmi')),
      isEmpty,
    );
    expect(calls, contains('builder prune -f --filter until=168h'));
    final history = DiskcareHistory.load(p.join(tmp.path, 'history.json'));
    expect(history.dockerSeen['sha256:used'], '2026-12-31');
    // An image seen for the first time starts its 7 days today.
    expect(history.dockerSeen['sha256:first'], '2026-12-31');
  });

  test(
    'BK-DC-8: the day-over-day comparison: growth per place, the '
    'unexplained rest reported, the history kept per day [2026-12-31]',
    () async {
      write('ztmp/keep_me_open/x');
      system.open.add(p.join(root, 'ztmp/keep_me_open/x'));
      system.clock = DateTime(2026, 12, 30, 12);
      system.sized[p.join(root, 'ztmp')] = 1 * _gb;
      system.free = 300 * _gb;
      await diskcare().run(dryRun: false);
      system.clock = now;
      system.sized[p.join(root, 'ztmp')] = 3 * _gb;
      system.free = 290 * _gb;
      final r = await diskcare().run(dryRun: false);
      expect(r.previous?.date, '2026-12-30');
      expect(r.growth.first, isA<MapEntry<String, int>>());
      expect(r.growth.first.key, 'ztmp');
      expect(r.growth.first.value, 2 * _gb);
      // 10 GB used, 2 GB explained: 8 GB unexplained, above the 5 GB limit.
      expect(r.needsUser.join('\n'), contains('unexplained growth: 8.0 GB'));
      final history = DiskcareHistory.load(p.join(tmp.path, 'history.json'));
      expect(history.days.map((d) => d.date), ['2026-12-30', '2026-12-31']);
      expect(r.toJson()['growth'], containsPair('ztmp', 2 * _gb));
    },
  );

  test('BK-DC-9: free space below 100 GB posts one Needs-attention warning '
      'a day; a dry run posts none [2026-12-31]', () async {
    final store = Directory(p.join(tmp.path, 'attention'))..createSync();
    final attention = TomAttention(root: store.path, script: 'test');
    system.free = 80 * _gb;
    final dry = await diskcare(attention: attention).run(dryRun: true);
    expect(dry.warned, isFalse);
    expect(dry.needsUser.join(), contains('below 100.0 GB'));
    final real = await diskcare(attention: attention).run(dryRun: false);
    expect(real.warned, isTrue);
    final again = await diskcare(attention: attention).run(dryRun: false);
    expect(again.warned, isFalse);
    final items = Directory(p.join(store.path, 'items')).listSync();
    expect(items, hasLength(1));
    expect(
      File(items.single.path).readAsStringSync(),
      contains('Disk space low'),
    );
  });

  test('BK-DC-10: the publish probes and old published_tests copies go '
      'after a day; a held or fresh one stays [2026-12-31]', () async {
    write('ztmp/dependents_check/cand/x');
    write('ztmp/dependents_check/fresh/x');
    write('ztmp/published_tests_20261201_101010/x');
    age('ztmp/dependents_check/cand', 3);
    age('ztmp/published_tests_20261201_101010', 3);
    await diskcare().run(dryRun: false);
    expect(exists('ztmp/dependents_check/cand'), isFalse);
    expect(exists('ztmp/dependents_check/fresh'), isTrue);
    expect(exists('ztmp/published_tests_20261201_101010'), isFalse);
  });
}

/// A real system with a fixed clock.
class _Clocked implements DiskcareSystem {
  _Clocked(this.inner, this.clock);

  final DiskcareSystem inner;
  final DateTime clock;

  @override
  DateTime now() => clock;
  @override
  Future<OpenPaths> openPaths() async => OpenPaths(const []);
  @override
  Future<List<String>> processes() async => const [];
  @override
  Future<int?> freeBytes(String path) => inner.freeBytes(path);
  @override
  Future<Map<String, int>> sizes(List<String> paths) => inner.sizes(paths);
  @override
  Future<DiskcareRun> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) => inner.run(executable, arguments, workingDirectory: workingDirectory);
  @override
  void delete(String path) => inner.delete(path);
}

String _touch(DateTime t) =>
    '${t.year}${_pad2(t.month)}${_pad2(t.day)}${_pad2(t.hour)}${_pad2(t.minute)}';
String _pad2(int n) => n.toString().padLeft(2, '0');
