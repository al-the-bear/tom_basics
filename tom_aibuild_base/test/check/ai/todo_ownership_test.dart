/// Pass 8 of the guard, OWNERSHIP: a todo file outside `_ai` that nothing
/// owns. Ports `_ai/schemas/test_todo_ownership.py`, plus what the port
/// decided (the rule's cannot-run states, hidden marker names).
///
/// Each fixture is a small Tom root on disk: an `_ai` beside one or more
/// workspace roots, judged on the list the corpus walk produces.
///
/// Test IDs: AIBBAS-TOW-1..12.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_ownership.dart';

const _todo = '''
quest: demo
todos:
  - id: demo1
    description: A valid item
    status: completed
    completed_date: 2026-07-27
''';

String _tomRoot() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) throw StateError('no Tom root above ${Directory.current}');
    dir = up;
  }
}

void main() {
  late String root;

  String put(String rel, [String text = _todo]) {
    final f = File(p.join(root, rel));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(text);
    return rel;
  }

  /// A workspace root: its marker and its `workspace.todo.yaml`.
  String workspace(String rel) {
    put('$rel/here.code-workspace', '{}\n');
    return put('$rel/workspace.todo.yaml');
  }

  OwnershipMeasure measure() => measureOwnership(findCorpusFiles(root), root);

  setUp(() {
    root = Directory.systemTemp
        .createTempSync('aibb_tow_')
        .resolveSymbolicLinksSync();
    put('_ai/quests/demo/todos.demo.todo.yaml');
  });
  tearDown(() => Directory(root).deleteSync(recursive: true));

  test('AIBBAS-TOW-1: a planted stray is reported '
      '(a_planted_stray_is_reported)', () {
    workspace('ws');
    final stray = put('ws/workspace.backup.todo.yaml');
    final m = measure();
    expect(m.state, 'checked');
    expect(m.outside, hasLength(2));
    expect(
      [for (final f in m.findings) (f.kind, f.path)],
      [('stray-todo-file', stray)],
    );
  });

  test('AIBBAS-TOW-2: a workspace todo at a new root is not '
      '(a_workspace_todo_at_a_new_root_is_not)', () {
    workspace('ws');
    workspace('deeper/another/root');
    final m = measure();
    expect(m.state, 'checked');
    expect(m.outside, hasLength(2));
    expect(m.findings, isEmpty);
  });

  test('AIBBAS-TOW-3: the right name in the wrong place is reported '
      '(the_right_name_in_the_wrong_place_is_reported)', () {
    workspace('ws');
    final lost = put('ws/lib/workspace.todo.yaml');
    expect(
      [for (final f in measure().findings) (f.kind, f.path)],
      [('misplaced-workspace-todo', lost)],
    );
  });

  test('AIBBAS-TOW-4: a quest file inside _ai is never judged '
      '(a_quest_file_inside_ai_is_never_judged)', () {
    workspace('ws');
    put('_ai/quests/demo/anything.todo.yaml');
    final m = measure();
    expect(m.findings, isEmpty);
    expect(m.outside.where((o) => o.contains('_ai')), isEmpty);
  });

  test('AIBBAS-TOW-5: an empty outside set is not a clean verdict '
      '(an_empty_outside_set_is_not_a_clean_verdict)', () {
    final m = measure();
    final line = describeOwnership(m).single;
    expect(m.state, 'empty');
    expect(line, startsWith('ownership: NOT CHECKED'));
    expect(line, contains('workspace.todo.yaml'));
  });

  test('AIBBAS-TOW-6: a root that is the _ai clone says so '
      '(a_root_that_is_the_ai_clone_says_so)', () {
    final ai = p.join(root, '_ai');
    Directory(p.join(ai, 'schemas')).createSync(recursive: true);
    final m = measureOwnership(findCorpusFiles(ai), ai);
    expect(m.state, 'is-ai');
    expect(describeOwnership(m).single, contains('not applicable'));
  });

  test('AIBBAS-TOW-7: a root with no _ai says so '
      '(a_root_with_no_ai_says_so)', () {
    Directory(p.join(root, '_ai')).deleteSync(recursive: true);
    put('quests/demo/todos.demo.todo.yaml');
    final m = measure();
    expect(m.state, 'no-ai');
    expect(m.findings, isEmpty);
    expect(describeOwnership(m).single, contains('not checked'));
  });

  test('AIBBAS-TOW-8: the finding states the rule and the place '
      '(the_finding_states_the_rule_and_the_place)', () {
    workspace('ws');
    put('ws/workspace.backup.todo.yaml');
    final lines = describeOwnership(measure());
    final text = lines.join('\n');
    expect(lines.first, contains('1 of 2 todo file(s)'));
    expect(
      text,
      contains(
        'the rule: outside `_ai` the only todo file is `workspace.todo.yaml`',
      ),
    );
    expect(text, contains('stray-todo-file: ws/workspace.backup.todo.yaml'));
  });

  test('AIBBAS-TOW-9: nothing blocks, and the rule reports warnings '
      '(nothing_blocks_and_the_report_does_not_fail)', () {
    workspace('ws');
    put('ws/workspace.backup.todo.yaml');
    final m = measure();
    expect(ownershipBlocking(m), isEmpty);
    expect(
      m.findings.single.toRuleFinding('ai.ownership').code,
      'ai.ownership.stray-todo-file',
    );
    const rule = AiOwnershipRule();
    expect(rule.id, 'ai.ownership');
    expect(rule.severity.name, 'warning');
    expect(rule.inputs.deterministic, isFalse);
  });

  test('AIBBAS-TOW-10: the real workspace is read: checked, files outside '
      '_ai, every finding a stray or misplaced file (the_real_workspace_is_'
      'read)', () {
    final tom = _tomRoot();
    final m = measureOwnership(corpusOnDisk(tom).files, tom);
    expect(m.state, 'checked');
    expect(m.outside, isNotEmpty);
    for (final f in m.findings) {
      expect(f.kind, anyOf('stray-todo-file', 'misplaced-workspace-todo'));
      expect(f.path, isNot(startsWith('_ai/')));
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('AIBBAS-TOW-11: a hidden `.code-workspace` name is no marker (a glob '
      '`*` skips dot names); a folder named so is', () {
    put('a/.code-workspace', '{}\n');
    put('a/workspace.todo.yaml');
    Directory(
      p.join(root, 'b', 'x.code-workspace'),
    ).createSync(recursive: true);
    put('b/workspace.todo.yaml');
    expect(
      [for (final f in measure().findings) (f.kind, f.path)],
      [('misplaced-workspace-todo', 'a/workspace.todo.yaml')],
    );
  });

  test('AIBBAS-TOW-12: a file outside _ai that links into it is inside', () {
    workspace('ws');
    Link(
      p.join(root, 'ws', 'linked.todo.yaml'),
    ).createSync(p.join(root, '_ai', 'quests', 'demo', 'todos.demo.todo.yaml'));
    final m = measureOwnership(
      [...findCorpusFiles(root), 'ws/linked.todo.yaml']..sort(),
      root,
    );
    expect(m.outside, ['ws/workspace.todo.yaml']);
    expect(m.findings, isEmpty);
  });
}
