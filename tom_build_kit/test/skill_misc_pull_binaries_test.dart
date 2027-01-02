/// `buildkit :skill-pull-binaries` (build_tom 04_wst2), the port of
/// `tom_pull_binaries`: the pull side of `fleet_fx_push_binaries_per_platform_test.dart`
/// (cases 7 replaced history, 8 same history, 11 an unpushed build), a
/// missing clone, the dry run and the setup refusal, each on a fresh
/// sandbox of two host roots sharing one bare origin; where the script runs
/// here, its log lines are compared with the command's on the same tree.
///
/// Test IDs: BK-MSK-1..8, 85..86 (tom_binaries keeps one commit, al_the_bear
/// diskcare3).
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/skill_misc_fixture.dart';

late Directory sandbox;
late Map<String, String> env;
late String origin;
const binRel = 'bin/tom_binaries';

String ws(String h) => p.join(sandbox.path, 'ws_$h');
String bin(String h) => p.join(ws(h), binRel);
String g(String dir, List<String> args) => miscGitOut(env, dir, args);

/// `fresh_fleet`: a bare origin with three platform folders, two hosts.
void freshFleet() {
  origin = p.join(sandbox.path, 'origin.git');
  miscGit(env, sandbox.path, ['init', '-q', '--bare', '-b', 'main', origin]);
  final seed = p.join(sandbox.path, 'seed');
  miscGit(env, sandbox.path, ['init', '-q', '-b', 'main', seed]);
  write(p.join(seed, 'tom/darwin-arm64/tool'), 'darwin-v1\n');
  write(p.join(seed, 'tom/win32-x64/tool.exe'), 'win-v1\n');
  write(p.join(seed, 'tom/linux-x64/tool'), 'linux-v1\n');
  miscGit(env, seed, ['add', '-A']);
  miscGit(env, seed, ['commit', '-qm', 'seed']);
  miscGit(env, seed, ['push', '-q', origin, 'main']);
  for (final h in ['A', 'B']) {
    final w = ws(h);
    write(p.join(w, '.tom/tom_root.yaml'), 'version: 1\n');
    write(p.join(w, '.tom/machine_id'), 'host$h\n');
    write(
      p.join(w, '.tom/fleet.yaml'),
      '# A fixture fleet (fixture_setup.sh).\nversion: 1\ndriver: host$h\n'
      'hosts:\n  - id: host$h\n    hostnames: ["fixture-host$h"]\n'
      '    root: "$w"\n    shell: bash\n    ai: true\n',
    );
    write(
      p.join(w, 'repos.yaml'),
      'version: 1\nroot: {url: git@example.invalid:fixture/root.git, branch: main}\n'
      'repos:\n  - {path: $binRel, url: git@example.invalid:fixture/bin.git, '
      'kind: binaries, branch: main}\n',
    );
    miscGit(env, sandbox.path, ['clone', '-q', origin, bin(h)]);
  }
}

/// A's darwin build pushed to origin.
void pushA(String content) {
  write(p.join(bin('A'), 'tom/darwin-arm64/tool'), '$content\n');
  miscGit(env, bin('A'), ['commit', '-qam', 'darwin build']);
  miscGit(env, bin('A'), ['push', '-q', 'origin', 'HEAD:main']);
}

/// Origin recreated with one fresh commit.
void replaceOrigin() {
  final fresh = p.join(sandbox.path, 'fresh');
  miscGit(env, sandbox.path, ['init', '-q', '-b', 'main', fresh]);
  write(p.join(fresh, 'tom/darwin-arm64/tool'), 'darwin-fresh\n');
  miscGit(env, fresh, ['add', '-A']);
  miscGit(env, fresh, ['commit', '-qm', 'fresh history']);
  miscGit(env, fresh, ['push', '-q', '--force', origin, 'main']);
}

Future<MiscRun> pull(String h, [List<String> extra = const []]) => runMisc(
  {...env, 'TOM_WS_ROOT': ws(h)},
  [':skill-pull-binaries', ...extra],
  root: ws(h),
);

MiscRun script(String h, [List<String> extra = const []]) => runMiscScript(
  {...env, 'TOM_WS_ROOT': ws(h)},
  'tom_pull_binaries',
  extra,
  cwd: ws(h),
);

/// The skill's own log lines (`[info]`, `[err] `, `[step]`, ...) of both
/// streams: git's progress output differs between a first and a second
/// fetch and is left out.
List<String> logLines(MiscRun r) => [
  for (final l in miscAll(r).split('\n'))
    if (l.startsWith('[') || l.startsWith('    ')) l,
];

void main() {
  setUp(() {
    if (codeSkip != null) return;
    sandbox = Directory(
      Directory.systemTemp
          .createTempSync('bk_msk_bin_')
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
    freshFleet();
  });
  tearDown(() {
    if (codeSkip == null) sandbox.deleteSync(recursive: true);
  });

  test('BK-MSK-1: pull, replaced history: refused, HEAD untouched, the '
      're-clone named (case 7) [2026-12-24]', () async {
    replaceOrigin();
    final old = g(bin('B'), ['rev-parse', 'HEAD']);
    final r = await pull('B', ['--quiet']);
    expect(r.exit, 1, reason: miscAll(r));
    expect(g(bin('B'), ['rev-parse', 'HEAD']), old);
    expect(r.err, contains('unrelated to origin'));
    expect(r.err, contains('clone it fresh'));
    expect(
      r.out,
      contains('[step] tom_pull_binaries: FAIL (exit=1) — see above'),
    );
  }, skip: codeSkip);

  test('BK-MSK-2: pull, same history: reset to origin/main (case 8) '
      '[2026-12-24]', () async {
    pushA('darwin-v8');
    final r = await pull('B', ['--quiet']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(
      g(bin('B'), ['rev-parse', 'HEAD']),
      g(origin, ['rev-parse', 'main']),
    );
    expect(r.out, contains('[step] tom_pull_binaries: ok — at origin'));
  }, skip: codeSkip);

  test(
    'BK-MSK-85: latest only (al_the_bear diskcare3): a pull converts a '
    'full clone to depth 1 with one commit, at origin; local tags and '
    "other remotes' branches go, the lease table ref stays [2026-12-30]",
    () async {
      miscGit(env, bin('B'), ['tag', 'old-release']);
      miscGit(env, bin('B'), [
        'update-ref',
        'refs/remotes/otherhost/main',
        'HEAD',
      ]);
      miscGit(env, bin('B'), [
        'update-ref',
        'refs/tom-leases-local/table',
        'HEAD',
      ]);
      pushA('darwin-c1');
      pushA('darwin-c2');
      final r = await pull('B', ['--quiet']);
      expect(r.exit, 0, reason: miscAll(r));
      expect(
        g(bin('B'), ['rev-parse', 'HEAD']),
        g(origin, ['rev-parse', 'main']),
      );
      expect(g(bin('B'), ['rev-list', '--count', 'HEAD']), '1');
      expect(g(bin('B'), ['rev-parse', '--is-shallow-repository']), 'true');
      expect(
        File(p.join(bin('B'), 'tom/darwin-arm64/tool')).readAsStringSync(),
        'darwin-c2\n',
      );
      expect(g(bin('B'), ['tag']), isEmpty);
      expect(g(bin('B'), ['for-each-ref', 'refs/remotes/otherhost']), isEmpty);
      expect(
        g(bin('B'), ['for-each-ref', 'refs/tom-leases-local']),
        isNotEmpty,
      );
    },
    skip: codeSkip,
  );

  test('BK-MSK-86: a depth-1 clone pulls what others pushed, keeps one '
      'commit and no unreachable objects; the script does the same '
      '[2026-12-30]', () async {
    for (final h in ['B']) {
      Directory(bin(h)).deleteSync(recursive: true);
      miscGit(env, sandbox.path, [
        'clone',
        '-q',
        '--depth',
        '1',
        'file://$origin',
        bin(h),
      ]);
      miscGit(env, bin(h), ['remote', 'set-url', 'origin', origin]);
    }
    pushA('darwin-d1');
    pushA('darwin-d2');
    final r = await pull('B', ['--quiet']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(g(bin('B'), ['rev-list', '--count', 'HEAD']), '1');
    final fsck = miscGit(env, bin('B'), [
      'fsck',
      '--unreachable',
      '--no-reflogs',
    ], check: false);
    expect('${fsck.stdout}', isNot(contains('unreachable')));
    pushA('darwin-d3');
    final s = script('B', ['--quiet']);
    expect(s.exit, 0, reason: miscAll(s));
    expect(g(bin('B'), ['rev-list', '--count', 'HEAD']), '1');
    expect(
      File(p.join(bin('B'), 'tom/darwin-arm64/tool')).readAsStringSync(),
      'darwin-d3\n',
    );
  }, skip: codeSkip);

  test('BK-MSK-3: pull, unpushed build: not reset, the commit kept and '
      'named (case 11) [2026-12-24]', () async {
    pushA('darwin-v11');
    write(p.join(bin('B'), 'tom/win32-x64/tool.exe'), 'win-v11\n');
    miscGit(env, bin('B'), ['add', '-A']);
    miscGit(env, bin('B'), ['commit', '-qm', 'a win build whose push failed']);
    final kept = g(bin('B'), ['rev-parse', 'HEAD']);
    final r = await pull('B', ['--quiet']);
    expect(r.exit, 1, reason: miscAll(r));
    expect(g(bin('B'), ['rev-parse', 'HEAD']), kept);
    expect(r.err, contains('not on origin - not reset'));
    expect(r.err, contains('tom_push_binaries'));
    expect(r.err, contains('    '));
  }, skip: codeSkip);

  test('BK-MSK-4: a missing clone is skipped, exit 0 [2026-12-24]', () async {
    Directory(bin('B')).deleteSync(recursive: true);
    final r = await pull('B');
    expect(r.exit, 0);
    expect(
      r.out,
      contains('[info] tom_pull_binaries: no clone at ${bin('B')} — skipping'),
    );
    expect(r.out, contains('ok — skipped (not cloned)'));
  }, skip: codeSkip);

  test('BK-MSK-5: --dry-run logs the fetch and the reset, changes nothing '
      '[2026-12-24]', () async {
    pushA('darwin-v5');
    final before = g(bin('B'), ['rev-parse', 'HEAD']);
    final r = await pull('B', ['--dry-run']);
    expect(r.exit, 0);
    expect(g(bin('B'), ['rev-parse', 'HEAD']), before);
    expect(r.out, contains('DRY-RUN: git -C ${bin('B')} fetch origin main'));
    expect(
      r.out,
      contains('DRY-RUN: git -C ${bin('B')} reset --hard origin/main'),
    );
  }, skip: codeSkip);

  test('BK-MSK-6: without .tom/fleet.yaml it stops with the setup line, '
      'exit 2 [2026-12-24]', () async {
    File(p.join(ws('B'), '.tom/fleet.yaml')).deleteSync();
    File(p.join(ws('B'), '.tom/machine_id')).deleteSync();
    final r = await pull('B');
    expect(r.exit, 2);
    expect(
      r.err,
      contains('.tom/fleet.yaml is missing - run /tom_setup_workspace'),
    );
  }, skip: codeSkip);

  group('parity with tom_pull_binaries.sh', () {
    test('BK-MSK-7: the refusals (unpushed, replaced history) print the '
        "script's log lines [2026-12-24]", () async {
      pushA('darwin-v7');
      write(p.join(bin('B'), 'tom/win32-x64/tool.exe'), 'win\n');
      miscGit(env, bin('B'), ['commit', '-qam', 'unpushed']);
      final s1 = script('B', ['--quiet']);
      final c1 = await pull('B', ['--quiet']);
      expect('${c1.exit}', '${s1.exit}');
      expect(logLines(c1), logLines(s1));
      replaceOrigin();
      final s2 = script('A');
      final c2 = await pull('A');
      expect('${c2.exit}', '${s2.exit}');
      expect(logLines(c2), logLines(s2));
    }, skip: codeSkip ?? (codeScriptsRun ? null : 'python3 with PyYAML'));

    test('BK-MSK-8: a pull, a dry run and a skipped clone print the '
        "script's log lines [2026-12-24]", () async {
      pushA('darwin-v8');
      final s1 = script('B');
      final c1 = await pull('B');
      expect('${c1.exit}', '${s1.exit}');
      expect(logLines(c1), logLines(s1));
      final s2 = script('B', ['--dry-run']);
      final c2 = await pull('B', ['--dry-run']);
      expect(logLines(c2), logLines(s2));
      Directory(bin('A')).deleteSync(recursive: true);
      final s3 = script('A');
      final c3 = await pull('A');
      expect('${c3.exit}', '${s3.exit}');
      expect(logLines(c3), logLines(s3));
    }, skip: codeSkip ?? (codeScriptsRun ? null : 'python3 with PyYAML'));
  });
}
