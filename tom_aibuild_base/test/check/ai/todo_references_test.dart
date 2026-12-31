/// Tests of pass 2, references (`ai.references`), ported from
/// `_ai/schemas/test_todo_references.py` (TRF-1..32) and the engine cases
/// `engine_qualified_refs`, `engine_stale_exemption`,
/// `engine_partial_view_judges_nothing` and `engine_cross_quest_remedy` of
/// `_ai/schemas/test_todo_schema_guard.py` (TRF-33..36), plus the port's own
/// decisions (TRF-37..42).
///
/// Test IDs: AIBBAS-TRF-1..43.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rule.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_references.dart';
import 'package:tom_aibuild_base/src/check/snapshot.dart';

late Directory tmp;

/// A corpus of parsed [data] (path -> file mapping), rooted at the fixture.
AiCorpus corpusOf(Map<String, Object?> data) => AiCorpus(
  root: tmp.path,
  files: data.keys.toList()..sort(),
  texts: const {},
  data: data,
  parseErrors: const {},
);

/// A one-file corpus of `(id, fields)` todos (`corpus` of the Python).
Map<String, Object?> one(
  String quest,
  List<(String, Map<String, Object?>)> todos, {
  String? path,
}) => {
  path ?? '/fake/todos.$quest.todo.yaml': <String, Object?>{
    'quest': quest,
    'todos': [
      for (final (id, f) in todos) <String, Object?>{'id': id, ...f},
    ],
  },
};

List<String> kinds(List<AiFinding> f) => [for (final x in f) x.kind]..sort();

List<String> targets(List<AiFinding> f, String kind) => [
  for (final x in f)
    if (x.kind == kind) x.target!,
]..sort();

List<(String, String)> refs(String text) => [
  for (final m in qualifiedRef.allMatches(text))
    (m.namedGroup('file')!, m.namedGroup('id')!),
];

Map<String, String> byDoc(List<AiFinding> found) => {
  for (final f in found) p.posix.basename(f.path!): f.kind,
};

const refLive = '''
quest: demo
todos:
  - id: base-item
    description: The dependency target.
    status: completed
  - id: ref-local
    description: Depends on a todo in this file.
    status: not-started
    dependencies:
      - base-item
  - id: ref-archived
    description: Depends on a todo in the archived sibling.
    status: not-started
    dependencies:
      - archived-target
''';

const refArchived = '''
quest: demo
todos:
  - id: archived-target
    description: Lives in the archived sibling of the live file.
    status: completed
''';

Map<String, Object?> demoCorpus([String? live]) => {
  '/ws/quests/demo/todos.demo.todo.yaml': parseTodoYaml(live ?? refLive),
  '/ws/quests/demo/todos-archived.demo.todo.yaml': parseTodoYaml(refArchived),
};

/// The Tom root above the working directory (`.tom/tom_root.yaml`).
String? tomRootAbove() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File(p.join(dir.path, '.tom', 'tom_root.yaml')).existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

void write(String rel, String text) {
  final f = File(p.join(tmp.path, rel));
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(text);
}

void main() {
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_trf_');
  });
  tearDown(() {
    forgetCorpusCaches();
    forgetQuestDirectories();
    tmp.deleteSync(recursive: true);
  });

  // --- the two error tiers ------------------------------------------------

  test('AIBBAS-TRF-1: an unresolvable edge is reported', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf(
        one('zom', [
          (
            'a',
            {
              'dependencies': ['b-that-was-never-filed'],
            },
          ),
        ]),
      ),
    );
    expect(kinds(f), ['stranded']);
    expect(targets(f, 'stranded'), ['b-that-was-never-filed']);
  });

  test('AIBBAS-TRF-2: a resolvable edge is silent', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf(
        one('zom', [
          (
            'a',
            {
              'dependencies': ['b'],
            },
          ),
          ('b', {}),
        ]),
      ),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TRF-3: a declared exemption silences exactly its own edge', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        ...one('zom', [
          (
            'a',
            {
              'dependencies': ['gone'],
            },
          ),
        ], path: '/fake/todos.zom.todo.yaml'),
        '/fake/todos.other.todo.yaml': <String, Object?>{
          'quest': 'other',
          'todos': [
            <String, Object?>{
              'id': 'a',
              'dependencies': ['gone'],
            },
          ],
        },
      }),
      stranded: {('todos.zom.todo.yaml', 'a', 'dependencies', 'gone'): 'test'},
    );
    expect(kinds(f), ['stranded', 'stranded-known']);
  });

  test('AIBBAS-TRF-4: an exemption that matches nothing is an error', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf(one('zom', [('a', {})])),
      stranded: {
        ('todos.zom.todo.yaml', 'a', 'dependencies', 'never-existed'): 'test',
      },
    );
    expect(kinds(f), ['exemption-stale']);
  });

  // --- what each field may name -------------------------------------------

  test('AIBBAS-TRF-5: blocked_by may name a quest with todo files', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        '/fake/todos.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{
              'id': 'a',
              'blocked_by': ['other'],
            },
          ],
        },
        '/fake/todos.other.todo.yaml': <String, Object?>{
          'quest': 'other',
          'todos': <Object?>[],
        },
      }),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TRF-6: dependencies may not name a quest', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        '/fake/todos.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{
              'id': 'a',
              'dependencies': ['other'],
            },
          ],
        },
        '/fake/todos.other.todo.yaml': <String, Object?>{
          'quest': 'other',
          'todos': <Object?>[],
        },
      }),
    );
    expect(kinds(f), ['stranded']);
  });

  test('AIBBAS-TRF-7: comprised_of names todos of the quest or another', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        '/fake/todos.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{
              'id': 'g',
              'status': 'group',
              'comprised_of': ['a', 'other/x'],
            },
            <String, Object?>{'id': 'a'},
          ],
        },
        '/fake/todos.other.todo.yaml': <String, Object?>{
          'quest': 'other',
          'todos': <Object?>[],
        },
      }),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TRF-8: comprised_of refuses a bare quest and a missing id', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        '/fake/todos.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{
              'id': 'g',
              'status': 'group',
              'comprised_of': ['other', 'gone'],
            },
          ],
        },
        '/fake/todos.other.todo.yaml': <String, Object?>{
          'quest': 'other',
          'todos': <Object?>[],
        },
      }),
    );
    expect(targets(f, 'stranded'), ['gone', 'other']);
  });

  // The Python reads the real `_ai/quests/`; the port builds a quests tree
  // in the fixture with one quest folder that keeps no todo YAML.
  test('AIBBAS-TRF-9: blocked_by may name a quest that keeps no todo yaml', () {
    Directory(
      p.join(tmp.path, '_ai', 'quests', 'doc_quest'),
    ).createSync(recursive: true);
    write('_ai/quests/doc_quest/overview.doc_quest.md', '# x\n');
    Directory(
      p.join(tmp.path, '_ai', 'quests', 'zom'),
    ).createSync(recursive: true);
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        '_ai/quests/zom/todos.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{
              'id': 'a',
              'blocked_by': ['doc_quest'],
            },
          ],
        },
      }),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TRF-10: blocked_by still refuses a name that is no quest', () {
    Directory(
      p.join(tmp.path, '_ai', 'quests', 'zom'),
    ).createSync(recursive: true);
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        '_ai/quests/zom/todos.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{
              'id': 'a',
              'blocked_by': ['codespec'],
            },
          ],
        },
      }),
    );
    expect(kinds(f), ['stranded']);
  });

  // --- the primitives: groupKey -------------------------------------------

  test('AIBBAS-TRF-11: groupKey maps the whole family to one key', () {
    final keys = {
      for (final n in [
        'todos.zom.todo.yaml',
        'todos-archived.zom.todo.yaml',
        'todos-deleted.zom.todo.yaml',
      ])
        groupKey('/q/$n'),
    };
    expect(keys, {('/q', 'zom.todo.yaml')});
  });

  test(
    'AIBBAS-TRF-12: groupKey folds the suggestion files into the family',
    () {
      final keys = {
        for (final n in [
          'todos.zom.todo.yaml',
          'todos-suggested.zom.todo.yaml',
          'todos-suggested-archived.zom.todo.yaml',
          'todos-suggested-deleted.zom.todo.yaml',
        ])
          groupKey('/q/$n'),
      };
      expect(keys, {('/q', 'zom.todo.yaml')});
    },
  );

  test("AIBBAS-TRF-13: a suggestion's edge resolves in its quest", () {
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        '/fake/todos.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{'id': 'a'},
          ],
        },
        '/fake/todos-suggested.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{
              'id': 's1',
              'dependencies': ['a'],
            },
          ],
        },
      }),
    );
    expect(f, isEmpty);
  });

  test('AIBBAS-TRF-14: groupKey keeps two directories apart', () {
    expect(
      groupKey('/q/todos.zom.todo.yaml'),
      isNot(groupKey('/other/todos.zom.todo.yaml')),
    );
  });

  test('AIBBAS-TRF-15: groupKey gives a non-family file its own key', () {
    expect(groupKey('/q/session-todo.host-a.zom.todo.yaml'), (
      '/q',
      'session-todo.host-a.zom.todo.yaml',
    ));
    expect(groupKey('/q/todos-other.zom.todo.yaml'), (
      '/q',
      'todos-other.zom.todo.yaml',
    ));
  });

  // --- the primitives: questOf --------------------------------------------

  test('AIBBAS-TRF-16: questOf prefers the declaration', () {
    expect(
      questOf('/w/_ai/quests/webwork/todos.webwork.todo.yaml', {
        'quest': 'moved-from-here',
      }),
      'moved-from-here',
    );
  });

  test('AIBBAS-TRF-17: questOf falls back to the path', () {
    expect(
      questOf('/w/_ai/quests/webwork/todos.webwork.todo.yaml', {}),
      'webwork',
    );
    expect(questOf('/w/_ai/quests/webwork/sub/f.todo.yaml', {}), 'webwork');
  });

  test('AIBBAS-TRF-18: questOf ignores a declaration that is not a string', () {
    expect(
      questOf('/w/_ai/quests/webwork/todos.webwork.todo.yaml', {'quest': 42}),
      'webwork',
    );
    expect(
      questOf('/w/_ai/quests/webwork/todos.webwork.todo.yaml', null),
      'webwork',
    );
  });

  test('AIBBAS-TRF-19: questOf will not take the file itself for a quest', () {
    expect(questOf('/w/quests/orphan.todo.yaml', {}), isNull);
    expect(questOf('/w/elsewhere/f.todo.yaml', {}), isNull);
  });

  // --- the primitives: qualifiedRef ---------------------------------------

  test('AIBBAS-TRF-20: qualifiedRef matches what the convention writes', () {
    expect(refs('todos.webwork.todo.yaml/qr23'), [
      ('todos.webwork.todo.yaml', 'qr23'),
    ]);
    expect(refs('_ai/quests/webwork/todos.webwork.todo.yaml/qr23'), [
      ('_ai/quests/webwork/todos.webwork.todo.yaml', 'qr23'),
    ]);
    expect(refs('todos.x.todo.yaml/vex1_agöa-add-retry-backoff'), [
      ('todos.x.todo.yaml', 'vex1_agöa-add-retry-backoff'),
    ]);
    expect(refs('a.todo.yaml/one, then b.todo.yaml/two'), [
      ('a.todo.yaml', 'one'),
      ('b.todo.yaml', 'two'),
    ]);
  });

  test('AIBBAS-TRF-21: qualifiedRef needs an id after the slash', () {
    expect(
      refs('the list is in _ai/quests/webwork/todos.webwork.todo.yaml'),
      isEmpty,
    );
    expect(refs('todos.x.todo.yaml/'), isEmpty);
  });

  test('AIBBAS-TRF-22: qualifiedRef never spans whitespace', () {
    expect(refs('todos.x.todo.yaml/\nqr23'), isEmpty);
    expect(refs('_ai/quests/x/\ntodos.x.todo.yaml/qr23'), [
      ('todos.x.todo.yaml', 'qr23'),
    ]);
  });

  test(
    'AIBBAS-TRF-23: qualifiedRef ends the id at the first foreign character',
    () {
      for (final text in [
        'See todos.x.todo.yaml/qr23.',
        'todos.x.todo.yaml/qr23, and then',
        "todos.x.todo.yaml/qr23's notes",
        '(todos.x.todo.yaml/qr23)',
      ]) {
        expect(refs(text), [('todos.x.todo.yaml', 'qr23')], reason: text);
      }
      expect(refs(r'todos.x.todo.yaml/qr23$extra'), [
        ('todos.x.todo.yaml', 'qr23'),
      ]);
      expect(refs('todos.x.todo.yaml/qr 23'), [('todos.x.todo.yaml', 'qr')]);
    },
  );

  test('AIBBAS-TRF-24: qualifiedRef ignores a near-miss extension', () {
    expect(refs('todos.x.todo.yml/qr23'), isEmpty);
    expect(refs('todos.x.TODO.yaml/qr23'), isEmpty);
  });

  test('AIBBAS-TRF-25: qualifiedRef admits no backslash', () {
    expect(refs(r'_ai\quests\x\todos.x.todo.yaml/qr23'), [
      ('todos.x.todo.yaml', 'qr23'),
    ]);
    expect(refs(r'todos.x.todo.yaml\qr23'), isEmpty);
  });

  // --- the instructions' syntax example -----------------------------------

  test(
    'AIBBAS-TRF-26: the syntax example is illustrative in every instruction copy',
    () {
      const example =
          '_ai/quests/vscode_extension/todos.vscode_extension.todo.yaml/abc123';
      final index = TodoIndex(
        corpusOf(
          one('vscode_extension', [
            ('real1', {}),
          ], path: '/fake/todos.vscode_extension.todo.yaml'),
        ),
      );
      const text = 'value `$example`';
      final found = checkQualifiedRefs(index, {
        '/w/_agent_guidelines/quest_todos.md': text,
        '/w/CLAUDE.md': text,
        '/w/notes.md': text,
      });
      expect(byDoc(found), {
        'quest_todos.md': 'ref-illustrative',
        'CLAUDE.md': 'ref-no-todo',
        'notes.md': 'ref-no-todo',
      });
    },
  );

  test('AIBBAS-TRF-27: a sent prompt is a transcript', () {
    final index = TodoIndex(corpusOf(one('demo', [('real1_a-x', {})])));
    final found = checkQualifiedRefs(index, {
      '/w/_ai/queue/sent-prompts/abc.md': 'cites todos.demo.todo.yaml/gone1',
      '/w/_ai/queue/notes.md': 'cites todos.demo.todo.yaml/gone1',
    });
    expect(byDoc(found), {'notes.md': 'ref-no-todo'});
  });

  test("AIBBAS-TRF-28: a ref resolves in the named file's family", () {
    final data = {
      ...one('demo', [
        ('done1_a-finished', {}),
      ], path: '/fake/todos-archived.demo.todo.yaml'),
      ...one('demo', [
        ('open1_a-live', {}),
      ], path: '/fake/todos.demo.todo.yaml'),
    };
    final index = TodoIndex(corpusOf(data));
    final found = checkQualifiedRefs(index, {
      '/w/archived.md': 'todos.demo.todo.yaml/done1_a-finished',
      '/w/live.md': 'todos.demo.todo.yaml/open1_a-live',
      '/w/none.md': 'todos.demo.todo.yaml/gone1_a-never',
    });
    expect(byDoc(found), {'none.md': 'ref-no-todo'});
  });

  test('AIBBAS-TRF-29: a truncated ref resolves by its prefix', () {
    final index = TodoIndex(
      corpusOf(
        one('demo', [
          ('csplace3_aknl-isolation', {}),
        ], path: '/fake/todos.demo.todo.yaml'),
      ),
    );
    final found = checkQualifiedRefs(index, {
      '/w/qa.cut.md': '`TODO` = todos.demo.todo.yaml/csplace3_a…, x',
      '/w/qa.bad.md': '`TODO` = todos.demo.todo.yaml/nothing1_a…, x',
      '/w/qa.whole.md': '`TODO` = todos.demo.todo.yaml/csplace3_a, x',
    });
    expect(byDoc(found), {
      'qa.bad.md': 'ref-no-todo',
      'qa.whole.md': 'ref-no-todo',
    });
  });

  // --- anti-vacuity (the live Tom root) -----------------------------------

  final liveRoot = tomRootAbove();

  test('AIBBAS-TRF-30: the Tom root holds the real _ai clone', () {
    final ai = p.join(liveRoot!, '_ai');
    expect(Directory(ai).existsSync(), isTrue);
    expect(FileSystemEntity.isLinkSync(ai), isFalse);
  }, skip: liveRoot == null ? 'no Tom root above the package' : false);

  test('AIBBAS-TRF-31: the live corpus is read and is clean', () {
    final corpus = AiCorpus.onDisk(liveRoot!);
    expect(corpus.files.length, greaterThanOrEqualTo(10));
    final (f, _) = checkReferenceCorpus(corpus);
    expect(f, isEmpty, reason: f.take(5).join('\n'));
  }, skip: liveRoot == null ? 'no Tom root above the package' : false);

  test('AIBBAS-TRF-32: the allowlist is empty', () {
    expect(knownStranded, isEmpty);
  });

  // --- the guard's engine cases -------------------------------------------

  test('AIBBAS-TRF-33: a qualified ref in a written document must resolve', () {
    final (_, index) = checkReferenceCorpus(corpusOf(demoCorpus()));
    final good = checkQualifiedRefs(index, {
      '/ws/notes.md':
          'resolved by quests/demo/todos.demo.todo.yaml/base-item ok',
    });
    final bad = checkQualifiedRefs(index, {
      '/ws/notes.md': 'see quests/demo/todos.demo.todo.yaml/never-filed',
    });
    final noFile = checkQualifiedRefs(index, {
      '/ws/notes.md': 'see quests/other/todos.nosuch.todo.yaml/base-item',
    });
    final trail = checkQualifiedRefs(index, {
      '/ws/_ai/trail/anthropic/demo/live-trail.md':
          'quests/demo/todos.demo.todo.yaml/never-filed',
    });
    expect(good, isEmpty);
    expect([for (final f in bad) f.kind], ['ref-no-todo']);
    expect([for (final f in noFile) f.kind], ['ref-no-file']);
    expect(trail, isEmpty);
  });

  test(
    'AIBBAS-TRF-34: an allowlist entry that excuses nothing is an error',
    () {
      const text =
          '$refLive  - id: dangler\n'
          '    description: Points at nothing; excused by the live entry.\n'
          '    status: not-started\n'
          '    dependencies:\n'
          '      - gone\n';
      final (findings, _) = checkReferenceCorpus(
        corpusOf(demoCorpus(text)),
        stranded: {
          ('todos.demo.todo.yaml', 'dangler', 'dependencies', 'gone'):
              'test: matches a real edge',
          ('todos.demo.todo.yaml', 'nobody', 'dependencies', 'also-gone'):
              'test: matches nothing',
        },
      );
      final stale = [
        for (final f in findings)
          if (f.kind == 'exemption-stale') f.target,
      ];
      expect(stale, ['also-gone']);
      expect(
        findings.any((f) => f.kind == 'stranded-known' && f.target == 'gone'),
        isTrue,
      );
      expect(
        [for (final f in referenceBlocking(findings)) f.kind],
        ['exemption-stale'],
      );
    },
  );

  test(
    'AIBBAS-TRF-35: an entry for a file the walk never read is not stale',
    () {
      final (findings, _) = checkReferenceCorpus(
        corpusOf(demoCorpus()),
        stranded: {
          ('todos.absent.todo.yaml', 'x', 'dependencies', 'y'):
              'test: names a file outside this corpus',
        },
      );
      expect(findings.where((f) => f.kind == 'exemption-stale'), isEmpty);
    },
  );

  test(
    'AIBBAS-TRF-36: a cross-quest edge is diagnosed and told the legal form',
    () {
      const edge =
          '  - id: reaches-across\n'
          '    description: Names an id that exists only in another quest.\n'
          '    status: not-started\n';
      final data = demoCorpus();
      data['/ws/quests/other/todos.other.todo.yaml'] = parseTodoYaml(
        'quest: other\ntodos:\n'
        '  - id: far-away\n'
        '    description: Lives in a different quest entirely.\n'
        '    status: not-started\n',
      );
      data['/ws/quests/demo/todos.demo.todo.yaml'] = parseTodoYaml(
        '$refLive$edge    dependencies:\n      - far-away\n',
      );
      final (wrong, _) = checkReferenceCorpus(corpusOf(data));
      final stranded = [
        for (final f in wrong)
          if (f.kind == 'stranded') f,
      ];
      expect([for (final f in stranded) f.target], ['far-away']);
      expect(stranded[0].detail, contains('todos.other.todo.yaml'));
      expect(stranded[0].detail, contains('other/far-away'));

      data['/ws/quests/demo/todos.demo.todo.yaml'] = parseTodoYaml(
        '$refLive$edge    blocked_by:\n      - other/far-away\n',
      );
      final (fixed, _) = checkReferenceCorpus(corpusOf(data));
      expect(referenceBlocking(fixed), isEmpty);
    },
  );

  // --- the port's own decisions -------------------------------------------

  test('AIBBAS-TRF-37: a root-relative trail path is still a transcript', () {
    // The guard's paths were absolute; the port's are relative to the Tom
    // root, so a marker that begins with `/` must match the first segment.
    final index = TodoIndex(corpusOf(one('demo', [('real1', {})])));
    final found = checkQualifiedRefs(index, {
      'history/notes.md': 'todos.demo.todo.yaml/gone1',
      'trail/x.md': 'todos.demo.todo.yaml/gone1',
      'docs/notes.md': 'todos.demo.todo.yaml/gone1',
    });
    expect([for (final f in found) f.path], ['docs/notes.md']);
  });

  test('AIBBAS-TRF-38: the index works on a corpus built from git blobs', () {
    final corpus = AiCorpus.fromTexts(tmp.path, {
      '_ai/quests/demo/todos.demo.todo.yaml': refLive,
      '_ai/quests/demo/todos-archived.demo.todo.yaml': refArchived,
    });
    final (f, index) = checkReferenceCorpus(corpus);
    expect(f, isEmpty);
    expect(
      index.resolves('_ai/quests/demo/todos.demo.todo.yaml', 'archived-target'),
      isTrue,
    );
    expect(index.quests, {'demo'});
  });

  test('AIBBAS-TRF-39: duplicate ids and self-edges are reported', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf({
        '/fake/todos.zom.todo.yaml': <String, Object?>{
          'quest': 'zom',
          'todos': [
            <String, Object?>{
              'id': 'a',
              'dependencies': ['a'],
            },
            <String, Object?>{'id': 'a'},
          ],
        },
      }),
    );
    expect(kinds(f), ['duplicate-id', 'self-edge']);
    expect(f.firstWhere((x) => x.kind == 'duplicate-id').detail, contains('2'));
  });

  test(
    'AIBBAS-TRF-40: the rule reports the blocking kinds, not the tolerated',
    () async {
      write(
        '_ai/quests/zom/todos.zom.todo.yaml',
        'quest: zom\ntodos:\n'
            '  - id: a\n    description: d\n    status: not-started\n'
            '    dependencies:\n      - gone\n',
      );
      write(
        '_agent_guidelines/quest_todos.md',
        'value `_ai/quests/vscode_extension/'
            'todos.vscode_extension.todo.yaml/abc123`\n',
      );
      write(
        'notes.md',
        'see todos.zom.todo.yaml/a and todos.zom.todo.yaml/b\n',
      );
      final all = checkReferencesOnDisk(tmp.path);
      expect(kinds(all), ['ref-illustrative', 'ref-no-todo', 'stranded']);
      const rule = AiReferencesRule();
      final found = await rule.check(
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
      expect([for (final f in found) f.code]..sort(), [
        'ai.references.ref-no-todo',
        'ai.references.stranded',
      ]);
      expect(rule.id, 'ai.references');
      expect(rule.inputs.deterministic, isFalse);
    },
  );

  test('AIBBAS-TRF-41: summarizeFindings counts per kind', () {
    final (f, _) = checkReferenceCorpus(
      corpusOf(
        one('zom', [
          (
            'a',
            {
              'dependencies': ['x', 'y'],
            },
          ),
        ]),
      ),
    );
    expect(summarizeFindings(f), {'stranded': 2});
  });

  test('AIBBAS-TRF-42: the fast scan finds exactly what the regex finds', () {
    for (final text in [
      'a.todo.yaml/x.todo.yaml/y and b.todo.yaml/z',
      'x todos.demo.todo.yaml/csplace3_a\u2026, todos.x.todo.yaml/qr23.',
      '_ai/quests/x/\ntodos.x.todo.yaml/qr23 todos.x.todo.yaml/agöa-1',
      'äb.todo.yaml/öx .todo.yaml/ todo.yaml/a todos.x.todo.yaml\\qr23',
      'see (todos.x.todo.yaml/qr23) and \'todos.y.todo.yaml/q-1\'',
    ]) {
      expect(
        [for (final (f, i, e) in qualifiedRefMatches(text)) '$f|$i|$e'],
        [
          for (final m in qualifiedRef.allMatches(text))
            '${m.namedGroup('file')}|${m.namedGroup('id')}|${m.end}',
        ],
        reason: text,
      );
    }
  });

  test('AIBBAS-TRF-43: the corpus walk leaves out linked worktrees '
      '(`<clone>@<branch>` with a `.git` file into `.git/worktrees/`) and '
      'test fixture folders (`fixtures/`, `test/`); a session folder '
      '`default@default` and an `@` folder that is no worktree stay; a '
      'dangling reference in a worktree fixture is no finding, the same file '
      'outside one is [2026-12-30]', () {
    final tmp = Directory.systemTemp.createTempSync('aibb_trf43_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final root = tmp.resolveSymbolicLinksSync();
    void write(String rel, String text) =>
        File(p.joinAll([root, ...rel.split('/')]))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(text);
    const live = 'todos:\n  - id: base-item\n    title: Base\n'
        '    status: not-started\n';
    const dangling = 'todos:\n  - id: fixture-item\n    title: Fixture\n'
        '    status: blocked\n    blocked_by:\n      - nowhere-at-all\n';
    write('_ai/quests/demo/todos.demo.todo.yaml', live);
    write(
      '_ai/quests/demo/history/h/sessions/default@default/'
          'session-todos.todo.yaml',
      'todos: []\n',
    );
    write(
      'code/repo@branch/.git',
      'gitdir: $root/code/repo/.git/worktrees/repo@branch\n',
    );
    write('code/repo@branch/pkg/fixtures/todo/deleted.todo.yaml', dangling);
    write('code/repo@branch/notes.todo.yaml', dangling);
    write('code/repo/pkg/test/c.todo.yaml', dangling);
    write('code/repo/pkg/fixtures/b.todo.yaml', dangling);
    write('code/other@thing/kept.todo.yaml', 'todos: []\n');

    expect(findCorpusFiles(root), [
      '_ai/quests/demo/history/h/sessions/default@default/'
          'session-todos.todo.yaml',
      '_ai/quests/demo/todos.demo.todo.yaml',
      'code/other@thing/kept.todo.yaml',
    ]);
    final (clean, _) = checkReferenceCorpus(AiCorpus.onDisk(root));
    expect(clean, isEmpty, reason: clean.join('\n'));

    // The same file in a live folder is judged: the walk, not the
    // reference check, is what keeps the fixtures out.
    write('code/other@thing/kept.todo.yaml', dangling);
    final (found, _) = checkReferenceCorpus(AiCorpus.onDisk(root));
    expect(found, isNotEmpty);
  });
}
