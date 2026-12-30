// JsonSchemaWriter (lib/src/json_schema_writer.dart) on the fixture model,
// checked with the workspace's JSON Schema validator
// (package:tom_aibuild_base/json_schema.dart, draft 2020-12):
//
// - JS-1 the root: $schema, $id and version from @SchemaIdentity, title,
//   description, properties in declaration order, required, openness, $defs;
// - JS-2 the field keywords: descriptions, patterns, enums, defaults, refined
//   types, optional means omitted or null;
// - JS-3 deterministic output;
// - JS-4 the hooks add and change keywords;
// - JS-5 the written schema is a valid draft 2020-12 schema;
// - JS-6 the good sample file validates, the bad one fails exactly where it
//   is wrong;
// - JS-7 a model read with other rules (no vocabulary): every field optional,
//   closed, opaque types any;
// - JS-8 an unknown root class is refused;
// - JS-9 an enum's doc comment is its description, none without one;
// - JS-10 the value keywords are written where they apply, the element lengths
//   on a list's items, and the schema is a valid draft 2020-12 schema;
// - JS-11 the good fleet sample validates, the bad one fails exactly where it
//   breaks a value keyword;
// - JS-12 alternatives are written as oneOf / anyOf (on a list's items for a
//   list field), a union type as a type list, and the schema is valid;
// - JS-13 the good schedule samples validate, the bad one fails exactly where
//   it breaks an alternative or the union type;
// - JS-14 conditional rules are written as allOf of if / then / else, a field
//   rule as if / then / else of $refs, and the schema is valid;
// - JS-15 the good item sample validates; the bad one, differing only in the
//   tested values, fails exactly where each rule's other side is broken;
// - JS-16 maps (additionalProperties, propertyNames), constants and media types
//   are written, and the schema is valid;
// - JS-17 the good settings sample validates, the bad one fails exactly where
//   it breaks a map, a key pattern or a constant.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/json_schema.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';
import 'package:yaml/yaml.dart';

import 'support/fixture_package.dart';

class _ConceptRules extends ObjectModelRules {
  const _ConceptRules();

  @override
  bool includeFile(String sourceDir, String filePath) =>
      p.basename(filePath) == 'concepts.dart';
}

Future<ModelReader> _read(ModelRules rules) async {
  final package = fixturePackage();
  final reader = ModelReader(createAnalysisDriver(package), rules);
  await reader.analyzePackage(p.join(package, 'lib'));
  return reader;
}

/// A YAML sample of the fixtures as plain JSON values.
Object? _sample(String name) => jsonDecode(
  jsonEncode(
    loadYaml(
      File(p.join('test', 'fixtures', 'samples', name)).readAsStringSync(),
    ),
  ),
);

void main() {
  late ModelReader reader;
  late Map<String, Object?> schema;
  setUpAll(() async {
    reader = await _read(const _ConceptRules());
    schema = JsonSchemaWriter(
      reader.classes,
      reader.enums,
    ).schemaFor('TodoRecord');
  });

  Map<String, Object?> prop(String key) =>
      (schema['properties'] as Map)[key] as Map<String, Object?>;

  test('JS-1 the root', () {
    expect(schema[r'$schema'], 'https://json-schema.org/draft/2020-12/schema');
    expect(schema[r'$id'], endsWith('/schemas/todo/1.3/todo.schema.json'));
    expect(schema[r'$comment'], 'schema version 1.3');
    expect(schema['title'], 'TodoRecord');
    expect(schema['description'], 'A todo record, as the todo files store it.');
    expect(schema['type'], 'object');
    expect((schema['properties'] as Map).keys.toList(), [
      'id',
      'status',
      'blocked_by',
      'blocking',
      'created',
      'priority',
      'decisions',
    ]);
    expect(schema['required'], ['id']);
    expect(schema['additionalProperties'], isTrue, reason: '@Open');
    final defs = schema[r'$defs'] as Map;
    expect(defs.keys.toList(), ['TodoDecision', 'TodoStatus']);
    expect((defs['TodoDecision'] as Map)['additionalProperties'], isFalse);
    expect(defs['TodoStatus'], {
      'description': 'The status of a todo record.',
      'type': 'string',
      'enum': ['notStarted', 'completed'],
      'x-enum-descriptions': {
        'notStarted': 'Not started.',
        'completed': 'Completed.',
      },
    });
  });

  test('JS-2 the field keywords', () {
    expect(prop('id'), {
      'description': "The todo's id.",
      'type': 'string',
      'pattern': r'^[a-z][A-Za-z0-9_-]*$',
    });
    expect(prop('status'), {
      'description': 'The status.',
      'anyOf': [
        {r'$ref': r'#/$defs/TodoStatus'},
        {'type': 'null'},
      ],
      'default': 'notStarted',
    });
    expect(prop('blocked_by'), {
      'description':
          'The todos this one waits for, `<quest>/<id>` across quests.',
      'type': ['array', 'null'],
      'items': {'type': 'string'},
    });
    expect(prop('created'), {
      'description': 'The creation date, YYYY-MM-DD.',
      'type': ['string', 'null'],
      'format': 'date',
    });
    expect(prop('priority')['enum'], ['low', 'medium', 'high', null]);
    expect(prop('priority')['default'], 'medium');
    expect(
      (prop('decisions')['items'] as Map)[r'$ref'],
      r'#/$defs/TodoDecision',
    );
  });

  test('JS-3 deterministic output', () async {
    final again = await _read(const _ConceptRules());
    final text = JsonSchemaWriter.encode(schema);
    expect(
      JsonSchemaWriter.encode(
        JsonSchemaWriter(again.classes, again.enums).schemaFor('TodoRecord'),
      ),
      text,
    );
    expect(text, endsWith('}\n'));
    expect(text, contains('\n  "type": "object",\n'));
  });

  test('JS-4 the hooks add and change keywords', () {
    final hooked = JsonSchemaWriter(
      reader.classes,
      reader.enums,
      hooks: const _RelationHooks(),
    ).schemaFor('TodoRecord', id: 'urn:test', title: 'Todo');
    expect([hooked[r'$id'], hooked['title']], ['urn:test', 'Todo']);
    expect(hooked['x-model'], 'sample_pom');
    final props = hooked['properties'] as Map;
    expect((props['blocked_by'] as Map)['x-refers-to'], {
      'concept': 'TodoRecord',
      'crossQuest': true,
    });
    expect((props['blocking'] as Map)['readOnly'], isTrue);
    expect(props.containsKey('decisions'), isFalse);
    expect(hooked['additionalProperties'], isFalse);
  });

  test('JS-5 the written schema is a valid draft 2020-12 schema', () {
    final meta = JsonSchemaValidator({r'$ref': jsonSchemaDialect});
    expect(meta.errors(jsonDecode(JsonSchemaWriter.encode(schema))), isEmpty);
  });

  test('JS-6 good and bad sample files against the written schema', () {
    final validator = JsonSchemaValidator(schema);
    expect(validator.errors(_sample('todo_good.yaml')), isEmpty);

    final errors = sortedByPath(validator.errors(_sample('todo_bad.yaml')));
    expect(
      [for (final e in errors) '${e.location} ${e.keyword}'],
      [
        'blocked_by type',
        'decisions/0 additionalProperties',
        'decisions/0/summary type',
        'id pattern',
        'priority enum',
        'status anyOf',
      ],
      reason: errors.map((e) => e.formatted).join('\n'),
    );
  });

  test('JS-7 a model read without the vocabulary', () async {
    final plain = await _read(const _PlainRules());
    final s = JsonSchemaWriter(plain.classes, plain.enums).schemaFor('Todo');
    expect(s.containsKey(r'$id'), isFalse);
    expect(s.containsKey('required'), isFalse);
    expect(s['additionalProperties'], isFalse);
    final props = s['properties'] as Map;
    expect(props['priority'], {
      'description': 'The priority, if set.',
      'type': ['integer', 'null'],
    });
    expect(props['notes'], {
      'description': 'Free text the model does not expand.',
    });
    expect((s[r'$defs'] as Map).keys.toList(), [
      'Decision',
      'Person',
      'TodoState',
    ]);
    final meta = JsonSchemaValidator({r'$ref': jsonSchemaDialect});
    expect(meta.errors(s), isEmpty);
  });

  test('JS-8 an unknown root class is refused', () {
    expect(
      () => JsonSchemaWriter(reader.classes, reader.enums).schemaFor('Nope'),
      throwsArgumentError,
    );
  });

  test('JS-9 an enum\'s doc comment is its description', () {
    final defs = schema[r'$defs'] as Map;
    expect(
      (defs['TodoStatus'] as Map)['description'],
      'The status of a todo record.',
    );
    final undocumented = JsonSchemaWriter(
      {'Holder': reader.classes['TodoRecord']!},
      {
        'TodoStatus': ModelEnum(
          name: 'TodoStatus',
          values: const ['notStarted', 'completed'],
        ),
      },
    ).schemaFor('Holder');
    final status = (undocumented[r'$defs'] as Map)['TodoStatus'] as Map;
    expect(status.containsKey('description'), isFalse);
    expect(status.keys.first, 'type');
  });

  group('the value keywords', () {
    late Map<String, Object?> fleet;
    setUpAll(() {
      fleet = JsonSchemaWriter(
        reader.classes,
        reader.enums,
      ).schemaFor('FleetSetup');
    });

    test('JS-10 they are written where they apply', () {
      final props = fleet['properties'] as Map;
      expect(props['version'], {
        'description': 'The format version.',
        'type': 'integer',
        'minimum': 1,
        'maximum': 9,
      });
      expect(props['hosts'], {
        'description': 'The hosts.',
        'type': 'array',
        'items': {r'$ref': r'#/$defs/FleetHost'},
        'minItems': 1,
        'maxItems': 16,
      });
      final host = (fleet[r'$defs'] as Map)['FleetHost'] as Map;
      final hostProps = host['properties'] as Map;
      expect(hostProps['root'], {
        'description': 'The root folder.',
        'type': 'string',
        'minLength': 1,
        'maxLength': 200,
      });
      expect(hostProps['hostnames'], {
        'description': 'The names the host answers to.',
        'type': ['array', 'null'],
        'items': {
          'type': 'string',
          'pattern': r'^[A-Za-z0-9.-]*$',
          'minLength': 1,
          'maxLength': 63,
        },
        'minItems': 1,
      }, reason: "a list's pattern is its elements'");
      expect(hostProps['roles'], {
        'description': 'The roles it plays: each one of the values.',
        'type': ['array', 'null'],
        'items': {
          'type': 'string',
          'enum': ['build', 'ai'],
        },
      }, reason: "a list's values are its elements'");
      expect(hostProps['weight'], {
        'description': 'The share of the work it takes.',
        'type': ['number', 'null'],
        'minimum': 0.5,
      });
      final meta = JsonSchemaValidator({r'$ref': jsonSchemaDialect});
      expect(meta.errors(jsonDecode(JsonSchemaWriter.encode(fleet))), isEmpty);
    });

    test('JS-11 good and bad fleet samples', () {
      final validator = JsonSchemaValidator(fleet);
      expect(validator.errors(_sample('fleet_good.yaml')), isEmpty);
      final errors = sortedByPath(validator.errors(_sample('fleet_bad.yaml')));
      expect(
        [for (final e in errors) '${e.location} ${e.keyword}'],
        [
          'hosts/0/hostnames minItems',
          'hosts/0/root minLength',
          'hosts/0/weight minimum',
          'hosts/1/hostnames/0 minLength',
          'hosts/1/hostnames/1 maxLength',
          'hosts/1/hostnames/2 pattern',
          'hosts/1/roles/0 enum',
          'version minimum',
        ],
        reason: errors.map((e) => e.formatted).join('\n'),
      );
    });
  });

  group('alternatives and union types', () {
    late Map<String, Object?> schedule;
    setUpAll(() {
      schedule = JsonSchemaWriter(
        reader.classes,
        reader.enums,
      ).schemaFor('Schedule');
    });

    test('JS-12 they are written as oneOf, anyOf and type lists', () {
      final props = schedule['properties'] as Map;
      expect(props['day'], {
        'description': 'The day of the month: a number or the last day.',
        'oneOf': [
          {'type': 'integer', 'minimum': 1, 'maximum': 31},
          {'const': 'last'},
        ],
      });
      expect(props['reference'], {
        'description': 'What it refers to: a path or a URL.',
        'anyOf': [
          {
            'oneOf': [
              {r'$ref': r'#/$defs/PathRef'},
              {r'$ref': r'#/$defs/UrlRef'},
            ],
          },
          {'type': 'null'},
        ],
      });
      expect((props['sets'] as Map)['anyOf'], [
        {
          'anyOf': [
            {r'$ref': r'#/$defs/TodoStatus'},
            {
              'type': 'array',
              'items': {r'$ref': r'#/$defs/TodoStatus'},
            },
          ],
        },
        {'type': 'null'},
      ]);
      expect((props['more'] as Map)['type'], ['array', 'null']);
      expect((props['more'] as Map)['items'], {
        'oneOf': [
          {r'$ref': r'#/$defs/PathRef'},
          {r'$ref': r'#/$defs/UrlRef'},
        ],
      });
      expect(props['body'], {
        'description': 'A free body: an object or a string.',
        'type': ['object', 'string', 'null'],
      });
      expect((schedule[r'$defs'] as Map).keys.toList(), [
        'PathRef',
        'TodoStatus',
        'UrlRef',
      ]);
      final meta = JsonSchemaValidator({r'$ref': jsonSchemaDialect});
      expect(
        meta.errors(jsonDecode(JsonSchemaWriter.encode(schedule))),
        isEmpty,
      );
    });

    test('JS-13 good and bad schedule samples', () {
      final validator = JsonSchemaValidator(schedule);
      expect(validator.errors(_sample('schedule_good.yaml')), isEmpty);
      expect(validator.errors(_sample('schedule_good_2.yaml')), isEmpty);
      final errors = sortedByPath(
        validator.errors(_sample('schedule_bad.yaml')),
      );
      expect(
        {for (final e in errors) '${e.location} ${e.keyword}'},
        {
          'body type',
          'day oneOf',
          'more/0 oneOf',
          'reference anyOf',
          'sets anyOf',
        },
        reason: errors.map((e) => e.formatted).join('\n'),
      );
    });
  });

  group('conditional rules', () {
    late Map<String, Object?> list;
    setUpAll(() {
      list = JsonSchemaWriter(
        reader.classes,
        reader.enums,
      ).schemaFor('ItemList');
    });

    test('JS-14 they are written as if / then / else', () {
      final items = (list['properties'] as Map)['items'] as Map;
      expect(items['items'], {
        'if': {
          'required': ['ref'],
        },
        'then': {r'$ref': r'#/$defs/ItemPointer'},
        'else': {r'$ref': r'#/$defs/Item'},
      });
      final item = (list[r'$defs'] as Map)['Item'] as Map;
      expect(item['allOf'], [
        {
          'if': {
            'required': ['item_types'],
            'properties': {
              'item_types': {
                'type': 'array',
                'contains': {'const': 'issue'},
              },
            },
          },
          'then': {
            'properties': {
              'id': {'pattern': r'^[A-Z]+-[a-z]+$'},
            },
          },
          'else': {
            'properties': {
              'id': {'pattern': r'^[a-z][a-z0-9_-]*$'},
            },
          },
        },
        {
          'if': {
            'required': ['item_types'],
            'properties': {
              'item_types': {
                'type': 'array',
                'contains': {'const': 'mail'},
              },
            },
          },
          'then': {
            'required': ['mail_to'],
          },
        },
        {
          'if': {
            'required': ['state'],
            'properties': {
              'state': {'const': 'closed'},
            },
          },
          'then': {
            'required': ['closed_on'],
          },
          'else': {
            'properties': {'closed_on': false},
          },
        },
        {
          'if': {
            'required': ['ref'],
          },
          'then': false,
        },
      ]);
      final meta = JsonSchemaValidator({r'$ref': jsonSchemaDialect});
      expect(meta.errors(jsonDecode(JsonSchemaWriter.encode(list))), isEmpty);
    });

    test('JS-15 good and bad item samples', () {
      final validator = JsonSchemaValidator(list);
      expect(validator.errors(_sample('items_good.yaml')), isEmpty);
      final errors = sortedByPath(validator.errors(_sample('items_bad.yaml')));
      expect(
        [for (final e in errors) '${e.location} ${e.keyword}'],
        [
          'items/0/id pattern',
          'items/1/id pattern',
          'items/2 required',
          'items/3 false',
          'items/4 required',
        ],
        reason: errors.map((e) => e.formatted).join('\n'),
      );
      final item = JsonSchemaValidator(
        JsonSchemaWriter(reader.classes, reader.enums).schemaFor('Item'),
      );
      expect(item.errors({'id': 'x'}), isEmpty);
      expect(item.errors({'id': 'x', 'ref': 'y'}), isNotEmpty);
    });
  });

  group('maps, constants and media types', () {
    late Map<String, Object?> settings;
    setUpAll(() {
      settings = JsonSchemaWriter(
        reader.classes,
        reader.enums,
      ).schemaFor('Settings');
    });

    test('JS-16 they are written', () {
      final props = settings['properties'] as Map;
      expect(props['guidelines'], {
        'description':
            'The choice per aspect: a choice, or a list of added choices.',
        'type': ['object', 'null'],
        'additionalProperties': {
          'oneOf': [
            {'type': 'string', 'pattern': r'^[^+]'},
            {
              'type': 'array',
              'items': {'type': 'string', 'pattern': r'^\+'},
            },
          ],
        },
        'propertyNames': {'pattern': r'^[a-z][a-z_]*$'},
      });
      expect((props['values'] as Map)['additionalProperties'], {
        'type': ['string', 'number', 'boolean'],
      });
      expect((props['counts'] as Map)['additionalProperties'], {
        'type': 'integer',
      });
      expect((props['counts'] as Map).containsKey('propertyNames'), isFalse);
      expect((props['decisions'] as Map)['additionalProperties'], {
        r'$ref': r'#/$defs/TodoDecision',
      });
      expect(props['day'], {
        'description': 'The last day of the month, always.',
        'anyOf': [
          {'type': 'string', 'const': 'last'},
          {'type': 'null'},
        ],
      });
      expect(((props['status'] as Map)['anyOf'] as List).first, {
        r'$ref': r'#/$defs/TodoStatus',
        'const': 'completed',
      });
      expect(props['notes'], {
        'description': 'Notes, in Markdown.',
        'type': ['string', 'null'],
        'contentMediaType': 'text/markdown',
      });
      final meta = JsonSchemaValidator({r'$ref': jsonSchemaDialect});
      expect(
        meta.errors(jsonDecode(JsonSchemaWriter.encode(settings))),
        isEmpty,
      );
    });

    test('JS-17 good and bad settings samples', () {
      final validator = JsonSchemaValidator(settings);
      expect(validator.errors(_sample('settings_good.yaml')), isEmpty);
      final errors = sortedByPath(
        validator.errors(_sample('settings_bad.yaml')),
      );
      expect(
        [for (final e in errors) '${e.location} ${e.keyword}'],
        [
          'counts/a type',
          'day anyOf',
          'decisions/d1 additionalProperties',
          'guidelines pattern',
          'guidelines/question_style oneOf',
          'status anyOf',
          'values/nested type',
        ],
        reason: errors.map((e) => e.formatted).join('\n'),
      );
    });
  });
}

/// Hooks a model might add: the reference target and derived fields marked,
/// one field left out, the record closed, a root keyword.
class _RelationHooks extends SchemaHooks {
  const _RelationHooks();

  @override
  bool includeField(ModelClass owner, ModelField field) =>
      field.name != 'decisions';

  @override
  bool isOpen(ModelClass owner) => false;

  @override
  Map<String, Object?> fieldKeywords(
    ModelClass owner,
    ModelField field,
    Map<String, Object?> schema,
  ) => {
    ...schema,
    if (field.spec.reference case final r?)
      'x-refers-to': {'concept': r.target, 'crossQuest': r.crossQuest},
    if (field.spec.isDerived) 'readOnly': true,
  };

  @override
  Map<String, Object?> rootKeywords(
    ModelClass root,
    Map<String, Object?> schema,
  ) => {...schema, 'x-model': 'sample_pom'};
}

/// The generic fixture rules of model.dart: Prose opaque, Pattern serialized.
class _PlainRules extends ModelRules {
  const _PlainRules();

  @override
  bool includeFile(String sourceDir, String filePath) =>
      p.basename(filePath) != 'concepts.dart';

  @override
  bool isOpaqueType(String typeName) => typeName == 'Prose';

  @override
  bool serializesObject(type) => type.element.name == 'Pattern';
}
