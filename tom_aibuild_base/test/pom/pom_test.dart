/// The POM's todo corpus (every todo file kind, lookups, reference entries),
/// its writes through `tom_todo_model`'s codec (atomic write, re-read check,
/// refused when the todo changed) and the `blocking` sync across quests.
///
/// Test IDs: AIBBAS-PCR-1..7, AIBBAS-PWR-1..14, AIBBAS-PBK-1..6.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/pom.dart';

late Directory tmp;
late String ai;

String _q(String quest, [String? file]) =>
    p.join(ai, 'quests', quest, file ?? 'todos.$quest.todo.yaml');

void _write(String path, String text) {
  File(path)
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);
}

String _read(String path) => File(path).readAsStringSync();

String _file(String quest, List<String> todos) =>
    'quest: $quest\ntodos:\n${todos.join()}';

String _todo(String id, {String status = 'not-started', String extra = ''}) =>
    '  - id: $id\n    title: Todo $id\n    status: $status\n$extra';

Pom _pom({String? host}) => Pom(aiFolder: ai, host: host, root: tmp.path);

void main() {
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('pom_test_');
    ai = p.join(tmp.path, '_ai');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  group('corpus', () {
    setUp(() {
      _write(
        _q('q1'),
        _file('q1', [_todo('a1_aaaa-one'), _todo('a2_aaaa-two')]),
      );
      _write(
        _q('q1', 'topic.todo.yaml'),
        _file('q1', [_todo('t1_aaaa-topic')]),
      );
      _write(
        _q('q1', 'todos-archived.q1.todo.yaml'),
        _file('q1', [_todo('z1_aaaa-old', status: 'completed')]),
      );
      _write(
        _q('q1', 'todos-deleted.q1.todo.yaml'),
        _file('q1', [_todo('a1_aaaa-one', status: 'cancelled')]),
      );
      _write(
        _q('q1', 'todos-suggested.q1.todo.yaml'),
        _file('q1', [_todo('s1_aaaa-sugg')]),
      );
      _write(
        _q('q1', 'candidates.q1.todo.yaml'),
        _file('q1', [_todo('c1_aaaa-cand')]),
      );
      _write(
        _q('q1', 'issues.prod.q1.todo.yaml'),
        _file('q1', [_todo('i1_aaaa-issue')]),
      );
      _write(
        p.join(
          ai,
          'quests',
          'q1',
          'history',
          'mbp',
          'sessions',
          's1',
          'session-todos.todo.yaml',
        ),
        'todos:\n  - id: wt-1\n    title: step\n',
      );
      _write(
        _q('q2'),
        _file('q2', [
          _todo('b1_aaaa-other'),
          '  - id: a1_aaaa-one\n    ref: q1/a1_aaaa-one\n',
        ]),
      );
      _write(_q('q3'), 'todos: [broken\n');
      _write(
        p.join(tmp.path, 'ws', 'workspace.todo.yaml'),
        'todos:\n  - id: w1_aaaa-ws\n    title: ws\n',
      );
    });

    test('AIBBAS-PCR-1: a quest\'s live files by default, each kind on its '
        'own reader', () {
      final pom = _pom(host: 'mbp');
      List<String> ids(PomTodoCorpus c) => c.hits.map((h) => h.id).toList();
      expect(ids(pom.readQuestTodos('q1')), [
        'c1_aaaa-cand',
        'i1_aaaa-issue',
        's1_aaaa-sugg',
        'a1_aaaa-one',
        'a2_aaaa-two',
        't1_aaaa-topic',
      ]);
      expect(ids(pom.readArchivedTodos('q1')), ['z1_aaaa-old']);
      expect(ids(pom.readDeletedTodos('q1')), ['a1_aaaa-one']);
      expect(ids(pom.readSuggestedTodos('q1')), ['s1_aaaa-sugg']);
      expect(ids(pom.readCandidates('q1')), ['c1_aaaa-cand']);
      expect(ids(pom.readIssueItems('q1')), ['i1_aaaa-issue']);
      expect(ids(pom.readSessionTodos('q1')), ['wt-1']);
      expect(pom.readWorkspaceTodos('ws').todos.single.id, 'w1_aaaa-ws');
      expect(pom.readIssueItems('q1').files.single.name.product, 'prod');
    });

    test('AIBBAS-PCR-2: session todos need the host', () {
      expect(_pom().readSessionTodos('q1').files, isEmpty);
      expect(_pom(host: 'other').readSessionTodos('q1').files, isEmpty);
    });

    test('AIBBAS-PCR-3: a broken file is in the corpus with its problem; the '
        'load never throws', () {
      final corpus = _pom().readAllTodos();
      expect(
        corpus.files.map((f) => p.basename(f.path)),
        contains('todos.q3.todo.yaml'),
      );
      final broken = corpus.problems.where(
        (x) => x.path.endsWith('todos.q3.todo.yaml'),
      );
      expect(broken.single.code, 'parse');
      expect(corpus.problems, hasLength(1));
    });

    test('AIBBAS-PCR-4: find takes a live file before the siblings', () {
      final corpus = _pom().readQuestTodos(
        'q1',
        siblings: PomTodoSibling.values.toSet(),
      );
      expect(
        corpus.find('q1', 'a1_aaaa-one')!.file.name.sibling,
        PomTodoSibling.live,
      );
      expect(
        corpus.find('q1', 'z1_aaaa-old')!.file.name.kind,
        PomTodoFileKind.archived,
      );
      expect(corpus.find('q1', 'nope'), isNull);
    });

    test('AIBBAS-PCR-5: a reference entry resolves to its record across '
        'quests', () {
      final corpus = _pom().readAllTodos();
      final pointer = corpus.lookup('q2/a1_aaaa-one')!;
      expect(pointer.ref, 'q1/a1_aaaa-one');
      expect(corpus.resolve(pointer)!.item!.headline, 'Todo a1_aaaa-one');
    });

    test('AIBBAS-PCR-6: a pointer chain that loops, or a missing record, '
        'resolves to null', () {
      _write(
        _q('q4'),
        'todos:\n  - id: x1_aaaa-x\n    ref: q5/x1_aaaa-x\n  - id: x3_aaaa-z\n    ref: q9/x3_aaaa-z\n',
      );
      _write(_q('q5'), 'todos:\n  - id: x1_aaaa-x\n    ref: q4/x1_aaaa-x\n');
      final corpus = _pom().readAllTodos();
      expect(corpus.resolve(corpus.find('q4', 'x1_aaaa-x')!), isNull);
      expect(corpus.resolve(corpus.find('q4', 'x3_aaaa-z')!), isNull);
    });

    test('AIBBAS-PCR-7: a linked _ai names the same files as the real one', () {
      final link = Link(p.join(tmp.path, 'mount'))..createSync(ai);
      final viaLink = Pom(aiFolder: link.path);
      expect(viaLink.aiFolder, Directory(ai).resolveSymbolicLinksSync());
      expect(
        viaLink
            .readTodoFile(
              p.join(link.path, 'quests', 'q1', 'todos.q1.todo.yaml'),
            )
            .path,
        File(_q('q1')).resolveSymbolicLinksSync(),
      );
      expect(viaLink.readTodoFile('quests/q1/todos.q1.todo.yaml').quest, 'q1');
    });
  });

  group('writes', () {
    const commented = '''
# yaml-language-server: \$schema=../../schemas/todo.schema.json
quest: q1
todos:
  # the first todo
  - id: a1_aaaa-one
    title: One   # inline
    status: not-started
    unknown_key: stays
  - id: a2_aaaa-two
    title: Two
    status: completed
''';

    setUp(() => _write(_q('q1'), commented));

    test('AIBBAS-PWR-1: an update rewrites only the changed key\'s line', () {
      final r = _pom().updateTodo(_q('q1'), 'a1_aaaa-one', {
        'status': 'in-progress',
      });
      expect(r.ok, isTrue, reason: r.error);
      expect(
        _read(_q('q1')),
        commented.replaceFirst('status: not-started', 'status: in-progress'),
      );
      expect(r.before!['status'], 'not-started');
      expect(r.after!['status'], 'in-progress');
      expect(r.files.single.path, File(_q('q1')).resolveSymbolicLinksSync());
    });

    test(
      'AIBBAS-PWR-2: null removes a key; unknown keys and comments stay',
      () {
        final r = _pom().updateTodo(_q('q1'), 'a2_aaaa-two', {'status': null});
        expect(r.ok, isTrue, reason: r.error);
        final text = _read(_q('q1'));
        expect(text, isNot(contains('status: completed')));
        expect(text, contains('unknown_key: stays'));
        expect(text, contains('# the first todo'));
        expect(text, contains('title: One   # inline'));
      },
    );

    test('AIBBAS-PWR-3: refused when the todo changed since it was read', () {
      final pom = _pom();
      final read = pom
          .readTodoFile(_q('q1'))
          .entryFor('a1_aaaa-one')!
          .item!
          .toMap();
      expect(
        pom.updateTodo(_q('q1'), 'a1_aaaa-one', {
          'title': 'X',
        }, expected: read).ok,
        isTrue,
      );
      final again = pom.updateTodo(_q('q1'), 'a1_aaaa-one', {
        'title': 'Y',
      }, expected: read);
      expect(again.ok, isFalse);
      expect(again.code, 'changed');
      expect(_read(_q('q1')), contains('title: X'));
    });

    test('AIBBAS-PWR-4: a change the item model refuses writes nothing', () {
      final r = _pom().updateTodo(_q('q1'), 'a1_aaaa-one', {'status': 'bogus'});
      expect(r.code, 'invalid');
      expect(_read(_q('q1')), commented);
    });

    test('AIBBAS-PWR-5: a missing todo or file is notFound', () {
      expect(
        _pom().updateTodo(_q('q1'), 'zz_aaaa-no', {'title': 'x'}).code,
        'notFound',
      );
      expect(
        _pom().updateTodo(_q('q9'), 'zz_aaaa-no', {'title': 'x'}).code,
        'notFound',
      );
    });

    test('AIBBAS-PWR-6: an unchanged update writes nothing', () {
      final r = _pom().updateTodo(_q('q1'), 'a1_aaaa-one', {
        'status': 'not-started',
      });
      expect(r.ok, isTrue);
      expect(r.files, isEmpty);
    });

    test('AIBBAS-PWR-7: addNote appends a dated paragraph', () {
      final pom = _pom();
      expect(
        pom.addNote(_q('q1'), 'a1_aaaa-one', '2026-12-31', 'first').ok,
        isTrue,
      );
      expect(
        pom.addNote(_q('q1'), 'a1_aaaa-one', '2026-12-31', 'second').ok,
        isTrue,
      );
      final notes = pom
          .readTodoFile(_q('q1'))
          .entryFor('a1_aaaa-one')!
          .item!
          .notes;
      expect(notes, '2026-12-31: first\n\n2026-12-31: second');
    });

    test('AIBBAS-PWR-8: createTodo appends, checks the id against every file '
        'of the quest, writes filed_by', () {
      _write(
        _q('q1', 'todos-archived.q1.todo.yaml'),
        _file('q1', [_todo('old_aaaa-gone', status: 'completed')]),
      );
      final pom = _pom();
      final made = pom.createTodo(
        _q('q1'),
        {'id': 'new1_aaaa-new', 'title': 'New'},
        filedBy: {'quest': 'q1', 'run': 'ak_b'},
      );
      expect(made.ok, isTrue, reason: made.error);
      final entry = pom.readTodoFile(_q('q1')).entryFor('new1_aaaa-new')!;
      expect(entry.index, 2);
      expect(entry.raw['filed_by'], {'quest': 'q1', 'run': 'ak_b'});
      expect(
        pom.createTodo(_q('q1'), {'id': 'old_aaaa-gone', 'title': 'x'}).code,
        'idTaken',
      );
      expect(
        pom.createTodo(_q('q1'), {'id': 'new1_aaaa-new', 'title': 'x'}).code,
        'idTaken',
      );
      expect(
        pom.createTodo(_q('q1'), {'id': 'Bad Id', 'title': 'x'}).code,
        'idInvalid',
      );
      expect(
        pom
            .createTodo(
              _q('q1'),
              {'id': 'x1_aaaa-ok', 'title': 'x'},
              committedIds: ['x1_aaaa-ok'],
            )
            .code,
        'idTaken',
      );
    });

    test('AIBBAS-PWR-9: createTodo makes a missing file with its quest', () {
      final r = _pom().createTodo(_q('q5'), {
        'id': 'f1_aaaa-first',
        'title': 'F',
      }, quest: 'q5');
      expect(r.ok, isTrue, reason: r.error);
      expect(_read(_q('q5')), startsWith('quest: q5\ntodos:\n'));
    });

    test('AIBBAS-PWR-10: moveProcess sets the position, and with at records '
        'the move', () {
      _write(_q('q1'), '''
todos:
  - id: a1_aaaa-one
    title: One
    processes:
      - process: tom_specs
        run: r1
        position: phase1/step1
''');
      final pom = _pom();
      final r = pom.moveProcess(
        _q('q1'),
        'a1_aaaa-one',
        'tom_specs',
        'phase1/step2',
        at: '2026-12-31',
        by: 'agent',
      );
      expect(r.ok, isTrue, reason: r.error);
      final item = pom.readTodoFile(_q('q1')).entryFor('a1_aaaa-one')!.item!;
      final entry = pomProcessOf(item, 'tom_specs')!;
      expect(entry.position, 'phase1/step2');
      expect(entry.history.single.position, 'phase1/step2');
      expect(entry.history.single.by, 'agent');
      expect(
        pom.moveProcess(_q('q1'), 'a1_aaaa-one', 'other', 'x').code,
        'notFound',
      );
    });

    test('AIBBAS-PWR-11: setFileKey edits a file key; todos is refused', () {
      final pom = _pom();
      expect(pom.setFileKey(_q('q1'), 'updated', '2026-12-31').ok, isTrue);
      expect(pom.readTodoFile(_q('q1')).file!.header['updated'], '2026-12-31');
      expect(pom.setFileKey(_q('q1'), 'todos', 'x').code, 'refused');
    });

    test('AIBBAS-PWR-12: archive moves a completed todo to the stamped sibling '
        'and journals its decisions; deleting a completed todo is refused', () {
      _write(_q('q1'), '''
quest: q1
todos:
  - id: a1_aaaa-one
    title: One
    status: not-started
  - id: a2_aaaa-two
    title: Two
    status: completed
    decisions:
      - summary: Which way
        decision_needed: (a) or (b)
        decision: (a)
''');
      final pom = _pom();
      final now = DateTime.utc(2026, 12, 31, 10);
      final archived = pom.archiveTodo(_q('q1'), 'a2_aaaa-two', now: now);
      expect(archived.ok, isTrue, reason: archived.error);
      expect(pom.readTodoFile(_q('q1')).entryFor('a2_aaaa-two'), isNull);
      final sibling = pom.readArchivedTodos('q1').files.single;
      expect(sibling.entryFor('a2_aaaa-two')!.raw['archived'], '2026-12-31');
      expect(File(_q('q1', 'decisions.q1.md')).existsSync(), isTrue);
      expect(_read(_q('q1', 'decisions.q1.md')), contains('Which way'));
      expect(pom.archiveTodo(_q('q1'), 'a1_aaaa-one').code, 'refused');
      final deleted = pom.deleteTodo(_q('q1'), 'a1_aaaa-one', now: now);
      expect(deleted.ok, isTrue, reason: deleted.error);
      expect(pom.readDeletedTodos('q1').todos.single.id, 'a1_aaaa-one');
    });

    test('AIBBAS-PWR-13: a write through a link replaces the file, not the '
        'link', () {
      final real = _q('q1');
      final link = Link(p.join(tmp.path, 'linked.todo.yaml'))..createSync(real);
      Pom.writeFileAtomic(link.path, 'todos:\n');
      expect(FileSystemEntity.isLinkSync(link.path), isTrue);
      expect(_read(real), 'todos:\n');
    });

    test('AIBBAS-PWR-14: an atomic write leaves no temporary file', () {
      Pom.writeFileAtomic(_q('q1'), 'todos:\n');
      expect(
        Directory(
          p.dirname(_q('q1')),
        ).listSync().map((e) => p.basename(e.path)),
        ['todos.q1.todo.yaml'],
      );
    });
  });

  group('blocking', () {
    test('AIBBAS-PBK-1: adding a blocked_by writes the blocker\'s blocking, '
        'right after its blocked_by place', () {
      _write(
        _q('q1'),
        _file('q1', [_todo('a1_aaaa-one'), _todo('a2_aaaa-two')]),
      );
      final r = _pom().addBlockedBy(_q('q1'), 'a2_aaaa-two', 'a1_aaaa-one');
      expect(r.ok, isTrue, reason: r.error);
      expect(r.blocking.single.id, 'a1_aaaa-one');
      expect(r.blocking.single.blocking, ['a2_aaaa-two']);
      expect(r.files, hasLength(1), reason: 'one file, once');
      final f = _pom().readTodoFile(_q('q1'));
      expect(f.entryFor('a1_aaaa-one')!.item!.blocking, ['a2_aaaa-two']);
      expect(f.entryFor('a2_aaaa-two')!.item!.blockedBy, ['a1_aaaa-one']);
    });

    test('AIBBAS-PBK-2: across quests the blocker is named <quest>/<id>', () {
      _write(_q('q1'), _file('q1', [_todo('a1_aaaa-one')]));
      _write(_q('q2'), _file('q2', [_todo('b1_aaaa-two')]));
      final r = _pom().addBlockedBy(_q('q2'), 'b1_aaaa-two', 'q1/a1_aaaa-one');
      expect(r.ok, isTrue, reason: r.error);
      expect(
        _pom().readTodoFile(_q('q1')).entryFor('a1_aaaa-one')!.item!.blocking,
        ['q2/b1_aaaa-two'],
      );
      expect(r.files.map((f) => p.basename(f.path)), [
        'todos.q2.todo.yaml',
        'todos.q1.todo.yaml',
      ]);
    });

    test('AIBBAS-PBK-3: removing the blocked_by removes the blocking', () {
      _write(
        _q('q1'),
        _file('q1', [_todo('a1_aaaa-one'), _todo('a2_aaaa-two')]),
      );
      final pom = _pom();
      pom.addBlockedBy(_q('q1'), 'a2_aaaa-two', 'a1_aaaa-one');
      final r = pom.updateTodo(_q('q1'), 'a2_aaaa-two', {'blocked_by': null});
      expect(r.ok, isTrue, reason: r.error);
      expect(
        pom.readTodoFile(_q('q1')).entryFor('a1_aaaa-one')!.item!.blocking,
        isEmpty,
      );
      expect(_read(_q('q1')), isNot(contains('blocking')));
    });

    test('AIBBAS-PBK-4: the expected list is sorted, without repeats, and '
        'leaves out the suggestions and siblings', () {
      _write(
        _q('q1'),
        _file('q1', [
          _todo('a1_aaaa-one'),
          _todo('a3_aaaa-c', extra: '    blocked_by: [a1_aaaa-one]\n'),
          _todo(
            'a2_aaaa-b',
            extra: '    blocked_by: [a1_aaaa-one, a1_aaaa-one]\n',
          ),
        ]),
      );
      _write(
        _q('q1', 'todos-suggested.q1.todo.yaml'),
        _file('q1', [
          _todo('s1_aaaa-s', extra: '    blocked_by: [a1_aaaa-one]\n'),
        ]),
      );
      _write(
        _q('q1', 'todos-archived.q1.todo.yaml'),
        _file('q1', [
          _todo(
            'z1_aaaa-z',
            status: 'completed',
            extra: '    blocked_by: [a1_aaaa-one]\n',
          ),
        ]),
      );
      final r = _pom().updateTodo(_q('q1'), 'a1_aaaa-one', {
        'title': 'touched',
      });
      expect(r.ok, isTrue, reason: r.error);
      expect(
        _pom().readTodoFile(_q('q1')).entryFor('a1_aaaa-one')!.item!.blocking,
        ['a2_aaaa-b', 'a3_aaaa-c'],
      );
    });

    test(
      'AIBBAS-PBK-5: a todo in a file scope is not named from another quest',
      () {
        final relations = pomRelationsOfText(
          ai,
          p.join(tmp.path, 'ws', 'workspace.todo.yaml'),
          'todos:\n  - id: w1_aaaa-w\n    title: w\n    blocked_by: [q1/a1_aaaa-one]\n',
        );
        expect(relations.single.scopeKey, startsWith('file:'));
        expect(pomBlockingRefFor(relations.single, 'quest:q1'), isNull);
        expect(
          pomExpectedBlocking(
            const PomTodoAddress('quest:q1', 'a1_aaaa-one'),
            relations,
          ),
          isEmpty,
        );
      },
    );

    test(
      'AIBBAS-PBK-6: the cache parses a file again only when it changed',
      () {
        _write(_q('q1'), _file('q1', [_todo('a1_aaaa-one')]));
        final cache = PomBlockingCache();
        final first = cache.recordsOf(ai, _q('q1'));
        expect(identical(cache.recordsOf(ai, _q('q1')), first), isTrue);
        _write(
          _q('q1'),
          _file('q1', [_todo('a1_aaaa-one'), _todo('a2_aaaa-two')]),
        );
        expect(cache.recordsOf(ai, _q('q1')), hasLength(2));
        cache.forget(_q('q1'));
        expect(cache.size, 0);
      },
    );
  });
}
