/// `buildkit :skill-push-binaries` without `--json` (build_tom 04_wst2), the
/// port of `tom_push_binaries`: the push side of
/// `fleet_fx_push_binaries_per_platform_test.dart` (cases 1 disjoint, 2 same platform,
/// 3 unpushed, 4 dry run, 5 replaced history, 6 commit message, 9 a rebase
/// that cannot start, 10 a rebase that starts late), a missing clone, a
/// repos.yaml without the binaries entry and the setup refusal, each on a
/// fresh sandbox of two host roots sharing one bare origin; where the script
/// runs here, both streams are compared byte for byte with the command's on
/// a twin sandbox (SHAs, dates and the sandbox path normalised).
///
/// Test IDs: BK-PBS-1..18 (16-18: tom_binaries keeps one commit, al_the_bear
/// diskcare3).
@TestOn('vm')
@Timeout(Duration(minutes: 4))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/binaries/binaries_executors.dart';
import 'package:tom_build_kit/src/v2/binaries/binaries_push.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';

import 'helpers/skill_misc_fixture.dart';

const binRel = 'bin/tom_binaries';

/// One sandbox: a bare origin seeded with three platform folders and two
/// host roots (`fresh_fleet`), each with its clone.
class PbsSandbox {
  PbsSandbox() {
    dir = Directory(
      Directory.systemTemp.createTempSync('bk_pbs_').resolveSymbolicLinksSync(),
    );
    final config = File(p.join(dir.path, 'gitconfig'))
      ..writeAsStringSync(
        '[user]\n\tname = fixture\n\temail = fixture@local\n'
        '[init]\n\tdefaultBranch = main\n[protocol "file"]\n\tallow = always\n',
      );
    env = {
      ...Platform.environment,
      'GIT_CONFIG_GLOBAL': config.path,
      'GIT_CONFIG_NOSYSTEM': '1',
    }..remove('TOM_REPOS_HOST');
    _freshFleet();
  }

  late final Directory dir;
  late final Map<String, String> env;

  String get origin => p.join(dir.path, 'origin.git');
  String ws(String h) => p.join(dir.path, 'ws_$h');
  String bin(String h) => p.join(ws(h), binRel);

  void git(String at, List<String> args) => miscGit(env, at, args);
  String out(String at, List<String> args) => miscGitOut(env, at, args);

  /// `on_origin <path>`.
  String onOrigin(String path) =>
      out(dir.path, ['--git-dir', origin, 'show', 'main:$path']);

  String originHead() =>
      out(dir.path, ['--git-dir', origin, 'rev-parse', 'main']);

  bool originContains(String commit) =>
      miscGit(env, dir.path, [
        '--git-dir',
        origin,
        'merge-base',
        '--is-ancestor',
        commit,
        'main',
      ], check: false).exitCode ==
      0;

  void _freshFleet() {
    git(dir.path, ['init', '-q', '--bare', '-b', 'main', origin]);
    final seed = p.join(dir.path, 'seed');
    git(dir.path, ['init', '-q', '-b', 'main', seed]);
    write(p.join(seed, 'tom/darwin-arm64/tool'), 'darwin-v1\n');
    write(p.join(seed, 'tom/win32-x64/tool.exe'), 'win-v1\n');
    write(p.join(seed, 'tom/linux-x64/tool'), 'linux-v1\n');
    git(seed, ['add', '-A']);
    git(seed, ['commit', '-qm', 'seed']);
    git(seed, ['push', '-q', origin, 'main']);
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
        'version: 1\nroot: {url: git@example.invalid:fixture/root.git, '
        'branch: main}\nrepos:\n  - {path: $binRel, url: '
        'git@example.invalid:fixture/bin.git, kind: binaries, branch: main}\n',
      );
      git(dir.path, ['clone', '-q', origin, bin(h)]);
      git(bin(h), ['config', 'user.email', '$h@fixture']);
      git(bin(h), ['config', 'user.name', 'host $h']);
    }
  }

  /// Host [h]'s clone made again at depth 1, as `tom_clone` makes it
  /// (`file://`: a local path ignores `--depth`); origin stays the path.
  void shallowClone(String h) {
    Directory(bin(h)).deleteSync(recursive: true);
    git(dir.path, ['clone', '-q', '--depth', '1', 'file://$origin', bin(h)]);
    git(bin(h), ['remote', 'set-url', 'origin', origin]);
    git(bin(h), ['config', 'user.email', '$h@fixture']);
    git(bin(h), ['config', 'user.name', 'host $h']);
  }

  /// The commits host [h]'s clone holds.
  int commits(String h) =>
      int.parse(out(bin(h), ['rev-list', '--count', 'HEAD']));

  /// Whether host [h]'s clone is shallow.
  bool isShallow(String h) =>
      out(bin(h), ['rev-parse', '--is-shallow-repository']) == 'true';

  /// A host's build of [path] (`echo <text> > "$(bin h)/<path>"`).
  void build(String h, String path, String text) =>
      write(p.join(bin(h), path), '$text\n');

  /// Origin recreated with one fresh commit.
  void replaceOrigin() {
    final fresh = p.join(dir.path, 'fresh');
    git(dir.path, ['init', '-q', '-b', 'main', fresh]);
    write(p.join(fresh, 'tom/darwin-arm64/tool'), 'darwin-fresh\n');
    git(fresh, ['add', '-A']);
    git(fresh, ['commit', '-qm', 'fresh history']);
    git(fresh, ['push', '-q', '--force', origin, 'main']);
  }

  /// `block_rebase <host> <times|always>`: a pre-rebase hook that refuses.
  void blockRebase(String h, String times) {
    final hooks = p.join(bin(h), '.git', 'hooks');
    final always = times == 'always'
        ? 'echo "fixture: tom/win32-x64/tool.exe is held open by another '
              'program" >&2\nexit 1\n'
        : '[ \$n -le $times ] && { echo "fixture: tool.exe held open (try '
              '\$n)" >&2; exit 1; }\nexit 0\n';
    miscStub(
      hooks,
      'pre-rebase',
      '#!/bin/sh\nn=\$(cat "$hooks/count" 2>/dev/null || echo 0); '
          'n=\$((n+1)); echo \$n > "$hooks/count"\n$always',
    );
    git(bin(h), ['config', 'core.hooksPath', hooks]);
  }

  Map<String, String> _env(String h, Map<String, String> extra) => {
    ...env,
    'TOM_WS_ROOT': ws(h),
    ...extra,
  };

  /// The command on host [h].
  Future<MiscRun> push(
    String h, [
    List<String> args = const ['--quiet'],
    Map<String, String> extra = const {},
  ]) async {
    final o = StringBuffer();
    final e = StringBuffer();
    final cli = CliArgParser(toolDefinition: buildkitTool)
        .parse(['-R', ws(h), ':skill-push-binaries', ...args]);
    expect(cli.argumentErrors, isEmpty);
    final r = await SkillPushBinariesExecutor(
      out: o,
      err: e,
      environment: _env(h, extra),
    ).executeWithoutTraversal(cli);
    return (exit: r.exitCode, out: '$o', err: '$e');
  }

  /// The script on host [h].
  MiscRun script(
    String h, [
    List<String> args = const ['--quiet'],
    Map<String, String> extra = const {},
  ]) => runMiscScript(_env(h, extra), 'tom_push_binaries', args, cwd: ws(h));

  /// [text] with this sandbox's path, SHAs and dates normalised.
  String normalise(String text) => text
      .replaceAll(dir.path, '<SB>')
      .replaceAll(RegExp(r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ'), '<DATE>')
      .replaceAll(RegExp(r'\b[0-9a-f]{7,40}\b'), '<SHA>');

  void delete() => dir.deleteSync(recursive: true);
}

late PbsSandbox sb;

/// The script and the command on twin fresh sandboxes after the same
/// [prepare]: both streams and the exit code equal once normalised.
Future<void> expectParity(
  void Function(PbsSandbox s) prepare,
  String host, [
  List<String> args = const ['--quiet'],
  Map<String, String> extra = const {},
]) async {
  final one = PbsSandbox();
  final twin = PbsSandbox();
  try {
    prepare(one);
    prepare(twin);
    final s = one.script(host, args, extra);
    final c = await twin.push(host, args, extra);
    expect(c.exit, s.exit, reason: '${miscAll(s)}\n---\n${miscAll(c)}');
    expect(twin.normalise(c.out), one.normalise(s.out));
    expect(twin.normalise(c.err), one.normalise(s.err));
  } finally {
    one.delete();
    twin.delete();
  }
}

void main() {
  setUp(() {
    if (codeSkip == null) sb = PbsSandbox();
  });
  tearDown(() {
    if (codeSkip == null) sb.delete();
  });

  test('BK-PBS-1: disjoint platforms: both on origin, A\'s commit kept, no '
      'force (case 1) [2026-12-24]', () async {
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-v2');
    expect((await sb.push('A')).exit, 0);
    final aHead = sb.originHead();
    sb.build('B', 'tom/win32-x64/tool.exe', 'win-v2');
    final r = await sb.push('B');
    expect(r.exit, 0, reason: miscAll(r));
    expect(sb.onOrigin('tom/darwin-arm64/tool'), 'darwin-v2');
    expect(sb.onOrigin('tom/win32-x64/tool.exe'), 'win-v2');
    expect(sb.originContains(aHead), isTrue);
    expect(r.out, contains('[step] tom_push_binaries: ok — pushed'));
  }, skip: codeSkip);

  test(
    'BK-PBS-16: latest only (al_the_bear diskcare3): a full clone keeps '
    'one commit after its push; a depth-1 clone pushes after another '
    "host's push - rebased, no force - and keeps one commit [2026-12-30]",
    () async {
      for (final v in ['1', '2']) {
        sb.build('A', 'tom/darwin-arm64/tool', 'darwin-p$v');
        expect((await sb.push('A')).exit, 0);
      }
      expect(sb.commits('A'), 1);
      expect(sb.isShallow('A'), isTrue);
      sb.shallowClone('B');
      sb.build('A', 'tom/darwin-arm64/tool', 'darwin-s');
      expect((await sb.push('A')).exit, 0);
      final aHead = sb.originHead();
      sb.build('B', 'tom/win32-x64/tool.exe', 'win-s');
      final r = await sb.push('B');
      expect(r.exit, 0, reason: miscAll(r));
      expect(sb.onOrigin('tom/darwin-arm64/tool'), 'darwin-s');
      expect(sb.onOrigin('tom/win32-x64/tool.exe'), 'win-s');
      expect(sb.originContains(aHead), isTrue);
      expect(sb.commits('B'), 1);
      expect(sb.isShallow('B'), isTrue);
    },
    skip: codeSkip,
  );

  test('BK-PBS-17: --json reports the trim; a push that fails keeps the '
      'build committed in the clone [2026-12-30]', () async {
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-j');
    final r = await sb.push('A', const ['--json']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(r.out, contains('only the pushed commit kept on disk'));
    expect(sb.commits('A'), 1);
    sb.shallowClone('B');
    sb.blockRebase('B', 'always');
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-k');
    expect((await sb.push('A')).exit, 0);
    sb.build('B', 'tom/win32-x64/tool.exe', 'win-k');
    final f = await sb.push(
      'B',
      const ['--quiet'],
      const {'TOM_BIN_REBASE_TRIES': '1', 'TOM_BIN_REBASE_WAIT': '0'},
    );
    expect(f.exit, 1, reason: miscAll(f));
    expect(
      sb.out(sb.bin('B'), ['show', 'HEAD:tom/win32-x64/tool.exe']),
      'win-k',
    );
  }, skip: codeSkip);

  test('BK-PBS-2: the same platform on both hosts: the later build wins for '
      'it only, the others kept, no force (case 2) [2026-12-24]', () async {
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-A');
    sb.build('A', 'tom/linux-x64/tool', 'linux-A');
    expect((await sb.push('A')).exit, 0);
    final aHead = sb.originHead();
    sb.build('B', 'tom/darwin-arm64/tool', 'darwin-B');
    final r = await sb.push('B');
    expect(r.exit, 0, reason: miscAll(r));
    expect(sb.onOrigin('tom/darwin-arm64/tool'), 'darwin-B');
    expect(sb.onOrigin('tom/linux-x64/tool'), 'linux-A');
    expect(sb.onOrigin('tom/win32-x64/tool.exe'), 'win-v1');
    expect(sb.originContains(aHead), isTrue);
    expect(
      r.err,
      contains(
        '[warn]   same platform built elsewhere too - this build wins for: '
        'tom/darwin-arm64/tool',
      ),
    );
  }, skip: codeSkip);

  test('BK-PBS-3: an unpushed commit on a clean tree while behind: rebased '
      'and pushed (case 3) [2026-12-24]', () async {
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-v3');
    await sb.push('A');
    sb.build('B', 'tom/win32-x64/tool.exe', 'win-v3');
    sb.git(sb.bin('B'), ['add', '-A']);
    sb.git(sb.bin('B'), ['commit', '-qm', 'unpushed win build']);
    final r = await sb.push('B', const []);
    expect(r.exit, 0, reason: miscAll(r));
    expect(sb.onOrigin('tom/darwin-arm64/tool'), 'darwin-v3');
    expect(sb.onOrigin('tom/win32-x64/tool.exe'), 'win-v3');
    expect(
      r.out,
      contains(
        '[info] tom_push_binaries: tom_binaries: clean working tree, but '
        'unpushed commits exist',
      ),
    );
    expect(
      r.out,
      contains(
        '[info] tom_push_binaries: 1 commit(s) on origin (other platforms) - '
        'rebasing this build onto them',
      ),
    );
  }, skip: codeSkip);

  test('BK-PBS-4: --dry-run leaves origin and the clone untouched and logs '
      'the commands (case 4) [2026-12-24]', () async {
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-v4');
    await sb.push('A');
    final beforeOrigin = sb.originHead();
    final beforeB = sb.out(sb.bin('B'), ['rev-parse', 'HEAD']);
    sb.build('B', 'tom/win32-x64/tool.exe', 'win-v4');
    final r = await sb.push('B', ['--dry-run']);
    expect(r.exit, 0, reason: miscAll(r));
    expect(sb.originHead(), beforeOrigin);
    expect(sb.out(sb.bin('B'), ['rev-parse', 'HEAD']), beforeB);
    final b = sb.bin('B');
    expect(r.out, contains('[info] DRY-RUN: git -C $b add -A'));
    expect(
      r.out,
      contains(
        RegExp(
          r'\[info\] DRY-RUN: git -C \S+ commit -m chore: refresh binaries '
          r'\(other files\) at \d{4}-',
        ),
      ),
    );
    expect(r.out, contains('[info] DRY-RUN: git -C $b fetch -q origin main'));
    expect(r.out, contains('[info] DRY-RUN: git -C $b push origin main'));
    expect(r.out, contains('[step] tom_push_binaries: ok — pushed'));
  }, skip: codeSkip);

  test('BK-PBS-5: replaced history: an old clone is refused, origin keeps '
      'its fresh commit (case 5) [2026-12-24]', () async {
    sb.replaceOrigin();
    final fresh = sb.originHead();
    sb.build('B', 'tom/win32-x64/tool.exe', 'win-old-clone');
    final r = await sb.push('B');
    expect(r.exit, 1, reason: miscAll(r));
    expect(sb.originHead(), fresh);
    expect(r.err, contains('unrelated to origin'));
    expect(r.err, contains('clone it fresh'));
    expect(
      r.err,
      contains(
        "[err]    nothing pushed; rebuild this platform's binaries in the "
        'fresh clone and push from there',
      ),
    );
    expect(
      r.out,
      contains(
        '[step] tom_push_binaries: FAIL (exit=1) — see '
        'above',
      ),
    );
  }, skip: codeSkip);

  test('BK-PBS-6: the commit message names the platform, not the host '
      '(case 6) [2026-12-24]', () async {
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-v6');
    expect((await sb.push('A')).exit, 0);
    final subject = sb.out(sb.dir.path, [
      '--git-dir',
      sb.origin,
      'log',
      '-1',
      '--format=%s',
      'main',
    ]);
    expect(
      subject,
      matches(
        RegExp(
          r'^chore: refresh binaries \(darwin-arm64\) at '
          r'\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$',
        ),
      ),
    );
    expect(subject, isNot(contains(Platform.localHostname.split('.').first)));
  }, skip: codeSkip);

  test('BK-PBS-7: a rebase git refuses before it starts fails with git\'s '
      'reason after the retries, no rejected push, origin unchanged '
      '(case 9) [2026-12-24]', () async {
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-v9');
    await sb.push('A');
    final before = sb.originHead();
    sb.blockRebase('B', 'always');
    sb.build('B', 'tom/win32-x64/tool.exe', 'win-v9');
    final r = await sb.push(
      'B',
      const ['--quiet'],
      const {'TOM_BIN_REBASE_TRIES': '3', 'TOM_BIN_REBASE_WAIT': '0'},
    );
    expect(r.exit, 1, reason: miscAll(r));
    expect(sb.originHead(), before);
    expect(r.err, contains('could not start (3 tries)'));
    expect(r.err, contains('is held open by another program'));
    expect(r.err, contains('try 2/3 in 0s'));
    expect(r.err, isNot(contains('push still rejected')));
  }, skip: codeSkip);

  test('BK-PBS-8: a rebase that starts on the third try: retried, rebased '
      'and pushed (case 10) [2026-12-24]', () async {
    sb.build('A', 'tom/darwin-arm64/tool', 'darwin-v10');
    await sb.push('A');
    sb.blockRebase('B', '2');
    sb.build('B', 'tom/win32-x64/tool.exe', 'win-v10');
    final waits = <double>[];
    final o = StringBuffer();
    final e = StringBuffer();
    final cli = CliArgParser(toolDefinition: buildkitTool)
        .parse(['-R', sb.ws('B'), ':skill-push-binaries', '--quiet']);
    final r = await SkillPushBinariesExecutor(
      out: o,
      err: e,
      environment: {
        ...sb.env,
        'TOM_WS_ROOT': sb.ws('B'),
        'TOM_BIN_REBASE_TRIES': '5',
        'TOM_BIN_REBASE_WAIT': '7',
      },
      sleep: (s) async => waits.add(s),
    ).executeWithoutTraversal(cli);
    expect(r.exitCode, 0, reason: '$o$e');
    expect(sb.onOrigin('tom/win32-x64/tool.exe'), 'win-v10');
    expect(sb.onOrigin('tom/darwin-arm64/tool'), 'darwin-v10');
    expect('$e', contains('try 2/5 in 7s'));
    expect('$e', contains('(fixture: tool.exe held open (try 1))'));
    expect(waits, [7, 7]);
  }, skip: codeSkip);

  test('BK-PBS-9: a clean tree without unpushed commits is a no-op; a '
      'missing clone is skipped [2026-12-24]', () async {
    var r = await sb.push('A', const []);
    expect(r.exit, 0);
    expect(
      r.out,
      contains(
        '[info] tom_push_binaries: tom_binaries: clean + no unpushed commits '
        '— no-op',
      ),
    );
    expect(r.out, contains('[step] tom_push_binaries: ok — no-op'));
    Directory(sb.bin('B')).deleteSync(recursive: true);
    r = await sb.push('B', const []);
    expect(r.exit, 0);
    expect(
      r.out,
      '[info] tom_push_binaries: no clone at ${sb.bin('B')} — skipping\n'
      '[step] tom_push_binaries: ok — skipped (not cloned)\n',
    );
  }, skip: codeSkip);

  test('BK-PBS-10: without the fleet setup exit 2; without the binaries '
      'entry exit 1, no step line [2026-12-24]', () async {
    write(
      p.join(sb.ws('A'), 'repos.yaml'),
      'version: 1\nroot: {url: git@example.invalid:fixture/root.git, '
      'branch: main}\nrepos: []\n',
    );
    var r = await sb.push('A', const []);
    expect(r.exit, 1);
    expect(r.out, isEmpty);
    expect(
      r.err,
      '[err]  tom_binaries_path: ${sb.ws('A')}/repos.yaml has no '
      '`kind: binaries` entry for this machine\n',
    );
    File(p.join(sb.ws('B'), '.tom/fleet.yaml')).deleteSync();
    File(p.join(sb.ws('B'), '.tom/machine_id')).deleteSync();
    r = await sb.push('B', const []);
    expect(r.exit, 2);
    expect(
      r.err,
      contains('.tom/fleet.yaml is missing - run /tom_setup_workspace'),
    );
  }, skip: codeSkip);

  test('BK-PBS-11: the platforms of a commit (awk + sort -u + paste) '
      '[2026-12-24]', () {
    expect(skillPushBinariesPlatforms(''), '');
    expect(skillPushBinariesPlatforms('README.md\nall/x'), '');
    expect(
      skillPushBinariesPlatforms(
        'tom/win32-x64/a.exe\ntom/darwin-arm64/a\ntom/win32-x64/b.exe\n'
        'sqlite_vec/linux-x64/vec0.so\nother/linux-arm64/x',
      ),
      'darwin-arm64,linux-x64,win32-x64',
    );
    expect(skillPushBinariesPlatforms('tom/VERSION\n'), 'VERSION');
    expect(skillPushBinariesPlatforms('tom\ntom/x/y'), ',x');
  });

  group('parity with tom_push_binaries.sh', () {
    final skip =
        codeSkip ?? (codeScriptsRun ? null : 'bash, python3 with PyYAML');

    test('BK-PBS-12: a first push, a rebased push and a same-platform push '
        '(cases 1, 2, 6) [2026-12-24]', () async {
      await expectParity(
        (s) {
          s.build('A', 'tom/darwin-arm64/tool', 'darwin-v2');
        },
        'A',
        const [],
      );
      await expectParity(
        (s) {
          s.build('A', 'tom/darwin-arm64/tool', 'darwin-A');
          s.build('A', 'tom/linux-x64/tool', 'linux-A');
          s.git(s.bin('A'), ['add', '-A']);
          s.git(s.bin('A'), ['commit', '-qm', 'A']);
          s.git(s.bin('A'), ['push', '-q', 'origin', 'main']);
          s.build('B', 'tom/darwin-arm64/tool', 'darwin-B');
          s.build('B', 'tom/win32-x64/tool.exe', 'win-B');
        },
        'B',
        const [],
      );
    }, skip: skip);

    test('BK-PBS-13: an unpushed commit, a no-op, a missing clone and the '
        'dry run (cases 3, 4) [2026-12-24]', () async {
      void behind(PbsSandbox s) {
        s.build('A', 'tom/darwin-arm64/tool', 'darwin-v3');
        s.git(s.bin('A'), ['commit', '-qam', 'A']);
        s.git(s.bin('A'), ['push', '-q', 'origin', 'main']);
      }

      await expectParity(
        (s) {
          behind(s);
          s.build('B', 'tom/win32-x64/tool.exe', 'win-v3');
          s.git(s.bin('B'), ['add', '-A']);
          s.git(s.bin('B'), ['commit', '-qm', 'unpushed']);
        },
        'B',
        const [],
      );
      await expectParity((_) {}, 'A', const []);
      await expectParity(
        (s) {
          s.build('A', 'tom/darwin-arm64/tool', 'darwin-v4');
        },
        'A',
        const ['--dry-run'],
      );
      await expectParity(
        (s) {
          final d = Directory(s.bin('B'));
          if (d.existsSync()) d.deleteSync(recursive: true);
        },
        'B',
        const [],
      );
    }, skip: skip);

    test(
      'BK-PBS-18: a depth-1 clone that pushes after another host: the '
      'script and the command print the same and both trim [2026-12-30]',
      () async {
        await expectParity(
          (s) {
            s.shallowClone('B');
            s.build('A', 'tom/darwin-arm64/tool', 'darwin-d');
            s.git(s.bin('A'), ['commit', '-qam', 'A']);
            s.git(s.bin('A'), ['push', '-q', 'origin', 'main']);
            s.build('B', 'tom/win32-x64/tool.exe', 'win-d');
          },
          'B',
          const [],
        );
      },
      skip: skip,
    );

    test('BK-PBS-14: the refusals: replaced history, no binaries entry, no '
        'fleet setup (case 5) [2026-12-24]', () async {
      await expectParity((s) {
        s.replaceOrigin();
        s.build('B', 'tom/win32-x64/tool.exe', 'win-old-clone');
      }, 'B');
      await expectParity(
        (s) {
          write(
            p.join(s.ws('A'), 'repos.yaml'),
            'version: 1\nroot: {url: git@example.invalid:fixture/root.git, '
            'branch: main}\nrepos: []\n',
          );
        },
        'A',
        const [],
      );
      await expectParity(
        (s) {
          File(p.join(s.ws('B'), '.tom/fleet.yaml')).deleteSync();
          File(p.join(s.ws('B'), '.tom/machine_id')).deleteSync();
        },
        'B',
        const [],
      );
    }, skip: skip);

    test('BK-PBS-15: a rebase that cannot start, and one that starts late '
        '(cases 9, 10) [2026-12-24]', () async {
      void behind(PbsSandbox s) {
        s.build('A', 'tom/darwin-arm64/tool', 'darwin-v9');
        s.git(s.bin('A'), ['commit', '-qam', 'A']);
        s.git(s.bin('A'), ['push', '-q', 'origin', 'main']);
        s.build('B', 'tom/win32-x64/tool.exe', 'win-v9');
      }

      await expectParity(
        (s) {
          behind(s);
          s.blockRebase('B', 'always');
        },
        'B',
        const [],
        const {'TOM_BIN_REBASE_TRIES': '3', 'TOM_BIN_REBASE_WAIT': '0'},
      );
      await expectParity(
        (s) {
          behind(s);
          s.blockRebase('B', '2');
        },
        'B',
        const [],
        const {'TOM_BIN_REBASE_TRIES': '5', 'TOM_BIN_REBASE_WAIT': '0'},
      );
    }, skip: skip);
  });
}
