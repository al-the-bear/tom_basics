/// D4rt inside buildkit: a rule script declared in buildkit.yaml runs under
/// `:check` on the embedded interpreter, a `checks: when:` condition skips a
/// rule, and a pipeline step `d4rt <script>` runs in the buildkit process.
///
/// Test IDs: BK-D4R-1..3.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit/src/v2/executors/check_executor.dart';

const _rule = '''
import 'package:tom_aibuild_base/scripting.dart';

void check(CheckContext c) {
  if (c.text('README.md')?.contains('TODO') ?? false) {
    c.finding('a.todo.found', 'README.md still has a TODO',
        file: 'README.md', line: c.lineOf('README.md', 'TODO'));
  }
}
''';

void main() {
  late Directory root;
  late String ws;
  late String previous;

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  setUp(() {
    previous = Directory.current.path;
    root = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_d4r_')
            .resolveSymbolicLinksSync(),
        'root',
      ),
    );
    write('.tom/tom_root.yaml', 'version: 1\n');
    write('ws/buildkit_master.yaml', '');
    write('ws/a/pubspec.yaml', 'name: a\ndescription: A.\n');
    write('ws/a/README.md', '# A\n\nTODO finish\n');
    write('ws/a/tool/checks/todo.dart', _rule);
    write('ws/a/buildkit.yaml', '''
project_id: AAA
checks:
  scripts:
    a.todo:
      script: tool/checks/todo.dart
      title: The README has no TODO
      inputs: [README.md]
''');
    ws = p.join(root.path, 'ws');
    Directory.current = ws;
  });
  tearDown(() {
    Directory.current = previous;
    root.parent.deleteSync(recursive: true);
  });

  Future<(int, String)> buildkit(List<String> args) async {
    final out = StringBuffer();
    exitCode = 0;
    await createBuildkitRunner(
      output: out,
      executors: {
        ...createBuildkitExecutors(),
        checkCommandName: CheckExecutor(out: out, rules: const []),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, out.toString());
  }

  test('BK-D4R-1: a rule script declared in buildkit.yaml runs under :check '
      'on the embedded interpreter; --timings shows its warm-up', () async {
    final (code, text) = await buildkit([
      ':check',
      '--jobs',
      '2',
      '--no-cache',
      '--timings',
    ]);
    expect(code, 1, reason: text);
    expect(text, contains('=== a.todo ==='));
    expect(text, contains('README.md still has a TODO'));
    expect(text, contains('d4rt: 1 warm-up(s)'));
    final last = const ResultStore().last(p.join(ws, 'a'))!;
    final item = last.items.singleWhere((i) => i.id == 'a.todo');
    expect(item.findings.single.location!.file, 'ws/a/README.md');
    expect(item.findings.single.location!.line, 3);
  });

  test(
    'BK-D4R-2: a `checks: when:` condition that is false skips the rule',
    () async {
      write('ws/buildkit_master.yaml', '''
checks:
  when:
    a.todo: "tool('no-such-tool-anywhere')"
''');
      final (code, text) = await buildkit([':check', '--jobs', '1']);
      expect(code, 0, reason: text);
      final item = const ResultStore()
          .last(p.join(ws, 'a'))!
          .items
          .singleWhere((i) => i.id == 'a.todo');
      expect(item.status, ResultStatus.skip);
      expect(item.reason, contains('no-such-tool-anywhere'));
    },
  );

  test('BK-D4R-3: a pipeline step `d4rt <script> <args>` runs the script in '
      'the buildkit process', () async {
    write('ws/tool/steps/stamp.dart', '''
import 'package:tom_aibuild_base/scripting.dart';

Future<void> step(StepContext c) async {
  c.write('out/stamp.txt', 'projects: \${c.workspace.projects.length} \${c.args.first}');
  c.log('stamped');
}
''');
    write('ws/buildkit_master.yaml', '''
pipelines:
  stamp:
    executable: true
    core:
      - commands:
          - d4rt tool/steps/stamp.dart now
''');
    final (code, text) = await buildkit(['stamp']);
    expect(code, 0, reason: text);
    expect(text, contains('stamped'));
    expect(
      File(p.join(ws, 'out', 'stamp.txt')).readAsStringSync(),
      'projects: 1 now',
    );
  });
}
