/// Pass 5 of the guard, SCOPE: a bare directory in `scope.files`. Ports
/// `_ai/schemas/test_todo_scope.py`, plus what the port decided (the
/// guard's iteration of a non-list `files`, the order of the findings).
///
/// Test IDs: AIBBAS-TSC-1..12.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_scope.dart';

AiCorpus _corpusOf(Map<String, Object?> data) => AiCorpus(
  root: '/fake',
  files: data.keys.toList()..sort(),
  texts: const {},
  data: data,
  parseErrors: const {},
);

/// A one-file corpus of `(id, status, scope.files)` triples.
AiCorpus _corpus(List<(String, String, List<String>)> todos) => _corpusOf({
  'todos.zom.todo.yaml': <String, Object?>{
    'quest': 'zom',
    'todos': [
      for (final (id, status, files) in todos)
        <String, Object?>{
          'id': id,
          'status': status,
          'scope': {'files': files},
        },
    ],
  },
});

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
  test('AIBBAS-TSC-1: a bare directory is found (bare_directory_is_found)', () {
    final f = checkScope(
      _corpus([
        ('a', 'not-started', ['pkg/test/']),
      ]),
    );
    expect(f, hasLength(1));
    expect(f.single.kind, 'scope-bare-directory');
    expect(f.single.todoId, 'a');
    expect(f.single.field, 'scope.files');
    expect(f.single.target, 'pkg/test/');
  });

  test('AIBBAS-TSC-2: an explicit scope is silent '
      '(explicit_scope_is_silent)', () {
    expect(
      checkScope(
        _corpus([
          ('a', 'not-started', ['pkg/test/a_test.dart']),
        ]),
      ),
      isEmpty,
    );
  });

  test('AIBBAS-TSC-3: a hidden overlap is counted '
      '(hidden_overlap_is_counted)', () {
    final f = checkScope(
      _corpus([
        ('a', 'not-started', ['pkg/test/']),
        ('b', 'not-started', ['pkg/test/b_test.dart']),
        ('c', 'in-progress', ['pkg/test/c_test.dart']),
      ]),
    );
    expect(f, hasLength(1));
    expect(
      f.single.detail,
      contains(
        '2 file(s) other live todos name '
        'explicitly',
      ),
    );
    expect(f.single.detail, contains('b:b_test.dart'));
  });

  test('AIBBAS-TSC-4: a legitimate overlap is silent '
      '(legitimate_overlap_is_silent)', () {
    expect(
      checkScope(
        _corpus([
          ('a', 'not-started', ['pkg/lib/thing.dart']),
          ('b', 'not-started', ['pkg/lib/thing.dart']),
        ]),
      ),
      isEmpty,
    );
  });

  test('AIBBAS-TSC-5: closed todos do not collide '
      '(closed_todos_do_not_collide)', () {
    final f = checkScope(
      _corpus([
        ('a', 'not-started', ['pkg/test/']),
        ('done', 'completed', ['pkg/test/old_test.dart']),
        ('gone', 'cancelled', ['pkg/test/dropped_test.dart']),
      ]),
    );
    expect(f, hasLength(1));
    expect(f.single.detail, contains('No other live todo'));
  });

  test('AIBBAS-TSC-6: a closed todo is not reported '
      '(a_closed_todo_is_not_reported)', () {
    expect(
      checkScope(
        _corpus([
          ('a', 'completed', ['pkg/test/']),
        ]),
      ),
      isEmpty,
    );
  });

  test('AIBBAS-TSC-7: a directory is not a prefix match '
      '(a_directory_is_not_a_prefix_match)', () {
    final f = checkScope(
      _corpus([
        ('a', 'not-started', ['pkg/test/']),
        ('b', 'not-started', ['pkg/testing/x.dart']),
      ]),
    );
    expect(f, hasLength(1));
    expect(f.single.detail, contains('No other live todo'));
  });

  test('AIBBAS-TSC-8: nothing blocks (nothing_blocks)', () {
    final f = checkScope(
      _corpus([
        ('a', 'not-started', ['pkg/test/']),
      ]),
    );
    expect(f, isNotEmpty);
    expect(scopeBlocking(f), isEmpty);
    expect(summarizeScope(f), {'scope-bare-directory': 1});
  });

  test('AIBBAS-TSC-9: the real corpus is read and every finding is a '
      'bare directory of a named todo (the_corpus_is_read)', () {
    final corpus = corpusOnDisk(_tomRoot());
    expect(corpus.files, isNotEmpty);
    expect(corpus.data.length, greaterThanOrEqualTo(10));
    for (final f in checkScope(corpus)) {
      expect(f.kind, 'scope-bare-directory');
      expect(f.todoId, isNotEmpty);
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('AIBBAS-TSC-10: more than three hidden files are summarised; entries '
      'are stripped; the same owner and file count once', () {
    final f = checkScope(
      _corpus([
        ('a', 'not-started', ['  pkg/test/ ']),
        ('b', 'not-started', ['pkg/test/1.dart', 'pkg/test/1.dart']),
        ('c', 'not-started', ['pkg/test/2.dart']),
        ('d', 'not-started', ['pkg/test/3.dart']),
        ('e', 'not-started', ['pkg/test/4.dart']),
      ]),
    );
    expect(f.single.target, 'pkg/test/');
    expect(f.single.detail, contains('4 file(s)'));
    expect(f.single.detail, contains('b:1.dart, c:2.dart, d:3.dart (+1 more)'));
  });

  test('AIBBAS-TSC-11: as the guard iterates it, a string `files` is its '
      'characters and a mapping its keys; anything else names nothing', () {
    final f = checkScope(
      _corpusOf({
        'x.todo.yaml': <String, Object?>{
          'todos': [
            <String, Object?>{
              'id': 's',
              'scope': {'files': 'q/x'},
            },
            <String, Object?>{
              'id': 'm',
              'scope': {
                'files': {'lib/': 1},
              },
            },
            <String, Object?>{
              'id': 'n',
              'scope': {'files': 5},
            },
          ],
        },
      }),
    );
    expect(
      [for (final x in f) (x.todoId, x.target)],
      [('m', 'lib/'), ('s', '/')],
    );
  });

  test('AIBBAS-TSC-12: findings are sorted by file, todo and directory; the '
      'rule is a constant warning rule that never caches', () {
    final f = checkScope(
      _corpusOf({
        'b.todo.yaml': <String, Object?>{
          'todos': [
            <String, Object?>{
              'id': 'z',
              'scope': {
                'files': ['y/', 'x/'],
              },
            },
            <String, Object?>{
              'id': 'a',
              'scope': {
                'files': ['w/'],
              },
            },
          ],
        },
        'a.todo.yaml': <String, Object?>{
          'todos': [
            <String, Object?>{
              'id': 'q',
              'scope': {
                'files': ['v/'],
              },
            },
          ],
        },
      }),
    );
    expect(
      [for (final x in f) '${x.path} ${x.todoId} ${x.target}'],
      [
        'a.todo.yaml q v/',
        'b.todo.yaml a w/',
        'b.todo.yaml z x/',
        'b.todo.yaml z y/',
      ],
    );
    const rule = AiScopeRule();
    expect(rule.id, 'ai.scope');
    expect(rule.inputs.deterministic, isFalse);
  });
}
