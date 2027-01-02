/// The pure decisions of `:skill-fleet-status` and `:skill-fleet-verify`
/// (build_tom 04_wst2), with the cases the skills' fixture tests pin
/// (`fleet_fx_fleet_status_test.dart` cases 1-10, `fleet_fx_fleet_verify_test.dart` cases 1-10),
/// and the walk API (`fleet_walk.dart`) with an injected process runner:
/// the ssh it would run, the Git Bash wrap, reachability, coverage. No
/// process is started.
///
/// Test IDs: BK-FST-1..9.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_status_verdicts.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_verify_run.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_verify_verdicts.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_status/fleet_walk.dart';

const day = 86400;

void main() {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  String ago(int s) => '${now - s}';
  String v(
    String state,
    String behind,
    String lagAt,
    String ahead,
    String unpushedAt,
    String dirty,
  ) {
    final r = fleetRepoVerdict(
      state: state,
      behind: behind,
      lagAt: lagAt,
      ahead: ahead,
      unpushedAt: unpushedAt,
      dirty: dirty,
      now: now,
    );
    return '${r.verdict}|${r.bad ? 1 : 0}';
  }

  test('BK-FST-1: one repository - stale, quiet, fresh, unpushed, '
      'uncommitted, in use, missing, off pin, no branch [2026-12-24]', () {
    expect(v('ok', '3', ago(60 * day), '0', '-', '0'), 'STALE|1');
    expect(v('ok', '0', '-', '0', '-', '0'), 'current|0');
    expect(v('ok', '1', ago(600), '0', '-', '0'), 'behind|0');
    expect(v('ok', '0', '-', '2', ago(3 * day), '0'), 'current + UNPUSHED 2|1');
    expect(v('ok', '0', '-', '1', ago(600), '0'), 'current + ahead 1|0');
    expect(
      v('ok', '3', ago(60 * day), '0', '-', '4'),
      'STALE + UNCOMMITTED 4|1',
    );
    expect(v('ok', '0', '-', '0', '-', '7'), 'current|0');
    expect(v('ok', '1', ago(600), '0', '-', '7'), 'behind|0');
    expect(v('missing', '-', '-', '-', '-', '-'), 'MISSING|1');
    expect(v('offpin', '0', '-', '0', '-', '0'), 'OFF PIN|1');
    expect(v('nobranch', '-', '-', '-', '-', '0'), 'NO BRANCH ON ORIGIN|1');
  });

  String row(List<String> f) => ['REPO', ...f].join('\t');

  test('BK-FST-2: the aggregate of a host and layer - counts, worst, '
      'uncommitted, missing, off pin, sum, oldest, lead repository, '
      'details; the ai layer on its own [2026-12-24]', () {
    final payload = [
      row(['.', 'root', 'ok', 'aaa1111', '0', '-', '0', '-', '2', ago(3600)]),
      row([
        'tom_ai/basics', 'code', 'ok', 'bbb2222', '3', ago(3 * day), '0', //
        '-', '1', '-',
      ]),
      row([
        'tom_ai/core', 'code', 'ok', 'ccc3333', '41', ago(60 * day), '0', //
        '-', '2', '-',
      ]),
      row([
        'tom_ai/devops', 'code', 'ok', 'ddd4444', '1', ago(600), '0', '-', //
        '0', '-',
      ]),
      row([
        'tom_ai/xternal/tom_xterm', 'fork', 'missing', '-', '-', '-', '-', //
        '-', '-', '-',
      ]),
      row([
        'up/pinned', 'upstream', 'offpin', 'eee5555', '0', '-', '0', '-', //
        '0', '-',
      ]),
      row([
        'bin/tom_binaries', 'binaries', 'ok', 'fff6666', '9', //
        ago(90 * day), '0', '-', '0', '-',
      ]),
      row(['_ai', 'ai', 'ok', 'abc7777', '0', '-', '0', '-', '0', ago(7200)]),
      'PROBED\t8',
    ].join('\n');
    final s = fleetLayerSummary('code', 24, payload, now);
    expect(s.bad, isTrue);
    expect(s.repos, 6);
    expect(
      s.verdict,
      contains('STALE 2/6, worst tom_ai/core (41 behind, 60d 0h)'),
    );
    expect(s.verdict, contains('+ UNCOMMITTED 3'));
    expect(s.verdict, contains('+ MISSING 1 (xternal/tom_xterm)'));
    expect(s.verdict, contains('+ OFF PIN 1 (up/pinned)'));
    expect(s.behind, 45);
    expect(s.lagAt, ago(60 * day));
    expect('${s.head}|${s.syncAt}', 'aaa1111|${ago(3600)}');
    expect(s.details, contains('tom_ai/devops: behind (1 behind'));
    expect(s.details, isNot(contains('. : ')));
    expect(s.details.split('\n').where((l) => l.isNotEmpty).length, 5);
    final ai = fleetLayerSummary('ai', 24, payload, now);
    expect(
      '${ai.verdict}|${ai.bad}|${ai.repos}|${ai.head}',
      'current|false|1|abc7777',
    );
    final level = [
      row(['.', 'root', 'ok', 'aaa1111', '0', '-', '0', '-', '5', '-']),
      row(['a', 'code', 'ok', 'bbb', '0', '-', '0', '-', '0', '-']),
    ].join('\n');
    final l = fleetLayerSummary('code', 24, level, now);
    expect('${l.verdict}|${l.bad}', 'current|false');
    final drift = [
      row(['.', 'root', 'ok', 'aaa1111', '0', '-', '0', '-', '0', '-']),
      row(['a', 'code', 'ok', 'bbb', '2', ago(600), '1', ago(300), '0', '-']),
    ].join('\n');
    final d = fleetLayerSummary('code', 24, drift, now);
    expect('${d.verdict}|${d.bad}', 'behind 1/2 + ahead in 1|false');
  });

  test('BK-FST-3: the last sync and the age [2026-12-24]', () {
    expect(fleetSyncIsOld(ago(20 * day), 14, now), isTrue);
    expect(fleetSyncIsOld(ago(2 * day), 14, now), isFalse);
    expect(fleetSyncIsOld('-', 14, now), isTrue);
    const t = 1000000;
    expect(fleetAge('${t - 46 * day - 9 * 3600}', t), '46d 9h');
    expect(fleetAge('${t - 3 * 3600 - 12 * 60}', t), '3h 12m');
    expect(fleetAge('${t - 360}', t), '6m');
    expect(fleetAge('-', t), '');
    expect(fleetShort('.'), 'the root');
    expect(fleetShort('a/b/c'), 'b/c');
    expect(fleetShort('a'), 'a');
    expect(fleetLayerKinds('ai'), {'ai', 'quest'});
    expect(fleetLayerKinds('code'), contains('workspace'));
    expect(fleetLayerKinds('code'), isNot(contains('binaries')));
  });

  test('BK-FST-4: the verify summary names the gap, never renders 3/4 as '
      'done, says VERIFIED for a clean fleet, keeps a gap and a red suite '
      '[2026-12-24]', () {
    final gap = fleetVerifySummary(3, 4, 'linux2 (unreachable)', '');
    expect(gap.ok, isFalse);
    expect(gap.line, contains('linux2'));
    expect(gap.line, contains('NOT MEASURED'));
    expect(gap.line, isNot(contains('VERIFIED')));
    final clean = fleetVerifySummary(4, 4, '', '');
    expect(clean.ok, isTrue);
    expect(clean.line, startsWith('VERIFIED'));
    expect(clean.line, contains('4/4'));
    final both = fleetVerifySummary(
      2,
      4,
      'linux2 (unreachable)',
      'linux1: 58/59 passed',
    );
    expect(both.ok, isFalse);
    expect(both.line, allOf(contains('linux2'), contains('linux1')));
  });

  test("BK-FST-5: a suite's last line is green, red or unmeasured; no "
      'output is unmeasured, not red [2026-12-24]', () {
    const cases = {
      '59/59 passed': 'green',
      '58/59 passed': 'red',
      '0/0 passed': 'unmeasured',
      '': 'unmeasured',
      '   ': 'unmeasured',
      'FAIL something': 'unmeasured',
      'all good': 'unmeasured',
      '8/8 passed': 'green',
    };
    cases.forEach((text, want) {
      expect(fleetSuiteVerdict(text).verdict, want, reason: "'$text'");
    });
    expect(fleetSuiteVerdict('').code, 2);
    expect(fleetSuiteVerdict('58/59 passed').code, 1);
    expect(fleetSuiteVerdict('8/8 passed').code, 0);
  });

  test('BK-FST-6: the CI matrix is read from the workflow (latest is no '
      'pin); a fleet version the matrix does not pin is named '
      '[2026-12-24]', () {
    final dir = Directory.systemTemp.createTempSync('bk_fst_wf_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final wf = File(p.join(dir.path, 'todo-schema.yml'))
      ..writeAsStringSync('''
jobs:
  guard-matrix:
    strategy:
      matrix:
        jsonschema: ['4.10.3', '4.25.1', 'latest']
''');
    final pins = fleetMatrixVersions(wf.path)!;
    expect(pins, ['4.10.3', '4.25.1']);
    expect(fleetMatrixGap(['4.10.3', '4.25.1'], pins), isEmpty);
    expect(fleetMatrixGap(['4.10.3', '4.99.0'], pins), ['4.99.0']);
    expect(fleetMatrixVersions(p.join(dir.path, 'missing.yml')), isNull);
  });

  test("BK-FST-7: the sweep's skips are told apart and from a real run; a "
      'defect wins over the validating line [2026-12-24]', () {
    expect(
      fleetSweepVerdict(
        '[warn]   todo-corpus sweep: /x/schemas/validate_todo_corpus.py is '
        'missing — clone predates it; skipping.',
      ).verdict,
      'skip:no-validator',
    );
    expect(
      fleetSweepVerdict(
        '[warn]   todo-corpus sweep: python is missing pyyaml/jsonschema — '
        'skipping.',
      ).verdict,
      'skip:no-deps',
    );
    expect(
      fleetSweepVerdict(
        "[warn]   todo-corpus sweep: '/x/y' is not a workspace root — "
        'skipping.',
      ).verdict,
      'skip:bad-root',
    );
    expect(
      fleetSweepVerdict(
        'todo-corpus sweep: reporter absent from this clone',
      ).verdict,
      'skip:no-reporter',
    );
    final ran = fleetSweepVerdict(
      '[info]   todo-corpus sweep: validating the *.todo.yaml corpus under '
      '/ws\ncorpus: 77 files   failing: 0   errors: 0',
    );
    expect('${ran.verdict}|${ran.code}', 'ran|0');
    expect(fleetSweepVerdict('').verdict, 'unmeasured');
    final defect = fleetSweepVerdict(
      '[info]   todo-corpus sweep: validating the *.todo.yaml corpus under '
      '/ws\ncorpus: 77 files   failing: 2   errors: 0\n[warn]   todo-corpus '
      'sweep: the corpus above does not validate.',
    );
    expect('${defect.verdict}|${defect.code}', 'defect|1');
  });

  test('BK-FST-8: the verify payload carries no command substitution and no '
      'shell variable (PowerShell would expand them on the driver); its '
      'fields and the sweep block are read back [2026-12-24]', () {
    final payload = fleetVerifyPayload('/r');
    expect(payload, isNot(contains(r'$(')));
    expect(payload, isNot(contains('`')));
    expect(RegExp(r'\$[A-Za-z_{]').hasMatch(payload), isFalse);
    expect(payload, startsWith("cd '/r/_ai' 2>/dev/null"));
    expect(fleetGitBashOneLine('a\nb\n'), 'a;b;');
    const out =
        '@@HEAD\nabc1234\n@@PY\n@@SUITE\n8/8 passed\n@@SWEEPOUT\n'
        'line one\nline two\n@@SWEEPEND\n@@END';
    expect(fleetVerifyField(out, 'HEAD'), 'abc1234');
    expect(fleetVerifyField(out, 'PY'), '');
    expect(fleetVerifyField(out, 'SUITE'), '8/8 passed');
    expect(fleetVerifyField(out, 'END'), '');
    expect(fleetVerifyBlock(out, 'SWEEPOUT', 'SWEEPEND'), 'line one\nline two');
  });

  test('BK-FST-9: the walk - ssh with -n and the options, the Git Bash wrap, '
      'reachability by the marker, the local host never dialled, a script on '
      'stdin without -n and with the bootstrap on Git Bash, coverage '
      '[2026-12-24]', () async {
    final calls = <List<String>>[];
    final stdins = <String?>[];
    Future<FleetProcessResult> runner(
      String exe,
      List<String> args, {
      String? stdin,
      Map<String, String>? environment,
      String? workingDirectory,
    }) async {
      calls.add([exe, ...args]);
      stdins.add(stdin);
      if (args.contains('down@host')) return const FleetProcessResult(255, '');
      if (args.last.contains('echo TOM_FW_OK')) {
        return const FleetProcessResult(0, 'TOM_FW_OK\r\n');
      }
      return const FleetProcessResult(0, 'out\r\n');
    }

    final walk = FleetWalk(localId: 'me', runner: runner);
    const me = FleetHost(id: 'me', ssh: 'a@me', root: '/r');
    const lin = FleetHost(id: 'lin', ssh: 'u@lin', root: '/r');
    const win = FleetHost(
      id: 'win',
      ssh: 'u@win',
      root: '/c/r',
      shell: 'gitbash',
    );
    const down = FleetHost(id: 'down', ssh: 'down@host', root: '/r');
    expect(await walk.network(me), FleetNetwork.local);
    expect(calls, isEmpty, reason: 'the local host is never dialled');
    expect(await walk.network(lin), FleetNetwork.online);
    expect(calls.last, ['ssh', ...fleetSshOptions, 'u@lin', 'echo TOM_FW_OK']);
    expect(calls.last[1], '-n');
    expect(await walk.reachable(win), isTrue);
    expect(calls.last.last, '$fleetWinBash "echo TOM_FW_OK"');
    expect(await walk.network(down), FleetNetwork.offline);

    expect(await walk.run(win, 'a\nb'), 'out\r\n');
    expect(calls.last.last, '$fleetWinBash "a;b"');
    await walk.run(lin, 'a\nb');
    expect(calls.last.last, 'a\nb');
    await walk.run(me, 'x');
    expect(calls.last, ['bash', '-c', 'x']);

    expect(await walk.runStdin(lin, 'S'), 'out\n', reason: r'\r removed');
    expect(calls.last, ['ssh', ...fleetSshOptionsStdin, 'u@lin', 'bash -s']);
    expect(calls.last, isNot(contains('-n')));
    expect(stdins.last, 'S');
    await walk.runStdin(win, 'S');
    expect(calls.last.last, fleetWinBashStdin);
    expect(stdins.last, '$fleetStdinBootstrap\nS');
    await walk.runStdin(me, 'S');
    expect(calls.last, ['bash', '-s']);

    final outcomes = await walk.walk([
      me,
      down,
      lin,
    ], (h, net) => walk.run(h, 'echo')).toList();
    expect(
      [for (final o in outcomes) '${o.host.id}:${o.network.name}:${o.output}'],
      ['me:local:out\n', 'down:offline:null', 'lin:online:out\n'],
    );
    expect(fleetCoverageOk(3, 3), isTrue);
    expect(fleetCoverageOk(2, 3), isFalse);
    final setup = <String, Object?>{
      'hosts': [
        {
          'id': 'a',
          'hostnames': ['x'],
          'root': '/a',
          'ssh': 'u@a',
        },
        {
          'id': 'b',
          'hostnames': ['y'],
          'root': '/b',
          'shell': 'gitbash',
          'ai': true,
          'platform': 'win32-x64',
        },
      ],
    };
    final hosts = fleetHostsOf(setup);
    expect(fleetExpectedHosts(setup), 2);
    expect(hosts[1].gitBash, isTrue);
    expect(hosts[1].ai, isTrue);
    expect(hosts[1].platform, 'win32-x64');
    expect(hosts[1].ssh, 'TBD');
  });
}
