/// The check runner on the fixture tree (../model/fixture.dart), with test
/// rules: items per rule and scope, batches per project, the verdict cache,
/// worker isolates, selection, exceptions, settings, `--changed`, and the
/// first rule (config.schemas-fresh).
///
/// Test IDs: AIBBAS-CRN-1..20.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

/// Every `TODO` in a project's Markdown is a finding (evidence: the file's
/// name).
class TodoMarkerRule extends CheckRule {
  const TodoMarkerRule();
  @override
  String get id => 'test.todo-marker';
  @override
  int get version => 1;
  @override
  String get title => 'No TODO in documents';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.project;
  @override
  RuleInputs get inputs => const RuleInputs(globs: ['**.md']);
  @override
  List<RuleParameter> get parameters => const [
    RuleParameter('word', defaultValue: 'TODO'),
    RuleParameter('local', defaultValue: false, levels: {ConfigOrigin.project}),
  ];
  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    for (final f in context.snapshot.glob('**.md'))
      for (final (n, line) in context.snapshot.text(f)!.split('\n').indexed)
        if (line.contains('${context.parameters['word']}'))
          RuleFinding(
            'test.todo-marker.found',
            'a ${context.parameters['word']} is left',
            file: f,
            line: n + 1,
            evidence: p.basename(f),
          ),
  ];
}

/// [TodoMarkerRule] with a repair: `--fix` replaces each `TODO` with
/// `DONE`, except in a file named `KEEP.md`, which it leaves for a human.
class FixingTodoMarkerRule extends TodoMarkerRule {
  const FixingTodoMarkerRule();
  @override
  bool get fixes => true;
  @override
  Future<RuleFixResult> fix(RuleContext context) async {
    final written = <String>[];
    final notes = <String>[];
    for (final f in context.snapshot.glob('**.md')) {
      final text = context.snapshot.text(f)!;
      if (!text.contains('TODO')) continue;
      if (p.basename(f) == 'KEEP.md') {
        notes.add('$f: kept for a human');
        continue;
      }
      File(
        p.join(context.snapshot.tomRoot, f),
      ).writeAsStringSync(text.replaceAll('TODO', 'DONE'));
      written.add(f);
    }
    return RuleFixResult(written: written, notes: notes);
  }
}

/// A project rule whose finding is in a document outside the project (as
/// `docs.api-names` reports on a specification the project names): its
/// evidence is `Name`.
class OutsideDocumentRule extends CheckRule {
  const OutsideDocumentRule();
  @override
  String get id => 'test.outside-document';
  @override
  int get version => 1;
  @override
  String get title => 'A document outside the project';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.project;
  @override
  RuleInputs get inputs => const RuleInputs();
  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    const RuleFinding(
      'test.outside-document.absent',
      '`Name` is named',
      file: 'wa/docs/spec.md',
      line: 3,
      evidence: 'Name',
    ),
  ];
}

/// A second project rule, so a batch holds two items.
class ManifestRule extends CheckRule {
  const ManifestRule();
  @override
  String get id => 'test.manifest';
  @override
  int get version => 1;
  @override
  String get title => 'A pubspec exists';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.file;
  @override
  RuleInputs get inputs => const RuleInputs(globs: ['pubspec.yaml']);
  @override
  Future<List<RuleFinding>> check(RuleContext context) async =>
      context.snapshot.glob('pubspec.yaml').isEmpty
      ? [const RuleFinding('test.manifest.missing', 'no pubspec')]
      : [];
}

/// Reads the clock: never cached.
class ClockRule extends CheckRule {
  const ClockRule();
  @override
  String get id => 'test.clock';
  @override
  int get version => 1;
  @override
  String get title => 'clock';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.workspace;
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);
  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [];
}

/// Throws: an error item.
class BrokenRule extends CheckRule {
  const BrokenRule();
  @override
  String get id => 'test.broken';
  @override
  int get version => 1;
  @override
  String get title => 'broken';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.workspace;
  @override
  RuleInputs get inputs => const RuleInputs();
  @override
  Future<List<RuleFinding>> check(RuleContext context) =>
      throw StateError('rule broke');
}

/// Reports its scope, the run's `staged` and how it is used in a staged
/// run: a repository rule on the AI state.
class StagedProbeRule extends CheckRule {
  const StagedProbeRule(this.id, this.staged);
  @override
  final String id;
  @override
  final StagedUse staged;
  @override
  int get version => 1;
  @override
  String get title => 'staged probe';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.repository;
  @override
  RuleTarget get target => const RuleTarget(repositoryKinds: {'ai'});
  @override
  RuleInputs get inputs => const RuleInputs();
  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    RuleFinding('probe', 'staged ${context.snapshot.staged}'),
  ];
}

/// A repository rule that finds nothing: its exceptions are judged on the
/// repository items alone.
class QuietRepositoryRule extends CheckRule {
  const QuietRepositoryRule();
  @override
  String get id => 'test.quiet-repository';
  @override
  int get version => 1;
  @override
  String get title => 'quiet';
  @override
  String get rationale => 'a test rule';
  @override
  RuleRunClass get runClass => RuleRunClass.repository;
  @override
  RuleInputs get inputs => const RuleInputs(globs: ['**.md']);
  @override
  Future<List<RuleFinding>> check(RuleContext context) async => const [];
}

const _rules = [TodoMarkerRule(), ManifestRule()];

void main() {
  late ModelFixture f;
  late Directory cache;

  setUp(() {
    f = ModelFixture.create();
    cache = Directory.systemTemp.createTempSync('aibb_crn_cache_');
    f.write('wa/pkg/one/README.md', '# One\n\nTODO write\n');
    f.write('wa/pkg/one/doc/guide.md', 'fine\n');
    f.write('wa/pkg/two/README.md', '# Two\nTODO\n');
  });
  tearDown(() {
    f.delete();
    cache.deleteSync(recursive: true);
  });

  Future<CheckRun> check({
    List<CheckRule> rules = _rules,
    CheckSelection selection = const CheckSelection(),
    bool useCache = true,
    int jobs = 1,
    DateTime? today,
    bool fix = false,
  }) async {
    final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
    return CheckRunner(
      model,
      rules: rules,
      options: CheckOptions(
        selection: selection,
        useCache: useCache,
        jobs: jobs,
        fix: fix,
        toolVersion: 'test',
        today: today ?? DateTime(2026, 12, 21),
        cacheFolder: p.join(cache.path, 'verdicts'),
        hashCacheFile: p.join(cache.path, 'hashes.json'),
      ),
    ).run();
  }

  Future<CheckRun> checkRoot(
    List<CheckRule> rules,
    CheckSelection selection,
  ) async {
    final model = await WorkspaceModel.discover(f.root, host: 'h1');
    return CheckRunner(
      model,
      rules: rules,
      options: CheckOptions(
        selection: selection,
        toolVersion: 'test',
        today: DateTime(2026, 12, 21),
        cacheFolder: p.join(cache.path, 'verdicts'),
        hashCacheFile: p.join(cache.path, 'hashes.json'),
      ),
    ).run();
  }

  /// A record names a scope relative to its root, the workspace folder
  /// `wa`; [scope] is relative to the Tom root.
  ResultItem item(CheckRun run, String rule, String scope) => run.record.items
      .singleWhere((i) => i.id == rule && i.scope.path == _recorded(scope));

  test('AIBBAS-CRN-1: one item per rule and project; one batch per project '
      'runs all its rules; the record times every batch and item', () async {
    final run = await check();
    expect(run.record.items, hasLength(4));
    expect(
      item(run, 'test.todo-marker', 'wa/pkg/one').status,
      ResultStatus.fail,
    );
    expect(item(run, 'test.manifest', 'wa/pkg/one').status, ResultStatus.pass);
    expect(
      run.batches.map((b) => b.scope),
      unorderedEquals(['wa/pkg/one', 'wa/pkg/two']),
    );
    expect(run.batches.every((b) => b.items == 2), isTrue);
    expect(
      run.record.parts.map((x) => x.name),
      containsAll([
        'selection',
        'cache keys',
        'batch wa/pkg/one',
        'exceptions',
      ]),
    );
    final finding = item(run, 'test.todo-marker', 'wa/pkg/one').findings.single;
    expect(finding.location.toString(), 'wa/pkg/one/README.md:3');
    expect(finding.severity, FindingSeverity.error);
    expect(finding.ruleId, 'test.todo-marker');
    expect(run.record.exitCode, 1);
    expect(run.record.command, ':check');
    expect(
      run.record.items.every((i) => i.kind == ResultItemKind.rule),
      isTrue,
    );
  });

  test('AIBBAS-CRN-2: a second run comes from the cache, failing verdicts '
      'with their findings, and builds no batch', () async {
    await check();
    final again = await check();
    expect(again.batches, isEmpty);
    expect(again.record.items.every((i) => i.fromCache), isTrue);
    expect(again.record.cacheHits, 4);
    expect(
      item(again, 'test.todo-marker', 'wa/pkg/one').findings,
      hasLength(1),
    );
    expect(again.record.exitCode, 1);
  });

  test('AIBBAS-CRN-3: a changed input runs its project\'s batch again; '
      '--no-cache runs everything', () async {
    await check();
    f.write('wa/pkg/two/README.md', '# Two\nfine now\n');
    final changed = await check();
    expect(changed.batches.map((b) => b.scope), ['wa/pkg/two']);
    expect(
      item(changed, 'test.todo-marker', 'wa/pkg/two').status,
      ResultStatus.pass,
    );
    final fresh = await check(useCache: false);
    expect(fresh.batches, hasLength(2));
    expect(fresh.record.items.any((i) => i.fromCache), isFalse);
  });

  test('AIBBAS-CRN-4: a rule that is not deterministic is never cached; a '
      'rule that throws is an error item, the run goes on', () async {
    final rules = const [ClockRule(), BrokenRule(), TodoMarkerRule()];
    await check(rules: rules);
    final again = await check(rules: rules);
    expect(item(again, 'test.clock', 'wa').fromCache, isFalse);
    final broken = item(again, 'test.broken', 'wa');
    expect(broken.status, ResultStatus.error);
    expect(broken.reason, contains('rule broke'));
    expect(item(again, 'test.todo-marker', 'wa/pkg/one').fromCache, isTrue);
  });

  test(
    'AIBBAS-CRN-5: batches over worker isolates give the same verdicts',
    () async {
      final one = await check(useCache: false);
      final two = await check(useCache: false, jobs: 2);
      String summary(CheckRun r) => [
        for (final i in r.record.items)
          '${i.id} ${i.scope.path} ${i.status.wire} ${i.findings.length}',
      ].join('\n');
      expect(summary(two), summary(one));
      expect(two.batches, hasLength(2));
    },
  );

  test(
    'AIBBAS-CRN-6: selection by project, path, repository and rule group',
    () async {
      final byProject = await check(
        selection: const CheckSelection(projects: ['ONE']),
      );
      expect(byProject.record.items.map((i) => i.scope.path).toSet(), {
        _recorded('wa/pkg/one'),
      });
      final byPath = await check(
        selection: const CheckSelection(paths: ['wa/pkg/two/README.md']),
      );
      expect(byPath.record.items.map((i) => i.scope.path).toSet(), {
        _recorded('wa/pkg/two'),
      });
      final byRepo = await check(
        selection: const CheckSelection(repositories: ['wa/pkg/one']),
      );
      expect(byRepo.record.items.map((i) => i.scope.path).toSet(), {
        _recorded('wa/pkg/one'),
      });
      final byRule = await check(
        selection: const CheckSelection(rules: ['test']),
      );
      expect(byRule.record.items, hasLength(4));
      final one = await check(
        selection: const CheckSelection(rules: ['test.manifest']),
      );
      expect(one.record.items.map((i) => i.id).toSet(), {'test.manifest'});
      expect(one.record.selection, '--rule test.manifest');
    },
  );

  test('AIBBAS-CRN-16: --scope keeps the items at or below a path (the '
      'workspace rules left out); --staged runs only the rules that judge a '
      'commit, tells them so and caches nothing', () async {
    const rules = [
      StagedProbeRule('test.ai-skip', StagedUse.skip),
      StagedProbeRule('test.ai-judge', StagedUse.judge),
      StagedProbeRule('test.ai-only', StagedUse.only),
      ClockRule(),
    ];
    final whole = await checkRoot(rules, const CheckSelection());
    expect(whole.record.items.map((i) => i.id).toSet(), {
      'test.ai-skip',
      'test.ai-judge',
      'test.clock',
    });
    final scoped = await checkRoot(
      rules,
      const CheckSelection(scopes: ['_ai']),
    );
    expect(scoped.record.items.map((i) => i.id).toSet(), {
      'test.ai-skip',
      'test.ai-judge',
    });
    expect(scoped.record.items.map((i) => i.scope.path).toSet(), {'_ai'});
    expect(scoped.record.items.first.findings.single.message, 'staged false');
    final staged = await checkRoot(
      rules,
      const CheckSelection(scopes: ['_ai'], staged: true),
    );
    expect(staged.record.items.map((i) => i.id).toSet(), {
      'test.ai-judge',
      'test.ai-only',
    });
    expect(staged.record.items.map((i) => i.findings.single.message).toSet(), {
      'staged true',
    });
    expect(staged.record.items.every((i) => !i.fromCache), isTrue);
    final again = await checkRoot(
      rules,
      const CheckSelection(scopes: ['_ai'], staged: true),
    );
    expect(again.record.items.every((i) => !i.fromCache), isTrue);
    expect(again.record.selection, '--scope _ai --staged');
  });

  test('AIBBAS-CRN-7: an exception covers its findings: reported as '
      'excepted, the item passes', () async {
    f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: test.todo-marker
      path: pkg/*/README.md
      reason: "the READMEs are drafts"
''');
    final run = await check();
    final one = item(run, 'test.todo-marker', 'wa/pkg/one');
    expect(one.status, ResultStatus.pass);
    expect(one.findings.single.exception!.reason, 'the READMEs are drafts');
    expect(
      item(run, 'test.todo-marker', 'wa/pkg/two').status,
      ResultStatus.pass,
    );
    expect(run.record.exitCode, 0);
    expect(
      run.record.items.where((i) => i.id == 'checks.stale-exception'),
      isEmpty,
    );
  });

  test('AIBBAS-CRN-15: a file\'s workspace exceptions and those of its '
      'repository scopes are each relative to their own folder '
      '[2026-12-24]', () async {
    f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: test.todo-marker
      path: pkg/two/README.md
      reason: "two's draft"
scopes:
  - scope: pkg/one
    checks:
      exceptions:
        - rule: test.todo-marker
          path: README.md
          reason: "one's draft"
''');
    final run = await check();
    final one = item(run, 'test.todo-marker', 'wa/pkg/one');
    expect(one.status, ResultStatus.pass);
    expect(one.findings.single.exception!.reason, "one's draft");
    expect(
      item(
        run,
        'test.todo-marker',
        'wa/pkg/two',
      ).findings.single.exception!.reason,
      "two's draft",
    );
    expect(
      run.record.items.where((i) => i.id == 'checks.stale-exception'),
      isEmpty,
    );
  });

  test('AIBBAS-CRN-8: an exception in a buildkit.yaml covers only its '
      'project', () async {
    f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
checks:
  exceptions:
    - rule: test.todo-marker
      reason: "this project's drafts"
''');
    final run = await check();
    expect(
      item(run, 'test.todo-marker', 'wa/pkg/one').status,
      ResultStatus.pass,
    );
    expect(
      item(run, 'test.todo-marker', 'wa/pkg/two').status,
      ResultStatus.fail,
    );
  });

  test(
    'AIBBAS-CRN-17: a project\'s own exception covers its own item\'s '
    'finding in a document outside the project, by match or by a path '
    'relative to the project; another project\'s item is not covered',
    () async {
      const rules = [OutsideDocumentRule()];
      f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
checks:
  exceptions:
    - rule: test.outside-document
      match: Name
      reason: "the specification names it on purpose"
''');
      f.write('wa/pkg/two/buildkit.yaml', '''
project_id: TWO
checks:
  exceptions:
    - rule: test.outside-document
      path: ../../docs/*.md
      reason: "the specification names it on purpose"
''');
      final run = await check(rules: rules);
      expect(
        item(run, 'test.outside-document', 'wa/pkg/one').status,
        ResultStatus.pass,
      );
      expect(
        item(run, 'test.outside-document', 'wa/pkg/two').status,
        ResultStatus.pass,
      );
      expect(
        run.record.items.where((i) => i.id == 'checks.stale-exception'),
        isEmpty,
      );

      f.write('wa/pkg/two/buildkit.yaml', 'project_id: TWO\n');
      final other = await check(rules: rules);
      expect(
        item(other, 'test.outside-document', 'wa/pkg/one').status,
        ResultStatus.pass,
      );
      expect(
        item(other, 'test.outside-document', 'wa/pkg/two').status,
        ResultStatus.fail,
      );
    },
  );

  test('AIBBAS-CRN-9: an exception matching nothing is '
      'checks.stale-exception; a narrowed run does not judge the '
      'workspace\'s', () async {
    f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: test.todo-marker
      path: nowhere/**
      reason: "gone"
''');
    final run = await check();
    final stale = run.record.items.singleWhere(
      (i) => i.id == 'checks.stale-exception',
    );
    expect(stale.status, ResultStatus.fail);
    expect(stale.findings.single.code, 'checks.stale-exception');
    expect(stale.findings.single.location!.file, 'wa/buildkit_master.yaml');
    final narrowed = await check(
      selection: const CheckSelection(projects: ['ONE']),
    );
    expect(
      narrowed.record.items.where((i) => i.id == 'checks.stale-exception'),
      isEmpty,
    );
  });

  test('AIBBAS-CRN-19: a --scope run judges an exception only when every '
      'item that could use it ran: the item owning its path, and those '
      'below it [2027-01-02]', () async {
    f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: test.todo-marker
      path: pkg/one/**
      reason: "one's"
''');
    // setUp leaves a TODO in each package: pkg/one's goes, so nothing
    // under the exception's path is found.
    f.write('wa/pkg/one/README.md', '# One\n');
    Iterable<String> stale(CheckRun run) => [
      for (final i in run.record.items)
        if (i.id == 'checks.stale-exception')
          for (final x in i.findings) x.message,
    ];
    // Scoped to another project: the owner did not run, nothing is judged.
    expect(
      stale(
        await check(selection: const CheckSelection(scopes: ['wa/pkg/two'])),
      ),
      isEmpty,
    );
    // Scoped to the owner, nothing under the path: stale.
    expect(
      stale(
        await check(selection: const CheckSelection(scopes: ['wa/pkg/one'])),
      ),
      [contains('for pkg/one/**')],
    );
    // A path that spans an item the run left out is not judged.
    f.write('wa/pkg/two/README.md', '# Two\n');
    f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: test.todo-marker
      path: pkg/**
      reason: "every package's"
''');
    expect(
      stale(
        await check(selection: const CheckSelection(scopes: ['wa/pkg/one'])),
      ),
      isEmpty,
    );
    expect(stale(await check()), [contains('for pkg/**')]);
  });

  test('AIBBAS-CRN-20: an exception for a file of the outer repository is '
      'not judged in a run scoped to a repository nested in it; scoped to '
      'the outer one it is [2027-01-02]', () async {
    f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: test.quiet-repository
      path: docs/**
      reason: "the workspace repository's documents"
''');
    Iterable<String> stale(CheckRun run) => [
      for (final i in run.record.items)
        if (i.id == 'checks.stale-exception')
          for (final x in i.findings) x.message,
    ];
    const rules = [QuietRepositoryRule()];
    // wa/docs lies in the repository wa; wa/pkg/one is a clone inside it.
    expect(
      stale(
        await check(
          rules: rules,
          selection: const CheckSelection(scopes: ['wa/pkg/one']),
        ),
      ),
      isEmpty,
    );
    expect(
      stale(
        await check(
          rules: rules,
          selection: const CheckSelection(scopes: ['wa']),
        ),
      ),
      [contains('for docs/**')],
    );
  });

  test('AIBBAS-CRN-10: an exception past its until date, or whose todo is '
      'completed, is checks.expired-exception and covers nothing; a count '
      'that differs covers nothing', () async {
    f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: test.todo-marker
      path: pkg/one/**
      reason: "until the end of 2026"
      until: 2026-12-01
    - rule: test.todo-marker
      path: pkg/two/**
      reason: "until q1's todo"
      todo: q1/t1_aaaa-first
''');
    f.write(
      '_ai/quests/q1/todos.q1.todo.yaml',
      'todos:\n  - id: t1_aaaa-first\n    title: First\n    status: '
          'completed\n',
    );
    final run = await check();
    expect(
      item(run, 'test.todo-marker', 'wa/pkg/one').status,
      ResultStatus.fail,
    );
    expect(
      item(run, 'test.todo-marker', 'wa/pkg/two').status,
      ResultStatus.fail,
    );
    final expired = run.record.items.singleWhere(
      (i) => i.id == 'checks.expired-exception',
    );
    expect(expired.findings, hasLength(2));
    expect(
      expired.findings.map((x) => x.message).join('\n'),
      allOf(
        contains('until 2026-12-01'),
        contains('todo q1/t1_aaaa-first is completed'),
      ),
    );
    f.write('wa/buildkit_master.yaml', '''
checks:
  exceptions:
    - rule: test.todo-marker
      path: pkg/one/**
      count: 2
      reason: "two expected"
''');
    final counted = await check();
    final c = item(counted, 'test.todo-marker', 'wa/pkg/one');
    expect(c.status, ResultStatus.fail);
    expect(c.findings.any((x) => x.code == 'checks.stale-exception'), isTrue);
  });

  test('AIBBAS-CRN-11: a parameter set at a level the rule does not allow '
      'is checks.not-allowed and not applied; a rule switched off is '
      'skipped with its reason', () async {
    f.write('wa/buildkit_master.yaml', '''
checks:
  settings:
    test.todo-marker: {local: true, word: Two}
  off:
    test.manifest: "not here"
''');
    final run = await check();
    final one = item(run, 'test.todo-marker', 'wa/pkg/one');
    expect(
      one.findings.where((x) => x.code == 'checks.not-allowed').single.message,
      contains('`local`'),
    );
    final two = item(run, 'test.todo-marker', 'wa/pkg/two');
    expect(
      two.findings.where((x) => x.code == 'test.todo-marker.found'),
      hasLength(1),
    );
    final manifest = item(run, 'test.manifest', 'wa/pkg/one');
    expect(manifest.status, ResultStatus.skip);
    expect(manifest.reason, 'off: not here');
  });

  test('AIBBAS-CRN-12: --changed runs the full selection and reports the '
      'findings in changed files and the new ones', () async {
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

    // The workspace repository ignores its nested clones, as repos.yaml's
    // generated ignore block does.
    f.write('wa/.gitignore', '/pkg/one/\n/scratch/\n/_ai\n');
    git('wa/pkg/one', ['add', '-A']);
    git('wa/pkg/one', ['commit', '-qm', 'base']);
    git('wa', ['add', '-A']);
    git('wa', ['commit', '-qm', 'base']);
    final first = await check();
    const ResultStore().write(first.record, f.abs('wa'));
    f.write('wa/pkg/one/doc/guide.md', 'TODO now\n');
    final run = await check(selection: const CheckSelection(changed: true));
    final one = item(run, 'test.todo-marker', 'wa/pkg/one');
    expect(one.findings.map((x) => x.location!.file), [
      'wa/pkg/one/doc/guide.md',
    ]);
    // Two's finding is in no changed file and was there before: left out.
    expect(item(run, 'test.todo-marker', 'wa/pkg/two').findings, isEmpty);
    expect(run.record.items, hasLength(4));
  });

  test('AIBBAS-CRN-13: config.schemas-fresh: missing, stale and current '
      'schema files', () async {
    final rules = const [SchemasFreshRule()];
    final missing = await check(rules: rules);
    final item0 = missing.record.items.single;
    expect(item0.scope.kind, ResultScopeKind.workspace);
    expect(item0.findings.map((x) => x.code), [
      for (final _ in buildkitSchemaDocuments) 'config.schemas-fresh.missing',
    ]);
    writeSchemaFiles(f.abs('.tom/json-schema/buildkit'));
    final current = await check(rules: rules);
    expect(current.record.items.single.status, ResultStatus.pass);
    File(
      f.abs('.tom/json-schema/buildkit/buildkit.schema.json'),
    ).writeAsStringSync('{}');
    final stale = await check(rules: rules);
    final finding = stale.record.items.single.findings.single;
    expect(finding.code, 'config.schemas-fresh.stale');
    expect(
      finding.location!.file,
      '.tom/json-schema/buildkit/buildkit.schema.json',
    );
    expect(finding.repeat, 'buildkit :config-schemas');
  });

  test('AIBBAS-CRN-14: a run of project items is stored in each project\'s '
      'folder, and as a whole at the workspace folder (scopes relative to the '
      'record\'s root) [2026-12-22]', () async {
    final run = await check(rules: const [TodoMarkerRule()]);
    expect(run.record.root, f.abs('wa'));
    final written = const ResultStore().store(
      run.record,
      workspaceRoot: f.abs('wa'),
    );
    expect(written.map((w) => w.split('/testlog/').first).toSet(), {
      f.abs('wa/pkg/one'),
      f.abs('wa/pkg/two'),
      f.abs('wa'),
    });
    expect(
      const ResultStore().last(f.abs('wa/pkg/one'))!.items.single.scope.path,
      'pkg/one',
    );
  });

  test('AIBBAS-CRN-18: with fix, each selected rule\'s repair runs before '
      'its check, the run lists what it wrote and left, and the report shows '
      'what is left; without fix nothing is written [2026-12-27]', () async {
    f.write('wa/pkg/two/KEEP.md', 'TODO by hand\n');
    final plain = await check(
      rules: const [FixingTodoMarkerRule()],
      useCache: false,
    );
    expect(plain.fixes, isEmpty);
    expect(
      File(f.abs('wa/pkg/one/README.md')).readAsStringSync(),
      contains('TODO'),
    );

    final fixed = await check(
      rules: const [FixingTodoMarkerRule()],
      useCache: false,
      fix: true,
    );
    final byScope = {for (final x in fixed.fixes) x.scope: x};
    expect(byScope.keys.toSet(), {'wa/pkg/one', 'wa/pkg/two'});
    expect(byScope['wa/pkg/one']!.rule, 'test.todo-marker');
    expect(byScope['wa/pkg/one']!.result.written, ['wa/pkg/one/README.md']);
    expect(byScope['wa/pkg/two']!.result.written, ['wa/pkg/two/README.md']);
    expect(byScope['wa/pkg/two']!.result.notes, [
      'wa/pkg/two/KEEP.md: kept for a human',
    ]);
    expect(
      File(f.abs('wa/pkg/one/README.md')).readAsStringSync(),
      '# One\n\nDONE write\n',
    );
    // The report is the state after the repairs: only the kept file is left.
    expect(item(fixed, 'test.todo-marker', 'wa/pkg/one').findings, isEmpty);
    expect(
      [
        for (final x in item(fixed, 'test.todo-marker', 'wa/pkg/two').findings)
          x.location!.file,
      ],
      ['wa/pkg/two/KEEP.md'],
    );
  });
}

/// [rooted] (relative to the Tom root) as a record of the workspace folder
/// `wa` names it.
String _recorded(String rooted) =>
    rooted == 'wa' ? '.' : rooted.substring('wa/'.length);
