/// Pass 9 of the guard, BLOCKING: `blocking` is the reverse of
/// `blocked_by`. Ports `_ai/schemas/test_todo_blocking.py`, plus what the
/// port decided (the scope of a path, a later file of one scope winning).
///
/// Test IDs: AIBBAS-TBK-1..11.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_blocking.dart';

const _root = '/w';
const _qa = '_ai/quests/qa/todos.qa.todo.yaml';
const _qaArch = '_ai/quests/qa/todos-archived.qa.todo.yaml';
const _qb = '_ai/quests/qb/todos.qb.todo.yaml';
const _ws = 'workspace.todo.yaml';

Map<String, Object?> _todos(List<Map<String, Object?>> items) => {
  'todos': items,
};

AiCorpus _corpus(Map<String, Object?> data) => AiCorpus(
  root: _root,
  files: data.keys.toList()..sort(),
  texts: const {},
  data: data,
  parseErrors: const {},
);

List<(String, String?)> _kt(List<AiFinding> fs) => [
  for (final f in fs) (f.kind, f.target),
];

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
  test('AIBBAS-TBK-1: matching ends are clean (matching_ends_are_clean)', () {
    final r = checkBlocking(
      _corpus({
        _qa: _todos([
          {
            'id': 'b',
            'blocking': ['w', 'qb/far'],
          },
          {
            'id': 'w',
            'blocked_by': ['b'],
          },
        ]),
        _qb: _todos([
          {
            'id': 'far',
            'blocked_by': ['qa/b'],
          },
        ]),
      }),
    );
    expect(r.findings, isEmpty, reason: '${r.findings}');
    expect(r.unmigrated, 0);
  });

  test('AIBBAS-TBK-2: a stale entry is reported, and blocks '
      '(a_stale_entry_is_reported)', () {
    final r = checkBlocking(
      _corpus({
        _qa: _todos([
          {
            'id': 'b',
            'blocking': ['gone'],
          },
          {'id': 'w'},
        ]),
      }),
    );
    expect(_kt(r.findings), [('blocking-stale', 'gone')]);
    expect(blockingBlocking(r.findings), r.findings);
  });

  test('AIBBAS-TBK-3: a missing entry is reported '
      '(a_missing_entry_is_reported)', () {
    final r = checkBlocking(
      _corpus({
        _qa: _todos([
          {
            'id': 'b',
            'blocking': ['w'],
          },
          {
            'id': 'w',
            'blocked_by': ['b'],
          },
          {
            'id': 'v',
            'blocked_by': ['b'],
          },
        ]),
      }),
    );
    expect(_kt(r.findings), [('blocking-missing', 'v')]);
  });

  test('AIBBAS-TBK-4: a todo without the field is reported and counted '
      '(a_todo_without_the_field_is_reported)', () {
    final r = checkBlocking(
      _corpus({
        _qa: _todos([
          {'id': 'b'},
          {
            'id': 'w',
            'blocked_by': ['b'],
          },
        ]),
      }),
    );
    expect(_kt(r.findings), [('blocking-missing', 'w')]);
    expect(r.unmigrated, 1);
  });

  test('AIBBAS-TBK-5: terminal files are not live '
      '(terminal_files_are_not_live)', () {
    final r = checkBlocking(
      _corpus({
        _qa: _todos([
          {'id': 'b'},
        ]),
        _qaArch: _todos([
          {
            'id': 'w',
            'blocked_by': ['b'],
            'blocking': ['x'],
          },
        ]),
      }),
    );
    expect(r.findings, isEmpty);
    expect(r.unmigrated, 0);
  });

  test('AIBBAS-TBK-6: suggestion files are not live '
      '(suggestion_files_are_not_live)', () {
    final r = checkBlocking(
      _corpus({
        _qa: _todos([
          {'id': 'b'},
        ]),
        '_ai/quests/qa/todos-suggested.qa.todo.yaml': _todos([
          {
            'id': 's',
            'blocked_by': ['b'],
            'blocking': ['x'],
          },
        ]),
      }),
    );
    expect(r.findings, isEmpty);
    expect(r.unmigrated, 0);
  });

  test('AIBBAS-TBK-7: a workspace file is its own scope '
      '(a_workspace_file_is_its_own_scope)', () {
    final r = checkBlocking(
      _corpus({
        _ws: _todos([
          {
            'id': 'b',
            'blocking': ['w'],
          },
          {
            'id': 'w',
            'blocked_by': ['b'],
          },
        ]),
        _qa: _todos([
          {'id': 'b', 'blocking': <Object?>[]},
        ]),
      }),
    );
    expect(r.findings, isEmpty, reason: '${r.findings}');
  });

  test('AIBBAS-TBK-8: the real corpus is read and every finding names a '
      'live file (the_real_corpus_is_read)', () {
    final corpus = corpusOnDisk(_tomRoot());
    expect(corpus.data.length, greaterThan(20));
    for (final f in checkBlocking(corpus).findings) {
      final first = p.basename(f.path!).split('.').first;
      expect(
        first.endsWith('-archived') || first.endsWith('-deleted'),
        isFalse,
      );
    }
  }, timeout: const Timeout(Duration(minutes: 10)));

  test('AIBBAS-TBK-9: only a file directly in _ai/quests/<quest>/ is the '
      'quest\'s scope; a qualified ref from a workspace file names it', () {
    expect(blockingScopeOf('/w/_ai/quests/qa/x.todo.yaml', '_ai/quests/qa/x'), (
      'quest:qa',
      'qa',
    ));
    expect(blockingScopeOf('/w/_ai/quests/qa/sub/x.todo.yaml', 'r'), (
      'file:r',
      null,
    ));
    expect(blockingScopeOf('/w/quests/qa/x.todo.yaml', 'r'), ('file:r', null));
    // A workspace todo names a quest todo, but cannot be named back: the
    // quest todo's blocking expects nothing.
    final r = checkBlocking(
      _corpus({
        _ws: _todos([
          {
            'id': 'w',
            'blocked_by': ['qa/b'],
          },
        ]),
        _qa: _todos([
          {'id': 'b', 'blocking': <Object?>[]},
        ]),
      }),
    );
    expect(r.findings, isEmpty);
  });

  test('AIBBAS-TBK-10: refs are trimmed; empty, over-qualified and '
      'non-string entries name nothing', () {
    expect(resolveBlockingRef(' b ', 'quest:qa'), ('quest:qa', 'b'));
    expect(resolveBlockingRef('qb/x', 'quest:qa'), ('quest:qb', 'x'));
    expect(resolveBlockingRef('  ', 'quest:qa'), isNull);
    expect(resolveBlockingRef('a/b/c', 'quest:qa'), isNull);
    expect(resolveBlockingRef('/b', 'quest:qa'), isNull);
    final r = checkBlocking(
      _corpus({
        _qa: _todos([
          {'id': 'b', 'blocking': <Object?>[]},
          {
            'id': 'w',
            'blocked_by': [5, '', 'qa/b/c'],
          },
        ]),
      }),
    );
    expect(r.findings, isEmpty);
  });

  test('AIBBAS-TBK-11: the rule is a constant error rule of the ai scope '
      'that never caches', () {
    const rule = AiBlockingRule();
    expect(rule.id, 'ai.blocking');
    expect(rule.inputs.deterministic, isFalse);
    expect(rule.target.repositoryKinds, {'ai'});
  });
}
