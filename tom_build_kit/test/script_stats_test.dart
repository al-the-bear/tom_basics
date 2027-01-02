/// The run statistics of the scripts buildkit runs (build_tom
/// tomchecks_p01_9): the runner counts pipelines, their steps, project
/// programs, generators and `--count-as`; `:script` runs a script that is not
/// yet Dart and counts it `wrapped`; `:stats --scripts` lists them.
///
/// Test IDs: BK-SCR-1..7.
@Timeout(Duration(minutes: 2))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart' show ScriptStats;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit/src/v2/executors/script_executor.dart';
import 'package:tom_build_kit/src/v2/executors/stats_executor.dart';
import 'package:tom_build_kit/src/v2/script_stats_recorder.dart';

void main() {
  late Directory ws;
  late String previous;

  setUp(() {
    previous = Directory.current.path;
    ws = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_scr_')
            .resolveSymbolicLinksSync(),
        'ws',
      ),
    )..createSync();
    File(p.join(ws.path, 'buildkit_master.yaml')).writeAsStringSync('''
pipelines:
  hello:
    executable: true
    core:
      - commands:
        - print one
''');
    Directory.current = ws.path;
    exitCode = 0;
  });
  tearDown(() {
    Directory.current = previous;
    exitCode = 0;
    ws.parent.deleteSync(recursive: true);
  });

  Map<String, dynamic> scripts() =>
      (jsonDecode(File(ScriptStats.fileOf(ws.path)).readAsStringSync())
              as Map)['scripts']
          as Map<String, dynamic>;

  Future<(ToolResult, String, String)> run(List<String> args) async {
    final out = StringBuffer();
    final err = StringBuffer();
    final runner = createBuildkitRunner(
      output: StringBuffer(),
      executors: {
        ...createBuildkitExecutors(),
        scriptCommandName: ScriptExecutor(out: out, err: err),
        statsCommandName: StatsExecutor(out: out),
      },
    );
    final result = await runner.runToCompletion(args);
    exitCode = 0;
    return (result, '$out', '$err');
  }

  test('BK-SCR-1: a pipeline run counts for the pipeline and its step, every run once '
      '[2027-01-01]', () async {
    await run(['hello']);
    expect(scripts()['pipeline:hello']['runs'], 1);
    expect(scripts()['pipeline:hello/print one']['runs'], 1);
    await run(['hello']);
    final e = scripts()['pipeline:hello'] as Map;
    expect(e['runs'], 2);
    expect(e.keys, containsAll(['lastRun', 'lastDuration', 'averageDuration']));
    expect(e.containsKey('code'), isFalse);
  });

  test('BK-SCR-2: --count-as counts the run for that script instead, before '
      'or after the command [2027-01-01]', () async {
    await run(['--count-as', 'hooks/pre-commit', ':projects', '--json']);
    await run([':projects', '--json', '--count-as=hooks/pre-commit']);
    await run(['--count-as', 'skills/x.sh', 'hello']);
    final s = scripts();
    expect(s['hooks/pre-commit']['runs'], 2);
    expect(s['skills/x.sh']['runs'], 1);
    expect(s.containsKey('pipeline:hello'), isFalse);
    expect(s.keys.where((k) => k.startsWith(':')), isEmpty);
  });

  test('BK-SCR-3: :script runs a script with the interpreter of its '
      'extension or shebang, passes its output and exit code through, and '
      'counts it wrapped under its path [2027-01-01]', () async {
    File(p.join(ws.path, 'tools', 'hi.sh'))
      ..parent.createSync()
      ..writeAsStringSync('echo "hi \$1"\nexit 3\n');
    File(p.join(ws.path, 'tools', 'run'))
        .writeAsStringSync('#!/usr/bin/env bash\necho shebang "\$@"\n');
    final (failed, out1, _) = await run([':script', 'tools/hi.sh', 'there']);
    expect(out1, contains('hi there'));
    expect(failed.success, isFalse);
    expect(failed.exitCode, 3);
    final (ok, out2, _) = await run([
      ':script',
      'tools/run',
      'a',
      '--',
      '--flag',
    ]);
    expect(ok.success, isTrue);
    expect(out2, contains('shebang a --flag'));
    final s = scripts();
    expect(s['tools/hi.sh']['runs'], 1);
    expect(s['tools/hi.sh']['code'], 'wrapped');
    expect(s['tools/run']['code'], 'wrapped');
  });

  test('BK-SCR-4: :script refuses (exit 2) without a path, a missing file and '
      'a file no interpreter is known for; nothing is counted '
      '[2027-01-01]', () async {
    File(p.join(ws.path, 'notes.txt')).writeAsStringSync('x\n');
    for (final args in [
      [':script'],
      [':script', 'nope.py'],
      [':script', 'notes.txt'],
    ]) {
      final (r, _, _) = await run(args);
      expect(r.success, isFalse, reason: '$args');
      expect(r.exitCode, scriptExitRefused, reason: '$args');
    }
    final file = File(ScriptStats.fileOf(ws.path));
    if (file.existsSync()) {
      expect(
        scripts().keys.where((k) => k.contains('notes') || k.contains('nope')),
        isEmpty,
      );
    }
  });

  test('BK-SCR-5: :stats --scripts lists the counted scripts; --json as one '
      'document [2027-01-01]', () async {
    File(p.join(ws.path, 'a.sh')).writeAsStringSync('true\n');
    await run([':script', 'a.sh']);
    await run(['hello']);
    final (r, text, _) = await run([':stats', '--scripts']);
    expect(r.success, isTrue);
    expect(text, contains('script-stats.json'));
    expect(text, contains('a.sh'));
    expect(text, contains('wrapped'));
    expect(text, contains('pipeline:hello'));
    expect(text, contains('script(s)'));
    final (_, json, _) = await run([':stats', '--scripts', '--json']);
    final doc = jsonDecode(json) as Map;
    final folder = (doc['folders'] as List).first as Map;
    expect(folder['folder'], ws.path);
    expect((folder['scripts'] as Map)['a.sh']['code'], 'wrapped');
  });

  test('BK-SCR-6: what a run record counts as: pipeline steps, a project '
      'program, the generators; --count-as wins [2027-01-01]', () {
    final start = DateTime.utc(2027);
    RunRecord rec(
      String command,
      List<String> args,
      List<ResultItem> items, {
      List<TimedPart> parts = const [],
    }) => RunRecord(
      id: 'x',
      tool: 'buildkit',
      command: command,
      arguments: args,
      start: start,
      end: start.add(const Duration(seconds: 4)),
      exitCode: 0,
      parts: parts,
      items: items,
    );
    ResultItem item(String id, String scope, {bool skip = false}) => ResultItem(
      kind: ResultItemKind.buildStep,
      id: id,
      scope: ResultScope(ResultScopeKind.project, scope),
      status: skip ? ResultStatus.skip : ResultStatus.pass,
      duration: const Duration(seconds: 1),
    );
    expect(
      scriptRunsOf(
        rec(
          'build',
          ['build'],
          [item(':compiler', 'a'), item(':compiler', 'b')],
          parts: const [
            TimedPart('startup: parse', Duration(seconds: 1)),
            TimedPart(
              'pipeline build: buildkit :compiler',
              Duration(seconds: 2),
            ),
            TimedPart('pipeline build: print done', Duration(seconds: 1)),
          ],
        ),
      ),
      {
        'pipeline:build': const Duration(seconds: 4),
        'pipeline:build/buildkit :compiler': const Duration(seconds: 2),
        'pipeline:build/print done': const Duration(seconds: 1),
      },
    );
    expect(scriptRunsOf(rec(':tool', [':tool', 'gen-tables'], [])), {
      'tool:gen-tables': const Duration(seconds: 4),
    });
    expect(
      scriptRunsOf(
        rec(
          ':regenerate',
          [':regenerate'],
          [
            item(':regenerate', 'pkg/a'),
            item(':regenerate', 'pkg/b', skip: true),
          ],
        ),
      ),
      {'generator:pkg/a': const Duration(seconds: 1)},
    );
    expect(scriptRunsOf(rec('build', ['--count-as', 'hook', 'build'], [])), {
      'hook': const Duration(seconds: 4),
    });
    expect(scriptRunsOf(rec(':projects', [':projects'], [])), isEmpty);
    expect(countAsOf(['--count-as=']), isNull);
  });

  test('BK-SCR-7: :script --dry-run prints the command and counts nothing '
      '[2027-01-01]', () async {
    File(p.join(ws.path, 'x.py')).writeAsStringSync('print(1)\n');
    final (r, out, _) = await run(['--dry-run', ':script', 'x.py', 'q']);
    expect(r.success, isTrue);
    expect(out, contains('[DRY RUN] python3 ${p.join(ws.path, 'x.py')} q'));
    final file = File(ScriptStats.fileOf(ws.path));
    if (file.existsSync()) expect(scripts().containsKey('x.py'), isFalse);
  });
}
