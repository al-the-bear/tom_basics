/// The shared validations every project gets, on the fixture tree
/// (../model/fixture.dart): `dart.analyze`, `dart.format` (only the files a
/// change touches), `markdown.lint` (once per run, the changed Markdown) and
/// `generated.fresh`; the runner handing a rule the changed files of its
/// scope.
///
/// Test IDs: AIBBAS-SHR-1..8.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

void main() {
  late ModelFixture f;
  late Directory cache;

  void git(String dir, List<String> args) {
    final r = Process.runSync('git', [
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@t',
      ...args,
    ], workingDirectory: f.abs(dir));
    expect(r.exitCode, 0, reason: '${r.stderr}');
  }

  /// Commits the fixture's state in pkg/one and wa: the base a change is
  /// measured against.
  void commitBase() {
    f.write('wa/.gitignore', '/pkg/one/\n/scratch/\n/_ai\n');
    git('wa/pkg/one', ['add', '-A']);
    git('wa/pkg/one', ['commit', '-qm', 'base']);
    git('wa', ['add', '-A']);
    git('wa', ['commit', '-qm', 'base']);
  }

  /// A shell script answering [output] and exiting with [exitCode]: a
  /// stand-in for a generator or markdownlint.
  String fakeTool(String name, String output, {int exitCode = 0}) {
    final path = p.join(cache.path, name);
    File(path).writeAsStringSync(
      '#!/bin/sh\ncat <<\'OUT\'\n$output\nOUT\nexit $exitCode\n',
    );
    Process.runSync('chmod', ['+x', path]);
    return path;
  }

  setUp(() {
    f = ModelFixture.create();
    cache = Directory.systemTemp.createTempSync('aibb_shr_');
  });
  tearDown(() {
    f.delete();
    cache.deleteSync(recursive: true);
  });

  Future<CheckRun> check(List<CheckRule> rules, {bool useCache = true}) async {
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    return CheckRunner(
      model,
      rules: rules,
      options: CheckOptions(
        useCache: useCache,
        toolVersion: 'test',
        cacheFolder: p.join(cache.path, 'verdicts'),
        hashCacheFile: p.join(cache.path, 'hashes.json'),
      ),
    ).run();
  }

  ResultItem item(CheckRun run, String rule, String scope) =>
      run.record.items.singleWhere(
        (i) =>
            i.id == rule &&
            i.scope.path ==
                (scope == 'wa' ? '.' : scope.substring('wa/'.length)),
      );

  test('AIBBAS-SHR-1: the builtin rules declare their run classes and '
      'targets [2026-12-23]', () {
    final byId = {for (final r in builtinRules) r.id: r};
    expect(byId.keys, [
      'config.schemas-fresh',
      'dart.analyze',
      'dart.format',
      'dart.format-package',
      'dartdoc.references',
      'dartdoc.vanished-names',
      'generated.fresh',
      'links.dead',
      'links.absolute',
      'links.guideline',
      'links.reference',
      'links.anchor',
      'markdown.lint',
      'locks.tracked',
      'locks.current',
      'locks.sdk',
      'locks.path',
      'docs.config-reference',
      'docs.api-names',
      'docs.api-summary',
      'docs.api-signatures',
      'docs.overview-types',
      'docs.class-inventory',
      'docs.test-inventory',
      'docs.kinds',
      'docs.module-dependencies',
      'docs.dependencies',
      'docs.dart-blocks',
      'docs.dart-samples',
      'docs.error-keys',
      'docs.attributions',
      'docs.section-refs',
      'docs.source-paths',
      'docs.line-citations',
      'docs.toc',
      'files.svg-wellformed',
      'docs.readme-status',
      'pubspec.boilerplate',
      'dartdoc.build',
      'generated.analyze',
      'dart.compiles',
      'dart.shipped-imports',
      'dart.shipped-paths',
      'dartdoc.coverage',
      'release.closure',
      'release.drift',
      'release.archive-ignores',
      'release.bundled-copies',
      'code.duplicated-doc-lines',
      'docs.cli-options',
      'docs.todo-citations',
      'docs.register-ids',
      'dart.downstream',
      'docs.figures',
      'docs.index',
      'docs.prerequisites',
      'docs.as-is',
      'docs.no-ai-citations',
      'project.id',
      'project.id-unique',
      'forks.pins',
      'forks.names',
      'buildfile.schema',
      'buildfile.master-schema',
      'tests.clone-root',
      'retired.build-references',
      'versions.stamp',
      'quests.records',
      'quests.short-descriptions',
      'todos.model-schema',
      'todos.blocks',
      'docs.runner-output',
      'docs.docspecs',
      'files.json-schema',
      'docs.table-paths',
      'files.machine-paths',
      'files.tracked-generated',
      'code.forbidden-patterns',
      'code.analyzer-excludes',
      'code.generator-skew',
      'ai.shape',
      'ai.references',
      'ai.claims',
      'ai.quotations',
      'ai.scope',
      'ai.artefacts',
      'ai.dispatch',
      'ai.ownership',
      'ai.blocking',
      'ai.layout',
      'ai.quest-records',
      'ai.releases',
      'ai.releases-advisory',
      'ai.commit-scope',
      'ai.commit-guard',
      'ai.commit-guard-advisory',
    ]);
    for (final r in builtinRules.where((r) => r.id.startsWith('ai.'))) {
      expect(r.runClass, RuleRunClass.repository, reason: r.id);
      expect(r.target.repositoryKinds, {'ai'}, reason: r.id);
    }
    expect(
      [
        for (final r in builtinRules)
          if (r.staged == StagedUse.only) r.id,
      ],
      ['ai.commit-scope', 'ai.commit-guard', 'ai.commit-guard-advisory'],
    );
    expect(builtinRules.where((r) => r.staged == StagedUse.judge), isEmpty);
    expect(byId['dart.analyze']!.runClass, RuleRunClass.project);
    expect(byId['dart.format']!.runClass, RuleRunClass.project);
    expect(byId['dart.format']!.inputs.changedOnly, isTrue);
    expect(byId['dart.format-package']!.runClass, RuleRunClass.project);
    expect(byId['dart.format-package']!.inputs.changedOnly, isFalse);
    expect(byId['dart.format-package']!.defaultOn, isTrue);
    expect(byId['generated.fresh']!.runClass, RuleRunClass.project);
    expect(byId['generated.fresh']!.target.natures, {'d4rt', 'reflection'});
    for (final id in ['locks.tracked', 'locks.current']) {
      expect(byId[id]!.runClass, RuleRunClass.project);
      expect(byId[id]!.target.natures, dartNatures);
      expect(byId[id]!.inputs.deterministic, isFalse);
    }
    expect(byId['markdown.lint']!.runClass, RuleRunClass.workspace);
    expect(byId['markdown.lint']!.inputs.changedOnly, isTrue);
    expect(byId['markdown.lint']!.inputs.scopeFiles, [
      '.markdownlint-cli2.yaml',
    ]);
    expect(dartNatures, containsAll(['dart', 'flutter', 'dart_package']));
  });

  test('AIBBAS-SHR-2: the tools\' lines are read: dart analyze\'s machine '
      'format, markdownlint-cli2\'s findings [2026-12-23]', () {
    final a = parseMachineLine(
      'ERROR|COMPILE_TIME_ERROR|INVALID_ASSIGNMENT|/x/lib/a.dart|3|9|3|A '
      'value of type \'String\' can\'t be assigned | here.',
    )!;
    expect(
      [a.severity, a.code, a.file, a.line, a.column],
      ['ERROR', 'INVALID_ASSIGNMENT', '/x/lib/a.dart', 3, 9],
    );
    expect(a.message, contains('assigned | here.'));
    expect(parseMachineLine('Analyzing x...'), isNull);
    final m = parseMarkdownlintLine(
      'docs/x.md:3 error MD022/blanks-around-headings Headings should be '
      'surrounded by blank lines [Context: "# T"]',
    )!;
    expect(
      [m.file, m.line, m.column, m.rule, m.aliases],
      ['docs/x.md', 3, null, 'MD022', 'blanks-around-headings'],
    );
    expect(
      parseMarkdownlintLine(
        'a.md:2:5 error MD009/no-trailing-spaces x',
      )!.column,
      5,
    );
    expect(parseMarkdownlintLine('Summary: 3 issues in 1 file'), isNull);
  });

  test('AIBBAS-SHR-3: dart.format checks only the changed Dart files, '
      'generated ones left out; a formatted or committed file passes '
      '[2026-12-23]', () async {
    f.write('wa/pkg/one/lib/old.dart', 'void old( ){}\n');
    commitBase();
    f.write('wa/pkg/one/lib/bad.dart', 'void bad( ){print(1);}\n');
    f.write('wa/pkg/one/lib/fine.dart', 'void fine() {}\n');
    f.write('wa/pkg/one/lib/x.g.dart', 'void gen( ){}\n');
    const rules = [DartFormatRule()];
    final run = await check(rules);
    final one = item(run, 'dart.format', 'wa/pkg/one');
    expect(one.status, ResultStatus.fail);
    expect(one.findings.map((x) => (x.code, x.location!.file)), [
      ('dart.format.unformatted', 'wa/pkg/one/lib/bad.dart'),
    ]);
    expect(one.findings.single.repeat, 'dart format wa/pkg/one/lib/bad.dart');
    expect(item(run, 'dart.format', 'wa/pkg/two').status, ResultStatus.pass);
    // Formatted: the key covers the changed file's content, so it runs again.
    f.write('wa/pkg/one/lib/bad.dart', 'void bad() {\n  print(1);\n}\n');
    final fixed = await check(rules);
    expect(item(fixed, 'dart.format', 'wa/pkg/one').status, ResultStatus.pass);
    expect(item(fixed, 'dart.format', 'wa/pkg/one').fromCache, isFalse);
    // Nothing changed against HEAD: nothing to check.
    git('wa/pkg/one', ['add', '-A']);
    git('wa/pkg/one', ['commit', '-qm', 'more']);
    final clean = await check(rules);
    expect(item(clean, 'dart.format', 'wa/pkg/one').status, ResultStatus.pass);
  });

  test('AIBBAS-SHR-4: dart.analyze reports errors and warnings at their '
      'file and line (infos with the parameter), and a package without '
      'resolved dependencies [2026-12-23]', () async {
    f.write(
      'wa/pkg/one/pubspec.yaml',
      'name: one_pkg\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
    );
    f.write(
      'wa/pkg/one/lib/one.dart',
      "import 'dart:io';\n\nint broken = 'text';\n",
    );
    final pub = Process.runSync('dart', [
      'pub',
      'get',
      '--offline',
    ], workingDirectory: f.abs('wa/pkg/one'));
    expect(pub.exitCode, 0, reason: '${pub.stderr}');
    const rules = [DartAnalyzeRule()];
    final run = await check(rules);
    final one = item(run, 'dart.analyze', 'wa/pkg/one');
    expect(one.status, ResultStatus.fail);
    final codes = {for (final x in one.findings) x.code: x};
    expect(
      codes['dart.analyze.error']!.location!.file,
      'wa/pkg/one/lib/one.dart',
    );
    expect(codes['dart.analyze.error']!.location!.line, 3);
    expect(codes['dart.analyze.error']!.evidence, 'invalid_assignment');
    expect(codes['dart.analyze.warning']!.evidence, 'unused_import');
    final two = item(run, 'dart.analyze', 'wa/pkg/two');
    expect(two.findings.single.code, 'dart.analyze.not-resolved');
    expect(two.findings.single.repeat, 'cd wa/pkg/two && dart pub get');
    // The cache keeps the verdict until a Dart file changes.
    final again = await check(rules);
    expect(item(again, 'dart.analyze', 'wa/pkg/one').fromCache, isTrue);
    f.write('wa/pkg/one/lib/one.dart', 'int fine = 1;\n');
    final fixed = await check(rules);
    expect(item(fixed, 'dart.analyze', 'wa/pkg/one').status, ResultStatus.pass);
  });

  test(
    'AIBBAS-SHR-5: markdown.lint runs once per run with every changed '
    'Markdown file of the selection and reads its findings [2026-12-23]',
    () async {
      f.write('wa/.markdownlint-cli2.yaml', 'config:\n  MD013: false\n');
      commitBase();
      f.write('wa/pkg/one/doc/new.md', '# T\n# T\n');
      f.write('wa/docs/guide.md', '# Guide changed\n');
      final log = p.join(cache.path, 'args.log');
      final tool = p.join(cache.path, 'mdl');
      File(tool).writeAsStringSync('''
#!/bin/sh
echo "\$PWD \$*" >> $log
case "\$*" in *new.md*) echo "pkg/one/doc/new.md:2 error MD025/single-title/single-h1 Multiple top-level headings [Context: \\"T\\"]" >&2; exit 1;; esac
exit 0
''');
      Process.runSync('chmod', ['+x', tool]);
      f.write('wa/buildkit_master.yaml', '''
checks:
  settings:
    markdown.lint: {executable: $tool}
''');
      const rules = [MarkdownLintRule()];
      final run = await check(rules);
      final ws = run.record.items.single;
      expect(ws.scope.kind, ResultScopeKind.workspace);
      expect(ws.status, ResultStatus.fail);
      expect(ws.findings.single.code, 'markdown.lint.md025');
      expect(ws.findings.single.location!.file, 'wa/pkg/one/doc/new.md');
      expect(ws.findings.single.location!.line, 2);
      final calls = File(log).readAsLinesSync();
      expect(calls, hasLength(1), reason: 'one call per run');
      expect(calls.single, startsWith(f.abs('wa')));
      expect(calls.single, contains(':docs/guide.md'));
      expect(calls.single, contains(':pkg/one/doc/new.md'));
      // Unchanged files and config: served from the cache, not called again.
      final again = await check(rules);
      expect(again.record.items.single.fromCache, isTrue);
      expect(File(log).readAsLinesSync(), hasLength(1));
      // No changed Markdown: nothing to lint, no call.
      git('wa', ['add', '-A']);
      git('wa', ['commit', '-qm', 'docs']);
      git('wa/pkg/one', ['add', '-A']);
      git('wa/pkg/one', ['commit', '-qm', 'docs']);
      final clean = await check(rules);
      expect(clean.record.items.single.status, ResultStatus.pass);
      expect(File(log).readAsLinesSync(), hasLength(1));
    },
  );

  test(
    'AIBBAS-SHR-6: markdownlint-cli2 is pinned: installed beside the '
    'binaries, else run through npx at the pinned version [2026-12-23]',
    () async {
      expect(
        markdownlintInstallDir('/b/tom_binaries/tom', '0.25.0'),
        p.join('/b/tom_binaries', 'npm', 'markdownlint-cli2-0.25.0'),
      );
      final npx = await markdownlintCommand('0.25.0', environment: const {});
      expect(npx.executable, 'npx');
      expect(npx.arguments, ['--yes', 'markdownlint-cli2@0.25.0']);
      final binaries = p.join(cache.path, 'tom_binaries', 'tom');
      final dir = markdownlintInstallDir(binaries, '0.25.0');
      // An installation already in place is used as it is.
      final bin = File(p.join(dir, 'node_modules', '.bin', 'markdownlint-cli2'))
        ..createSync(recursive: true);
      final pinned = await markdownlintCommand(
        '0.25.0',
        environment: {'TOM_BINARY_PATH': binaries},
      );
      expect(pinned.executable, bin.path);
      expect(pinned.error, isNull);
    },
  );

  test('AIBBAS-SHR-7: generated.fresh names the D4rt bridges d4rtgen would '
      'change or create, and the reflection files that are stale or missing '
      '[2026-12-23]', () async {
    f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
d4rtgen:
  modules: []
tom_reflection_generator:
  entry_points: []
''');
    f.write('wa/pkg/one/.dart_tool/package_config.json', '{}');
    final d4rtgen = fakeTool('d4rtgen', '''
[DRY RUN] wa/pkg/one: a run would write 3 file(s); nothing was written.
  unchanged     lib/src/bridges/a.b.dart
  would change  lib/src/bridges/b.b.dart
  would create  lib/src/bridges/c.b.dart''');
    final reflection = fakeTool('reflectiongenerator', '''
  STALE (differs): ${f.abs('wa/pkg/one/lib/app.reflection.dart')}
Reflection check FAILED after 0.1s
  STALE: ${f.abs('wa/pkg/one/lib/app.reflection.dart')}
  STALE (missing): lib/other.reflection.dart''', exitCode: 1);
    f.write('wa/buildkit_master.yaml', '''
checks:
  settings:
    generated.fresh: {d4rtgen: $d4rtgen, reflectiongenerator: $reflection}
''');
    final run = await check(const [GeneratedFreshRule()]);
    final one = item(run, 'generated.fresh', 'wa/pkg/one');
    expect(one.status, ResultStatus.fail);
    expect(
      one.findings.map((x) => (x.code, x.location!.file)),
      unorderedEquals([
        ('generated.fresh.stale', 'wa/pkg/one/lib/src/bridges/b.b.dart'),
        ('generated.fresh.missing', 'wa/pkg/one/lib/src/bridges/c.b.dart'),
        ('generated.fresh.stale', 'wa/pkg/one/lib/app.reflection.dart'),
        ('generated.fresh.missing', 'wa/pkg/one/lib/other.reflection.dart'),
      ]),
    );
    expect(
      one.findings.first.repeat,
      anyOf('buildkit :d4rtgen -p ONE', 'buildkit :reflectiongenerator -p ONE'),
    );
    // pkg/two configures no generator: no item.
    expect(run.record.items.where((i) => i.scope.path == 'pkg/two'), isEmpty);
  });

  test(
    'AIBBAS-SHR-8: generated.fresh: fresh outputs pass; a failing '
    'generator and an unresolved package are findings [2026-12-23]',
    () async {
      f.write(
        'wa/pkg/one/buildkit.yaml',
        'project_id: ONE\nd4rtgen:\n  modules: []\n',
      );
      final fresh = fakeTool('d4rtgen', '''
[DRY RUN] wa/pkg/one: a run would write 1 file(s); nothing was written.
  unchanged     lib/src/bridges/a.b.dart''');
      f.write('wa/buildkit_master.yaml', '''
checks:
  settings:
    generated.fresh: {d4rtgen: $fresh}
''');
      final unresolved = await check(const [GeneratedFreshRule()]);
      expect(
        item(unresolved, 'generated.fresh', 'wa/pkg/one').findings.single.code,
        'generated.fresh.not-resolved',
      );
      f.write('wa/pkg/one/.dart_tool/package_config.json', '{}');
      final ok = await check(const [GeneratedFreshRule()], useCache: false);
      expect(
        item(ok, 'generated.fresh', 'wa/pkg/one').status,
        ResultStatus.pass,
      );
      final broken = fakeTool(
        'd4rtgen_broken',
        'error: no config',
        exitCode: 2,
      );
      f.write('wa/buildkit_master.yaml', '''
checks:
  settings:
    generated.fresh: {d4rtgen: $broken}
''');
      final failed = await check(const [GeneratedFreshRule()]);
      final finding = item(
        failed,
        'generated.fresh',
        'wa/pkg/one',
      ).findings.single;
      expect(finding.code, 'generated.fresh.failed');
      expect(finding.message, contains('error: no config'));
    },
  );
}
