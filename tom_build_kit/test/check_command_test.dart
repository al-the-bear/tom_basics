/// `:check` through buildkit's runner: the first rule (config.schemas-fresh,
/// selected with `--rule config`; BK-CHK-7 runs the shared validations)
/// over a workspace, the cache, the selection, the report, `--json`,
/// `--timings`, `--fix`, the run's own record in `testlog/results/`, and a
/// rule of `checks: tools:` (a project's program run as a check), and
/// `--repo` / `--path` given relative to the folder buildkit runs in.
///
/// Test IDs: BK-CHK-1..17.
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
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

/// [_DescriptionRule] with a repair: it writes the missing description,
/// except into a package named `keep`, which it leaves for a human.
class _FixingDescriptionRule extends _DescriptionRule {
  const _FixingDescriptionRule();
  @override
  bool get fixes => true;
  @override
  Future<RuleFixResult> fix(RuleContext context) async {
    final written = <String>[];
    final notes = <String>[];
    for (final f in context.snapshot.glob('pubspec.yaml')) {
      final text = context.snapshot.text(f)!;
      if (text.contains('description:')) continue;
      if (text.contains('name: keep')) {
        notes.add('$f: the description is the owner\'s to write');
        continue;
      }
      File(p.join(context.snapshot.tomRoot, f))
          .writeAsStringSync('${text}description: Repaired.\n');
      written.add(f);
    }
    return RuleFixResult(written: written, notes: notes);
  }
}

/// A project rule that judges a commit only: it runs with `--staged`.
class _StagedRule extends CheckRule {
  const _StagedRule();
  @override
  String get id => 'test.staged';
  @override
  int get version => 1;
  @override
  String get title => 'a commit rule';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.project;
  @override
  StagedUse get staged => StagedUse.only;
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);
  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    RuleFinding('test.staged.seen', 'staged ${context.snapshot.staged}'),
  ];
}

/// A repository rule: one item per repository, no findings.
class _RepositoryRule extends CheckRule {
  const _RepositoryRule();
  @override
  String get id => 'test.repository';
  @override
  int get version => 1;
  @override
  String get title => 'a repository rule';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.repository;
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);
  @override
  Future<List<RuleFinding>> check(RuleContext context) async => const [];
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
    final (code, text) = await buildkit([
      ':check',
      '--rule',
      'config',
      '--jobs',
      '1',
    ]);
    expect(code, 1);
    expect(text, contains('=== config.schemas-fresh ==='));
    expect(text, contains('(repeat: buildkit :config-schemas)'));
    await buildkit([':config-schemas']);
    final (ok, after) = await buildkit([
      ':check',
      '--rule',
      'config',
      '--jobs',
      '1',
    ]);
    expect(ok, 0, reason: after);
    expect(
      after.trim().split('\n').last,
      startsWith('Total: 1 item(s), 1 pass'),
    );
  });

  test('BK-CHK-2: the run\'s record is the check\'s: rule items with their '
      'findings, the startup and batch parts', () async {
    await buildkit([':check', '--rule', 'config', '--jobs', '1']);
    final last = const ResultStore().last(ws)!;
    expect(last.command, ':check');
    expect(last.arguments, [':check', '--rule', 'config', '--jobs', '1']);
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
      await buildkit([':check', '--rule', 'config', '--jobs', '1']);
      final (_, cached) = await buildkit([
        ':check',
        '--rule',
        'config',
        '--jobs',
        '1',
        '--json',
      ]);
      final doc = jsonDecode(cached) as Map<String, Object?>;
      final items = doc['items']! as List;
      expect((items.single as Map)['fromCache'], isTrue);
      expect(((doc['run']! as Map)['cache']! as Map)['hits'], 1);
      final (_, fresh) = await buildkit([
        ':check',
        '--rule',
        'config',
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
    final (_, text) = await buildkit([
      ':check',
      '--rule',
      'config',
      '--json',
      '--jobs',
      '1',
    ]);
    final record = RunRecord.fromJson(jsonDecode(text) as Map<String, Object?>);
    expect(record.command, ':check');
    expect(
      record.items.single.findings.first.code,
      'config.schemas-fresh.missing',
    );
  });

  test('BK-CHK-7: the shared validations run in :check: analysis, the '
      'format of the changed Dart files, the changed Markdown\'s lint and '
      'the generated files\' freshness [2026-12-23]', () async {
    void write(String rel, String text) => File(p.join(ws, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    void run(String exe, List<String> args) {
      final r = Process.runSync(exe, args, workingDirectory: ws);
      expect(r.exitCode, 0, reason: '$exe $args: ${r.stderr}');
    }

    String tool(String name, String script) {
      final path = p.join(root.path, name);
      File(path).writeAsStringSync('#!/bin/sh\n$script\n');
      Process.runSync('chmod', ['+x', path]);
      return path;
    }

    write(
      'a/pubspec.yaml',
      'name: a\ndescription: A.\nenvironment:\n  sdk: ^3.0.0\n',
    );
    write('a/lib/a.dart', 'int a = 1;\n');
    write('a/buildkit.yaml', 'project_id: AA\nd4rtgen:\n  modules: []\n');
    write('docs/guide.md', '# Guide\n');
    run('dart', ['pub', 'get', '--offline', '--directory', 'a']);
    run('git', ['init', '-q']);
    write('.gitignore', '.dart_tool/\n');
    // The workspace folder is a repository of the root's repos.yaml.
    File(p.join(root.path, 'repos.yaml')).writeAsStringSync(
      'version: 2\nroot: {url: "git@example.org:o/root.git", '
      'branch: main}\nrepos:\n'
      '  - {path: ws, url: "git@example.org:o/ws.git", kind: code, '
      'branch: main}\n',
    );
    run('git', ['add', '-A']);
    run('git', [
      '-c',
      'user.name=t',
      '-c',
      'user.email=t@t',
      'commit',
      '-qm',
      'base',
    ]);
    // The change: an unformatted file with an error, a Markdown file.
    write('a/lib/b.dart', 'int b( ){return "x";}\n');
    write('docs/new.md', '# New\n# New\n');
    final mdl = tool(
      'mdl',
      'echo "docs/new.md:2 error MD025/single-title Multiple top-level '
          'headings" >&2\nexit 1',
    );
    final d4rtgen = tool(
      'd4rtgen',
      'echo "[DRY RUN] a: a run would write 1 file(s)"\n'
          'echo "  would change  lib/src/a.b.dart"',
    );
    write('buildkit_master.yaml', '''
checks:
  settings:
    markdown.lint: {executable: $mdl}
    generated.fresh: {d4rtgen: $d4rtgen}
''');
    final (code, text) = await buildkit([':check', '--jobs', '1', '--json']);
    expect(code, 1);
    final record = RunRecord.fromJson(jsonDecode(text) as Map<String, Object?>);
    List<String> codes(String rule, String scope) => [
      for (final f
          in record.items
              .singleWhere((i) => i.id == rule && i.scope.path == scope)
              .findings)
        '${f.code} ${f.location?.file}',
    ];
    expect(codes('dart.analyze', 'a'), ['dart.analyze.error ws/a/lib/b.dart']);
    expect(codes('dart.format', 'a'), [
      'dart.format.unformatted ws/a/lib/b.dart',
    ]);
    expect(codes('markdown.lint', '.'), ['markdown.lint.md025 ws/docs/new.md']);
    expect(codes('generated.fresh', 'a'), [
      'generated.fresh.stale ws/a/lib/src/a.b.dart',
    ]);
    // b has no resolved dependencies: its analysis says so.
    expect(codes('dart.analyze', 'b'), [
      'dart.analyze.not-resolved ws/b/pubspec.yaml',
    ]);
  });

  test('BK-CHK-8: the link and reference rules (dartdoc.vanished-names '
      'too) run in :check; a written-off link is an exception with its '
      'reason [2026-12-23]', () async {
    void write(String rel, String text) => File(p.join(ws, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    void run(String exe, List<String> args) {
      final r = Process.runSync(exe, args, workingDirectory: ws);
      expect(r.exitCode, 0, reason: '$exe $args: ${r.stderr}');
    }

    File(p.join(root.path, 'repos.yaml')).writeAsStringSync(
      'version: 2\nroot: {url: "git@example.org:o/root.git", '
      'branch: main}\nrepos:\n'
      '  - {path: ws, url: "git@example.org:o/ws.git", kind: code, '
      'branch: main}\n',
    );
    write(
      'docs/guide.md',
      '# Guide\n\n## Usage\n\n[ok](#usage) [gone](missing.md) '
          '[bad](#nothing)\n',
    );
    write('old/plan.md', '[draft](draft.md)\n');
    write(
      'a/lib/a.dart',
      '/// Uses [_helper] and [_gone], once [Gone].\nvoid _helper() {}\n',
    );
    write('buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: links.dead
      path: old/**
      count: 1
      reason: "plans whose companion documents were never written"
''');
    run('git', ['init', '-q']);
    run('git', ['add', '-A']);
    final (code, text) = await buildkit([
      ':check',
      '--rule',
      'links',
      '--rule',
      'dartdoc',
      '--jobs',
      '1',
      '--json',
    ]);
    expect(code, 1);
    final record = RunRecord.fromJson(jsonDecode(text) as Map<String, Object?>);
    List<String> found(String rule) => [
      for (final i in record.items.where((i) => i.id == rule))
        for (final f in i.findings)
          '${f.location?.file}:${f.location?.line} ${f.evidence}'
              '${f.exception == null ? '' : ' (${f.exception!.reason})'}',
    ];
    expect(found('links.dead'), [
      'ws/docs/guide.md:5 missing.md',
      'ws/old/plan.md:1 draft.md (plans whose companion documents were never '
          'written)',
    ]);
    expect(found('links.anchor'), ['ws/docs/guide.md:5 #nothing']);
    expect(found('dartdoc.references'), ['ws/a/lib/a.dart:1 _gone']);
    expect(found('dartdoc.vanished-names'), ['ws/a/lib/a.dart:1 Gone']);
    expect(
      record.items.firstWhere((i) => i.id == 'links.dead').scope.kind,
      ResultScopeKind.repository,
    );
  });

  test('BK-CHK-9: --rule takes comma-separated values as well as repeated '
      'ones [2026-12-23]', () async {
    await buildkit([':config-schemas']);
    final (_, text) = await buildkit([
      ':check',
      '--rule',
      'config,project.id-unique',
      '--jobs',
      '1',
    ]);
    expect(text, contains('config.schemas-fresh'));
    expect(text, contains('project.id-unique'));
    expect(text, isNot(contains('dart.analyze')));
  });

  test('BK-CHK-10: --scope keeps the items at or below a path; --staged runs '
      'only the rules that judge a commit [2026-12-25]', () async {
    const rules = [_DescriptionRule(), _StagedRule()];
    final (_, scoped) = await buildkit([
      ':check',
      '--scope',
      'ws/b',
      '--json',
      '--jobs',
      '1',
    ], rules: rules);
    final record = RunRecord.fromJson(
      jsonDecode(scoped) as Map<String, Object?>,
    );
    expect(record.items.map((i) => i.id).toSet(), {'test.description'});
    expect(record.items.map((i) => i.scope.path).toSet(), {'b'});
    expect(record.selection, '--scope ws/b');
    final (code, staged) = await buildkit([
      ':check',
      '--staged',
      '--jobs',
      '1',
    ], rules: rules);
    expect(code, 1);
    expect(staged, contains('test.staged'));
    expect(staged, contains('staged true'));
    expect(staged, isNot(contains('test.description')));
  });

  test('BK-CHK-11: --fix applies the repairs, prints each file written and '
      'each note left for a human, and reports what is left; not with '
      '--staged [2026-12-27]', () async {
    File(p.join(ws, 'k', 'pubspec.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: keep\n');
    const rules = [_FixingDescriptionRule()];
    final (plainCode, plain) = await buildkit([
      ':check',
      '--jobs',
      '1',
    ], rules: rules);
    expect(plainCode, 1);
    expect(plain, isNot(contains('fix:')));
    expect(
      File(p.join(ws, 'b', 'pubspec.yaml')).readAsStringSync(),
      'name: b\n',
    );

    final (code, text) = await buildkit([
      ':check',
      '--fix',
      '--jobs',
      '1',
    ], rules: rules);
    expect(
      File(p.join(ws, 'b', 'pubspec.yaml')).readAsStringSync(),
      'name: b\ndescription: Repaired.\n',
    );
    expect(text, contains('  repaired: ws/b/pubspec.yaml'));
    expect(
      text,
      contains(
        '  left for a human: ws/k/pubspec.yaml: the description is the '
        'owner\'s to write',
      ),
    );
    expect(
      text,
      contains('fix: 1 file(s) repaired   1 note(s) left for a human'),
    );
    // The report after the repairs: only the package left for a human fails.
    expect(code, 1);
    expect(text, contains('test.description.missing'));
    expect(text, isNot(contains('[b]')));

    final (stagedCode, _) = await buildkit([
      ':check',
      '--fix',
      '--staged',
    ], rules: rules);
    expect(stagedCode, 2);
  });

  test('BK-CHK-12: a checks: tools: rule runs the project\'s program; a '
      'failing exit is a finding with its lines, exit 0 passes '
      '[2026-12-27]', () async {
    void write(String rel, String text) => File(p.join(ws, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write('a/pubspec.yaml', 'name: a\nenvironment:\n  sdk: ^3.5.0\n');
    write('a/tool/flag.dart', '''
import 'dart:io';

void main(List<String> args) {
  if (File('ok.txt').existsSync()) return;
  print('missing ok.txt (\${args.join(' ')})');
  exit(3);
}
''');
    write('a/buildkit.yaml', '''
project_id: A
tools:
  flag: {entry: tool/flag.dart}
checks:
  tools:
    a.flag: {tool: flag, args: [--check], title: The flag file is there}
''');
    final (failed, text) = await buildkit([
      ':check',
      '--rule',
      'a.flag',
      '--jobs',
      '1',
      '--no-cache',
    ], rules: const []);
    expect(failed, 1, reason: text);
    expect(text, contains('a.flag.failed'));
    expect(text, contains('missing ok.txt (--check)'));

    write('a/ok.txt', 'yes\n');
    final (passed, again) = await buildkit([
      ':check',
      '--rule',
      'a.flag',
      '--jobs',
      '1',
      '--no-cache',
    ], rules: const []);
    expect(passed, 0, reason: again);
  });

  group('a selection that selects nothing is no pass', () {
    const rules = [_DescriptionRule(), _StagedRule()];

    test('BK-CHK-15: a --rule name that is no rule and no group of the run is '
        'refused before anything runs, exit 2, with the nearest known rules; '
        'a name whose rules run only with (or only without) --staged says so '
        '[2026-12-29]', () async {
      final (unknown, t1) = await buildkit([
        ':check',
        '--rule',
        'no.such.rule',
        '--jobs',
        '1',
      ], rules: rules);
      expect(unknown, 2, reason: t1);
      expect(
        t1,
        contains(
          '--rule no.such.rule: no rule of this run has that name or '
          'group',
        ),
      );
      expect(t1, isNot(contains('every item passed')));
      final (typo, t2) = await buildkit([
        ':check',
        '--rule',
        'test.descriptoin,test.description',
        '--jobs',
        '1',
      ], rules: rules);
      expect(typo, 2, reason: t2);
      expect(t2, contains('--rule test.descriptoin: no rule'));
      expect(t2, contains('nearest: test.description'));
      expect(t2, isNot(contains('--rule test.description:')));
      // A group (`test` selects `test.*`) is known.
      final (group, t3) = await buildkit([
        ':check',
        '--rule',
        'test',
        '--jobs',
        '1',
      ], rules: rules);
      expect(t3, isNot(contains('no rule of this run')), reason: t3);
      expect(group, 1, reason: t3);
      final (commitOnly, t4) = await buildkit([
        ':check',
        '--rule',
        'test.staged',
        '--jobs',
        '1',
      ], rules: rules);
      expect(commitOnly, 2, reason: t4);
      expect(t4, contains('judge a commit only; run it with --staged'));
      final (noCommit, t5) = await buildkit([
        ':check',
        '--staged',
        '--rule',
        'test.description',
        '--jobs',
        '1',
      ], rules: rules);
      expect(noCommit, 2, reason: t5);
      expect(t5, contains('judge no commit; run it without --staged'));
    });

    test('BK-CHK-16: a --rule whose items are all switched off says so with '
        'the reasons and, when nothing ran, exits 2; switched off for some '
        'scopes only, the others run as before [2026-12-29]', () async {
      File(p.join(ws, 'buildkit_master.yaml')).writeAsStringSync(
        'checks:\n  off:\n    test.description: the backlog of todo x1\n',
      );
      final (off, t1) = await buildkit([
        ':check',
        '--rule',
        'test.description',
        '--jobs',
        '1',
        '--no-cache',
      ], rules: rules);
      expect(off, 2, reason: t1);
      expect(
        t1,
        contains(
          'Note: :check: --rule test.description is switched off for '
          'every item selected (2): test.description: the backlog of todo '
          'x1',
        ),
      );
      expect(
        t1,
        contains(
          'is switched off (the note above names why); '
          'nothing was checked',
        ),
      );
      File(p.join(ws, 'buildkit_master.yaml')).writeAsStringSync(
        'scopes:\n  - scope: b\n    checks:\n      off:\n'
        '        test.description: b only\n',
      );
      final (some, t2) = await buildkit([
        ':check',
        '--rule',
        'test.description',
        '--jobs',
        '1',
        '--no-cache',
      ], rules: rules);
      expect(some, 0, reason: t2);
      expect(t2, isNot(contains('switched off')));
    });

    test('BK-CHK-17: a relative --scope is read in the folder buildkit runs '
        'in when it names a path there; a --scope that matches no item is '
        'refused, exit 2 [2026-12-29]', () async {
      Directory.current = p.join(ws, 'b');
      final (here, t1) = await buildkit([
        ':check',
        '--scope',
        '.',
        '--json',
        '--jobs',
        '1',
        '--no-cache',
      ], rules: rules);
      expect(here, 1, reason: t1);
      expect(
        RunRecord.fromJson(jsonDecode(t1) as Map<String, Object?>).items
            .map((i) => i.scope.path)
            .toSet(),
        {'b'},
      );
      Directory.current = ws;
      final (none, t2) = await buildkit([
        ':check',
        '--scope',
        'no/such/scope',
        '--jobs',
        '1',
      ], rules: rules);
      expect(none, 2, reason: t2);
      expect(
        t2,
        contains(
          '--scope no/such/scope matched no item of the selected '
          'rules; nothing was checked',
        ),
      );
      // A staged run that judges nothing is a pass: the commit stages
      // nothing the staged rules judge (the `_ai` hook, build_tom genfresh1).
      final (stagedNone, t3) = await buildkit([
        ':check',
        '--staged',
        '--scope',
        'no/such/scope',
        '--jobs',
        '1',
      ], rules: rules);
      expect(stagedNone, 0, reason: t3);
      expect(t3, isNot(contains('matched no item')));
    });
  });

  group('--repo and --path relative to where buildkit runs', () {
    const rules = [_RepositoryRule(), _DescriptionRule()];
    setUp(() {
      // Run from the workspace folder `ws` below the Tom root; `ws/r` is a
      // repository of the root's repos.yaml.
      File(p.join(ws, 'r', 'c', 'pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('name: c\ndescription: C.\n');
      Process.runSync('git', ['init', '-q'], workingDirectory: p.join(ws, 'r'));
      File(p.join(root.path, 'repos.yaml')).writeAsStringSync(
        'version: 2\nroot: {url: "git@example.org:o/root.git", '
        'branch: main}\nrepos:\n'
        '  - {path: ws/r, url: "git@example.org:o/r.git", kind: code, '
        'branch: main}\n',
      );
    });

    Future<(int, String)> check(List<String> args) => buildkit([
      ':check',
      '--json',
      '--jobs',
      '1',
      '--no-cache',
      ...args,
    ], rules: rules);

    List<String> scopes(String json) => [
      for (final i in RunRecord.fromJson(
        jsonDecode(json) as Map<String, Object?>,
      ).items)
        '${i.id} ${i.scope.path}',
    ];

    test('BK-CHK-13: a repository rule\'s item and the repository\'s projects '
        'are selected by --repo and --path as typed in the workspace folder '
        '[2026-12-28]', () async {
      for (final selection in [
        ['--repo', 'r'],
        ['--path', 'r'],
        ['--repo', p.join(ws, 'r')],
      ]) {
        final (code, text) = await check(selection);
        expect(code, 0, reason: '$selection: $text');
        expect(scopes(text), [
          'test.repository r',
          'test.description r/c',
        ], reason: '$selection');
      }
    });

    test('BK-CHK-14: a --repo naming no repository, a --path that does not '
        'exist, and a selection that matches no item are refused, exit 2 '
        '[2026-12-28]', () async {
      final (noRepo, t1) = await check(['--repo', 'a']);
      expect(noRepo, 2, reason: t1);
      expect(t1, contains('no repository of the workspace'));
      final (noPath, t2) = await check(['--path', 'missing']);
      expect(noPath, 2, reason: t2);
      expect(t2, contains('no such file or folder'));
      // A folder with no project: the selected rule has no item there.
      Directory(p.join(ws, 'empty')).createSync();
      final (noItem, t3) = await buildkit(
        [
          ':check',
          '--rule',
          'test.description',
          '--path',
          'empty',
          '--jobs',
          '1',
        ],
        rules: const [_DescriptionRule()],
      );
      expect(noItem, 2, reason: t3);
      expect(t3, contains('matched no item'));
    });
  });
}
