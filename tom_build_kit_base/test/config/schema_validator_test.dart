/// The schema validator: the draft-07 keywords SchemaNode declares, on
/// small schemas and on the build files' own.
///
/// Test IDs: AIBBAS-VAL-1..8.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

const _doc = SchemaDocument(
  fileName: 't.schema.json',
  id: 't',
  title: 't',
  root: SchemaNode(
    type: 'object',
    required: ['id'],
    additionalProperties: false,
    properties: {
      'id': SchemaNode(type: 'string', pattern: r'^[A-Z]+$'),
      'n': SchemaNode(type: 'integer', minimum: 1, maximum: 3),
      'tags': SchemaNode(
        type: 'array',
        items: SchemaNode(type: 'string'),
        uniqueItems: true,
      ),
      'mode': SchemaNode(enumValues: ['a', 'b']),
      'either': SchemaNode(
        oneOf: [
          SchemaNode(type: 'string'),
          SchemaNode(type: 'array'),
        ],
      ),
      'ref': SchemaNode(ref: '#/definitions/flag'),
    },
    patternProperties: {r'^x-': SchemaNode(type: 'boolean')},
  ),
  definitions: {'flag': SchemaNode(type: 'boolean')},
);

List<String> _check(Object? value) => [
  for (final v in validateSchema(_doc, value)) '$v',
];

void main() {
  test('AIBBAS-VAL-1: a fitting value has no violations', () {
    expect(
      _check({
        'id': 'AB',
        'n': 2,
        'tags': ['a', 'b'],
        'mode': 'a',
        'either': [1],
        'ref': true,
        'x-on': false,
      }),
      isEmpty,
    );
  });

  test('AIBBAS-VAL-2: each keyword reports its place as a JSON Pointer', () {
    expect(
      _check({
        'id': 'ab',
        'n': 5,
        'tags': ['a', 'a'],
        'mode': 'c',
        'either': 3,
        'ref': 'yes',
        'x-on': 1,
        'other': 1,
      }),
      [
        '/id: "ab" does not match ^[A-Z]+\$',
        '/n: 5 is above 3',
        '/tags: item a is repeated',
        '/mode: expected one of a, b',
        '/either: fits none of the allowed forms (oneOf)',
        '/ref: expected boolean',
        '/x-on: expected boolean',
        '/other: key "other" is not declared',
      ],
    );
    expect(_check(<String, Object?>{}), ['/: missing "id"']);
  });

  test('AIBBAS-VAL-3: YAML as read is checked like JSON (plainJson)', () {
    expect(_check(loadYaml('id: AB\ntags: [a]\n')), isEmpty);
    expect(plainJson(loadYaml('{1: [a, {b: c}]}')), {
      '1': [
        'a',
        {'b': 'c'},
      ],
    });
  });

  test('AIBBAS-VAL-4: the build files\' schemas hold their own rules', () {
    expect(
      validateSchema(buildkitSchema, {
        'project_id': 'TOOLONGID',
      }).single.pointer,
      '/project_id',
    );
    expect(
      validateSchema(buildkitMasterSchema, {
        'checks': {
          'off': {'docs.as-is': 'history'},
        },
      }),
      isEmpty,
    );
    expect(
      validateSchema(buildkitMasterSchema, {
        'checks': {
          'off': {'docs.as-is': ''},
        },
      }),
      isNotEmpty,
    );
  });

  test('AIBBAS-VAL-5: build-baseline takes exact Dart and Flutter versions '
      'and nothing else [2026-12-26]', () {
    expect(
      validateSchema(buildkitMasterSchema, {
        'build-baseline': {'dart': '3.14.3', 'flutter': '3.50.3'},
      }),
      isEmpty,
    );
    expect(
      validateSchema(buildkitMasterSchema, {
        'build-baseline': {'dart': '^3.14'},
      }).single.pointer,
      '/build-baseline/dart',
    );
    expect(
      validateSchema(buildkitMasterSchema, {
        'build-baseline': {'java': '21.0.1'},
      }),
      isNotEmpty,
    );
  });

  test('AIBBAS-VAL-6: publish: accepted-warnings takes entries with contains '
      'and reason, nothing else [2026-12-27]', () {
    expect(
      validateSchema(buildkitSchema, {
        'publish': {
          'accepted-warnings': [
            {'contains': 'should allow more than one version', 'reason': 'pin'},
          ],
        },
      }),
      isEmpty,
    );
    expect(
      validateSchema(buildkitSchema, {
        'publish': {
          'accepted-warnings': [
            {'contains': 'x'},
          ],
        },
      }),
      isNotEmpty,
    );
    expect(
      validateSchema(buildkitSchema, {
        'publish': {'target': 'pub.dev'},
      }),
      isNotEmpty,
    );
  });

  test('AIBBAS-VAL-7: testkit: each takes entries with a command and files or '
      'a name, beside build: and env:, never beside a runner [2026-12-27]', () {
    List<String> check(Map<String, Object?> testkit) => [
      for (final v in validateSchema(buildkitSchema, {'testkit': testkit}))
        '$v',
    ];
    expect(
      check({
        'build': 'make unit-bins',
        'env': {'PYTHONPATH': '.'},
        'each': [
          {'files': 'tests/*.py', 'command': 'python3 {file}'},
          {
            'files': ['dist/tests/*.js'],
            'command': 'node {file}',
            'name': 'tests/{file-name}.ts',
          },
          {'command': 'make test', 'name': 'tests/conformance.c'},
        ],
      }),
      isEmpty,
    );
    // No command; neither files nor a name; an unknown key; empty.
    expect(
      check({
        'each': [
          {'files': 'a'},
        ],
      }),
      isNotEmpty,
    );
    expect(
      check({
        'each': [
          {'command': 'x'},
        ],
      }),
      isNotEmpty,
    );
    expect(
      check({
        'each': [
          {'command': 'x', 'name': 'x', 'report': 'junit'},
        ],
      }),
      isNotEmpty,
    );
    expect(check({'each': <Object?>[]}), isNotEmpty);
    // each: beside a runner or a command.
    expect(
      check({
        'command': 'make test',
        'each': [
          {'command': 'x', 'name': 'x'},
        ],
      }),
      isNotEmpty,
    );
    expect(
      check({
        'runner': 'pytest',
        'each': [
          {'command': 'x', 'name': 'x'},
        ],
      }),
      isNotEmpty,
    );
    // build: without a runner, a command or each: stays refused.
    expect(check({'build': 'make'}), isNotEmpty);
  });

  test('AIBBAS-VAL-8: a tester runs a tool, a command or each: (with build: '
      'and env:), exactly one of them [2026-12-27]', () {
    List<String> check(Map<String, Object?> tester) => [
      for (final v in validateSchema(buildkitSchema, {
        'testkit': {
          'testers': [tester],
        },
      }))
        '$v',
    ];
    expect(
      check({
        'name': 'samples',
        'build': 'npm run build',
        'env': {'A': 'b'},
        'each': [
          {'command': 'node dist/examples/a.js', 'name': 'examples/a.ts'},
        ],
      }),
      isEmpty,
    );
    expect(check({'name': 'golden', 'command': 'sh golden.sh'}), isEmpty);
    // each: beside command:; build: without each:; each: with a report.
    expect(
      check({
        'name': 'x',
        'command': 'y',
        'each': [
          {'command': 'z', 'name': 'z'},
        ],
      }),
      isNotEmpty,
    );
    expect(check({'name': 'x', 'command': 'y', 'build': 'b'}), isNotEmpty);
    expect(
      check({
        'name': 'x',
        'report': 'tap',
        'each': [
          {'command': 'z', 'name': 'z'},
        ],
      }),
      isNotEmpty,
    );
  });

  test('AIBBAS-VAL-9: d4rtgen: takes stableCallbackWrappers, a boolean '
      '[2026-12-29]', () {
    expect(
      validateSchema(buildkitSchema, {
        'd4rtgen': {'stableCallbackWrappers': true},
      }),
      isEmpty,
    );
    expect(
      validateSchema(buildkitSchema, {
        'd4rtgen': {'stableCallbackWrappers': 'yes'},
      }),
      isNotEmpty,
    );
  });
}
