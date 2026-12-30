/// `:stats` and buildkit's run records: every command and pipeline run of
/// the buildkit runner is recorded (tom_build_base's one result format), and
/// `:stats` summarises the records of the workspace folder and its projects.
///
/// Test IDs: BK-STA-1..6.
@Timeout(Duration(minutes: 2))
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit_base/src/v2/executors/stats_executor.dart';

final _now = DateTime.utc(2026, 12, 21, 12);

void main() {
  late Directory ws;
  late String previous;

  setUp(() {
    previous = Directory.current.path;
    ws = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_sta_')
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
        - print two
''');
    File(p.join(ws.path, 'pkg', 'pubspec.yaml'))
      ..parent.createSync()
      ..writeAsStringSync('name: pkg\nenvironment:\n  sdk: ^3.0.0\n');
    Directory.current = ws.path;
  });
  tearDown(() {
    Directory.current = previous;
    ws.parent.deleteSync(recursive: true);
  });

  RunRecord run(
    String id,
    String command,
    int seconds, {
    int daysAgo = 0,
    List<TimedPart> parts = const [],
    List<String> projects = const [],
  }) {
    final start = _now.subtract(Duration(days: daysAgo));
    return RunRecord(
      id: id,
      tool: 'buildkit',
      command: command,
      host: 'mbp',
      start: start,
      end: start.add(Duration(seconds: seconds)),
      root: ws.path,
      exitCode: 0,
      parts: parts,
      items: [
        for (final pr in projects)
          ResultItem(
            kind: ResultItemKind.buildStep,
            id: command,
            scope: ResultScope(ResultScopeKind.project, pr),
            status: ResultStatus.pass,
          ),
        if (projects.isEmpty)
          ResultItem(
            kind: ResultItemKind.process,
            id: command,
            scope: const ResultScope.workspace(),
            status: ResultStatus.pass,
          ),
      ],
    );
  }

  void seed() {
    const store = ResultStore();
    store.write(
      run(
        '20261221-110000-mbp-0001',
        ':compiler',
        40,
        parts: const [TimedPart(':compiler', Duration(seconds: 38))],
      ),
      ws.path,
    );
    store.write(
      run('20261221-110100-mbp-0002', ':compiler', 20, daysAgo: 8),
      ws.path,
    );
    store.write(run('20261221-110200-mbp-0003', ':projects', 1), ws.path);
    store.write(
      run('20261221-110300-mbp-0004', ':projects', 1, daysAgo: 1),
      ws.path,
    );
    store.write(
      run('20261221-110400-mbp-0005', ':projects', 2, daysAgo: 2),
      ws.path,
    );
    store.write(
      run('20261221-110500-mbp-0006', ':old', 9, daysAgo: 60),
      ws.path,
    );
    // A project's part of a run: counted once, as the run.
    store.write(
      run('20261221-110000-mbp-0001', ':compiler', 40, projects: ['pkg']),
      p.join(ws.path, 'pkg'),
    );
  }

  Future<(ToolResult, String)> stats(List<String> args) async {
    final out = StringBuffer();
    final result = await createBuildkitRunner(
      output: StringBuffer(),
      executors: {
        ...createBuildkitExecutors(),
        statsCommandName: StatsExecutor(out: out, now: () => _now),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).run(args);
    return (result, out.toString());
  }

  test('BK-STA-1: the slowest and the most frequent commands, the parts, '
      'each run once, the window\'s runs only', () async {
    seed();
    final (result, text) = await stats([':stats']);
    expect(result.success, isTrue, reason: text);
    expect(text, startsWith('5 run(s) in the last 30 day(s) on mbp'));
    final slowest = text.split('=== Slowest commands (median) ===\n')[1];
    expect(slowest.trimLeft(), startsWith(':compiler'));
    final frequent = text.split('=== Most frequent commands ===\n')[1];
    expect(frequent.trimLeft(), startsWith(':projects'));
    expect(text, contains('=== Slowest parts (median) ==='));
    expect(text, isNot(contains(':old')));
  });

  test('BK-STA-2: --json: the lists and the trend per week', () async {
    seed();
    final (_, text) = await stats([':stats', '--json']);
    final doc = jsonDecode(text) as Map<String, Object?>;
    expect(doc['runs'], 5);
    final slowest = doc['slowestCommands']! as List;
    expect((slowest.first as Map)['name'], ':compiler');
    expect((slowest.first as Map)['count'], 2);
    expect((slowest.first as Map)['medianMs'], 30000);
    final trend = doc['trend']! as Map;
    // Five weeks in 30 days, oldest first: 20 s eight days ago, 40 s now.
    expect(trend[':compiler'], [null, null, null, 20000, 40000]);
  });

  test('BK-STA-3: --command and --days narrow the window', () async {
    seed();
    final (_, text) = await stats([
      ':stats',
      '--json',
      '--command',
      'compiler',
      '--days',
      '7',
    ]);
    final doc = jsonDecode(text) as Map<String, Object?>;
    expect(doc['runs'], 1);
    expect(
      ((doc['frequentCommands']! as List).single as Map)['name'],
      ':compiler',
    );
  });

  test('BK-STA-4: --last prints the latest run as the run report; none is '
      'exit 2', () async {
    final (none, _) = await stats([':stats', '--last']);
    expect(none.success, isFalse);
    expect(none.exitCode, 2);
    seed();
    final (result, text) = await stats([':stats', '--last']);
    expect(result.success, isTrue);
    expect(text, startsWith('buildkit :old'));
    expect(text.trim().split('\n').last, startsWith('Total: 1 item(s)'));
  });

  test('BK-STA-5: the buildkit runner records a command\'s run', () async {
    exitCode = 0;
    await createBuildkitRunner(
      output: StringBuffer(),
    ).runToCompletion([':projects', '--json']);
    exitCode = 0;
    final last = const ResultStore().last(ws.path)!;
    expect(last.tool, 'buildkit');
    expect(last.command, ':projects');
    expect(last.toolVersion, isNotEmpty);
    expect(last.items.single.status, ResultStatus.pass);
    expect(last.parts.map((x) => x.name), contains('startup: parse'));
  });

  test(
    'BK-STA-6: the buildkit runner records a pipeline with its steps',
    () async {
      exitCode = 0;
      await createBuildkitRunner(
        output: StringBuffer(),
      ).runToCompletion(['hello']);
      exitCode = 0;
      final last = const ResultStore().last(ws.path)!;
      expect(last.command, 'hello');
      expect(
        last.parts.map((x) => x.name),
        containsAll(['pipeline hello: print one', 'pipeline hello: print two']),
      );
    },
  );
}
