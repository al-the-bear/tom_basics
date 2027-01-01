/// The guards and helpers of the D4rt part: the eval time limit and the
/// watchdog of a callback that never returns, read-only rule scripts, a rule
/// script stopped at its timeout, `runScript` (`buildkit :dcli`),
/// `markdown(path)` from a rule script, and version skew.
///
/// Test IDs: AIBBAS-GRD-1..9.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/d4rt.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

const _facade = "import 'package:tom_aibuild_base/scripting.dart';\n";
const _dcli = "import 'package:tom_dcli/dcli.dart';\n";

void main() {
  late ModelFixture f;
  late Directory cache;

  setUp(() {
    f = ModelFixture.create();
    cache = Directory.systemTemp.createTempSync('aibb_grd_cache_');
    f.write('wa/pkg/one/README.md', '# One\n');
    f.write('wa/pkg/one/buildkit.yaml', 'project_id: ONE\n');
  });
  tearDown(() {
    f.delete();
    cache.deleteSync(recursive: true);
    ScriptEngine.host = null;
  });

  StepContext step() => StepContext(
    workspace: ScriptWorkspace(
      root: f.abs('.'),
      folder: f.abs('wa'),
      projects: const [],
    ),
    folder: f.abs('wa'),
  );

  Future<CheckRun> check({Duration? itemTimeout, int jobs = 1}) async {
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    return CheckRunner(
      model,
      rules: scriptRulesOf(model),
      options: CheckOptions(
        jobs: jobs,
        useCache: false,
        cacheFolder: '${cache.path}/verdicts',
        hashCacheFile: '${cache.path}/hashes.json',
        conditions: scriptConditions(model),
        itemTimeout: itemTimeout,
      ),
    ).run();
  }

  void declare(Map<String, String> scripts) {
    final entries = StringBuffer();
    for (final e in scripts.entries) {
      f.write('wa/pkg/one/tool/checks/${e.key}.dart', e.value);
      entries.write('''
    one.${e.key}:
      script: tool/checks/${e.key}.dart
      title: ${e.key}
      inputs: ["**.md"]
''');
    }
    f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
checks:
  scripts:
$entries''');
  }

  test('AIBBAS-GRD-1: an eval callback over its time limit is an error '
      'naming the limit [2026-12-22]', () async {
    final context = EvalContext(folder: f.abs('wa'));
    expect(evalTimeLimit, const Duration(seconds: 1));
    await expectLater(
      ScriptEngine.instance.condition(
        "succeeds('sleep', ['0.4'])",
        context,
        limit: const Duration(milliseconds: 100),
      ),
      throwsA(
        isA<ScriptException>().having(
          (e) => e.message,
          'message',
          allOf(contains('ms, over the 100 ms limit of an eval callback')),
        ),
      ),
    );
    expect(await ScriptEngine.instance.condition('true', context), isTrue);
  });

  test(
    'AIBBAS-GRD-2: a callback that never returns ends the process after '
    'its hang limit, naming it; a quick one ends normally [2026-12-22]',
    () async {
      final probe = p.join('test', 'd4rt', 'eval_hang_probe.dart');
      final quick = await Process.run('dart', ['run', probe, 'quick']);
      expect(quick.exitCode, 0, reason: '${quick.stderr}');
      expect('${quick.stdout}', contains('answer true'));
      // Why: `dart run` compiles the probe first, which alone takes about two
      // minutes on a loaded machine; the limit only catches a guard that
      // never stops the process, inside the file's five-minute timeout.
      final hang = await Process.run('dart', [
        'run',
        probe,
        'hang',
      ]).timeout(const Duration(minutes: 4));
      expect(hang.exitCode, 70, reason: '${hang.stdout}${hang.stderr}');
      expect(
        '${hang.stderr}',
        contains('still runs after 2 s (its limit is 1 s): stopped'),
      );
    },
  );

  test('AIBBAS-GRD-3: a rule script calling a DCli write operation fails '
      'with the call named; a step script may call it [2026-12-22]', () async {
    final target = f.abs('wa/touched.txt');
    declare({
      'touches':
          "$_facade${_dcli}void check(CheckContext c) { touch('$target', create: true); }",
      'writes':
          "$_facade${_dcli}void check(CheckContext c) { '$target'.write('x'); }",
      'runs': "$_facade${_dcli}void check(CheckContext c) { 'true'.run; }",
      'reads':
          "$_facade${_dcli}void check(CheckContext c) { if (!exists('$target')) c.finding('none', 'no file'); }",
    });
    final run = await check();
    ResultItem item(String id) =>
        run.record.items.singleWhere((i) => i.id == 'one.$id');
    expect(item('touches').status, ResultStatus.error);
    expect(item('touches').reason, contains('read-only: `touch`'));
    expect(item('writes').reason, contains('read-only: `String.write`'));
    expect(item('runs').reason, contains('read-only: `String.run`'));
    expect(item('reads').status, ResultStatus.fail);
    expect(File(target).existsSync(), isFalse);

    await ScriptEngine.instance.call(
      "$_facade${_dcli}Future<void> step(StepContext c) async { touch('$target', create: true); }",
      'tool/steps/touch.dart',
      'step',
      step(),
    );
    expect(File(target).existsSync(), isTrue);
    expect(
      ScriptEngine.instance.guarded,
      containsAll([
        'touch',
        'copy',
        'delete',
        'run',
        'StringAsProcess.write',
        'FileSync',
      ]),
    );
  });

  test('AIBBAS-GRD-4: a hanging rule script is stopped at its timeout and '
      'reported timed-out; the batch goes on with its next item '
      '[2026-12-22]', () async {
    declare({
      'hangs': '${_facade}void check(CheckContext c) { while (true) {} }',
      'later':
          "${_facade}void check(CheckContext c) { c.finding('x', 'ran'); }",
    });
    for (final jobs in [1, 2]) {
      final watch = Stopwatch()..start();
      final run = await check(
        itemTimeout: const Duration(seconds: 3),
        jobs: jobs,
      );
      expect(watch.elapsed, lessThan(const Duration(seconds: 60)));
      final hung = run.record.items.singleWhere((i) => i.id == 'one.hangs');
      expect(hung.status, ResultStatus.timedOut, reason: 'jobs $jobs');
      expect(hung.reason, 'stopped after its timeout of 3 s');
      final after = run.record.items.singleWhere((i) => i.id == 'one.later');
      expect(after.status, ResultStatus.fail, reason: 'jobs $jobs');
      expect(run.record.exitCode, 1);
    }
  });

  test('AIBBAS-GRD-5: runScript runs a :dcli script: main with or without '
      'its arguments, DCli writes allowed, an init source before it '
      '[2026-12-22]', () async {
    final out = f.abs('wa/out.txt');
    await ScriptEngine.instance.runScript(
      "${_dcli}void main(List<String> args) { '$out'.write(args.join(',')); }",
      'hook.dart',
      args: const ['a', 'b'],
    );
    expect(File(out).readAsStringSync().trim(), 'a,b');
    await ScriptEngine.instance.runScript(
      "${_dcli}void main() { '$out'.write(greeting()); }",
      'hook.dart',
      initSource: "${_dcli}String greeting() => 'hello';",
    );
    expect(File(out).readAsStringSync().trim(), 'hello');
    await expectLater(
      ScriptEngine.instance.runScript(
        "import 'package:yaml/yaml.dart';\nvoid main() {}",
        'hook.dart',
      ),
      throwsA(isA<ScriptException>()),
    );
  });

  test('AIBBAS-GRD-6: a rule script reads headings, links and code blocks '
      'with markdown(path) [2026-12-22]', () async {
    f.write('wa/pkg/one/doc/guide.md', '''
# Guide

See [the readme](../README.md) and [nowhere](missing.md#part).

```dart
void main() {}
```

## Usage
''');
    declare({
      'md':
          '''
${_facade}void check(CheckContext c) {
  final md = c.markdown('doc/guide.md')!;
  final h = md.headings.map((h) => '\${h.level}:\${h.text}@\${h.line}').join(',');
  final l = md.links.map((l) => '\${l.target}@\${l.line}').join(',');
  final b = md.codeBlocks.map((b) => '\${b.language}@\${b.line}').join(',');
  c.finding('md', '\$h|\$l|\$b|\${md.anchors.join(' ')}|\${c.markdown('none.md') == null}');
}
''',
    });
    final run = await check();
    final item = run.record.items.singleWhere((i) => i.id == 'one.md');
    expect(
      item.findings.single.message,
      '1:Guide@1,2:Usage@9|../README.md@3,missing.md#part@3|dart@5|'
      'guide usage|true',
    );
  });

  test('AIBBAS-GRD-7: a script requiring a newer host fails with "needs '
      'buildkit >= x.y"; a requirement on another tool or an older version '
      'passes [2026-12-22]', () async {
    ScriptEngine.host = const ScriptHost('buildkit', '1.70.0+5');
    Future<Object?> run(String header) => ScriptEngine.instance.call(
      '$header\n${_facade}Future<void> step(StepContext c) async {}',
      'tool/steps/new.dart',
      'step',
      step(),
    );
    await expectLater(
      run('// requires: buildkit >= 1.71'),
      throwsA(
        isA<ScriptException>().having(
          (e) => e.message,
          'message',
          'needs buildkit >= 1.71 (this is buildkit 1.70.0)',
        ),
      ),
    );
    await run('// requires: buildkit >= 1.70.0');
    await run('// requires: buildkit >= 1.9');
    await run('// requires: testkit >= 9.0');
    expect(compareVersions('1.10.0', '1.9.0'), greaterThan(0));
    // A rule script runs in a worker isolate; its rule carries the host.
    declare({
      'newer':
          '// requires: buildkit >= 2.0\n${_facade}void check(CheckContext c) {}',
    });
    final checked = await check();
    final newer = checked.record.items.singleWhere((i) => i.id == 'one.newer');
    expect(newer.status, ResultStatus.error);
    expect(
      newer.reason,
      contains('needs buildkit >= 2.0 (this is buildkit 1.70.0)'),
    );
  });

  test('AIBBAS-GRD-8: a facade member the host lacks reads as version skew, '
      'not as a missing member [2026-12-22]', () async {
    ScriptEngine.host = const ScriptHost('buildkit', '1.70.0');
    for (final body in ['c.markdownz("x");', 'c.noSuchGetter;']) {
      await expectLater(
        ScriptEngine.instance.call(
          '${_facade}Future<void> step(StepContext c) async { $body }',
          'tool/steps/skew.dart',
          'step',
          step(),
        ),
        throwsA(
          isA<ScriptException>().having(
            (e) => e.message,
            'message',
            startsWith('needs a newer buildkit than 1.70.0: `StepContext.'),
          ),
        ),
      );
    }
    expect(
      skewMessage(
        "Undefined property or method 'x' on bridged instance of 'List'.",
        null,
      ),
      isNull,
    );
  });

  test('AIBBAS-GRD-9: dart:io works in a step script; a rule script may '
      'read files through it and not write them [2026-12-22]', () async {
    final out = f.abs('wa/io.txt');
    await ScriptEngine.instance.call(
      "import 'dart:io';\n${_facade}Future<void> step(StepContext c) async { File('$out').writeAsStringSync(Platform.resolvedExecutable); }",
      'tool/steps/io.dart',
      'step',
      step(),
    );
    expect(File(out).readAsStringSync(), Platform.resolvedExecutable);
    declare({
      'readsio':
          "import 'dart:io';\n${_facade}void check(CheckContext c) { c.finding('r', File('$out').readAsStringSync().isEmpty ? 'empty' : 'read'); }",
      'writesio':
          "import 'dart:io';\n${_facade}void check(CheckContext c) { File('$out').writeAsStringSync('x'); }",
    });
    final run = await check();
    ResultItem item(String id) =>
        run.record.items.singleWhere((i) => i.id == 'one.$id');
    expect(item('readsio').findings.single.message, 'read');
    expect(item('writesio').status, ResultStatus.error);
    expect(File(out).readAsStringSync(), Platform.resolvedExecutable);
  });
}
