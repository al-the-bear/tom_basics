/// The POM's todo file names and its tolerant read of one file
/// (decision DP-part-dart-models-2).
///
/// Test IDs: AIBBAS-PTN-1..4, AIBBAS-PRD-1..10.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/pom.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('todo file names', () {
    test('AIBBAS-PTN-1: a quest\'s own file and its siblings', () {
      String of(String n) => PomTodoFileName.of(n).toString();
      expect(of('todos.q1.todo.yaml'), 'own/live q1');
      expect(of('todos-archived.q1.todo.yaml'), 'archived/archived q1');
      expect(of('todos-deleted.q1.todo.yaml'), 'deleted/deleted q1');
    });

    test('AIBBAS-PTN-2: suggested, candidates, issues (with a product) and '
        'their siblings', () {
      String of(String n) => PomTodoFileName.of(n).toString();
      expect(of('todos-suggested.q1.todo.yaml'), 'suggested/live q1');
      expect(
        of('todos-suggested-deleted.q1.todo.yaml'),
        'suggested/deleted q1',
      );
      expect(of('candidates.q1.todo.yaml'), 'candidates/live q1');
      expect(of('candidates-archived.q1.todo.yaml'), 'candidates/archived q1');
      expect(of('issues.q1.todo.yaml'), 'issueItems/live q1');
      expect(of('issues.tom_uam.q1.todo.yaml'), 'issueItems/live q1 (tom_uam)');
    });

    test('AIBBAS-PTN-3: session, workspace and topic files carry no quest', () {
      String of(String n) => PomTodoFileName.of(n).toString();
      expect(of('/x/sessions/s1/session-todos.todo.yaml'), 'session/live');
      expect(of('workspace.todo.yaml'), 'workspace/live');
      expect(of('pull-requests.q1.todo.yaml'), 'topic/live');
      expect(of('notes-archived.todo.yaml'), 'topic/archived');
    });

    test('AIBBAS-PTN-4: the live corpus is the live files but suggestions', () {
      bool live(String n) => PomTodoFileName.of(n).isLiveCorpus;
      expect(live('todos.q1.todo.yaml'), isTrue);
      expect(live('candidates.q1.todo.yaml'), isTrue);
      expect(live('pull-requests.q1.todo.yaml'), isTrue);
      expect(live('todos-suggested.q1.todo.yaml'), isFalse);
      expect(live('todos-archived.q1.todo.yaml'), isFalse);
    });
  });

  group('tolerant read', () {
    const good = '''
# a comment the codec keeps
quest: q1
todos:
  - id: t1_aaaa-one
    title: One
    status: not-started
    extra_key: kept
  - id: t2_aaaa-two
    title: Two
    status: completed
''';

    test('AIBBAS-PRD-1: a good file reads its todos, header and document', () {
      final f = PomTodoFile.parse(
        good,
        path: '/r/_ai/quests/q1/todos.q1.todo.yaml',
      );
      expect(f.ok, isTrue);
      expect(f.problems, isEmpty);
      expect(f.quest, 'q1');
      expect(f.name.kind, PomTodoFileKind.own);
      expect(f.todos.map((t) => t.id), ['t1_aaaa-one', 't2_aaaa-two']);
      expect(f.entryFor('t1_aaaa-one')!.unknownKeys, {'extra_key'});
      expect(f.document, isA<YamlMap>());
      expect((f.document! as YamlMap)['todos'], hasLength(2));
    });

    test('AIBBAS-PRD-2: YAML that does not parse is a parse problem with '
        'its line, and the read does not throw', () {
      final f = PomTodoFile.parse('todos:\n  - id: a\n   bad: [\n', path: 'x');
      expect(f.ok, isFalse);
      expect(f.document, isNull);
      expect(f.file, isNull);
      expect(f.todos, isEmpty);
      expect(f.problems.single.code, 'parse');
      expect(f.problems.single.line, isNotNull);
    });

    test('AIBBAS-PRD-3: an empty file or a list is no mapping', () {
      for (final text in ['', '- a\n- b\n']) {
        final f = PomTodoFile.parse(text, path: 'x');
        expect(f.problems.single.code, 'typeMismatch', reason: text);
        expect(f.problems.single.pointer, '');
        expect(f.document, isNotNull, reason: 'the document is kept');
      }
    });

    test(
      'AIBBAS-PRD-4: a todos that is no list is a typeMismatch at /todos',
      () {
        final f = PomTodoFile.parse('todos: nope\n', path: 'x');
        expect(f.problems.single.code, 'typeMismatch');
        expect(f.problems.single.pointer, '/todos');
        expect(f.problems.single.line, 1);
      },
    );

    test('AIBBAS-PRD-5: a file without todos, or with an empty todos, is '
        'fine', () {
      expect(PomTodoFile.parse('quest: q1\n', path: 'x').ok, isTrue);
      expect(PomTodoFile.parse('quest: q1\ntodos:\n', path: 'x').ok, isTrue);
    });

    test('AIBBAS-PRD-6: a refused todo is a problem at its field and line; '
        'the others read', () {
      const text = '''
todos:
  - id: t1_aaaa-one
    title: One
  - id: t2_aaaa-two
    title: Two
    status: bogus
''';
      final f = PomTodoFile.parse(text, path: 'x');
      expect(f.ok, isFalse);
      expect(f.todos.map((t) => t.id), ['t1_aaaa-one']);
      final problem = f.problems.single;
      expect(problem.code, 'invalid');
      expect(problem.pointer, '/todos/1/status');
      expect(problem.line, 4);
      expect(problem.message, contains('bogus'));
    });

    test('AIBBAS-PRD-7: a todo without an id is required at /todos/<i>/id', () {
      final f = PomTodoFile.parse('todos:\n  - title: no id\n', path: 'x');
      expect(f.problems.single.code, 'required');
      expect(f.problems.single.pointer, '/todos/0/id');
    });

    test('AIBBAS-PRD-8: a file that cannot be read is a read problem', () {
      final f = PomTodoFile.read('/does/not/exist/todos.q9.todo.yaml');
      expect(f.problems.single.code, 'read');
      expect(f.text, '');
      expect(f.quest, 'q9', reason: 'the name still says the quest');
    });

    test('AIBBAS-PRD-9: the quest is the header\'s, else the name\'s, else '
        'the quest folder\'s', () {
      expect(
        PomTodoFile.parse(
          'quest: qa\ntodos:\n',
          path: '/r/quests/qb/x.todo.yaml',
        ).quest,
        'qa',
      );
      expect(
        PomTodoFile.parse(
          'todos:\n',
          path: '/r/quests/qb/todos.qc.todo.yaml',
        ).quest,
        'qc',
      );
      expect(
        PomTodoFile.parse(
          'todos:\n',
          path: '/r/quests/qb/topic.todo.yaml',
        ).quest,
        'qb',
      );
      expect(
        PomTodoFile.parse('todos:\n', path: '/r/topic.todo.yaml').quest,
        isNull,
      );
    });

    test('AIBBAS-PRD-10: read keeps CRLF text as written', () {
      final dir = Directory.systemTemp.createTempSync('pom_prd10_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = p.join(dir.path, 'todos.q1.todo.yaml');
      File(path).writeAsStringSync(
        'todos:\r\n  - id: t1_aaaa-one\r\n    title: One\r\n',
      );
      final f = PomTodoFile.read(path);
      expect(f.ok, isTrue);
      expect(f.text, contains('\r\n'));
      expect(f.todos.single.headline, 'One');
    });
  });
}
