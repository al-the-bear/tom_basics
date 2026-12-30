/// The todo rules. Ported from the agent container's `_bin/check_todo_model.py`
/// and `_bin/check_todo_blocks.py`.
///
/// - `todos.model-schema` (project, on `tom_todo_model`): the shared todo
///   model and the workspace todo schema (`_ai/schemas/yaml/todo.schema.json`)
///   agree — the `TomTodoStatus` and `TomTodoPriority` wire names and the
///   schema's `status` / `priority` enums (`.status`, `.priority`), the item
///   model's field set (`TomItem.fields`) and the schema's todo properties
///   (`.fields`), `required` exactly `id`, `description`, `status` with every
///   other field optional and admitting null (`.optional`), the id patterns
///   (`tomTodoIdPattern`, `tomIssueIdPattern`, `tomDependencyChangeIdPattern`,
///   `.id`), and the published copies of the schema byte for byte (`.copy`).
///   A generated todo schema (the Tom AI Object Models') is read alike: its
///   record under its class name, its id patterns inline in the rules.
/// - `todos.blocks` (repository, on `_ai`): a blocked todo whose every
///   condition is met (`.ready`), a met entry left in `blocked_by` /
///   `blocked_until` (`.stale`), a `blocked_by` naming no todo
///   (`.unknown-blocker`), an unreadable `blocked_until` (`.unparseable`), an
///   `on_done` target that exists nowhere or a retired `on_done` action
///   (`.on-done`). `blocked_by` is met when each named todo is completed or
///   cancelled (live or archived, `<quest>/<id>` in another quest);
///   `blocked_until` (`<package> >= <x.y.z>`) when pub.dev's newest stable
///   version satisfies it — unknown, never met, when pub.dev cannot be read.
///   Warnings by default: a met condition is a prompt to look.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'package_docs.dart' show stringList;

final _comment = RegExp(r'//[^\n]*');

/// The wire strings of the Dart enum [name] in [source]: the `value('wire')`
/// constants before the enum's first `;`.
List<String> enumWires(String source, String name) {
  final code = source.replaceAll(_comment, '');
  final start = RegExp(
    '\\benum\\s+${RegExp.escape(name)}\\s*\\{',
  ).firstMatch(code);
  if (start == null) return const [];
  var body = code.substring(start.end);
  final end = body.indexOf(';');
  if (end >= 0) body = body.substring(0, end);
  return [
    for (final m in RegExp(r"\b\w+\(\s*'([^']*)'\s*\)").allMatches(body))
      m.group(1)!,
  ];
}

/// The item model's flat field set: the first `Set<String> fields = {...};`
/// after `class TomItem {`.
List<String> itemFields(String source) {
  final code = source.replaceAll(_comment, '');
  final start = RegExp(r'\bclass\s+TomItem\s*\{').firstMatch(code);
  if (start == null) return const [];
  final m = RegExp(
    r'\bSet<String>\s+fields\s*=\s*\{(.*?)\}\s*;',
    dotAll: true,
  ).firstMatch(code.substring(start.end));
  if (m == null) return const [];
  return [
    for (final q in RegExp("'([^']*)'").allMatches(m.group(1)!)) q.group(1)!,
  ];
}

/// The value of the Dart constant `const String <name> = r'...';`.
String? dartPatternConstant(String source, String name) => RegExp(
  "const\\s+String\\s+$name\\s*=\\s*r'([^']*)'\\s*;",
).firstMatch(source)?.group(1);

/// The schema's todo record: `$defs/todo` (the hand-kept schema), else the
/// definition the file's `todos` entries refer to — the `else` branch when
/// pointer entries stand beside the records (the generated schema names it
/// after its class).
Map<String, Object?>? _todoDef(Map<String, Object?> schema) {
  final defs = (schema[r'$defs'] ?? schema['definitions']) as Map?;
  if (defs?['todo'] case final Map<String, Object?> todo) return todo;
  final items =
      ((schema['properties'] as Map?)?['todos'] as Map?)?['items'] as Map?;
  final ref = (items?['else'] as Map?)?[r'$ref'] ?? items?[r'$ref'];
  if (ref is! String) return null;
  return defs?[ref.split('/').last] as Map<String, Object?>?;
}

/// Whether the property schema [def] admits null: `null` among its types,
/// or a `{type: null}` branch of its `anyOf` (an optional reference).
bool _admitsNull(Map<Object?, Object?> def) {
  final types = def['type'] is List ? def['type'] as List : [def['type']];
  if (types.contains('null')) return true;
  return ((def['anyOf'] as List?) ?? const []).any(
    (b) => b is Map && b['type'] == 'null',
  );
}

/// The id pattern the todo's `allOf` rule for the item type [type] sets:
/// the rule whose `if` asks `item_types` to contain exactly [type] (the
/// generated schema states the issue and dependency change ids there,
/// without a definition of their own).
String? _typedIdPattern(Map<String, Object?> todo, String type) {
  for (final rule in (todo['allOf'] as List?) ?? const []) {
    if (rule is! Map) continue;
    final contains =
        ((((rule['if'] as Map?)?['properties'] as Map?)?['item_types']
                as Map?)?['contains']
            as Map?)?['const'];
    if (contains != type) continue;
    final pattern =
        ((((rule['then'] as Map?)?['properties'] as Map?)?['id']
            as Map?)?['pattern']);
    if (pattern != null) return '$pattern';
  }
  return null;
}

/// The schema's todo id pattern: `id.pattern`, else the end of the `else`
/// chain of the todo's `allOf` conditionals.
String? schemaTodoIdPattern(Map<String, Object?> schema) {
  final todo = _todoDef(schema) ?? const {};
  final id = ((todo['properties'] as Map?)?['id'] as Map?) ?? const {};
  if (id['pattern'] != null) return '${id['pattern']}';
  for (final rule in (todo['allOf'] as List?) ?? const []) {
    var branch = rule is Map ? rule['else'] : null;
    while (branch is Map) {
      final pattern =
          ((branch['properties'] as Map?)?['id'] as Map?)?['pattern'];
      if (pattern != null) return '$pattern';
      branch = branch['else'];
    }
  }
  return null;
}

/// The fields the model's change added as optional.
const additiveOptionalFields = [
  'due',
  'estimate',
  'item_types',
  'summary',
  'flag',
  'start',
  'reminders',
  'categories',
  'related',
  'assignees',
  'memberships',
  'source',
  'edited_by',
  'body_type',
  'body',
  'presentation',
  'template',
  'children',
  'people',
  'mail',
  'ref',
  'work_analysis',
  'product',
  'release',
  'release_phase',
  'change_item',
  'phases',
  'group_kind',
  'work_type',
  'remind_target',
  'remind_prompt',
  'spec',
  'origin_correlation_id',
  'internal_correlation_id',
  'guidelines_text',
  'revisioning_mode',
  'review',
  'on_event',
  'processes',
  'issue',
];

const _required = ['id', 'description', 'status'];

/// The findings of the model's sources against the schema: `(kind,
/// message)`. [model] is `todo.dart` and `item.dart` together; [ids],
/// [issue], [release] the sources of the id patterns.
List<(String, String)> todoModelFindings({
  required String model,
  required Map<String, Object?> schema,
  String ids = '',
  String issue = '',
  String release = '',
}) {
  final out = <(String, String)>[];
  final todo = _todoDef(schema);
  if (todo == null) {
    return const [('schema', 'the schema has no `todo` definition')];
  }
  final properties =
      (todo['properties'] as Map?)?.cast<String, Object?>() ?? {};
  for (final (kind, enumName, prop) in const [
    ('status', 'TomTodoStatus', 'status'),
    ('priority', 'TomTodoPriority', 'priority'),
  ]) {
    final wires = enumWires(model, enumName);
    final wire = [
      for (final v
          in ((properties[prop] as Map?)?['enum'] as List?) ?? const [])
        if (v != null) '$v',
    ];
    for (final v in wires) {
      if (!wire.contains(v)) {
        out.add((
          kind,
          '`$v` is a $enumName value the schema\'s `$prop` enum does not list',
        ));
      }
    }
    for (final v in wire) {
      if (!wires.contains(v)) {
        out.add((
          kind,
          '`$v` is in the schema\'s `$prop` enum and not a $enumName value',
        ));
      }
    }
  }
  final fields = itemFields(model);
  for (final f in fields) {
    if (!properties.containsKey(f)) {
      out.add(('fields', 'model field `$f` is not a schema property'));
    }
  }
  for (final prop in properties.keys) {
    if (!fields.contains(prop)) {
      out.add((
        'fields',
        'schema property `$prop` is not a field of the item model; add it to TomItem.fields (tom_todo_model)',
      ));
    }
  }
  final required = [
    for (final r in (todo['required'] as List?) ?? const []) '$r',
  ];
  if (!(required.toSet().containsAll(_required) &&
      _required.toSet().containsAll(required))) {
    out.add((
      'optional',
      '`required` is $required, not $_required — the shared model\'s change was additive',
    ));
  }
  for (final f in additiveOptionalFields) {
    if (required.contains(f)) {
      out.add(('optional', '`$f` is required; it was added optional'));
    }
    final def = properties[f];
    if (def is! Map) continue;
    if (!_admitsNull(def)) {
      out.add((
        'optional',
        '`$f` does not admit null, as the schema\'s other optional fields do',
      ));
    }
  }
  final idModel = dartPatternConstant(ids, 'tomTodoIdPattern');
  final idWire = schemaTodoIdPattern(schema);
  if (idModel == null) {
    out.add(('id', 'tomTodoIdPattern was not found in todo_ids.dart'));
  } else if (idWire != idModel) {
    out.add((
      'id',
      'the schema\'s id pattern `$idWire` is not the model\'s tomTodoIdPattern `$idModel`',
    ));
  }
  final defs = (schema[r'$defs'] as Map?) ?? const {};
  for (final (def, type, constant, source, file) in [
    ('issueId', 'issue', 'tomIssueIdPattern', issue, 'item_issue.dart'),
    (
      'dependencyChangeId',
      'dependency-change',
      'tomDependencyChangeIdPattern',
      release,
      'todo_release.dart',
    ),
  ]) {
    final wire = (defs[def] as Map?)?['pattern'] ?? _typedIdPattern(todo, type);
    if (wire == null) continue;
    final m = dartPatternConstant(source, constant);
    if (m == null) {
      out.add(('id', '$constant was not found in $file'));
    } else if ('$wire' != m) {
      out.add((
        'id',
        'the schema\'s $def pattern `$wire` is not the model\'s $constant `$m`',
      ));
    }
  }
  return out;
}

/// `todos.model-schema`.
class TodoModelSchemaRule extends CheckRule {
  const TodoModelSchemaRule();

  @override
  String get id => 'todos.model-schema';

  @override
  int get version => 1;

  @override
  String get title =>
      'The shared todo model and the workspace todo schema agree';

  @override
  String get rationale =>
      'Webwork D8 §2.2: one todo model is the single source for every '
      'todo-shaped store; the schema once gained a status the model lacked '
      'and nobody noticed (_bin/check_todo_model.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  /// It reads the schema in `_ai` and its published copies: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'lib/src/*.dart'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'package',
      defaultValue: 'tom_todo_model',
      description: 'The package holding the shared todo model.',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'schema',
      defaultValue: '_ai/schemas/yaml/todo.schema.json',
      description: 'The workspace todo schema, relative to the Tom root.',
      levels: {ConfigOrigin.workspace},
    ),
    RuleParameter(
      'publishedCopies',
      defaultValue: [
        '../../modules_forge/.tom/json-schema/todo/todo.schema.json',
      ],
      description:
          'Copies of the schema published beside other schemas, relative to '
          'the package: each byte for byte the schema.',
      levels: {ConfigOrigin.workspace},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final name = RegExp(
      r'^name:\s*(\S+)',
      multiLine: true,
    ).firstMatch(s.text('${prefix}pubspec.yaml') ?? '')?.group(1);
    if (name != (context.parameters['package'] ?? 'tom_todo_model')) {
      return const [];
    }
    String src(String f) => s.text('${prefix}lib/src/$f') ?? '';
    final schemaRel =
        '${context.parameters['schema'] ?? '_ai/schemas/yaml/todo.schema.json'}';
    final schemaFile = File(p.join(s.tomRoot, schemaRel));
    if (!schemaFile.existsSync()) {
      throw RuleCannotRun('the todo schema $schemaRel is not here');
    }
    final schemaBytes = schemaFile.readAsBytesSync();
    final schema = jsonDecode(utf8.decode(schemaBytes)) as Map<String, Object?>;
    final model = '${src('todo.dart')}\n${src('item.dart')}';
    if (enumWires(model, 'TomTodoStatus').length < 5 ||
        itemFields(model).length < 9) {
      throw const RuleCannotRun(
        'the model did not parse (TomTodoStatus, TomItem.fields): refusing '
        'to call an empty comparison clean',
      );
    }
    final out = [
      for (final (kind, message) in todoModelFindings(
        model: model,
        schema: schema,
        ids: src('todo_ids.dart'),
        issue: src('item_issue.dart'),
        release: src('todo_release.dart'),
      ))
        RuleFinding('todos.model-schema.$kind', message, file: schemaRel),
    ];
    for (final copy in stringList(
      context.parameters['publishedCopies'],
      const [],
    )) {
      final file = File(
        p.normalize(p.join(s.absolute(context.scope.path), copy)),
      );
      final rel = p.relative(file.path, from: s.tomRoot);
      if (!file.existsSync()) {
        out.add(
          RuleFinding(
            'todos.model-schema.copy',
            'the published copy $rel is missing',
            file: schemaRel,
            evidence: rel,
          ),
        );
      } else if (!_same(file.readAsBytesSync(), schemaBytes)) {
        out.add(
          RuleFinding(
            'todos.model-schema.copy',
            'the published copy $rel differs from $schemaRel: copy the schema over it',
            file: rel,
            evidence: rel,
          ),
        );
      }
    }
    return out;
  }
}

bool _same(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

final _condition = RegExp(r'^\s*([a-z0-9_]+)\s*(>=|>)\s*(\d+\.\d+\.\d+)\s*$');
const _done = {'completed', 'cancelled'};

/// An archived, deleted or suggested sibling: no live todo list.
bool _sibling(String file) {
  final first = p.basename(file).split('.').first;
  return first.endsWith('-archived') ||
      first.endsWith('-deleted') ||
      first.contains('-suggested');
}

List<Map<Object?, Object?>> _todos(String? text) {
  if (text == null) return const [];
  try {
    final doc = loadYaml(text);
    if (doc is! Map) return const [];
    return [
      for (final t in (doc['todos'] as List?) ?? const [])
        if (t is Map && t['id'] != null) t.cast<Object?, Object?>(),
    ];
  } on YamlException {
    return const [];
  }
}

/// The newest stable, unretracted version of [package] (else the newest);
/// null when pub.dev cannot be read or has no such package.
Future<String?> _latest(PubDevIndex index, String package) async {
  try {
    final pkg = await index.package(package);
    if (pkg == null || pkg.versions.isEmpty) return null;
    final live = pkg.versions.where((v) => !v.retracted).toList();
    final stable = live.where((v) => !v.version.contains('-')).toList();
    return (stable.isNotEmpty
            ? stable
            : live.isNotEmpty
            ? live
            : pkg.versions)
        .last
        .version;
  } on PubDevUnavailable {
    return null;
  }
}

/// `todos.blocks`.
class TodoBlocksRule extends CheckRule {
  const TodoBlocksRule({this.index});

  /// Where published versions come from (tests); default pub.dev.
  final PubDevIndex? index;

  @override
  String get id => 'todos.blocks';

  @override
  int get version => 1;

  @override
  String get title =>
      'No blocked todo waits on a condition already met; on_done targets exist';

  @override
  String get rationale =>
      'quest_todos.md: blocked_by / blocked_until are the lines a program '
      'reads; a condition becomes true while nobody rereads the todo '
      '(_bin/check_todo_blocks.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(repositoryKinds: {'ai'});

  @override
  CheckSeverity get severity => CheckSeverity.warning;

  /// It reads pub.dev: never cached.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['quests/**.todo.yaml'], deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final files = s.glob('quests/*/*.todo.yaml');
    final statuses = <String, Map<String, String>>{};
    final live = <(String, String, Map<Object?, Object?>)>[];
    for (final f in files) {
      final quest = f.substring(prefix.length).split('/')[1];
      final map = statuses.putIfAbsent(quest, () => {});
      for (final t in _todos(s.text(f))) {
        map['${t['id']}'] = '${t['status'] ?? ''}';
        if (!_sibling(f)) live.add((quest, f, t));
      }
    }
    final pub = index ?? HttpPubDevIndex();
    final out = <RuleFinding>[];
    RuleFinding finding(
      String code,
      String quest,
      Map<Object?, Object?> t,
      String file,
      String text,
    ) => RuleFinding(
      'todos.blocks.$code',
      '$quest/${t['id']} [${t['status']}]: $text',
      file: file,
      evidence: '${t['id']}',
    );
    for (final (quest, file, t) in live) {
      final status = '${t['status'] ?? ''}';
      final onDone = t['on_done'];
      if (status != 'cancelled' && onDone is Map) {
        final actions = onDone['action'] is List
            ? [for (final a in onDone['action'] as List) '$a']
            : const <String>[];
        for (final retired in const ['queue', 'none']) {
          if (actions.contains(retired)) {
            out.add(
              finding(
                'on-done',
                quest,
                t,
                file,
                'on_done action $retired no longer exists (unblock, notify)',
              ),
            );
          }
        }
        for (final target in (onDone['todos'] as List?) ?? const []) {
          final tq = '$target'.contains('/')
              ? '$target'.split('/').first
              : quest;
          final tid = '$target'.contains('/')
              ? '$target'.substring('$target'.indexOf('/') + 1)
              : '$target'.trim();
          if (statuses[tq]?[tid] == null) {
            out.add(
              finding(
                'on-done',
                quest,
                t,
                file,
                'on_done target $tq/$tid does not exist',
              ),
            );
          }
        }
      }
      if (_done.contains(status)) continue;
      final by = [for (final b in (t['blocked_by'] as List?) ?? const []) '$b'];
      final until = [
        for (final c in (t['blocked_until'] as List?) ?? const []) '$c',
      ];
      if (by.isEmpty && until.isEmpty) continue;
      var metAll = true, readable = false;
      final met = <String>[];
      for (final b in by) {
        String? st;
        if (b.contains('/')) {
          st = statuses[b.split('/').first]?[b.substring(b.indexOf('/') + 1)];
        } else if (statuses.containsKey(b)) {
          metAll = false; // a whole quest named: prose
          continue;
        } else {
          st = statuses[quest]?[b];
        }
        if (st == null) {
          out.add(
            finding(
              'unknown-blocker',
              quest,
              t,
              file,
              'blocked_by names an unknown id: $b',
            ),
          );
          metAll = false;
          continue;
        }
        readable = true;
        if (_done.contains(st)) {
          met.add('blocked_by $b ($st)');
        } else {
          metAll = false;
        }
      }
      for (final c in until) {
        final m = _condition.firstMatch(c);
        if (m == null) {
          out.add(
            finding(
              'unparseable',
              quest,
              t,
              file,
              'unparseable blocked_until: $c',
            ),
          );
          metAll = false;
          continue;
        }
        readable = true;
        final latest = await _latest(pub, m.group(1)!);
        if (latest == null) {
          metAll = false; // unknown, never met
          continue;
        }
        final cmp = comparePubVersions(latest, m.group(3)!);
        if (m.group(2) == '>=' ? cmp >= 0 : cmp > 0) {
          met.add('$c (pub.dev has $latest)');
        } else {
          metAll = false;
        }
      }
      if (!readable) continue;
      if (metAll && status == 'blocked') {
        out.add(
          finding(
            'ready',
            quest,
            t,
            file,
            'every condition is met (${met.join('; ')}): set it going',
          ),
        );
      } else if (met.isNotEmpty) {
        out.add(
          finding(
            'stale',
            quest,
            t,
            file,
            'met entries left in blocked_by / blocked_until: ${met.join('; ')}',
          ),
        );
      }
    }
    return out;
  }
}
