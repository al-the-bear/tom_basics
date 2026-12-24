/// `buildkit :skill-app-locks` (build_tom 04_wst2), the port of
/// `tom_app_locks` and its rule `app_locks.py`: the cases of
/// `test_app_locks.sh` (check-red, library-exception, apply, idempotent,
/// check-green, enforce, refresh, upgrade-for, guard, setup) on the same
/// fixture — a Tom root with a code clone holding application, library,
/// excluded and exception packages, a fork and a binaries clone that are
/// not walked, an entry not cloned — with the pub tools stubbed; and the
/// command's output compared with the script's on the same tree.
///
/// Test IDs: BK-MSK-10..24.
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/misc/misc_commands.dart';

import 'helpers/skill_misc_fixture.dart';

late Directory sandbox;
late Map<String, String> env;
late String wsRoot;
late String sub;
late String stub;

String rel(String path) => p.join(sandbox.path, path);

void gitIn(String dir, List<String> args) => miscGit(env, dir, args);

/// `pkg <dir> <tool|flutter|lib> [bin name]` in [seed].
void pkg(String seed, String dir, String kind, [String binName = 'main']) {
  final d = p.join(seed, dir);
  final name = p.basename(dir);
  if (kind == 'flutter') {
    write(
      p.join(d, 'pubspec.yaml'),
      'name: $name\ndependencies:\n  flutter:\n    sdk: flutter\n',
    );
    write(p.join(d, 'lib/main.dart'), 'void main() {}\n');
  } else {
    write(p.join(d, 'pubspec.yaml'), 'name: $name\n');
    write(p.join(d, 'lib/x.dart'), '// lib\n');
  }
  if (kind == 'tool') write(p.join(d, 'bin/$binName.dart'), 'void main() {}\n');
  write(p.join(d, 'pubspec.lock'), 'packages: {}\n');
}

/// `mkrepo <name>`: a bare origin with one tool package.
void mkrepo(String name) {
  final o = rel('$name.git');
  final s = rel('seed_$name');
  gitIn(sandbox.path, ['init', '-q', '--bare', '-b', 'main', o]);
  gitIn(sandbox.path, ['init', '-q', '-b', 'main', s]);
  write(p.join(s, 't/pubspec.yaml'), 'name: t\n');
  write(p.join(s, 't/bin/t.dart'), 'void main() {}\n');
  write(p.join(s, 't/lib/.keep'), '');
  write(p.join(s, '.gitignore'), 'pubspec.lock\n');
  gitIn(s, ['add', '-A']);
  gitIn(s, ['commit', '-qm', 'seed']);
  gitIn(s, ['push', '-q', o, 'main']);
}

const packages = [
  'tool',
  'app',
  'lib_only',
  'zom_fix',
  'lib_only/example',
  'tool/test/fixture_pkg',
  'tpl_template',
  'tom_build_base',
];

/// The fixture of `test_app_locks.sh`.
void build() {
  final origin = rel('sub.git');
  final seed = rel('seed');
  gitIn(sandbox.path, ['init', '-q', '--bare', '-b', 'main', origin]);
  gitIn(sandbox.path, ['init', '-q', '-b', 'main', seed]);
  write(p.join(seed, '.gitignore'), 'pubspec.lock\n');
  pkg(seed, 'tool', 'tool', 'tool');
  pkg(seed, 'app', 'flutter');
  pkg(seed, 'lib_only', 'lib');
  pkg(seed, 'zom_fix', 'tool', 'x');
  pkg(seed, 'lib_only/example', 'tool', 'e');
  pkg(seed, 'tool/test/fixture_pkg', 'tool', 'f');
  pkg(seed, 'tpl_template', 'tool', 't');
  pkg(seed, 'tom_build_base', 'tool', 'tom_attention');
  gitIn(seed, ['add', '-A']);
  gitIn(seed, ['commit', '-qm', 'seed']);
  gitIn(seed, ['push', '-q', origin, 'main']);
  mkrepo('fk');
  mkrepo('tb');
  wsRoot = rel('ws');
  gitIn(sandbox.path, ['init', '-q', '-b', 'main', wsRoot]);
  write(p.join(wsRoot, '.tom/tom_root.yaml'), 'version: 1\n');
  write(p.join(wsRoot, '.tom/machine_id'), 'host1\n');
  write(
    p.join(wsRoot, '.tom/fleet.yaml'),
    '# A fixture fleet (fixture_setup.sh).\nversion: 1\ndriver: host1\n'
    'hosts:\n  - id: host1\n    hostnames: ["fixture-host1"]\n'
    '    root: "$wsRoot"\n    shell: bash\n    ai: true\n',
  );
  write(
    p.join(wsRoot, 'repos.yaml'),
    'version: 1\nroot: {url: "git@fixture:root.git", branch: main}\nrepos:\n'
    '  - {path: code/sub, url: "git@fixture:sub.git", kind: code, branch: main}\n'
    '  - {path: code/missing, url: "git@fixture:missing.git", kind: code, branch: main}\n'
    '  - {path: tom_ai/xternal/fk, url: "git@fixture:fk.git", kind: fork, branch: main}\n'
    '  - {path: bin/tb, url: "git@fixture:tb.git", kind: binaries, branch: main}\n',
  );
  write(
    p.join(wsRoot, '.gitignore'),
    'pubspec.lock\n/code/\n/tom_ai/\n/bin/\n/.tom/machine_id\n/.tom/fleet.yaml\n',
  );
  write(p.join(wsRoot, 'rootapp/pubspec.yaml'), 'name: rootapp\n');
  write(p.join(wsRoot, 'rootapp/bin/r.dart'), 'void main() {}\n');
  write(p.join(wsRoot, 'rootapp/lib/.keep'), '');
  gitIn(wsRoot, ['add', '-A']);
  gitIn(wsRoot, ['commit', '-qm', 'root']);
  gitIn(sandbox.path, ['clone', '-q', origin, p.join(wsRoot, 'code/sub')]);
  gitIn(sandbox.path, [
    'clone',
    '-q',
    rel('fk.git'),
    p.join(wsRoot, 'tom_ai/xternal/fk'),
  ]);
  gitIn(sandbox.path, ['clone', '-q', rel('tb.git'), p.join(wsRoot, 'bin/tb')]);
  sub = p.join(wsRoot, 'code/sub');
  for (final d in packages) {
    write(p.join(sub, d, 'pubspec.lock'), 'packages: {}\n');
  }
  write(p.join(wsRoot, 'rootapp/pubspec.lock'), 'packages: {}\n');
  write(p.join(wsRoot, 'tom_ai/xternal/fk/t/pubspec.lock'), 'packages: {}\n');
  write(p.join(wsRoot, 'bin/tb/t/pubspec.lock'), 'packages: {}\n');
  stub = rel('stub');
}

Future<MiscRun> locks(List<String> args, {String? root}) => runMisc(
  {...env, 'TOM_WS_ROOT': root ?? wsRoot},
  [':skill-app-locks', ...args],
  root: root ?? wsRoot,
  cwd: root ?? wsRoot,
  locksRunner: miscStubRunner(stub, env),
);

MiscRun script(List<String> args, {String? root}) => runMiscScript(
  {...env, 'TOM_WS_ROOT': root ?? wsRoot, 'PATH': '$stub:${env['PATH']}'},
  'tom_app_locks',
  args,
  cwd: root ?? wsRoot,
);

bool ignored(String repo, String lock) =>
    miscGit(env, repo, ['check-ignore', '-q', lock], check: false).exitCode ==
    0;

String status(String repo, List<String> paths) =>
    '${miscGit(env, repo, ['status', '--porcelain', '--', ...paths]).stdout}';

void main() {
  setUp(() {
    if (codeSkip != null) return;
    sandbox = Directory(
      Directory.systemTemp
          .createTempSync('bk_msk_locks_')
          .resolveSymbolicLinksSync(),
    );
    final config = File(p.join(sandbox.path, 'gitconfig'))
      ..writeAsStringSync(
        '[user]\n\tname = fixture\n\temail = fixture@local\n'
        '[init]\n\tdefaultBranch = main\n[protocol "file"]\n\tallow = always\n',
      );
    env = {
      ...Platform.environment,
      'GIT_CONFIG_GLOBAL': config.path,
      'GIT_CONFIG_NOSYSTEM': '1',
    }..remove('TOM_REPOS_HOST');
    build();
  });
  tearDown(() {
    if (codeSkip == null) sandbox.deleteSync(recursive: true);
  });

  test('BK-MSK-10: check-red and library-exception: exit 1 naming '
      'code/sub/tool, code/sub/app and rootapp only; tom_build_base skipped '
      'with its reason [2026-12-24]', () async {
    final r = await locks(['--check']);
    expect(r.exit, 1, reason: miscAll(r));
    expect(
      r.out,
      contains('skipped tom_build_base: library with an executable ('),
    );
    expect(r.out, isNot(contains('FAIL  code/sub/tom_build_base')));
    expect(r.out, contains('code/sub/tool'));
    expect(r.out, contains('code/sub/app'));
    expect(r.out, contains('FAIL  rootapp'));
    expect(
      r.out,
      isNot(
        matches(
          RegExp(
            r'sub/(lib_only|zom_fix|tpl_template)|fixture_pkg|xternal|bin/tb|missing',
          ),
        ),
      ),
    );
    expect(
      r.out,
      contains(
        'tom_app_locks check: 3 application package(s), 0 re-included, 3 problem(s)',
      ),
    );
  }, skip: codeSkip);

  test('BK-MSK-11: apply re-includes the three locks, every other lock '
      '(fork and binaries too) stays ignored; a second apply changes nothing; '
      'check is green once they are tracked [2026-12-24]', () async {
    final before = status(sub, [
      'lib_only',
      'zom_fix',
      'tpl_template',
      'tool/test',
    ]);
    final r = await locks(['--apply']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(ignored(sub, 'tool/pubspec.lock'), isFalse);
    expect(ignored(sub, 'app/pubspec.lock'), isFalse);
    expect(ignored(wsRoot, 'rootapp/pubspec.lock'), isFalse);
    expect(
      ignored(p.join(wsRoot, 'tom_ai/xternal/fk'), 't/pubspec.lock'),
      isTrue,
    );
    expect(ignored(p.join(wsRoot, 'bin/tb'), 't/pubspec.lock'), isTrue);
    for (final d in [
      'lib_only',
      'zom_fix',
      'lib_only/example',
      'tool/test/fixture_pkg',
      'tpl_template',
    ]) {
      expect(ignored(sub, '$d/pubspec.lock'), isTrue, reason: d);
    }
    expect(
      status(sub, ['lib_only', 'zom_fix', 'tpl_template', 'tool/test']),
      before,
    );
    final snap =
        File(p.join(sub, 'tool/.gitignore')).readAsStringSync() +
        File(p.join(sub, 'app/.gitignore')).readAsStringSync();
    expect((await locks(['--apply'])).exit, 0);
    expect(
      File(p.join(sub, 'tool/.gitignore')).readAsStringSync() +
          File(p.join(sub, 'app/.gitignore')).readAsStringSync(),
      snap,
    );
    gitIn(sub, [
      'add',
      'tool/.gitignore',
      'tool/pubspec.lock',
      'app/.gitignore',
      'app/pubspec.lock',
    ]);
    gitIn(wsRoot, ['add', 'rootapp/.gitignore', 'rootapp/pubspec.lock']);
    final green = await locks(['--check']);
    expect(green.exit, 0, reason: miscAll(green));
  }, skip: codeSkip);

  Future<void> trackLocks() async {
    await locks(['--apply']);
    gitIn(sub, [
      'add',
      'tool/.gitignore',
      'tool/pubspec.lock',
      'app/.gitignore',
      'app/pubspec.lock',
    ]);
    gitIn(wsRoot, ['add', 'rootapp/.gitignore', 'rootapp/pubspec.lock']);
  }

  void enforceStubs() {
    miscStub(
      stub,
      'dart',
      '#!/bin/sh\n[ "\$1 \$2 \$3" = "pub get --enforce-lockfile" ] || exit 9\n'
          'case "\$PWD" in */tool) echo "lock does not match" >&2; exit 1;; esac\nexit 0\n',
    );
    miscStub(
      stub,
      'flutter',
      '#!/bin/sh\n[ "\$1 \$2 \$3" = "pub get --enforce-lockfile" ] || exit 9\nexit 0\n',
    );
  }

  test('BK-MSK-12: enforce names the mismatching lock, exit 1 '
      '[2026-12-24]', () async {
    await trackLocks();
    enforceStubs();
    final r = await locks(['--enforce']);
    expect(r.exit, 1, reason: miscAll(r));
    expect(
      r.out,
      contains(
        'FAIL  code/sub/tool: `dart pub get --enforce-lockfile` failed: lock does not match',
      ),
    );
    expect(r.out, contains('ok    code/sub/app'));
    expect(r.out, contains('ok    rootapp'));
  }, skip: codeSkip);

  test('BK-MSK-13: refresh rewrites and names the stale lock, leaves the '
      'matching one [2026-12-24]', () async {
    await trackLocks();
    enforceStubs();
    miscStub(
      stub,
      'dart',
      '#!/bin/sh\nif [ "\$1 \$2 \$3" = "pub get --enforce-lockfile" ]; then grep -q refreshed pubspec.lock; exit \$?; fi\n'
          '[ "\$1 \$2" = "pub get" ] || exit 9\necho "packages: {} # refreshed" > pubspec.lock\n',
    );
    final appBefore = File(p.join(sub, 'app/pubspec.lock')).readAsStringSync();
    final r = await locks(['--refresh']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(
      File(p.join(sub, 'tool/pubspec.lock')).readAsStringSync(),
      contains('refreshed'),
    );
    expect(r.out, contains('refreshed pubspec.lock: code/sub/tool'));
    expect(File(p.join(sub, 'app/pubspec.lock')).readAsStringSync(), appBefore);
  }, skip: codeSkip);

  Future<String> upgradeSetup() async {
    for (final d in ['mylib', 'app1', 'app2', 'app3']) {
      write(p.join(sub, d, 'lib/x.dart'), '// lib\n');
    }
    for (final d in ['app1', 'app2', 'app3']) {
      write(p.join(sub, d, 'bin/main.dart'), 'void main() {}\n');
    }
    write(p.join(sub, 'mylib/pubspec.yaml'), 'name: mylib\nversion: 1.1.0\n');
    write(
      p.join(sub, 'app1/pubspec.yaml'),
      'name: app1\ndependencies:\n  mylib:\n    path: ../mylib\n',
    );
    write(
      p.join(sub, 'app2/pubspec.yaml'),
      'name: app2\ndependencies:\n  other: ^1.0.0\n',
    );
    write(
      p.join(sub, 'app3/pubspec.yaml'),
      'name: app3\ndependencies:\n  something: ^2.0.0\n',
    );
    write(
      p.join(sub, 'app2/pubspec.lock'),
      'packages:\n  other:\n    version: "1.0.0"\n  mylib:\n    version: "1.0.0"\n',
    );
    write(
      p.join(sub, 'app1/pubspec.lock'),
      'packages:\n  mylib:\n    version: "1.0.0"\n',
    );
    write(
      p.join(sub, 'app3/pubspec.lock'),
      'packages:\n  something:\n    version: "2.0.0"\n',
    );
    write(p.join(sub, 'mylib/pubspec.lock'), 'packages: {}\n');
    gitIn(sub, ['add', '-A', '--', 'mylib', 'app1', 'app2', 'app3']);
    gitIn(sub, ['commit', '-qm', 'mylib and its applications']);
    await locks(['--apply']);
    gitIn(sub, ['add', '-A', '--', 'mylib', 'app1', 'app2', 'app3']);
    gitIn(sub, ['commit', '-qm', 'their locks']);
    final log = rel('pub.log');
    File(log).writeAsStringSync('');
    miscStub(
      stub,
      'dart',
      '#!/bin/sh\necho "\$PWD|\$*" >> "$log"\n[ "\$1 \$2" = "pub upgrade" ] || exit 9\n'
          '[ -f .current ] && exit 0\necho "# upgraded" >> pubspec.lock\n',
    );
    return log;
  }

  test(
    'BK-MSK-14: upgrade-for: the package first, then the applications '
    'depending on it (pubspec or lock), plain pub upgrade, exactly the '
    'changed tracked locks listed, the library lock never [2026-12-24]',
    () async {
      final log = await upgradeSetup();
      final r = await locks(['--upgrade-for', 'code/sub/mylib']);
      expect(r.exit, 0, reason: miscAll(r));
      final calls = File(log).readAsLinesSync();
      final order = [
        for (final c in calls) p.relative(c.split('|').first, from: sub),
      ];
      expect(order, ['mylib', 'app1', 'app2']);
      expect({for (final c in calls) c.split('|')[1]}, {'pub upgrade'});
      final listed = [
        for (final l in r.out.split('\n'))
          if (l.startsWith('LOCK ')) l,
      ];
      expect(listed, [
        'LOCK code/sub\tapp1/pubspec.lock',
        'LOCK code/sub\tapp2/pubspec.lock',
      ]);
      expect(
        File(p.join(sub, 'mylib/pubspec.lock')).readAsStringSync(),
        contains('upgraded'),
      );
      expect(r.out, isNot(contains('mylib/pubspec.lock')));
      File(log).writeAsStringSync('');
      File(p.join(sub, 'app1/.current')).writeAsStringSync('');
      final again = await locks(['--upgrade-for', p.join(sub, 'mylib')]);
      expect(again.exit, 0);
      expect(
        [
          for (final l in again.out.split('\n'))
            if (l.startsWith('LOCK ')) l,
        ],
        ['LOCK code/sub\tapp2/pubspec.lock'],
        reason: 'an unchanged lock is not listed; an absolute path works',
      );
      File(p.join(sub, 'app1/.current')).deleteSync();
      File(log).writeAsStringSync('');
      final dry = await locks(['--upgrade-for', 'code/sub/mylib', '--dry-run']);
      expect(dry.exit, 0);
      expect(File(log).readAsStringSync(), isEmpty);
      expect(dry.out, contains('would upgrade  code/sub/app2'));
      final none = await locks(['--upgrade-for', 'code/sub/nothing_here']);
      expect(none.exit, 2);
      expect(none.err, contains('needs a Dart package folder'));
    },
    skip: codeSkip,
  );

  test('BK-MSK-15: guard: refused in a …_wsnew root without its own '
      'GIT_CONFIG_GLOBAL (exit 2) [2026-12-24]', () async {
    final moved = rel('T_wsnew/ws');
    Directory(rel('T_wsnew')).createSync(recursive: true);
    Process.runSync('cp', ['-R', wsRoot, rel('T_wsnew')]);
    final r = await locks(['--check'], root: moved);
    expect(r.exit, 2, reason: miscAll(r));
    expect(r.err, contains('test tree'));
  }, skip: codeSkip);

  test('BK-MSK-16: setup: without .tom/fleet.yaml it stops with the setup '
      'line (exit 2), not "could not read repos.yaml" [2026-12-24]', () async {
    Directory(rel('nosetup')).createSync();
    Process.runSync('cp', ['-R', wsRoot, rel('nosetup')]);
    final root = rel('nosetup/ws');
    File(p.join(root, '.tom/fleet.yaml')).deleteSync();
    File(p.join(root, '.tom/machine_id')).deleteSync();
    final r = await locks(['--check'], root: root);
    expect(r.exit, 2);
    expect(
      r.err,
      contains('.tom/fleet.yaml is missing - run /tom_setup_workspace'),
    );
    expect(miscAll(r), isNot(contains('could not read repos.yaml')));
  }, skip: codeSkip);

  test('BK-MSK-17: the differences to :locks are listed [2026-12-24]', () {
    expect(skillAppLocksDifferences, hasLength(greaterThanOrEqualTo(8)));
    expect(skillAppLocksLastLine('a\n  b  \n\n', 1), '  b  ');
    expect(skillAppLocksLastLine('\n', 3), '3');
    expect(skillAppLocksXternal('/x/tom_ai/xternal/fk'), isTrue);
    expect(skillAppLocksXternal('/x/tom_ai/xternalx'), isFalse);
  });

  group('parity with tom_app_locks.sh', () {
    final skip =
        codeSkip ?? (codeScriptsRun ? null : 'python3 with PyYAML needed');

    test('BK-MSK-18: --check (red and green), --enforce and --upgrade-for '
        "--dry-run print the script's lines [2026-12-24]", () async {
      final s1 = script(['--check']);
      final c1 = await locks(['--check']);
      expect('${c1.exit}${c1.out}', '${s1.exit}${s1.out}');
      await trackLocks();
      enforceStubs();
      final s2 = script(['--check']);
      final c2 = await locks(['--check']);
      expect('${c2.exit}${c2.out}', '${s2.exit}${s2.out}');
      final s3 = script(['--enforce']);
      final c3 = await locks(['--enforce']);
      expect('${c3.exit}${c3.out}', '${s3.exit}${s3.out}');
      await upgradeSetup();
      final s4 = script(['--upgrade-for', 'code/sub/mylib', '--dry-run']);
      final c4 = await locks(['--upgrade-for', 'code/sub/mylib', '--dry-run']);
      expect('${c4.exit}${c4.out}', '${s4.exit}${s4.out}');
    }, skip: skip);

    test('BK-MSK-19: --apply on two copies of the tree prints the same and '
        'writes the same [2026-12-24]', () async {
      Directory(rel('copy')).createSync();
      Process.runSync('cp', ['-R', wsRoot, rel('copy')]);
      final other = rel('copy/ws');
      final s = script(['--apply'], root: other);
      final c = await locks(['--apply']);
      expect('${c.exit}${c.out}', '${s.exit}${s.out}');
      for (final f in ['tool/.gitignore', 'app/.gitignore']) {
        expect(
          File(p.join(sub, f)).readAsStringSync(),
          File(p.join(other, 'code/sub', f)).readAsStringSync(),
        );
      }
      final s2 = script([
        '--upgrade-for',
        'code/sub/nothing_here',
      ], root: other);
      final c2 = await locks(['--upgrade-for', 'code/sub/nothing_here']);
      expect('${c2.exit}${c2.err}', '${s2.exit}${s2.err}');
    }, skip: skip);
  });
}
