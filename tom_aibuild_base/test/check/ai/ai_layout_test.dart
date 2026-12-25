/// Pass 10, LAYOUT (`ai.layout`): ported from `_ai/schemas/test_ai_layout.py`
/// (cases 1-5, 8 and 9; cases 6 and 7 commit through the real `_ai`
/// pre-commit hook and belong to the commit guard). Case 8 (`today`) reads
/// the live `_ai` and is skipped where there is none.
///
/// Test IDs: AIBBAS-TLY-1..11.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rule.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_layout.dart';
import 'package:tom_aibuild_base/src/check/snapshot.dart';

String? _liveTomRoot() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

List<String> _refused(List<String> paths, {bool questRepo = false}) => [
  for (final x in paths)
    if (judgeLayout(x, questRepo: questRepo) != null) x,
];

List<String> _passed(List<String> paths, {bool questRepo = false}) => [
  for (final x in paths)
    if (judgeLayout(x, questRepo: questRepo) == null) x,
];

void main() {
  test('AIBBAS-TLY-1: the allowed top-level entries pass, anything else is '
      'named (top_level) [2026-12-25]', () {
    const good = [
      '.gitignore',
      '.gitattributes',
      'format-version.yaml',
      '.githooks/pre-commit',
      'processes/x/x.process.yaml',
      'roles/r/r.md',
      'role-types/t.yaml',
      'schemas/x.py',
      'workspaces/w.yaml',
      'workspaces/w.notes.md',
      'aspect_guidelines/a/aspect.yaml',
      'quests/q/overview.q.md',
      'quest_repos/q.quest.yaml',
    ];
    const bad = [
      'clarifications/x.md',
      'notes.md',
      'bot_conversations/a.md',
      'memory/q/facts.md',
      'quests.yaml',
      'quest_repos/notes.md',
      'quest_repos/q/quest.yaml',
    ];
    expect(_refused(good), isEmpty);
    expect(_passed(bad), isEmpty);
  });

  test('AIBBAS-TLY-2: Markdown, .code-workspace, *.todo.yaml and quest.yaml '
      'pass at a quest\'s top level; other files are refused '
      '(quest_top_files) [2026-12-25]', () {
    const good = [
      'quests/q/overview.q.md',
      'quests/q/q.code-workspace',
      'quests/q/todos.q.todo.yaml',
      'quests/q/todos-archived.q.todo.yaml',
      'quests/q/qa.host.q.md',
      'quests/q/anything.md',
      'quests/q/quest.yaml',
    ];
    const bad = [
      'quests/q/run.py',
      'quests/q/test_secrets.env',
      'quests/q/process-state.q.yaml',
      'quests/q/other.yaml',
      'quests/q/quest.yml',
      'quests/q/.gitignore',
      'quests/q/deck.pptx',
    ];
    expect(_refused(good), isEmpty);
    expect(_passed(bad), isEmpty);
  });

  test('AIBBAS-TLY-3: anything inside the layout folders passes '
      '(layout_folders) [2026-12-25]', () {
    expect(
      _refused(const [
        'quests/q/config/process-state.q.yaml',
        'quests/q/notes/quest-notes.md',
        'quests/q/memory/facts.md',
        'quests/q/prompt/p.prompt.md',
        'quests/q/history/host/sessions/s/live-trail.md',
        'quests/q/config/tool.sh',
      ]),
      isEmpty,
    );
  });

  test('AIBBAS-TLY-4: a document folder of any name passes with documents; '
      'code in it is refused (document_folders) [2026-12-25]', () {
    expect(
      _refused(const [
        'quests/q/ideas/i/i.docspecs.md',
        'quests/q/designs/d.png',
        'quests/q/research/data.csv',
        'quests/q/research/sub/report.pdf',
        'quests/q/ideas/.gitkeep',
        'quests/q/research/plan.yaml',
      ]),
      isEmpty,
    );
    expect(
      _passed(const [
        'quests/q/spikes/main.dart',
        'quests/q/ideas/x/probe.py',
        'quests/q/tools/run.sh',
      ]),
      isEmpty,
    );
  });

  test('AIBBAS-TLY-5: a listed path passes; an exception that matches '
      'nothing, or no stray, is stale (exceptions) [2026-12-25]', () {
    final exc = readLayoutExceptions(
      '# head\nquests/q/run.py  # reason\n\nquests/q/gone.py\n'
      'quests/q/overview.q.md\n',
    );
    final found = checkLayout(['quests/q/run.py', 'quests/q/new.py'], exc);
    final stale = staleExceptions([
      'quests/q/run.py',
      'quests/q/overview.q.md',
    ], exc);
    expect([for (final (x, _) in found) x], ['quests/q/new.py']);
    expect(stale, ['quests/q/gone.py', 'quests/q/overview.q.md']);
  });

  final live = _liveTomRoot();
  test('AIBBAS-TLY-6: the real _ai has no stray and no stale exception (today) '
      '[2026-12-25]', () {
    final ai = p.join(live!, '_ai');
    final tracked = trackedPaths(ai);
    final f = File(p.join(ai, 'schemas', layoutExceptionsFile));
    final exc = f.existsSync()
        ? readLayoutExceptions(f.readAsStringSync())
        : <String>[];
    expect(checkLayout(tracked, exc), isEmpty);
    expect(staleExceptions(tracked, exc), isEmpty);
  }, skip: live == null ? 'no Tom root above the package' : false);

  test('AIBBAS-TLY-7: a repo-based quest\'s .gitattributes / .gitignore pass '
      'at its top and only there (quest_repo_rules) [2026-12-25]', () {
    const rules = ['quests/q/.gitattributes', 'quests/q/.gitignore'];
    expect(_refused(rules, questRepo: true), isEmpty);
    expect(_passed(rules), isEmpty);
    expect(judgeLayout('quests/q/run.py', questRepo: true), isNotNull);
    expect(
      judgeLayout('quests/q/ideas/.gitattributes', questRepo: true),
      isNotNull,
    );
    expect(
      [
        for (final (x, _) in checkLayout([...rules, 'quests/q/x.sh'], [], true))
          x,
      ],
      ['quests/q/x.sh'],
    );
  });

  test('AIBBAS-TLY-8: the extension is read as os.path.splitext reads it: '
      'leading dots belong to the name, case is ignored [2026-12-25]', () {
    expect(judgeLayout('quests/q/ideas/.md'), isNotNull);
    expect(judgeLayout('quests/q/ideas/PLAN.MD'), isNull);
    expect(judgeLayout('quests/q/ideas/..yaml'), isNotNull);
    expect(judgeLayout('quests/q/ideas/a..yaml'), isNull);
  });

  test('AIBBAS-TLY-9: the reasons name the offending entry [2026-12-25]', () {
    expect(judgeLayout('clarifications/x.md'), contains('`clarifications`'));
    expect(judgeLayout('quests/q/run.py'), contains('`run.py`'));
    expect(judgeLayout('quests/q/spikes/main.dart'), contains('`spikes/`'));
  });

  test('AIBBAS-TLY-10: the sweep\'s findings: a stray per path, Tom-root '
      'relative, and a stale exception on the exceptions file [2026-12-25]', () {
    final f = layoutFindings(
      '_ai',
      ['quests/q/run.py', 'quests/q/old.py', 'quests/q/a.md'],
      ['quests/q/old.py', 'quests/q/gone.py'],
    );
    expect(
      [for (final x in f) '${x.kind} ${x.path} ${x.target}'],
      [
        'stray _ai/quests/q/run.py null',
        'stale-exception _ai/schemas/ai_layout_exceptions.txt quests/q/gone.py',
      ],
    );
  });

  test('AIBBAS-TLY-11: the rule judges the tracked paths of the repository '
      'with its exceptions file [2026-12-25]', () async {
    final tmp = Directory.systemTemp.createTempSync('aibb_tly_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final ai = p.join(tmp.path, '_ai');
    for (final (rel, text) in [
      ('quests/q/overview.q.md', '# Q\n'),
      ('quests/q/old_tool.py', 'print(1)\n'),
      ('clarifications/x.md', '# x\n'),
      ('schemas/$layoutExceptionsFile', 'quests/q/old_tool.py # kept\n'),
    ]) {
      File(p.join(ai, rel))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    for (final args in [
      ['init', '-q'],
      ['add', '-A'],
    ]) {
      final r = Process.runSync('git', ['-C', ai, ...args]);
      expect(r.exitCode, 0, reason: '${r.stderr}');
    }
    final findings = await const AiLayoutRule().check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.repository, '_ai'),
        parameters: const {},
        snapshot: ScopeSnapshot(
          tomRoot: tmp.path,
          scopePath: '_ai',
          files: const [],
        ),
      ),
    );
    expect(
      [for (final f in findings) '${f.code} ${f.file}'],
      ['ai.layout.stray _ai/clarifications/x.md'],
    );
  });
}
