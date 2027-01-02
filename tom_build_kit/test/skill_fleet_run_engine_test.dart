// The fleet run's engine (build_tom 04_wst2): the cases of
// fleet_fx_fleet_run_plan_test.dart (suffix, plan, rounds, dirty, composite, fleetrun),
// fleet_fx_fleet_network_report_test.dart (report, notes, the staleness preflight),
// fleet_fx_build_watchdog_test.dart (ok, status, timeout, disabled) and the VPN refusal,
// on the stand-ins of helpers/skill_fleet_run_stub.dart: no network, no ssh.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_log.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_run/fleet_run_commands.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_walk.dart';

import 'helpers/skill_fleet_run_stub.dart';

const _base = FleetRunOptions(from: 'mac1', noStaleness: true);

FleetHost _host(String id, String root, {String shell = 'bash'}) {
  final h = fleetRunTestRegistry.firstWhere((h) => h.id == id);
  return FleetHost(id: id, ssh: h.ssh, root: root, shell: shell);
}

void main() {
  late Directory scratch;
  setUp(() {
    scratch = Directory(
      Directory.systemTemp.createTempSync('bk_frn_').resolveSymbolicLinksSync(),
    );
  });
  tearDown(() => scratch.deleteSync(recursive: true));

  group('BK-FRN-10 the commands a host gets (case suffix)', () {
    test('BK-FRN-10a a peer, a Git Bash peer, the driver, a command', () async {
      final bed = FleetRunTestBed(
        options: _base.copyWith(dryRun: true, suffix: '_wsnew'),
      );
      final run = bed.real();
      await run.runOnHost(
        _host('linux1', '/srv/fleet_wsnew/myroot'),
        'tom_x_stub',
        ['--flag'],
      );
      await run.runOnHost(
        _host('win1', '/c/work_wsnew/myroot', shell: 'gitbash'),
        'tom_x_stub',
      );
      await run.runOnHost(
        _host('mac1', '/Users/me/Code_wsnew/myroot'),
        'tom_x_stub',
      );
      await run.runCmdOnHost(
        _host('linux1', '/srv/fleet_wsnew/myroot'),
        'bash build.sh',
      );
      final out = '${bed.out}';
      expect(
        out,
        contains(
          "cd '/srv/fleet_wsnew/myroot' && "
          "TOM_WS_ROOT='/srv/fleet_wsnew/myroot' "
          "GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig' TOM_FR_FLEET_RUN=1 "
          "TOM_FR_ROLE=peer bash '/srv/fleet_wsnew/myroot/.claude/skills/tom_x_stub/"
          "tom_x_stub.sh' --flag",
        ),
      );
      expect(
        out,
        contains(
          'bash.exe" -lc "cd \'/c/work_wsnew/myroot\' && '
          "TOM_WS_ROOT='/c/work_wsnew/myroot' "
          "GIT_CONFIG_GLOBAL='/c/work_wsnew/gitconfig' TOM_FR_FLEET_RUN=1 "
          'TOM_FR_ROLE=peer',
        ),
      );
      expect(
        out,
        contains(
          "TOM_WS_ROOT='/Users/me/Code_wsnew/myroot' "
          "GIT_CONFIG_GLOBAL='/Users/me/Code_wsnew/gitconfig' "
          'TOM_FR_FLEET_RUN=1 TOM_FR_ROLE=driver bash '
          '/Users/me/Code_wsnew/myroot/.claude/skills/'
          'tom_x_stub/tom_x_stub.sh',
        ),
      );
      expect(
        out,
        contains(
          "cd '/srv/fleet_wsnew/myroot' && export "
          "TOM_WS_ROOT='/srv/fleet_wsnew/myroot' "
          "GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig' && bash build.sh",
        ),
      );
    });

    test('BK-FRN-10b without a suffix no test environment', () async {
      final bed = FleetRunTestBed(options: _base.copyWith(dryRun: true));
      await bed.real().runOnHost(
        _host('linux1', '/srv/fleet/myroot'),
        'tom_x_stub',
      );
      expect('${bed.out}', isNot(contains('GIT_CONFIG_GLOBAL')));
      expect('${bed.out}', contains('DRY-RUN [linux1 ssh user2@10.20.30.1]:'));
    });
  });

  group('BK-FRN-11 the dry-run plan (case plan)', () {
    test('BK-FRN-11a --hosts, the test roots, the report', () async {
      final bed = FleetRunTestBed(
        options: _base.copyWith(
          dryRun: true,
          hosts: 'mac1,linux1,win1',
          suffix: '_wsnew',
        ),
      );
      final run = bed.real();
      expect(await run.buildPlan(false), isTrue);
      run.renderRunReport('t');
      final out = bed.all;
      expect(
        out,
        contains('plan: mac1 (local) root /Users/me/Code_wsnew/myroot'),
      );
      expect(
        out,
        contains(
          'plan: linux1 (ssh user2@10.20.30.1) root /srv/fleet_wsnew/myroot',
        ),
      );
      expect(
        out,
        contains('plan: win1 (ssh user3@10.20.30.6) root /c/work_wsnew/myroot'),
      );
      expect(out, contains('TEST ROOTS: TOM_FLEET_WS_SUFFIX=_wsnew'));
      expect(out, isNot(contains('plan: linux2')));
      expect(out, contains('linux2         unknown   skipped'));
      expect(out, contains('VPN: dry-run'));
    });

    test(
      'BK-FRN-11b all four without --hosts; an AI plan leaves win1 out',
      () async {
        final bed = FleetRunTestBed(options: _base.copyWith(dryRun: true));
        await bed.real().buildPlan(false);
        expect(RegExp('plan: ').allMatches('${bed.out}'), hasLength(4));
        expect(
          '${bed.out}',
          contains(
            'plan: linux1 (ssh user2@10.20.30.1) root /srv/fleet/myroot',
          ),
        );
        expect(bed.all, isNot(contains('TEST ROOTS')));
        final ai = FleetRunTestBed(options: _base.copyWith(dryRun: true));
        await ai.real().buildPlan(true);
        expect('${ai.out}', isNot(contains('plan: win1')));
        expect('${ai.out}', contains('skip win1 — host flagged ai:false'));
      },
    );
  });

  group('BK-FRN-34 the rules of repo_skills.md § 2.4 in the passes', () {
    test('BK-FRN-34a a peer that is writing stops the code layer before any '
        'pass (rule 11); the AI layer is not checked [2026-12-29]', () async {
      final bed = FleetRunTestBed();
      final run = bed.stubbed()
        ..offline = {}
        ..busy = {'linux1'};
      expect(await run.run('tom_sub_stub', false), 1);
      expect(run.calls, isEmpty);
      expect(run.dirtyCalls, 0);
      final out = '${bed.out}';
      expect(out, contains('code pass not run: a peer is writing (rule 11)'));
      expect(out, contains('linux1         online    failed'));
      final ai = FleetRunTestBed().stubbed()
        ..offline = {}
        ..busy = {'linux1'};
      expect(await ai.run('tom_sub_stub', true), 0);
      expect(ai.calls, isNotEmpty);
    });

    test(
      'BK-FRN-34b a sub-skill that follows the target: the driver first, '
      'then the target, then the peers with --targets; a later round reads '
      "origin's target before the driver's pass (rules 3, 9) [2026-12-29]",
      () async {
        final bed = FleetRunTestBed();
        final run = bed.stubbed()..offline = {};
        expect(await run.run('tom_reconcile_code', false), 0);
        expect(run.calls, [
          for (final t in ['head', 'origin']) ...[
            if (t == 'origin') 'target:origin',
            'tom_reconcile_code@mac1',
            if (t == 'head') 'target:head',
            'tom_reconcile_code@linux2',
            'tom_reconcile_code@linux1',
            'tom_reconcile_code@win1',
          ],
        ]);
        expect(run.withFlags, [
          for (final t in ['head', 'origin']) ...[
            'tom_reconcile_code@mac1',
            for (final peer in ['linux2', 'linux1', 'win1'])
              'tom_reconcile_code@$peer --targets=ztmp/targets_$t.tsv',
          ],
        ]);
        // A sub-skill that does not follow a target walks every host as before.
        final other = FleetRunTestBed().stubbed()..offline = {};
        await other.run('tom_sub_stub', false);
        expect(other.targets, isEmpty);
      },
    );

    test('BK-FRN-34c the conflicts every host prints (TOM_CONFLICT) go into '
        'ONE decision document after the report: exit 3 (rule 5) '
        '[2026-12-29]', () async {
      final ws = Directory(p.join(scratch.path, 'ws'))..createSync();
      final bed = FleetRunTestBed(driverRoot: ws.path);
      final run = bed.stubbed()
        ..offline = {}
        ..conflictOn = {
          'tom_sub_stub@linux1':
              'TOM_CONFLICT\trepo_a\tlib/a.dart\t'
              'aaa1111\tbbb2222\tccc3333',
        };
      expect(await run.run('tom_sub_stub', false), 3);
      final out = '${bed.out}';
      final m = RegExp(
        r'^TOM_DIRTY_DECISION_DOC=(.+)$',
        multiLine: true,
      ).firstMatch(out);
      expect(m, isNotNull, reason: out);
      final doc = m!.group(1)!;
      expect(doc, endsWith('_conflicts.md'));
      expect(File(doc).existsSync(), isTrue);
      // Reported in both rounds, it is one question.
      final tsv = File('${doc.substring(0, doc.length - 3)}.tsv');
      expect(tsv.readAsLinesSync(), [
        'linux1\tCONFLICT\trepo_a\tlib/a.dart\taaa1111\tbbb2222\tccc3333',
      ]);
      expect(
        out,
        contains(
          'conflicts of real changes: 1 repository(ies) on '
          'linux1 - aborted, nothing changed',
        ),
      );
      expect(out.indexOf('FLEET RUN REPORT'), lessThan(m.start));
      expect(
        bed.all,
        contains(
          'DECISION NEEDED — conflicts of real '
          'changes',
        ),
      );
    });
  });

  group('BK-FRN-12 the symmetric passes and the report (case rounds)', () {
    test(
      'BK-FRN-12a two passes, driver first; the offline host not covered',
      () async {
        final bed = FleetRunTestBed();
        final run = bed.stubbed();
        final rc = await run.run('tom_sub_stub', false);
        expect(run.calls, [
          for (var i = 0; i < 2; i++) ...[
            'tom_sub_stub@mac1',
            'tom_sub_stub@linux1',
            'tom_sub_stub@win1',
          ],
        ]);
        final out = '${bed.out}';
        expect(
          out,
          contains('network: 3 online (mac1 linux1 win1), 1 offline (linux2)'),
        );
        expect(
          out.indexOf('network: 3 online'),
          lessThan(out.indexOf('round 1 / 2')),
        );
        expect(out, contains('linux2         offline   not-run'));
        expect(out, contains('NOT covered : 1 — linux2'));
        expect(rc, 1);
        expect(out, contains('driver: mac1'));
        expect(bed.all.toLowerCase(), isNot(contains('lock')));
        expect(bed.all.toLowerCase(), isNot(contains('phase')));
      },
    );

    test(
      'BK-FRN-12b all online and ok: exit 0, CONVERGED, the entries note',
      () async {
        final bed = FleetRunTestBed();
        final run = bed.stubbed()..offline = {};
        expect(await run.run('tom_sub_stub', false), 0);
        expect('${bed.out}', contains('CONVERGED'));
        expect(
          '${bed.out}',
          contains("only the root repository's HEAD was compared"),
        );
      },
    );

    test('BK-FRN-12c a failure in pass 1 is sticky', () async {
      final bed = FleetRunTestBed();
      final run = bed.stubbed()
        ..offline = {}
        ..failOn = {'tom_sub_stub@linux1#3'};
      expect(await run.run('tom_sub_stub', false), 1);
      expect('${bed.out}', contains('linux1         online    failed'));
    });

    test(
      'BK-FRN-12d --rounds 1 is one pass; --strict stops before any',
      () async {
        final one = FleetRunTestBed(
          options: _base.copyWith(rounds: 1),
        ).stubbed()..offline = {};
        await one.run('tom_sub_stub', false);
        expect(one.calls, hasLength(4));
        final strict = FleetRunTestBed(options: _base.copyWith(strict: true))
            .stubbed();
        expect(await strict.run('tom_sub_stub', false), 1);
        expect(strict.calls, isEmpty);
      },
    );
  });

  group('BK-FRN-13 uncommitted work (case dirty)', () {
    test('BK-FRN-13a a code run stops with exit 3 before any pass', () async {
      final bed = FleetRunTestBed();
      final run = bed.stubbed()
        ..offline = {}
        ..dirtyRc = 3;
      expect(await run.run('tom_sub_stub', false), 3);
      expect(run.calls, isEmpty);
      expect(run.dirtyCalls, 1);
      expect(bed.all, isNot(contains('FLEET RUN REPORT')));
    });

    test('BK-FRN-13b an AI run does not ask and sweeps once', () async {
      final run = FleetRunTestBed().stubbed()
        ..offline = {}
        ..dirtyRc = 3;
      expect(await run.run('tom_ai_sub', true), 0);
      expect(run.dirtyCalls, 0);
      expect(run.sweeps, 1);
    });
  });

  group('BK-FRN-14 the composite (case composite)', () {
    test(
      'BK-FRN-14a code over four twice, AI over three twice, one sweep',
      () async {
        final bed = FleetRunTestBed();
        final run = bed.stubbed()..offline = {};
        expect(await run.runComposite('tom_code_stub', 'tom_ai_sub'), 0);
        const code = ['mac1', 'linux2', 'linux1', 'win1'];
        const ai = ['mac1', 'linux2', 'linux1'];
        expect(run.calls, [
          for (var i = 0; i < 2; i++) ...code.map((h) => 'tom_code_stub@$h'),
          for (var i = 0; i < 2; i++) ...ai.map((h) => 'tom_ai_sub@$h'),
          'sweep',
        ]);
        expect(
          RegExp('FLEET RUN REPORT').allMatches('${bed.out}'),
          hasLength(1),
        );
        expect('${bed.out}', contains('win1           online    ok'));
      },
    );

    test('BK-FRN-14b uncommitted code work stops both halves', () async {
      final run = FleetRunTestBed().stubbed()
        ..offline = {}
        ..dirtyRc = 3;
      expect(await run.runComposite('tom_code_stub', 'tom_ai_sub'), 3);
      expect(run.calls, isEmpty);
    });
  });

  group('BK-FRN-15 a sub-skill sees TOM_FR_FLEET_RUN=1 (case fleetrun)', () {
    void stubSkill(String root) {
      final dir = Directory(p.join(root, '.claude', 'skills', 'tom_probe_stub'))
        ..createSync(recursive: true);
      final f = File(p.join(dir.path, 'tom_probe_stub.sh'))
        ..writeAsStringSync(
          '#!/usr/bin/env bash\n'
          r'echo "fleet=${TOM_FR_FLEET_RUN:-0} root=${TOM_WS_ROOT:-unset} '
          r'cfg=${GIT_CONFIG_GLOBAL##*/} args=$*"'
          '\n',
        );
      Process.runSync('chmod', ['+x', f.path]);
    }

    test('BK-FRN-15a on the driver row, with the forwarded flags', () async {
      final stand = p.join(scratch.path, 'ws');
      stubSkill(stand);
      final bed = FleetRunTestBed(driverRoot: stand);
      final env = {...Platform.environment, 'TOM_WS_ROOT': stand}
        ..remove('TOM_FR_FLEET_RUN');
      final rc = await bed.real(environment: env, processes: true).runOnHost(
        _host('mac1', '/registry/spelling'),
        'tom_probe_stub',
        ['--x'],
      );
      expect(rc, 0);
      expect('${bed.out}', contains('fleet=1 root=$stand'));
      expect('${bed.out}', contains('args=--x'));
    });

    test('BK-FRN-15b in a test root: that root and its git config', () async {
      final root = p.join(scratch.path, 'Code_wsnew', 'myroot');
      stubSkill(root);
      final bed = FleetRunTestBed(options: _base.copyWith(suffix: '_wsnew'));
      final env = {...Platform.environment}..remove('TOM_FR_FLEET_RUN');
      await bed
          .real(environment: env, processes: true)
          .runOnHost(_host('mac1', root), 'tom_probe_stub');
      expect('${bed.out}', contains('fleet=1 root=$root cfg=gitconfig'));
    });

    test('BK-FRN-15c a local sub-skill that is not executable fails', () async {
      final bed = FleetRunTestBed(driverRoot: scratch.path);
      final rc = await bed
          .real(processes: true)
          .runOnHost(_host('mac1', '/x'), 'tom_none');
      expect(rc, 1);
      expect('${bed.err}', contains('mac1: local sub-skill not executable:'));
    });
  });

  group('BK-FRN-16 the report and the notes (cases report, notes)', () {
    FleetRun seeded(FleetRunTestBed bed) {
      final run = bed.real()
        ..vpnState = 'up'
        ..vpnDetail = '10.20.30.7 in 10.20.30.0/24';
      run.ledger
        ..net('mac1', 'local')
        ..result('mac1', 'ok')
        ..net('linux2', 'online')
        ..result('linux2', 'ok')
        ..net('linux1', 'online')
        ..result('linux1', 'failed')
        ..net('win1', 'offline');
      return run;
    }

    test('BK-FRN-16a every host with its network and result', () {
      final bed = FleetRunTestBed();
      final run = seeded(bed);
      expect(run.runReport('tom_full_reconcile'), isFalse);
      final out = '${bed.out}';
      for (final h in ['mac1', 'linux2', 'linux1', 'win1']) {
        expect(out, contains(h));
      }
      expect(out, contains('win1           offline   not-run'));
      expect(out, contains('linux1         online    failed'));
      expect(out, contains('covered     : 3 — mac1 linux2 linux1'));
      expect(out, contains('VPN: up — 10.20.30.7 in 10.20.30.0/24'));
      expect(out, isNot(contains('ADVISORY')));
    });

    test(
      'BK-FRN-16b a note reaches the summary and does not move the verdict',
      () {
        final bed = FleetRunTestBed();
        final run = bed.real();
        run.ledger
          ..net('mac1', 'local')
          ..result('mac1', 'ok');
        run.notes.add(
          'todo-corpus: the corpus does NOT validate — see the sweep above',
        );
        expect(run.runReport('x'), isTrue);
        expect(
          '${bed.out}',
          contains('ADVISORY (does not affect the result above):'),
        );
        expect(
          '${bed.out}',
          contains('    * todo-corpus: the corpus does NOT validate'),
        );
      },
    );

    test(
      'BK-FRN-16c the staleness preflight: measured, then the stub',
      () async {
        final stand = p.join(scratch.path, 'ws');
        final script = File(
          p.join(
            stand,
            '.claude',
            'skills',
            'tom_fleet_status',
            'tom_fleet_status.sh',
          ),
        )..createSync(recursive: true);
        script.writeAsStringSync(r'''
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  case "$1" in --findings) out="$2"; shift 2 ;; *) shift ;; esac
done
printf 'threshold\t24\nstale\twin1\tcode\t465\t61d\tSTALE\n' > "$out"
exit 1
''');
        Process.runSync('chmod', ['+x', script.path]);
        final bed = FleetRunTestBed(
          options: _base.copyWith(noStaleness: false),
          driverRoot: stand,
        );
        final run = bed.real(processes: true);
        await run.stalenessPreflight(false);
        expect(
          run.notes.all.join(),
          contains('win1 (code) was 465 commit(s) behind'),
        );
        expect(
          Directory(p.join(stand, 'ztmp'))
              .listSync()
              .where((e) => p.basename(e.path).startsWith('fleet_staleness_')),
          isEmpty,
        );
        script.parent.deleteSync(recursive: true);
        run.notes.reset();
        await run.stalenessPreflight(false);
        await run.stalenessPreflight(false);
        await run.stalenessPreflight(true);
        expect(run.notes.all, hasLength(1));
        expect(run.notes.all.single, startsWith('staleness: not measured'));
        expect('${bed.err}', contains('NOT MEASURED'));
      },
    );
  });

  group('BK-FRN-17 the VPN preflight refuses a false green', () {
    test('BK-FRN-17a down: no plan, exit 1, said once', () async {
      final bed = FleetRunTestBed(options: _base);
      final run = FleetRun(
        options: _base,
        log: bed.log,
        registry: fleetRunTestRegistry,
        localId: 'mac1',
        runner: fleetRunNoProcess,
        localAddresses: () async => ['192.168.1.24', '127.0.0.1'],
      );
      expect(await run.run('tom_sub', false), 1);
      expect(run.vpnState, 'down');
      expect(
        '${bed.err}',
        contains('the fleet VPN is DOWN on this machine (mac1)'),
      );
      expect('${bed.err}', contains('Found instead: 192.168.1.24 127.0.0.1'));
      expect(await run.vpnPreflight(), isFalse);
      expect(RegExp('VPN is DOWN').allMatches('${bed.err}'), hasLength(1));
    });

    test('BK-FRN-17b up and unknown let the run go on', () async {
      for (final (addrs, state) in [
        (['10.20.30.7'], 'up'),
        (<String>[], 'unknown'),
      ]) {
        final run = FleetRun(
          options: _base,
          log: SkillLog(out: StringBuffer(), err: StringBuffer()),
          registry: fleetRunTestRegistry,
          localId: 'mac1',
          runner: fleetRunNoProcess,
          localAddresses: () async => addrs,
        );
        expect(await run.vpnPreflight(), isTrue);
        expect(run.vpnState, state);
      }
    });
  });

  group('BK-FRN-18 the build watchdog (fleet_fx_build_watchdog_test.dart)', () {
    Future<int> watch(int budget, String script, StringBuffer err) =>
        fleetRunWithWatchdog(
          budget,
          'job',
          (kill) => fleetRunStreamProcess(StringBuffer(), err)('bash', [
            '-c',
            script,
          ], kill: kill),
          warn: (l) => err.writeln('[warn] $l'),
        );

    test('BK-FRN-18a ok and a status pass through', () async {
      expect(await watch(30, 'exit 0', StringBuffer()), 0);
      expect(await watch(30, 'exit 7', StringBuffer()), 7);
    });

    test('BK-FRN-18b a hung command: 124, the tree reaped', () async {
      final marker = p.join(scratch.path, 'finished.marker');
      final err = StringBuffer();
      final sw = Stopwatch()..start();
      final rc = await watch(2, "sleep 20; touch '$marker'", err);
      expect(rc, 124);
      expect(sw.elapsed.inSeconds, lessThanOrEqualTo(12));
      expect('$err', contains('watchdog: job exceeded 2s wall-clock'));
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(File(marker).existsSync(), isFalse);
    });

    test('BK-FRN-18c budget 0 runs unbounded', () async {
      expect(await watch(0, 'exit 5', StringBuffer()), 5);
    });

    test('BK-FRN-18d a plain command on a host under the watchdog', () async {
      final bed = FleetRunTestBed(driverRoot: scratch.path);
      final run = bed.real(processes: true);
      final h = _host('mac1', scratch.path);
      expect(await run.runCmdOnHost(h, 'echo here; pwd'), 0);
      expect('${bed.out}', contains('here\n${scratch.path}'));
      expect(await run.runCmdOnHost(h, 'sleep 20', watchdogSeconds: 1), 124);
      expect('${bed.err}', contains('watchdog: mac1 exceeded 1s'));
    });
  });

  test('BK-FRN-19 the election on a plan (_fr_elect_builders)', () async {
    final bed = FleetRunTestBed();
    final run = bed.stubbed()..offline = {'linux1'};
    await run.buildPlan(false);
    final e = run.electBuilders();
    expect(
      [
        for (var i = 0; i < run.plan.hosts.length; i++)
          if (e.elected[i]) run.plan.hosts[i].id,
      ],
      ['mac1', 'linux2', 'win1'],
    );
  });
}
