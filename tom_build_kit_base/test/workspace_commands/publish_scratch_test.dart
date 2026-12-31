/// `:publish` leaves no compiled probes and no old runs behind in `ztmp/`:
/// the dependents check removes each probe once its verdict is recorded (a
/// failing one keeps only its log), clears what an aborted run left when
/// the next starts; the published-tests check removes hand-made copies of
/// earlier runs; the scan keeps one archive per package.
///
/// Test IDs: BK-PUB-41..45.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/dependents.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/pub_dev_api.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/scan.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/scratch.dart';
import 'package:tom_build_kit_base/src/v2/workspace_commands/publish/verify.dart';

/// pub.dev as a map of packages; archives as bytes.
class _FakePubDev implements PubDevApi {
  final packages = <String, PublishedPackage>{};
  final archives = <String, List<int>>{};
  final dependentsOf = <String, List<String>>{};

  @override
  Future<PublishedPackage?> package(String name) async => packages[name];

  @override
  Future<List<String>> dependents(String name) async =>
      dependentsOf[name] ?? const [];

  @override
  Future<List<int>?> archive(String name, String version) async =>
      archives['$name-$version'];
}

PublishedPackage _published(String name, String version) => PublishedPackage(
  name,
  [PublishedVersion(version: version)],
  latest: PublishedVersion(version: version),
);

/// Every file below [dir], relative to it.
List<String> _filesBelow(String dir) => Directory(dir).existsSync()
    ? [
        for (final e in Directory(dir).listSync(recursive: true))
          if (e is File) p.relative(e.path, from: dir),
      ]
    : const [];

/// Sets [path]'s modification time to two days ago.
Future<void> _age(String path) async {
  final r = await Process.run('touch', ['-t', '202001010000', path]);
  if (r.exitCode != 0) fail('touch: ${r.stderr}');
}

void main() {
  late Directory tmp;
  late String root;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('bk_pub_scratch_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('the dependents check', () {
    late _FakePubDev api;
    late String stage;
    late String work;
    final ran = <String>[];

    /// A dependent [name] 1.0.0 on disk, taking `cand ^1.0.0`.
    String dependent(String name) {
      final dir = p.join(root, 'cache', name);
      File(p.join(dir, 'pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          'name: $name\nversion: 1.0.0\ndependencies:\n  cand: ^1.0.0\n',
        );
      File(p.join(dir, 'lib', '$name.dart'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('library;\n');
      return dir;
    }

    /// pub get writes the probe's package config and lock; a compile writes
    /// a `probe.dill` and fails for `bad` against the candidate (not against
    /// pub.dev's version); [throwFor] throws on its compile.
    ProbeRunner runner({String? throwFor}) =>
        (List<String> cmd, String cwd) async {
          final probe = p.basename(cwd);
          ran.add('${cmd.join(' ')} @ $probe');
          if (cmd.contains('get')) {
            final dep = probe.split('-').first;
            if (dep != '_candidate') {
              File(p.join(cwd, '.dart_tool', 'package_config.json'))
                ..parent.createSync(recursive: true)
                ..writeAsStringSync(
                  '{"configVersion": 2, "packages": ['
                  '{"name": "probe", "rootUri": "../"},'
                  '{"name": "$dep", "rootUri": "${Uri.file(dependent(dep))}"},'
                  '{"name": "cand", "rootUri": "${Uri.file(stage)}"}]}',
                );
              File(p.join(cwd, 'pubspec.lock'))
                  .writeAsStringSync('packages: {}\n');
            }
            return (0, 'Got dependencies!');
          }
          if (cmd.contains('kernel')) {
            if (throwFor != null && probe.startsWith(throwFor)) {
              throw StateError('the compiler went away');
            }
            File(p.join(cwd, 'probe.dill')).writeAsStringSync('x' * 4096);
            if (probe.startsWith('bad') && !probe.endsWith('-published')) {
              return (
                1,
                '${p.join(root, 'cache', 'bad', 'lib', 'bad.dart')}:3:1: '
                    "Error: Member not found: 'gone'.",
              );
            }
          }
          return (0, '');
        };

    setUp(() {
      ran.clear();
      api = _FakePubDev()
        ..packages['cand'] = _published('cand', '1.0.0')
        ..packages['good'] = _published('good', '1.0.0')
        ..packages['bad'] = _published('bad', '1.0.0');
      stage = p.join(root, 'stage');
      File(p.join(stage, 'pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('name: cand\nversion: 1.1.0\n');
      work = p.join(root, 'ztmp', 'dependents_check', 'cand');
    });

    test('BK-PUB-41: a passing probe leaves nothing behind, not even the '
        'work folder [2026-12-30]', () async {
      api.dependentsOf['cand'] = ['good'];
      final report = await DependentsCheck(
        api: api,
        work: work,
        runner: runner(),
        jobs: 1,
      ).run(stage);
      expect(report.code, 0, reason: report.lines.join('\n'));
      expect(report.lines.join('\n'), contains('OK'));
      expect(
        ran,
        contains(
          'dart compile kernel bin/main.dart -o probe.dill '
          '@ good-1.0.0',
        ),
      );
      expect(Directory(work).existsSync(), isFalse);
    });

    test('BK-PUB-42: a failing probe leaves only its log, with the commands '
        'and their output, never its compiled output [2026-12-30]', () async {
      api.dependentsOf['cand'] = ['good', 'bad'];
      final report = await DependentsCheck(
        api: api,
        work: work,
        runner: runner(),
        jobs: 2,
      ).run(stage);
      expect(report.code, 1, reason: report.lines.join('\n'));
      expect(_filesBelow(work), [p.join('logs', 'bad-1.0.0.log')]);
      final log = File(p.join(work, 'logs', 'bad-1.0.0.log'))
          .readAsStringSync();
      expect(log, startsWith('BREAKS bad 1.0.0 (candidate cand 1.1.0)'));
      expect(log, contains(r'$ dart compile kernel bin/main.dart'));
      expect(log, contains("Member not found: 'gone'"));
      expect(report.lines.join('\n'), contains('log: ${p.join(work, 'logs')}'));
      expect(
        _filesBelow(p.dirname(work)).where((f) => f.endsWith('.dill')),
        isEmpty,
      );
    });

    test('BK-PUB-43: the next run clears what an aborted run left: its own '
        'folder and stale siblings, not a fresh sibling; a probe that throws '
        'still removes its folder and keeps a log [2026-12-30]', () async {
      final leftover = p.join(work, 'old-9.9.9');
      File(p.join(leftover, 'probe.dill'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('x');
      final stale = p.join(p.dirname(work), 'other_aborted');
      final fresh = p.join(p.dirname(work), 'other_running');
      for (final d in [stale, fresh]) {
        File(p.join(d, 'x-1.0.0', 'probe.dill'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('x');
      }
      await _age(stale);

      api.dependentsOf['cand'] = ['bad'];
      final report = await DependentsCheck(
        api: api,
        work: work,
        runner: runner(throwFor: 'bad'),
        jobs: 1,
      ).run(stage);
      expect(report.code, 2, reason: report.lines.join('\n'));
      expect(Directory(leftover).existsSync(), isFalse);
      expect(Directory(stale).existsSync(), isFalse);
      expect(Directory(fresh).existsSync(), isTrue);
      expect(_filesBelow(work), [p.join('logs', 'bad-1.0.0.log')]);
      expect(
        File(p.join(work, 'logs', 'bad-1.0.0.log')).readAsStringSync(),
        contains('the compiler went away'),
      );
    });
  });

  test(
    'BK-PUB-44: a published-tests run removes hand-made copies of '
    'earlier runs older than an hour; the newest run stays [2026-12-30]',
    () async {
      final scratch = p.join(root, 'ztmp');
      final work = p.join(scratch, 'published_tests');
      final old = p.join(scratch, 'published_tests_20261202_063315');
      final recent = p.join(scratch, 'published_tests_20261230_070000');
      final other = p.join(scratch, 'published_tests_notes');
      for (final d in [work, old, recent, other]) {
        File(p.join(d, 'x.log'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('x');
      }
      await _age(old);
      await _age(other);
      File(p.join(root, 'pkg', 'pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('name: pkg\n');
      final r = await PublishedTestsVerifier(
        api: _FakePubDev(),
        work: work,
        runner: (cmd, cwd) async => (0, ''),
      ).preflight(p.join(root, 'pkg'));
      expect(r.status, 'NONE');
      expect(Directory(old).existsSync(), isFalse);
      expect(Directory(recent).existsSync(), isTrue);
      expect(Directory(other).existsSync(), isTrue, reason: 'not a run copy');
      expect(Directory(work).existsSync(), isTrue);
      expect(removeOldRunCopies(work), isEmpty);
    },
  );

  test('BK-PUB-45: the scan keeps one archive per package: an older '
      'version\'s goes, another package with the name as prefix stays '
      '[2026-12-30]', () async {
    final scratch = p.join(root, 'publish_scan');
    for (final d in ['lib_a-2.3.3', 'lib_a_extra-2.3.3', 'lib_a-2.3.4']) {
      File(p.join(scratch, d, 'pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('name: x\n');
    }
    File(p.join(scratch, 'lib_a-2.3.4', 'pubspec.yaml'))
        .writeAsStringSync('name: lib_a\nversion: 2.3.4\n');
    final pkg = p.join(root, 'lib_a');
    File(p.join(pkg, 'pubspec.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: lib_a\nversion: 2.3.4\n');
    final api = _FakePubDev()..packages['lib_a'] = _published('lib_a', '2.3.4');
    final r = await scanPackage(pkg, api, scratch: scratch);
    expect(r.state, 'SAME');
    expect(
      Directory(scratch).listSync().map((e) => p.basename(e.path)).toSet(),
      {'lib_a-2.3.4', 'lib_a_extra-2.3.3'},
    );
  });
}
