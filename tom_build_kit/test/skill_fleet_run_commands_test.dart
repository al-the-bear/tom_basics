// The fleet run's commands end to end (build_tom 04_wst2): the fleet parts
// of test_symmetric_code_convergence.sh (converge, one_round, quiet, suffix,
// guard, composite) and test_workspaces_fleet.sh (fleet-report) on a fixture
// fleet of make_fixture_repos.sh, the real sub-skills on every host through
// the stand-in ssh (nothing leaves this machine), the dry run compared with
// tom_full_reconcile_code.sh's, and the single-host composites
// (:skill-pull, :skill-push, :skill-reconcile) on stand-in steps.
@TestOn('vm')
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_log.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_run/fleet_run_commands.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_walk.dart';

import 'helpers/skill_fleet_run_fixture.dart';

final bool _buildkit = () {
  try {
    return Process.runSync('buildkit', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

final String? _skip = fleetSkills == null
    ? 'the fleet skills (.claude/skills) are not above this package'
    : !fleetPython
    ? 'python3 with PyYAML and jsonschema is needed by the sub-skills'
    : !_buildkit
    ? 'the sub-skills need a buildkit on PATH'
    : null;

int _count(String text, RegExp re) => re.allMatches(text).length;

void main() {
  group('BK-FRN-20 :skill-full-reconcile-code on a fixture fleet', () {
    late FleetRunFixture f;
    setUp(() => f = FleetRunFixture.build());
    tearDown(() => f.dispose());

    test('BK-FRN-20a converge, then a quiet second run', () async {
      f.diverge();
      var r = await fleetRunBk(
        f.host(1),
        [':skill-full-reconcile-code', '--no-vpn-check'],
        env: f.envFor(f.host(1)),
        runner: f.runner,
      );
      final all = '${r.out}${r.err}';
      expect(r.exit, 0, reason: all);
      expect(all, contains('round 2 / 2'));
      expect(_count(all, RegExp(r'\[r[12]\] host[123]: ok')), 6);
      expect(_count(all, RegExp('test-tree guard on host[123]: ok')), 3);
      expect(f.allLevel(), isTrue);
      expect(f.subjects('lib'), containsAll(['lib: host1', 'lib: host3']));
      expect(f.subjects('app'), contains('app: host2'));
      expect(f.subjects('inner'), contains('inner: host3'));
      expect(f.subjects('root'), contains('root: host2'));
      expect(all, contains('covered     : 3'));
      expect(all, contains('driver: host1'));
      expect(all, contains('CONVERGED'));

      final before = f.snapshot();
      r = await fleetRunBk(
        f.host(1),
        [':skill-full-reconcile-code', '--no-vpn-check'],
        env: f.envFor(f.host(1)),
        runner: f.runner,
      );
      expect(r.exit, 0, reason: '${r.out}${r.err}');
      expect(f.snapshot(), before);
    });

    test('BK-FRN-20b --rounds 1 is not enough', () async {
      f.diverge();
      await fleetRunBk(
        f.host(1),
        [':skill-full-reconcile-code', '--no-vpn-check', '--rounds', '1'],
        env: f.envFor(f.host(1)),
        runner: f.runner,
      );
      expect(f.head(p.join(f.host(3), 'libs/lib')), f.originHead('lib'));
      final log = f.fx.git(p.join(f.host(1), 'libs/lib'), [
        'log',
        '--format=%s',
      ]);
      expect(log.split('\n'), isNot(contains('lib: host3')));
      expect(f.allLevel(), isFalse);
    });

    test('BK-FRN-20c an offline peer: not covered, exit 1', () async {
      Directory(f.host(3)).renameSync('${f.host(3)}_away');
      final r = await fleetRunBk(
        f.host(1),
        [
          ':skill-full-reconcile-code',
          '--no-vpn-check',
          '--no-staleness-check',
        ],
        env: f.envFor(f.host(1)),
        runner: f.runner,
      );
      Directory('${f.host(3)}_away').renameSync(f.host(3));
      expect(r.exit, 1);
      expect(r.out, contains('host3          offline   not-run'));
      expect(r.out, contains('NOT covered : 1 — host3'));
      expect(r.err, contains('unreachable — skipping: host3 (host3@fixture)'));
    });
  }, skip: _skip);

  group('BK-FRN-21 test roots (cases suffix, guard)', () {
    late FleetRunFixture f;
    late String regParent;
    setUp(() {
      f = FleetRunFixture.build();
      f.diverge();
      regParent = f.hosts;
      Directory(f.hosts).renameSync('${f.hosts}_wsnew');
      f.hosts = '${regParent}_wsnew';
      f.writeRegistry(regParent);
      final drv = p.join(regParent, 'host1');
      Directory(p.join(drv, '.tom')).createSync(recursive: true);
      Directory(p.join(drv, '.claude')).createSync(recursive: true);
      for (final n in ['fleet.yaml', 'tom_root.yaml']) {
        File(p.join(f.host(1), '.tom', n)).copySync(p.join(drv, '.tom', n));
      }
      File(p.join(drv, '.tom', 'machine_id')).writeAsStringSync('host1\n');
      Link(p.join(drv, '.claude', 'skills')).createSync(fleetSkills!);
      Directory(p.join(regParent, 'host2')).createSync();
      Directory(p.join(regParent, 'host3')).createSync();
    });
    tearDown(() => f.dispose());

    Future<({int exit, String out, String err})> run() => fleetRunBk(
      p.join(regParent, 'host1'),
      [':skill-full-reconcile-code', '--no-vpn-check', '--no-staleness-check'],
      env: f.envFor(
        p.join(regParent, 'host1'),
        sshHosts: regParent,
        extra: {'TOM_FLEET_WS_SUFFIX': '_wsnew'},
      ),
      runner: f.runner,
    );

    test('BK-FRN-21a suffix: the test roots converge', () async {
      File(
        f.fx.env['TOM_FIXTURE_HERMETIC_GITCONFIG']!,
      ).copySync(p.join(f.hosts, 'gitconfig'));
      final r = await run();
      final all = '${r.out}${r.err}';
      expect(r.exit, 0, reason: all);
      expect(
        _count(
          all,
          RegExp(
            'plan: host[123] .* root ${RegExp.escape(f.hosts)}/host[123]\$',
            multiLine: true,
          ),
        ),
        3,
      );
      expect(_count(all, RegExp('test-tree guard on host[123]: ok')), 3);
      expect(f.allLevel(), isTrue);
      final cfg = Process.runSync('git', [
        'config',
        '-f',
        p.join(f.hosts, 'gitconfig'),
        '--get-regexp',
        r'^merge\.',
      ]);
      expect(cfg.exitCode, 0);
    });

    test('BK-FRN-21b guard: refused on every host, nothing pushed', () async {
      final r = await run();
      final all = '${r.out}${r.err}';
      expect(r.exit, isNot(0));
      expect(_count(all, RegExp('test-tree guard on host[123]: refused')), 3);
      expect(all, isNot(contains('round 1 / 2')));
      expect(
        _count(
          r.out,
          RegExp(r'^  host[123] +(local|online) +failed', multiLine: true),
        ),
        3,
      );
      expect(
        f.subjects('lib').where((s) => s.startsWith('lib: host')),
        isEmpty,
      );
    });
  }, skip: _skip);

  group('BK-FRN-22 the composite :skill-full-reconcile', () {
    final real = fleetSkills == null
        ? null
        : p.dirname(p.dirname(fleetSkills!));
    final bundle = real == null
        ? null
        : p.join(
            real,
            'inhouse',
            'second_wind',
            'enterprise_flutter',
            'tom_agent_container',
            'tom_binaries',
            'merge_drivers',
            'ai_merge_drivers.cjs',
          );
    final noBundle = bundle == null || !File(bundle).existsSync()
        ? 'this tree has no built _ai merge drivers'
        : null;

    test('BK-FRN-22a code then AI converge, ONE report', () async {
      final f = FleetRunFixture.build();
      addTearDown(f.dispose);
      f.diverge();
      for (var n = 1; n <= 3; n++) {
        final md = p.join(f.host(n), 'bin', 'tom_binaries', 'merge_drivers');
        Directory(md).createSync(recursive: true);
        File(bundle!).copySync(p.join(md, 'ai_merge_drivers.cjs'));
        File(
          p.join(f.host(n), 'bin', 'tom_binaries', '.git', 'info', 'exclude'),
        ).writeAsStringSync('/merge_drivers/\n', mode: FileMode.append);
      }
      f.commit(
        p.join(f.host(2), 'state/_ai'),
        'note_host2.md',
        'host2',
        'ai: host2',
      );
      f.commit(
        p.join(f.host(3), 'state/_ai'),
        'note_host3.md',
        'host3',
        'ai: host3',
      );
      final r = await fleetRunBk(
        f.host(1),
        [':skill-full-reconcile', '--no-vpn-check'],
        env: f.envFor(f.host(1)),
        runner: f.runner,
      );
      final all = '${r.out}${r.err}';
      expect(r.exit, 0, reason: all);
      expect(f.allLevel(), isTrue);
      expect(f.level('state/_ai', 'state'), isTrue);
      expect(f.subjects('state'), containsAll(['ai: host2', 'ai: host3']));
      expect(
        all.indexOf('tom_reconcile_code'),
        lessThan(all.indexOf('→ tom_reconcile_ai')),
      );
      expect(_count(all, RegExp('FLEET RUN REPORT')), 1);
      expect(all, contains('todo-corpus: NOT swept (skip:no-validator)'));
    }, skip: _skip ?? noBundle);
  });

  group('BK-FRN-23 the workspaces on each host (test_workspaces_fleet.sh)', () {
    test('BK-FRN-23a compared where cloned; the report names them', () async {
      final f = FleetRunFixture.build(count: 2);
      addTearDown(f.dispose);
      final env = f.fx.env;
      final work = p.join(f.fx.base.path, 'work', 'wsx');
      Directory(work).createSync(recursive: true);
      f.fx.git(work, ['init', '-q', '-b', 'main']);
      final urlbase = RegExp(r'^FIXTURE_URLBASE=(\S*)$', multiLine: true)
          .firstMatch(
            File(
              p.join(f.fx.base.path, 'fleet', 'manifest.env'),
            ).readAsStringSync(),
          )![1]!;
      File(p.join(work, 'repos.yaml')).writeAsStringSync(
        'version: 2\nworkspace: {description: "a fixture workspace"}\nrepos:\n'
        '  - {path: lib, url: "${urlbase}wslib.git", kind: code, branch: main}\n',
      );
      File(p.join(work, '.gitignore')).writeAsStringSync('/lib/\n');
      f.fx.git(work, ['add', '-A']);
      f.fx.git(work, ['commit', '-q', '-m', 'init wsx']);
      f.fx.git(work, [
        'clone',
        '-q',
        '--bare',
        work,
        p.join(f.remotes, 'wsx.git'),
      ]);
      final h1 = f.host(1);
      final manifest = File(p.join(h1, 'repos.yaml'));
      manifest.writeAsStringSync(
        manifest
            .readAsStringSync()
            .replaceFirst(
              RegExp(r'^version: 1$', multiLine: true),
              'version: 2',
            )
            .replaceFirst(
              RegExp(r'^repos:$', multiLine: true),
              'repos:\n  - {path: wsx, url: "${urlbase}wsx.git", kind: workspace, branch: main}',
            ),
      );
      f.fx.git(h1, ['clone', '-q', p.join(f.remotes, 'wsx.git'), 'wsx']);
      final out = StringBuffer();
      final run = FleetRun(
        options: const FleetRunOptions(),
        log: SkillLog(out: out, err: out),
        registry: fleetHosts(h1),
        localId: 'host1',
        driverRoot: h1,
        runner: f.runner,
        environment: f.envFor(h1),
      );
      run.plan.hosts.addAll(run.registry);
      run.plan.order.addAll([0, 1]);
      run.ledger
        ..result('host1', 'ok')
        ..net('host1', 'local')
        ..result('host2', 'ok')
        ..net('host2', 'online');
      expect(await run.workspaceConvergence(), isTrue);
      run.renderRunReport('fixture');
      expect(
        '$out',
        matches(RegExp(r'wsx: host1=[0-9a-f]+   \(not on host2\)')),
      );
      expect('$out', matches(RegExp(r'^  host1 +wsx$', multiLine: true)));
      expect(
        '$out',
        matches(
          RegExp(r'^  host2 +\(none\)   not on host2: wsx$', multiLine: true),
        ),
      );
      expect(env, isNotEmpty);
    }, skip: _skip);
  });

  group('BK-FRN-34 the busy preflight on a fixture fleet (rule 11)', () {
    test('BK-FRN-34d a running binaries build on a peer stops the run before '
        'anything moves; --no-busy-check goes on [2026-12-29]', () async {
      final f = FleetRunFixture.build();
      addTearDown(f.dispose);
      // A stand-in build: every fixture host is this machine, so
      // busy_probe.sh sees it on each peer.
      final script = File(p.join(f.fx.base.path, 'build_binaries.sh'))
        ..writeAsStringSync('#!/usr/bin/env bash\nsleep 120\n');
      Process.runSync('chmod', ['+x', script.path]);
      final build = await Process.start('bash', [script.path]);
      addTearDown(() => build.kill(ProcessSignal.sigkill));
      final before = f.snapshot();
      final r = await fleetRunBk(
        f.host(1),
        [':skill-full-reconcile-code', '--no-vpn-check'],
        env: f.envFor(f.host(1)),
        runner: f.runner,
      );
      final all = '${r.out}${r.err}';
      expect(r.exit, 1, reason: all);
      expect(all, contains('busy preflight: host2: a binaries build runs'));
      expect(all, contains('busy preflight: host3: a binaries build runs'));
      expect(all, isNot(contains('busy preflight: host1')));
      expect(all, contains('code pass not run: a peer is writing (rule 11)'));
      expect(all, isNot(contains('round 1 / 2')));
      expect(f.snapshot(), before);
      final skipped = await fleetRunBk(
        f.host(1),
        [
          ':skill-full-reconcile-code',
          '--no-vpn-check',
          '--no-busy-check',
          '--rounds',
          '1',
        ],
        env: f.envFor(f.host(1)),
        runner: f.runner,
      );
      final out = '${skipped.out}${skipped.err}';
      expect(out, contains('busy preflight: skipped (--no-busy-check)'));
      expect(out, contains('round 1 / 1'));
    }, skip: _skip);
  });

  group('BK-FRN-24 the dry run against tom_full_reconcile_code.sh', () {
    test('BK-FRN-24a the same lines', () async {
      final f = FleetRunFixture.build();
      addTearDown(f.dispose);
      final env = f.envFor(f.host(1));
      final script = Process.runSync(
        'bash',
        [
          p.join(
            fleetSkills!,
            'tom_full_reconcile_code',
            'tom_full_reconcile_code.sh',
          ),
          '--dry-run',
          '--no-vpn-check',
        ],
        environment: env,
        includeParentEnvironment: false,
        workingDirectory: f.host(1),
      );
      final r = await fleetRunBk(
        f.host(1),
        [':skill-full-reconcile-code', '--dry-run', '--no-vpn-check'],
        env: env,
        runner: f.runner,
      );
      expect(r.exit, script.exitCode);
      expect(r.out, '${script.stdout}');
      expect(r.err, '${script.stderr}');
    }, skip: _skip);
  });

  group('BK-FRN-25 the usage of the fleet runs', () {
    late FleetRunFixture f;
    setUp(() => f = FleetRunFixture.build(count: 1));
    tearDown(() => f.dispose());

    test(
      'BK-FRN-25a --no-lock, --dirty, --rounds, an unknown argument and an '
      'undeclared option: exit 2',
      () async {
        for (final (args, msg) in [
          (['--no-lock'], 'takes no fleet lock'),
          (['--dirty=x'], "--dirty must be ask or hold (got 'x')"),
          (['--rounds', '0'], "--rounds must be a positive integer (got '0')"),
          (['bogus'], 'tom_full_reconcile_ai: unknown argument(s): bogus'),
          (['--bogus'], 'has no option'),
        ]) {
          final r = await fleetRunBk(
            f.host(1),
            [':skill-full-reconcile-ai', ...args],
            env: f.envFor(f.host(1)),
            runner: f.runner,
          );
          expect(r.exit, 2, reason: '$args');
          expect(r.err, contains(msg));
        }
      },
    );
  }, skip: fleetSkills == null ? 'no fleet skills' : null);

  group('BK-FRN-26 the single-host composites', () {
    late Directory root;
    late String skills;
    late Map<String, String> env;
    late String calls;

    void step(String name, int exit) {
      final f = File(p.join(skills, name, '$name.sh'))
        ..createSync(recursive: true)
        ..writeAsStringSync(
          '#!/usr/bin/env bash\necho "$name \$*" >> "$calls"\n'
          'echo "ran $name"\nexit $exit\n',
        );
      Process.runSync('chmod', ['+x', f.path]);
    }

    setUp(() {
      root = Directory(
        Directory.systemTemp
            .createTempSync('bk_frn_c_')
            .resolveSymbolicLinksSync(),
      );
      Directory(p.join(root.path, '.tom')).createSync();
      File(
        p.join(root.path, '.tom', 'tom_root.yaml'),
      ).writeAsStringSync('version: 1\n');
      File(
        p.join(root.path, '.tom', 'machine_id'),
      ).writeAsStringSync('host1\n');
      File(p.join(root.path, '.tom', 'fleet.yaml')).writeAsStringSync(
        'version: 1\ndriver: host1\nhosts:\n  - id: host1\n'
        '    hostnames: ["fixture-host1"]\n    root: "${root.path}"\n'
        '    shell: bash\n    ai: true\n',
      );
      skills = p.join(root.path, 'skills');
      calls = p.join(root.path, 'calls');
      env = {...Platform.environment, 'TOM_WS_ROOT': root.path};
    });
    tearDown(() => root.deleteSync(recursive: true));

    Future<({int exit, String out, String err})> bk(List<String> args) =>
        fleetRunBk(root.path, args, env: env, skillsDir: skills);

    List<String> ran() =>
        File(calls).existsSync() ? File(calls).readAsLinesSync() : const [];

    test(
      'BK-FRN-26a :skill-pull runs every step in order, flags forwarded',
      () async {
        for (final s in skillPullSteps) {
          step(s, 0);
        }
        final r = await bk([':skill-pull', '--dry-run', '--quiet']);
        expect(r.exit, 0);
        expect(ran(), [for (final s in skillPullSteps) '$s --dry-run --quiet']);
        expect(r.out, contains('[step] tom_pull: tom_pull_code'));
        expect(r.out, contains('[step] tom_pull: ok — all four layers synced'));
      },
    );

    test(
      'BK-FRN-26b :skill-push goes on after a failed or missing step',
      () async {
        step('tom_push_ai', 1);
        step('tom_push_code', 0);
        final r = await bk([':skill-push']);
        expect(r.exit, 1);
        expect(ran(), ['tom_push_ai ', 'tom_push_code ']);
        expect(r.err, contains('tom_push: tom_push_binaries not found:'));
        expect(
          r.out,
          contains(
            '[step] tom_push: FAIL (exit=1) — failed: tom_push_ai tom_push_binaries',
          ),
        );
        expect(r.out, contains('[info] tom_push: starting (machine=host1)'));
      },
    );

    test('BK-FRN-26c :skill-reconcile: code with --dirty, then AI', () async {
      step('tom_reconcile_code', 0);
      step('tom_reconcile_ai', 0);
      final r = await bk([':skill-reconcile', '--dirty=hold']);
      expect(r.exit, 0);
      expect(ran(), ['tom_reconcile_code --dirty=hold', 'tom_reconcile_ai ']);
      expect(r.out, contains('[step] tom_reconcile: ok — code exit 0'));
    });

    test(
      'BK-FRN-26d a decision (3) or a refusal (2) keeps the AI half out',
      () async {
        for (final (code, line) in [
          (3, 'DECISION NEEDED (exit=3) — decision needed on uncommitted work'),
          (2, 'FAIL (exit=2) — the code half refused'),
        ]) {
          File(calls).writeAsStringSync('');
          step('tom_reconcile_code', code);
          step('tom_reconcile_ai', 0);
          final r = await bk([':skill-reconcile']);
          expect(r.exit, code);
          expect(ran(), ['tom_reconcile_code ']);
          expect(r.out, contains(line));
        }
        step('tom_reconcile_code', 1);
        File(calls).writeAsStringSync('');
        final r = await bk([':skill-reconcile']);
        expect(r.exit, 1);
        expect(ran(), hasLength(2));
      },
    );

    test('BK-FRN-26e unknown arguments: exit 2', () async {
      var r = await bk([':skill-pull', '--x']);
      expect(r.exit, 2);
      expect(r.err, contains('tom_pull: unknown argument(s): --x'));
      r = await bk([':skill-reconcile', 'extra']);
      expect(r.exit, 2);
      expect(r.err, contains("tom_reconcile: unknown argument 'extra'"));
    });
  });

  test('BK-FRN-28 the todo-corpus sweep: the area ai\'s, in-process', () async {
    final f = FleetRunFixture.build(count: 1);
    addTearDown(f.dispose);
    final h1 = f.host(1);
    final out = StringBuffer();
    final run = FleetRun(
      options: const FleetRunOptions(),
      log: SkillLog(out: out, err: out),
      registry: fleetHosts(h1),
      localId: 'host1',
      driverRoot: h1,
      environment: f.envFor(h1),
    );
    await run.advisoryTodoCorpus();
    expect('$out', contains('todo-corpus sweep (once, on the driver'));
    expect('$out', contains('clone predates it; skipping'));
    expect(run.notes.all, [
      "todo-corpus: NOT swept (skip:no-validator) — the fleet's todo files "
          'went unchecked this run',
    ]);
  }, skip: _skip);

  test('BK-FRN-27 the area wires its seven commands', () {
    expect(fleetRunSkillCommands.map((c) => c.name), [
      'skill-pull',
      'skill-push',
      'skill-reconcile',
      'skill-full-reconcile',
      'skill-full-reconcile-code',
      'skill-full-reconcile-ai',
      'skill-create-all-binaries',
    ]);
    expect(
      fleetRunSkillExecutors().keys,
      fleetRunSkillCommands.map((c) => c.name),
    );
    expect(
      FleetHost.fromRow(['a', 'b', 'c', 'bash', 'true', 'false']).ai,
      isTrue,
    );
  });
}
