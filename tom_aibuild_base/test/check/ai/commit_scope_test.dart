/// The commit scope of `_ai` (rule `ai.commit-scope`), ported from
/// `_ai/schemas/test_commit_scope.py` (cases 1-11 are its eleven cases, in
/// its order; the two-session scenarios run real git in a temp repository).
/// Cases 12 on cover what the port decided: the git reader, the quest
/// checkout prefix, the rule in a staged run, and Python's regex semantics.
///
/// Test IDs: AIBBAS-TCS-1..20.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rule.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/commit_scope.dart';
import 'package:tom_aibuild_base/src/check/snapshot.dart';

late Directory sandbox;

ProcessResult git(String repo, List<String> args, {Map<String, String>? env}) {
  final r = Process.runSync('git', ['-C', repo, ...args], environment: env);
  return r;
}

void write(String repo, String rel, String text) {
  final f = File(p.join(repo, rel));
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(text);
}

/// A clone shaped like `_ai`: quest directories and a shared `schemas/`.
String freshRepo([String name = 'ai']) {
  final repo = p.join(sandbox.path, name);
  final d = Directory(repo);
  if (d.existsSync()) d.deleteSync(recursive: true);
  d.createSync(recursive: true);
  git(repo, ['init', '-q']);
  git(repo, ['config', 'user.email', 'fixture@example.com']);
  git(repo, ['config', 'user.name', 'fixture']);
  git(repo, ['config', 'commit.gpgsign', 'false']);
  write(
    repo,
    'quests/alpha/todos.alpha.todo.yaml',
    'quest: alpha\ntodos: []\n',
  );
  write(repo, 'quests/beta/todos.beta.todo.yaml', 'quest: beta\ntodos: []\n');
  write(repo, 'schemas/tool.py', 'import os\n');
  git(repo, ['add', '-A']);
  git(repo, ['commit', '-q', '-m', 'base']);
  return repo;
}

List<String> staged(String repo, {Map<String, String>? env}) {
  final out =
      git(repo, [
            'diff',
            '--cached',
            '--name-only',
            '--diff-filter=ACM',
          ], env: env).stdout
          as String;
  return [
    for (final l in out.split('\n'))
      if (l.isNotEmpty) l,
  ];
}

List<String> kinds(List<dynamic> findings) => [
  for (final f in findings) f.kind as String,
];

/// The session A / session B scenario of cases 1-3.
List<String> captureScenario() {
  final repo = freshRepo();
  write(
    repo,
    'quests/alpha/todos.alpha.todo.yaml',
    "quest: alpha\ntodos: []\n# A's edit\n",
  );
  write(repo, 'schemas/new_module.py', "# A's new module, not yet added\n");
  write(
    repo,
    'quests/beta/todos.beta.todo.yaml',
    "quest: beta\ntodos: []\n# B's edit\n",
  );
  git(repo, ['add', '-A']);
  return staged(repo);
}

/// The same-quest scenario of case 9 (and the hatch of case 10).
List<String> sameQuestScenario() {
  final repo = freshRepo();
  write(repo, 'quests/alpha/live-trail.md', '# trail\n');
  write(repo, 'quests/alpha/history/history.md', '# history\n');
  git(repo, ['add', '-A']);
  git(repo, ['commit', '-q', '-m', 'alpha has a trail']);
  write(repo, 'quests/alpha/live-trail.md', '# trail\nA is asking something\n');
  write(repo, 'quests/alpha/history/history.md', "# history\nA's turn\n");
  write(
    repo,
    'quests/alpha/todos.alpha.todo.yaml',
    'quest: alpha\ntodos: []\n# B closed one\n',
  );
  write(repo, 'quests/alpha/progress.alpha.md', "B's progress entry\n");
  git(repo, ['add', '-A']);
  return staged(repo);
}

void main() {
  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('aibb_tcs_');
  });
  tearDown(() {
    if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
  });

  test('AIBBAS-TCS-1: add_all_captures_a_neighbours_working_tree (git add -A '
      "stages session A's files)", () {
    final captured = captureScenario();
    expect(captured, contains('quests/alpha/todos.alpha.todo.yaml'));
    expect(captured, contains('schemas/new_module.py'));
  });

  test('AIBBAS-TCS-2: a_private_index_does_not_stop_the_capture '
      '(GIT_INDEX_FILE set, the neighbour is staged anyway)', () {
    final repo = freshRepo();
    write(
      repo,
      'quests/alpha/todos.alpha.todo.yaml',
      "quest: alpha\ntodos: []\n# A's edit\n",
    );
    write(
      repo,
      'quests/beta/todos.beta.todo.yaml',
      "quest: beta\ntodos: []\n# B's edit\n",
    );
    final private = p.join(sandbox.path, 'session-b.index');
    final env = {'GIT_INDEX_FILE': private};
    git(repo, ['add', '-A'], env: env);
    expect(
      staged(repo, env: env),
      contains('quests/alpha/todos.alpha.todo.yaml'),
    );
  });

  test('AIBBAS-TCS-3: capture_is_refused (a multi-quest finding)', () {
    final findings = checkScope(captureScenario(), allowWide: false);
    expect(kinds(findings), contains('multi-quest'));
  });

  test('AIBBAS-TCS-4: a_scoped_commit_is_silent', () {
    expect(
      checkScope([
        'quests/beta/todos.beta.todo.yaml',
        'quests/beta/progress.beta.md',
      ], allowWide: false),
      isEmpty,
    );
  });

  test('AIBBAS-TCS-5: shared_code_commits_alone', () {
    expect(
      checkScope(['schemas/tool.py', 'schemas/README.md'], allowWide: false),
      isEmpty,
    );
    expect(
      kinds(
        checkScope([
          'schemas/tool.py',
          'quests/alpha/todos.alpha.todo.yaml',
        ], allowWide: false),
      ),
      contains('shared-mixed'),
    );
  });

  test('AIBBAS-TCS-6: the_escape_hatch_must_be_asked_for', () {
    const wide = [
      'quests/alpha/todos.alpha.todo.yaml',
      'quests/beta/todos.beta.todo.yaml',
    ];
    expect(checkScope(wide, environment: const {}), isNotEmpty);
    expect(checkScope(wide, environment: const {wideCommitEnv: '1'}), isEmpty);
    expect(
      checkScope(wide, environment: const {wideCommitEnv: '0'}),
      isNotEmpty,
    );
    expect(
      checkScope(wide, environment: const {wideCommitEnv: ''}),
      isNotEmpty,
    );
  });

  const sources = {
    'schemas/tool.py': 'import os\nimport todo_references\n',
    'schemas/added.py': 'import os\nimport also_added\n',
    'schemas/also_added.py': '# the sibling, staged in this same commit\n',
  };
  final known = moduleNames([
    'schemas/tool.py',
    'schemas/added.py',
    'schemas/also_added.py',
  ], 'schemas');
  const onDisk = {'schemas/todo_references.py', 'schemas/also_added.py'};

  test('AIBBAS-TCS-7: an_import_the_commit_does_not_carry_is_refused', () {
    final orphans = checkUntrackedImports(
      ['schemas/tool.py'],
      known,
      (q) => sources[q],
      onDisk.contains,
    );
    expect(
      orphans.any(
        (f) =>
            f.kind == 'orphan-import' && f.detail.contains('todo_references'),
      ),
      isTrue,
    );
    // `os` has no schemas/os.py on disk: a dependency, never reported.
    expect(orphans, hasLength(1));
  });

  test('AIBBAS-TCS-8: a_sibling_added_in_the_same_commit_is_fine', () {
    expect(
      checkUntrackedImports(
        ['schemas/added.py'],
        known,
        (q) => sources[q],
        onDisk.contains,
      ),
      isEmpty,
    );
  });

  test('AIBBAS-TCS-9: a_neighbours_trail_in_the_same_quest_is_refused', () {
    final sameQuest = sameQuestScenario();
    final findings = checkScope(sameQuest, allowWide: false);
    expect(sameQuest, contains('quests/alpha/live-trail.md'));
    expect(kinds(findings), isNot(contains('multi-quest')));
    final refused = [
      for (final f in findings)
        if (f.kind == 'family-mixed') f,
    ];
    expect(refused, hasLength(1));
    expect(refused.single.detail, contains('live-trail.md'));
    expect(refused.single.detail, contains('alpha'));
  });

  test('AIBBAS-TCS-10: each_family_on_its_own_is_silent', () {
    const authored = [
      'quests/alpha/todos.alpha.todo.yaml',
      'quests/alpha/todos-archived.alpha.todo.yaml',
      'quests/alpha/progress.alpha.md',
      'quests/alpha/wave1.spec_core_model.alpha.md',
    ];
    const trailOnly = [
      'quests/alpha/live-trail.md',
      'quests/alpha/history/history.json',
    ];
    const trailWithDocument = [
      'quests/alpha/live-trail.md',
      'quests/alpha/overview.alpha.md',
    ];
    final across = checkScope([
      'quests/alpha/todos.alpha.todo.yaml',
      'quests/beta/live-trail.md',
    ], allowWide: false);
    final hatch = checkScope(
      sameQuestScenario(),
      environment: const {wideCommitEnv: '1'},
    );
    expect(checkScope(authored, allowWide: false), isEmpty);
    expect(checkScope(trailOnly, allowWide: false), isEmpty);
    expect(checkScope(trailWithDocument, allowWide: false), isEmpty);
    expect(kinds(across), ['multi-quest']);
    expect(hatch, isEmpty);
  });

  test('AIBBAS-TCS-11: the_families_are_what_they_say', () {
    const isTrail = [
      'quests/a/live-trail.md',
      'quests/a/live-trail-localLLM.md',
      'quests/a/history/history.json',
      'quests/a/history/deep/x.md',
      'quests/a/config/extension_config.some-host.a.yaml',
      'quests/a/qa.some-host.a.md',
      'quests/a/memory/candidates.some-host.md',
      'quests/a/session-todo.some-host.a.todo.yaml',
    ];
    const isTodo = [
      'quests/a/todos.a.todo.yaml',
      'quests/a/todos-archived.a.todo.yaml',
      'quests/a/todos-deleted.a.todo.yaml',
    ];
    const isNeither = [
      'quests/a/overview.a.md',
      'quests/a/progress.a.md',
      'quests/a/config/extension_config.a.yaml',
      'quests/a/memory/facts.md',
      'quests/a/a.anthropic.prompts.md',
      'quests/a/prompts.md.notes',
      'schemas/live-trail.md',
      'quests/a/sub/todos.a.todo.yaml',
    ];
    final wrong = [
      for (final q in isTrail)
        if (familyOf(q) != 'trail') q,
      for (final q in isTodo)
        if (familyOf(q) != 'todo') q,
      for (final q in isNeither)
        if (familyOf(q) != null) q,
    ];
    expect(wrong, isEmpty);
  });

  // ------------------------------------------------ what the port decided

  test('AIBBAS-TCS-12: the finding texts are the guard\'s, verbatim', () {
    final f = checkScope([
      'quests/b/todos.b.todo.yaml',
      'quests/a/live-trail.md',
      'quests/a/history/1.md',
      'quests/a/history/2.md',
      'quests/a/history/3.md',
      'quests/a/todos.a.todo.yaml',
      'schemas/x.py',
    ], allowWide: false);
    expect(kinds(f), ['multi-quest', 'shared-mixed', 'family-mixed']);
    expect(
      f[0].detail,
      'this commit touches 2 quest directories (a, b) -- a session\'s work '
      'is scoped to one',
    );
    expect(
      f[1].detail,
      'this commit mixes shared schemas/ with quest work (a, b) -- commit the '
      'shared change on its own',
    );
    expect(
      f[2].detail,
      "this commit stages a's todo file together with its trail (1.md, 2.md, "
      '3.md, and 1 more) -- every open session writes the trail, so commit '
      'it on its own',
    );
    expect(f[2].target, 'a');
    expect(f[0].path, isNull);
  });

  test('AIBBAS-TCS-13: questOf as the Python splits a path', () {
    expect(questOf('quests/alpha'), isNull);
    expect(questOf('quests/alpha/'), 'alpha');
    expect(questOf('quests//x'), '');
    expect(questOf('schemas/x.py'), isNull);
    // An empty quest name is falsy in Python: not a quest directory.
    expect(checkScope(['quests//x', 'quests/a/y'], allowWide: false), isEmpty);
  });

  test('AIBBAS-TCS-14: Python regex semantics: `\$` before a final newline, '
      '`^` after `\\n` only', () {
    expect(familyOf('quests/a/todos.a.todo.yaml\n'), 'todo');
    expect(familyOf('quests/a/live-trail.md\n'), 'trail');
    final known = <String>{};
    bool exists(String _) => true;
    expect(
      checkUntrackedImports(
        ['m.py'],
        known,
        (_) => 'x = 1\rimport crmod\n',
        exists,
      ),
      isEmpty,
    );
    expect(
      checkUntrackedImports(
        ['m.py'],
        known,
        (_) => 'x = 1\r\nfrom  lfmod import y\n  import nested\n',
        exists,
      ).map((f) => f.target),
      ['lfmod'],
    );
  });

  test('AIBBAS-TCS-15: an orphan finding names the importer under the '
      'repository prefix', () {
    final f = checkUntrackedImports(
      ['schemas/tool.py'],
      known,
      (q) => sources[q],
      onDisk.contains,
      pathPrefix: '_ai/',
    ).single;
    expect(f.path, '_ai/schemas/tool.py');
    expect(f.target, 'todo_references');
    expect(
      f.detail,
      'schemas/tool.py imports `todo_references`, which is present on disk '
      '(schemas/todo_references.py) but NOT in this commit',
    );
  });

  test(
    'AIBBAS-TCS-16: checkCommitScope runs the orphan pass over staged '
    'schemas/ only, with tracked plus staged modules known, and no hatch',
    () {
      final f = checkCommitScope(
        staged: const ['schemas/tool.py', 'quests/a/x.md'],
        trackedPy: const ['schemas/tool.py', 'quests/a/todo_references.py'],
        readSource: (q) => sources[q],
        siblingExists: onDisk.contains,
        allowWide: true,
      );
      expect(kinds(f), ['orphan-import']);
      final none = checkCommitScope(
        staged: const ['schemas/tool.py'],
        trackedPy: const ['schemas/todo_references.py'],
        readSource: (q) => sources[q],
        siblingExists: onDisk.contains,
        allowWide: false,
      );
      expect(none, isEmpty);
    },
  );

  test('AIBBAS-TCS-17: the git reader lists real paths (-z), staged ACM, '
      'with the quest checkout prefix', () async {
    final repo = freshRepo();
    write(repo, 'quests/alpha/café.md', 'x\n');
    write(repo, 'quests/beta/todos.beta.todo.yaml', 'quest: beta\n# edit\n');
    git(repo, ['rm', '-q', 'schemas/tool.py']);
    git(repo, ['add', '-A']);
    expect(await readStagedPaths(repo), [
      'quests/alpha/café.md',
      'quests/beta/todos.beta.todo.yaml',
    ]);
    expect(await readStagedPaths(repo, prefix: 'quests/q/'), [
      'quests/q/quests/alpha/café.md',
      'quests/q/quests/beta/todos.beta.todo.yaml',
    ]);
    expect(await readTrackedPy(repo), isEmpty);
    expect(
      await readIndexSource(repo, 'quests/beta/todos.beta.todo.yaml'),
      'quest: beta\n# edit\n',
    );
    expect(
      await readIndexSource(
        repo,
        'quests/q/quests/beta/todos.beta.todo.yaml',
        prefix: 'quests/q/',
      ),
      'quest: beta\n# edit\n',
    );
    expect(await readIndexSource(repo, 'missing.py'), isNull);
  });

  Future<List<RuleFinding>> runRule(String root, {bool staged = true}) =>
      const AiCommitScopeRule().check(
        RuleContext(
          scope: const RuleScope(RuleRunClass.repository, '_ai'),
          parameters: const {},
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: '_ai',
            files: const [],
            staged: staged,
          ),
        ),
      );

  test('AIBBAS-TCS-18: the rule judges a staged run: a captured neighbour '
      'and a module left behind are refused', () async {
    final root = sandbox.path;
    final repo = freshRepo('_ai');
    write(repo, 'quests/alpha/todos.alpha.todo.yaml', 'quest: alpha\n# A\n');
    write(repo, 'quests/beta/todos.beta.todo.yaml', 'quest: beta\n# B\n');
    git(repo, ['add', '-A']);
    final f = await runRule(root);
    // The test process may carry TOM_AI_WIDE_COMMIT; the scope pass then
    // stays silent, as the guard's would.
    expect(
      f.map((x) => x.code),
      wideCommitAllowed() ? isEmpty : ['ai.commit-scope.multi-quest'],
    );
    expect(await runRule(root, staged: false), isEmpty);

    git(repo, ['reset', '-q']);
    write(repo, 'schemas/tool.py', 'import os\nimport helper\n');
    write(repo, 'schemas/helper.py', '# untracked\n');
    git(repo, ['add', 'schemas/tool.py']);
    final orphan = await runRule(root);
    expect(orphan.map((x) => x.code), ['ai.commit-scope.orphan-import']);
    expect(orphan.single.file, '_ai/schemas/tool.py');
    expect(orphan.single.evidence, 'helper');

    git(repo, ['add', 'schemas/helper.py']);
    expect(await runRule(root), isEmpty);
  });

  test('AIBBAS-TCS-19: the rule reads the index content, not the working '
      'tree', () async {
    final root = sandbox.path;
    final repo = freshRepo('_ai');
    write(repo, 'schemas/helper.py', '# untracked\n');
    write(repo, 'schemas/tool.py', 'import os\nimport helper\n');
    git(repo, ['add', 'schemas/tool.py']);
    write(repo, 'schemas/tool.py', 'import os\n');
    expect((await runRule(root)).map((x) => x.code), [
      'ai.commit-scope.orphan-import',
    ]);
  });

  test('AIBBAS-TCS-20: the rule declares a commit-only, uncached, error '
      'rule of the ai repository', () {
    const r = AiCommitScopeRule();
    expect(r.id, 'ai.commit-scope');
    expect(r.staged, StagedUse.only);
    expect(r.inputs.deterministic, isFalse);
    expect(r.runClass, RuleRunClass.repository);
    expect(r.target.repositoryKinds, {'ai'});
  });
}
