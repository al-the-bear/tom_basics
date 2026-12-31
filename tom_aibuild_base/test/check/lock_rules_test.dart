/// The rules `locks.current` and `locks.sdk` on the fixture tree: the check
/// rules over the application locks (lib/src/check/rules/lock_rules.dart),
/// run through the check runner on a workspace discovered from
/// ../model/fixture.dart. The lock library itself is tested in
/// tom_build_kit_base (test/locks/lock_policy_test.dart).
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

import '../model/fixture.dart';

/// A machine-shaped pubspec.lock for `{name: (source, version)}`.
String lock(Map<String, (String, String)> entries) {
  final out = StringBuffer('packages:\n');
  entries.forEach((name, e) {
    out
      ..writeln('  $name:')
      ..writeln('    dependency: "direct main"')
      ..writeln('    description:')
      ..writeln('      name: $name')
      ..writeln('    source: ${e.$1}')
      ..writeln('    version: "${e.$2}"');
  });
  return '${out}sdks:\n  dart: ">=3.0.0 <4.0.0"\n';
}

PubPackage pkg(String name, Map<String, Map<String, String>> versions) =>
    PubPackage(name, [
      for (final v in versions.entries)
        PubVersion(v.key, dependencies: v.value),
    ]);

/// check_frozen_locks.py's cache, as published versions: tom_x 2.0.0 needs
/// a newer analyzer than the consumer resolves, tom_y 1.1.0 asks for
/// nothing the consumer lacks.
List<PubPackage> baseIndex() => [
  pkg('tom_x', {
    '1.0.0': {},
    '2.0.0': {'analyzer': '^14.1.0', 'path': '^1.9.0'},
  }),
  pkg('tom_y', {
    '1.0.0': {},
    '1.1.0': {'path': '^1.9.0'},
  }),
];

final consumerLock = lock({
  'analyzer': ('hosted', '10.2.0'),
  'path': ('hosted', '1.9.1'),
  'tom_x': ('hosted', '1.0.0'),
  'tom_y': ('hosted', '1.0.0'),
});

void git(String dir, List<String> args) {
  final r = Process.runSync('git', [
    '-C',
    dir,
    '-c',
    'user.name=t',
    '-c',
    'user.email=t@example.org',
    ...args,
  ]);
  if (r.exitCode != 0) throw StateError('git ${args.join(' ')}: ${r.stderr}');
}

void main() {
  group('the rules on the fixture tree', () {
    late ModelFixture f;
    late Directory cache;
    late String index;

    setUp(() {
      f = ModelFixture.create();
      cache = Directory.systemTemp.createTempSync('aibb_lck_rules_');
      index = p.join(cache.path, 'index.json');
      // wa/pkg/one is a repository of its own: an application with a CLI.
      f.write('wa/pkg/one/bin/one.dart', 'void main() {}\n');
      f.write(
        'wa/pkg/one/pubspec.yaml',
        'name: one_pkg\nversion: 1.0.0\ndependencies:\n  tom_y: ^1.0.0\n',
      );
      f.write('wa/pkg/one/.gitignore', 'pubspec.lock\n');
      f.write('wa/pkg/one/pubspec.lock', consumerLock);
      git(f.abs('wa/pkg/one'), ['add', '-A']);
      git(f.abs('wa/pkg/one'), ['commit', '-q', '-m', 'init']);
      File(index).writeAsStringSync(
        jsonEncode({
          'packages': [for (final x in baseIndex()) x.toJson()],
        }),
      );
    });
    tearDown(() {
      f.delete();
      cache.deleteSync(recursive: true);
    });

    Future<CheckRun> check(List<CheckRule> rules) async {
      final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
      return CheckRunner(
        model,
        rules: rules,
        options: CheckOptions(
          useCache: false,
          toolVersion: 'test',
          cacheFolder: p.join(cache.path, 'verdicts'),
          hashCacheFile: p.join(cache.path, 'hashes.json'),
        ),
      ).run();
    }

    ResultItem item(CheckRun run, String rule) => run.record.items.singleWhere(
      (i) => i.id == rule && i.scope.path == 'pkg/one',
    );

    List<String> codes(ResultItem i) => [
      for (final x in i.findings) '${x.code} ${x.evidence}',
    ];

    test('AIBBAS-LCK-12: locks.tracked names an application whose lock is '
        'ignored, then untracked, and passes once it is tracked; a library '
        'is not judged [2026-12-23]', () async {
      var run = await check(const [LocksTrackedRule()]);
      expect(codes(item(run, 'locks.tracked')), [
        'locks.tracked.ignored one_pkg',
      ]);
      expect(
        item(run, 'locks.tracked').findings.single.location!.file,
        'wa/pkg/one/pubspec.lock',
      );
      f.write(
        'wa/pkg/one/.gitignore',
        'pubspec.lock\n$lockReincludeMarker\n!/pubspec.lock\n',
      );
      run = await check(const [LocksTrackedRule()]);
      expect(codes(item(run, 'locks.tracked')), [
        'locks.tracked.untracked one_pkg',
      ]);
      git(f.abs('wa/pkg/one'), ['add', 'pubspec.lock', '.gitignore']);
      run = await check(const [LocksTrackedRule()]);
      expect(item(run, 'locks.tracked').status, ResultStatus.pass);
      // A library: the CLI gone, nothing judged.
      git(f.abs('wa/pkg/one'), ['rm', '-q', 'bin/one.dart']);
      run = await check(const [LocksTrackedRule()]);
      expect(codes(item(run, 'locks.tracked')), isEmpty);
    });

    test('AIBBAS-LCK-13: locks.current names each stale tom_* resolution of '
        'a tracked application lock (not the held one); an untracked lock '
        'is not judged [2026-12-23]', () async {
      var run = await check([LocksCurrentRule(indexFile: index)]);
      expect(codes(item(run, 'locks.current')), isEmpty);
      f.write('wa/pkg/one/.gitignore', '!/pubspec.lock\n');
      git(f.abs('wa/pkg/one'), ['add', 'pubspec.lock', '.gitignore']);
      run = await check([LocksCurrentRule(indexFile: index)]);
      final i = item(run, 'locks.current');
      expect(i.status, ResultStatus.fail);
      expect(codes(i), ['locks.current.stale tom_y']);
      expect(i.findings.single.message, contains('1.0.0 is behind 1.1.0'));
      expect(i.findings.single.message, contains('^1.0.0'));
    });

    test('AIBBAS-LCK-22: locks.path names a package a tracked application '
        'lock takes by path at a version its pubspec no longer declares, '
        'with the repair; passes once the lock records it; an untracked lock '
        'is not judged [2026-12-31]', () async {
      f.write(
        'wa/pkg/two/pubspec.yaml',
        'name: tom_two\nversion: 2.1.0\nenvironment:\n  sdk: ^3.0.0\n',
      );
      String withPath(String version) => consumerLock.replaceFirst(
        'packages:\n',
        'packages:\n'
            '  tom_two:\n'
            '    dependency: "direct overridden"\n'
            '    description:\n'
            '      path: "../two"\n'
            '      relative: true\n'
            '    source: path\n'
            '    version: "$version"\n',
      );
      f.write('wa/pkg/one/pubspec.lock', withPath('2.0.0'));
      var run = await check(const [LocksPathRule()]);
      expect(codes(item(run, 'locks.path')), isEmpty);
      f.write('wa/pkg/one/.gitignore', '!/pubspec.lock\n');
      git(f.abs('wa/pkg/one'), ['add', '-A']);
      run = await check(const [LocksPathRule()]);
      final i = item(run, 'locks.path');
      expect(i.status, ResultStatus.fail);
      expect(codes(i), ['locks.path.stale tom_two']);
      expect(i.findings.single.message, contains('2.0.0'));
      expect(i.findings.single.message, contains('2.1.0'));
      expect(
        i.findings.single.repeat,
        contains('buildkit :locks --upgrade --path'),
      );
      f.write('wa/pkg/one/pubspec.lock', withPath('2.1.0'));
      run = await check(const [LocksPathRule()]);
      expect(item(run, 'locks.path').status, ResultStatus.pass);
    });

    test('AIBBAS-LCK-17: locks.sdk names an SDK minimum below the tracked '
        'lock\'s and passes once the pubspec is raised; an untracked lock '
        'is not judged [2026-12-25]', () async {
      f.write(
        'wa/pkg/one/pubspec.yaml',
        'name: one_pkg\nversion: 1.0.0\nenvironment:\n  sdk: ^3.11.4\n'
            'dependencies:\n  tom_y: ^1.0.0\n',
      );
      f.write(
        'wa/pkg/one/pubspec.lock',
        consumerLock.replaceFirst('>=3.0.0 <4.0.0', '>=3.13.0 <4.0.0'),
      );
      var run = await check(const [LocksSdkRule()]);
      expect(codes(item(run, 'locks.sdk')), isEmpty);
      f.write('wa/pkg/one/.gitignore', '!/pubspec.lock\n');
      git(f.abs('wa/pkg/one'), ['add', '-A']);
      run = await check(const [LocksSdkRule()]);
      final i = item(run, 'locks.sdk');
      expect(i.status, ResultStatus.fail);
      expect(codes(i), ['locks.sdk.below dart']);
      expect(i.findings.single.message, contains('3.11.4'));
      expect(i.findings.single.message, contains('3.13.0'));
      f.write(
        'wa/pkg/one/pubspec.yaml',
        'name: one_pkg\nversion: 1.0.0\nenvironment:\n  sdk: ^3.13.0\n'
            'dependencies:\n  tom_y: ^1.0.0\n',
      );
      run = await check(const [LocksSdkRule()]);
      expect(item(run, 'locks.sdk').status, ResultStatus.pass);
    });

    test('AIBBAS-LCK-16: the SDK minimums of a pubspec and a lock: ^, >=, '
        'quoted, flutter, any [2026-12-25]', () {
      List<String> f(String pubspec, String lock) => [
        for (final x in sdkLockFindings(pubspecText: pubspec, lockText: lock))
          '${x.sdk} ${x.declared} ${x.needed}',
      ];
      const lock =
          'packages: {}\nsdks:\n  dart: ">=3.13.0 <4.0.0"\n'
          '  flutter: ">=3.38.0"\n';
      expect(f('environment:\n  sdk: ^3.11.4\n', lock), ['dart 3.11.4 3.13.0']);
      expect(f('environment:\n  sdk: ">=3.13.0 <4.0.0"\n', lock), isEmpty);
      expect(f('environment:\n  sdk: ^3.14.0\n', lock), isEmpty);
      expect(f('environment:\n  sdk: ^3.13.0\n  flutter: ">=3.35.0"\n', lock), [
        'flutter 3.35.0 3.38.0',
      ]);
      expect(f('environment:\n  sdk: any\n', lock), isEmpty);
      expect(f('name: x\n', lock), isEmpty);
      expect(f('environment:\n  sdk: ^3.0.0\n', 'packages: {}\n'), isEmpty);
    });

    test('AIBBAS-LCK-14: offline, locks.current cannot run: skip, '
        'cannot-run, with the reason [2026-12-23]', () async {
      f.write('wa/pkg/one/.gitignore', '!/pubspec.lock\n');
      git(f.abs('wa/pkg/one'), ['add', 'pubspec.lock', '.gitignore']);
      final run = await check([
        LocksCurrentRule(indexFile: p.join(cache.path, 'missing.json')),
      ]);
      final i = item(run, 'locks.current');
      expect(i.status, ResultStatus.skip);
      expect(i.subStatus, ResultSubStatus.cannotRun);
      expect(i.reason, contains('pub.dev cannot be read'));
    });
  });
}
