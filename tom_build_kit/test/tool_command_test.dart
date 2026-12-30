/// `:tool`: a project's own program from its buildkit.yaml `tools:`, compiled
/// AOT on first use into buildkit's cache and run with its arguments.
///
/// Test IDs: BK-TL-1..4.
@Timeout(Duration(minutes: 5))
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit_base/src/v2/executors/tool_executor.dart';

const _program = r'''
import 'dart:io';

void main(List<String> args) {
  print('echo ${args.join(' ')} in ${Directory.current.path.split('/').last}');
  if (args.contains('--check')) exit(args.contains('stale') ? 1 : 0);
  if (args.contains('fail')) exit(7);
}
''';

void main() {
  late Directory root;
  late String ws;
  late String previous;

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void package(String name, String id, {String freshness = '[--check]'}) {
    write(
      'ws/$name/pubspec.yaml',
      'name: $name\nenvironment:\n  sdk: ^3.5.0\n',
    );
    write('ws/$name/tool/echo.dart', _program);
    write('ws/$name/buildkit.yaml', '''
project_id: $id
tools:
  echo:
    entry: tool/echo.dart
    description: Echoes its arguments.
    outputs: [out.txt]
    freshness: $freshness
''');
  }

  setUpAll(() {
    previous = Directory.current.path;
    root = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_tl_')
            .resolveSymbolicLinksSync(),
        'root',
      ),
    );
    write('.tom/tom_root.yaml', 'version: 1\n');
    write('ws/buildkit_master.yaml', '');
    package('a', 'AAA');
    ws = p.join(root.path, 'ws');
  });
  tearDownAll(() {
    Directory.current = previous;
    root.parent.deleteSync(recursive: true);
  });

  Future<(int, String, String)> buildkit(List<String> args, String cwd) async {
    final out = StringBuffer();
    final err = StringBuffer();
    exitCode = 0;
    Directory.current = cwd;
    await createBuildkitRunner(
      output: StringBuffer(),
      executors: {
        ...createBuildkitExecutors(),
        toolCommandName: ToolExecutor(out: out, err: err),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, '$out', '$err');
  }

  test('BK-TL-1: --list lists the programs the projects declare', () async {
    final (code, out, _) = await buildkit([':tool', '--list'], ws);
    expect(code, 0);
    expect(out, contains('AAA'));
    expect(out, contains('echo'));
    expect(out, contains('tool/echo.dart  Echoes its arguments.'));
  });

  test('BK-TL-2: the first run compiles into buildkit\'s cache and runs '
      'with the arguments in the project folder; the next run comes from the '
      'cache', () async {
    final (code, out, err) = await buildkit([
      ':tool',
      'echo',
      'x',
      '--',
      '--verbose',
    ], p.join(ws, 'a'));
    expect(code, 0, reason: err);
    expect(err, contains('[tool] compiled echo'));
    expect(out.trim(), 'echo x --verbose in a');
    expect(
      File(
        p.join(ws, '.dart_tool', 'buildkit', 'tools', 'AAA', 'echo', 'echo'),
      ).existsSync(),
      isTrue,
    );
    final (again, out2, err2) = await buildkit([':tool', 'echo', 'y'], ws);
    expect(again, 0);
    expect(err2, isNot(contains('compiled')));
    expect(out2.trim(), 'echo y in a');
  });

  test('BK-TL-3: --fresh runs the freshness arguments; the program\'s exit '
      'code is the command\'s', () async {
    final (fresh, out, _) = await buildkit([':tool', 'echo', '--fresh'], ws);
    expect(fresh, 0);
    expect(out.trim(), 'echo --check in a');
    final (failed, _, _) = await buildkit([':tool', 'echo', 'fail'], ws);
    expect(failed, 7);
  });

  test('BK-TL-4: the current project wins, -p selects among several, '
      'ambiguity and unknown names are refused', () async {
    package('b', 'BBB', freshness: '[--check, stale]');
    final (ambiguous, _, _) = await buildkit([':tool', 'echo'], ws);
    expect(ambiguous, toolExitRefused);
    final (inB, outB, errB) = await buildkit([
      ':tool',
      'echo',
      '--fresh',
    ], p.join(ws, 'b'));
    expect(inB, 1, reason: errB);
    expect(outB.trim(), 'echo --check stale in b');
    final (selected, outSel, _) = await buildkit([
      '-p',
      'AAA',
      ':tool',
      'echo',
      'z',
    ], ws);
    expect(selected, 0);
    expect(outSel.trim(), 'echo z in a');
    final (unknown, _, _) = await buildkit([':tool', 'nothing'], ws);
    expect(unknown, toolExitRefused);
  });
}
