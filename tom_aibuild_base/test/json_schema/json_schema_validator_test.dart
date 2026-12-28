/// The JSON Schema validator's keywords and references, each with the
/// verdict and wording python-jsonschema gives (jsonschema 4.26 with
/// referencing; the parity tests compare whole documents).
///
/// Test IDs: AIBBAS-JSV-1..14.
library;

import 'package:test/test.dart';
import 'package:tom_aibuild_base/json_schema.dart';

List<String> errors(
  Map<String, Object?> schema,
  Object? instance, {
  JsonSchemaRegistry? registry,
  JsonSchemaDialect? dialect,
  Map<String, bool Function(Object?)> formats = const {},
}) => [
  for (final e in sortedByPath(
    JsonSchemaValidator(
      schema,
      registry: registry,
      dialect: dialect,
      formats: formats,
    ).errors(instance),
  ))
    '${e.location} | ${e.keyword} | ${e.message}',
];

void main() {
  test('AIBBAS-JSV-1: \$dynamicRef takes the outermost dynamic anchor of the '
      'dynamic scope [2026-12-28]', () {
    // The tree / strict-tree example of the 2020-12 specification.
    final registry = JsonSchemaRegistry.withMetaSchemas()
      ..add({
        r'$id': 'https://example.org/tree',
        r'$dynamicAnchor': 'node',
        'type': 'object',
        'properties': {
          'data': true,
          'children': {
            'type': 'array',
            'items': {r'$dynamicRef': '#node'},
          },
        },
      });
    final strict = {
      r'$id': 'https://example.org/strict-tree',
      r'$dynamicAnchor': 'node',
      r'$ref': 'tree',
      'unevaluatedProperties': false,
    };
    final doc = {
      'children': [
        {'daat': 1},
      ],
    };
    expect(errors(strict, doc, registry: registry), [
      'children/0 | unevaluatedProperties | Unevaluated properties are not '
          "allowed ('daat' was unexpected)",
    ]);
    // Through the tree alone, the anchor is the tree's own: no error.
    expect(
      errors({r'$ref': 'https://example.org/tree'}, doc, registry: registry),
      isEmpty,
    );
  });

  test('AIBBAS-JSV-2: \$ref beside other keywords: evaluated in 2020-12, the '
      'siblings ignored in Draft 7 [2026-12-28]', () {
    final schema = {
      r'$ref': '#/\$defs/s',
      'minLength': 5,
      r'$defs': {
        's': {'type': 'string'},
      },
      'definitions': {
        's': {'type': 'string'},
      },
    };
    expect(errors(schema, 'ab'), [" | minLength | 'ab' is too short"]);
    expect(
      errors(
        {...schema, r'$ref': '#/definitions/s'},
        'ab',
        dialect: JsonSchemaDialect.draft7,
      ),
      isEmpty,
    );
  });

  test('AIBBAS-JSV-3: \$id moves the base URI, \$anchor and a Draft 7 '
      '`#name` id name a subschema [2026-12-28]', () {
    final schema = {
      r'$id': 'https://example.org/root.json',
      'properties': {
        'a': {r'$ref': 'other.json#/\$defs/n'},
        'b': {r'$ref': '#word'},
      },
      r'$defs': {
        'other': {
          r'$id': 'other.json',
          r'$defs': {
            'n': {'type': 'number'},
          },
        },
        'w': {r'$anchor': 'word', 'type': 'string'},
      },
    };
    expect(errors(schema, {'a': 'x', 'b': 1}), [
      "a | type | 'x' is not of type 'number'",
      "b | type | 1 is not of type 'string'",
    ]);
    final draft7 = {
      r'$schema': 'http://json-schema.org/draft-07/schema#',
      'properties': {
        'b': {r'$ref': '#word'},
      },
      'definitions': {
        'w': {r'$id': '#word', 'type': 'string'},
      },
    };
    expect(errors(draft7, {'b': 1}), ["b | type | 1 is not of type 'string'"]);
  });

  test('AIBBAS-JSV-4: anyOf / oneOf give one error with the branches\' '
      'errors as context; allOf and if pass theirs through [2026-12-28]', () {
    final v = JsonSchemaValidator({
      'anyOf': [
        {'type': 'string'},
        {'minimum': 3},
      ],
    });
    final e = v.errors(1).single;
    expect(e.message, '1 is not valid under any of the given schemas');
    expect([for (final c in e.context) c.keyword], ['type', 'minimum']);
    expect(
      errors({
        'oneOf': [
          {'type': 'integer'},
          {'minimum': 0},
        ],
      }, 1),
      [
        " | oneOf | 1 is valid under each of {'minimum': 0}, "
            "{'type': 'integer'}",
      ],
    );
    expect(
      errors({
        'allOf': [
          {
            'required': ['a'],
          },
        ],
        'if': {'type': 'object'},
        'then': {
          'required': ['b'],
        },
      }, <String, Object?>{}),
      [
        " | required | 'a' is a required property",
        " | required | 'b' is a required property",
      ],
    );
  });

  test('AIBBAS-JSV-5: items, prefixItems, contains with min / max and '
      'unevaluatedItems in 2020-12 [2026-12-28]', () {
    expect(
      errors(
        {
          'prefixItems': [true],
          'items': false,
        },
        [1, 2, 3],
      ),
      [' | items | Expected at most 1 item but found 2 extra: [2, 3]'],
    );
    expect(errors({'items': false}, [1]), [
      ' | items | Expected at most 0 items but found 1 extra: 1',
    ]);
    expect(
      errors(
        {
          'contains': {'type': 'string'},
          'minContains': 2,
        },
        ['a', 1],
      ),
      [
        ' | minContains | Too few items match the given schema (expected at '
            'least 2 but only 1 matched)',
      ],
    );
    expect(
      errors(
        {
          'contains': {'type': 'string'},
          'maxContains': 1,
        },
        ['a', 'b'],
      ),
      [
        ' | maxContains | Too many items match the given schema (expected at '
            'most 1)',
      ],
    );
    expect(errors({'contains': false}, [1]), [
      ' | contains | [1] does not contain items matching the given schema',
    ]);
    expect(
      errors(
        {
          'prefixItems': [true],
          'unevaluatedItems': false,
        },
        [1, 'x'],
      ),
      [
        " | unevaluatedItems | Unevaluated items are not allowed ('x' was "
            'unexpected)',
      ],
    );
  });

  test('AIBBAS-JSV-6: unevaluatedProperties sees through allOf, \$ref and '
      'if; a schema value names each invalid key per error [2026-12-28]', () {
    expect(
      errors(
        {
          'allOf': [
            {
              'properties': {'a': true},
            },
          ],
          'unevaluatedProperties': false,
        },
        {'a': 1, 'c': 2, 'b': 3},
      ),
      [
        ' | unevaluatedProperties | Unevaluated properties are not allowed '
            "('b', 'c' were unexpected)",
      ],
    );
    expect(
      errors(
        {
          'unevaluatedProperties': {'type': 'string', 'minLength': 3},
        },
        {'z': 1},
      ),
      [
        ' | unevaluatedProperties | Unevaluated properties are not valid '
            "under the given schema ('z' was unevaluated and invalid)",
      ],
    );
  });

  test('AIBBAS-JSV-7: dependentRequired, dependentSchemas and Draft 7 '
      'dependencies, additionalItems [2026-12-28]', () {
    expect(
      errors(
        {
          'dependentRequired': {
            'a': ['b'],
          },
          'dependentSchemas': {
            'a': {
              'required': ['c'],
            },
          },
        },
        {'a': 1},
      ),
      [
        " | dependentRequired | 'b' is a dependency of 'a'",
        " | required | 'c' is a required property",
      ],
    );
    expect(
      errors(
        {
          'dependencies': {
            'a': ['b'],
          },
          'items': [true],
          'additionalItems': false,
        },
        {'a': 1},
        dialect: JsonSchemaDialect.draft7,
      ),
      [" | dependencies | 'b' is a dependency of 'a'"],
    );
    expect(
      errors(
        {
          'items': [true],
          'additionalItems': false,
        },
        [1, 2],
        dialect: JsonSchemaDialect.draft7,
      ),
      [
        ' | additionalItems | Additional items are not allowed (2 was '
            'unexpected)',
      ],
    );
  });

  test('AIBBAS-JSV-8: additionalProperties beside patternProperties names '
      'the regexes; propertyNames; Python\'s re.search [2026-12-28]', () {
    expect(
      errors(
        {
          'patternProperties': {'^x-': true},
          'additionalProperties': false,
          'propertyNames': {'pattern': r'^[a-z-]+$'},
        },
        {'x-a': 1, 'B': 2},
      ),
      [
        " | additionalProperties | 'B' does not match any of the regexes: "
            "'^x-'",
        " | pattern | 'B' does not match '^[a-z-]+\$'",
      ],
    );
  });

  test('AIBBAS-JSV-9: format is an annotation unless a check is given '
      '[2026-12-28]', () {
    final schema = {'format': 'date'};
    expect(errors(schema, 'no'), isEmpty);
    expect(
      errors(schema, 'no', formats: {'date': (v) => v is! String || v == 'x'}),
      [" | format | 'no' is not a 'date'"],
    );
  });

  test('AIBBAS-JSV-10: types, numbers and equality as Python compares them '
      '[2026-12-28]', () {
    expect(errors({'type': 'integer'}, 1.0), isEmpty);
    expect(errors({'type': 'number'}, true), [
      " | type | True is not of type 'number'",
    ]);
    expect(
      errors({
        'enum': [1],
      }, true),
      [' | enum | True is not one of [1]'],
    );
    expect(errors({'const': 1.0}, 1), isEmpty);
    expect(errors({'multipleOf': 0.5}, 1.25), [
      ' | multipleOf | 1.25 is not a multiple of 0.5',
    ]);
    expect(errors({'uniqueItems': true}, [1, true]), isEmpty);
    expect(errors({'exclusiveMaximum': 3}, 3), [
      ' | exclusiveMaximum | 3 is greater than or equal to the maximum of 3',
    ]);
  });

  test('AIBBAS-JSV-11: a false schema, not, and the order of errors by path '
      '[2026-12-28]', () {
    expect(
      errors(
        {
          'properties': {
            'b': false,
            'a': {
              'not': {'type': 'string'},
            },
          },
        },
        {'b': 1, 'a': 'x'},
      ),
      [
        // jsonschema yields a false subschema's error before it prefixes
        // the property: it stands at the object.
        ' | false | False schema does not allow 1',
        "a | not | 'x' should not be valid under {'type': 'string'}",
      ],
    );
    expect(comparePaths(['a', 2], ['a', 10]), lessThan(0));
  });

  test('AIBBAS-JSV-12: an unresolvable reference throws; an unsupported '
      'draft is refused [2026-12-28]', () {
    expect(
      () => JsonSchemaValidator({r'$ref': '#/\$defs/none'}).errors(1),
      throwsA(isA<JsonSchemaReferenceError>()),
    );
    expect(
      () => JsonSchemaValidator({r'$ref': 'https://example.org/x'}).errors(1),
      throwsA(isA<JsonSchemaReferenceError>()),
    );
    expect(
      () => JsonSchemaValidator({
        r'$schema': 'http://json-schema.org/draft-04/schema#',
      }),
      throwsUnsupportedError,
    );
  });

  test('AIBBAS-JSV-13: the registry holds the meta-schemas, loads unknown '
      'URIs through its retrieve hook and copies independently '
      '[2026-12-28]', () {
    final meta = JsonSchemaRegistry.withMetaSchemas();
    expect(meta.contains('http://json-schema.org/draft-07/schema#'), isTrue);
    expect(
      meta.contains('https://json-schema.org/draft/2020-12/meta/validation'),
      isTrue,
    );
    final loaded = <String>[];
    final hooked = JsonSchemaRegistry.withMetaSchemas(
      retrieve: (uri) {
        loaded.add(uri);
        return uri == 'file:///s/item.json' ? {'type': 'string'} : null;
      },
    );
    expect(
      () => errors({r'$ref': 'item.json'}, 1, registry: hooked),
      throwsA(isA<JsonSchemaReferenceError>()),
      reason: 'a relative reference of a root without a base resolves to '
          'nothing',
    );
    final v = JsonSchemaValidator(
      {r'$ref': 'item.json'},
      registry: hooked,
      baseUri: 'file:///s/root.json',
    );
    expect(v.errors(1).single.message, "1 is not of type 'string'");
    expect(loaded, contains('file:///s/item.json'));
    final copy = meta.copy()..add({r'$id': 'https://example.org/c'});
    expect(copy.contains('https://example.org/c'), isTrue);
    expect(meta.contains('https://example.org/c'), isFalse);
  });

  test('AIBBAS-JSV-14: a schema validates against the meta-schema its '
      '\$schema names [2026-12-28]', () {
    final registry = JsonSchemaRegistry.withMetaSchemas();
    final (meta2020, _) = registry.lookup(
      'https://json-schema.org/draft/2020-12/schema',
      const JsonSchemaScope(''),
    );
    expect(
      errors(meta2020! as Map<String, Object?>, {'type': 'strng'}),
      [
        " | anyOf | 'strng' is not valid under any of the given schemas",
      ].map((l) => 'type$l').toList(),
    );
    final (meta7, _) = registry.lookup(
      'http://json-schema.org/draft-07/schema',
      const JsonSchemaScope(''),
    );
    expect(errors(meta7! as Map<String, Object?>, {'required': 'a'}), [
      "required | type | 'a' is not of type 'array'",
    ]);
  });
}
