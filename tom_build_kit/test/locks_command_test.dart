/// `:locks` through buildkit's runner, on a Tom root of independent clones
/// (test_app_locks.sh's fixture and cases, test_upgrade_consumer_locks.py's
/// cases, and the stale-lock upgrade of tom_d4rt_ast's
/// upgrade_stale_locks.dart). Every pub and testkit call goes to a stub
/// runner; pub.dev is a recorded index.
///
/// The skill's own cases (the `…_wsnew` guard, the missing fleet setup) stay
/// with the skill: buildkit needs neither. The consumers' LOCK lines and the
/// pub cache entry dropped after a release are test_consumer_locks.py's and
/// move_consumers.sh's cases (the publishing scripts), ported.
///
/// Test IDs: BK-LCK-1..23.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit/src/v2/executors/locks_executor.dart';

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

PubPackage pkg(String name, List<String> versions) =>
    PubPackage(name, [for (final v in versions) PubVersion(v)]);

class _Offline implements PubDevIndex {
  @override
  Future<PubPackage?> package(String name) =>
      throw const PubDevUnavailable('offline');
}

const _flutter = 'dependencies:\n  flutter:\n    sdk: flutter\n';

void main() {
  late Directory tmp;
  late String root;
  late String previous;

  String abs(String rel) => p.joinAll([root, ...rel.split('/')]);
  void write(String rel, String text) => File(abs(rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  String read(String rel) => File(abs(rel)).readAsStringSync();
  void git(String rel, List<String> args) {
    final r = Process.runSync('git', [
      '-C',
      abs(rel),
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@example.org',
      ...args,
    ]);
    if (r.exitCode != 0) throw StateError('git ${args.join(' ')}: ${r.stderr}');
  }

  /// test_app_locks.sh's tree: code/sub (kind code) holding a CLI, a
  /// Flutter app, a library and the excluded kinds; a fork and a binaries
  /// repository each holding an application; code/missing not cloned; the
  /// root's own application.
  void buildTree() {
    write('.tom/tom_root.yaml', 'version: 1\n');
    write('buildkit_master.yaml', '');
    write('repos.yaml', '''
version: 2
root: {url: "git@example.org:o/root.git", branch: main}
repos:
  - {path: code/sub, url: "git@example.org:o/sub.git", kind: code, branch: main}
  - {path: tom_ai/xternal/fk, url: "git@example.org:o/fk.git", kind: fork, branch: main}
  - {path: bin/tb, url: "git@example.org:o/tb.git", kind: binaries, branch: main}
  - {path: code/missing, url: "git@example.org:o/missing.git", kind: code, branch: main}
''');
    write('.gitignore', 'pubspec.lock\n/code/\n/tom_ai/\n/bin/\n');
    write('rootapp/pubspec.yaml', 'name: rootapp\n');
    write('rootapp/bin/r.dart', 'void main() {}\n');
    write('code/sub/.gitignore', 'pubspec.lock\n');
    write('code/sub/tool/pubspec.yaml', 'name: tool\n');
    write('code/sub/tool/bin/tool.dart', 'void main() {}\n');
    write('code/sub/app/pubspec.yaml', 'name: app\n$_flutter');
    write('code/sub/app/lib/main.dart', 'void main() {}\n');
    write('code/sub/lib_only/pubspec.yaml', 'name: lib_only\n');
    write('code/sub/lib_only/lib/l.dart', '');
    write('code/sub/zom_fix/pubspec.yaml', 'name: zom_fix\n');
    write('code/sub/zom_fix/bin/x.dart', '');
    write('code/sub/lib_only/example/pubspec.yaml', 'name: example\n');
    write('code/sub/lib_only/example/bin/e.dart', '');
    write('code/sub/tool/test/fixture_pkg/pubspec.yaml', 'name: fixture_pkg\n');
    write('code/sub/tool/test/fixture_pkg/bin/f.dart', '');
    write('code/sub/tpl_template/pubspec.yaml', 'name: tpl\n');
    write('code/sub/tpl_template/bin/t.dart', '');
    write('code/sub/tom_build_base/pubspec.yaml', 'name: tom_build_base\n');
    write('code/sub/tom_build_base/bin/tom_attention.dart', '');
    write('tom_ai/xternal/fk/pkg/pubspec.yaml', 'name: fk\n');
    write('tom_ai/xternal/fk/pkg/bin/f.dart', '');
    write('bin/tb/pkg/pubspec.yaml', 'name: tb\n');
    write('bin/tb/pkg/bin/b.dart', '');
    // The locks are machine-local: `pub get` wrote them.
    for (final rel in [
      'rootapp',
      'code/sub/tool',
      'code/sub/app',
      'code/sub/lib_only',
      'code/sub/zom_fix',
    ]) {
      write('$rel/pubspec.lock', lock({'path': ('hosted', '1.9.0')}));
    }
    for (final rel in ['', 'code/sub', 'tom_ai/xternal/fk', 'bin/tb']) {
      Process.runSync('git', ['init', '-q', abs(rel)]);
      git(rel, ['add', '-A']);
      git(rel, ['commit', '-q', '-m', 'init']);
    }
  }

  setUp(() {
    previous = Directory.current.path;
    tmp = Directory.systemTemp.createTempSync('bk_lck_');
    root = p.join(tmp.resolveSymbolicLinksSync(), 'root');
    buildTree();
    Directory.current = root;
  });
  tearDown(() {
    Directory.current = previous;
    tmp.deleteSync(recursive: true);
  });

  /// The commands the stub saw, as `<package> <command>`.
  late List<String> calls;

  /// The pub cache the runs see: inside the fixture, never the machine's.
  String pubCache() => p.join(tmp.path, 'pub_cache');

  Future<(int, String)> locks(
    List<String> args, {
    LocksProcessRunner? runner,
    PubDevIndex? index,
  }) async {
    final out = StringBuffer();
    calls = [];
    exitCode = 0;
    await createBuildkitRunner(
      output: StringBuffer(),
      executors: {
        ...createBuildkitExecutors(),
        locksCommandName: LocksExecutor(
          out: out,
          index: index ?? MapPubDevIndex(const []),
          environment: {'PUB_CACHE': pubCache()},
          runner: (command, cwd) async {
            calls.add('${p.relative(cwd, from: root)} ${command.join(' ')}');
            return runner == null ? (0, 'ok') : runner(command, cwd);
          },
        ),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion([':locks', ...args]);
    final code = exitCode;
    exitCode = 0;
    return (code, out.toString());
  }

  List<String> fails(String text) => [
    for (final l in text.split('\n'))
      if (l.startsWith('FAIL  ')) l.substring(6).split(':').first,
  ];

  test('BK-LCK-1: --check names the applications whose lock is ignored (a '
      'CLI, a Flutter app, the root\'s own) and nothing else; the library '
      'with an executable is named with its reason [2026-12-23]', () async {
    final (code, text) = await locks(['--check']);
    expect(code, 1, reason: text);
    expect(fails(text), ['rootapp', 'code/sub/tool', 'code/sub/app']..sort());
    expect(
      text,
      contains(
        'skipped tom_build_base: library with an executable (the library '
        'most Tom tools depend on',
      ),
    );
    expect(text, isNot(contains('xternal')));
    expect(text, isNot(contains('bin/tb')));
  });

  test('BK-LCK-2: --apply re-includes exactly those three locks, touches no '
      'other package; a second --apply changes nothing; --check passes once '
      'the locks are added [2026-12-23]', () async {
    var (code, text) = await locks(['--apply']);
    expect(code, 0, reason: text);
    expect(
      [
        for (final l in text.split('\n'))
          if (l.startsWith('re-included')) l.split(': ').last,
      ]..sort(),
      ['code/sub/app', 'code/sub/tool', 'rootapp'],
    );
    expect(read('code/sub/tool/.gitignore'), contains('!/pubspec.lock'));
    expect(read('code/sub/tool/.gitignore'), contains(lockReincludeMarker));
    for (final rel in [
      'code/sub/lib_only',
      'code/sub/zom_fix',
      'code/sub/tom_build_base',
    ]) {
      expect(File(abs('$rel/.gitignore')).existsSync(), isFalse, reason: rel);
    }
    (code, text) = await locks(['--apply']);
    expect(text, contains('0 re-included'));
    git('', ['add', 'rootapp/pubspec.lock', 'rootapp/.gitignore']);
    git('code/sub', [
      'add',
      'tool/pubspec.lock',
      'tool/.gitignore',
      'app/pubspec.lock',
      'app/.gitignore',
    ]);
    (code, text) = await locks([]);
    expect(code, 0, reason: text);
    expect(text, contains('3 application package(s), 3 lock(s) judged'));
  });

  void trackLocks() {
    for (final rel in ['code/sub/tool', 'code/sub/app']) {
      write('$rel/.gitignore', '!/pubspec.lock\n');
    }
    write('rootapp/.gitignore', '!/pubspec.lock\n');
    git('', ['add', 'rootapp']);
    git('', ['commit', '-q', '-m', 'locks']);
    git('code/sub', ['add', 'tool', 'app']);
    git('code/sub', ['commit', '-q', '-m', 'locks']);
  }

  test('BK-LCK-3: --enforce runs `pub get --enforce-lockfile` with the '
      'package\'s tool and names the lock that does not match; --refresh '
      'runs `pub get` only there and names it [2026-12-23]', () async {
    trackLocks();
    var refreshed = false;
    Future<(int, String)> stub(List<String> command, String cwd) async {
      final tool = p.basename(cwd) == 'tool';
      if (command.contains('--enforce-lockfile')) {
        return tool && !refreshed ? (1, 'lock does not match') : (0, 'ok');
      }
      refreshed = true;
      return (0, 'ok');
    }

    var (code, text) = await locks(['--enforce'], runner: stub);
    expect(code, 1);
    expect(fails(text), ['code/sub/tool']);
    expect(calls, contains('code/sub/app flutter pub get --enforce-lockfile'));
    expect(calls, contains('code/sub/tool dart pub get --enforce-lockfile'));
    (code, text) = await locks(['--refresh'], runner: stub);
    expect(code, 0, reason: text);
    expect(text, contains('refreshed pubspec.lock: code/sub/tool'));
    expect(calls.where((c) => c.endsWith(' pub get')), [
      'code/sub/tool dart pub get',
    ]);
  });

  test(
    'BK-LCK-4: --upgrade-for upgrades the package and each application '
    'that depends on it (its pubspec or its lock names it), lists exactly '
    'the tracked locks it changed; --dry-run runs nothing [2026-12-23]',
    () async {
      write('code/sub/mylib/pubspec.yaml', 'name: mylib\n');
      write('code/sub/mylib/lib/m.dart', '');
      write('code/sub/mylib/pubspec.lock', lock({}));
      write(
        'code/sub/app1/pubspec.yaml',
        'name: app1\ndependencies:\n  mylib: any\n',
      );
      write('code/sub/app1/bin/a.dart', '');
      write('code/sub/app2/pubspec.yaml', 'name: app2\n');
      write('code/sub/app2/bin/a.dart', '');
      write('code/sub/app3/pubspec.yaml', 'name: app3\n');
      write('code/sub/app3/bin/a.dart', '');
      write('code/sub/app2/pubspec.lock', lock({'mylib': ('hosted', '1.0.0')}));
      for (final a in ['app1', 'app3']) {
        write('code/sub/$a/pubspec.lock', lock({}));
      }
      for (final a in ['app1', 'app2', 'app3']) {
        write('code/sub/$a/.gitignore', '!/pubspec.lock\n');
      }
      // app3's upgrade changes nothing (as a package already current).
      write('code/sub/app3/.current', '');
      git('code/sub', ['add', 'mylib', 'app1', 'app2', 'app3']);
      git('code/sub', ['commit', '-q', '-m', 'apps']);
      Future<(int, String)> stub(List<String> command, String cwd) async {
        if (!File(p.join(cwd, '.current')).existsSync()) {
          File(p.join(cwd, 'pubspec.lock')).writeAsStringSync(
            '${File(p.join(cwd, 'pubspec.lock')).readAsStringSync()}# upgraded\n',
          );
        }
        return (0, 'ok');
      }

      var (code, text) = await locks([
        '--upgrade-for',
        'code/sub/mylib',
        '--dry-run',
      ], runner: stub);
      expect(code, 0, reason: text);
      expect(calls, isEmpty);
      expect(text, contains('would upgrade  code/sub/mylib'));
      expect(text, contains('would upgrade  code/sub/app1'));
      expect(text, contains('would upgrade  code/sub/app2'));
      expect(text, isNot(contains('app3')));
      (code, text) = await locks([
        '--upgrade-for',
        'code/sub/mylib',
      ], runner: stub);
      expect(code, 0, reason: text);
      expect(calls.toSet(), {
        'code/sub/mylib dart pub upgrade',
        'code/sub/app1 dart pub upgrade',
        'code/sub/app2 dart pub upgrade',
      });
      expect(calls.every((c) => !c.contains('major-versions')), isTrue);
      expect(
        [
          for (final l in text.split('\n'))
            if (l.startsWith('LOCK ')) l,
        ]..sort(),
        [
          'LOCK code/sub\tapp1/pubspec.lock',
          'LOCK code/sub\tapp2/pubspec.lock',
        ],
      );
      expect(
        text,
        contains('3 package(s) upgraded (2 dependent application(s))'),
      );
    },
  );

  group('--consumers-of (upgrade_consumer_locks.py, ported)', () {
    void consumer(String rel, String version, {bool flutter = false}) {
      write(
        'consumers/$rel/pubspec.yaml',
        'name: ${p.basename(rel)}\n${flutter ? _flutter : ''}',
      );
      write(
        'consumers/$rel/pubspec.lock',
        lock({'tom_x': ('hosted', version)}),
      );
    }

    test(
      'BK-LCK-5: only hosted resolutions below the target are consumers; '
      'path, git, other packages, orphans and ztmp are not [2026-12-23]',
      () async {
        consumer('a/old', '1.0.1');
        consumer('a/level', '1.2.0');
        write('consumers/b/path/pubspec.yaml', 'name: path\n');
        write(
          'consumers/b/path/pubspec.lock',
          lock({'tom_x': ('path', '1.0.0')}),
        );
        write(
          'consumers/c/none/pubspec.lock',
          lock({'tom_x': ('hosted', '1.0.0')}),
        );
        write('consumers/ztmp/s/pubspec.yaml', 'name: s\n');
        write(
          'consumers/ztmp/s/pubspec.lock',
          lock({'tom_x': ('hosted', '1.0.0')}),
        );
        final (code, text) = await locks([
          '--consumers-of',
          'tom_x',
          '--target-version',
          '1.2.0',
          '--path',
          'consumers',
          '--dry-run',
        ]);
        expect(code, 0, reason: text);
        expect(text, contains('tom_x: target 1.2.0 (--target-version)'));
        expect(text, contains('1 lock(s) already at the target, 1 behind'));
        expect(text, contains('would upgrade consumers/a/old: 1.0.1'));
      },
    );

    test('BK-LCK-6: upgraded, held (tried once more), failed; the tool by '
        'the pubspec; `--unlock-transitive` with the package; pub.dev\'s '
        'latest is the default target [2026-12-23]', () async {
      consumer('dartpkg', '1.0.1');
      consumer('flutterpkg', '1.0.1', flutter: true);
      consumer('heldpkg', '1.0.1');
      consumer('lagging', '1.0.1');
      consumer('failpkg', '1.0.1');
      final attempts = {
        'dartpkg': ['1.2.0'],
        'flutterpkg': ['1.2.0'],
        'heldpkg': ['1.1.0', '1.1.0'],
        'lagging': ['1.0.1', '1.2.0'],
      };
      final (code, text) = await locks(
        ['--consumers-of', 'tom_x', '--path', 'consumers'],
        index: MapPubDevIndex([
          pkg('tom_x', ['1.0.1', '1.2.0', '1.3.0-dev.1']),
        ]),
        runner: (command, cwd) async {
          final name = p.basename(cwd);
          if (name == 'failpkg') return (1, 'Resolving...\nfailed: no network');
          File(p.join(cwd, 'pubspec.lock')).writeAsStringSync(
            lock({'tom_x': ('hosted', attempts[name]!.removeAt(0))}),
          );
          return (0, 'ok');
        },
      );
      expect(code, 1, reason: text);
      expect(text, contains('tom_x: target 1.2.0 (pub.dev)'));
      expect(text, contains('upgraded consumers/dartpkg: 1.0.1 -> 1.2.0'));
      expect(text, contains('upgraded consumers/lagging: 1.0.1 -> 1.2.0'));
      expect(
        text,
        contains(
          'held     consumers/heldpkg: 1.0.1 -> 1.1.0  (a constraint in its '
          'graph keeps it below the target)',
        ),
      );
      expect(text, contains('failed   consumers/failpkg'));
      expect(text, contains('(failed: no network)'));
      expect(
        calls.where((c) => c.startsWith('consumers/heldpkg ')),
        hasLength(2),
      );
      expect(
        calls,
        contains(
          'consumers/flutterpkg flutter pub upgrade --unlock-transitive tom_x',
        ),
      );
      expect(
        calls,
        contains(
          'consumers/dartpkg dart pub upgrade --unlock-transitive tom_x',
        ),
      );
      expect(text, contains('summary: 1 failed, 1 held, 3 upgraded'));
    });

    test('BK-LCK-7: --test runs testkit in each upgraded package, :baseline '
        'when it has none; the suite verdicts [2026-12-23]', () async {
      consumer('fresh', '1.0.1');
      consumer('based', '1.0.1');
      consumer('notests', '1.0.1');
      Directory(abs('consumers/fresh/test')).createSync();
      Directory(abs('consumers/based/test')).createSync();
      final (code, text) = await locks(
        [
          '--consumers-of',
          'tom_x',
          '--target-version',
          '1.2.0',
          '--path',
          'consumers',
          '--test',
        ],
        runner: (command, cwd) async {
          final name = p.basename(cwd);
          if (command.first != 'testkit') {
            File(
              p.join(cwd, 'pubspec.lock'),
            ).writeAsStringSync(lock({'tom_x': ('hosted', '1.2.0')}));
            return (0, 'ok');
          }
          return switch ((name, command[1])) {
            ('fresh', ':test') => (
              1,
              '[.] No tracking file found. Run :baseline first',
            ),
            ('fresh', ':baseline') => (0, '  Tests: 4 (4 passed, 0 failed)'),
            ('based', ':test') => (1, 'Tests: 3 (2 passed, 1 failed)'),
            _ => (0, 'ok'),
          };
        },
      );
      expect(code, 1);
      expect(text, contains('consumers/fresh: 1.0.1 -> 1.2.0  tests: passed'));
      expect(
        text,
        contains('consumers/based: 1.0.1 -> 1.2.0  tests: failed (1)'),
      );
      expect(text, contains('consumers/notests: 1.0.1 -> 1.2.0  tests: none'));
      expect(calls, contains('consumers/fresh testkit :baseline'));
      expect(calls, isNot(contains('consumers/based testkit :baseline')));
      expect(
        suiteVerdict(
          0,
          '  Tests: 719 (705 passed, 1 failed, 13 skipped)\n  -> :test ok',
        ),
        'failed (1)',
      );
      expect(suiteVerdict(0, '  Tests: 9 (9 passed, 0 failed)'), 'passed');
      expect(
        suiteVerdict(1, '  Tests: 9 (9 passed, 0 failed)'),
        'failed (exit 1)',
      );
      expect(suiteVerdict(0, 'Done. No errors.'), 'unknown');
    });

    test('BK-LCK-8: no version on pub.dev and no --target-version, or pub.dev '
        'unreachable: not measured, exit 2 [2026-12-23]', () async {
      var (code, text) = await locks(['--consumers-of', 'tom_never']);
      expect(code, 2);
      expect(text, contains('NOT MEASURED: no version of tom_never'));
      (code, text) = await locks([
        '--consumers-of',
        'tom_x',
      ], index: _Offline());
      expect(code, 2);
    });
  });

  group('the consumers\' LOCK lines and the pub cache (the publishing '
      'scripts, ported)', () {
    /// A consumer of tom_x at 1.0.1 at [rel]; its lock tracked when
    /// [tracked] (a re-include in its `.gitignore`).
    void consumer(String rel, {bool tracked = false}) {
      write('$rel/pubspec.yaml', 'name: ${p.basename(rel)}\n');
      write('$rel/pubspec.lock', lock({'tom_x': ('hosted', '1.0.1')}));
      if (tracked) write('$rel/.gitignore', '!/pubspec.lock\n');
    }

    /// test_consumer_locks.py's tree: the root tracks an application's
    /// lock; `code/sub` (a repository of the manifest) tracks one and
    /// ignores a library's; `consumers/nested`, a clone the manifest does
    /// not list, ignores its libraries' locks and tracks its tool's.
    void consumers() {
      consumer('consumers/rootapp', tracked: true);
      git('', ['add', 'consumers/rootapp']);
      git('', ['commit', '-q', '-m', 'rootapp']);
      consumer('code/sub/cons', tracked: true);
      consumer('code/sub/conslib');
      git('code/sub', ['add', 'cons', 'conslib']);
      git('code/sub', ['commit', '-q', '-m', 'consumers']);
      consumer('consumers/nested/pkg');
      consumer('consumers/nested/tool', tracked: true);
      consumer('consumers/nested/held', tracked: true);
      consumer('consumers/nested/broken', tracked: true);
      write('consumers/nested/.gitignore', 'pubspec.lock\n');
      Process.runSync('git', ['init', '-q', abs('consumers/nested')]);
      git('consumers/nested', ['add', '-A']);
      git('consumers/nested', ['commit', '-q', '-m', 'nested']);
    }

    /// Moves each consumer onto 1.2.0, `held` stays at 1.1.0, `broken`
    /// fails.
    Future<(int, String)> upgrade(List<String> command, String cwd) async {
      final name = p.basename(cwd);
      if (name == 'broken') return (1, 'failed: no network');
      File(p.join(cwd, 'pubspec.lock')).writeAsStringSync(
        lock({'tom_x': ('hosted', name == 'held' ? '1.1.0' : '1.2.0')}),
      );
      return (0, 'ok');
    }

    List<String> lockLines(String text) => [
      for (final l in text.split('\n'))
        if (l.startsWith('LOCK ')) l,
    ];

    File versions(String name) => File(
      p.join(pubCache(), 'hosted', 'pub.dev', '.cache', '$name-versions.json'),
    )..parent.createSync(recursive: true);

    test('BK-LCK-14: LOCK lines name exactly the upgraded consumers whose lock '
        'git tracks, by repository: the root as `.`, a manifest repository '
        'and a clone it does not list by their path below the Tom root, the '
        'lock below its repository [2026-12-29]', () async {
      consumers();
      final (code, text) = await locks([
        '--consumers-of',
        'tom_x',
        '--target-version',
        '1.2.0',
      ], runner: upgrade);
      expect(text, contains('upgraded consumers/nested/pkg: 1.0.1 -> 1.2.0'));
      expect(text, contains('upgraded code/sub/conslib: 1.0.1 -> 1.2.0'));
      expect(lockLines(text)..sort(), [
        'LOCK .\tconsumers/rootapp/pubspec.lock',
        'LOCK code/sub\tcons/pubspec.lock',
        'LOCK consumers/nested\ttool/pubspec.lock',
      ]);
      // The LOCK lines come before the summary, as the scripts read them.
      expect(
        text.indexOf('LOCK '),
        lessThan(text.indexOf('summary: ')),
        reason: text,
      );
      expect(code, 1, reason: text);
    });

    test('BK-LCK-15: a held or failed consumer gets no LOCK line though git '
        'tracks its lock, and fails the run; an ignored lock gets none '
        'though upgraded [2026-12-29]', () async {
      consumers();
      final (code, text) = await locks([
        '--consumers-of',
        'tom_x',
        '--target-version',
        '1.2.0',
      ], runner: upgrade);
      expect(code, 1);
      expect(text, contains('held     consumers/nested/held: 1.0.1 -> 1.1.0'));
      expect(text, contains('failed   consumers/nested/broken'));
      for (final l in lockLines(text)) {
        expect(l, isNot(contains('held')));
        expect(l, isNot(contains('broken')));
        expect(l, isNot(contains('pkg/')));
        expect(l, isNot(contains('conslib')));
      }
    });

    test('BK-LCK-16: nothing upgraded prints no LOCK line; every consumer '
        'upgraded exits 0 [2026-12-29]', () async {
      var (code, text) = await locks([
        '--consumers-of',
        'tom_x',
        '--target-version',
        '1.2.0',
      ], runner: upgrade);
      expect(code, 0, reason: text);
      expect(text, contains('summary: nothing to do'));
      expect(lockLines(text), isEmpty);
      consumer('consumers/one', tracked: true);
      git('', ['add', 'consumers/one']);
      git('', ['commit', '-q', '-m', 'one']);
      (code, text) = await locks([
        '--consumers-of',
        'tom_x',
        '--target-version',
        '1.2.0',
      ], runner: upgrade);
      expect(code, 0, reason: text);
      expect(lockLines(text), ['LOCK .\tconsumers/one/pubspec.lock']);
    });

    test(
      'BK-LCK-17: the pub cache\'s version listing of the released package '
      'is dropped before the upgrade, that one entry only; --dry-run '
      'keeps it; the cache is PUB_CACHE, else ~/.pub-cache [2026-12-29]',
      () async {
        consumer('consumers/one');
        final mine = versions('tom_x')..writeAsStringSync('{}');
        final other = versions('tom_y')..writeAsStringSync('{}');
        var (code, text) = await locks([
          '--consumers-of',
          'tom_x',
          '--target-version',
          '1.2.0',
          '--dry-run',
        ], runner: upgrade);
        expect(code, 0, reason: text);
        expect(mine.existsSync(), isTrue);
        var listingThere = true;
        (code, text) = await locks(
          ['--consumers-of', 'tom_x', '--target-version', '1.2.0'],
          runner: (command, cwd) async {
            listingThere = mine.existsSync();
            return upgrade(command, cwd);
          },
        );
        expect(code, 0, reason: text);
        expect(listingThere, isFalse, reason: 'dropped before the upgrade');
        expect(mine.existsSync(), isFalse);
        expect(other.existsSync(), isTrue);
        expect(
          text,
          contains("dropped the pub cache's version listing of tom_x"),
        );
        expect(
          pubCacheVersionsFile('tom_x', environment: {'PUB_CACHE': '/c'}),
          p.join('/c', 'hosted', 'pub.dev', '.cache', 'tom_x-versions.json'),
        );
        if (!Platform.isWindows) {
          expect(
            pubCacheVersionsFile('tom_x', environment: {'HOME': '/h'}),
            '/h/.pub-cache/hosted/pub.dev/.cache/tom_x-versions.json',
          );
        }
      },
    );

    test('BK-LCK-18: moveConsumers runs the move in process from the Tom '
        'root (as :publish does): the listing dropped, the LOCK lines, the '
        'exit; findTomRoot finds the folder holding .tom/tom_root.yaml '
        '[2026-12-29]', () async {
      consumers();
      final mine = versions('tom_x')..writeAsStringSync('{}');
      final out = StringBuffer();
      final ran = <String>[];
      final code = await moveConsumers(
        tomRoot: findTomRoot(abs('code/sub/cons'))!,
        name: 'tom_x',
        version: '1.2.0',
        sink: out,
        environment: {'PUB_CACHE': pubCache()},
        runner: (command, cwd) {
          ran.add('${p.relative(cwd, from: root)} ${command.join(' ')}');
          return upgrade(command, cwd);
        },
      );
      expect(code, 1, reason: '$out');
      expect(mine.existsSync(), isFalse);
      expect('$out', contains('tom_x: target 1.2.0 (--target-version)'));
      expect(
        ran,
        contains('code/sub/cons dart pub upgrade --unlock-transitive tom_x'),
      );
      expect(lockLines('$out')..sort(), [
        'LOCK .\tconsumers/rootapp/pubspec.lock',
        'LOCK code/sub\tcons/pubspec.lock',
        'LOCK consumers/nested\ttool/pubspec.lock',
      ]);
      expect(findTomRoot(tmp.path), isNull);
    });
  });

  test('BK-LCK-9: --check judges the tracked application locks against '
      'pub.dev: STALE fails, HELD is listed; --all judges every lock below '
      'the walk; offline is NOT MEASURED, exit 2 [2026-12-23]', () async {
    trackLocks();
    write(
      'code/sub/tool/pubspec.lock',
      lock({
        'tom_y': ('hosted', '1.0.0'),
        'tom_x': ('hosted', '1.0.0'),
        'analyzer': ('hosted', '10.2.0'),
      }),
    );
    final index = MapPubDevIndex([
      pkg('tom_y', ['1.0.0', '1.1.0']),
      PubPackage('tom_x', const [
        PubVersion('1.0.0'),
        PubVersion('2.0.0', dependencies: {'analyzer': '^14.1.0'}),
      ]),
    ]);
    var (code, text) = await locks([], index: index);
    expect(code, 1, reason: text);
    expect(text, contains('STALE code/sub/tool: tom_y 1.0.0 -> 1.1.0'));
    expect(
      text,
      contains(
        'HELD  code/sub/tool: tom_x 1.0.0 -> 2.0.0 needs analyzer ^14.1.0 '
        '(this lock: 10.2.0)',
      ),
    );
    expect(text, contains('1 stale, 1 held'));
    // A library's lock is judged only with --all.
    write(
      'code/sub/lib_only/pubspec.lock',
      lock({'tom_y': ('hosted', '1.0.0')}),
    );
    (code, text) = await locks([
      '--all',
      '--path',
      'code/sub/lib_only',
    ], index: index);
    expect(text, contains('STALE code/sub/lib_only: tom_y 1.0.0 -> 1.1.0'));
    (code, text) = await locks([], index: _Offline());
    expect(code, 2, reason: text);
    expect(text, contains('NOT MEASURED'));
  });

  test('BK-LCK-23: a lock behind a release its package\'s own constraint '
      'excludes is HELD (needs its constraint raised) in --check and '
      '--upgrade, never stale, and nothing runs; a lock one patch behind a '
      'release inside the constraint is STALE [2027-01-02]', () async {
    trackLocks();
    write(
      'code/sub/tool/pubspec.yaml',
      'name: tool\ndependencies:\n  tom_z: ^0.64.0\n  tom_y: ^1.0.0\n',
    );
    write(
      'code/sub/tool/pubspec.lock',
      lock({'tom_z': ('hosted', '0.64.0'), 'tom_y': ('hosted', '1.0.0')}),
    );
    final index = MapPubDevIndex([
      pkg('tom_z', ['0.64.0', '0.65.3']),
      pkg('tom_y', ['1.0.0', '1.0.1']),
    ]);
    var (code, text) = await locks([], index: index);
    expect(code, 1, reason: text);
    expect(text, contains('STALE code/sub/tool: tom_y 1.0.0 -> 1.0.1'));
    expect(
      text,
      contains(
        'HELD  code/sub/tool: tom_z 0.64.0 -> 0.65.3 needs its constraint '
        "raised, held by the package's constraint tom_z ^0.64.0",
      ),
    );
    expect(text, contains('1 stale, 1 held'));
    // With tom_y current, only the hold is left: listed, no failure, and
    // --upgrade reports it HELD without running pub.
    write(
      'code/sub/tool/pubspec.lock',
      lock({'tom_z': ('hosted', '0.64.0'), 'tom_y': ('hosted', '1.0.1')}),
    );
    (code, text) = await locks([], index: index);
    expect(code, 0, reason: text);
    expect(text, contains('0 stale, 1 held'));
    (code, text) = await locks(
      ['--upgrade', '--path', 'code/sub'],
      index: index,
    );
    expect(calls, isEmpty);
    expect(text, contains('HELD  code/sub/tool: tom_z 0.64.0 -> 0.65.3'));
    expect(text, contains('locks: 0 moved, 1 held'));
  });

  test('BK-LCK-10: --upgrade moves each stale lock with pub upgrade '
      '--unlock-transitive of its stale tom_* packages, then the packages '
      'that reach a moved one by path with the moved names they lock; LOCK '
      'for a tracked lock that changed; --dry-run plans the first pass only '
      '[2026-12-28]', () async {
    trackLocks();
    write('code/sub/tool/pubspec.lock', lock({'tom_y': ('hosted', '1.0.0')}));
    write(
      'code/sub/tool/test/fixture_pkg/pubspec.yaml',
      'name: fixture_pkg\ndependencies:\n  tool:\n    path: ../..\n',
    );
    write(
      'code/sub/tool/test/fixture_pkg/pubspec.lock',
      lock({'tom_y': ('hosted', '1.1.0')}),
    );
    final index = MapPubDevIndex([
      pkg('tom_y', ['1.0.0', '1.1.0']),
    ]);
    Future<(int, String)> stub(List<String> command, String cwd) async {
      File(p.join(cwd, 'pubspec.lock'))
          .writeAsStringSync(lock({'tom_y': ('hosted', '1.1.0')}));
      return (0, 'ok');
    }

    var (code, text) = await locks(
      ['--upgrade', '--path', 'code/sub', '--dry-run'],
      index: index,
      runner: stub,
    );
    expect(calls, isEmpty);
    expect(
      text,
      contains(
        'would upgrade  code/sub/tool  (dart pub upgrade --unlock-transitive '
        'tom_y; tom_y 1.0.0 -> 1.1.0)',
      ),
    );
    expect(text, isNot(contains('fixture_pkg')));
    expect(text, contains('locks: 1 to move, 0 held (dry run)'));
    (code, text) = await locks(
      ['--upgrade', '--path', 'code/sub'],
      index: index,
      runner: stub,
    );
    expect(code, 0, reason: text);
    expect(calls, [
      'code/sub/tool dart pub upgrade --unlock-transitive tom_y',
      'code/sub/tool/test/fixture_pkg dart pub upgrade --unlock-transitive '
          'tom_y',
    ]);
    expect(text, contains('upgraded  code/sub/tool  (tom_y 1.0.0 -> 1.1.0)'));
    expect(text, contains('reaches code/sub/tool by path'));
    expect(text, contains('LOCK code/sub\ttool/pubspec.lock'));
    expect(text, isNot(contains('LOCK code/sub\ttool/test')));
    expect(text, contains('locks: 1 moved, 0 held'));
  });

  test('BK-LCK-13: --upgrade unlocks only the stale tom_* packages: a '
      'third-party or current tom_* resolution is not named, a held one is '
      'reported and not tried, a resolution pub leaves behind is held '
      '[2026-12-28]', () async {
    write(
      'code/sub/lib_only/pubspec.lock',
      lock({
        'analyzer': ('hosted', '10.0.0'),
        'http': ('hosted', '1.0.0'),
        'tom_y': ('hosted', '1.0.0'),
        'tom_z': ('hosted', '2.0.0'),
        'tom_h': ('hosted', '1.0.0'),
      }),
    );
    final index = MapPubDevIndex([
      pkg('tom_y', ['1.0.0', '1.1.0']),
      pkg('tom_z', ['2.0.0']),
      pkg('http', ['1.0.0', '1.5.0']),
      PubPackage('tom_h', [
        const PubVersion('1.0.0'),
        const PubVersion('1.1.0', dependencies: {'analyzer': '^14.0.0'}),
      ]),
    ]);
    var (code, text) = await locks([
      '--upgrade',
      '--path',
      'code/sub/lib_only',
    ], index: index);
    expect(calls, [
      'code/sub/lib_only dart pub upgrade --unlock-transitive tom_y',
    ]);
    expect(code, 0, reason: text);
    expect(
      text,
      contains('HELD  code/sub/lib_only: tom_h 1.0.0 -> 1.1.0 needs'),
    );
    expect(text, contains('tom_y 1.0.0 -> 1.1.0 did not move'));
    expect(text, contains('locks: 0 moved, 1 held'));
    (code, text) = await locks(
      ['--upgrade', '--path', 'code/sub/lib_only'],
      index: index,
      runner: (command, cwd) async => (1, 'Because x\nversion solving failed.'),
    );
    expect(code, 1, reason: text);
    expect(
      text,
      contains(
        'FAIL  code/sub/lib_only: `dart pub upgrade --unlock-transitive '
        'tom_y` failed: version solving failed.',
      ),
    );
  });

  test('BK-LCK-19: --upgrade --libraries-only moves only the ignored '
      '(library) locks; a stale tracked application lock is left as '
      'committed, counted, and gets no LOCK line; --libraries-only without '
      '--upgrade is refused [2026-12-30]', () async {
    trackLocks();
    write('code/sub/tool/pubspec.lock', lock({'tom_y': ('hosted', '1.0.0')}));
    write(
      'code/sub/lib_only/pubspec.lock',
      lock({'tom_y': ('hosted', '1.0.0')}),
    );
    final index = MapPubDevIndex([
      pkg('tom_y', ['1.0.0', '1.1.0']),
    ]);
    Future<(int, String)> stub(List<String> command, String cwd) async {
      File(p.join(cwd, 'pubspec.lock'))
          .writeAsStringSync(lock({'tom_y': ('hosted', '1.1.0')}));
      return (0, 'ok');
    }

    var (code, text) = await locks(
      ['--upgrade', '--libraries-only', '--path', 'code/sub'],
      index: index,
      runner: stub,
    );
    expect(code, 0, reason: text);
    expect(calls, [
      'code/sub/lib_only dart pub upgrade --unlock-transitive tom_y',
    ]);
    expect(
      text,
      contains('upgraded  code/sub/lib_only  (tom_y 1.0.0 -> 1.1.0)'),
    );
    expect(text, isNot(contains('LOCK ')));
    expect(text, contains('tracked lock(s) left as committed'));
    expect(text, contains('locks: 1 moved, 0 held'));
    expect(
      File(abs('code/sub/tool/pubspec.lock')).readAsStringSync(),
      contains('1.0.0'),
    );
    (code, text) = await locks(['--libraries-only']);
    expect(code, 2);
    expect(calls, isEmpty);
  });

  test('BK-LCK-20: --upgrade --libraries-only gives a library lock held '
      'by a resolution of its own lock (a locked `test` that keeps analyzer '
      'below what the tom_* release needs) a plain `pub upgrade` and reports '
      'what moved; one held by the package\'s own constraint stays HELD and '
      'is not run; --dry-run plans the plain upgrade; without '
      '--libraries-only nothing plain runs [2026-12-30]', () async {
    // lib_only: tom_h 1.1.0 needs analyzer ^14.0.0, the lock's test 1.0.0
    // keeps analyzer below 14 (a direct dev dependency the targeted repair
    // does not free).
    write(
      'code/sub/lib_only/pubspec.yaml',
      'name: lib_only\ndependencies:\n  tom_h: ^1.0.0\n'
          'dev_dependencies:\n  test: ^1.0.0\n',
    );
    write(
      'code/sub/lib_only/pubspec.lock',
      lock({
        'analyzer': ('hosted', '10.0.0'),
        'test': ('hosted', '1.0.0'),
        'tom_h': ('hosted', '1.0.0'),
      }),
    );
    // zom-free second library: tom_c 1.1.0 needs pointy ^4.0.0, the
    // package's own constraint pointy ^3.0.0 keeps it out.
    write(
      'code/sub/lib_two/pubspec.yaml',
      'name: lib_two\ndependencies:\n  tom_c: ^1.0.0\n  pointy: ^3.0.0\n',
    );
    write(
      'code/sub/lib_two/pubspec.lock',
      lock({'pointy': ('hosted', '3.9.1'), 'tom_c': ('hosted', '1.0.0')}),
    );
    final index = MapPubDevIndex([
      PubPackage('tom_h', [
        const PubVersion('1.0.0', dependencies: {'analyzer': '>=8.0.0'}),
        const PubVersion('1.1.0', dependencies: {'analyzer': '^14.0.0'}),
      ]),
      pkg('analyzer', ['10.0.0', '14.0.0']),
      PubPackage('test', [
        const PubVersion(
          '1.0.0',
          dependencies: {'analyzer': '>=8.0.0 <14.0.0'},
        ),
        const PubVersion(
          '1.1.0',
          dependencies: {'analyzer': '>=8.0.0 <15.0.0'},
        ),
      ]),
      PubPackage('tom_c', [
        const PubVersion('1.0.0'),
        const PubVersion('1.1.0', dependencies: {'pointy': '^4.0.0'}),
      ]),
      pkg('pointy', ['3.9.1', '4.0.0']),
    ]);
    Future<(int, String)> stub(List<String> command, String cwd) async {
      if (command.join(' ') == 'dart pub upgrade' &&
          p.basename(cwd) == 'lib_only') {
        File(p.join(cwd, 'pubspec.lock')).writeAsStringSync(
          lock({
            'analyzer': ('hosted', '14.0.0'),
            'test': ('hosted', '1.1.0'),
            'tom_h': ('hosted', '1.1.0'),
          }),
        );
      }
      return (0, 'ok');
    }

    // Without --libraries-only: both stay HELD, nothing runs.
    var (code, text) = await locks(
      ['--upgrade', '--path', 'code/sub'],
      index: index,
      runner: stub,
    );
    expect(calls, isEmpty, reason: text);
    expect(text, contains('HELD  code/sub/lib_only: tom_h 1.0.0 -> 1.1.0'));

    (code, text) = await locks(
      ['--upgrade', '--libraries-only', '--path', 'code/sub', '--dry-run'],
      index: index,
      runner: stub,
    );
    expect(calls, isEmpty);
    expect(
      text,
      contains(
        'would upgrade  code/sub/lib_only  (dart pub upgrade; held by its '
        'own lock (tom_h 1.0.0 -> 1.1.0 needs analyzer ^14.0.0 (this lock: '
        '10.0.0), held by test 1.0.0 needs analyzer >=8.0.0 <14.0.0): plain '
        'pub upgrade)',
      ),
    );
    expect(text, contains('HELD  code/sub/lib_two: tom_c 1.0.0 -> 1.1.0'));

    (code, text) = await locks(
      ['--upgrade', '--libraries-only', '--path', 'code/sub'],
      index: index,
      runner: stub,
    );
    expect(code, 0, reason: text);
    expect(calls, ['code/sub/lib_only dart pub upgrade']);
    expect(
      text,
      contains(
        'upgraded  code/sub/lib_only  (tom_h 1.0.0 -> 1.1.0; plain pub '
        'upgrade)',
      ),
    );
    expect(
      text,
      contains(
        "HELD  code/sub/lib_two: tom_c 1.0.0 -> 1.1.0 needs pointy ^4.0.0 "
        "(this lock: 3.9.1), held by the package's constraint pointy ^3.0.0",
      ),
    );
    expect(text, contains('locks: 1 moved, 1 held'));
    expect(text, isNot(contains('LOCK ')));
  });

  /// A lock entry for [name] taken by path from [path] at [version].
  String pathEntry(String name, String path, String version) =>
      '  $name:\n    dependency: "direct overridden"\n    description:\n'
      '      path: "$path"\n      relative: true\n    source: path\n'
      '    version: "$version"\n';

  test('BK-LCK-21: --check reports a stale path entry of a tracked '
      'application lock as STALE with its repair, without pub.dev; '
      '--upgrade repairs it with pub get and lists the lock for the commit '
      '[2026-12-31]', () async {
    trackLocks();
    write('code/sub/tom_p/pubspec.yaml', 'name: tom_p\nversion: 1.1.0\n');
    final stale = lock({'path': ('hosted', '1.9.0')}).replaceFirst(
      'packages:\n',
      'packages:\n${pathEntry('tom_p', '../tom_p', '1.0.0')}',
    );
    write('code/sub/tool/pubspec.lock', stale);
    var (code, text) = await locks(['--check']);
    expect(code, 1, reason: text);
    expect(
      text,
      contains(
        'STALE code/sub/tool: tom_p 1.0.0 -> 1.1.0 (path; repair: buildkit '
        ':locks --upgrade --path code/sub/tool, or pub get there)',
      ),
    );
    expect(text, contains('1 stale'));
    // A library's lock, an untracked one, is not judged by --check.
    write('code/sub/lib_only/pubspec.lock', stale);
    (code, text) = await locks(['--check']);
    expect(text, isNot(contains('STALE code/sub/lib_only')));

    Future<(int, String)> pubGet(List<String> command, String cwd) async {
      if (command.join(' ') == 'dart pub get') {
        final f = File(p.join(cwd, 'pubspec.lock'));
        f.writeAsStringSync(
          f.readAsStringSync().replaceFirst(
            'version: "1.0.0"',
            'version: "1.1.0"',
          ),
        );
      }
      return (0, 'ok');
    }

    (code, text) = await locks(
      ['--upgrade', '--path', 'code/sub/tool'],
      index: MapPubDevIndex(const []),
      runner: pubGet,
    );
    expect(code, 0, reason: text);
    expect(calls, ['code/sub/tool dart pub get']);
    expect(
      text,
      contains('upgraded  code/sub/tool  (tom_p 1.0.0 -> 1.1.0 (path))'),
    );
    expect(text, contains('LOCK code/sub\ttool/pubspec.lock'));
    (code, text) = await locks(['--check']);
    expect(text, isNot(contains('STALE code/sub/tool')));
  });

  test('BK-PUB-46: the publish step moves the path consumers of the '
      'released package: a tracked application taking it by path gets a '
      'real `dart pub get`, is listed for the commit, and passes `pub get '
      '--enforce-lockfile` afterwards; a frozen fixture in a test folder is '
      'left as it is [2026-12-31]', () async {
    trackLocks();
    // A package with no hosted dependencies, so pub runs offline.
    write(
      'code/sub/tom_p/pubspec.yaml',
      'name: tom_p\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
    );
    write('code/sub/tom_p/lib/tom_p.dart', '');
    write(
      'code/sub/tool/pubspec.yaml',
      'name: tool\nenvironment:\n  sdk: ^3.0.0\ndependencies:\n'
          '  tom_p:\n    path: ../tom_p\n',
    );
    write(
      'code/sub/tool/test/frozen/pubspec.yaml',
      'name: frozen\nenvironment:\n  sdk: ^3.0.0\ndependencies:\n'
          '  tom_p:\n    path: ../../../tom_p\n',
    );
    for (final dir in ['code/sub/tool', 'code/sub/tool/test/frozen']) {
      // The tree's stand-in lock is no lock pub can read.
      final old = File(abs('$dir/pubspec.lock'));
      if (old.existsSync()) old.deleteSync();
      final r = Process.runSync('dart', [
        'pub',
        'get',
        '--offline',
      ], workingDirectory: abs(dir));
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    git('code/sub', ['add', '-f', 'tool/pubspec.lock', 'tool/pubspec.yaml']);
    git('code/sub', ['commit', '-q', '-m', 'path consumer']);
    // The release: tom_p's pubspec moves on; the locks still say 1.0.0.
    write(
      'code/sub/tom_p/pubspec.yaml',
      'name: tom_p\nversion: 1.1.0\nenvironment:\n  sdk: ^3.0.0\n',
    );
    Future<(int, String)> enforce(String dir) async {
      final r = await Process.run('dart', [
        'pub',
        'get',
        '--offline',
        '--enforce-lockfile',
      ], workingDirectory: abs(dir));
      return (r.exitCode, '${r.stdout}${r.stderr}');
    }

    expect((await enforce('code/sub/tool')).$1, isNot(0));
    final out = StringBuffer();
    final code = await moveConsumers(
      tomRoot: root,
      name: 'tom_p',
      version: '1.1.0',
      sink: out,
      index: MapPubDevIndex(const []),
      environment: {'PUB_CACHE': pubCache()},
      runner: (command, cwd) => runLocksProcess([...command, '--offline'], cwd),
    );
    expect(code, 0, reason: '$out');
    expect('$out', contains('refreshed code/sub/tool: 1.0.0 -> 1.1.0'));
    expect(
      [
        for (final l in '$out'.split('\n'))
          if (l.trim().startsWith('LOCK ')) l.trim(),
      ],
      ['LOCK code/sub\ttool/pubspec.lock'],
    );
    final (after, why) = await enforce('code/sub/tool');
    expect(after, 0, reason: why);
    expect(read('code/sub/tool/test/frozen/pubspec.lock'), contains('1.0.0'));
    expect('$out', isNot(contains('frozen')));
  });

  test('BK-LCK-22: --consumers-of raises a consumer held by its own '
      'constraint (^0.9.0 against 0.10.1): the pubspec rewritten, pub '
      'upgrade, analyze; kept when analyze passes (RAISED, LOCK), put back '
      'with the first error when it fails; --dry-run plans it; --no-raise '
      'leaves both held [2026-12-31]', () async {
    trackLocks();
    for (final n in ['cons_ok', 'cons_bad']) {
      write('code/sub/$n/pubspec.yaml', '''
name: $n
publish_to: none
dependencies:
  tom_x: ^0.9.0 # the kit
''');
      write('code/sub/$n/bin/$n.dart', 'void main() {}\n');
      write('code/sub/$n/.gitignore', '!/pubspec.lock\n');
      write('code/sub/$n/pubspec.lock', lock({'tom_x': ('hosted', '0.9.0')}));
    }
    git('code/sub', ['add', '-A']);
    git('code/sub', ['commit', '-q', '-m', 'consumers']);
    Future<(int, String)> pub(List<String> command, String cwd) async {
      final name = p.basename(cwd);
      if (command.contains('upgrade')) {
        final raised = File(
          p.join(cwd, 'pubspec.yaml'),
        ).readAsStringSync().contains('^0.10.1');
        if (raised) {
          File(p.join(cwd, 'pubspec.lock'))
              .writeAsStringSync(lock({'tom_x': ('hosted', '0.10.1')}));
        }
        return (0, 'ok');
      }
      if (command.contains('analyze')) {
        return name == 'cons_bad'
            ? (3, "  error - lib/a.dart:1:1 - Undefined name 'kit'.\n1 issue found.")
            : (0, 'No issues found!');
      }
      return (0, 'ok');
    }

    final args = ['--consumers-of', 'tom_x', '--target-version', '0.10.1'];
    var (code, text) = await locks([...args, '--dry-run'], runner: pub);
    expect(calls, isEmpty);
    expect(
      text,
      contains('would raise code/sub/cons_ok: tom_x ^0.9.0 -> ^0.10.1'),
    );

    (code, text) = await locks([...args, '--no-raise'], runner: pub);
    expect(code, 1, reason: text);
    expect(text, isNot(contains('raised')));
    expect(read('code/sub/cons_ok/pubspec.yaml'), contains('^0.9.0'));

    (code, text) = await locks(args, runner: pub);
    expect(code, 1, reason: text);
    expect(
      text,
      contains(
        'raised   code/sub/cons_ok: 0.9.0 -> 0.10.1  (^0.9.0 -> ^0.10.1)',
      ),
    );
    expect(
      read('code/sub/cons_ok/pubspec.yaml'),
      contains('  tom_x: ^0.10.1 # the kit\n'),
    );
    expect(text, contains('RAISED code/sub\tcons_ok/pubspec.yaml'));
    expect(text, contains('LOCK code/sub\tcons_ok/pubspec.lock'));
    expect(
      text,
      contains(
        'held     code/sub/cons_bad: raised to ^0.10.1, but analyze failed: '
        "error - lib/a.dart:1:1 - Undefined name 'kit'.; put back",
      ),
    );
    expect(read('code/sub/cons_bad/pubspec.yaml'), contains('^0.9.0 # the kit'));
    expect(read('code/sub/cons_bad/pubspec.lock'), contains('0.9.0'));
    expect(text, isNot(contains('RAISED code/sub\tcons_bad')));
    expect(text, isNot(contains('needs release')));
  });

  test('BK-LCK-11: --commit-dirty commits a modified tracked application '
      'lock that resolves, by path, as `Locks: refresh (<host>)`; one that '
      'does not resolve stays and is named; --dry-run commits nothing '
      '[2026-12-23]', () async {
    trackLocks();
    write('code/sub/tool/pubspec.lock', lock({'path': ('hosted', '1.9.1')}));
    write('code/sub/app/pubspec.lock', lock({'path': ('hosted', '1.9.2')}));
    write('code/sub/notes.txt', 'unrelated work\n');
    Future<(int, String)> stub(List<String> command, String cwd) async =>
        p.basename(cwd) == 'app' ? (1, 'does not resolve') : (0, 'ok');
    var (code, text) = await locks([
      '--commit-dirty',
      '--host',
      'h1',
      '--dry-run',
    ], runner: stub);
    expect(text, contains('WOULDCOMMIT code/sub\t-\ttool'));
    (code, text) = await locks([
      '--commit-dirty',
      '--host',
      'h1',
    ], runner: stub);
    expect(code, 0);
    expect(text, contains('LOCKCOMMIT code/sub\t'));
    expect(text, contains('LOCKFAIL code/sub\tapp/pubspec.lock\t'));
    final log = Process.runSync('git', [
      '-C',
      abs('code/sub'),
      'log',
      '-1',
      '--name-only',
      '--format=%s',
    ]).stdout.toString();
    expect(log, contains('Locks: refresh (h1)'));
    expect(log, contains('tool/pubspec.lock'));
    expect(log, isNot(contains('app/pubspec.lock')));
    final status = Process.runSync('git', [
      '-C',
      abs('code/sub'),
      'status',
      '--porcelain',
    ]).stdout.toString();
    expect(status, contains('app/pubspec.lock'));
    expect(status, contains('notes.txt'));
  });

  test(
    'BK-LCK-12: --commit-dirty leaves a lock whose pubspec.yaml has '
    'uncommitted changes: it goes with them (LOCKHELD) [2026-12-26]',
    () async {
      trackLocks();
      write('code/sub/tool/pubspec.lock', lock({'path': ('hosted', '1.9.1')}));
      final spec = abs('code/sub/tool/pubspec.yaml');
      File(spec).writeAsStringSync('${File(spec).readAsStringSync()}# edit\n');
      final head = Process.runSync('git', [
        '-C',
        abs('code/sub'),
        'rev-parse',
        'HEAD',
      ]).stdout.toString();
      var called = false;
      Future<(int, String)> stub(List<String> command, String cwd) async {
        called = true;
        return (0, 'ok');
      }

      final (code, text) = await locks([
        '--commit-dirty',
        '--host',
        'h1',
      ], runner: stub);
      expect(code, 0);
      expect(
        text,
        contains(
          'LOCKHELD code/sub\ttool/pubspec.lock\tits pubspec.yaml has '
          'uncommitted changes',
        ),
      );
      expect(text, isNot(contains('LOCKCOMMIT')));
      expect(called, isFalse, reason: 'not tried against the edited pubspec');
      expect(
        Process.runSync('git', [
          '-C',
          abs('code/sub'),
          'rev-parse',
          'HEAD',
        ]).stdout.toString(),
        head,
      );
    },
  );
}
