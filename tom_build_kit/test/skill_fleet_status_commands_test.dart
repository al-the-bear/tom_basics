/// `:skill-fleet-status` and `:skill-fleet-verify` (build_tom 04_wst2), the
/// ports of `tom_fleet_status` and `tom_fleet_verify`, on the fixture fleet
/// of `make_fixture_repos.sh`: the cases of `fleet_fx_fleet_status_test.dart` (11 the
/// real probe, 11c a host without :skill-status, 12 the skill end to end, 13
/// the stdin bootstrap, 14 no empty fields), of `fleet_fx_fleet_verify_test.dart` (11 a
/// reporter that fails), and the staleness findings file
/// `fleet_fx_fleet_network_report_test.dart` reads. Peers are reached through a
/// stand-in for ssh that runs the remote command with the local bash: no
/// host is ever dialled. Where Python can run the scripts, the command's
/// output is compared with the script's on the same tree.
///
/// Test IDs: BK-FST-10..22.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_status_probe.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_status_verdicts.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_verify_verdicts.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_walk.dart';

import 'helpers/skill_fleet_status_fixture.dart';

final _skip = fleetSkills == null
    ? 'the fleet skills (.claude/skills) are not above this package'
    : null;

const day = 86400;
late FleetFixture fx;
late String h;
late int now;
late String oldBk;

Map<String, String> envFor(String root, [Map<String, String>? more]) => {
  ...fx.env,
  'TOM_WS_ROOT': root,
  ...?more,
};

void stub(String path, String body) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('#!/bin/sh\n$body');
  Process.runSync('chmod', ['+x', path]);
}

/// The tree of case 11: a stale clone with an edit, a fresh one behind, a
/// fork with an old unpushed commit, an upstream off its pin, a missing
/// clone, an unmerged and a merged run branch, an old tree beside the root.
void staleTree() {
  fx.pushBackdated('lib', 'main', 60 * day, 'sixty_days_ago.txt', now);
  fx.pushBackdated('app', 'main', 600, 'ten_minutes_ago.txt', now);
  File(
    p.join(h, 'libs/lib/README.md'),
  ).writeAsStringSync('edit nobody committed\n', mode: FileMode.append);
  File(
    p.join(h, 'code/app/inner/README.md'),
  ).writeAsStringSync('work in progress\n', mode: FileMode.append);
  final when = '@${now - 3 * day} +0000';
  File(p.join(h, 'forks/fork/local.txt')).writeAsStringSync('local\n');
  fx.git(p.join(h, 'forks/fork'), ['add', 'local.txt']);
  fx.git(
    p.join(h, 'forks/fork'),
    ['commit', '-q', '-m', 'never pushed'],
    extra: {'GIT_AUTHOR_DATE': when, 'GIT_COMMITTER_DATE': when},
  );
  fx.git(p.join(h, 'up/up'), [
    'commit',
    '-q',
    '--allow-empty',
    '-m',
    'moved off the pin',
  ]);
  Directory(p.join(h, 'bin/tom_binaries')).deleteSync(recursive: true);
  fx.git(p.join(h, 'code/app'), [
    'worktree',
    'add',
    '-q',
    p.join(h, '.worktrees/run1/code/app'),
    '-b',
    'run1',
  ]);
  final run1 = p.join(h, '.worktrees/run1/code/app');
  File(p.join(run1, 'run.txt')).writeAsStringSync('run\n');
  fx.git(run1, ['add', 'run.txt']);
  fx.git(run1, ['commit', '-q', '-m', 'run work']);
  fx.git(p.join(h, 'code/app/inner'), [
    'worktree',
    'add',
    '-q',
    p.join(h, '.worktrees/run2/code/app/inner'),
    '-b',
    'run2',
  ]);
  File(p.join('${h}_old', 'sub', 'file'))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('old\n');
}

/// Brings the tree level and clean again (case 12, the level tree).
void levelTree() {
  fx.git(p.join(h, 'libs/lib'), ['checkout', '-q', '--', 'README.md']);
  fx.git(p.join(h, 'libs/lib'), ['pull', '-q', '--ff-only']);
  fx.git(p.join(h, 'code/app'), ['pull', '-q', '--ff-only']);
  fx.git(p.join(h, 'forks/fork'), ['push', '-q', 'origin', 'tom/1.0-patches']);
  fx.git(p.join(h, 'up/up'), ['checkout', '-q', '--detach', fx.upPin]);
  fx.git(fx.base.path, [
    'clone',
    '-q',
    p.join(fx.remotes, 'bin.git'),
    p.join(h, 'bin/tom_binaries'),
  ]);
}

String field(String probe, String rel, int n) {
  for (final l in probe.split('\n')) {
    final f = l.split('\t');
    if (f.length > n && f[0] == 'REPO' && f[1] == rel) return f[n];
  }
  return '';
}

List<Map<String, Object>> twoHosts({
  String? root9,
  String shell = 'bash',
  String? platform,
}) => [
  {'id': 'host1', 'ssh': 'nobody@192.0.2.1', 'root': h},
  {
    'id': 'host9',
    'ssh': 'nobody@192.0.2.9',
    'root': root9 ?? '/nowhere/root',
    'shell': shell,
    'platform': ?platform,
  },
];

void main() {
  setUpAll(() {
    if (_skip != null) return;
    fx = FleetFixture.build();
    h = fx.host(1);
    now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    oldBk = p.join(fx.base.path, 'oldbk', 'buildkit');
    stub(oldBk, '''
case "\$1" in --version) echo "buildkit 1.37.0" ;; *) exit 1 ;; esac
''');
    fx.fleetYaml(h, twoHosts());
    staleTree();
  });
  tearDownAll(() {
    if (_skip == null) fx.dispose();
  });

  group('the probe', () {
    test('BK-FST-10: the probe of this host returns the numbers of a real '
        'tree, names an unmerged run branch (not a merged one), lists the old '
        'tree and closes with PROBED; the layer verdict from its rows '
        '[2026-12-24]', () async {
      final probe = await fleetLocalProbe(
        root: h,
        host: 'host1',
        quests: '',
        environment: fx.env,
      );
      expect(probe, contains('VIA\tbuildkit'));
      expect(probe, contains('PROBED\t8'));
      expect(
        [
          for (final n in [3, 5, 6, 9]) field(probe, 'libs/lib', n),
        ],
        ['ok', '1', '${now - 60 * day}', '1'],
      );
      expect(field(probe, 'code/app', 5), '1');
      expect(
        '${field(probe, 'forks/fork', 7)}|${field(probe, 'forks/fork', 8)}',
        '1|${now - 3 * day}',
      );
      expect(
        '${field(probe, 'code/app/inner', 5)}|'
            '${field(probe, 'code/app/inner', 9)}',
        '0|1',
      );
      expect(field(probe, 'up/up', 3), 'offpin');
      expect(field(probe, 'bin/tom_binaries', 3), 'missing');
      expect('${field(probe, '.', 2)}|${field(probe, '.', 3)}', 'root|ok');
      expect(field(probe, 'code/app', 10), matches(RegExp(r'^[0-9]+$')));
      expect(
        probe,
        contains('RUNBRANCH\tcode/app\trun1\t1\t$h/.worktrees/run1/code/app'),
      );
      expect(probe, isNot(contains('run2')));
      expect(
        probe,
        matches(RegExp('OLDTREE\t${RegExp.escape(h)}_old\t[0-9]+')),
      );
      final s = fleetLayerSummary('code', 24, probe, now);
      expect(
        s.verdict,
        contains(
          'STALE 1/6, worst libs/lib (1 behind, 60d 0h) + UNCOMMITTED 1',
        ),
      );
      expect(s.verdict, contains('UNPUSHED in 1 (forks/fork)'));
      expect(s.verdict, contains('OFF PIN 1 (up/up)'));
      expect(s.bad, isTrue);
    }, skip: _skip);

    test('BK-FST-11: the probe a peer is sent - with a buildkit that has no '
        ':skill-status it prints NOSKILL with what it found and no rows; '
        'without a tree NOROOT; a refusal PROBEFAILED [2026-12-24]', () async {
      final env = {...fx.env, 'PATH': '${p.dirname(oldBk)}:/usr/bin:/bin'};
      String script(String root, String bk) =>
          fleetProbeScript(root: root, quests: '', host: 'host1', buildkit: bk);
      expect(
        (await fleetBashStdin(script(h, oldBk), env)).trim(),
        'NOSKILL\t$oldBk (buildkit 1.37.0)',
      );
      expect(
        (await fleetBashStdin(script('/nowhere/root', oldBk), env)).trim(),
        'NOROOT',
      );
      final refusing = p.join(fx.base.path, 'refusing', 'buildkit');
      stub(refusing, r'''
case "$1" in help) exit 0 ;; esac
echo "  MANIFEST  repos.yaml is not valid [ws-manifest]"
echo "  the reason"
echo "more"
exit 2
''');
      expect(
        (await fleetBashStdin(script(h, refusing), env)).trim(),
        'VIA\tbuildkit\nPROBEFAILED\t2\t MANIFEST repos.yaml is not valid '
        '[ws-manifest] the reason',
      );
    }, skip: _skip);

    test('BK-FST-12: the stdin bootstrap - a script that sleeps and exits '
        'early, longer than a pipe buffer, is read whole at once, prints its '
        'output and returns its exit code [2026-12-24]', () async {
      final big = StringBuffer('echo START; sleep 4; echo END; exit 7\n');
      for (var i = 1; i <= 3000; i++) {
        big.writeln(
          '# filler $i - more script than a pipe buffer holds .........',
        );
      }
      big.writeln('echo NEVER-REACHED');
      final watch = Stopwatch()..start();
      final proc = await Process.start('bash', ['-s']);
      final out = proc.stdout.transform(utf8.decoder).join();
      unawaited(proc.stderr.drain<void>());
      proc.stdin.write('$fleetStdinBootstrap\n$big');
      await proc.stdin.close();
      final free = watch.elapsed.inSeconds;
      expect(await proc.exitCode, 7);
      final text = await out;
      expect(text, allOf(contains('START'), contains('END')));
      expect(text, isNot(contains('NEVER-REACHED')));
      expect(free, lessThanOrEqualTo(2), reason: 'the writer was free at once');
    }, skip: _skip);

    test('BK-FST-13: a quest row keeps its 11 fields, none empty (a quest '
        'clone with no commit yet), in the shell probe and in-process '
        '[2026-12-24]', () async {
      final qr = p.join(fx.base.path, 'qroot');
      final origin = p.join(fx.base.path, 'qorigin');
      fx.git(fx.base.path, ['init', '-q', '-b', 'main', origin]);
      fx.git(origin, ['commit', '-q', '--allow-empty', '-m', 'one']);
      final qn = p.join(qr, '_ai', 'quests', 'qn');
      Directory(qn).createSync(recursive: true);
      fx.git(qr, ['init', '-q', '-b', 'main', qn]);
      fx.git(qn, ['remote', 'add', 'origin', origin]);
      fx.git(qn, ['fetch', '-q', 'origin']);
      const quests = '_ai/quests/qn|main|-';
      final shell = await fleetBashStdin(
        'TFS_ROOT=${fleetShellQuote(qr)}\n'
        'TFS_QUESTS=${fleetShellQuote(quests)}\n'
        '$fleetProbeQuestsScript',
        fx.env,
      );
      final row = shell.split('\n').firstWhere((l) => l.startsWith('REPO'));
      final f = row.split('\t');
      expect(f.length, 11);
      expect(f.where((x) => x.isEmpty), isEmpty);
      expect(fleetReadFields(row, 11)[9], '0');
      final dart = await fleetQuestRows(qr, quests, environment: fx.env);
      expect(dart, [row]);
    }, skip: _skip);
  });

  group('the skill', () {
    test('BK-FST-14: a stale tree - exit 1, the row of the code layer, how '
        'the host was probed, the ai layer, the repositories not level, the '
        'run branch, the old tree, a host --hosts does not name is not asked; '
        'the findings open with the threshold and hold the stale layer as the '
        "fleet run's report reads it [2026-12-24]", () async {
      final findings = p.join(fx.base.path, 'findings.tsv');
      final r = await fleetBk(
        h,
        [':skill-fleet-status', '--hosts', 'host1', '--findings', findings],
        env: envFor(h),
        now: now,
      );
      expect(r.exit, 1, reason: '${r.out}\n${r.err}');
      final out = '${r.out}${r.err}';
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
      expect(out, contains('${h}_old'));
      expect(
        out,
        contains(
          'host9          -         -     -                - -           '
          '-           not asked (--hosts)',
        ),
      );
      final lines = File(findings).readAsLinesSync();
      expect(lines.first, 'threshold\t24');
      expect(
        lines.join('\n'),
        contains('stale\thost1\tcode\t2\t60d 0h\tSTALE 1/6'),
      );
      // What _fr_note_staleness (fleet_run_lib.sh) reads: kind, host, layer,
      // behind, lag, verdict.
      final stale = lines.firstWhere((l) => l.startsWith('stale\t'));
      expect(stale.split('\t').length, 6);
    }, skip: _skip);

    test('BK-FST-15: --layer ai on a level _ai is exit 0 with no code row; a '
        'wrong --layer is a usage error (exit 2) [2026-12-24]', () async {
      final r = await fleetBk(
        h,
        [':skill-fleet-status', '--hosts', 'host1', '--layer', 'ai'],
        env: envFor(h),
        now: now,
      );
      expect(r.exit, 0, reason: '${r.out}\n${r.err}');
      expect(r.out, isNot(contains(' code ')));
      expect(r.out, contains('LEVEL — the hosts asked (host1) are level'));
      final bad = await fleetBk(h, [
        ':skill-fleet-status',
        '--layer',
        'nonsense',
      ], env: envFor(h));
      expect(bad.exit, 2);
      expect(bad.err, contains('[err]  --layer must be ai|code|all'));
    }, skip: _skip);

    test('BK-FST-16: an unreachable peer is a row "unreachable" and counts '
        'against the run; it is never dialled for real [2026-12-24]', () async {
      final stand = FleetStandInSsh(env: fx.env);
      final r = await fleetBk(
        h,
        [':skill-fleet-status', '--hosts', 'host9'],
        env: envFor(h),
        stand: stand,
        now: now,
      );
      expect(r.exit, 1);
      expect(r.out, contains('host9          offline'));
      expect(r.out, contains('unreachable'));
      expect(
        r.err,
        contains(
          '1 host/layer(s) could not be probed — their state is UNKNOWN',
        ),
      );
      expect(stand.calls.single.first, 'ssh');
      expect(stand.calls.single, contains('nobody@192.0.2.9'));
    }, skip: _skip);

    test('BK-FST-17: a peer whose buildkit has no :skill-status is a row "not '
        'probed", named with what it has and tom_pull_binaries; non-zero '
        '[2026-12-24]', () async {
      fx.fleetYaml(h, twoHosts(root9: h));
      addTearDown(() => fx.fleetYaml(h, twoHosts()));
      final stand = FleetStandInSsh(
        reachable: {'nobody@192.0.2.9'},
        env: fx.env,
        remoteEnv: {...fx.env, 'PATH': '${p.dirname(oldBk)}:/usr/bin:/bin'},
      );
      final r = await fleetBk(
        h,
        [':skill-fleet-status', '--hosts', 'host9'],
        env: envFor(h),
        stand: stand,
        now: now,
      );
      expect(r.exit, 1);
      expect(
        r.out,
        contains('not probed: buildkit there has no :skill-status'),
      );
      expect(
        r.out,
        contains(
          'host9: found $oldBk (buildkit 1.37.0) - run tom_pull_binaries '
          'there',
        ),
      );
      expect(r.out, isNot(contains('STALE 1/6')));
      expect(stand.calls.last.last, 'bash -s', reason: 'the probe on stdin');
      expect(stand.calls.last, isNot(contains('-n')));
    }, skip: _skip);

    test(
      "BK-FST-18: a peer probed by its tree's buildkit (the binaries entry "
      'and its platform), through Git Bash with the bootstrap; a refusal '
      'is named; TOM_FLEET_WS_SUFFIX probes the test root [2026-12-24]',
      () async {
        final bk = p.join(
          h,
          'bin',
          'tom_binaries',
          'tom',
          'win32-x64',
          'buildkit.exe',
        );
        Directory(p.join(h, 'bin', 'tom_binaries')).createSync(recursive: true);
        addTearDown(
          () => Directory(
            p.join(h, 'bin', 'tom_binaries'),
          ).deleteSync(recursive: true),
        );
        stub(bk, '''
case "\$1" in help) exit 0 ;; esac
printf 'REPO\\t.\\troot\\tok\\t%s\\t0\\t-\\t0\\t-\\t0\\t-\\n' "\$TOM_REPOS_HOST"
printf 'REPO\\tstate/_ai\\tai\\tok\\tfff1111\\t0\\t-\\t0\\t-\\t0\\t${now - 3600}\\n'
printf 'PROBED\\t2\\n'
''');
        fx.fleetYaml(
          h,
          twoHosts(root9: h, shell: 'gitbash', platform: 'win32-x64'),
        );
        addTearDown(() => fx.fleetYaml(h, twoHosts()));
        final stand = FleetStandInSsh(
          reachable: {'nobody@192.0.2.9'},
          env: fx.env,
          remoteEnv: {...fx.env, 'PATH': '/usr/bin:/bin'},
        );
        final r = await fleetBk(
          h,
          [':skill-fleet-status', '--hosts', 'host9'],
          env: envFor(h),
          stand: stand,
          now: now,
        );
        expect(r.exit, 0, reason: '${r.out}\n${r.err}');
        expect(r.out, contains('host9          online    code  host9'));
        expect(r.out, contains('current  [1 repos]'));
        expect(r.out, contains('host9          online    ai    fff1111'));
        expect(r.out, contains('1h 0m ago'));
        expect(
          r.out,
          contains("probed by the host's buildkit (:skill-status): host9"),
        );
        expect(stand.calls.last.last, fleetWinBashStdin);
        expect(stand.stdins.last, startsWith('$fleetStdinBootstrap\n'));
        expect(stand.stdins.last, contains("TFS_BK='$bk'"));

        stub(bk, r'''
case "$1" in help) exit 0 ;; esac
echo "MANIFEST repos.yaml is not valid [ws-manifest]"
echo "the reason"
exit 2
''');
        final refused = await fleetBk(
          h,
          [':skill-fleet-status', '--hosts', 'host9'],
          env: envFor(h),
          stand: stand,
          now: now,
        );
        expect(refused.exit, 1);
        expect(
          refused.out,
          contains(
            'buildkit :skill-status refused there: exit 2, MANIFEST repos.yaml '
            'is not valid [ws-manifest] the reason',
          ),
        );

        final suffixed = await fleetBk(
          h,
          [':skill-fleet-status', '--hosts', 'host9'],
          env: envFor(h, {'TOM_FLEET_WS_SUFFIX': '_wsnew'}),
          stand: stand,
          now: now,
        );
        expect(suffixed.exit, 1);
        expect(
          suffixed.err,
          contains('TEST ROOTS: TOM_FLEET_WS_SUFFIX=_wsnew'),
        );
        expect(
          suffixed.out,
          contains('no tree at ${p.dirname(h)}_wsnew/${p.basename(h)}'),
        );
      },
      skip: _skip,
    );

    test(
      'BK-FST-19: the output equals the script\'s on the same tree '
      '(tom_fleet_status.sh, --hosts host1, the same now) [2026-12-24]',
      () async {
        final script = p.join(
          fleetSkills!,
          'tom_fleet_status',
          'tom_fleet_status.sh',
        );
        final env = envFor(h, {'TFS_NOW_OVERRIDE': '$now'});
        final sh = fleetBash([script, '--hosts', 'host1'], env: env, cwd: h);
        if (!sh.out.contains('VIA') && !sh.out.contains('probed by')) {
          markTestSkipped('the script found no buildkit with :skill-status');
          return;
        }
        final dart = await fleetBk(
          h,
          [':skill-fleet-status', '--hosts', 'host1'],
          env: env,
          now: now,
        );
        expect(dart.out, sh.out);
        expect(dart.err, sh.err);
        expect(dart.exit, sh.exit);
      },
      skip: _skip ?? (fleetPython ? null : 'python3 with PyYAML is missing'),
    );

    test('BK-FST-20: a repo-based quest of _ai the host has is a row of the '
        'ai layer [2026-12-24]', () async {
      final ai = p.join(h, 'state', '_ai');
      File(p.join(ai, 'quest_repos', 'qr.quest.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('type: repo\nurl: git@x:qr.git\nbranch: main\n');
      File(
        p.join(ai, 'quest_repos', 'bad id.quest.yaml'),
      ).writeAsStringSync('type: repo\nurl: u\n');
      File(p.join(ai, 'quest_repos', 'mq.quest.yaml')).writeAsStringSync(
        'type: multi\nrepo: {name: shared, url: git@x:s.git}\n',
      );
      fx.git(fx.base.path, [
        'clone',
        '-q',
        p.join(fx.remotes, 'lib.git'),
        p.join(ai, 'quests', 'qr'),
      ]);
      addTearDown(() {
        Directory(p.join(ai, 'quest_repos')).deleteSync(recursive: true);
        Directory(p.join(ai, 'quests', 'qr')).deleteSync(recursive: true);
      });
      final reg = fleetAiQuestRegistry(ai);
      expect(
        [for (final q in reg) '${q.id}:${q.type}:${q.branch}:${q.bare}'],
        ['mq:multi:quest/mq:.quest-repos/shared.git', 'qr:repo:main:-'],
      );
      final quests = fleetAiQuests(h, 'host1');
      expect(
        quests,
        'state/_ai/quests/mq|quest/mq|state/_ai/.quest-repos/shared.git\n'
        'state/_ai/quests/qr|main|-',
      );
      final probe = await fleetLocalProbe(
        root: h,
        host: 'host1',
        quests: quests,
        environment: fx.env,
      );
      expect(field(probe, 'state/_ai/quests/qr', 2), 'quest');
      expect(field(probe, 'state/_ai/quests/mq', 2), '', reason: 'not here');
      final s = fleetLayerSummary('ai', 24, probe, now);
      expect(s.repos, 2);
    }, skip: _skip);

    test('BK-FST-21: a level tree - exit 0, it says so, nothing listed as not '
        'level [2026-12-24]', () async {
      levelTree();
      final r = await fleetBk(
        h,
        [':skill-fleet-status', '--hosts', 'host1'],
        env: envFor(h),
        now: now,
      );
      expect(r.exit, 0, reason: '${r.out}\n${r.err}');
      expect(r.out, contains('are level'));
      expect(r.out, isNot(contains('repositories that are not level')));
    }, skip: _skip);
  });

  group('verify', () {
    test('BK-FST-22: every registry host is a row - measured, no _ai clone, '
        'unreachable - the gaps named in the summary; a clean fleet is '
        'VERIFIED; a reporter that fails is a defect, not an absence '
        '[2026-12-24]', () async {
      final v = p.join(fx.base.path, 'verify');
      final ai = p.join(v, '_ai');
      Directory(p.join(v, '.tom')).createSync(recursive: true);
      File(
        p.join(v, '.tom', 'tom_root.yaml'),
      ).writeAsStringSync('version: 1\n');
      File(p.join(v, '.tom', 'machine_id')).writeAsStringSync('host1\n');
      File(p.join(ai, 'schemas', 'test_todo_schema_guard.py'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('print("case one")\nprint("8/8 passed")\n');
      File(p.join(ai, '.github', 'workflows', 'todo-schema.yml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync("        jsonschema: ['4.10.3', 'latest']\n");
      fx.git(v, ['init', '-q', '-b', 'main', ai]);
      fx.git(ai, ['add', '-A']);
      fx.git(ai, ['commit', '-q', '-m', 'seed']);
      final head = fx.git(ai, ['rev-parse', '--short', 'HEAD']);
      final reporter = p.join(
        v,
        '.claude',
        'skills',
        '_lib',
        'report_todo_corpus_sweep.sh',
      );
      File(reporter)
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          'echo "[info]   todo-corpus sweep: validating the *.todo.yaml '
          'corpus under /ws"\n',
        );
      final empty = p.join(fx.base.path, 'verify_empty');
      Directory(empty).createSync();
      void fleet(List<Map<String, Object>> hosts) {
        final b = StringBuffer('version: 1\ndriver: host1\nhosts:\n');
        for (final x in hosts) {
          b
            ..writeln('  - id: ${x['id']}')
            ..writeln('    hostnames: ["fixture-${x['id']}"]')
            ..writeln('    ssh: ${x['ssh']}')
            ..writeln('    root: ${x['root']}')
            ..writeln('    shell: ${x['shell'] ?? 'bash'}');
        }
        File(p.join(v, '.tom', 'fleet.yaml')).writeAsStringSync('$b');
      }

      fleet([
        {'id': 'host1', 'ssh': 'a@one', 'root': v},
        {'id': 'host2', 'ssh': 'a@two', 'root': empty},
        {'id': 'host3', 'ssh': 'a@three', 'root': v},
        {'id': 'host4', 'ssh': 'a@four', 'root': v, 'shell': 'gitbash'},
      ]);
      final stand = FleetStandInSsh(
        reachable: {'a@two', 'a@four'},
        env: fx.env,
      );
      final r = await fleetBk(
        v,
        [':skill-fleet-verify'],
        env: envFor(v),
        stand: stand,
      );
      expect(r.exit, 1, reason: '${r.out}\n${r.err}');
      expect(r.out, contains('host1          local     $head'));
      expect(r.out, contains('8/8 passed'));
      expect(r.out, contains('host2          online    ?'));
      expect(r.out, contains('NOT MEASURED (no _ai clone)'));
      expect(r.out, contains('host3          offline'));
      expect(r.out, contains('host4          online    $head'));
      expect(
        r.err,
        contains(
          '2/4 hosts measured; NOT MEASURED: host2 (no _ai clone),host3 '
          '(unreachable)',
        ),
      );
      expect(r.err, contains('Those hosts were not checked.'));
      final gitBashCall = stand.calls.lastWhere((c) => c.contains('a@four'));
      expect(gitBashCall.last, startsWith('$fleetWinBash "cd '));
      expect(gitBashCall.last, contains(";echo '@@HEAD';"));

      fleet([
        {'id': 'host1', 'ssh': 'a@one', 'root': v},
      ]);
      final clean = await fleetBk(v, [':skill-fleet-verify'], env: envFor(v));
      expect(clean.exit, 0, reason: '${clean.out}\n${clean.err}');
      expect(
        clean.out,
        contains('VERIFIED — 1/1 hosts measured, all suites green'),
      );
      if (fleetPython) {
        final sh = fleetBash(
          [p.join(fleetSkills!, 'tom_fleet_verify', 'tom_fleet_verify.sh')],
          env: envFor(v),
          cwd: v,
        );
        expect(clean.out, sh.out);
        expect(clean.err, sh.err);
        expect(clean.exit, sh.exit);
      }

      File(reporter).writeAsStringSync(
        'echo "[info]   todo-corpus sweep: validating the *.todo.yaml corpus '
        'under /ws"\necho "[warn]   todo-corpus sweep: the corpus above does '
        'not validate."\nexit 1\n',
      );
      final defect = await fleetBk(v, [':skill-fleet-verify'], env: envFor(v));
      expect(defect.exit, 1);
      expect(defect.out, contains('defect'));
      expect(defect.err, contains('corpus defect reported by: host1'));
      File(reporter).deleteSync();
      final absent = await fleetBk(v, [':skill-fleet-verify'], env: envFor(v));
      expect(absent.exit, 1);
      expect(absent.out, contains('skip:no-reporter'));
      expect(
        fleetSweepVerdict(
          'todo-corpus sweep: reporter absent from this clone',
        ).verdict,
        'skip:no-reporter',
      );
      expect(
        absent.err,
        contains('NOT MEASURED: host1 (sweep skip:no-reporter)'),
      );
    }, skip: _skip);
  });
}
