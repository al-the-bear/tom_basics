/// The POM's todo file names and its tolerant read of one file
/// (decision DP-part-dart-models-2).
///
/// Test IDs: AIBBAS-PTN-1..4, AIBBAS-PRD-1..16.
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

    test('AIBBAS-PRD-11: a file that is not UTF-8 is an encoding problem, '
        'never a document with replacement characters', () {
      final dir = Directory.systemTemp.createTempSync('pom_prd11_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = p.join(dir.path, 'todos.q1.todo.yaml');
      File(path).writeAsBytesSync([
        ...'todos:\n  - id: a\n    title: '.codeUnits,
        0xff,
        0xfe,
        10,
      ]);
      final f = PomTodoFile.read(path);
      expect(f.problems.single.code, 'encoding');
      expect(f.problems.single.message, startsWith('not UTF-8 ('));
      expect(f.textRead, isFalse);
      expect(f.parseError!.message, '$path: ${f.problems.single.message}');
      expect(f.parseError!.duplicateKey, isFalse);
    });

    test('AIBBAS-PRD-12: parseError says it as the guard\'s strict reader '
        'does: <path>: <message>, the line, a duplicate key marked', () {
      final bad = PomTodoFile.parse(
        'todos:\n  - id: a\n   bad: [\n',
        path: 'q/x.todo.yaml',
      );
      final error = bad.parseError!;
      expect(error.message, startsWith('q/x.todo.yaml: '));
      expect(error.line, bad.problems.single.line);
      expect(error.duplicateKey, isFalse);
      final dup = PomTodoFile.parse(
        'todos:\n  - id: a\n    title: x\n    title: y\n',
        path: 'd.todo.yaml',
      );
      expect(dup.parseError!.duplicateKey, isTrue);
      expect(dup.parseError!.line, 4);
      expect(
        PomTodoFile.parse('todos: nope\n', path: 'x').parseError,
        isNull,
        reason: 'a shape problem is no parse error: the schema reports it',
      );
    });

    test('AIBBAS-PRD-13: the parse error equals what parseTodoYaml throws', () {
      const text = 'todos:\n  - id: a\n   bad: [\n';
      try {
        parseTodoYaml(text, origin: 'o.todo.yaml');
        fail('parses');
      } on TodoParseError catch (e) {
        final mine = PomTodoFile.parse(text, path: 'o.todo.yaml').parseError!;
        expect(mine.message, e.message);
        expect(mine.line, e.line);
      }
    });

    test('AIBBAS-PRD-14: plain reads YAML 1.1\'s boolean words as the guard '
        'does; rawTodos keeps what package:yaml gives', () {
      final f = PomTodoFile.parse(
        'todos:\n  - id: a\n    title: x\n    user_action: yes\n  - plain\n',
        path: 'x',
      );
      final plain = f.plain! as Map;
      expect((plain['todos'] as List).first['user_action'], isTrue);
      expect(f.rawTodos.single['user_action'], 'yes');
      expect(f.rawTodos, hasLength(1), reason: 'only the map entries');
      expect(PomTodoFile.parse('- a\n', path: 'x').rawTodos, isEmpty);
      expect(PomTodoFile.parse('todos: [\n', path: 'x').plain, isNull);
    });

    test('AIBBAS-PRD-15: AiCorpus.fromTexts reads through the POM: data, and '
        'parse errors keyed by path', () {
      final corpus = AiCorpus.fromTexts('/r', {
        'q/b.todo.yaml': 'todos:\n  - id: b\n    title: B\n    done: on\n',
        'q/a.todo.yaml': 'todos: [\n',
      });
      expect(corpus.files, ['q/a.todo.yaml', 'q/b.todo.yaml']);
      expect(corpus.parseErrors.keys, ['q/a.todo.yaml']);
      expect(
        corpus.parseErrors['q/a.todo.yaml']!.message,
        startsWith('q/a.todo.yaml: '),
      );
      expect(todosOf(corpus.data['q/b.todo.yaml']).single['done'], isTrue);
    });

    test('AIBBAS-PRD-16: AiCorpus.onDisk walks with the POM and keeps the text '
        'of a file that does not parse, not of one that is not UTF-8', () {
      final root = Directory.systemTemp
          .createTempSync('pom_prd16_')
          .resolveSymbolicLinksSync();
      addTearDown(() => Directory(root).deleteSync(recursive: true));
      void write(String rel, List<int> bytes) => File(p.join(root, rel))
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(bytes);
      write(
        '_ai/quests/q/todos.q.todo.yaml',
        'todos:\n  - id: a\n    title: A\n'.codeUnits,
      );
      write('_ai/quests/q/broken.todo.yaml', 'todos: [\n'.codeUnits);
      write('_ai/quests/q/bytes.todo.yaml', [0xff, 10]);
      write('code/pkg/test/fixture.todo.yaml', 'todos: [\n'.codeUnits);
      final corpus = AiCorpus.onDisk(root);
      expect(corpus.files, [
        '_ai/quests/q/broken.todo.yaml',
        '_ai/quests/q/bytes.todo.yaml',
        '_ai/quests/q/todos.q.todo.yaml',
      ]);
      expect(corpus.parseErrors.keys.toSet(), {
        '_ai/quests/q/broken.todo.yaml',
        '_ai/quests/q/bytes.todo.yaml',
      });
      expect(corpus.texts.keys.toSet(), {
        '_ai/quests/q/broken.todo.yaml',
        '_ai/quests/q/todos.q.todo.yaml',
      });
      expect(corpus.data.keys, ['_ai/quests/q/todos.q.todo.yaml']);
    });
  });
}
