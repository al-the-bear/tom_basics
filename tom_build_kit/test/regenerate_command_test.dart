/// `:regenerate` on a fixture workspace: a `regenerate:` entry of each kind
/// (regenerated, then up to date by its hashes, again when an input or an
/// output changed), `--check` (current by a lookup, not current naming the
/// stale files while writing nothing, an entry's `check:` command, a
/// generator that writes outside its outputs), `--only` and the selection, a
/// failing generator put back, a `tools:` program as the generator, and the
/// D4rt and reflection generators buildkit drives (fake generators here).
///
/// Test IDs: BK-RGN-1..16.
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

/// The fixture generator: `gen.dart <mode> <kind> <counter>` reads every file
/// of `src/<kind>/` and writes `out/<kind>/all.txt` (their names and text,
/// upper case), counting its runs in `<counter>` (outside the project).
/// `fail` writes the output and exits 1; `extra` also writes
/// `notes/extra.txt`; `check` exits 0 when the output is what it writes.
const _generator = r'''
import 'dart:io';

void main(List<String> args) {
  final mode = args[0], kind = args[1];
  final src = Directory('src/$kind');
  final files = src.existsSync()
      ? (src.listSync().whereType<File>().toList()
          ..sort((a, b) => a.path.compareTo(b.path)))
      : <File>[];
  final text = [
    for (final f in files)
      '${f.uri.pathSegments.last}: ${f.readAsStringSync().trim()}'.toUpperCase(),
  ].join('\n');
  final out = File('out/$kind/all.txt');
  if (mode == 'check') {
    exit(out.existsSync() && out.readAsStringSync() == text ? 0 : 1);
  }
  File(args[2]).writeAsStringSync('x', mode: FileMode.append);
  out
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
  if (mode == 'extra') {
    File('notes/extra.txt')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('extra');
  }
  if (mode == 'fail') exit(1);
}
''';

const _kinds = ['fixtures', 'schemas', 'openapi', 'migrations', 'assets'];

void main() {
  late Directory root;
  late String ws;
  late String project;
  late String counters;
  late String previous;

  void write(String path, String text) => File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  String entry(String kind, {String mode = 'run', String? check}) =>
      '''
  $kind-step:
    kind: $kind
    inputs: ["src/$kind/**"]
    outputs: ["out/$kind/**"]
    command: [dart, tool/gen.dart, $mode, $kind, ${p.join(counters, kind)}]
${check == null ? '' : '    check: [dart, tool/gen.dart, check, $kind]\n'}''';

  void buildkitYaml(String entries) => write(
    p.join(project, 'buildkit.yaml'),
    'project_id: GEN\nregenerate:\n$entries',
  );

  int runs(String kind) {
    final f = File(p.join(counters, kind));
    return f.existsSync() ? f.readAsStringSync().length : 0;
  }

  setUp(() {
    previous = Directory.current.path;
    final tmp = Directory.systemTemp
        .createTempSync('bk_rgn_')
        .resolveSymbolicLinksSync();
    root = Directory(p.join(tmp, 'root'));
    counters = p.join(tmp, 'counters');
    Directory(counters).createSync(recursive: true);
    write(p.join(root.path, '.tom/tom_root.yaml'), 'version: 1\n');
    ws = p.join(root.path, 'ws');
    write(p.join(ws, 'buildkit_master.yaml'), '');
    project = p.join(ws, 'gen');
    write(
      p.join(project, 'pubspec.yaml'),
      'name: gen\nenvironment:\n  sdk: ^3.5.0\n',
    );
    write(p.join(project, 'tool/gen.dart'), _generator);
    for (final kind in _kinds) {
      write(p.join(project, 'src/$kind/a.txt'), 'alpha');
    }
    Directory.current = ws;
  });
  tearDown(() {
    Directory.current = previous;
    root.parent.deleteSync(recursive: true);
  });

  Future<(int, String)> buildkit(
    List<String> args, {
    RegenerateExecutor? executor,
  }) async {
    final out = StringBuffer();
    exitCode = 0;
    await createBuildkitRunner(
      output: StringBuffer(),
      executors: {
        ...createBuildkitExecutors(),
        regenerateCommandName: executor ?? RegenerateExecutor(out: out),
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, out.toString());
  }

  String output(String kind) =>
      File(p.join(project, 'out/$kind/all.txt')).readAsStringSync();

  var id = 0;
  for (final kind in _kinds) {
    id++;
    test('BK-RGN-$id: a `$kind` entry is regenerated, then up to date by its '
        'hashes; an input or a hand-edited output runs it again '
        '[2026-12-25]', () async {
      buildkitYaml(entry(kind));
      final (code, first) = await buildkit([':regenerate']);
      expect(code, 0, reason: first);
      expect(
        first,
        contains(
          '$kind $kind-step: regenerated, 1 file(s) '
          'changed',
        ),
      );
      expect(first, contains('generated-changed  ws/gen/out/$kind/all.txt'));
      expect(output(kind), 'A.TXT: ALPHA');
      expect(runs(kind), 1);

      final (_, second) = await buildkit([':regenerate']);
      expect(
        second,
        contains(
          '$kind $kind-step: up to date (inputs '
          'unchanged)',
        ),
      );
      expect(runs(kind), 1, reason: 'no generator started');

      write(p.join(project, 'src/$kind/b.txt'), 'beta');
      final (_, third) = await buildkit([':regenerate']);
      expect(third, contains('regenerated, 1 file(s) changed'));
      expect(output(kind), 'A.TXT: ALPHA\nB.TXT: BETA');
      expect(runs(kind), 2);

      write(p.join(project, 'out/$kind/all.txt'), 'edited');
      final (_, fourth) = await buildkit([':regenerate']);
      expect(fourth, contains('regenerated, 1 file(s) changed'));
      expect(output(kind), 'A.TXT: ALPHA\nB.TXT: BETA');
      expect(runs(kind), 3);

      final (_, forced) = await buildkit([':regenerate', '--force']);
      expect(forced, contains('regenerated, 0 file(s) changed'));
      expect(runs(kind), 4);
      expect(
        File(p.join(project, regenerateStateFile)).readAsStringSync(),
        contains('$kind-step'),
      );
    });
  }

  test('BK-RGN-6: --check: current by a lookup after a run; after an input '
      'changed, not current with the stale file named, nothing written, '
      'exit 1 [2026-12-25]', () async {
    buildkitYaml(entry('schemas'));
    await buildkit([':regenerate']);
    final (ok, current) = await buildkit([':regenerate', '--check']);
    expect(ok, 0, reason: current);
    expect(
      current,
      contains(
        'schemas schemas-step: current (inputs '
        'unchanged)',
      ),
    );
    expect(runs('schemas'), 1);

    write(p.join(project, 'src/schemas/b.txt'), 'beta');
    final (code, stale) = await buildkit([':regenerate', '--check']);
    expect(code, 1);
    expect(stale, contains('schemas schemas-step: NOT CURRENT'));
    expect(stale, contains('stale  ws/gen/out/schemas/all.txt'));
    expect(output('schemas'), 'A.TXT: ALPHA', reason: 'put back');
    expect(stale, contains('0 current, 1 not current, 0 failed'));
  });

  test('BK-RGN-7: --check runs an entry\'s check: command when its hashes '
      'changed; a current verdict is kept, so the next check is a lookup '
      '[2026-12-25]', () async {
    buildkitYaml(entry('openapi', check: 'yes'));
    final (code, missing) = await buildkit([':regenerate', '--check']);
    expect(code, 1, reason: missing);
    expect(missing, contains('openapi openapi-step: NOT CURRENT'));
    expect(runs('openapi'), 0, reason: 'the check command writes nothing');
    expect(Directory(p.join(project, 'out')).existsSync(), isFalse);

    await buildkit([':regenerate']);
    File(p.join(project, regenerateStateFile)).deleteSync();
    final (ok, current) = await buildkit([':regenerate', '--check']);
    expect(ok, 0, reason: current);
    expect(current, contains('openapi openapi-step: current'));
    final (_, lookup) = await buildkit([':regenerate', '--check']);
    expect(lookup, contains('current (inputs unchanged)'));
  });

  test('BK-RGN-8: --check of a generator that writes outside its outputs is '
      'a finding, and everything it wrote is put back [2026-12-25]', () async {
    buildkitYaml(entry('assets', mode: 'extra'));
    final (code, text) = await buildkit([':regenerate', '--check']);
    expect(code, 1);
    expect(text, contains('writes-undeclared  ws/gen/notes/extra.txt'));
    expect(text, contains('stale  ws/gen/out/assets/all.txt'));
    expect(Directory(p.join(project, 'notes')).existsSync(), isFalse);
    expect(Directory(p.join(project, 'out')).existsSync(), isFalse);
  });

  test('BK-RGN-9: a failing generator has every file it changed put back, '
      'its state forgotten, exit 1 [2026-12-25]', () async {
    buildkitYaml(entry('migrations'));
    await buildkit([':regenerate']);
    buildkitYaml(entry('migrations', mode: 'fail'));
    write(p.join(project, 'src/migrations/b.txt'), 'beta');
    final (code, text) = await buildkit([':regenerate']);
    expect(code, 1);
    expect(
      text,
      contains(
        'migrations migrations-step: FAILED (exit 1); its '
        '1 changed file(s) put back',
      ),
    );
    expect(output('migrations'), 'A.TXT: ALPHA');
    expect(
      File(p.join(project, regenerateStateFile)).readAsStringSync(),
      isNot(contains('migrations-step')),
    );
  });

  test(
    'BK-RGN-10: --only takes step names and kinds; -p and --path select '
    'the projects; --dry-run names the steps and runs none [2026-12-25]',
    () async {
      buildkitYaml(entry('fixtures') + entry('schemas'));
      write(p.join(ws, 'other/pubspec.yaml'), 'name: other\n');
      write(
        p.join(ws, 'other/buildkit.yaml'),
        'project_id: OTH\nregenerate:\n${entry('assets').replaceAll('tool/gen.dart', '../gen/tool/gen.dart')}',
      );
      final (_, dry) = await buildkit([':regenerate', '--dry-run']);
      expect(
        dry,
        contains(
          'fixtures fixtures-step: [DRY RUN] would '
          'regenerate',
        ),
      );
      expect(dry, contains('OTH (ws/other)'));
      expect(runs('fixtures'), 0);

      final (_, byKind) = await buildkit([':regenerate', '--only', 'schemas']);
      expect(byKind, contains('schemas-step: regenerated'));
      expect(byKind, isNot(contains('fixtures-step')));
      expect(byKind, isNot(contains('OTH')));
      final (_, byName) = await buildkit([
        ':regenerate',
        '--only',
        'fixtures-step',
        '-p',
        'GEN',
      ]);
      expect(byName, contains('fixtures-step: regenerated'));
      final (_, byPath) = await buildkit([':regenerate', '--path', 'ws/other']);
      expect(byPath, contains('OTH (ws/other)'));
      expect(byPath, isNot(contains('GEN (ws/gen)')));
      final (code, none) = await buildkit([':regenerate', '--only', 'nothing']);
      expect(code, isNot(0), reason: none);
    },
  );

  test('BK-RGN-11: a tools: program is the generator, run compiled; its '
      'freshness: arguments are its check [2026-12-25]', () async {
    write(p.join(project, 'buildkit.yaml'), '''
project_id: GEN
tools:
  gen:
    entry: tool/gen.dart
    freshness: [check, fixtures]
regenerate:
  vectors:
    kind: fixtures
    inputs: ["src/fixtures/**"]
    outputs: ["out/fixtures/**"]
    tool: gen
    args: [run, fixtures, ${p.join(counters, 'fixtures')}]
''');
    final pub = await Process.run('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: project);
    expect(pub.exitCode, 0, reason: '${pub.stdout}${pub.stderr}');
    final (code, text) = await buildkit([':regenerate']);
    expect(code, 0, reason: text);
    expect(text, contains('fixtures vectors: regenerated, 1 file(s) changed'));
    expect(output('fixtures'), 'A.TXT: ALPHA');
    write(p.join(project, 'src/fixtures/b.txt'), 'beta');
    final (stale, check) = await buildkit([':regenerate', '--check']);
    expect(stale, 1, reason: check);
    expect(check, contains('fixtures vectors: NOT CURRENT'));
    expect(output('fixtures'), 'A.TXT: ALPHA');
  });

  group('the generators buildkit drives', () {
    late String fakes;

    /// A fake generator: `--version`, `--dry-run` / `--check` (reports
    /// `lib/a.g.dart` when it is not `lib/a.dart` with a header), and a run
    /// that writes it.
    String fake(String name, {required bool d4rt}) {
      final path = p.join(fakes, name);
      final check = d4rt
          ? r'''echo "[DRY RUN]"; if [ "$want" != "$have" ]; then echo "  would change lib/a.g.dart"; fi; exit 0'''
          : r'''if [ "$want" != "$have" ]; then echo "  STALE (differs): lib/a.g.dart"; exit 1; fi; exit 0''';
      write(path, '''
#!/bin/sh
want="// generated
\$(cat lib/a.dart)"
have="\$(cat lib/a.g.dart 2>/dev/null)"
case "\$1" in
  --version) echo "$name 9.9.9" ;;
  --dry-run|--check) $check ;;
  *) printf '%s\\n' "\$want" > lib/a.g.dart ;;
esac
''');
      Process.runSync('chmod', ['+x', path]);
      return path;
    }

    setUp(() {
      fakes = p.join(root.parent.path, 'fakes');
      write(p.join(project, 'lib/a.dart'), 'class A {}');
      // The driven generators read the resolved dependencies.
      write(p.join(project, 'pubspec.lock'), 'packages: {}\n');
    });

    test('BK-RGN-12: a d4rt project\'s bridges: regenerated with d4rtgen, '
        'then up to date; --check runs d4rtgen --dry-run and names a stale '
        'bridge [2026-12-25]', () async {
      write(
        p.join(project, 'buildkit.yaml'),
        'project_id: GEN\nd4rtgen:\n  libraries: []\n',
      );
      final executor = RegenerateExecutor(
        out: StringBuffer(),
        d4rtgen: fake('d4rtgen', d4rt: true),
      );
      final out = executor.out! as StringBuffer;
      await buildkit([':regenerate', '--only', 'bridges'], executor: executor);
      expect(
        out.toString(),
        contains(
          'bridges d4rtgen: regenerated, 1 '
          'file(s) changed',
        ),
      );
      expect(
        out.toString(),
        contains('generated-changed  ws/gen/lib/a.g.dart'),
      );
      out.clear();
      await buildkit([':regenerate', '--only', 'd4rtgen'], executor: executor);
      expect(out.toString(), contains('bridges d4rtgen: up to date'));
      out.clear();
      write(p.join(project, 'lib/a.dart'), 'class A { int x = 1; }');
      final (code, _) = await buildkit([
        ':regenerate',
        '--only',
        'bridges',
        '--check',
      ], executor: executor);
      expect(code, 1);
      expect(out.toString(), contains('bridges d4rtgen: NOT CURRENT'));
      expect(out.toString(), contains('stale  lib/a.g.dart'));
    }, testOn: '!windows');

    test('BK-RGN-13: a reflection project\'s files: regenerated with '
        'reflectiongenerator; --check runs reflectiongenerator --check '
        '[2026-12-25]', () async {
      write(
        p.join(project, 'buildkit.yaml'),
        'project_id: GEN\ntom_reflection_generator:\n  entry_points: []\n',
      );
      final executor = RegenerateExecutor(
        out: StringBuffer(),
        reflectiongenerator: fake('reflectiongenerator', d4rt: false),
      );
      final out = executor.out! as StringBuffer;
      final (code, _) = await buildkit([
        ':regenerate',
        '--only',
        'reflection',
        '--check',
      ], executor: executor);
      expect(code, 1);
      expect(
        out.toString(),
        contains(
          'reflection reflectiongenerator: NOT '
          'CURRENT',
        ),
      );
      expect(out.toString(), contains('STALE (differs): lib/a.g.dart'));
      expect(File(p.join(project, 'lib/a.g.dart')).existsSync(), isFalse);
      out.clear();
      await buildkit([
        ':regenerate',
        '--only',
        'reflection',
      ], executor: executor);
      expect(
        out.toString(),
        contains(
          'reflection reflectiongenerator: '
          'regenerated, 1 file(s) changed',
        ),
      );
      out.clear();
      final (ok, _) = await buildkit([
        ':regenerate',
        '--only',
        'reflection',
        '--check',
      ], executor: executor);
      expect(ok, 0, reason: out.toString());
      expect(out.toString(), contains('current (inputs unchanged)'));
    }, testOn: '!windows');

    test('BK-RGN-15: --check shows a Windows path the generators print with '
        'its separators, also through the console rendering (build_tom '
        'genfresh1) [2026-12-29]', () async {
      write(
        p.join(project, 'buildkit.yaml'),
        'project_id: GEN\nd4rtgen:\n  libraries: []\n'
        'tom_reflection_generator:\n  entry_points: []\n',
      );
      // Generators on Windows: d4rtgen's dry run and its warning, the
      // reflection generator's STALE line, in Windows form.
      final d4rt = p.join(fakes, 'd4rtgen_win');
      write(d4rt, r'''#!/bin/sh
printf '%s\n' "[DRY RUN]"
printf '%s\n' '  would change lib\src\bridges\cli_api_bridges.b.dart'
printf '%s\n' "  warning: path = 'C:\Code\al_the_bear\gen\pubspec.lock'"
exit 0
''');
      final refl = p.join(fakes, 'reflection_win');
      write(refl, r'''#!/bin/sh
printf '%s\n' '  STALE (differs): lib\src\gen.reflection_segment.dart' >&2
exit 1
''');
      Process.runSync('chmod', ['+x', d4rt, refl]);
      final executor = RegenerateExecutor(
        out: StringBuffer(),
        d4rtgen: d4rt,
        reflectiongenerator: refl,
      );
      final out = executor.out! as StringBuffer;
      final (code, _) = await buildkit([
        ':regenerate',
        '--check',
        '--only',
        'bridges',
        '--only',
        'reflection',
      ], executor: executor);
      expect(code, 1);
      final text = '$out';
      const stale = r'stale  lib\src\bridges\cli_api_bridges.b.dart';
      const segment = r'STALE (differs): lib\src\gen.reflection_segment.dart';
      expect(text, contains(stale));
      expect(text, contains(segment));
      // The binaries build prints this output inside its report, and a tool
      // in runWithConsoleMarkdown renders what it prints.
      final rendered = renderConsoleMarkdown(text, styled: false);
      expect(rendered, contains(stale));
      expect(rendered, contains(segment));
      expect(
        renderConsoleMarkdown(
          r"  warning: path = 'C:\Code\al_the_bear\gen\pubspec.lock'",
          styled: false,
        ),
        r"  warning: path = 'C:\Code\al_the_bear\gen\pubspec.lock'",
      );
      // Without a lock the check says so instead of the generator's error.
      File(p.join(project, 'pubspec.lock')).deleteSync();
      out.clear();
      final (noLock, _) = await buildkit([
        ':regenerate',
        '--check',
        '--only',
        'bridges',
      ], executor: executor);
      expect(noLock, 1);
      expect('$out', contains('bridges d4rtgen: FAILED'));
      expect('$out', contains('no pubspec.lock: the dependencies are not resolved'));
    }, testOn: '!windows');

    test('BK-RGN-16: a stale output git ignores (a host-local runner such as '
        'bin/d4rtrun.b.dart) is named, not judged: the committed files '
        'decide (build_tom genfresh1) [2026-12-29]', () async {
      write(
        p.join(project, 'buildkit.yaml'),
        'project_id: GEN\nd4rtgen:\n  libraries: []\n'
        'tom_reflection_generator:\n  entry_points: []\n',
      );
      write(p.join(project, '.gitignore'), 'd4rtrun.b.dart\n*.local.dart\n');
      Process.runSync('git', ['init', '-q'], workingDirectory: project);
      String fakeGen(String name, String body) {
        final path = p.join(fakes, name);
        write(path, '#!/bin/sh\n$body\n');
        Process.runSync('chmod', ['+x', path]);
        return path;
      }

      Future<String> check(String d4rt, String refl) async {
        final executor = RegenerateExecutor(
          out: StringBuffer(),
          d4rtgen: d4rt,
          reflectiongenerator: refl,
        );
        await buildkit([
          ':regenerate',
          '--check',
          '--only',
          'bridges',
          '--only',
          'reflection',
        ], executor: executor);
        return '${executor.out}';
      }

      final onlyIgnored = await check(
        fakeGen(
          'd4rt_ignored',
          "printf '%s\\n' '[DRY RUN]' '  would change  bin/d4rtrun.b.dart'",
        ),
        fakeGen(
          'refl_ignored',
          "printf '%s\\n' '  STALE (differs): lib/x.local.dart' >&2; exit 1",
        ),
      );
      expect(onlyIgnored, contains('bridges d4rtgen: current'));
      expect(onlyIgnored, contains('reflection reflectiongenerator: current'));
      expect(
        onlyIgnored,
        contains('not judged  bin/d4rtrun.b.dart (ignored by git'),
      );
      expect(
        onlyIgnored,
        contains('not judged  lib/x.local.dart (ignored by git'),
      );
      final alsoCommitted = await check(
        fakeGen(
          'd4rt_both',
          "printf '%s\\n' '[DRY RUN]' '  would change  bin/d4rtrun.b.dart' "
              "'  would change  lib/a.g.dart'",
        ),
        fakeGen('refl_ok', 'exit 0'),
      );
      expect(alsoCommitted, contains('bridges d4rtgen: NOT CURRENT'));
      expect(alsoCommitted, contains('stale  lib/a.g.dart'));
      expect(alsoCommitted, isNot(contains('stale  bin/d4rtrun.b.dart')));
    }, testOn: '!windows');
  });

  test('BK-RGN-14: an entry that breaks the section\'s rules is no step; a '
      'project without regenerate: or a generator nature has none '
      '[2026-12-25]', () async {
    write(
      p.join(project, 'buildkit.yaml'),
      'project_id: GEN\nregenerate:\n  bad: {kind: code, inputs: [a], '
      'outputs: [b], command: [x]}\n',
    );
    final (code, text) = await buildkit([':regenerate']);
    expect(code, 0, reason: text);
    expect(text, isNot(contains('bad')));
    expect(text, contains('0 step(s)'));
  });
}
