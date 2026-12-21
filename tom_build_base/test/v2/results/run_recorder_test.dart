/// The timing hook: a tool that hands ToolRunner a RunRecorder records every
/// command and pipeline run in the one result format, with its parts.
///
/// Test IDs: BLDBAS-REC-1..5.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

const _tool = ToolDefinition(
  name: 'rectool',
  description: 'Records its runs',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.projectTool,
  commands: [
    CommandDefinition(
      name: 'build',
      description: 'Visits every project',
      requiresTraversal: true,
      supportsProjectTraversal: true,
      worksWithNatures: {DartProjectFolder},
    ),
    CommandDefinition(
      name: 'own',
      description: 'Builds its own record',
      requiresTraversal: false,
    ),
    CommandDefinition(
      name: 'once',
      description: 'Runs once',
      requiresTraversal: false,
    ),
  ],
);

/// Visits every project; `b` fails.
class _Build extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      context.name == 'b'
      ? ItemResult.failure(
          path: context.path,
          name: context.name,
          error: 'b broke',
        )
      : ItemResult.success(path: context.path, name: context.name);
}

/// Builds its own record and hands it to the recorder.
class _Own extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.success(path: context.path, name: context.name);

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    RunRecorder.contribute(
      RunRecord(
        id: '20261221-120000-h-own0',
        tool: 'rectool',
        command: ':own',
        start: DateTime.utc(2026, 12, 21, 12),
        end: DateTime.utc(2026, 12, 21, 12, 0, 1),
        root: Directory.current.path,
        exitCode: 0,
        parts: const [TimedPart('batch a', Duration(milliseconds: 5))],
        items: const [
          ResultItem(
            kind: ResultItemKind.rule,
            id: 'x.y',
            scope: ResultScope.workspace(),
            status: ResultStatus.pass,
          ),
        ],
      ),
    );
    return const ToolResult.success();
  }
}

/// Runs once, without the traversal.
class _Once extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.success(path: context.path, name: context.name);

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async =>
      const ToolResult.success();
}

void main() {
  late Directory ws;
  late String previous;

  setUp(() {
    previous = Directory.current.path;
    ws = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bb_rec_')
            .resolveSymbolicLinksSync(),
        'ws',
      ),
    )..createSync();
    File(p.join(ws.path, 'buildkit_master.yaml')).writeAsStringSync('');
    for (final d in ['a', 'b']) {
      File(p.join(ws.path, d, 'pubspec.yaml'))
        ..parent.createSync()
        ..writeAsStringSync('name: $d\nenvironment:\n  sdk: ^3.0.0\n');
    }
    Directory.current = ws.path;
  });
  tearDown(() {
    Directory.current = previous;
    ws.parent.deleteSync(recursive: true);
  });

  Future<ToolResult> run(List<String> args, {bool record = true}) => ToolRunner(
    tool: _tool,
    executors: {'build': _Build(), 'once': _Once(), 'own': _Own()},
    output: StringBuffer(),
    recorder: record
        ? RunRecorder(tool: 'rectool', toolVersion: '1.0.0', readLoad: false)
        : null,
  ).runToCompletion(args);

  test('BLDBAS-REC-1: a command over projects: an item per project, the '
      'parts, the exit code; the whole run at the workspace folder', () async {
    exitCode = 0;
    await run([':build']);
    exitCode = 0;
    final whole = const ResultStore().last(ws.path)!;
    expect(whole.tool, 'rectool');
    expect(whole.command, ':build');
    expect(whole.arguments, [':build']);
    expect(whole.exitCode, 1);
    expect(
      {for (final i in whole.items) i.scope.path: i.status},
      {'a': ResultStatus.pass, 'b': ResultStatus.fail},
    );
    expect(
      whole.items.firstWhere((i) => i.scope.path == 'b').reason,
      'b broke',
    );
    expect(
      whole.items.every((i) => i.kind == ResultItemKind.buildStep),
      isTrue,
    );
    expect(whole.items.every((i) => i.duration != null), isTrue);
    final parts = whole.parts.map((x) => x.name).toList();
    expect(parts, containsAll(['startup: parse', ':build']));
    expect(
      const ResultStore().last(p.join(ws.path, 'a'))!.items.single.scope.path,
      'a',
    );
  });

  test(
    'BLDBAS-REC-2: a command that visits no project is one process item',
    () async {
      await run([':once']);
      final last = const ResultStore().last(ws.path)!;
      expect(last.command, ':once');
      expect(last.items.single.kind, ResultItemKind.process);
      expect(last.items.single.status, ResultStatus.pass);
      expect(last.exitCode, 0);
    },
  );

  test('BLDBAS-REC-3: a pipeline\'s steps are parts of its record', () async {
    File(p.join(ws.path, 'rectool_master.yaml')).writeAsStringSync('''
required-environment:
  pipelines:
    ci:
      executable: true
      core:
        - commands:
          - print one
          - print two
''');
    await run(['ci']);
    final last = const ResultStore().last(ws.path)!;
    expect(last.command, 'ci');
    expect(
      last.parts.map((x) => x.name),
      containsAll(['pipeline ci: print one', 'pipeline ci: print two']),
    );
  });

  test('BLDBAS-REC-4: help, version and a runner without a recorder write '
      'nothing', () async {
    await run(['--help']);
    await run(['--version']);
    await run([':build'], record: false);
    exitCode = 0;
    expect(Directory(p.join(ws.path, 'testlog')).existsSync(), isFalse);
  });

  test('BLDBAS-REC-5: a command\'s own record is written instead of the '
      'generic one, with the startup parts and the arguments', () async {
    await run([':own']);
    final last = const ResultStore().last(ws.path)!;
    expect(last.id, '20261221-120000-h-own0');
    expect(last.items.single.kind, ResultItemKind.rule);
    expect(last.arguments, [':own']);
    expect(last.toolVersion, '1.0.0');
    expect(
      last.parts.map((x) => x.name),
      containsAll(['startup: parse', 'batch a']),
    );
    expect(RunRecorder.takeContributed(), isNull);
  });
}
