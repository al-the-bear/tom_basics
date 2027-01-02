/// The fleet fixture `test_symmetric_code_convergence.sh`, ported (al_the_bear
/// 05a_wst1a2d): `tom_full_reconcile_code` converges a fleet of independent
/// clones by the symmetric double round-trip (workspace layout
/// part-fleet-skills, al_the_bear 10a_wslayout-2).
///
/// Three hosts ([SkillHosts]) with a registry; the stand-in ssh runs a peer's
/// command in that host's tree on this machine, so the real skill runs end to
/// end: the plan, the test-tree guard on every host, the staleness,
/// merge-driver and dirty-work preflights, the passes (tom_reconcile_code on
/// each host), the convergence check and the run report. The divergence of
/// every case: unpushed commits in libs/lib on host1 and host3 (the same
/// repository), code/app on host2, code/app/inner on host3 and the root on
/// host2.
///
/// Test IDs: BK-FXS-68..74.
@TestOn('posix')
// The skills run as processes, a fleet run over several hosts: slow on a
// loaded host.
@Timeout(Duration(minutes: 30))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_convergence.dart';
import 'helpers/fleet_fixture.dart';

void main() {
  test(
    'BK-FXS-68: verdict - _fr_guard_verdict maps the guard\'s answers: rc 0 '
    'with the OK line ok, without it failed, rc 2 refused, rc 127 and no '
    'script through PowerShell (rc 1) unmeasured [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib('''
emit ok "\$(_fr_guard_verdict 0 'TOM_TEST_TREE_GUARD_OK /x')"
emit noline "\$(_fr_guard_verdict 0 '')"
emit refused "\$(_fr_guard_verdict 2 'refused - the root ...')"
emit r127 "\$(_fr_guard_verdict 127 '')"
emit ps "\$(_fr_guard_verdict 1 'bash: .claude/skills/_lib/test_tree_guard.sh: No such file or directory')"
''');
      expect(p['ok'], 'ok');
      expect(p['noline'], 'failed');
      expect(p['refused'], 'refused');
      expect(p['r127'], 'unmeasured');
      expect(p['ps'], 'unmeasured');
    },
  );

  group('converge, then quiet', () {
    late ConvergenceFleet f;
    setUpAll(() async {
      if (convergenceSkip != null) return;
      f = await ConvergenceFleet.create('symmetric_converge');
      f.diverge();
    });

    test(
      'BK-FXS-69: converge - the diverging, unpushed commits converge in the '
      'two passes: every repository level on the three hosts and origin, '
      'both lib commits in it; exit 0, 3 hosts covered [2027-01-02]',
      skip: convergenceSkip,
      () async => expectConverged(f, await f.full(f.hosts.host(1))),
    );

    test(
      'BK-FXS-70: quiet - a second run exits 0 and changes no repository '
      '[2027-01-02]',
      skip: convergenceSkip,
      () async {
        final before = f.snapshot();
        final (rc, out) = await f.full(f.hosts.host(1));
        expect(rc, 0, reason: out);
        expect(f.snapshot(), before);
      },
    );
  });

  final bundle = realAiMergeDriverBundle;
  test(
    'BK-FXS-71: composite - tom_full_reconcile: the same divergence plus _ai '
    'commits on host2 and host3; the code layer, then the AI layer converge, '
    'ONE run report [2027-01-02]',
    skip:
        convergenceSkip ??
        (bundle == null || !File(bundle).existsSync()
            ? 'this tree has no built _ai merge drivers '
                  '(tom_binaries/merge_drivers/ai_merge_drivers.cjs)'
            : null),
    () async {
      final f = await ConvergenceFleet.create('symmetric_composite');
      f.diverge();
      final h = f.hosts;
      for (var n = 1; n <= 3; n++) {
        final bin = p.join(h.host(n), 'bin', 'tom_binaries');
        Directory(p.join(bin, 'merge_drivers')).createSync(recursive: true);
        File(bundle!)
            .copySync(p.join(bin, 'merge_drivers', 'ai_merge_drivers.cjs'));
        File(p.join(bin, '.git', 'info', 'exclude'))
            .writeAsStringSync('/merge_drivers/\n', mode: FileMode.append);
      }
      f.git.commitFile(
        p.join(h.host(2), 'state', '_ai'),
        'note_host2.md',
        'host2',
        'ai: host2',
      );
      f.git.commitFile(
        p.join(h.host(3), 'state', '_ai'),
        'note_host3.md',
        'host3',
        'ai: host3',
      );
      final (rc, out) = await f.full(h.host(1), skill: 'tom_full_reconcile');
      expect(rc, 0, reason: out);
      expect(f.allLevel(), isTrue, reason: 'the code layer converged');
      expect(h.level('state/_ai', 'state'), isTrue);
      expect(h.hasSubject('state', 'ai: host2'), isTrue);
      expect(h.hasSubject('state', 'ai: host3'), isTrue);
      final lines = out.split('\n');
      final code = lines.indexWhere((l) => l.contains('tom_reconcile_code'));
      final ai = lines.indexWhere(
        (l) => l.contains('tom_reconcile_ai') && !l.contains('composite'),
      );
      expect(
        code >= 0 && ai >= 0 && code < ai,
        isTrue,
        reason: 'code first, then AI',
      );
      expect(lines.where((l) => l.contains('FLEET RUN REPORT')), hasLength(1));
    },
  );

  test(
    'BK-FXS-72: one_round - --rounds 1 is not enough: the last host holds '
    'the union, the first does not yet have the last one\'s commit '
    '[2027-01-02]',
    skip: convergenceSkip,
    () async {
      final f = await ConvergenceFleet.create('symmetric_one_round');
      f.diverge();
      await f.full(f.hosts.host(1), args: ['--rounds', '1']);
      expect(f.hosts.head(3, 'libs/lib'), f.hosts.origin('lib'));
      expect(
        f.git.subjects(p.join(f.hosts.host(1), 'libs', 'lib')),
        isNot(contains('lib: host3')),
      );
      expect(f.allLevel(), isFalse);
    },
  );

  for (final suffix in [true, false]) {
    test(
      suffix
          ? 'BK-FXS-73: suffix - TOM_FLEET_WS_SUFFIX: the registry names '
                '<parent>/hostN, the run works in <parent>_wsnew/hostN with '
                'that folder\'s GIT_CONFIG_GLOBAL; the guard passes on every '
                'host and the test roots converge [2027-01-02]'
          : 'BK-FXS-74: guard - the same without the test folder\'s git '
                'configuration: the guard refuses on every host, no pass '
                'runs, nothing is pushed, exit non-zero [2027-01-02]',
      skip: convergenceSkip,
      () async {
        final f = await ConvergenceFleet.create(
          suffix ? 'symmetric_suffix' : 'symmetric_guard',
        );
        f.diverge();
        final h = f.hosts;
        // The registry names <parent>/hostN; the trees move to
        // <parent>_wsnew/hostN. The driver keeps a registry-only root at the
        // old place to start from.
        final regParent = h.hostsDir;
        h.moveTrees('${regParent}_wsnew');
        h.writeRegistry(regParent);
        final driver = p.join(regParent, 'host1');
        Directory(p.join(driver, '.tom')).createSync(recursive: true);
        for (final name in ['fleet.yaml', 'tom_root.yaml']) {
          File(p.join(h.host(1), '.tom', name))
              .copySync(p.join(driver, '.tom', name));
        }
        File(p.join(driver, '.tom', 'machine_id')).writeAsStringSync('host1\n');
        Directory(p.join(driver, '.claude')).createSync();
        Link(p.join(driver, '.claude', 'skills')).createSync(fleetSkills!);
        if (suffix) f.git.config.copySync(p.join(h.hostsDir, 'gitconfig'));
        // The stand-in ssh resolves a dest by the registry root, which no
        // longer holds the peers' trees; the command itself cds into the
        // test root.
        for (final n in [2, 3]) {
          Directory(p.join(regParent, 'host$n')).createSync();
        }
        final (rc, out) = await h.run(
          driver,
          'tom_full_reconcile_code',
          ['--no-vpn-check', '--no-staleness-check'],
          extra: {'TOM_FLEET_WS_SUFFIX': '_wsnew'},
          sshHosts: regParent,
        );
        final lines = out.split('\n');
        if (suffix) {
          expect(rc, 0, reason: out);
          expect(
            lines.where(
              (l) => RegExp(
                'plan: host[123] .* root ${RegExp.escape(h.hostsDir)}/host[123]\$',
              ).hasMatch(l),
            ),
            hasLength(3),
          );
          expect(
            lines.where(
              (l) => RegExp('test-tree guard on host[123]: ok').hasMatch(l),
            ),
            hasLength(3),
          );
          expect(f.allLevel(), isTrue, reason: 'the test roots converged');
          expect(
            f.git.git(h.hostsDir, [
              'config',
              '-f',
              p.join(h.hostsDir, 'gitconfig'),
              '--get-regexp',
              r'^merge\.',
            ], check: false).exitCode,
            0,
            reason: 'the merge drivers went to the test folder\'s config',
          );
        } else {
          expect(rc, isNot(0));
          expect(
            lines.where(
              (l) =>
                  RegExp('test-tree guard on host[123]: refused').hasMatch(l),
            ),
            hasLength(3),
            reason: out,
          );
          expect(out, isNot(contains('round 1 / 2')));
          expect(
            lines.where(
              (l) =>
                  RegExp(r'^  host[123] +(local|online) +failed').hasMatch(l),
            ),
            hasLength(3),
          );
          expect(
            f.git
                .subjects(h.fleet.remote('lib'), 'main')
                .where((s) => s.startsWith('lib: host')),
            isEmpty,
            reason: 'nothing was pushed',
          );
        }
      },
    );
  }

  tearDownAll(FixtureShapes.dispose);
}
