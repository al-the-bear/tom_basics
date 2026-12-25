/// Pass 12, the release model across todos (`ai.releases`,
/// `ai.releases-advisory`), and the schemas it goes with. Ports
/// `_ai/schemas/test_todo_release.py` (TRL-1..17) and
/// `_ai/schemas/test_todo_release_projects.py` (TRL-18..21); TRL-22..28 test
/// what the port had to decide.
///
/// Test IDs: AIBBAS-TRL-1..28.
library;

import 'dart:convert';
import 'dart:io';

import 'package:json_schema/json_schema.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rule.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/corpus.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_release.dart';
import 'package:tom_aibuild_base/src/check/snapshot.dart';
import 'package:tom_aibuild_base/src/config/checks_config.dart';

typedef Json = Map<String, Object?>;
typedef Quests = Map<String, Json>;

const negotiation = <String, Object?>{
  'id': 'negotiation',
  'statuses': [
    {'id': 'drafted', 'label': 'Drafted'},
    {'id': 'sent', 'label': 'Sent'},
    {'id': 'agreed', 'label': 'Agreed', 'end': true},
    {'id': 'refused', 'label': 'Refused', 'end': true},
  ],
  'start': 'drafted',
  'transitions': [
    {
      'from': 'drafted',
      'to': 'sent',
      'by': ['agent', 'user'],
    },
    {
      'from': 'sent',
      'to': 'agreed',
      'by': ['user'],
    },
    {
      'from': 'sent',
      'to': 'refused',
      'by': ['user'],
    },
  ],
  'endMapping': {'agreed': 'completed', 'refused': 'failed'},
  'historyLimit': 5,
};

const releaseProcess = <String, Object?>{
  'id': 'release_cycle',
  'phases': [
    {
      'id': 'plan',
      'steps': [
        {
          'id': 'scope',
          'substeps': [
            {'id': '01-walk'},
          ],
        },
      ],
      'gate': {'id': 'g1'},
    },
    {
      'id': 'build',
      'steps': [
        {'id': 'code'},
      ],
      'gate': {'id': 'g2'},
    },
  ],
};

Json todo(
  String tid, {
  String status = 'not-started',
  List<String> members = const [],
  Json x = const {},
}) => {
  'id': tid,
  'title': tid,
  'description': '$tid. DONE WHEN done.',
  'status': members.isNotEmpty ? 'group' : status,
  if (members.isNotEmpty) 'comprised_of': [...members],
  ...x,
};

Json pointer(String tid, String quest) => {'id': tid, 'ref': '$quest/$tid'};

/// The consistent release: tom_uam's release todo for tom_uam@1.1.0.
Quests cleanQuests() => {
  'tom_uam': {
    'products': ['tom_uam'],
    'todos.tom_uam.todo.yaml': [
      todo(
        'rel',
        members: ['ph-deps', 'ph-work'],
        x: {
          'group_kind': 'release',
          'release': 'tom_uam@1.1.0',
          'product': 'tom_uam',
          'processes': [
            <String, Object?>{
              'process': 'release_cycle',
              'run': 'rel',
              'position': 'plan/scope/01-walk',
            },
          ],
        },
      ),
      todo(
        'ph-deps',
        members: ['core-api'],
        x: {'group_kind': 'release_phase', 'release_phase': 'g2'},
      ),
      todo(
        'ph-work',
        members: ['w1', 'w2'],
        x: {
          'group_kind': 'release_phase',
          'release_phase': 'build',
          'phases': [
            ['w1'],
            ['w2'],
          ],
        },
      ),
      pointer('core-api', 'tom_core'),
      todo('w1', x: {'product': 'tom_uam'}),
      todo(
        'w2',
        x: {
          'dependencies': ['w1'],
          'processes': [
            <String, Object?>{
              'process': 'negotiation',
              'owner': 'tom_core',
              'status': 'sent',
            },
          ],
        },
      ),
      todo(
        'cand',
        members: ['c1', 'chs'],
        x: {'group_kind': 'candidates', 'product': 'tom_uam'},
      ),
      todo('c1'),
      todo(
        'chs',
        members: ['c3'],
        x: {
          'group_kind': 'change_set',
          'release': 'tom_uam@1.2.0',
          'product': 'tom_uam',
        },
      ),
      todo('c3'),
    ],
  },
  'tom_core': {
    'products': ['tom_core'],
    'todos.tom_core.todo.yaml': [
      todo('core-api', members: ['k1', 'k2']),
      todo('k1', x: {'product': 'tom_core'}),
      todo('k2'),
    ],
  },
};

List<Json> file(Quests q, String quest, [String? name]) =>
    q[quest]![name ?? 'todos.$quest.todo.yaml']! as List<Json>;

Json item(Quests q, String quest, String tid) =>
    file(q, quest).firstWhere((t) => t['id'] == tid);

List<Object?> listOf(Json m, String key) => m[key]! as List<Object?>;

late Directory tmp;

void writeJson(String path, Object? data) {
  Directory(p.dirname(path)).createSync(recursive: true);
  File(path).writeAsStringSync(jsonEncode(data));
}

/// Builds `_ai` under [base] (processes, quest records, todo files); answers
/// the `_ai` folder and the todo files' texts relative to [root].
(String, Map<String, String>) build(Quests quests, String base, String root) {
  final ai = p.join(base, '_ai');
  writeJson(
    p.join(ai, 'processes', 'negotiation', 'negotiation.flow.yaml'),
    negotiation,
  );
  writeJson(
    p.join(ai, 'processes', 'release_cycle', 'release_cycle.process.yaml'),
    releaseProcess,
  );
  final texts = <String, String>{};
  for (final MapEntry(key: quest, value: files) in quests.entries) {
    final folder = p.join(ai, 'quests', quest);
    writeJson(p.join(folder, 'quest.yaml'), {
      'type': 'folder',
      'repositories': <Object?>[],
      'products': [
        for (final pr in (files['products'] as List<Object?>?) ?? const [])
          {'id': pr, 'name': pr},
      ],
    });
    for (final MapEntry(key: name, value: todos) in files.entries) {
      if (name == 'products') continue;
      final path = p.join(folder, name);
      final text = jsonEncode({'todos': todos});
      writeJson(path, {'todos': todos});
      texts[p.split(p.relative(path, from: root)).join('/')] = text;
    }
  }
  return (ai, texts);
}

List<AiFinding> run(Quests quests, {Set<String>? projects}) {
  final base = tmp.createTempSync('case_').path;
  final (ai, texts) = build(quests, base, tmp.path);
  return checkReleases(
    AiCorpus.fromTexts(tmp.path, texts),
    ai,
    projects: projects,
  );
}

List<String> kinds(
  Quests quests, {
  Set<String>? projects,
  bool errorsOnly = true,
}) {
  final found = run(quests, projects: projects);
  return ((errorsOnly ? blockingReleaseFindings(found) : found)
      .map((f) => f.kind)
      .toSet()
      .toList()
    ..sort());
}

Quests mutate(void Function(Quests q) fn) {
  final q = cleanQuests();
  fn(q);
  return q;
}

/// The Tom root above the package, holding the guard's schemas.
String? tomRootWithSchemas() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(
      p.join(dir, '_ai', 'schemas', 'yaml', 'todo.schema.json'),
    ).existsSync()) {
      return dir;
    }
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

Set<String> listed(Map<String, String> files) {
  final root = tmp.createTempSync('listing-').path;
  for (final MapEntry(key: rel, value: text) in files.entries) {
    final path = p.join(root, rel);
    Directory(p.dirname(path)).createSync(recursive: true);
    File(path).writeAsStringSync(text);
  }
  return listedProjects([root]);
}

void main() {
  setUp(() => tmp = Directory.systemTemp.createTempSync('aibb_trl_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('AIBBAS-TRL-1: clean release: no finding', () {
    expect(kinds(cleanQuests(), errorsOnly: false), isEmpty);
  });

  test('AIBBAS-TRL-2: a suggested todo is no todo of the quest', () {
    final q = mutate(
      (q) => q['tom_uam']!['todos-suggested.tom_uam.todo.yaml'] = [
        todo(
          'rel2',
          members: ['w1'],
          x: {
            'group_kind': 'release',
            'release': 'tom_uam@1.1.0',
            'product': 'tom_uam',
          },
        ),
      ],
    );
    expect(kinds(q, errorsOnly: false), isEmpty);
    expect(
      releaseQuestFile(
        '/w/_ai/quests/tom_uam/todos-suggested.tom_uam.todo.yaml',
      ),
      isNull,
    );
  });

  test('AIBBAS-TRL-3: a fixture tree outside the checked _ai is no quest', () {
    final base = tmp.path;
    final (ai, texts) = build(cleanQuests(), base, base);
    final fixture = p.join(
      base,
      'repo',
      'src',
      '__tests__',
      'fixtures',
      '_ai',
      'quests',
      'tom_uam',
    );
    Directory(fixture).createSync(recursive: true);
    final path = p.join(fixture, 'todos.tom_uam.todo.yaml');
    final rel = p.split(p.relative(path, from: base)).join('/');
    final fixtureText = jsonEncode({
      'todos': [
        todo('rel', x: {'product': 'away'}),
        todo('ghost', x: {'product': 'nobody'}),
      ],
    });
    final found = checkReleases(
      AiCorpus.fromTexts(base, {...texts, rel: fixtureText}),
      ai,
    );
    expect(blockingReleaseFindings(found), isEmpty);
    expect(found.where((f) => f.path == rel), isEmpty);
    expect(releaseQuestFile(path, questsDir: p.join(ai, 'quests')), isNull);
    expect(releaseQuestFile(path), ('tom_uam', 'live'));
    // The real quest's own error still counts.
    final q = cleanQuests();
    file(q, 'tom_uam').add(todo('bad', x: {'product': 'away'}));
    final (ai2, texts2) = build(q, p.join(base, 'second'), base);
    final found2 = checkReleases(
      AiCorpus.fromTexts(base, {...texts2, rel: fixtureText}),
      ai2,
    );
    expect(
      blockingReleaseFindings(found2).map((f) => f.kind),
      contains('productUnknown'),
    );
  });

  test('AIBBAS-TRL-4: a release todo in another group: releaseInGroup', () {
    final q = mutate(
      (q) => file(q, 'tom_uam').add(todo('outer', members: ['rel'])),
    );
    expect(kinds(q), ['releaseInGroup']);
  });

  test('AIBBAS-TRL-5: two release todos for one release', () {
    final q = mutate(
      (q) => file(q, 'tom_uam').add(
        todo(
          'rel2',
          members: ['c1x'],
          x: {
            'group_kind': 'release',
            'release': 'tom_uam@1.1.0',
            'product': 'tom_uam',
          },
        ),
      ),
    );
    file(q, 'tom_uam').add(todo('c1x'));
    expect(kinds(q), ['releaseDuplicate']);
  });

  test('AIBBAS-TRL-6: a release phase todo in two release todos', () {
    final q = mutate(
      (q) => file(q, 'tom_uam').add(
        todo(
          'rel2',
          members: ['ph-work'],
          x: {
            'group_kind': 'release',
            'release': 'tom_uam@1.2.0',
            'product': 'tom_uam',
          },
        ),
      ),
    );
    expect(kinds(q), ['groupInTwoReleases', 'releasePhaseMembership']);
  });

  test('AIBBAS-TRL-7: a group in two release todos: groupInTwoReleases', () {
    final q = mutate(
      (q) => file(q, 'tom_uam').addAll([
        todo(
          'rel2',
          members: ['g'],
          x: {
            'group_kind': 'release',
            'release': 'tom_uam@1.2.0',
            'product': 'tom_uam',
          },
        ),
        todo('g', members: ['c9']),
        todo('c9'),
      ]),
    );
    listOf(item(q, 'tom_uam', 'ph-work'), 'comprised_of').add('g');
    (listOf(item(q, 'tom_uam', 'ph-work'), 'phases')[1]! as List<Object?>).add(
      'g',
    );
    expect(kinds(q), ['groupInTwoReleases']);
  });

  test('AIBBAS-TRL-8: product mismatch along a release; releaseFields', () {
    var q = mutate(
      (q) => item(q, 'tom_uam', 'w1')['product'] = 'tom_uam_admin',
    );
    (q['tom_uam']!['products']! as List<Object?>).add('tom_uam_admin');
    expect(kinds(q), ['productMismatch']);
    q = mutate((q) => item(q, 'tom_uam', 'rel')['release'] = 'tom_core@1.1.0');
    expect(kinds(q), ['releaseFields']);
    q = mutate((q) => item(q, 'tom_uam', 'rel').remove('product'));
    expect(kinds(q), contains('releaseFields'));
  });

  test('AIBBAS-TRL-9: a product the quest.yaml does not declare', () {
    final q = mutate(
      (q) => item(q, 'tom_uam', 'c1')['product'] = 'tom_nothing',
    );
    expect(kinds(q), ['productUnknown']);
  });

  test('AIBBAS-TRL-10: pointers: deleted, stale, to a pointer, cycle, '
      'id mismatch, missing', () {
    // deleted: the record moved to the -deleted sibling
    var q = cleanQuests();
    var core = file(q, 'tom_core');
    final gone = core.removeAt(0);
    q['tom_core']!['todos-deleted.tom_core.todo.yaml'] = [
      {...gone, 'status': 'cancelled'},
    ];
    expect(kinds(q), ['refDeleted']);
    // stale: renamed, the stub left in the -deleted file
    q = cleanQuests();
    core = file(q, 'tom_core');
    core[0]['id'] = 'core-api2';
    q['tom_core']!['todos-deleted.tom_core.todo.yaml'] = [
      {
        'id': 'core-api',
        'title': 'core-api: renamed to core-api2',
        'status': 'cancelled',
        'description': 'Renamed 2026-12-07 to core-api2.',
      },
    ];
    expect(kinds(q), ['refStale']);
    // pointer to a pointer
    q = mutate(
      (q) => file(q, 'tom_core')[0] = pointer('core-api', 'tom_specs'),
    );
    q['tom_specs'] = {
      'todos.tom_specs.todo.yaml': [todo('core-api')],
    };
    expect(kinds(q), ['refToRef']);
    // a cycle through a pointer
    q = mutate((q) => file(q, 'tom_core').add(pointer('loop', 'tom_uam')));
    file(q, 'tom_uam').add(todo('loop', members: ['core-api']));
    listOf(item(q, 'tom_core', 'core-api'), 'comprised_of').add('loop');
    expect(kinds(q), ['refCycle']);
    // an id other than the record's
    q = mutate(
      (q) => file(q, 'tom_uam').add({'id': 'other', 'ref': 'tom_core/k1'}),
    );
    expect(kinds(q), ['refIdMismatch']);
    // a missing record
    q = mutate((q) => file(q, 'tom_uam').add(pointer('nothing', 'tom_core')));
    expect(kinds(q), ['refMissing']);
  });

  test('AIBBAS-TRL-11: two candidates groups for one product', () {
    final q = mutate(
      (q) => file(q, 'tom_uam').addAll([
        todo(
          'cand2',
          members: ['c2'],
          x: {'group_kind': 'candidates', 'product': 'tom_uam'},
        ),
        todo('c2'),
      ]),
    );
    expect(kinds(q), ['candidatesDuplicate']);
  });

  test('AIBBAS-TRL-12: a todo in two candidates groups, also nested', () {
    var q = mutate(
      (q) => file(q, 'tom_uam').add(
        todo(
          'cand2',
          members: ['c1'],
          x: {'group_kind': 'candidates', 'product': 'tom_uam'},
        ),
      ),
    );
    expect(kinds(q), contains('candidateInTwoGroups'));
    // Through a nested group: c3 sits in the change-set group of cand too.
    q = mutate(
      (q) => file(q, 'tom_core').add(
        todo(
          'ccand',
          members: ['tom_uam/c3'],
          x: {'group_kind': 'candidates', 'product': 'tom_core'},
        ),
      ),
    );
    expect(kinds(q), ['candidateInTwoGroups']);
  });

  test('AIBBAS-TRL-13: change-set groups', () {
    var q = mutate((q) => item(q, 'tom_uam', 'chs').remove('release'));
    expect(kinds(q), ['releaseFields']);
    q = mutate((q) {
      file(q, 'tom_uam').add(
        todo(
          'chs2',
          members: ['c4'],
          x: {
            'group_kind': 'change_set',
            'release': 'tom_uam@1.2.0',
            'product': 'tom_uam',
          },
        ),
      );
      file(q, 'tom_uam').add(todo('c4'));
      listOf(item(q, 'tom_uam', 'cand'), 'comprised_of').add('chs2');
    });
    expect(kinds(q), ['changeSetDuplicate']);
    q = mutate(
      (q) => listOf(item(q, 'tom_uam', 'cand'), 'comprised_of').remove('chs'),
    );
    expect(kinds(q), ['changeSetMembership']);
  });

  test('AIBBAS-TRL-14: processes warn, never count', () {
    Json proc(Quests q, String tid) =>
        listOf(item(q, 'tom_uam', tid), 'processes')[0]! as Json;
    var q = mutate((q) => proc(q, 'w2')['status'] = 'in-negotiation');
    expect(kinds(q), isEmpty, reason: 'warnings never count');
    expect(kinds(q, errorsOnly: false), ['flowStatusUnknown']);
    q = mutate((q) => proc(q, 'rel')['position'] = 'plan/nothing');
    expect(kinds(q, errorsOnly: false), ['processPositionUnknown']);
    q = mutate(
      (q) => proc(q, 'rel')['position'] = {
        'levels': [
          {
            'process': 'release_cycle',
            'phase': 'build',
            'step': 'code',
            'substep': 'x',
          },
        ],
      },
    );
    expect(kinds(q, errorsOnly: false), ['processPositionUnknown']);
    q = mutate(
      (q) => proc(q, 'rel')['position'] = {
        'levels': [
          {'process': 'release_cycle', 'phase': 'plan', 'step': 'g1'},
          {'process': 'other', 'phase': 'zz'},
        ],
      },
    );
    expect(
      kinds(q, errorsOnly: false),
      isEmpty,
      reason: "a gate is a step; another process's level is not judged",
    );
    q = mutate(
      (q) => item(q, 'tom_uam', 'c1')['processes'] = [
        {'process': 'unknown', 'status': 'x'},
      ],
    );
    expect(kinds(q, errorsOnly: false), ['flowDefinitionMissing']);
    q = mutate(
      (q) => item(q, 'tom_uam', 'c1')['processes'] = [
        {'process': 'release_cycle', 'status': 'x'},
      ],
    );
    expect(kinds(q, errorsOnly: false), [
      'flowDefinitionMissing',
    ], reason: 'a status without a flow facet');
  });

  test('AIBBAS-TRL-15: phases against comprised_of and dependencies', () {
    void phases(Quests q, String tid, List<List<String>> value) =>
        item(q, 'tom_uam', tid)['phases'] = value;
    var q = mutate(
      (q) => phases(q, 'ph-work', [
        ['w1', 'w2'],
        ['w2'],
      ]),
    );
    expect(kinds(q), ['phasesMembers']);
    q = mutate(
      (q) => phases(q, 'ph-work', [
        ['w1'],
      ]),
    );
    expect(kinds(q), ['phasesMembers']);
    q = mutate(
      (q) => phases(q, 'ph-work', [
        ['w2'],
        ['w1'],
      ]),
    );
    expect(kinds(q), ['phaseDependency']);
    q = mutate(
      (q) => phases(q, 'c1', [
        ['c1'],
      ]),
    );
    expect(kinds(q), ['phasesMembers'], reason: 'phases on no group');
  });

  test('AIBBAS-TRL-16: an unlisted scope.projects entry warns', () {
    final q = mutate(
      (q) => item(q, 'tom_uam', 'c1')['scope'] = {
        'projects': ['tom_uam_server', 'nothing_here'],
      },
    );
    expect(kinds(q, projects: {'tom_uam_server'}), isEmpty);
    expect(kinds(q, projects: {'tom_uam_server'}, errorsOnly: false), [
      'projectUnknown',
    ]);
    expect(
      kinds(q, errorsOnly: false),
      isEmpty,
      reason: 'no listing, no warning',
    );
  });

  final schemaRoot = tomRootWithSchemas();
  test(
    'AIBBAS-TRL-17: the todo and flow facet schemas take the release model',
    () {
      JsonSchema load(String name) => JsonSchema.create(
        jsonDecode(
              File(
                p.join(schemaRoot!, '_ai', 'schemas', 'yaml', name),
              ).readAsStringSync(),
            )
            as Object,
      );
      final todos = load('todo.schema.json');
      final facets = load('flow-facet.schema.json');
      // Draft7Validator without a format checker: formats are not judged.
      bool ok(JsonSchema s, Object? data) =>
          s.validate(data, validateFormats: false).isValid;

      for (final quest in cleanQuests().values) {
        for (final MapEntry(key: name, value: entries) in quest.entries) {
          if (name == 'products') continue;
          expect(ok(todos, {'todos': entries}), isTrue, reason: name);
        }
      }
      final full = todo(
        'full',
        status: 'failed',
        x: {
          'work_analysis': 'how',
          'product': 'tom_uam',
          'change_item': 'tom_uam@1.1.0#CHI-ITEM-3',
          'remind_target': 'tom_uam/default',
          'remind_prompt': 'r',
          'guidelines_text': 'g',
          'revisioning_mode': 'main',
          'review': 'no_review',
          'origin_correlation_id': 'o',
          'internal_correlation_id': 'i',
          'spec': {
            'provider': 'tom_core',
            'form': 'change',
            'changeItems': ['tom_core@2.0.0#CHI-ITEM-1'],
            'generated': [
              {'todo': 'tom_core/k1', 'flowStatus': 'filed'},
            ],
          },
          'on_done': {'instructions': 'x', 'finished_prompt': 'y'},
          'on_event': [
            {
              'when': 'flow',
              'flow': 'negotiation',
              'to': 'agreed',
              'action': ['dependency_update'],
            },
          ],
          'processes': [
            {
              'process': 'negotiation',
              'status': 'sent',
              'history': [
                {
                  'status': 'drafted',
                  'at': '2026-12-07T10:00+01:00',
                  'by': 'agent',
                },
              ],
            },
          ],
        },
      );
      final issue = <String, Object?>{
        'id': 'UAM-alghAb',
        'item_types': ['issue'],
        'description': 'x',
        'status': 'not-started',
        'issue': {
          'severity': 'high',
          'reporter': {'login': 'al'},
          'report': {'repo': 'al-the-bear/tom_uam', 'number': 4},
          'tests': [
            {'project': 'tom_uam', 'scanned': '2026-12-07'},
          ],
          'change_items': ['tom_uam@1.1.0#CHI-ITEM-3'],
          'candidate': 'tom_uam/c1',
        },
      };
      final dependency = <String, Object?>{
        'id': 'DEP-3',
        'item_types': ['dependency-change'],
        'title': 'Tenant export API',
        'description': 'x',
        'status': 'not-started',
        'spec': {
          'provider': 'PRV-PROV-1',
          'form': 'candidate',
          'changeItems': ['tom_uam@1.1.0#CHI-ITEM-1'],
        },
      };
      expect(
        ok(todos, {
          'todos': [full, issue, dependency, pointer('x1', 'tom_core')],
        }),
        isTrue,
      );
      for (final bad in <Json>[
        {'id': 'x1', 'ref': 'tom_core/x1', 'status': 'completed'},
        {...todo('x2'), 'ref': 'tom_core/x2'},
        {
          ...issue,
          'item_types': ['todo'],
        },
        {...todo('ab'), 'id': 'UAM-alghAb'},
        {...todo('x3'), 'group_kind': 'feature'},
        {...todo('x4'), 'release': 'tom_uam'},
        {
          ...todo('x5'),
          'processes': [
            {
              'process': 'p',
              'history': [
                {'at': '2026-12-07'},
              ],
            },
          ],
        },
        {
          ...issue,
          'issue': {'severity': 'urgent'},
        },
        {
          ...dependency,
          'item_types': ['todo'],
        },
        {...todo('x6'), 'id': 'DEP-3'},
        {...dependency, 'id': 'DEP-0'},
        {...todo('x7'), 'change_item': 'tom_uam@1.1.0#3'},
      ]) {
        expect(
          ok(todos, {
            'todos': [bad],
          }),
          isFalse,
          reason: '$bad',
        );
      }

      expect(ok(facets, negotiation), isTrue);
      final tracking = <String, Object?>{
        'id': 'tracking',
        'statuses': [
          for (final s in ['filed', 'accepted', 'delivered', 'refused'])
            {
              'id': s,
              'label': '${s[0].toUpperCase()}${s.substring(1)}',
              'end': s == 'delivered' || s == 'refused',
            },
        ],
        'start': 'filed',
        'transitions': [
          {
            'from': 'filed',
            'to': 'accepted',
            'by': ['tool'],
          },
        ],
        'endMapping': {'delivered': 'completed', 'refused': 'cancelled'},
      };
      expect(ok(facets, tracking), isTrue);
      final reopened = {
        ...tracking,
        'transitions': [
          ...tracking['transitions']! as List<Object?>,
          {
            'from': 'refused',
            'to': 'filed',
            'by': ['user'],
            'reopen': true,
          },
        ],
      };
      expect(ok(facets, reopened), isTrue);
      for (final bad in <Json>[
        {
          ...negotiation,
          'endMapping': {'agreed': 'done'},
        },
        {
          ...negotiation,
          'transitions': [
            {
              'from': 'a',
              'to': 'b',
              'by': ['robot'],
            },
          ],
        },
        {
          for (final e in negotiation.entries)
            if (e.key != 'start') e.key: e.value,
        },
        {...negotiation, 'historyLimit': 0},
        {
          ...negotiation,
          'statuses': [
            {'id': 'x'},
          ],
        },
        {...negotiation, 'reopen': true},
        {
          ...negotiation,
          'transitions': [
            {
              'from': 'a',
              'to': 'b',
              'by': ['user'],
              'reopen': 'yes',
            },
          ],
        },
      ]) {
        expect(ok(facets, bad), isFalse, reason: '$bad');
      }
    },
    skip: schemaRoot == null ? 'no _ai/schemas above the package' : false,
  );

  test('AIBBAS-TRL-18: Dart and npm names are listed', () {
    final names = listed({
      'pkgs/folder_a/pubspec.yaml': 'name: dart_pkg\n',
      'pkgs/folder_b/package.json': '{"name": "npm_pkg"}\n',
    });
    expect(names, containsAll(['dart_pkg', 'folder_a', 'npm_pkg', 'folder_b']));
  });

  test('AIBBAS-TRL-19: a project of every language is listed', () {
    final markers = {
      'tom_som_python_runtime/pyproject.toml': "[project]\nname = 'x'\n",
      'py_setup/setup.py': '',
      'py_cfg/setup.cfg': '',
      'tom_som_java_runtime/pom.xml': '<project/>\n',
      'java_gradle/build.gradle': '',
      'kotlin_gradle/build.gradle.kts': '',
      'tom_som_go_runtime/go.mod': 'module x\n',
      'tom_som_rust_runtime/Cargo.toml': '[package]\n',
      'tom_som_c_runtime/CMakeLists.txt': '',
      'tom_som_cpp_runtime/meson.build': "project('x', 'cpp')\n",
      'ts_only/tsconfig.json': '{}\n',
      'buildkit_only/buildkit.yaml': '',
    };
    final names = listed(markers);
    expect(names, containsAll(markers.keys.map((r) => r.split('/').first)));
  });

  test('AIBBAS-TRL-20: a plain folder is not a project', () {
    final names = listed({'docs/README.md': '# x\n', 'lib/src/a.txt': 'x\n'});
    expect(names.intersection({'docs', 'lib', 'src'}), isEmpty);
  });

  test('AIBBAS-TRL-21: skipped folders are not read', () {
    final names = listed({
      'app/node_modules/dep/package.json': '{"name": "dep"}\n',
      'app/build/gen/go.mod': 'module gen\n',
      'app/.dart_tool/p/pubspec.yaml': 'name: copy\n',
      'clone@release-1.0.0/pkg/Cargo.toml': '[package]\n',
    });
    expect(names.intersection({'dep', 'gen', 'copy', 'pkg'}), isEmpty);
  });

  test('AIBBAS-TRL-22: the walk enters six levels below a root, no more', () {
    final names = listed({
      'a/b/c/d/e/six/go.mod': '',
      'a/b/c/d/e/f/seven/go.mod': '',
    });
    expect(names, contains('six'));
    expect(names, isNot(contains('seven')));
  });

  test('AIBBAS-TRL-23: a linked folder is not entered; a linked marker '
      'file counts (os.walk)', () {
    final root = tmp.createTempSync('links-').path;
    final away = p.join(tmp.path, 'away', 'linked_pkg');
    Directory(away).createSync(recursive: true);
    File(p.join(away, 'pubspec.yaml')).writeAsStringSync('name: via_link\n');
    Link(p.join(root, 'linked_pkg')).createSync(away);
    Directory(p.join(root, 'marker_link')).createSync();
    Link(
      p.join(root, 'marker_link', 'go.mod'),
    ).createSync(p.join(away, 'pubspec.yaml'));
    final names = listedProjects([root]);
    expect(names, isNot(contains('via_link')));
    expect(names, contains('marker_link'));
  });

  test('AIBBAS-TRL-24: a pubspec name with a non-ASCII letter is read whole '
      '(Python \\w)', () {
    final names = listed({'x/pubspec.yaml': 'name: café_pkg\n'});
    expect(names, contains('café_pkg'));
  });

  test('AIBBAS-TRL-25: values read as Python str() and iteration do', () {
    expect(pyStr(null), 'None');
    expect(pyStr(true), 'True');
    expect(pyStr(3), '3');
    expect(pyStr(['a', 1]), "['a', 1]");
    // comprised_of as a string: Python iterates its characters.
    final q = mutate((q) {
      file(
        q,
        'tom_uam',
      ).add(todo('odd', x: {'comprised_of': 'ab', 'status': 'group'}));
      file(q, 'tom_uam').addAll([todo('a'), todo('b')]);
    });
    expect(kinds(q), isEmpty);
  });

  test('AIBBAS-TRL-26: a rename stub title with one final newline still '
      'leads on (Python \$)', () {
    final q = cleanQuests();
    file(q, 'tom_core')[0]['id'] = 'core-api2';
    q['tom_core']!['todos-deleted.tom_core.todo.yaml'] = [
      {
        'id': 'core-api',
        'title': 'core-api: renamed to core-api2\n',
        'status': 'cancelled',
      },
    ];
    expect(kinds(q), ['refStale']);
  });

  test('AIBBAS-TRL-27: finding paths are relative to the Tom root', () {
    final q = mutate(
      (q) => item(q, 'tom_uam', 'c1')['product'] = 'tom_nothing',
    );
    final found = run(q);
    expect(found, hasLength(1));
    expect(found.single.path, startsWith('case_'));
    expect(
      found.single.path,
      endsWith('/_ai/quests/tom_uam/todos.tom_uam.todo.yaml'),
    );
    expect(found.single.todoId, 'c1');
  });

  test('AIBBAS-TRL-28: the rules split errors and warnings', () async {
    final q = mutate((q) {
      item(q, 'tom_uam', 'c1')['product'] = 'tom_nothing';
      (listOf(item(q, 'tom_uam', 'w2'), 'processes')[0]! as Json)['status'] =
          'in-negotiation';
    });
    build(q, tmp.path, tmp.path);
    forgetCorpusCaches();
    Future<List<RuleFinding>> check(CheckRule rule) => rule.check(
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
    const errors = AiReleasesRule();
    const warnings = AiReleasesAdvisoryRule();
    expect(errors.severity, CheckSeverity.error);
    expect(warnings.severity, CheckSeverity.warning);
    expect(warnings.inputs.deterministic, isFalse);
    expect((await check(errors)).map((f) => f.code), [
      'ai.releases.productUnknown',
    ]);
    expect((await check(warnings)).map((f) => f.code), [
      'ai.releases-advisory.flowStatusUnknown',
    ]);
    forgetCorpusCaches();
  });
}
