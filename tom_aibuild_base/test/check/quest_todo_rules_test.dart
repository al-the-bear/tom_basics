/// The quest-record and todo rules: check_quest_records.py's,
/// check_todo_model.py's and check_todo_blocks.py's tests ported.
///
/// Test IDs: AIBBAS-QTD-1..14.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

const _archive = '''
todos:
  - id: abc1_ajfl-first
    status: completed
    completed_date: 2026-10-01
  - id: abcd146
    status: completed
    completed_date: 2026-10-02
  - id: abcd150
    status: completed
    completed_date: 2026-10-02
  - id: abcd155
    status: completed
    completed_date: 2026-10-03
  - id: frozenlocks_aivu-sweep
    status: completed
    completed_date: "2026-10-04"
  - id: old1
    status: completed
    completed_date: 2026-08-01
  - id: undated1
    status: completed
''';

const _progress = '''
# Progress

## 2026-10-03 – 10-04 (`abcd155` and the sweep)

Text.

## 2026-10-01 → 10-02 (`abc1`, `abcd146`–`d150`)

Text.

## 2026-08-01 (`old1`)
''';

const _docs = '''
# Documentation updates

## 2026-10-04 (refresh — `abcd146`–`d150`, `d155`)

| Document | Change | Why |
|---|---|---|
| README | x | `frozenlocks` |

## 2026-10-01 (refresh)

| README | x | `abc1` |
''';

const _dart = '''
enum TomTodoStatus {
  notStarted('not-started'),
  inProgress('in-progress'),
  // a comment naming a value('not-a-status') is not one
  blocked('blocked'),
  decisionNeeded('decision-needed'),
  completed('completed'),
  cancelled('cancelled');

  const TomTodoStatus(this.wire);
}

enum TomTodoPriority {
  low('low'),
  medium('medium'),
  high('high'),
  critical('critical');

  const TomTodoPriority(this.wire);
}

class TomTodoOnDone {
  static const Set<String> fields = {'quest', 'run', 'todos', 'action'};
}

class TomItem {
  static const Set<String> fields = {
    'id', 'title', 'description', 'status', 'priority', 'due', 'estimate',
    'tags',
  };
}
''';

Map<String, Object?> _schema() => {
  r'$defs': {
    'todo': {
      'properties': {
        'id': {'type': 'string', 'pattern': r'^[a-z0-9][a-z0-9_-]*$'},
        'title': {
          'type': ['string', 'null'],
        },
        'description': {'type': 'string'},
        'status': {
          'type': 'string',
          'enum': [
            'not-started',
            'in-progress',
            'blocked',
            'completed',
            'cancelled',
            'decision-needed',
          ],
        },
        'priority': {
          'type': ['string', 'null'],
          'enum': ['low', 'medium', 'high', 'critical', null],
        },
        'due': {
          'type': ['string', 'null'],
        },
        'estimate': {
          'type': ['string', 'null'],
        },
        'tags': {
          'type': ['array', 'null'],
        },
      },
      'required': ['id', 'description', 'status'],
    },
  },
};

const _ids = r"const String tomTodoIdPattern = r'^[a-z0-9][a-z0-9_-]*$';";

void main() {
  List<Map<Object?, Object?>> archive(String text) => [
    for (final t in (loadYaml(text) as Map)['todos'] as List)
      (t as Map).cast<Object?, Object?>(),
  ];
  List<String> gaps({
    String a = _archive,
    String progress = _progress,
    String docs = _docs,
    String since = '2026-09-30',
  }) => [
    for (final (code, message) in questRecordGaps(
      archive(a),
      progress,
      docs,
      DateTime.parse('${since}T00:00:00Z'),
    ))
      '$code ${message.split(' ').first}',
  ];

  group('quests.records', () {
    test('AIBBAS-QTD-1: agreeing records are clean; dated headings, ranges '
        'and dates in parentheses [2026-12-23]', () {
      expect(gaps(), isEmpty);
      expect(
        [
          for (final s in datedSections(_progress))
            '${s.start.toIso8601String().substring(0, 10)}..'
                '${s.end.toIso8601String().substring(0, 10)}',
        ],
        [
          '2026-10-03..2026-10-04',
          '2026-10-01..2026-10-02',
          '2026-08-01..2026-08-01',
        ],
      );
      expect(
        datedSections('## 2026-12-30 – 2027-01-02 (x)\n').single.end,
        DateTime.utc(2027, 1, 2),
      );
      expect(
        [
          for (final s in datedSections(
            '## Work checked (2026-10-29, evening)\nx\n'
            '## Day\'s work checked (2026-10-21 day – 2026-10-23)\ny\n'
            '## Notes (undated)\n',
          ))
            s.end.day,
        ],
        [29, 23],
      );
    });

    test('AIBBAS-QTD-2: ids named by words, ranges and shorthand; a numbered '
        'group\'s base id [2026-12-23]', () {
      final ids = namedIds(
        '`abcd146`–`d150`, `d155`; `woneqrc2`–`12`; `x1`..`x3`',
      );
      for (final want in [
        'abcd146',
        'abcd148',
        'abcd150',
        'abcd155',
        'woneqrc7',
        'x2',
      ]) {
        expect(ids, contains(want));
      }
      expect(ids, isNot(contains('abcd151')));
      expect(namedIds('`abcd1`, `xxcd2`, `cd9`'), isNot(contains('abcd9')));
      expect(namedIds('`woneqr10`'), isNot(contains('woneqr1')));
      expect(todoBaseId('02a_woneb1_akrs-tom-todo-model'), '02a_woneb1');
      expect(todoBaseId('abc1_ajfl-first'), 'abc1');
      expect(namedIds('the item model (`02a_woneb1`)'), contains('02a_woneb1'));
      expect(namedIds('`02a_woneb1`'), isNot(contains('2a_woneb1')));
    });

    test('AIBBAS-QTD-3: a day without a progress entry, the lag, a todo no '
        'documentation update names, a section older than the todo, the '
        'floor, an archived todo not completed [2026-12-23]', () {
      expect(
        gaps(
          progress: _progress.replaceFirst(
            '## 2026-10-03 – 10-04',
            '## 2026-10-04',
          ),
        ),
        ['no-progress abcd155'],
      );
      expect(
        gaps(
          progress: _progress.replaceFirst(
            '## 2026-10-03 – 10-04',
            '## 2026-10-03',
          ),
        ),
        ['no-progress frozenlocks_aivu-sweep', 'lag the'],
      );
      expect(gaps(docs: _docs.replaceFirst('`frozenlocks`', 'the sweep')), [
        'no-doc-update frozenlocks_aivu-sweep',
      ]);
      expect(
        gaps(
          a: _archive.replaceFirst(
            'completed_date: 2026-10-01',
            'completed_date: 2026-10-02',
          ),
        ),
        ['no-doc-update abc1_ajfl-first'],
      );
      final noAbc = _docs.replaceFirst('| README | x | `abc1` |', '');
      expect(gaps(docs: noAbc), ['no-doc-update abc1_ajfl-first']);
      expect(gaps(docs: noAbc, since: '2026-10-02'), isEmpty);
      expect(
        gaps(
          a: _archive.replaceFirst(
            'id: old1\n    status: completed',
            'id: old1\n    status: in-progress',
          ),
        ),
        ['status old1'],
      );
    });
  });

  group('quests.short-descriptions', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_qtd_');
      root = tmp.resolveSymbolicLinksSync();
    });
    tearDown(() => tmp.deleteSync(recursive: true));
    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    Future<List<String>> run() async => [
      for (final f in await const QuestShortDescriptionsRule().check(
        RuleContext(
          scope: const RuleScope(RuleRunClass.repository, '_ai'),
          parameters: const {},
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: '_ai',
            files: listScopeFiles(root, p.join(root, '_ai')),
          ),
        ),
      ))
        '${f.code} ${f.evidence}',
    ];

    test('AIBBAS-QTD-4: an active quest without one; retired quests, '
        'scaffolds and default are none [2026-12-23]', () async {
      write(
        'repos.yaml',
        'version: 2\nroot: {url: git@github.com:x/al_the_bear.git, branch: main, description: r}\nrepos: []\n',
      );
      write('_ai/quests/alpha/overview.alpha.md', '# Alpha\n');
      write('_ai/quests/old/overview.old.md', '# Old\n\n**Status:** RETIRED\n');
      write('_ai/quests/scaffold/notes.md', 'x\n');
      write('_ai/quests/default/overview.default.md', '# Default\n');
      expect(await run(), ['quests.short-descriptions.missing alpha']);
    });

    test('AIBBAS-QTD-5: the repositories line follows quest.yaml, named from '
        'the composed repos.yaml view [2026-12-23]', () async {
      write(
        'repos.yaml',
        'version: 2\nroot: {url: git@github.com:x/al_the_bear.git, branch: main, description: r}\nrepos:\n  - {path: tom_ai/vscode, url: git@github.com:x/tom_vscode.git, kind: code, branch: main, description: v}\n',
      );
      expect(repositoryNames(root), {
        'tom_ai/vscode': 'tom_vscode',
        '.': 'al_the_bear',
      });
      write('_ai/quests/alpha/overview.alpha.md', '# Alpha\n');
      write(
        '_ai/quests/alpha/quest.yaml',
        'repositories:\n  - tom_ai/vscode\n  - .\n',
      );
      write('_ai/quests/alpha/short_description.alpha.md', '# alpha\n');
      write('_ai/quests/beta/overview.beta.md', '# Beta\n');
      write('_ai/quests/beta/quest.yaml', 'repositories: []\n');
      write('_ai/quests/beta/short_description.beta.md', '# b\n');
      expect(await run(), ['quests.short-descriptions.repositories alpha']);
      write(
        '_ai/quests/alpha/short_description.alpha.md',
        '# alpha\n\n**Repositories:** `tom_vscode`, `al_the_bear`\n',
      );
      write(
        '_ai/quests/beta/short_description.beta.md',
        '# b\n\n**Repositories:** `tom_vscode`\n',
      );
      expect(await run(), ['quests.short-descriptions.repositories beta']);
    });
  });

  group('todos.model-schema', () {
    List<String> kinds(
      String dart,
      Map<String, Object?> schema, {
      String ids = _ids,
    }) => [
      for (final (k, _) in todoModelFindings(
        model: dart,
        schema: schema,
        ids: ids,
      ))
        k,
    ];

    test('AIBBAS-QTD-6: enum values stop at the first semicolon and skip '
        'comments; the field set is TomItem\'s; agreeing inputs are clean '
        '[2026-12-23]', () {
      expect(enumWires(_dart, 'TomTodoStatus'), [
        'not-started',
        'in-progress',
        'blocked',
        'decision-needed',
        'completed',
        'cancelled',
      ]);
      expect(enumWires(_dart, 'Missing'), isEmpty);
      expect(itemFields(_dart), contains('estimate'));
      expect(itemFields(_dart), isNot(contains('quest')));
      expect(kinds(_dart, _schema()), isEmpty);
    });

    test('AIBBAS-QTD-7: a status or priority on one side only; a field on '
        'one side only; required changed; an optional field not admitting '
        'null [2026-12-23]', () {
      expect(
        kinds(
          _dart.replaceFirst("  decisionNeeded('decision-needed'),\n", ''),
          _schema(),
        ),
        ['status'],
      );
      final s1 = _schema();
      (((s1[r'$defs'] as Map)['todo'] as Map)['properties']
          as Map)['priority'] = {
        'type': ['string', 'null'],
        'enum': ['low', 'medium', 'high', 'critical', 'urgent', null],
      };
      expect(kinds(_dart, s1), ['priority']);
      expect(
        kinds(_dart.replaceFirst("'tags',", "'tags', 'extra',"), _schema()),
        ['fields'],
      );
      final s2 = _schema();
      (((s2[r'$defs'] as Map)['todo'] as Map)['required'] as List).add('title');
      expect(kinds(_dart, s2), ['optional']);
      final s3 = _schema();
      (((s3[r'$defs'] as Map)['todo'] as Map)['properties'] as Map)['due'] = {
        'type': 'string',
      };
      expect(kinds(_dart, s3), ['optional']);
    });

    test('AIBBAS-QTD-8: the id pattern directly or at the end of an else '
        'chain, and the issue id pattern, are the model\'s [2026-12-23]', () {
      expect(
        kinds(
          _dart,
          _schema(),
          ids: "const String tomTodoIdPattern = r'^x\$';",
        ),
        ['id'],
      );
      final chained = _schema();
      final todo = (chained[r'$defs'] as Map)['todo'] as Map;
      (todo['properties'] as Map)['id'] = {'type': 'string'};
      todo['allOf'] = [
        {
          'if': <String, Object?>{},
          'then': {
            'properties': {
              'id': {'pattern': '^issue\$'},
            },
          },
          'else': {
            'properties': {
              'id': {'pattern': r'^[a-z0-9][a-z0-9_-]*$'},
            },
          },
        },
      ];
      expect(schemaTodoIdPattern(chained), r'^[a-z0-9][a-z0-9_-]*$');
      (chained[r'$defs'] as Map)['issueId'] = {'pattern': '^[A-Z]+-x\$'};
      expect(
        [
          for (final (k, m) in todoModelFindings(
            model: _dart,
            schema: chained,
            ids: _ids,
            issue: "const String tomIssueIdPattern = r'^[A-Z]+-y\$';",
          ))
            '$k ${m.contains('issueId')}',
        ],
        ['id true'],
      );
    });

    test('AIBBAS-QTD-13: the dependency change id pattern is the model\'s; '
        'one in the schema and none in the model is a finding '
        '[2026-12-29]', () {
      const dep = r'^DEP-[1-9][0-9]*$';
      const release =
          'const String tomDependencyChangeIdPattern =\n'
          "    r'$dep';";
      List<String> found(Map<String, Object?> schema, String release) => [
        for (final (k, m) in todoModelFindings(
          model: _dart,
          schema: schema,
          ids: _ids,
          release: release,
        ))
          '$k ${m.contains('tomDependencyChangeIdPattern')}',
      ];
      final schema = _schema();
      (schema[r'$defs'] as Map)['dependencyChangeId'] = {'pattern': dep};
      expect(found(schema, release), isEmpty);
      expect(found(schema, ''), ['id true']);
      (schema[r'$defs'] as Map)['dependencyChangeId'] = {'pattern': r'^DEP$'};
      expect(found(schema, release), ['id true']);
    });

    test('AIBBAS-QTD-15: a generated todo schema — the record under its class '
        'name, reached through the file\'s todos (pointer entries beside '
        'it), the id patterns inline in its rules — is read alike '
        '[2026-12-30]', () {
      const issue = r'^[A-Z]+-[a-z]+$';
      const dep = r'^DEP-[1-9][0-9]*$';
      Map<String, Object?> generated({String issuePattern = issue}) {
        final record = Map<String, Object?>.of(
          (_schema()[r'$defs'] as Map)['todo'] as Map<String, Object?>,
        );
        record['properties'] = {
          ...record['properties'] as Map<String, Object?>,
          'id': {'type': 'string'},
          // An optional record admits null beside its reference.
          'due': {
            'anyOf': [
              {r'$ref': r'#/$defs/TodoPointer'},
              {'type': 'null'},
            ],
          },
        };
        Map<String, Object?> contains(Object value) => {
          'required': ['item_types'],
          'properties': {
            'item_types': {
              'type': 'array',
              'contains': value is List ? {'enum': value} : {'const': value},
            },
          },
        };
        Map<String, Object?> id(String pattern) => {
          'properties': {
            'id': {'pattern': pattern},
          },
        };
        record['allOf'] = [
          {
            'if': contains(['issue', 'dependency-change']),
            'then': {
              'properties': {
                'id': {
                  'anyOf': [
                    {'type': 'string', 'pattern': issuePattern},
                    {'type': 'string', 'pattern': dep},
                  ],
                },
              },
            },
            'else': id(r'^[a-z0-9][a-z0-9_-]*$'),
          },
          {'if': contains('issue'), 'then': id(issuePattern)},
          {'if': contains('dependency-change'), 'then': id(dep)},
        ];
        return {
          'properties': {
            'todos': {
              'type': 'array',
              'items': {
                'if': {
                  'required': ['ref'],
                },
                'then': {r'$ref': r'#/$defs/TodoPointer'},
                'else': {r'$ref': r'#/$defs/TodoRecord'},
              },
            },
          },
          r'$defs': {
            'TodoRecord': record,
            'TodoPointer': {'type': 'object'},
          },
        };
      }

      List<String> found(Map<String, Object?> schema) => [
        for (final (k, m) in todoModelFindings(
          model: _dart,
          schema: schema,
          ids: _ids,
          issue: "const String tomIssueIdPattern = r'$issue';",
          release: "const String tomDependencyChangeIdPattern = r'$dep';",
        ))
          '$k ${m.contains('issueId')}',
      ];
      expect(found(generated()), isEmpty);
      expect(found(generated(issuePattern: r'^[A-Z]+$')), ['id true']);
    });

    group('the published copies', () {
      late Directory tmp;
      late String root;
      setUp(() {
        tmp = Directory.systemTemp.createTempSync('aibb_qtdc_');
        root = tmp.resolveSymbolicLinksSync();
      });
      tearDown(() => tmp.deleteSync(recursive: true));
      void write(String rel, String text) => File(p.join(root, rel))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
      Future<List<String>> run(List<String> copies) async => [
        for (final f in await const TodoModelSchemaRule().check(
          RuleContext(
            scope: const RuleScope(RuleRunClass.project, 'mods/tom_todo_model'),
            parameters: {
              'package': 'tom_todo_model',
              'schema': '_ai/schemas/yaml/todo.schema.json',
              'publishedCopies': copies,
            },
            snapshot: ScopeSnapshot(
              tomRoot: root,
              scopePath: 'mods/tom_todo_model',
              files: listScopeFiles(root, p.join(root, 'mods/tom_todo_model')),
            ),
          ),
        ))
          '${f.code} ${f.evidence} '
              '${f.message.contains('differs')
                  ? 'differs'
                  : f.message.contains('missing')
                  ? 'missing'
                  : f.message}',
      ];

      test('AIBBAS-QTD-14: a published copy missing or lagging the schema is '
          'a finding; a byte-for-byte copy is clean [2026-12-29]', () async {
        // The model needs nine fields to parse: `scope` on both sides.
        final schema = _schema();
        (((schema[r'$defs'] as Map)['todo'] as Map)['properties']
                as Map)['scope'] =
            <String, Object>{};
        final text = jsonEncode(schema);
        write('mods/tom_todo_model/pubspec.yaml', 'name: tom_todo_model\n');
        write(
          'mods/tom_todo_model/lib/src/todo.dart',
          _dart.replaceFirst("'tags',", "'tags', 'scope',"),
        );
        write('mods/tom_todo_model/lib/src/item.dart', '');
        write('mods/tom_todo_model/lib/src/todo_ids.dart', _ids);
        write('_ai/schemas/yaml/todo.schema.json', text);
        write('forge/.tom/json-schema/todo/todo.schema.json', text);
        const copies = ['../../forge/.tom/json-schema/todo/todo.schema.json'];
        expect(await run(copies), isEmpty);
        write('forge/.tom/json-schema/todo/todo.schema.json', '$text\n');
        expect(await run(copies), [
          'todos.model-schema.copy '
              'forge/.tom/json-schema/todo/todo.schema.json differs',
        ]);
        File(
          p.join(root, 'forge/.tom/json-schema/todo/todo.schema.json'),
        ).deleteSync();
        expect(await run(copies), [
          'todos.model-schema.copy '
              'forge/.tom/json-schema/todo/todo.schema.json missing',
        ]);
      });
    });
  });

  group('todos.blocks', () {
    late Directory tmp;
    late String root;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('aibb_blk_');
      root = tmp.resolveSymbolicLinksSync();
    });
    tearDown(() => tmp.deleteSync(recursive: true));
    void write(String rel, String text) => File(p.join(root, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    Future<List<String>> run({PubDevIndex? index}) async {
      final rule = TodoBlocksRule(index: index ?? MapPubDevIndex(const []));
      return [
        for (final f in await rule.check(
          RuleContext(
            scope: const RuleScope(RuleRunClass.repository, '_ai'),
            parameters: const {},
            snapshot: ScopeSnapshot(
              tomRoot: root,
              scopePath: '_ai',
              files: listScopeFiles(root, p.join(root, '_ai')),
            ),
          ),
        ))
          '${f.code} ${f.evidence}',
      ];
    }

    test(
      'AIBBAS-QTD-9: ready, stale, cross-quest blockers done in the '
      'archive, unknown blockers; waiting is no finding [2026-12-23]',
      () async {
        write('_ai/quests/demo/todos.demo.todo.yaml', '''
todos:
  - {id: done1, status: completed}
  - {id: open1, status: not-started}
  - {id: ready1, status: blocked, blocked_by: [done1]}
  - {id: stale1, status: not-started, blocked_by: [done1]}
  - {id: partial1, status: blocked, blocked_by: [done1, open1]}
  - {id: waiting1, status: blocked, blocked_by: [open1]}
  - {id: cross1, status: not-started, blocked_by: [other/arch1]}
  - {id: unknown1, status: blocked, blocked_by: [nosuch1]}
''');
        write(
          '_ai/quests/other/todos-archived.other.todo.yaml',
          'todos:\n  - {id: arch1, status: completed}\n',
        );
        // A suggestion is no live todo (it is in no todo list).
        write(
          '_ai/quests/demo/todos-suggested.demo.todo.yaml',
          'todos:\n  - {id: sug1, status: blocked, blocked_by: [done1]}\n',
        );
        expect(await run(), [
          'todos.blocks.ready ready1',
          'todos.blocks.stale stale1',
          'todos.blocks.stale partial1',
          'todos.blocks.stale cross1',
          'todos.blocks.unknown-blocker unknown1',
        ]);
        expect(const TodoBlocksRule().severity, CheckSeverity.warning);
      },
    );

    test('AIBBAS-QTD-10: blocked_until against pub.dev\'s newest stable '
        'version; unreadable and unknown conditions [2026-12-23]', () async {
      write('_ai/quests/demo/todos.demo.todo.yaml', '''
todos:
  - {id: pub1, status: blocked, blocked_until: ["tom_x >= 1.2.0"]}
  - {id: pub2, status: blocked, blocked_until: ["tom_x > 1.3.0"]}
  - {id: pub3, status: blocked, blocked_until: ["tom_y >= 1.0.0"]}
  - {id: bad1, status: blocked, blocked_until: ["tom_x soon"]}
''');
      final index = MapPubDevIndex([
        PubPackage('tom_x', const [
          PubVersion('1.2.0'),
          PubVersion('1.3.0'),
          PubVersion('1.4.0-dev.1'),
        ]),
      ]);
      expect(await run(index: index), [
        'todos.blocks.ready pub1',
        'todos.blocks.unparseable bad1',
      ]);
    });

    test('AIBBAS-QTD-11: on_done targets that exist nowhere and retired '
        'actions; a cancelled todo is skipped [2026-12-23]', () async {
      write('_ai/quests/demo/todos.demo.todo.yaml', '''
todos:
  - {id: owner1, status: not-started, on_done: {todos: [target1, gone1], action: [unblock]}}
  - {id: target1, status: not-started}
  - {id: owner3, status: not-started, on_done: {todos: [other/otarget1, other/arch1, other/gone3], action: [unblock]}}
  - {id: owner4, status: cancelled, on_done: {todos: [target1, gone4], action: [unblock]}}
  - {id: owner5, status: not-started, on_done: {todos: [target1], action: [queue]}}
''');
      write(
        '_ai/quests/other/todos.other.todo.yaml',
        'todos:\n  - {id: otarget1, status: not-started}\n',
      );
      write(
        '_ai/quests/other/todos-archived.other.todo.yaml',
        'todos:\n  - {id: arch1, status: completed}\n',
      );
      expect(await run(), [
        'todos.blocks.on-done owner1',
        'todos.blocks.on-done owner3',
        'todos.blocks.on-done owner5',
      ]);
    });

    test('AIBBAS-QTD-12: both _ai rules run on the AI-state repository '
        '[2026-12-23]', () {
      for (final rule in const <CheckRule>[
        QuestRecordsRule(),
        QuestShortDescriptionsRule(),
        TodoBlocksRule(),
      ]) {
        expect(rule.runClass, RuleRunClass.repository);
        expect(rule.target.repositoryKinds, {'ai'});
      }
      expect(const TodoModelSchemaRule().runClass, RuleRunClass.project);
    });
  });
}
