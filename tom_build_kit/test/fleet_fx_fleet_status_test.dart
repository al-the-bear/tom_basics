/// The fleet fixture `test_fleet_status.sh`, ported (al_the_bear
/// 05a_wst1a2d): `tom_fleet_status` on the property it exists for - it must
/// name a host that has stopped receiving work, and must not cry wolf about
/// a fleet that is merely quiet. The probe measures every repository of
/// repos.yaml on a host.
///
/// BK-FXS-1..10 are the pure decisions of status_probe_lib.sh; 11..13 share
/// one tree (a one-host [FixtureFleet], made stale, dirty, ahead and off its
/// pin in setUpAll, as the shell file did), in the shell file's order: the
/// real probe, the probe of an old buildkit, the skill end to end; 14 and 15
/// the stdin bootstrap and the empty fields.
///
/// Test IDs: BK-FXS-1..15.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

/// status_probe_lib.sh with core_lib.sh (tom_py, _tom_native_path).
Future<SkillProbe> _status(String script, {HermeticGit? git}) => probeSkillLib(
  '. "\$FX_LIB/core_lib.sh"\nNOW="\${FX_NOW:-\$(date +%s)}"; DAY=86400\n'
  'ago() { printf \'%s\' \$(( NOW - \$1 )); }\n$script',
  lib: 'status_probe_lib.sh',
  git: git,
);

/// `_tfs_repo_verdict <args>` as `verdict|rc`.
Future<String> _verdict(String args) async {
  final r = await _status('emitrc v _tfs_repo_verdict $args');
  return '${r['v']}|${r.rc('v')}';
}

void main() {
  test(
    'BK-FXS-1: backdated-stale - a clone missing a commit dated 60 days ago '
    'is STALE, non-zero [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _verdict('ok 3 "\$(ago \$((60 * DAY)))" 0 - 24 0'),
      'STALE|1',
    ),
  );

  test(
    'BK-FXS-2: quiet-fleet - a clone level with origin is current, however '
    'old its HEAD: lag is not the age of HEAD [2027-01-02]',
    skip: fleetSkip,
    () async => expect(await _verdict('ok 0 - 0 - 24 0'), 'current|0'),
  );

  test(
    'BK-FXS-3: fresh-behind - a clone missing a commit from ten minutes ago '
    'is behind, not stale [2027-01-02]',
    skip: fleetSkip,
    () async =>
        expect(await _verdict('ok 1 "\$(ago 600)" 0 - 24 0'), 'behind|0'),
  );

  test(
    'BK-FXS-4: unpushed - a local commit older than the threshold is '
    'UNPUSHED and non-zero; a fresh one is only ahead [2027-01-02]',
    skip: fleetSkip,
    () async {
      expect(
        await _verdict('ok 0 - 2 "\$(ago \$((3 * DAY)))" 24 0'),
        'current + UNPUSHED 2|1',
      );
      expect(
        await _verdict('ok 0 - 1 "\$(ago 600)" 24 0'),
        'current + ahead 1|0',
      );
    },
  );

  test(
    'BK-FXS-5: old-uncommitted - a STALE clone with edits nobody committed '
    'says so [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _verdict('ok 3 "\$(ago \$((60 * DAY)))" 0 - 24 4'),
      'STALE + UNCOMMITTED 4|1',
    ),
  );

  test(
    'BK-FXS-6: in-use - a level clone with a dirty tree is not reported, '
    'nor one that is ordinarily behind [2027-01-02]',
    skip: fleetSkip,
    () async {
      expect(await _verdict('ok 0 - 0 - 24 7'), 'current|0');
      expect(await _verdict('ok 1 "\$(ago 600)" 0 - 24 7'), 'behind|0');
    },
  );

  test(
    'BK-FXS-7: missing / off-pin - a clone that is not there, an upstream '
    'off its pin, a branch origin does not have: each named, non-zero '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      expect(await _verdict('missing - - - - 24 -'), 'MISSING|1');
      expect(await _verdict('offpin 0 - 0 - 24 0'), 'OFF PIN|1');
      expect(await _verdict('nobranch - - - - 24 0'), 'NO BRANCH ON ORIGIN|1');
    },
  );

  test(
    'BK-FXS-8: aggregate - the layer\'s verdict counts the stale '
    'repositories and names the worst; the ai layer is judged on its own; '
    'binaries is in neither; a level layer and ordinary drift are no '
    'finding [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _status(r'''
row() { printf 'REPO\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$@"; }
payload="$(
  row . root ok aaa1111 0 - 0 - 2 "$(ago 3600)"
  row tom_ai/basics code ok bbb2222 3 "$(ago $((3 * DAY)))" 0 - 1 -
  row tom_ai/core code ok ccc3333 41 "$(ago $((60 * DAY)))" 0 - 2 -
  row tom_ai/devops code ok ddd4444 1 "$(ago 600)" 0 - 0 -
  row tom_ai/xternal/tom_xterm fork missing - - - - - - -
  row up/pinned upstream offpin eee5555 0 - 0 - 0 -
  row bin/tom_binaries binaries ok fff6666 9 "$(ago $((90 * DAY)))" 0 - 0 -
  row _ai ai ok abc7777 0 - 0 - 0 "$(ago 7200)"
  printf 'PROBED\t8\n'
)"
_tfs_layer_summary code 24 "$payload"; emit rc $?
emit repos "$TFS_L_REPOS"; emit verdict "$TFS_L_VERDICT"; emit behind "$TFS_L_BEHIND"
emit lagat "$TFS_L_LAGAT"; emit headsync "$TFS_L_HEAD|$TFS_L_SYNCAT"; emit details "$TFS_L_DETAILS"
emit want_lag "$(ago $((60 * DAY)))"; emit want_sync "$(ago 3600)"
_tfs_layer_summary ai 24 "$payload"; emit ai "$TFS_L_VERDICT|$?|$TFS_L_REPOS|$TFS_L_HEAD"
level="$(row . root ok aaa1111 0 - 0 - 5 -; row a code ok bbb 0 - 0 - 0 -)"
_tfs_layer_summary code 24 "$level"; emit level "$TFS_L_VERDICT|$?"
drift="$(row . root ok aaa1111 0 - 0 - 0 -; row a code ok bbb 2 "$(ago 600)" 1 "$(ago 300)" 0 -)"
_tfs_layer_summary code 24 "$drift"; emit drift "$TFS_L_VERDICT|$?"
''');
      expect(r['rc'], '1');
      expect(r['repos'], '6');
      final v = r['verdict'];
      expect(v, contains('STALE 2/6, worst tom_ai/core (41 behind, 60d 0h)'));
      expect(v, contains('+ UNCOMMITTED 3'));
      expect(v, contains('+ MISSING 1 (xternal/tom_xterm)'));
      expect(v, contains('+ OFF PIN 1 (up/pinned)'));
      expect(r['behind'], '45');
      expect(r['lagat'], r['want_lag']);
      expect(r['headsync'], 'aaa1111|${r['want_sync']}');
      expect(r['details'], contains('tom_ai/devops: behind (1 behind'));
      expect(r['details'], isNot(contains('. : ')));
      expect(r['details'].split('\n').where((l) => l.isNotEmpty), hasLength(5));
      expect(r['ai'], 'current|0|1|abc7777');
      expect(r['level'], 'current|0');
      expect(r['drift'], 'behind 1/2 + ahead in 1|0');
    },
  );

  test(
    'BK-FXS-9: last-sync - a sync older than the limit, and no sync on '
    'record, are both old; a recent one is not [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _status(r'''
_tfs_sync_is_old "$(ago $((20 * DAY)))" 14; emit d20 $?
_tfs_sync_is_old "$(ago $((2 * DAY)))" 14; emit d2 $?
_tfs_sync_is_old "-" 14; emit none $?
''');
      expect(r['d20'], '0');
      expect(r['d2'], isNot('0'));
      expect(r['none'], '0');
    },
  );

  test(
    'BK-FXS-10: age - "46d 9h", "3h 12m", "6m", nothing for no time '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _status(r'''
TFS_NOW_OVERRIDE=1000000
emit dh "$(_tfs_age $(( 1000000 - 46 * DAY - 9 * 3600 )))"
emit hm "$(_tfs_age $(( 1000000 - 3 * 3600 - 12 * 60 )))"
emit m "$(_tfs_age $(( 1000000 - 360 )))"
emit none "$(_tfs_age -)"
''');
      expect(r['dh'], '46d 9h');
      expect(r['hm'], '3h 12m');
      expect(r['m'], '6m');
      expect(r['none'], '');
    },
  );

  group('a real tree', () {
    final skip = skipWithout('buildkit');
    late Directory scratch;
    late HermeticGit git;
    late FixtureFleet fleet;
    late String h;
    late int now;
    late String oldBk;

    /// A probe in the tree, its `NOW` the tree's.
    Future<SkillProbe> probe(String script) => probeSkillLib(
      'NOW=$now; DAY=86400; H=${_q(h)}; REMOTES=${_q(fleet.remotes)}\n'
      '. "\$FX_LIB/core_lib.sh"; . "\$FX_LIB/repos_lib.sh"\n$script',
      lib: 'status_probe_lib.sh',
      git: git,
    );

    setUpAll(() async {
      if (skip != null) return;
      scratch = FleetScratch.create('fleet_status');
      git = HermeticGit.create(scratch);
      fleet = await FixtureFleet.create(
        Directory(p.join(scratch.path, 'fleet')),
        git,
        hosts: 1,
      );
      h = fleet.host(1);
      now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      final setup = await probe(r'''
push_backdated() {
  # A commit on the origin with a backdated AUTHOR and COMMITTER date (only
  # the committer date drives %ct).
  local name="$1" branch="$2" secs="$3" f="$4" w="$FX_SCRATCH/push_$1" when
  when="@$(( NOW - secs )) +0000"
  [ -d "$w" ] || git clone -q --branch "$branch" "$REMOTES/$name.git" "$w"
  echo "$f" > "$w/$f"; git -C "$w" add "$f"
  GIT_AUTHOR_DATE="$when" GIT_COMMITTER_DATE="$when" git -C "$w" commit -q -m "$f"
  git -C "$w" push -q origin "$branch"
}
push_backdated lib main $((60 * DAY)) sixty_days_ago.txt
push_backdated app main 600 ten_minutes_ago.txt
echo "edit nobody committed" >> "$H/libs/lib/README.md"
echo "work in progress" >> "$H/code/app/inner/README.md"
when="@$(( NOW - 3 * DAY )) +0000"
echo local > "$H/forks/fork/local.txt"; git -C "$H/forks/fork" add local.txt
GIT_AUTHOR_DATE="$when" GIT_COMMITTER_DATE="$when" git -C "$H/forks/fork" commit -q -m "never pushed"
git -C "$H/up/up" commit -q --allow-empty -m "moved off the pin"
rm -rf "$H/bin/tom_binaries"
git -C "$H/code/app" worktree add -q "$H/.worktrees/run1/code/app" -b run1
echo run > "$H/.worktrees/run1/code/app/run.txt"; git -C "$H/.worktrees/run1/code/app" add run.txt
git -C "$H/.worktrees/run1/code/app" commit -q -m "run work"
git -C "$H/code/app/inner" worktree add -q "$H/.worktrees/run2/code/app/inner" -b run2
mkdir -p "${H}_old/sub"; echo old > "${H}_old/sub/file"
emit done yes
''');
      expect(setup['done'], 'yes', reason: setup.output);
      oldBk = p.join(scratch.path, 'oldbk', 'buildkit');
      File(oldBk)
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '#!/bin/sh\ncase "\$1" in --version) echo "buildkit 1.37.0" ;; '
          '*) exit 1 ;; esac\n',
        );
      makeExecutable(oldBk);
      writeFleetYaml(h, 'host1', [
        (
          id: 'host1',
          ssh: 'nobody@192.0.2.1',
          root: h,
          shell: 'bash',
          ai: true,
          build: null,
          platform: null,
        ),
        (
          id: 'host9',
          ssh: 'nobody@192.0.2.9',
          root: '/nowhere/root',
          shell: 'bash',
          ai: true,
          build: null,
          platform: null,
        ),
      ]);
    });
    tearDownAll(FixtureShapes.dispose);

    test(
      'BK-FXS-11: anti-vacuity - the real probe (status_probe_buildkit.sh '
      'on stdin: buildkit :skill-status --rows) returns the numbers of the '
      'real tree, names an unmerged run branch (not a merged one), lists an '
      'old tree beside the root, closes with PROBED [2027-01-02]',
      skip: skip,
      () async {
        final r = await probe(r'''
BK="$(TOM_WS_ROOT="$H" tom_buildkit_bin 2>/dev/null || true)"
probe="$( { printf 'TFS_ROOT=%q\nTFS_HOST=host1\nTFS_BK=%q\n' "$H" "$BK"; cat "$FX_LIB/status_probe_buildkit.sh"; } | bash -s 2>/dev/null | tr -d '\r')"
emit probe "$probe"
emit nh "$(_tom_native_path "$H")"
_tfs_layer_summary code 24 "$probe"; emit rc $?
emit verdict "$TFS_L_VERDICT"
''');
        final probeOut = r['probe'];
        final nh = r['nh'];
        String field(String rel, int n) =>
            probeOut
                .split('\n')
                .map((l) => l.split('\t'))
                .firstWhere(
                  (c) => c.length > 1 && c[0] == 'REPO' && c[1] == rel,
                  orElse: () => const [],
                )
                .elementAtOrNull(n - 1) ??
            '';
        expect(
          probeOut,
          contains('VIA\tbuildkit'),
          reason: 'a buildkit with :skill-status is needed',
        );
        expect(probeOut, contains('PROBED\t8'));
        expect(
          [
            field('libs/lib', 4),
            field('libs/lib', 6),
            field('libs/lib', 7),
            field('libs/lib', 10),
          ].join('|'),
          'ok|1|${now - 60 * 86400}|1',
        );
        expect(field('code/app', 6), '1');
        expect(
          '${field('forks/fork', 8)}|${field('forks/fork', 9)}',
          '1|${now - 3 * 86400}',
        );
        expect(
          '${field('code/app/inner', 6)}|${field('code/app/inner', 10)}',
          '0|1',
        );
        expect(field('up/up', 4), 'offpin');
        expect(field('bin/tom_binaries', 4), 'missing');
        expect('${field('.', 3)}|${field('.', 4)}', 'root|ok');
        expect(
          RegExp(r'^\d+$').hasMatch(field('code/app', 11)),
          isTrue,
          reason: 'a sync time from the reflog',
        );
        final fwd = probeOut.replaceAll(r'\', '/');
        expect(
          fwd,
          contains(
            'RUNBRANCH\tcode/app\trun1\t1\t$nh/.worktrees/run1/code/app',
          ),
        );
        expect(probeOut, isNot(contains('run2')));
        expect(fwd, contains('OLDTREE\t${nh}_old\t'));
        final size = probeOut
            .split('\n')
            .map((l) => l.split('\t'))
            .firstWhere((c) => c[0] == 'OLDTREE');
        expect(RegExp(r'^\d+$').hasMatch(size[2]), isTrue);
        expect(
          r['verdict'],
          contains(
            'STALE 1/6, worst libs/lib (1 behind, 60d 0h) + UNCOMMITTED 1',
          ),
        );
        expect(r['verdict'], contains('UNPUSHED in 1 (forks/fork)'));
        expect(r['verdict'], contains('OFF PIN 1 (up/up)'));
        expect(r['rc'], '1');
      },
    );

    test(
      'BK-FXS-12: no :skill-status (the probe) - a host whose buildkit is '
      'older is not probed: the probe prints NOSKILL with what it found and '
      'no rows [2027-01-02]',
      skip: skip,
      () async {
        final r = await probe('''
OLDBK=${_q(p.dirname(oldBk))}
noskill="\$( { printf 'TFS_ROOT=%q\\nTFS_HOST=host1\\nTFS_BK=%q\\n' "\$H" "\$OLDBK/buildkit"; cat "\$FX_LIB/status_probe_buildkit.sh"; } \\
            | PATH="\$OLDBK:/usr/bin:/bin" bash -s 2>/dev/null | tr -d '\\r')"
emit noskill "\$noskill"
''');
        expect(r['noskill'], 'NOSKILL\t$oldBk (buildkit 1.37.0)');
      },
    );

    test(
      'BK-FXS-13: the skill end to end - a stale tree: exit 1, the rows, how '
      'the host was probed, the not-level list, the run branch, the old '
      'tree, a host --hosts does not name "not asked", the findings file; '
      '--layer; an old buildkit a row "not probed"; a level tree exit 0 '
      '[2027-01-02]',
      skip: skip,
      () async {
        final findings = p.join(scratch.path, 'findings.tsv');
        Future<(int, String)> status(
          List<String> args, [
          Map<String, String> extra = const {},
        ]) => runSkillIn(h, 'tom_fleet_status', args, env: git.env(extra));
        final nh = h; // posix: the native path is the path
        var (rc, out) = await status([
          '--hosts',
          'host1',
          '--findings',
          findings,
        ]);
        expect(rc, 1, reason: out);
        expect(out, contains('STALE 1/6, worst libs/lib'));
        expect(
          out,
          contains("probed by the host's buildkit (:skill-status): host1"),
        );
        expect(out, contains('ai    '));
        expect(
          out,
          contains('libs/lib: STALE + UNCOMMITTED 1 (1 behind, oldest 60d 0h)'),
        );
        expect(out, contains("run branch 'run1' has 1 commit(s) not merged"));
        expect(out, contains('${nh}_old'));
        expect(
          out,
          contains(
            'host9          -         -     -                - -           '
            '-           not asked (--hosts)',
          ),
        );
        final f = File(findings).readAsStringSync();
        expect(f.split('\n').first, 'threshold\t24');
        expect(f, contains('stale\thost1\tcode\t2\t60d 0h\tSTALE 1/6'));

        (rc, out) = await status(['--hosts', 'host1', '--layer', 'ai']);
        expect(rc, 0, reason: out);
        expect(out, isNot(contains(' code ')));
        expect((await status(['--layer', 'nonsense'])).$1, 2);

        final bkDir = p.dirname(oldBk);
        (rc, out) = await status(
          ['--hosts', 'host1'],
          {
            'TOM_BUILDKIT': oldBk,
            'PATH': '$bkDir:${Platform.environment['PATH']}',
          },
        );
        expect(
          out,
          contains('not probed: buildkit there has no :skill-status'),
        );
        expect(
          out,
          contains(
            'host1: found $oldBk (buildkit 1.37.0) - run tom_pull_binaries '
            'there',
          ),
        );
        expect(out, isNot(contains('STALE 1/6')));
        expect(rc, 1);

        // A level tree: the clones brought level and clean.
        final lib = p.join(h, 'libs', 'lib');
        git.git(lib, ['checkout', '-q', '--', 'README.md']);
        git.git(lib, ['pull', '-q', '--ff-only']);
        git.git(p.join(h, 'code', 'app'), ['pull', '-q', '--ff-only']);
        git.git(p.join(h, 'forks', 'fork'), [
          'push',
          '-q',
          'origin',
          FixtureFleet.forkBranch,
        ]);
        git.git(p.join(h, 'up', 'up'), [
          'checkout',
          '-q',
          '--detach',
          fleet.upPin,
        ]);
        git.git(scratch.path, [
          'clone',
          '-q',
          fleet.remote('bin'),
          p.join(h, 'bin', 'tom_binaries'),
        ]);
        (rc, out) = await status(['--hosts', 'host1']);
        expect(rc, 0, reason: out);
        expect(out, contains('are level'));
        expect(out, isNot(contains('repositories that are not level')));
      },
    );
  });

  test(
    'BK-FXS-14: stdin-bootstrap - a probe sent to a Git Bash host starts '
    'with TOM_PROBE_STDIN_BOOTSTRAP: a script that sleeps and exits early, '
    'with more script after it than a pipe buffer holds, is read whole at '
    'once, prints its output and returns its exit code; without it the '
    'writer stays blocked until bash quits [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _status(r'''
big="$FX_SCRATCH/early_exit_probe.sh"
{ echo 'echo START; sleep 6; echo END; exit 7'
  for i in $(seq 1 3000); do echo "# filler $i - more script than a pipe buffer holds ......................."; done
  echo 'echo NEVER-REACHED'; } > "$big"
writer() { cat "$1" 2>/dev/null; date +%s > "$2"; }
t0=$(date +%s)
out="$( { printf '%s\n' "$TOM_PROBE_STDIN_BOOTSTRAP"; writer "$big" "$FX_SCRATCH/w_boot"; } | bash -s 2>&1)"; emit rc $?
emit out "$out"
emit wb $(( $(cat "$FX_SCRATCH/w_boot") - t0 ))
t0=$(date +%s)
{ writer "$big" "$FX_SCRATCH/w_plain"; } | bash -s >/dev/null 2>&1
emit wp $(( $(cat "$FX_SCRATCH/w_plain") - t0 ))
''');
      expect(r['rc'], '7');
      expect(r['out'], contains('START'));
      expect(r['out'], contains('END'));
      expect(r['out'], isNot(contains('NEVER-REACHED')));
      expect(
        int.parse(r['wb']),
        lessThanOrEqualTo(3),
        reason: 'the writer was free at once',
      );
      expect(
        int.parse(r['wp']),
        greaterThanOrEqualTo(5),
        reason: 'without the bootstrap the writer is blocked',
      );
    },
  );

  test(
    'BK-FXS-15: empty fields - a probe row keeps its 11 fields: the quest '
    'probe writes - for a count git cannot give (a quest clone with no '
    'commit yet), never an empty field [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _status(r'''
QR="$FX_SCRATCH/qroot"; mkdir -p "$QR/_ai/quests"
git init -q -b main "$FX_SCRATCH/qorigin" && git -C "$FX_SCRATCH/qorigin" commit -q --allow-empty -m one
git init -q -b main "$QR/_ai/quests/qn"
git -C "$QR/_ai/quests/qn" remote add origin "$FX_SCRATCH/qorigin"
git -C "$QR/_ai/quests/qn" fetch -q origin
qrow="$( { printf 'TFS_ROOT=%q\nTFS_QUESTS=%q\n' "$QR" "_ai/quests/qn|main|-"; cat "$FX_LIB/status_probe_quests.sh"; } | bash -s 2>/dev/null | tr -d '\r')"
emit fields "$(printf '%s\n' "$qrow" | awk -F'\t' '$1 == "REPO" { e = 0; for (i = 1; i <= NF; i++) if ($i == "") e++; print NF, e; exit }')"
IFS=$'\t' read -r _t _rel _kind _state _head _behind _lagat _ahead _unpat _dirty _sync <<<"$qrow"
emit dirty "$_dirty"
''');
      expect(r['fields'], '11 0');
      expect(r['dirty'], '0');
    },
  );
}

/// [s] single-quoted for bash.
String _q(String s) => "'${s.replaceAll("'", r"'\''")}'";
