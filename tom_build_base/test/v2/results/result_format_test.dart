/// The one result format: a run, its items and their findings, written and
/// read back as JSON, rendered as text for people.
///
/// Test IDs: BLDBAS-RES-1..6.
library;

import 'dart:convert';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

RunRecord _run({List<ResultItem>? items, int exitCode = 1}) => RunRecord(
  id: '20261221-101500-mbp-0a1b',
  tool: 'buildkit',
  command: ':check',
  arguments: [':check', '-p', 'core'],
  toolVersion: '1.62.0+400',
  dartSdk: '3.13.7',
  host: 'mbp',
  os: 'macos',
  start: DateTime.utc(2026, 12, 21, 10, 15),
  end: DateTime.utc(2026, 12, 21, 10, 15, 4, 500),
  root: '/ws',
  selection: '-p core',
  repositories: const [
    RepositoryState('tom_ai/core', commit: 'abc1234', dirty: true),
  ],
  cacheHits: 3,
  cacheMisses: 1,
  exitCode: exitCode,
  parts: const [
    TimedPart('startup: parse', Duration(milliseconds: 20)),
    TimedPart(
      'pipeline build: buildkit :versioner',
      Duration(seconds: 1),
      ok: false,
    ),
  ],
  loadStart: 1.5,
  loadEnd: 2.25,
  items:
      items ??
      [
        const ResultItem(
          kind: ResultItemKind.rule,
          id: 'links.dead',
          scope: ResultScope(ResultScopeKind.project, 'tom_ai/core/pkg'),
          status: ResultStatus.fail,
          duration: Duration(milliseconds: 120),
          inputsHash: 'sha256:00ff',
          findings: [
            Finding(
              ruleId: 'links.dead',
              severity: FindingSeverity.error,
              code: 'links.dead.missing-target',
              message: 'the target does not exist',
              location: FindingLocation('doc/a.md', line: 3, column: 7),
              evidence: '[x](b.md)',
              repeat: 'buildkit :check --rule links.dead',
            ),
            Finding(
              ruleId: 'links.dead',
              severity: FindingSeverity.warning,
              code: 'links.dead.anchor',
              message: 'no such heading',
              exception: CoveringException(id: 'E-1', reason: 'old plans'),
            ),
          ],
        ),
        const ResultItem(
          kind: ResultItemKind.test,
          id: 'BK-PRJ-1',
          scope: ResultScope(ResultScopeKind.file, 'test/projects_test.dart'),
          status: ResultStatus.fail,
          subStatus: ResultSubStatus.expectedFailure,
          fromCache: true,
          test: TestDetails(
            file: 'test/projects_test.dart',
            name: 'BK-PRJ-1: lists',
            groups: ['projects'],
            result: 'X',
            expectation: 'X',
            failureLines: ['Expected: 3'],
          ),
          logPath: 'testlog/last_testrun.json',
        ),
        const ResultItem(
          kind: ResultItemKind.rule,
          id: 'format.dart',
          scope: ResultScope.workspace(),
          status: ResultStatus.skip,
          subStatus: ResultSubStatus.cannotRun,
          reason: 'dart is not on the PATH',
        ),
        const ResultItem(
          kind: ResultItemKind.suite,
          id: 'test/slow_test.dart',
          scope: ResultScope(ResultScopeKind.file, 'test/slow_test.dart'),
          status: ResultStatus.timedOut,
          findingCount: 2,
        ),
      ],
);

void main() {
  test('BLDBAS-RES-1: a run survives JSON both ways, every field kept', () {
    final run = _run();
    final json = run.toJson();
    final back = RunRecord.fromJson(
      jsonDecode(jsonEncode(json)) as Map<String, Object?>,
    );
    expect(back.toJson(), json);
    expect(json['formatVersion'], resultFormatVersion);
    final first = back.items.first;
    expect(first.findings.first.location!.line, 3);
    expect(first.findings.last.excepted, isTrue);
    expect(back.items[1].subStatus, ResultSubStatus.expectedFailure);
    expect(back.items[1].test!.groups, ['projects']);
    expect(back.items[3].findingCount, 2);
    expect(back.duration, const Duration(seconds: 4, milliseconds: 500));
    expect(back.loadEnd, 2.25);
  });

  test('BLDBAS-RES-2: the wire names of the statuses, kinds and scopes', () {
    final json = _run().toJson();
    final items = json['items']! as List;
    expect(
      [for (final i in items) (i as Map)['status']],
      ['fail', 'fail', 'skip', 'timed-out'],
    );
    expect((items[1] as Map)['subStatus'], 'expected-failure');
    expect((items[2] as Map)['subStatus'], 'cannot-run');
    expect(ResultItemKind.buildStep.wire, 'build-step');
    expect(ResultItemKind.regenerateStep.wire, 'regenerate-step');
    expect(((items[0] as Map)['scope'] as Map)['kind'], 'project');
    expect(ResultStatus.values.map((s) => s.wire), [
      'pass',
      'fail',
      'skip',
      'error',
      'timed-out',
    ]);
  });

  test('BLDBAS-RES-3: --quiet is the total line alone', () {
    expect(
      renderRunText(_run(), quiet: true),
      'Total: 4 item(s), 0 pass, 2 fail, 1 skip, 1 timed out, 4 finding(s) '
      'in 4.5s (exit 1)',
    );
  });

  test('BLDBAS-RES-4: the text: summary, failures grouped by rule with '
      'their findings, passed groups in one line, the exit footer', () {
    final text = renderRunText(_run());
    expect(text, startsWith('buildkit :check — '));
    expect(text, contains('=== links.dead ===\n  FAIL tom_ai/core/pkg'));
    expect(
      text,
      contains(
        '    error links.dead.missing-target doc/a.md:3:7: the target does '
        'not exist (repeat: buildkit :check --rule links.dead)',
      ),
    );
    expect(text, contains('[excepted: old plans]'));
    expect(text, contains('=== test/slow_test.dart ===\n  TIMED-OUT'));
    expect(text, contains('    2 finding(s)'));
    // An expected failure and a skip need nothing: their groups pass.
    expect(text, contains('  ok BK-PRJ-1: 1 item(s)'));
    expect(text, contains('  ok format.dart: 1 item(s), 1 skipped'));
    expect(text, contains('Exit 1: an item failed: something needs you'));
    expect(text.split('\n').last, startsWith('Total: 4 item(s)'));
  });

  test('BLDBAS-RES-5: -v lists the items of the passed groups', () {
    final run = _run(
      exitCode: 0,
      items: [
        for (final p in ['a', 'b'])
          ResultItem(
            kind: ResultItemKind.buildStep,
            id: ':compiler',
            scope: ResultScope(ResultScopeKind.project, p),
            status: ResultStatus.pass,
            duration: const Duration(milliseconds: 1500),
            fromCache: p == 'b',
          ),
      ],
    );
    final text = renderRunText(run, verbose: true);
    expect(text, contains('  ok :compiler: 2 item(s)'));
    expect(text, contains('    pass a 1.5s'));
    expect(text, contains('    pass b 1.5s (cache)'));
    expect(text, contains('Exit 0: every item passed'));
    expect(renderRunText(run), isNot(contains('    pass a')));
  });

  test('BLDBAS-RES-6: a run id sorts by start and names the host', () {
    final a = newRunId(DateTime.utc(2026, 1, 2, 3, 4, 5), 'mbp');
    final b = newRunId(DateTime.utc(2026, 1, 2, 3, 4, 6), 'big beast');
    expect(a, startsWith('20260102-030405-mbp-'));
    expect(b, startsWith('20260102-030406-big_beast-'));
    expect(a.compareTo(b), lessThan(0));
  });
}
