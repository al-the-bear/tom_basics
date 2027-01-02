/// The fleet fixture `test_worktrees.sh`, ported (al_the_bear 05a_wst1a2d):
/// the fleet skills live with the run worktrees of idea agent_collaboration
/// (`<root>/.worktrees/<run>/<repository path>`; the DONE WHEN of al_the_bear
/// collab_d-1, WL-9 (a), 11a_wslayout-1).
///
/// A two-host [SkillHosts] fleet (registry, stand-in ssh, the real tree's
/// buildkit on PATH). On host1 a run `r1` works in its own tree:
/// `.worktrees/r1` (a worktree of the root on run/r1) and
/// `.worktrees/r1/libs/lib` (a worktree of libs/lib on run/r1, with a commit
/// main does not have and an uncommitted wip_run.txt); `.worktrees/` is not
/// ignored by the root. The skills run in the shell file's order on the one
/// tree; after every skill that writes, the run tree is checked untouched.
///
/// Test IDs: BK-FXS-77..84.
@TestOn('posix')
// The skills run as processes, a fleet run over several hosts: slow on a
// loaded host.
@Timeout(Duration(minutes: 30))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fixture_paths.dart';
import 'helpers/fleet_fixture.dart';
import 'helpers/fleet_hosts.dart';

/// The real tree's buildkit with the `:skill-*` commands, or null.
final String? _realBuildkit = () {
  if (fleetSkills == null) return null;
  final r = Process.runSync(
    fixtureBash,
    [
      '-c',
      '. "\$1/repos_lib.sh"; tom_buildkit_bin',
      '_',
      fixturePath(fleetLib),
    ],
    environment: {'TOM_WS_ROOT': fixturePath(fleetRoot)},
  );
  final bk = '${r.stdout}'.trim();
  return r.exitCode == 0 && bk.isNotEmpty ? bk : null;
}();

void main() {
  final skip =
      fleetSkip ??
      (_realBuildkit == null
          ? 'no buildkit with :skill-* commands in this tree '
                '(run tom_pull_binaries)'
          : null);
  late SkillHosts hosts;
  late HermeticGit git;
  late String h1;
  late String wt;
  late String wl;
  late String runCommit;

  setUpAll(() async {
    if (skip != null) return;
    final scratch = FleetScratch.create('worktrees');
    git = HermeticGit.create(scratch);
    hosts = await SkillHosts.create(
      scratch,
      git,
      hosts: 2,
      row: (n, root) => (
        id: 'host$n',
        ssh: 'host$n@fixture',
        root: root,
        shell: 'bash',
        ai: true,
        build: true,
        platform: 'plat$n',
      ),
    );
    // Every host has a buildkit with the :skill-* commands (skillcmds2): the
    // stand-in hosts find the real tree's on their PATH.
    Link(p.join(hosts.bin, p.basename(_realBuildkit!)))
        .createSync(_realBuildkit!);
    for (var n = 1; n <= 2; n++) {
      final h = hosts.host(n);
      File(p.join(h, '.git', 'info', 'exclude'))
          .writeAsStringSync('/build_binaries.sh\n', mode: FileMode.append);
      // The build script a root has at the top of a repository; a stub the
      // dry run never runs.
      final b = File(p.join(h, 'build_binaries.sh'))
        ..writeAsStringSync('#!/usr/bin/env bash\nexit 0\n');
      makeExecutable(b.path);
    }
    h1 = hosts.host(1);
    wt = p.join(h1, '.worktrees', 'r1');
    wl = p.join(wt, 'libs', 'lib');
    git.git(h1, ['worktree', 'add', '-q', '-b', 'run/r1', wt]);
    git.git(p.join(h1, 'libs', 'lib'), [
      'worktree',
      'add',
      '-q',
      '-b',
      'run/r1',
      wl,
    ]);
    git.commitFile(
      wl,
      'run.txt',
      'run work',
      'run r1: committed on the run branch',
    );
    runCommit = git.head(wl);
    File(p.join(wl, 'wip_run.txt')).writeAsStringSync('in progress\n');
  });
  tearDownAll(FixtureShapes.dispose);

  Future<(int, String)> run1(String skill, [List<String> args = const []]) =>
      hosts.run(h1, skill, args);

  /// The run tree after a writing skill.
  void untouched() {
    final remotes = hosts.fleet;
    bool hasRef(String remote, String ref) =>
        git.git(remotes.remote(remote), [
          'rev-parse',
          '--verify',
          '--quiet',
          ref,
        ], check: false).exitCode ==
        0;
    expect(hasRef('lib', 'run/r1'), isFalse, reason: 'run/r1 on lib origin');
    expect(hasRef('root', 'run/r1'), isFalse, reason: 'run/r1 on root origin');
    expect(
      '${git.git(wl, ['status', '--porcelain', 'wip_run.txt']).stdout}',
      isNotEmpty,
      reason: 'the worktree\'s file is still uncommitted',
    );
    expect('${git.git(wl, ['rev-parse', 'run/r1']).stdout}'.trim(), runCommit);
    expect(
      git.git(p.join(h1, 'libs', 'lib'), [
        'merge-base',
        '--is-ancestor',
        runCommit,
        'main',
      ], check: false).exitCode,
      isNot(0),
      reason: 'the run commit reached main',
    );
    expect('${git.git(h1, ['ls-files', '.worktrees']).stdout}', isEmpty);
    expect(
      '${git.git(remotes.remote('root'), ['ls-tree', '-r', '--name-only', 'main']).stdout}'
          .split('\n')
          .where((l) => l.startsWith('.worktrees')),
      isEmpty,
    );
    expect(
      '${git.git(h1, ['worktree', 'list']).stdout}',
      contains('.worktrees/r1 '),
    );
    expect(
      '${git.git(p.join(h1, 'libs', 'lib'), ['worktree', 'list']).stdout}',
      contains('.worktrees/r1/libs/lib '),
    );
  }

  List<String> lines(String out, String pattern) =>
      out.split('\n').where((l) => RegExp(pattern).hasMatch(l)).toList();

  test(
    'BK-FXS-77: dirty_work - tom_dirty_work --scan exits 0 and reports the '
    'worktree\'s uncommitted file, no UNKNOWN repository for the worktrees '
    '[2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await run1('tom_dirty_work', ['--scan']);
      expect(rc, 0, reason: out);
      expect(
        lines(out, '^DIRTY').where(
          (l) =>
              l.contains('.worktrees/r1/libs/lib') && l.contains('wip_run.txt'),
        ),
        isNotEmpty,
        reason: out,
      );
      expect(
        lines(out, '^UNKNOWN').where((l) => l.contains('worktrees')),
        isEmpty,
      );
    },
  );

  test(
    'BK-FXS-78: reconcile - a lone run asks first (3) because of the '
    'worktree\'s work; --dirty=hold exits 0 with no unknown repository; the '
    'run tree untouched [2027-01-02]',
    skip: skip,
    () async {
      var (rc, out) = await run1('tom_reconcile_code');
      expect(rc, 3, reason: out);
      expect(out, contains('TOM_DIRTY_DECISION_DOC='));
      (rc, out) = await run1('tom_reconcile_code', ['--dirty=hold']);
      expect(rc, 0, reason: out);
      expect(out, isNot(contains('no entry of repos.yaml')));
      untouched();
    },
  );

  test(
    'BK-FXS-79: push_code - tom_push_code exits 0, the root not named for '
    '.worktrees; the run tree untouched [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await run1('tom_push_code');
      expect(rc, 0, reason: out);
      expect(lines(out, r'^  - \.$'), isEmpty);
      expect(out, isNot(contains('worktrees')));
      untouched();
    },
  );

  test(
    'BK-FXS-80: local_push - tom_local_push --dirty=hold exits 0, '
    '.worktrees not walked; the run tree untouched [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await run1('tom_local_push', ['--dirty=hold']);
      expect(rc, 0, reason: out);
      expect(out, isNot(contains('worktrees')));
      untouched();
    },
  );

  test(
    'BK-FXS-81: stash_triage - exits 0; the worktree\'s stash is listed under '
    'its repository libs/lib, no repository under .worktrees [2027-01-02]',
    skip: skip,
    () async {
      File(p.join(wl, 'run.txt'))
          .writeAsStringSync('stashed\n', mode: FileMode.append);
      git.git(wl, [
        'stash',
        'push',
        '-q',
        '-m',
        'run r1 stash',
        '--',
        'run.txt',
      ]);
      final (rc, out) = await run1('tom_stash_triage');
      git.git(wl, ['stash', 'pop', '-q'], check: false);
      expect(rc, 0, reason: out);
      expect(lines(out, r'^  libs/lib +[0-9a-f]+'), isNotEmpty, reason: out);
      expect(out, contains('run r1 stash'));
      expect(lines(out, r'^  \.worktrees'), isEmpty);
    },
  );

  test(
    'BK-FXS-82: full_reconcile - tom_full_reconcile_code over both hosts '
    '(--dirty=hold) exits 0, both covered; the run tree untouched '
    '[2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await run1('tom_full_reconcile_code', [
        '--no-vpn-check',
        '--no-staleness-check',
        '--dirty=hold',
      ]);
      expect(rc, 0, reason: out);
      expect(out, contains('covered     : 2'));
      untouched();
    },
  );

  test(
    'BK-FXS-83: binaries - tom_create_all_binaries --dry-run exits 0, both '
    'builders planned, nothing under .worktrees [2027-01-02]',
    skip: skip,
    () async {
      final (rc, out) = await run1('tom_create_all_binaries', [
        '--dry-run',
        '--no-vpn-check',
      ]);
      expect(rc, 0, reason: out);
      expect(out, contains('plat1: host1'));
      expect(out, contains('plat2: host2'));
      expect(out, isNot(contains('.worktrees')));
    },
  );

  test(
    'BK-FXS-84: fleet_status - names the unmerged run branch run/r1 and its '
    'worktree; host1 still probed [2027-01-02]',
    skip: skip,
    () async {
      final (_, out) = await run1('tom_fleet_status');
      expect(out, contains('run/r1'));
      expect(out, contains('.worktrees/r1/libs/lib'));
      expect(out.toLowerCase(), isNot(contains('unprobeable')));
      expect(out.toLowerCase(), isNot(contains('not probed')));
    },
  );
}
