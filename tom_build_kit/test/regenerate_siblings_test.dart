/// `:regenerate` with an entry whose globs open with `../`: a generator in
/// one project that reads and writes another project of the same
/// repository. Regenerated, then up to date by the sibling files' hashes,
/// again when a sibling input changed; `--check` names a hand-edited sibling
/// output and puts it back; a `../` glob leaving the repository is refused.
///
/// Test IDs: BK-RGS-1..3.
@Timeout(Duration(minutes: 4))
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
import 'package:tom_build_kit_base/src/v2/executors/regenerate_executor.dart';

/// Reads `../lib_pkg/src/*.txt`, writes `../lib_pkg/gen/all.txt` (their
/// text, upper case) and counts its runs in the file named by its argument.
const _copy = r'''
import 'dart:io';

void main(List<String> args) {
  final files = Directory('../lib_pkg/src').listSync().whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  File(args[0]).writeAsStringSync('x', mode: FileMode.append);
  File('../lib_pkg/gen/all.txt')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(
      [for (final f in files) f.readAsStringSync().trim().toUpperCase()]
          .join('\n'),
    );
}
''';

void main() {
  late Directory tmp;
  late String ws;
  late String gen;
  late String lib;
  late String counter;
  late String previous;

  void write(String path, String text) => File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void entry(String outputs) => write(p.join(gen, 'buildkit.yaml'), '''
project_id: GEN
regenerate:
  copy:
    kind: sources
    inputs: ["../lib_pkg/src/**"]
    outputs: ["$outputs"]
    command: [dart, tool/copy.dart, $counter]
''');

  int runs() {
    final f = File(counter);
    return f.existsSync() ? f.readAsStringSync().length : 0;
  }

  setUp(() {
    previous = Directory.current.path;
    tmp = Directory(
      Directory.systemTemp.createTempSync('bk_rgs_').resolveSymbolicLinksSync(),
    );
    final root = p.join(tmp.path, 'root');
    counter = p.join(tmp.path, 'runs');
    write(p.join(root, '.tom/tom_root.yaml'), 'version: 1\n');
    // The workspace folder is a repository of the root: the model finds
    // the repository holding a project from repos.yaml and the clones.
    write(p.join(root, 'repos.yaml'), '''
version: 2
root: {url: "git@example.test:root.git", branch: main}
repos:
  - {path: ws, url: "git@example.test:ws.git", kind: code, branch: main}
''');
    ws = p.join(root, 'ws');
    write(p.join(ws, 'buildkit_master.yaml'), '');
    for (final dir in [root, ws]) {
      Process.runSync('git', ['init', '-q'], workingDirectory: dir);
    }
    gen = p.join(ws, 'gen');
    lib = p.join(ws, 'lib_pkg');
    write(
      p.join(gen, 'pubspec.yaml'),
      'name: gen\nenvironment:\n  sdk: ^3.5.0\n',
    );
    write(p.join(gen, 'tool/copy.dart'), _copy);
    write(
      p.join(lib, 'pubspec.yaml'),
      'name: lib_pkg\nenvironment:\n  sdk: ^3.5.0\n',
    );
    write(p.join(lib, 'src/a.txt'), 'alpha');
    Directory.current = ws;
  });
  tearDown(() {
    Directory.current = previous;
    tmp.deleteSync(recursive: true);
  });

  Future<(int, String)> buildkit(List<String> args) async {
    final out = StringBuffer();
    exitCode = 0;
    await createBuildkitRunner(
      output: StringBuffer(),
      executors: {
        ...createBuildkitExecutors(),
        regenerateCommandName: RegenerateExecutor(out: out),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, out.toString());
  }

  String output() =>
      File(p.join(lib, 'gen/all.txt')).readAsStringSync();

  test('BK-RGS-1: the sibling output is regenerated and named, then up to '
      'date by the sibling files\' hashes, again when a sibling input '
      'changed [2026-12-27]', () async {
    entry('../lib_pkg/gen/**');
    final (code, first) = await buildkit([':regenerate', '-p', 'GEN']);
    expect(code, 0, reason: first);
    expect(first, contains('sources copy: regenerated, 1 file(s) changed'));
    expect(first, contains('generated-changed  ws/lib_pkg/gen/all.txt'));
    expect(output(), 'ALPHA');
    expect(runs(), 1);

    final (_, second) = await buildkit([':regenerate', '-p', 'GEN']);
    expect(second, contains('sources copy: up to date (inputs unchanged)'));
    expect(runs(), 1);

    write(p.join(lib, 'src/b.txt'), 'beta');
    final (_, third) = await buildkit([':regenerate', '-p', 'GEN']);
    expect(third, contains('regenerated, 1 file(s) changed'));
    expect(output(), 'ALPHA\nBETA');
    expect(runs(), 2);
  });

  test('BK-RGS-2: --check names a hand-edited sibling output as stale and '
      'puts it back [2026-12-27]', () async {
    entry('../lib_pkg/gen/**');
    await buildkit([':regenerate', '-p', 'GEN']);
    write(p.join(lib, 'gen/all.txt'), 'edited');
    final (code, out) = await buildkit([':regenerate', '-p', 'GEN', '--check']);
    expect(code, 1, reason: out);
    expect(out, contains('sources copy: NOT CURRENT'));
    expect(out, contains('stale  ws/lib_pkg/gen/all.txt'));
    expect(output(), 'edited', reason: '--check writes nothing');
  });

  test('BK-RGS-3: a ../ glob that leaves the repository is refused; the '
      'generator does not run [2026-12-27]', () async {
    entry('../../elsewhere/out/**');
    final (code, out) = await buildkit([':regenerate', '-p', 'GEN']);
    expect(code, 1, reason: out);
    expect(
      out,
      contains(
        'sources copy: FAILED: `../../elsewhere/out` lies outside the '
        'repository',
      ),
    );
    expect(runs(), 0);
  });
}
