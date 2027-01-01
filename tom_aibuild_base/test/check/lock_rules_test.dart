/// The rules `locks.current` and `locks.sdk` on the fixture tree, and the
/// settings of `locks.current` (`everyLock`, `undeclaredPaths`, `floors`) on
/// planted faults: the check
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

  group('locks.current settings (tom_specs checksplit10)', () {
    late Directory tmp;
    late String root;
    late String index;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_lck_settings_');
      root = tmp.resolveSymbolicLinksSync();
      index = p.join(root, 'index.json');
      // The workspace folder: `floors` surfaces are relative to it.
      File(p.join(root, 'buildkit_master.yaml')).writeAsStringSync('name: w\n');
      File(index).writeAsStringSync(
        jsonEncode({
          'packages': [
            for (final x in [
              ...baseIndex(),
              pkg('tom_chain', {'1.0.0': {}, '1.2.0': {}, '2.0.0-dev.1': {}}),
            ])
              x.toJson(),
          ],
        }),
      );
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);

    Future<List<String>> run(
      String project,
      Map<String, Object?> settings,
    ) async {
      const rule = LocksCurrentRule();
      final findings = await LocksCurrentRule(indexFile: index).check(
        RuleContext(
          scope: RuleScope(RuleRunClass.project, project),
          parameters: {
            for (final x in rule.parameters) x.name: x.defaultValue,
            ...settings,
          },
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: project,
            files: const [],
          ),
        ),
      );
      return [for (final f in findings) '${f.code} ${f.evidence} ${f.file}'];
    }

    test('AIBBAS-LCK-23: with everyLock a library\'s untracked lock and a '
        'nested fixture\'s lock behind a release on pub.dev are stale; without '
        'it a library is not judged [2026-12-31]', () async {
      write(
        'repo/lib_pkg/pubspec.yaml',
        'name: lib_pkg\ndependencies:\n  tom_y: ^1.0.0\n',
      );
      write('repo/lib_pkg/pubspec.lock', consumerLock);
      write(
        'repo/lib_pkg/tool/gen/pubspec.yaml',
        'name: gen\ndependencies:\n  tom_y: ^1.0.0\n',
      );
      write('repo/lib_pkg/tool/gen/pubspec.lock', consumerLock);
      // A skipped folder and a lock without a pubspec are not walked.
      write('repo/lib_pkg/build/x/pubspec.yaml', 'name: x\n');
      write('repo/lib_pkg/build/x/pubspec.lock', consumerLock);
      write('repo/lib_pkg/orphan/pubspec.lock', consumerLock);
      expect(await run('repo/lib_pkg', const {}), isEmpty);
      expect(await run('repo/lib_pkg', const {'everyLock': true}), [
        'locks.current.stale tom_y repo/lib_pkg/pubspec.lock',
        'locks.current.stale tom_y repo/lib_pkg/tool/gen/pubspec.lock',
      ]);
    });

    test('AIBBAS-LCK-24: undeclaredPaths names a direct tom_* dependency '
        'resolved from a path the pubspec does not declare; a declared path, '
        'a transitive one and a package with pubspec_overrides.yaml are not '
        'named [2026-12-31]', () async {
      String pathEntry(String name, String dependency) =>
          '  $name:\n'
          '    dependency: "$dependency"\n'
          '    description:\n'
          '      path: "../$name"\n'
          '      relative: true\n'
          '    source: path\n'
          '    version: "1.0.0"\n';
      final lockText = consumerLock.replaceFirst(
        'packages:\n',
        'packages:\n'
            '${pathEntry('tom_gone', 'direct main')}'
            '${pathEntry('tom_kept', 'direct dev')}'
            '${pathEntry('tom_deep', 'transitive')}',
      );
      write(
        'repo/a/pubspec.yaml',
        'name: a\ndependencies:\n  tom_y: ^1.1.0\n  tom_gone: ^1.0.0\n'
            'dev_dependencies:\n  tom_kept:\n    path: ../tom_kept\n',
      );
      write('repo/a/pubspec.lock', lockText);
      final settings = {'everyLock': true, 'undeclaredPaths': true};
      expect(
        (await run(
          'repo/a',
          settings,
        )).where((x) => x.startsWith('locks.current.undeclared-path')),
        ['locks.current.undeclared-path tom_gone repo/a/pubspec.lock'],
      );
      write('repo/a/pubspec_overrides.yaml', 'dependency_overrides: {}\n');
      expect(
        (await run(
          'repo/a',
          settings,
        )).where((x) => x.startsWith('locks.current.undeclared-path')),
        isEmpty,
      );
    });

    test('AIBBAS-LCK-25: floors names a sample or example declaring a chain '
        'package below its newest release on pub.dev, or with no floor; a '
        'library, a current floor and a package off the list are not named '
        '[2026-12-31]', () async {
      write(
        'repo/samples/old/pubspec.yaml',
        'name: old\ndependencies:\n  tom_chain: ^1.0.0\n  tom_y: ^1.0.0\n',
      );
      write(
        'repo/samples/none/pubspec.yaml',
        'name: none\ndependencies:\n  tom_chain: any\n',
      );
      write(
        'repo/samples/current/pubspec.yaml',
        'name: current\ndependencies:\n  tom_chain: ">=1.2.0 <2.0.0"\n',
      );
      write(
        'repo/lib_pkg/pubspec.yaml',
        'name: lib_pkg\ndependencies:\n  tom_chain: ^1.0.0\n',
      );
      write(
        'repo/lib_pkg/example/pubspec.yaml',
        'name: ex\ndev_dependencies:\n  tom_chain: ^1.1.0\n',
      );
      final settings = {
        'floors': {
          'packages': ['tom_chain'],
          'surfaces': ['repo/samples/'],
        },
      };
      final found = [
        for (final project in [
          'repo/samples/old',
          'repo/samples/none',
          'repo/samples/current',
          'repo/lib_pkg',
        ])
          ...await run(project, settings),
      ];
      expect(found, [
        'locks.current.floor tom_chain repo/samples/old/pubspec.yaml',
        'locks.current.floor tom_chain repo/samples/none/pubspec.yaml',
        'locks.current.floor tom_chain repo/lib_pkg/example/pubspec.yaml',
      ]);
    });

    test('AIBBAS-LCK-26: the constraint floor and the declared path '
        'dependencies of a pubspec [2026-12-31]', () {
      expect(constraintFloor('^1.2.0'), '1.2.0');
      expect(constraintFloor('">=1.2.0 <2.0.0"'), '1.2.0');
      expect(constraintFloor('1.3.0'), '1.3.0');
      expect(constraintFloor('any'), isNull);
      expect(constraintFloor('<2.0.0'), isNull);
      expect(constraintFloor('not a constraint'), isNull);
      expect(
        declaredPathDependencies(
          'dependencies:\n  a:\n    path: ../a\n  b: ^1.0.0\n'
          'dev_dependencies:\n  c: {path: ../c}\n'
          'dependency_overrides:\n  d:\n    path: ../d\n',
        ),
        {'a', 'c', 'd'},
      );
      expect(declaredPathDependencies(': not yaml ['), isEmpty);
    });
  });
}
