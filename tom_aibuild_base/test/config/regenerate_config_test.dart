/// The `regenerate:` section of `buildkit.yaml`: typed reading, the problems
/// it reports, the model's typed project file, and the schema's declaration.
///
/// Test IDs: AIBBAS-RGN-1..4.
library;

import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:yaml/yaml.dart';

const _section = '''
protocol-schemas:
  kind: schemas
  description: The JSON schemas of the protocol messages.
  inputs: [lib/src/protocol/**.dart]
  outputs: [schema/*.json]
  command: [dart, run, tool/gen_schemas.dart]
  check: [dart, run, tool/gen_schemas.dart, --check]
vectors:
  kind: fixtures
  inputs: [tool/vectors/**]
  outputs: [test/fixtures/*.json]
  tool: write-vectors
  args: [--seed, "7"]
''';

void main() {
  test('AIBBAS-RGN-1: regenerate: is read with its kind, inputs, outputs and '
      'generator, a command or a tool with arguments [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final entries = RegenerateEntry.read(
      loadYaml(_section),
      file: 'p/buildkit.yaml',
      problems: problems,
    );
    expect(problems, isEmpty);
    expect(entries.keys, ['protocol-schemas', 'vectors']);
    final schemas = entries['protocol-schemas']!;
    expect(schemas.kind, 'schemas');
    expect(schemas.description, 'The JSON schemas of the protocol messages.');
    expect(schemas.inputs, ['lib/src/protocol/**.dart']);
    expect(schemas.outputs, ['schema/*.json']);
    expect(schemas.command, ['dart', 'run', 'tool/gen_schemas.dart']);
    expect(schemas.tool, isNull);
    expect(schemas.check.last, '--check');
    final vectors = entries['vectors']!;
    expect(vectors.kind, 'fixtures');
    expect(vectors.command, isEmpty);
    expect(vectors.tool, 'write-vectors');
    expect(vectors.args, ['--seed', '7']);
    expect(vectors.check, isEmpty);
    expect(regenerateKinds, [
      'fixtures',
      'schemas',
      'openapi',
      'migrations',
      'assets',
    ]);
  });

  test('AIBBAS-RGN-2: an entry that breaks the rules is left out, each fault '
      'a problem naming it [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final entries = RegenerateEntry.read(
      loadYaml('''
ok: {kind: assets, inputs: [a], outputs: [b], command: [x]}
Bad: {kind: assets, inputs: [a], outputs: [b], command: [x]}
kindless: {kind: code, inputs: [a], outputs: [b], command: [x]}
both: {kind: openapi, inputs: [a], outputs: [b], command: [x], tool: t}
neither: {kind: openapi, inputs: [a], outputs: [b]}
empty: {kind: migrations, inputs: [], outputs: b, command: [x]}
odd: {kind: fixtures, inputs: [a], outputs: [b], command: [x], args: [y], colour: red}
'''),
      file: 'p/buildkit.yaml',
      problems: problems,
    );
    expect(entries.keys, ['ok']);
    expect(problems.map((x) => '${x.key}: ${x.message}'), [
      'regenerate.Bad: not an entry name (lower case, digits, - and _)',
      'regenerate.kindless: `kind` is none of fixtures, schemas, openapi, '
          'migrations, assets',
      'regenerate.both: exactly one of `command` and `tool` names the '
          'generator',
      'regenerate.neither: exactly one of `command` and `tool` names the '
          'generator',
      'regenerate.empty: `inputs` is no list of globs',
      'regenerate.empty: `outputs` is no list of globs',
      'regenerate.odd: unknown key `colour`',
      'regenerate.odd: `args` goes with `tool`',
    ]);
    expect(RegenerateEntry.read(['x'], file: 'f', problems: problems), isEmpty);
    expect(problems.last.message, 'not a mapping');
  });

  test('AIBBAS-RGN-3: the model types the section of a project file '
      '[2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = ProjectConfig.read(
      ConfigFile(
        kind: ConfigFileKind.project,
        path: 'p/buildkit.yaml',
        absolutePath: '/r/p/buildkit.yaml',
        raw: {'regenerate': loadYaml(_section)},
      ),
      problems: problems,
    );
    expect(problems, isEmpty);
    expect(config.regenerate.keys, ['protocol-schemas', 'vectors']);
    expect(config.rawSections.containsKey(regenerateKey), isFalse);
  });

  test('AIBBAS-RGN-4: the schema of buildkit.yaml declares regenerate: '
      '[2026-12-25]', () {
    expect(
      validateSchema(buildkitSchema, {'regenerate': loadYaml(_section)}),
      isEmpty,
    );
    final violations = validateSchema(buildkitSchema, {
      'regenerate': {
        'Bad': {
          'kind': 'assets',
          'inputs': ['a'],
          'outputs': ['b'],
        },
        'odd': {
          'kind': 'code',
          'inputs': <String>[],
          'outputs': ['b'],
          'colour': 'red',
        },
      },
    });
    expect(violations.map((v) => v.pointer).toSet(), {
      '/regenerate/Bad',
      '/regenerate/odd/kind',
      '/regenerate/odd/inputs',
      '/regenerate/odd/colour',
    });
  });
}
