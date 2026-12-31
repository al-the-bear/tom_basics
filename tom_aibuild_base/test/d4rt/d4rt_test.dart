/// The D4rt part (library d4rt.dart) on the fixture tree: the engine kept
/// warm per isolate and content hash, the import rule, eval callbacks, rule
/// scripts declared in the build files and run by the check runner (project
/// and repository scope, conditions, cache, interpreter workers), and the
/// pipeline step `d4rt <script>`.
///
/// Test IDs: AIBBAS-D4R-1..10.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_aibuild_base/d4rt.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

/// Every Markdown file of the scope holding `word` is a finding.
const _todoScript = '''
import 'package:tom_aibuild_base/scripting.dart';

void check(CheckContext c) {
  final word = c.parameters['word'] as String;
  for (final f in c.files('**.md')) {
    final n = c.lineOf(f, word);
    if (n != null) {
      c.finding('one.todo.found', 'a \$word is left in \$f', file: f, line: n,
          evidence: f);
    }
  }
}
''';

/// The repository's README has a title.
const _titleScript = '''
import 'package:tom_aibuild_base/scripting.dart';

void check(CheckContext c) {
  final lines = c.lines('README.md');
  if (lines.isEmpty || !lines.first.startsWith('# ')) {
    c.finding('repo.title.missing', 'README.md has no title',
        file: 'README.md');
  }
}
''';

void main() {
  late ModelFixture f;
  late Directory cache;

  setUp(() {
    f = ModelFixture.create();
    cache = Directory.systemTemp.createTempSync('aibb_d4r_cache_');
    f.write('wa/pkg/one/README.md', '# One\n\nTODO write\n');
    f.write('wa/pkg/one/doc/guide.md', 'fine\n');
    f.write('wa/pkg/two/README.md', 'Two without a title\nTODO\n');
    f.write('wa/pkg/one/tool/checks/todo.dart', _todoScript);
    f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
checks:
  scripts:
    one.todo:
      script: tool/checks/todo.dart
      title: No TODO in the documents
      inputs: ["**.md"]
      parameters: {word: TODO}
''');
  });
  tearDown(() {
    f.delete();
    cache.deleteSync(recursive: true);
  });

  Future<(WorkspaceModel, CheckRun)> check({
    int jobs = 1,
    int interpreterJobs = 1,
    bool useCache = true,
  }) async {
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    final run = await CheckRunner(
      model,
      rules: scriptRulesOf(model),
      options: CheckOptions(
        jobs: jobs,
        interpreterJobs: interpreterJobs,
        useCache: useCache,
        cacheFolder: '${cache.path}/verdicts',
        hashCacheFile: '${cache.path}/hashes.json',
        conditions: scriptConditions(model),
      ),
    ).run();
    return (model, run);
  }

  /// A record names a scope relative to its root, the workspace folder
  /// `wa`; [scope] is relative to the Tom root.
  ResultItem item(CheckRun run, String id, String scope) => run.record.items
      .singleWhere((i) => i.id == id && i.scope.path == _recorded(scope));

  test('AIBBAS-D4R-1: a script runs through the facade; parsed once per '
      'content hash, later calls are warm', () async {
    final scope = 'wa/pkg/one';
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    final files = listScopeFiles(model.root.path, f.abs(scope));
    final engine = ScriptEngine.instance;
    final parsed = engine.parsed;
    final warm = engine.warmCalls;
    Future<int> run(String source) async {
      final c = CheckContext(
        const RuleScope(RuleRunClass.project, 'wa/pkg/one', projectId: 'ONE'),
        ScopeSnapshot(tomRoot: model.root.path, scopePath: scope, files: files),
        const {'word': 'TODO'},
      );
      await engine.call(source, 'todo.dart', 'check', c);
      expect(c.takeFindings().map((x) => '${x.code} ${x.file}:${x.line}'), [
        'one.todo.found wa/pkg/one/README.md:3',
      ]);
      return c.findingCount;
    }

    await run(_todoScript);
    await run(_todoScript);
    await run(_todoScript);
    expect(engine.parsed - parsed, 1);
    expect(engine.warmCalls - warm, 2);
    expect(engine.warmUp, isNotNull);
    await run('$_todoScript\n// changed\n');
    expect(engine.parsed - parsed, 2);
  });

  test('AIBBAS-D4R-2: a script imports only the facade, DCli, path and '
      'dart: libraries; a script error names the script', () async {
    expect(
      () => checkScriptImports(
        "import 'package:yaml/yaml.dart';\nvoid check(c) {}",
        'x.dart',
      ),
      throwsA(
        isA<ScriptException>().having((e) => '$e', 'text', contains('yaml')),
      ),
    );
    checkScriptImports(
      "import 'dart:convert';\nimport 'package:tom_dcli/dcli.dart';\n"
          "import 'package:path/path.dart' as p;\n"
          "import 'package:tom_aibuild_base/scripting.dart';",
      'ok.dart',
    );
    await expectLater(
      ScriptEngine.instance.call(
        "import 'package:tom_aibuild_base/scripting.dart';\n"
            'void check(CheckContext c) { throw StateError("boom"); }',
        'tool/checks/boom.dart',
        'check',
        Object(),
      ),
      throwsA(
        isA<ScriptException>().having(
          (e) => e.source,
          'source',
          'tool/checks/boom.dart',
        ),
      ),
    );
  });

  test('AIBBAS-D4R-3: eval callbacks: project, env, tool(), exists(); one '
      'expression only; a non-bool answer is refused', () async {
    final engine = ScriptEngine.instance;
    final context = EvalContext(
      folder: f.abs('wa/pkg/one'),
      project: ScriptProject(
        id: 'ONE',
        name: 'one',
        path: 'wa/pkg/one',
        folder: f.abs('wa/pkg/one'),
        natures: const ['dart_package'],
      ),
      env: {'CI': 'true', 'PATH': Platform.environment['PATH'] ?? ''},
    );
    expect(
      await engine.condition(
        "project!.hasNature('dart_package') && exists('README.md') && "
        "env['CI'] == 'true' && tool('dart')",
        context,
      ),
      isTrue,
    );
    expect(await engine.condition("exists('nothing.txt')", context), isFalse);
    await expectLater(
      engine.condition('true; false', context),
      throwsA(isA<ScriptException>()),
    );
    await expectLater(
      engine.condition("'yes'", context),
      throwsA(isA<ScriptException>()),
    );
  });

  test('AIBBAS-D4R-4: a rule script declared in buildkit.yaml runs for its '
      'project only, with its parameters; the second run is cached; a '
      'changed script runs again', () async {
    final (_, first) = await check();
    final one = item(first, 'one.todo', 'wa/pkg/one');
    expect(one.status, ResultStatus.fail);
    expect(one.findings.single.location!.file, 'wa/pkg/one/README.md');
    expect(first.record.items.where((i) => i.id == 'one.todo'), hasLength(1));
    final (_, second) = await check();
    expect(item(second, 'one.todo', 'wa/pkg/one').fromCache, isTrue);
    f.write('wa/pkg/one/tool/checks/todo.dart', '$_todoScript\n// v2\n');
    final (_, third) = await check();
    expect(item(third, 'one.todo', 'wa/pkg/one').fromCache, isFalse);
  });

  test('AIBBAS-D4R-5: a script in a repository scope of buildkit_master.yaml '
      'is a repository rule of that repository', () async {
    f.write('wa/pkg/one/tool/checks/title.dart', _titleScript);
    f.write('wa/pkg/one/README.md', 'no title here\n');
    f.write('wa/buildkit_master.yaml', '''
scopes:
  - scope: pkg/one
    checks:
      scripts:
        repo.title:
          script: tool/checks/title.dart
          title: The README has a title
          inputs: [README.md]
''');
    final (model, run) = await check();
    expect(model.configProblems, isEmpty);
    final title = item(run, 'repo.title', 'wa/pkg/one');
    expect(title.scope.kind, ResultScopeKind.repository);
    expect(title.findings.single.code, 'repo.title.missing');
  });

  test('AIBBAS-D4R-6: conditions: a false `applies` or `checks: when:` '
      'skips the item with the condition as its reason', () async {
    f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
checks:
  scripts:
    one.todo:
      script: tool/checks/todo.dart
      title: No TODO in the documents
      inputs: ["**.md"]
      parameters: {word: TODO}
      applies: "exists('README.md')"
  when:
    one.todo: "project!.hasNature('no-such-nature')"
''');
    final (_, run) = await check();
    final skipped = item(run, 'one.todo', 'wa/pkg/one');
    expect(skipped.status, ResultStatus.skip);
    expect(skipped.reason, contains("hasNature('no-such-nature')"));
    expect(run.record.parts.map((x) => x.name), contains('conditions'));
  });

  test('AIBBAS-D4R-7: without an interpreter a condition is an error item, '
      'never a silent pass', () async {
    f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
checks:
  when:
    one.todo: "true"
  scripts:
    one.todo: {script: tool/checks/todo.dart, title: t, inputs: ["**.md"], parameters: {word: TODO}}
''');
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    final run = await CheckRunner(
      model,
      rules: scriptRulesOf(model),
      options: CheckOptions(
        cacheFolder: '${cache.path}/verdicts',
        hashCacheFile: '${cache.path}/hashes.json',
      ),
    ).run();
    expect(item(run, 'one.todo', 'wa/pkg/one').status, ResultStatus.error);
  });

  test('AIBBAS-D4R-8: D4rt batches go to the interpreter workers only: each '
      'warms once, the others run native batches', () async {
    // The same script for both projects: two D4rt batches.
    f.write('wa/pkg/two/tool/checks/todo.dart', _todoScript);
    f.write('wa/pkg/two/buildkit.yaml', '''
project_id: TWO
checks:
  scripts:
    two.todo: {script: tool/checks/todo.dart, title: t, inputs: ["**.md"], parameters: {word: TODO}}
''');
    final (_, run) = await check(jobs: 3, interpreterJobs: 1, useCache: false);
    expect(run.interpreterFirst, hasLength(1));
    expect(run.interpreterWarm, hasLength(1));
    expect(item(run, 'two.todo', 'wa/pkg/two').findings, hasLength(1));
    expect(
      run.record.parts.map((x) => x.name),
      containsAll(['d4rt first item, worker 0', 'd4rt warm items (1)']),
    );
  });

  test('AIBBAS-D4R-10: every script and eval callback of the process runs '
      'in one interpreter; succeeds() runs a command [2026-12-22]', () async {
    final engine = ScriptEngine.instance;
    final context = EvalContext(folder: f.abs('wa'));
    expect(await engine.condition("succeeds('true')", context), isTrue);
    expect(await engine.condition("succeeds('false')", context), isFalse);
    expect(
      await engine.condition("succeeds('no-such-command-tk')", context),
      isFalse,
    );
    expect(
      await engine.condition("succeeds('sh', ['-c', 'exit 0'])", context),
      isTrue,
    );
    expect(await engine.condition("exists('pkg')", context), isTrue);
    // Different expressions, one after the other and again: one
    // interpreter for the whole process.
    expect(await engine.condition("succeeds('true')", context), isTrue);
    expect(engine.interpreters, 1);
  });

  test('AIBBAS-D4R-9: the pipeline step `d4rt <script> <args>` runs the '
      'script\'s step(StepContext) in this process', () async {
    f.write('wa/tool/steps/note.dart', '''
import 'package:tom_aibuild_base/scripting.dart';

Future<void> step(StepContext c) async {
  final ids = [for (final p in c.workspace.projects) p.id]..sort();
  c.write('out/note.txt', '\${c.args.join(',')} \${ids.join(',')}');
  c.log('noted');
}
''');
    final handler = d4rtStepHandler(
      (dir) => WorkspaceModel.discover(dir, host: 'h1'),
    );
    final output = StringBuffer();
    final ok = await handler(
      PipelineStepRequest(
        body: 'tool/steps/note.dart a b',
        workspaceDir: f.abs('wa'),
        verbose: false,
        output: output,
      ),
    );
    expect(ok, isTrue, reason: '$output');
    expect(File(f.abs('wa/out/note.txt')).readAsStringSync(), 'a,b ONE,bad-id');
    expect('$output', contains('noted'));
    // A quoted word (a pipeline's %{args} arrive quoted) is one argument.
    final quoted = await handler(
      PipelineStepRequest(
        body: "tool/steps/note.dart a 'b c' \"d e\"",
        workspaceDir: f.abs('wa'),
        verbose: false,
        output: output,
      ),
    );
    expect(quoted, isTrue, reason: '$output');
    expect(
      File(f.abs('wa/out/note.txt')).readAsStringSync(),
      'a,b c,d e ONE,bad-id',
    );
    final missing = await handler(
      PipelineStepRequest(
        body: 'tool/steps/none.dart',
        workspaceDir: f.abs('wa'),
        verbose: false,
        output: output,
      ),
    );
    expect(missing, isFalse);
  });

  test('AIBBAS-D4R-11: a host extends the engine with its bridges and '
      'imports; the interpreter stays the one', () async {
    final engine = ScriptEngine.instance;
    const library = 'package:host_test/api.dart';
    final extension = ScriptEngineExtension(
      'host-test',
      (d4rt) => d4rt.registerGlobalVariable('hostValue', 40, library),
      const {library},
    );
    ScriptEngine.extend(extension);
    ScriptEngine.extend(extension); // added once
    expect(
      ScriptEngine.extensions.where((e) => e.name == 'host-test'),
      hasLength(1),
    );
    expect(ScriptEngine.scriptImports, contains(library));
    final interpreters = engine.interpreters;
    final result = await engine.call(
      "import '$library';\nint check(Object c) => hostValue + (c as int);",
      'host.dart',
      'check',
      2,
    );
    expect(result, 42);
    expect(engine.interpreters, interpreters <= 1 ? 1 : interpreters);
    // An import no extension declares is still refused.
    expect(
      () => checkScriptImports("import 'package:other/x.dart';", 'x.dart'),
      throwsA(isA<ScriptException>()),
    );
  });
}

/// [rooted] (relative to the Tom root) as a record of the workspace folder
/// `wa` names it.
String _recorded(String rooted) =>
    rooted == 'wa' ? '.' : rooted.substring('wa/'.length);
