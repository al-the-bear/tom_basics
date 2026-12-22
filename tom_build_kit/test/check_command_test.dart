/// `:check` through buildkit's runner: the first rule (config.schemas-fresh)
/// over a workspace, the cache, the selection, the report, `--json`,
/// `--timings`, and the run's own record in `testlog/results/`.
///
/// Test IDs: BK-CHK-1..6.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit/src/v2/executors/check_executor.dart';

/// A project rule for the batching: every pubspec without a description.
class _DescriptionRule extends CheckRule {
  const _DescriptionRule();
  @override
  String get id => 'test.description';
  @override
  int get version => 1;
  @override
  String get title => 'pubspecs describe their package';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.project;
  @override
  RuleInputs get inputs => const RuleInputs(globs: ['pubspec.yaml']);
  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    for (final f in context.snapshot.glob('pubspec.yaml'))
      if (!context.snapshot.text(f)!.contains('description:'))
        RuleFinding(
          'test.description.missing',
          'no description',
          file: f,
          evidence: context.scope.projectId,
        ),
  ];
}

void main() {
  late Directory root;
  late String ws;
  late String previous;

  setUp(() {
    previous = Directory.current.path;
    root = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_chk_')
            .resolveSymbolicLinksSync(),
        'root',
      ),
    );
    void write(String rel, String text) => File(p.join(root.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write('.tom/tom_root.yaml', 'version: 1\n');
    write('ws/buildkit_master.yaml', '');
    write('ws/a/pubspec.yaml', 'name: a\ndescription: A.\n');
    write('ws/b/pubspec.yaml', 'name: b\n');
    ws = p.join(root.path, 'ws');
    Directory.current = ws;
  });
  tearDown(() {
    Directory.current = previous;
    root.parent.deleteSync(recursive: true);
  });

  Future<(int, String)> buildkit(
    List<String> args, {
    List<CheckRule> rules = builtinRules,
  }) async {
    final out = StringBuffer();
    exitCode = 0;
    await createBuildkitRunner(
      output: StringBuffer(),
      executors: {
        ...createBuildkitExecutors(),
        checkCommandName: CheckExecutor(out: out, rules: rules),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, out.toString());
  }

  test('BK-CHK-1: missing schemas are findings with the command that fixes '
      'them; after it, the check passes', () async {
    final (code, text) = await buildkit([':check', '--jobs', '1']);
    expect(code, 1);
    expect(text, contains('=== config.schemas-fresh ==='));
    expect(text, contains('(repeat: buildkit :config-schemas)'));
    await buildkit([':config-schemas']);
    final (ok, after) = await buildkit([':check', '--jobs', '1']);
    expect(ok, 0, reason: after);
    expect(
      after.trim().split('\n').last,
      startsWith('Total: 1 item(s), 1 pass'),
    );
  });

  test('BK-CHK-2: the run\'s record is the check\'s: rule items with their '
      'findings, the startup and batch parts', () async {
    await buildkit([':check', '--jobs', '1']);
    final last = const ResultStore().last(ws)!;
    expect(last.command, ':check');
    expect(last.arguments, [':check', '--jobs', '1']);
    final item = last.items.single;
    expect(item.kind, ResultItemKind.rule);
    expect(item.id, 'config.schemas-fresh');
    expect(item.findings, hasLength(buildkitSchemaDocuments.length));
    expect(
      last.parts.map((x) => x.name),
      containsAll(['startup: parse', 'selection', 'batch ws']),
    );
    // One record per run: the generic one is not written beside it.
    expect(const ResultStore().read(ws), hasLength(1));
  });

  test(
    'BK-CHK-3: a second run comes from the cache; --no-cache runs again',
    () async {
      await buildkit([':check', '--jobs', '1']);
      final (_, cached) = await buildkit([':check', '--jobs', '1', '--json']);
      final doc = jsonDecode(cached) as Map<String, Object?>;
      final items = doc['items']! as List;
      expect((items.single as Map)['fromCache'], isTrue);
      expect(((doc['run']! as Map)['cache']! as Map)['hits'], 1);
      final (_, fresh) = await buildkit([
        ':check',
        '--jobs',
        '1',
        '--no-cache',
        '--json',
      ]);
      final freshItems = (jsonDecode(fresh) as Map)['items'] as List;
      expect((freshItems.single as Map).containsKey('fromCache'), isFalse);
    },
  );

  test('BK-CHK-4: project rules run in a batch per project, over worker '
      'isolates; -p and --rule select', () async {
    const rules = [SchemasFreshRule(), _DescriptionRule()];
    final (code, text) = await buildkit([
      ':check',
      '--jobs',
      '2',
      '--timings',
    ], rules: rules);
    expect(code, 1);
    expect(text, contains('batch ws/a'));
    expect(text, contains('batch ws/b'));
    // The record names scopes relative to the workspace folder; the batch
    // timings name them relative to the Tom root.
    expect(text, contains('=== test.description ===\n  FAIL b'));
    final (_, only) = await buildkit([
      '-p',
      'b',
      ':check',
      '--rule',
      'test',
      '--json',
      '--jobs',
      '1',
    ], rules: rules);
    final items = (jsonDecode(only) as Map)['items'] as List;
    expect(
      [
        for (final i in items)
          '${(i as Map)['id']} ${(i['scope'] as Map)['path']}',
      ],
      ['test.description b'],
    );
  });

  test('BK-CHK-5: an exception in buildkit_master.yaml covers a finding; '
      'the item passes with the finding excepted', () async {
    File(p.join(ws, 'buildkit_master.yaml')).writeAsStringSync('''
checks:
  exceptions:
    - rule: test.description
      path: b/pubspec.yaml
      reason: "b is a sketch"
''');
    final (code, text) = await buildkit(
      [':check', '--rule', 'test', '--jobs', '1', '-v'],
      rules: const [_DescriptionRule()],
    );
    expect(code, 0, reason: text);
    final last = const ResultStore().last(ws)!;
    final b = last.items.singleWhere((i) => i.scope.path == 'b');
    expect(b.findings.single.exception!.reason, 'b is a sketch');
  });

  test('BK-CHK-6: --json is the record in the one result format', () async {
    final (_, text) = await buildkit([':check', '--json', '--jobs', '1']);
    final record = RunRecord.fromJson(jsonDecode(text) as Map<String, Object?>);
    expect(record.command, ':check');
    expect(
      record.items.single.findings.first.code,
      'config.schemas-fresh.missing',
    );
  });
}
