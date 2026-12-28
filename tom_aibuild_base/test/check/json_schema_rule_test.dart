/// `files.json-schema`: tracked JSON and YAML files that name a schema
/// (the yaml-language-server line, a top-level `$schema`) are validated by
/// it, offline.
///
/// Test IDs: AIBBAS-JSR-1..5.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

const _itemSchema = {
  r'$schema': 'https://json-schema.org/draft/2020-12/schema',
  'type': 'object',
  'required': ['name'],
  'properties': {
    'name': {'type': 'string'},
    'flags': {
      'type': 'array',
      'items': {'type': 'string'},
    },
  },
  'additionalProperties': false,
};

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_jsr_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void git(String dir, List<String> args) {
    final r = Process.runSync('git', ['-C', p.join(root, dir), ...args]);
    if (r.exitCode != 0) fail('git ${args.join(' ')}: ${r.stderr}');
  }

  Future<List<String>> run(
    String scope, {
    Map<String, Object?> settings = const {},
  }) async {
    const rule = JsonSchemaRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.repository, scope),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: scope,
          files: listScopeFiles(root, p.join(root, scope)),
        ),
      ),
    );
    return [
      for (final f in findings)
        '${f.code} ${f.file}${f.line == null ? '' : ':${f.line}'} '
            '${f.message}',
    ];
  }

  test('AIBBAS-JSR-1: the named schema: the yaml-language-server line '
      'among the leading comments, else a top-level \$schema [2026-12-28]', () {
    expect(
      namedSchema(
        'a.yaml',
        '# header\n# yaml-language-server: \$schema=s.json\nname: x\n',
        {'name': 'x'},
      ),
      's.json',
    );
    expect(
      namedSchema('a.yaml', 'name: x\n# yaml-language-server: \$schema=s\n', {
        'name': 'x',
      }),
      isNull,
      reason: 'below the content it names nothing',
    );
    expect(
      namedSchema('a.json', '{}', {r'$schema': 'https://x/s'}),
      'https://x/s',
    );
    expect(namedSchema('a.json', '{}', {'a': 1}), isNull);
  });

  test('AIBBAS-JSR-2: YAML is read as YAML 1.2; a finding carries the '
      'line of its value [2026-12-28]', () {
    const text = 'name: on\nflags:\n  - a\n  - 3\n';
    expect(readDocument('a.yaml', text), {
      'name': 'on',
      'flags': ['a', 3],
    });
    expect(yamlLine(text, ['flags', 1]), 4);
    expect(yamlLine(text, const []), 1);
  });

  test(
    'AIBBAS-JSR-3: a file is validated by the schema it names: a '
    'relative file, or the meta-schema its \$schema names [2026-12-28]',
    () async {
      write('repo/schemas/item.schema.json', jsonEncode(_itemSchema));
      write(
        'repo/data/good.yaml',
        '# yaml-language-server: \$schema=../schemas/item.schema.json\n'
            'name: on\nflags: [a]\n',
      );
      write(
        'repo/data/bad.yaml',
        '# yaml-language-server: \$schema=../schemas/item.schema.json\n'
            'flags:\n  - a\n  - 3\nextra: 1\n',
      );
      write(
        'repo/broken.schema.json',
        jsonEncode({
          r'$schema': 'http://json-schema.org/draft-07/schema#',
          'required': 'name',
        }),
      );
      Process.runSync('git', ['init', '-q', p.join(root, 'repo')]);
      git('repo', ['add', '.']);
      final found = await run('repo');
      expect(found.where((f) => f.contains('good.yaml')), isEmpty);
      expect(found, [
        "files.json-schema.invalid repo/broken.schema.json required: 'name' is "
            "not of type 'array'",
        "files.json-schema.invalid repo/data/bad.yaml:2 (top level): 'name' is a "
            'required property',
        'files.json-schema.invalid repo/data/bad.yaml:2 (top level): Additional '
            "properties are not allowed ('extra' was unexpected)",
        'files.json-schema.invalid repo/data/bad.yaml:4 flags/1: 3 is not of '
            "type 'string'",
      ]);
    },
  );

  test(
    'AIBBAS-JSR-4: a schema nowhere, a broken file and an unsupported '
    'draft are findings; a schema folder is the registry [2026-12-28]',
    () async {
      write(
        'repo/a.yaml',
        '# yaml-language-server: \$schema=https://example.org/item\nname: x\n',
      );
      write('repo/b.yaml', '# yaml-language-server: \$schema=missing.json\n');
      write('repo/c.json', '{"\$schema": "https://x", ');
      write(
        'repo/d.json',
        jsonEncode({r'$schema': 'http://json-schema.org/draft-04/schema#'}),
      );
      write(
        'schemas/item.schema.json',
        jsonEncode({..._itemSchema, r'$id': 'https://example.org/item'}),
      );
      Process.runSync('git', ['init', '-q', p.join(root, 'repo')]);
      git('repo', ['add', '.']);
      final codes = [
        for (final f in await run('repo')) f.split(' ').take(2).join(' '),
      ];
      expect(codes, [
        'files.json-schema.unresolved repo/a.yaml',
        'files.json-schema.unresolved repo/b.yaml',
        'files.json-schema.parse repo/c.json',
        'files.json-schema.unsupported-dialect repo/d.json',
      ]);
      final configured = await run(
        'repo',
        settings: {
          'schemaFolders': ['schemas'],
        },
      );
      expect(configured.where((f) => f.contains('a.yaml')), isEmpty);
    },
  );

  test('AIBBAS-JSR-5: files other rules validate, test fixtures and '
      'untracked files are not judged [2026-12-28]', () async {
    const bad = '# yaml-language-server: \$schema=nowhere.json\nx: 1\n';
    for (final f in [
      'buildkit.yaml',
      'pkg/buildkit.yaml',
      'q/quest.yaml',
      'q/todos.q.todo.yaml',
      'pkg/test/fixtures/a.yaml',
      'untracked.yaml',
    ]) {
      write('repo/$f', bad);
    }
    Process.runSync('git', ['init', '-q', p.join(root, 'repo')]);
    git('repo', ['add', ':!untracked.yaml']);
    expect(await run('repo'), isEmpty);
  });
}
