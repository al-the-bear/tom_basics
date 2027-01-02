/// The lock policy: constraints and versions, the lock reader, stale and
/// held resolutions against pub.dev (check_frozen_locks.py's tests ported,
/// on a recorded index instead of the pub cache), the lock walk, which
/// packages are applications (test_app_locks.sh's check cases), the day
/// cache of pub.dev's answers, and the rules `locks.tracked` and
/// `locks.current` on the fixture tree, with its settings `everyLock`,
/// `undeclaredPaths` and `floors` on planted faults.
///
/// Test IDs: AIBBAS-LCK-1..28.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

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

Future<List<LockResolution>> assess(
  String lockText,
  List<PubPackage> index, {
  String? pubspec,
}) => assessLock(
  lockText: lockText,
  pubspecText: pubspec,
  index: MapPubDevIndex(index),
);

List<(String, String, String)> stale(List<LockResolution> r) => [
  for (final x in r)
    if (x.verdict == LockVerdict.stale) (x.name, x.locked, x.newest),
];

List<(String, String, String?)> held(List<LockResolution> r) => [
  for (final x in r)
    if (x.verdict == LockVerdict.held) (x.name, x.newest, x.blocker),
];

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
  group('constraints and versions', () {
    test('AIBBAS-LCK-1: caret, ranges, any, exact; an unreadable constraint '
        'holds nothing back [2026-12-23]', () {
      expect(allows('^14.1.0', '14.5.0'), isTrue);
      expect(allows('^14.1.0', '14.0.9'), isFalse);
      expect(allows('^14.1.0', '15.0.0'), isFalse);
      expect(allows('^14.1.0', '10.2.0'), isFalse);
      // Below 1.0.0 the caret pins the minor.
      expect(allows('^0.7.2', '0.7.6'), isTrue);
      expect(allows('^0.7.2', '0.8.0'), isFalse);
      expect(allows('>=4.0.3 <6.0.0', '5.0.0'), isTrue);
      expect(allows('>=4.0.3 <6.0.0', '6.0.0'), isFalse);
      expect(allows('>=1.8.2', '9.0.0'), isTrue);
      expect(allows('any', '1.0.0'), isTrue);
      expect(allows('1.2.3', '1.2.3'), isTrue);
      expect(allows('1.2.3', '1.2.4'), isFalse);
      expect(allows('"^1.0.0"', '1.2.0'), isTrue);
      // Unknown syntax must not turn a stale lock into a held one.
      expect(allows('<<garbage>>', '1.0.0'), isTrue);
      expect(comparePubVersions('1.2.0-dev.1', '1.2.0'), lessThan(0));
      expect(comparePubVersions('1.10.0', '1.9.3'), greaterThan(0));
    });

    test('AIBBAS-LCK-2: the lock reader takes names exactly; the pubspec\'s '
        'direct constraints, an override winning [2026-12-23]', () {
      final text = lock({
        'tom_x_extra': ('hosted', '9.0.0'),
        'tom_x': ('hosted', '1.0.0'),
      });
      expect(parseLock(text)['tom_x']?.version, '1.0.0');
      expect(parseLock(text)['tom_x']?.dependency, 'direct main');
      expect(
        parseLock(lock({'tom_x_extra': ('hosted', '9.0.0')}))['tom_x'],
        isNull,
      );
      expect(
        directConstraints('''
name: a
dependencies:
  tom_x: ^1.0.0
  tom_y:
    path: ../y
  tom_z:
    hosted: https://pub.dev
    version: ">=2.0.0 <3.0.0"
  flutter:
    sdk: flutter
dev_dependencies:
  tom_w:
dependency_overrides:
  tom_x: 1.4.0
'''),
        {'tom_x': '1.4.0', 'tom_z': '>=2.0.0 <3.0.0', 'tom_w': 'any'},
      );
    });
  });

  group('stale and held against pub.dev (check_frozen_locks.py, ported)', () {
    test('AIBBAS-LCK-3: a newer version the lock could take is stale; one '
        'excluded by a resolved dependency is held, with the constraint '
        '[2026-12-23]', () async {
      final r = await assess(consumerLock, baseIndex());
      expect(stale(r), [('tom_y', '1.0.0', '1.1.0')]);
      expect(held(r), [
        ('tom_x', '2.0.0', 'analyzer ^14.1.0 (this lock: 10.2.0)'),
      ]);
    });

    test('AIBBAS-LCK-4: an older admissible version still counts as stale '
        '[2026-12-23]', () async {
      final index = baseIndex()
        ..[0] = pkg('tom_x', {
          '1.0.0': {},
          '1.5.0': {'analyzer': '^10.0.0'},
          '2.0.0': {'analyzer': '^14.1.0'},
        });
      final r = await assess(consumerLock, index);
      expect(stale(r), contains(('tom_x', '1.0.0', '1.5.0')));
      expect(held(r), isEmpty);
    });

    test('AIBBAS-LCK-5: a tom_* dependency a published version satisfies '
        'does not hold; one whose versions are all held holds, the reason '
        'naming the chain [2026-12-23]', () async {
      final index = [
        ...baseIndex(),
        pkg('tom_z', {
          '1.0.0': {},
          '2.0.0': {'tom_y': '"^1.1.0"'},
        }),
        pkg('tom_w', {
          '1.0.0': {},
          '2.0.0': {'tom_x': '^2.0.0'},
        }),
      ];
      final movable = await assess(
        lock({
          'analyzer': ('hosted', '10.2.0'),
          'tom_y': ('hosted', '1.0.0'),
          'tom_z': ('hosted', '1.0.0'),
        }),
        index,
      );
      expect(stale(movable), contains(('tom_z', '1.0.0', '2.0.0')));
      expect(held(movable), isEmpty);
      final chained = await assess(
        lock({
          'analyzer': ('hosted', '10.2.0'),
          'tom_w': ('hosted', '1.0.0'),
          'tom_x': ('hosted', '1.0.0'),
        }),
        index,
      );
      expect(stale(chained).map((s) => s.$1), isNot(contains('tom_w')));
      expect(
        held(chained),
        contains((
          'tom_w',
          '2.0.0',
          'tom_x ^2.0.0 (this lock: 1.0.0), held by '
              'analyzer ^14.1.0 (this lock: 10.2.0)',
        )),
      );
    });

    test('AIBBAS-LCK-6: dependency cycles end (both move together); a quoted '
        'constraint is reported unquoted [2026-12-23]', () async {
      final r = await assess(
        lock({'tom_p': ('hosted', '1.0.0'), 'tom_q': ('hosted', '1.0.0')}),
        [
          pkg('tom_p', {
            '1.0.0': {},
            '2.0.0': {'tom_q': '^2.0.0'},
          }),
          pkg('tom_q', {
            '1.0.0': {},
            '2.0.0': {'tom_p': '^2.0.0'},
          }),
        ],
      );
      expect(stale(r).map((s) => s.$1).toList()..sort(), ['tom_p', 'tom_q']);
      expect(held(r), isEmpty);
      final quoted = await assess(
        consumerLock,
        baseIndex()
          ..[0] = pkg('tom_x', {
            '1.0.0': {},
            '2.0.0': {'analyzer': '"^14.1.0"'},
          }),
      );
      expect(held(quoted).map((h) => h.$3), [
        'analyzer ^14.1.0 (this lock: 10.2.0)',
      ]);
    });

    test('AIBBAS-LCK-7: only what the package\'s own constraint allows '
        'counts; pre-releases, retracted versions, unpublished packages and '
        'non-hosted resolutions never [2026-12-23]', () async {
      final r = await assess(
        lock({
          'tom_a': ('hosted', '1.0.0'),
          'tom_b': ('hosted', '1.0.0'),
          'tom_c': ('hosted', '1.0.0'),
          'tom_local': ('hosted', '1.0.0'),
          'tom_path': ('path', '1.0.0'),
          'other': ('hosted', '1.0.0'),
        }),
        [
          // Its constraint ^1.0.0 excludes 2.0.0: 1.2.0 is the newest.
          pkg('tom_a', {'1.0.0': {}, '1.2.0': {}, '2.0.0': {}}),
          pkg('tom_b', {'1.0.0': {}, '1.1.0-dev.1': {}}),
          PubPackage('tom_c', const [
            PubVersion('1.0.0'),
            PubVersion('1.1.0', retracted: true),
          ]),
          pkg('tom_path', {'1.0.0': {}, '9.0.0': {}}),
          pkg('other', {'1.0.0': {}, '9.0.0': {}}),
        ],
        pubspec: 'name: c\ndependencies:\n  tom_a: ^1.0.0\n',
      );
      expect(stale(r), [('tom_a', '1.0.0', '1.2.0')]);
      expect(r.single.constraint, '^1.0.0');
    });
    test(
      'AIBBAS-LCK-28: a newer release the package\'s own constraint '
      'excludes, with none it allows, is held by that constraint (1.x '
      'and 0.x alike); pre-releases and retracted versions do not count; '
      'a version it allows still makes the lock stale [2027-01-02]',
      () async {
        var r = await assess(
          lock({
            'tom_a': ('hosted', '1.0.0'),
            'tom_z': ('hosted', '0.64.0'),
            'tom_p': ('hosted', '1.0.0'),
          }),
          [
            pkg('tom_a', {'1.0.0': {}, '2.0.0': {}}),
            pkg('tom_z', {'0.64.0': {}, '0.65.2': {}}),
            pkg('tom_p', {'1.0.0': {}, '2.0.0-dev.1': {}}),
          ],
          pubspec:
              'name: c\ndependencies:\n  tom_a: ^1.0.0\n  tom_z: ^0.64.0\n'
              '  tom_p: ^1.0.0\n',
        );
        expect(stale(r), isEmpty);
        expect(held(r), [
          (
            'tom_a',
            '2.0.0',
            "its constraint raised, held by the package's "
                'constraint tom_a ^1.0.0',
          ),
          (
            'tom_z',
            '0.65.2',
            "its constraint raised, held by the package's "
                'constraint tom_z ^0.64.0',
          ),
        ]);
        // A version the constraint allows comes first: stale, not held.
        r = await assess(lock({'tom_a': ('hosted', '1.0.0')}), [
          pkg('tom_a', {'1.0.0': {}, '1.1.0': {}, '2.0.0': {}}),
        ], pubspec: 'name: c\ndependencies:\n  tom_a: ^1.0.0\n');
        expect(stale(r), [('tom_a', '1.0.0', '1.1.0')]);
        expect(held(r), isEmpty);
      },
    );

    test('AIBBAS-LCK-15: another locked tom_* package that excludes a newer '
        'version holds it, unless a published version of that package admits '
        'it (pub moves both) [2026-12-23]', () async {
      final locked = lock({
        'tom_d': ('hosted', '1.0.0'),
        'tom_m': ('hosted', '1.0.0'),
      });
      final dependent = pkg('tom_d', {
        '1.0.0': {'tom_m': '^1.0.0'},
      });
      final model = pkg('tom_m', {'1.0.0': {}, '2.0.0': {}});
      final pinned = await assess(locked, [dependent, model]);
      expect(held(pinned), [
        ('tom_m', '2.0.0', 'tom_d 1.0.0 needs tom_m ^1.0.0'),
      ]);
      expect(stale(pinned), isEmpty);
      final movable = await assess(locked, [
        pkg('tom_d', {
          '1.0.0': {'tom_m': '^1.0.0'},
          '1.1.0': {'tom_m': '^2.0.0'},
        }),
        model,
      ]);
      expect(stale(movable), [
        ('tom_d', '1.0.0', '1.1.0'),
        ('tom_m', '1.0.0', '2.0.0'),
      ]);
      // The package's own constraint keeps the dependent where it is.
      final own = await assess(locked, [
        pkg('tom_d', {
          '1.0.0': {'tom_m': '^1.0.0'},
          '2.0.0': {'tom_m': '^2.0.0'},
        }),
        model,
      ], pubspec: 'name: c\ndependencies:\n  tom_d: ^1.0.0\n');
      // tom_d itself is held by that constraint (2.0.0 is out of ^1.0.0),
      // and tom_m by tom_d.
      expect(held(own), [
        (
          'tom_d',
          '2.0.0',
          "its constraint raised, held by the package's "
              'constraint tom_d ^1.0.0',
        ),
        (
          'tom_m',
          '2.0.0',
          'tom_d 1.0.0 needs tom_m ^1.0.0, held by the '
              "package's constraint tom_d ^1.0.0",
        ),
      ]);
      // Its own dependency kept by the package's constraint.
      final kept = await assess(
        lock({'tom_m': ('hosted', '1.0.0'), 'tom_n': ('hosted', '1.0.0')}),
        [
          pkg('tom_m', {'1.0.0': {}, '2.0.0': {}}),
          pkg('tom_n', {
            '1.0.0': {},
            '1.1.0': {'tom_m': '^2.0.0'},
          }),
        ],
        pubspec: 'name: c\ndependencies:\n  tom_m: ^1.0.0\n',
      );
      // tom_m itself is held by the package's constraint (2.0.0 is out of
      // ^1.0.0), and tom_n by it.
      expect(held(kept), [
        (
          'tom_m',
          '2.0.0',
          "its constraint raised, held by the package's "
              'constraint tom_m ^1.0.0',
        ),
        (
          'tom_n',
          '1.1.0',
          "tom_m ^2.0.0 (this lock: 1.0.0), held by the package's constraint "
              'tom_m ^1.0.0',
        ),
      ]);
    });

    test('AIBBAS-LCK-19: a third-party dependency holds only when the '
        'package\'s own constraint or a locked package that pub upgrade '
        '--unlock-transitive does not free keeps it [2026-12-29]', () async {
      final index = [
        pkg('tom_r', {
          '1.0.0': {'dep': '^1.0.0', 'mid': '^1.0.0'},
          '1.1.0': {'dep': '^1.2.0', 'mid': '^1.0.0'},
        }),
        pkg('dep', {'1.1.0': {}, '1.2.0': {}}),
        pkg('mid', {
          '1.0.0': {'dep': '>=1.0.0 <1.2.0'},
          '1.1.0': {'dep': '^1.0.0'},
        }),
        pkg('other', {
          '1.0.0': {'dep': '>=1.0.0 <1.2.0'},
        }),
      ];
      // Its own transitive dependency, constrained by nothing else: the
      // upgrade frees it with the package.
      final transitive = await assess(
        lock({'dep': ('hosted', '1.1.0'), 'tom_r': ('hosted', '1.0.0')}),
        index,
      );
      expect(stale(transitive), [('tom_r', '1.0.0', '1.1.0')]);
      expect(held(transitive), isEmpty);
      // A locked dependency of the package that constrains it is freed too.
      final freed = await assess(
        lock({
          'dep': ('hosted', '1.1.0'),
          'mid': ('hosted', '1.0.0'),
          'tom_r': ('hosted', '1.0.0'),
        }),
        index,
      );
      expect(stale(freed), [('tom_r', '1.0.0', '1.1.0')]);
      // The package's own constraint keeps it.
      final own = await assess(
        lock({'dep': ('hosted', '1.1.0'), 'tom_r': ('hosted', '1.0.0')}),
        index,
        pubspec:
            'name: c\ndependencies:\n  tom_r: ^1.0.0\n  dep: ">=1.0.0 <1.2.0"\n',
      );
      expect(held(own), [
        (
          'tom_r',
          '1.1.0',
          'dep ^1.2.0 (this lock: 1.1.0), held by the package\'s constraint '
              'dep >=1.0.0 <1.2.0',
        ),
      ]);
      // Another lock entry outside what the upgrade frees keeps it.
      final unrelated = await assess(
        lock({
          'dep': ('hosted', '1.1.0'),
          'other': ('hosted', '1.0.0'),
          'tom_r': ('hosted', '1.0.0'),
        }),
        index,
      );
      expect(held(unrelated), [
        (
          'tom_r',
          '1.1.0',
          'dep ^1.2.0 (this lock: 1.1.0), held by other 1.0.0 needs dep '
              '>=1.0.0 <1.2.0',
        ),
      ]);
      expect(stale(unrelated), isEmpty);
    });

    test('AIBBAS-LCK-20: tom_brain_access before build_tom lockrep6: '
        'tom_d4rt_dcli 2.12.3 needs pubspec_manager ^4.2.0 (this lock 4.1.1), '
        'which only tom_d4rt_dcli constrains: stale, not held (recorded '
        'index) [2026-12-29]', () async {
      final dir = p.join('test', 'fixtures', 'locks', 'tom_brain_access');
      final r = await assessLock(
        lockText: File(p.join(dir, 'pubspec.lock.txt')).readAsStringSync(),
        pubspecText: File(p.join(dir, 'pubspec.yaml.txt')).readAsStringSync(),
        index: MapPubDevIndex.fromFile(p.join(dir, 'index.json')),
      );
      expect(stale(r), [('tom_d4rt_dcli', '2.12.2', '2.12.3')]);
      expect(held(r), isEmpty);
    });
  });

  group('walk and applications', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('aibb_lck_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    void write(String rel, String text) => File(p.join(tmp.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);

    test('AIBBAS-LCK-8: the walk takes packages with a lock; orphan locks '
        'apart; tom_skip, ztmp, build and hidden folders not entered '
        '[2026-12-23]', () {
      for (final rel in [
        'kept',
        'archived',
        'archived/inner',
        'ztmp/scratch',
        '.hidden/x',
      ]) {
        write('$rel/pubspec.yaml', 'name: x\n');
        write('$rel/pubspec.lock', 'packages: {}\n');
      }
      write('archived/tom_skip.yaml', '');
      write('fixture_only/pubspec.lock', 'packages: {}\n');
      final walk = walkLocks(tmp.path);
      expect([for (final x in walk.packages) p.basename(x)], ['kept']);
      expect([for (final x in walk.orphans) p.basename(x)], ['fixture_only']);
    });

    test('AIBBAS-LCK-9: applications are derived from the tracked files: a '
        'CLI, a Flutter app; not a library, a zom_ fixture, an example, a '
        'test fixture, a template, a library with an executable (its '
        'reason kept) [2026-12-23]', () {
      final repo = p.join(tmp.path, 'code', 'sub');
      void w(String rel, String text) => write('code/sub/$rel', text);
      w('tool/pubspec.yaml', 'name: tool\n');
      w('tool/bin/tool.dart', 'void main() {}\n');
      w(
        'app/pubspec.yaml',
        'name: app\ndependencies:\n  flutter:\n    sdk: flutter\n',
      );
      w('app/lib/main.dart', 'void main() {}\n');
      w('lib_only/pubspec.yaml', 'name: lib_only\n');
      w('lib_only/lib/l.dart', '');
      w('zom_fix/pubspec.yaml', 'name: zom_fix\n');
      w('zom_fix/bin/x.dart', '');
      w('lib_only/example/pubspec.yaml', 'name: example\n');
      w('lib_only/example/bin/e.dart', '');
      w('tool/test/fixture_pkg/pubspec.yaml', 'name: fixture_pkg\n');
      w('tool/test/fixture_pkg/bin/f.dart', '');
      w('tpl_template/pubspec.yaml', 'name: tpl\n');
      w('tpl_template/bin/t.dart', '');
      w('tom_build_base/pubspec.yaml', 'name: tom_build_base\n');
      w('tom_build_base/bin/tom_attention.dart', '');
      w('webwork_kit/pubspec.yaml', 'name: tom_webwork_testkit\n');
      w('webwork_kit/bin/webwork_coverage.dart', '');
      w('untracked_cli/pubspec.yaml', 'name: untracked_cli\n');
      Process.runSync('git', ['init', '-q', repo]);
      git(repo, ['add', '--', '.', ':!untracked_cli']);
      final skipped = <SkippedLibrary>[];
      final apps = applicationsOf(
        repo,
        rootRelative: 'code/sub',
        skipped: skipped,
      );
      expect(
        [for (final a in apps) (a.path, a.tool)],
        [('app', 'flutter'), ('tool', 'dart')],
      );
      expect(
        [for (final x in skipped) x.name],
        ['tom_build_base', 'tom_webwork_testkit'],
      );
      expect(skipped.first.reason, contains('convenience CLI'));
      expect(
        skipped.last.reason,
        'Webwork\'s test fixtures and coverage carriers, a dev dependency of '
        'thirteen packages; bin/webwork_coverage.dart runs the coverage as a '
        'process for tom_webwork_core\'s tests',
      );
      expect(isXternalFork('tom_ai/xternal/fk/pkg'), isTrue);
      expect(isXternalFork('tom_ai/xternalish'), isFalse);
    });

    test('AIBBAS-LCK-27: the lock safety net\'s other packages (the dirty '
        'work\'s usual rules, rule 2): an example that tracks its lock; in a '
        'fork every package that tracks its lock; never an untracked lock, a '
        'test fixture or a lock without its tracked pubspec [2027-01-01]', () {
      final repo = p.join(tmp.path, 'code', 'fk');
      void w(String rel, String text) => write('code/fk/$rel', text);
      w('pubspec.yaml', 'name: plugin\n');
      w('pubspec.lock', 'packages: {}\n');
      w(
        'example/pubspec.yaml',
        'name: plugin_example\ndependencies:\n  flutter:\n    sdk: flutter\n',
      );
      w('example/pubspec.lock', 'packages: {}\n');
      w('lib_only/pubspec.yaml', 'name: lib_only\n');
      w('lib_only/pubspec.lock', 'packages: {}\n');
      w('test/fixture_pkg/pubspec.yaml', 'name: fixture_pkg\n');
      w('test/fixture_pkg/pubspec.lock', 'packages: {}\n');
      w('orphan/pubspec.lock', 'packages: {}\n');
      w('untracked/pubspec.yaml', 'name: untracked\n');
      w('untracked/pubspec.lock', 'packages: {}\n');
      Process.runSync('git', ['init', '-q', repo]);
      git(repo, ['add', '-f', '--', '.', ':!untracked/pubspec.lock']);
      final code = trackedLockPackagesOf(repo, rootRelative: 'code/fk');
      expect(
        [for (final a in code) (a.path, a.name, a.tool)],
        [('example', 'plugin_example', 'flutter')],
      );
      final fork = trackedLockPackagesOf(
        repo,
        rootRelative: 'tom_ai/xternal/fk',
        fork: true,
      );
      expect(
        [for (final a in fork) a.path],
        ['', 'example', 'lib_only'],
        reason: 'not the test fixture, the orphan lock or the untracked one',
      );
    });
  });

  group('the day cache of pub.dev', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('aibb_pubdev_'));
    tearDown(() => tmp.deleteSync(recursive: true));

    test(
      'AIBBAS-LCK-10: an answer read today is not read again; one from '
      'another day, unreachable, makes pub.dev unavailable [2026-12-23]',
      () async {
        final day = DateTime(2026, 12, 23, 10);
        // An address nothing listens on: any read fails at once.
        const host = 'http://127.0.0.1:9';
        File(p.join(tmp.path, 'tom_x.json')).writeAsStringSync(
          jsonEncode({
            'day': '2026-12-23',
            'package': pkg('tom_x', {'1.0.0': {}, '1.1.0': {}}).toJson(),
          }),
        );
        File(p.join(tmp.path, 'tom_y.json')).writeAsStringSync(
          jsonEncode({
            'day': '2026-12-22',
            'package': pkg('tom_y', {'1.0.0': {}}).toJson(),
          }),
        );
        final index = HttpPubDevIndex(
          cacheFolder: tmp.path,
          host: host,
          clock: () => day,
          timeout: const Duration(seconds: 2),
        );
        final x = await index.package('tom_x');
        expect([for (final v in x!.versions) v.version], ['1.0.0', '1.1.0']);
        await expectLater(
          index.package('tom_y'),
          throwsA(isA<PubDevUnavailable>()),
        );
      },
    );

    test('AIBBAS-LCK-18: an answer serves for an hour; an older one, or one '
        'missing the version a lock resolves, is read again once '
        '[2026-12-29]', () async {
      final now = DateTime(2026, 12, 29, 12);
      final requests = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        final name = request.uri.pathSegments.last;
        requests.add(name);
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'versions': [
                for (final v in ['1.0.0', '1.1.0', '1.2.0'])
                  {'version': v, 'pubspec': <String, Object?>{}},
              ],
            }),
          );
        request.response.close();
      });
      final host = 'http://127.0.0.1:${server.port}';
      void cached(String name, DateTime at) =>
          File(p.join(tmp.path, '$name.json')).writeAsStringSync(
            jsonEncode({
              'day': '2026-12-29',
              'at': at.toIso8601String(),
              'package': pkg(name, {'1.0.0': {}, '1.1.0': {}}).toJson(),
            }),
          );
      cached('tom_recent', now.subtract(const Duration(minutes: 30)));
      cached('tom_old', now.subtract(const Duration(hours: 2)));
      cached('tom_released', now.subtract(const Duration(minutes: 10)));
      final index = HttpPubDevIndex(
        cacheFolder: tmp.path,
        host: host,
        clock: () => now,
        timeout: const Duration(seconds: 2),
      );
      List<String> versionsOf(PubPackage? pkg) => [
        for (final v in pkg!.versions) v.version,
      ];

      // Read half an hour ago: served from the cache.
      expect(versionsOf(await index.package('tom_recent')), ['1.0.0', '1.1.0']);
      // Read two hours ago: read again and kept with its new time.
      expect(versionsOf(await index.package('tom_old')), [
        '1.0.0',
        '1.1.0',
        '1.2.0',
      ]);
      final kept =
          jsonDecode(File(p.join(tmp.path, 'tom_old.json')).readAsStringSync())
              as Map<String, Object?>;
      expect(kept['at'], now.toIso8601String());
      // A lock resolving 1.2.0, which the recent answer lacks: read again
      // once; a known version reads nothing.
      expect(
        versionsOf(await publishedListing(index, 'tom_released', '1.1.0')),
        ['1.0.0', '1.1.0'],
      );
      expect(
        versionsOf(await publishedListing(index, 'tom_released', '1.2.0')),
        ['1.0.0', '1.1.0', '1.2.0'],
      );
      await publishedListing(index, 'tom_released', '9.9.9');
      expect(requests, ['tom_old', 'tom_released']);
      // Any other index answers as it is.
      final fixed = MapPubDevIndex([
        pkg('tom_m', {'1.0.0': {}}),
      ]);
      expect(versionsOf(await publishedListing(fixed, 'tom_m', '2.0.0')), [
        '1.0.0',
      ]);
    });

    test('AIBBAS-LCK-21: a version in the pub cache that a recent answer '
        'lacks (a release fetched since) has the package read again once; '
        'the lock then counts as stale [2026-12-29]', () async {
      final now = DateTime(2026, 12, 29, 12);
      final requests = <String>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        requests.add(request.uri.pathSegments.last);
        request.response
          ..headers.contentType = ContentType.json
          ..write(
            jsonEncode({
              'versions': [
                for (final v in ['1.0.0', '1.1.0', '1.2.0'])
                  {'version': v, 'pubspec': <String, Object?>{}},
              ],
            }),
          );
        request.response.close();
      });
      final answers = Directory(p.join(tmp.path, 'answers'))..createSync();
      final pubCache = p.join(tmp.path, 'pub_cache');
      for (final dir in [
        'tom_pc_new-1.2.0',
        'tom_pc_new_other-9.0.0',
        'tom_pc_known-1.1.0',
      ]) {
        Directory(
          p.join(pubCache, 'hosted', 'pub.dev', dir),
        ).createSync(recursive: true);
      }
      // Read ten minutes ago, before 1.2.0 was released: still recent.
      for (final name in ['tom_pc_new', 'tom_pc_known']) {
        File(p.join(answers.path, '$name.json')).writeAsStringSync(
          jsonEncode({
            'day': '2026-12-29',
            'at': now.subtract(const Duration(minutes: 10)).toIso8601String(),
            'package': pkg(name, {'1.0.0': {}, '1.1.0': {}}).toJson(),
          }),
        );
      }
      final index = HttpPubDevIndex(
        cacheFolder: answers.path,
        pubCacheFolder: pubCache,
        host: 'http://127.0.0.1:${server.port}',
        clock: () => now,
        timeout: const Duration(seconds: 2),
      );
      expect(index.pubCacheVersions('tom_pc_new'), {'1.2.0'});
      // The lock resolves 1.1.0, which the answer knows; the pub cache's
      // 1.2.0 it does not: read again, and the resolution is stale.
      final r = await assessLock(
        lockText: lock({'tom_pc_new': ('hosted', '1.1.0')}),
        index: index,
      );
      expect(stale(r), [('tom_pc_new', '1.1.0', '1.2.0')]);
      // A pub cache holding only known versions reads nothing.
      final known = await assessLock(
        lockText: lock({'tom_pc_known': ('hosted', '1.1.0')}),
        index: index,
      );
      expect(known, isEmpty);
      expect(requests, ['tom_pc_new']);
      // Without a pub cache nothing is read from it.
      expect(
        HttpPubDevIndex(
          cacheFolder: answers.path,
          pubCacheFolder: p.join(tmp.path, 'none'),
        ).pubCacheVersions('tom_pc_new'),
        isEmpty,
      );
    });

    test('AIBBAS-LCK-11: pub.dev\'s API answer is read as versions with '
        'their hosted constraints [2026-12-23]', () {
      final pkg = PubPackage.fromApi('tom_x', {
        'versions': [
          {
            'version': '2.0.0',
            'pubspec': {
              'dependencies': {
                'analyzer': '^14.1.0',
                'flutter': {'sdk': 'flutter'},
                'tom_y': {'hosted': 'https://pub.dev', 'version': '^1.1.0'},
              },
            },
            'retracted': true,
          },
          {'version': '1.0.0', 'pubspec': <String, Object?>{}},
        ],
      });
      expect([for (final v in pkg.versions) v.version], ['1.0.0', '2.0.0']);
      expect(pkg.version('2.0.0')!.dependencies, {
        'analyzer': '^14.1.0',
        'tom_y': '^1.1.0',
      });
      expect(pkg.version('2.0.0')!.retracted, isTrue);
    });
  });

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
