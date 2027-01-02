/// The fleet fixture `test_app_locks.sh`, ported (al_the_bear 05a_wst1a2a):
/// the skill `tom_app_locks` tracks pubspec.lock for APPLICATION packages
/// only, by the derived rule (oqa2, decision (b)), in a tree of independent
/// clones listed in repos.yaml. buildkit's `:locks` command part is BK-LCK-*;
/// these are the skill's cases.
///
/// The root (a shape built once, copied per test): `.tom/tom_root.yaml`,
/// repos.yaml, a `.gitignore` that ignores `pubspec.lock`, and
/// - `code/sub` (kind code, an independent clone): `tool/` (bin/tool.dart,
///   an application), `app/` (a Flutter app), `lib_only/` (a library),
///   `zom_fix/` (a zom_ fixture), `lib_only/example/` (an example),
///   `tool/test/fixture_pkg/` (under test/), `tpl_template/` (a template),
///   `tom_build_base/` and `tom_webwork_testkit/` (libraries with an
///   executable, named in app_locks.py's exception list);
/// - `tom_ai/xternal/fk` (kind fork) and `bin/tb` (kind binaries), each
///   holding an application that is not walked; `code/missing` (not
///   cloned);
/// - the root's own `rootapp/` (bin/r.dart, an application).
///
/// Test IDs: BK-FXK-27..36.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

void main() {
  late Directory scratch;
  late HermeticGit git;
  late String sandbox;
  late String ws;
  late String sub;
  late String stub;

  /// Builds the sandbox of the shell test into [t].
  void build(String t, HermeticGit g) {
    final subOrigin = p.join(t, 'sub.git');
    final seed = p.join(t, 'seed');
    g.git(t, ['init', '-q', '--bare', '-b', 'main', subOrigin]);
    g.git(t, ['init', '-q', '-b', 'main', seed]);
    void pkg(String dir, String kind, [String bin = 'main']) {
      final d = p.join(seed, dir);
      final name = p.basename(dir);
      if (kind == 'flutter') {
        File(p.join(d, 'pubspec.yaml'))
          ..createSync(recursive: true)
          ..writeAsStringSync(
            'name: $name\ndependencies:\n  flutter:\n    sdk: flutter\n',
          );
        File(p.join(d, 'lib', 'main.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('void main() {}\n');
      } else {
        File(p.join(d, 'pubspec.yaml'))
          ..createSync(recursive: true)
          ..writeAsStringSync('name: $name\n');
        File(p.join(d, 'lib', 'x.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('// lib\n');
      }
      if (kind == 'tool') {
        File(p.join(d, 'bin', '$bin.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('void main() {}\n');
      }
      File(p.join(d, 'pubspec.lock')).writeAsStringSync('packages: {}\n');
    }

    File(p.join(seed, '.gitignore')).writeAsStringSync('pubspec.lock\n');
    pkg('tool', 'tool', 'tool');
    pkg('app', 'flutter');
    pkg('lib_only', 'lib');
    pkg('zom_fix', 'tool', 'x');
    pkg('lib_only/example', 'tool', 'e');
    pkg('tool/test/fixture_pkg', 'tool', 'f');
    pkg('tpl_template', 'tool', 't');
    pkg('tom_build_base', 'tool', 'tom_attention');
    pkg('tom_webwork_testkit', 'tool', 'webwork_coverage');
    g.git(seed, ['add', '-A']);
    g.git(seed, ['commit', '-qm', 'seed']);
    g.git(seed, ['push', '-q', subOrigin, 'main']);

    void mkrepo(String name) {
      final o = p.join(t, '$name.git');
      final s = p.join(t, 'seed_$name');
      g.git(t, ['init', '-q', '--bare', '-b', 'main', o]);
      g.git(t, ['init', '-q', '-b', 'main', s]);
      File(p.join(s, 't', 'pubspec.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('name: t\n');
      File(p.join(s, 't', 'bin', 't.dart'))
        ..createSync(recursive: true)
        ..writeAsStringSync('void main() {}\n');
      Directory(p.join(s, 't', 'lib')).createSync();
      File(p.join(s, '.gitignore')).writeAsStringSync('pubspec.lock\n');
      g.git(s, ['add', '-A']);
      g.git(s, ['commit', '-qm', 'seed']);
      g.git(s, ['push', '-q', o, 'main']);
    }

    mkrepo('fk');
    mkrepo('tb');

    final w = p.join(t, 'ws');
    g.git(t, ['init', '-q', '-b', 'main', w]);
    File(p.join(w, '.tom', 'tom_root.yaml'))
      ..createSync(recursive: true)
      ..writeAsStringSync('version: 1\n');
    File(p.join(w, '.tom', 'machine_id')).writeAsStringSync('host1\n');
    writeFleetYaml(w, 'host1', [
      (
        id: 'host1',
        ssh: null,
        root: w,
        shell: 'bash',
        ai: true,
        build: null,
        platform: null,
      ),
    ]);
    File(p.join(w, 'repos.yaml')).writeAsStringSync('''
version: 1
root: {url: "$t/root.git", branch: main}
repos:
  - {path: code/sub, url: "$subOrigin", kind: code, branch: main}
  - {path: code/missing, url: "$t/missing.git", kind: code, branch: main}
  - {path: tom_ai/xternal/fk, url: "$t/fk.git", kind: fork, branch: main}
  - {path: bin/tb, url: "$t/tb.git", kind: binaries, branch: main}
''');
    File(p.join(w, '.gitignore')).writeAsStringSync(
      'pubspec.lock\n/code/\n/tom_ai/\n/bin/\n/.tom/machine_id\n/.tom/fleet.yaml\n',
    );
    File(p.join(w, 'rootapp', 'pubspec.yaml'))
      ..createSync(recursive: true)
      ..writeAsStringSync('name: rootapp\n');
    File(p.join(w, 'rootapp', 'bin', 'r.dart'))
      ..createSync(recursive: true)
      ..writeAsStringSync('void main() {}\n');
    Directory(p.join(w, 'rootapp', 'lib')).createSync();
    g.git(w, ['add', '-A']);
    g.git(w, ['commit', '-qm', 'root']);
    g.git(t, ['clone', '-q', subOrigin, p.join(w, 'code', 'sub')]);
    g.git(t, [
      'clone',
      '-q',
      p.join(t, 'fk.git'),
      p.join(w, 'tom_ai', 'xternal', 'fk'),
    ]);
    g.git(t, ['clone', '-q', p.join(t, 'tb.git'), p.join(w, 'bin', 'tb')]);
    // The locks are machine-local (ignored, so the clone has none).
    final s = p.join(w, 'code', 'sub');
    for (final d in [
      'tool',
      'app',
      'lib_only',
      'zom_fix',
      'lib_only/example',
      'tool/test/fixture_pkg',
      'tpl_template',
      'tom_build_base',
      'tom_webwork_testkit',
    ]) {
      File(p.join(s, d, 'pubspec.lock')).writeAsStringSync('packages: {}\n');
    }
    for (final l in ['rootapp', 'tom_ai/xternal/fk/t', 'bin/tb/t']) {
      File(p.join(w, l, 'pubspec.lock')).writeAsStringSync('packages: {}\n');
    }
  }

  setUp(() async {
    if (fleetSkip != null) return;
    scratch = FleetScratch.create('app_locks');
    git = HermeticGit.create(scratch);
    // repos.yaml names the template's origins: the skill only walks the
    // clones, which the copy holds.
    sandbox = p.join(scratch.path, 'sandbox');
    await FixtureShapes.copy('app_locks_sandbox', Directory(sandbox), (t) {
      build(
        t.path,
        HermeticGit.create(Directory('${t.path}.gitconfig')..createSync()),
      );
    });
    ws = p.join(sandbox, 'ws');
    writeFleetYaml(ws, 'host1', [
      (
        id: 'host1',
        ssh: null,
        root: ws,
        shell: 'bash',
        ai: true,
        build: null,
        platform: null,
      ),
    ]);
    sub = p.join(ws, 'code', 'sub');
    stub = p.join(scratch.path, 'stub');
    Directory(stub).createSync();
  });
  tearDownAll(FixtureShapes.dispose);

  Future<(int, String)> run(
    List<String> args, {
    String? root,
    bool stubbed = false,
  }) async {
    final r = root ?? ws;
    final res = await runSkillScript(
      p.join(fleetSkills!, 'tom_app_locks', 'tom_app_locks.sh'),
      args,
      env: git.env({
        'TOM_WS_ROOT': r,
        if (stubbed) 'PATH': '$stub:${Platform.environment['PATH']}',
      }),
      cwd: r,
    );
    return (res.exitCode, '${res.stdout}${res.stderr}');
  }

  bool ignored(String repo, String path) =>
      git.git(repo, ['check-ignore', '-q', path], check: false).exitCode == 0;

  void writeStub(String name, String body) {
    final f = File(p.join(stub, name))..writeAsStringSync(body);
    makeExecutable(f.path);
  }

  /// The locks re-included and added, as the migration commit does.
  Future<void> tracked() async {
    expect((await run(['--apply'])).$1, 0);
    git.git(sub, [
      'add',
      'tool/.gitignore',
      'tool/pubspec.lock',
      'app/.gitignore',
      'app/pubspec.lock',
    ]);
    git.git(ws, ['add', 'rootapp/.gitignore', 'rootapp/pubspec.lock']);
  }

  test(
    'BK-FXK-27: tom_build_base and tom_webwork_testkit (a tracked '
    'bin/*.dart, named in the exception list) are not applications, and '
    '--check says why [2027-01-02]',
    skip: fleetSkip,
    () async {
      final (_, out) = await run(['--check']);
      expect(
        out,
        contains('skipped tom_build_base: library with an executable ('),
      );
      expect(
        out,
        contains('skipped tom_webwork_testkit: library with an executable ('),
      );
      expect(out, isNot(contains('FAIL  code/sub/tom_build_base')));
      expect(out, isNot(contains('FAIL  code/sub/tom_webwork_testkit')));
    },
  );

  test(
    'BK-FXK-28: --check exits 1 and names code/sub/tool, code/sub/app and '
    'rootapp only - no fork, binaries or missing entry [2027-01-02]',
    skip: fleetSkip,
    () async {
      final (rc, out) = await run(['--check']);
      expect(rc, 1, reason: out);
      expect(out, contains('code/sub/tool'));
      expect(out, contains('code/sub/app'));
      expect(out, contains('FAIL  rootapp'));
      expect(
        RegExp(
          r'sub/(lib_only|zom_fix|tpl_template)|fixture_pkg|xternal|bin/tb|missing',
        ).hasMatch(out),
        isFalse,
        reason: out,
      );
    },
  );

  test(
    'BK-FXK-29: --apply re-includes the three application locks, leaves '
    'every other lock ignored (the fork and binaries too), touches no file '
    'of an excluded or library package [2027-01-02]',
    skip: fleetSkip,
    () async {
      String other() =>
          '${git.git(sub, ['status', '--porcelain', '--', 'lib_only', 'zom_fix', 'tpl_template', 'tool/test']).stdout}';
      final before = other();
      final (rc, out) = await run(['--apply']);
      expect(rc, 0, reason: out);
      expect(ignored(sub, 'tool/pubspec.lock'), isFalse);
      expect(ignored(sub, 'app/pubspec.lock'), isFalse);
      expect(ignored(ws, 'rootapp/pubspec.lock'), isFalse);
      expect(
        ignored(p.join(ws, 'tom_ai', 'xternal', 'fk'), 't/pubspec.lock'),
        isTrue,
      );
      expect(ignored(p.join(ws, 'bin', 'tb'), 't/pubspec.lock'), isTrue);
      for (final d in [
        'lib_only',
        'zom_fix',
        'lib_only/example',
        'tool/test/fixture_pkg',
        'tpl_template',
      ]) {
        expect(ignored(sub, '$d/pubspec.lock'), isTrue, reason: d);
      }
      expect(other(), before);
    },
  );

  test(
    'BK-FXK-30: a second --apply changes nothing [2027-01-02]',
    skip: fleetSkip,
    () async {
      expect((await run(['--apply'])).$1, 0);
      String snap() => [
        for (final d in ['tool', 'app'])
          File(p.join(sub, d, '.gitignore')).readAsStringSync(),
      ].join();
      final before = snap();
      expect((await run(['--apply'])).$1, 0);
      expect(snap(), before);
    },
  );

  test(
    'BK-FXK-31: --check exits 0 once the locks are tracked [2027-01-02]',
    skip: fleetSkip,
    () async {
      await tracked();
      final (rc, out) = await run(['--check']);
      expect(rc, 0, reason: out);
    },
  );

  test(
    'BK-FXK-32: --enforce runs `pub get --enforce-lockfile` per tracked '
    'application lock and exits 1 naming the one that does not match '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      await tracked();
      writeStub(
        'dart',
        '#!/bin/sh\n[ "\$1 \$2 \$3" = "pub get --enforce-lockfile" ] || exit 9\n'
            'case "\$PWD" in */tool) echo "lock does not match" >&2; exit 1;; esac\nexit 0\n',
      );
      writeStub(
        'flutter',
        '#!/bin/sh\n[ "\$1 \$2 \$3" = "pub get --enforce-lockfile" ] || exit 9\nexit 0\n',
      );
      final (rc, out) = await run(['--enforce'], stubbed: true);
      expect(rc, 1, reason: out);
      expect(out, matches(RegExp(r'FAIL.*code/sub/tool')));
      expect(out, matches(RegExp(r'ok.*code/sub/app')));
      expect(out, matches(RegExp(r'ok.*rootapp')));
    },
  );

  test(
    'BK-FXK-33: --refresh runs `pub get` only where --enforce-lockfile '
    'fails, names the lock it rewrote, leaves a matching lock untouched '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      await tracked();
      writeStub(
        'dart',
        '#!/bin/sh\nif [ "\$1 \$2 \$3" = "pub get --enforce-lockfile" ]; then '
            'grep -q refreshed pubspec.lock; exit \$?; fi\n[ "\$1 \$2" = "pub get" ] || exit 9\n'
            'echo "packages: {} # refreshed" > pubspec.lock\n',
      );
      writeStub(
        'flutter',
        '#!/bin/sh\n[ "\$1 \$2 \$3" = "pub get --enforce-lockfile" ] || exit 9\nexit 0\n',
      );
      final appBefore = File(p.join(sub, 'app', 'pubspec.lock'))
          .readAsStringSync();
      final (rc, out) = await run(['--refresh'], stubbed: true);
      expect(rc, 0, reason: out);
      expect(
        File(p.join(sub, 'tool', 'pubspec.lock')).readAsStringSync(),
        contains('refreshed'),
      );
      expect(out, contains('refreshed pubspec.lock: code/sub/tool'));
      expect(
        File(p.join(sub, 'app', 'pubspec.lock')).readAsStringSync(),
        appBefore,
      );
    },
  );

  test(
    'BK-FXK-34: --upgrade-for <package> runs plain `pub upgrade` in the '
    'package, then in each application depending on it (its pubspec or its '
    "lock), lists exactly the tracked locks it changed, never the library's; "
    'an absolute path works, --dry-run runs nothing, a folder without '
    'pubspec.yaml is refused [2027-01-02]',
    skip: fleetSkip,
    () async {
      await tracked();
      for (final d in ['mylib', 'app1', 'app2', 'app3']) {
        File(p.join(sub, d, 'lib', 'x.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('// lib\n');
      }
      for (final d in ['app1', 'app2', 'app3']) {
        File(p.join(sub, d, 'bin', 'main.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('void main() {}\n');
      }
      File(p.join(sub, 'mylib', 'pubspec.yaml'))
          .writeAsStringSync('name: mylib\nversion: 1.1.0\n');
      File(p.join(sub, 'app1', 'pubspec.yaml')).writeAsStringSync(
        'name: app1\ndependencies:\n  mylib:\n    path: ../mylib\n',
      );
      File(p.join(sub, 'app2', 'pubspec.yaml'))
          .writeAsStringSync('name: app2\ndependencies:\n  other: ^1.0.0\n');
      File(
        p.join(sub, 'app3', 'pubspec.yaml'),
      ).writeAsStringSync('name: app3\ndependencies:\n  something: ^2.0.0\n');
      File(p.join(sub, 'app2', 'pubspec.lock')).writeAsStringSync(
        'packages:\n  other:\n    version: "1.0.0"\n  mylib:\n    version: "1.0.0"\n',
      );
      File(p.join(sub, 'app1', 'pubspec.lock'))
          .writeAsStringSync('packages:\n  mylib:\n    version: "1.0.0"\n');
      File(p.join(sub, 'app3', 'pubspec.lock'))
          .writeAsStringSync('packages:\n  something:\n    version: "2.0.0"\n');
      File(p.join(sub, 'mylib', 'pubspec.lock'))
          .writeAsStringSync('packages: {}\n');
      git.git(sub, ['add', '-A', '--', 'mylib', 'app1', 'app2', 'app3']);
      git.git(sub, ['commit', '-qm', 'mylib and its applications']);
      await run(['--apply']);
      git.git(sub, ['add', '-A', '--', 'mylib', 'app1', 'app2', 'app3']);
      git.git(sub, ['commit', '-qm', 'their locks']);
      for (final d in ['app1', 'app2', 'app3']) {
        expect(
          '${git.git(sub, ['ls-files', '--', '$d/pubspec.lock']).stdout}'
              .trim(),
          isNotEmpty,
          reason: '$d lock tracked',
        );
      }
      expect(
        '${git.git(sub, ['ls-files', '--', 'mylib/pubspec.lock']).stdout}'
            .trim(),
        isEmpty,
      );
      final log = File(p.join(scratch.path, 'pub.log'))..writeAsStringSync('');
      writeStub(
        'dart',
        '#!/bin/sh\necho "\$PWD|\$*" >> "${log.path}"\n'
            '[ "\$1 \$2" = "pub upgrade" ] || exit 9\n[ -f .current ] && exit 0\n'
            'echo "# upgraded" >> pubspec.lock\n',
      );
      final subReal = Directory(sub).resolveSymbolicLinksSync();
      List<String> order() => [
        for (final l in log.readAsLinesSync())
          l
              .split('|')
              .first
              .replaceFirst('$subReal/', '')
              .replaceFirst('$sub/', ''),
      ];
      List<String> locks(String out) => [
        for (final l in out.split('\n'))
          if (l.startsWith('LOCK ')) l,
      ];

      var (rc, out) = await run([
        '--upgrade-for',
        'code/sub/mylib',
      ], stubbed: true);
      expect(rc, 0, reason: out);
      expect(order(), ['mylib', 'app1', 'app2']);
      expect(log.readAsStringSync(), isNot(contains('major')));
      expect(
        {for (final l in log.readAsLinesSync()) l.split('|')[1]},
        {'pub upgrade'},
      );
      expect(locks(out), [
        'LOCK code/sub\tapp1/pubspec.lock',
        'LOCK code/sub\tapp2/pubspec.lock',
      ]);
      expect(
        File(p.join(sub, 'mylib', 'pubspec.lock')).readAsStringSync(),
        contains('upgraded'),
      );
      expect(out, isNot(contains('mylib/pubspec.lock')));

      log.writeAsStringSync('');
      File(p.join(sub, 'app1', '.current')).writeAsStringSync('');
      (rc, out) = await run([
        '--upgrade-for',
        p.join(sub, 'mylib'),
      ], stubbed: true);
      expect(rc, 0, reason: out);
      expect(locks(out), [
        'LOCK code/sub\tapp2/pubspec.lock',
      ], reason: 'a lock the upgrade did not change is not listed');

      File(p.join(sub, 'app1', '.current')).deleteSync();
      log.writeAsStringSync('');
      (rc, out) = await run([
        '--upgrade-for',
        'code/sub/mylib',
        '--dry-run',
      ], stubbed: true);
      expect(rc, 0, reason: out);
      expect(log.readAsStringSync(), isEmpty);
      expect(out, contains('would upgrade  code/sub/app2'));

      (rc, out) = await run([
        '--upgrade-for',
        'code/sub/nothing_here',
      ], stubbed: true);
      expect(rc, 2, reason: out);
      expect(out, contains('needs a Dart package folder'));
    },
  );

  test(
    'BK-FXK-35: in a `…_wsnew` test root without its own '
    'GIT_CONFIG_GLOBAL the skill refuses (exit 2) [2027-01-02]',
    skip: fleetSkip,
    () async {
      final moved = Directory(p.join(scratch.path, 'T_wsnew', 'ws'));
      await copyTree(Directory(ws), moved);
      // The test's own git config is no config of the test root.
      final env = git.env({'TOM_WS_ROOT': moved.path});
      final r = await runSkillScript(
        p.join(fleetSkills!, 'tom_app_locks', 'tom_app_locks.sh'),
        ['--check'],
        env: env,
        cwd: moved.path,
      );
      expect(r.exitCode, 2, reason: '${r.stdout}${r.stderr}');
      expect('${r.stdout}${r.stderr}', contains('test tree'));
    },
  );

  test(
    'BK-FXK-36: a root without .tom/fleet.yaml stops with the setup line '
    '(exit 2), not "could not read repos.yaml" [2027-01-02]',
    skip: fleetSkip,
    () async {
      final copy = Directory(p.join(scratch.path, 'nosetup', 'ws'));
      await copyTree(Directory(ws), copy);
      File(p.join(copy.path, '.tom', 'fleet.yaml')).deleteSync();
      final (rc, out) = await run(['--check'], root: copy.path);
      expect(rc, 2, reason: out);
      expect(
        out,
        contains('.tom/fleet.yaml is missing - run /tom_setup_workspace'),
      );
      expect(out, isNot(contains('could not read repos.yaml')));
    },
  );
}
