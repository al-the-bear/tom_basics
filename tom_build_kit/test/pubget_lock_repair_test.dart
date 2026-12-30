// BK-PUBLR: `buildkit :pubget` repairs a project's library lock before
// `pub get`: a stale `tom_*` resolution
// against pub.dev gets `pub upgrade --unlock-transitive` of it, and the run
// ends with one summary line `locks: <n> moved, <m> held`; a tracked lock is
// left alone; `--no-lock-repair` turns the step off. pub.dev is a recorded
// index and the repair's pub a stub; `pub get` itself runs for real on a
// package without dependencies.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit_base/commands.dart';

String lock(String tomX) =>
    'packages:\n'
    '  tom_x:\n'
    '    dependency: "direct main"\n'
    '    description:\n'
    '      name: tom_x\n'
    '    source: hosted\n'
    '    version: "$tomX"\n'
    'sdks:\n  dart: ">=3.0.0 <4.0.0"\n';

void main() {
  late Directory tmp;
  late String root;
  late String previous;
  late String pkg;
  late List<List<String>> calls;

  setUp(() {
    previous = Directory.current.path;
    tmp = Directory.systemTemp.createTempSync('bk_publr_');
    root = tmp.resolveSymbolicLinksSync();
    File(p.join(root, 'buildkit_master.yaml')).writeAsStringSync('');
    pkg = p.join(root, 'alpha');
    File(p.join(pkg, 'pubspec.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: alpha\nenvironment:\n  sdk: ^3.0.0\n');
    File(p.join(pkg, 'pubspec.lock')).writeAsStringSync(lock('1.0.0'));
    Directory.current = root;
  });
  tearDown(() {
    Directory.current = previous;
    tmp.deleteSync(recursive: true);
  });

  final index = MapPubDevIndex([
    PubPackage('tom_x', const [PubVersion('1.0.0'), PubVersion('1.2.0')]),
  ]);

  Future<String> pubget(List<String> extra) async {
    calls = [];
    final printed = StringBuffer();
    await runZoned(
      () => createBuildkitRunner(
        output: printed,
        executors: {
          ...createBuildkitExecutors(),
          'pubget': PubGetExecutor(
            index: index,
            runner: (command, cwd) async {
              calls.add(command);
              File(p.join(cwd, 'pubspec.lock'))
                  .writeAsStringSync(lock('1.2.0'));
              return (0, 'Changed 1 dependency!');
            },
          ),
        },
        recorder: RunRecorder(tool: 'buildkit', readLoad: false),
      ).runToCompletion(['-R', root, '-s', root, ':pubget', ...extra]),
      zoneSpecification: ZoneSpecification(
        print: (_, _, _, line) => printed.writeln(line),
      ),
    );
    exitCode = 0;
    return printed.toString();
  }

  test('BK-PUBLR-1: a stale library lock moves before pub get, says so, and '
      'the run ends with the summary line [2026-12-28]', () async {
    final out = await pubget([]);
    expect(calls, [
      ['dart', 'pub', 'upgrade', '--unlock-transitive', 'tom_x'],
    ]);
    expect(out, contains('locks: moved tom_x 1.0.0 -> 1.2.0'));
    expect(out, contains('locks: 1 moved, 0 held'));
  });

  test('BK-PUBLR-2: --no-lock-repair runs no repair and prints no summary; '
      'a tracked lock is left alone [2026-12-28]', () async {
    var out = await pubget(['--no-lock-repair']);
    expect(calls, isEmpty);
    expect(out, isNot(contains('locks: ')));
    for (final args in [
      ['init', '-q'],
      ['add', '-f', 'alpha/pubspec.lock', 'alpha/pubspec.yaml'],
      ['-c', 'user.name=t', '-c', 'user.email=t@t', 'commit', '-qm', 'x'],
    ]) {
      Process.runSync('git', ['-C', root, ...args]);
    }
    File(p.join(pkg, 'pubspec.lock')).writeAsStringSync(lock('1.0.0'));
    out = await pubget([]);
    expect(calls, isEmpty);
    expect(out, contains('locks: 0 moved, 0 held'));
  });
}
