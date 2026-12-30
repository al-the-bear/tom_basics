/// The `tools:` section and the compile cache of the projects' own programs.
///
/// Test IDs: AIBBAS-TLS-1..4.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

void main() {
  test('AIBBAS-TLS-1: tools: is read with entry, inputs, outputs and '
      'freshness; bad entries are problems [2026-12-22]', () {
    final problems = <ConfigProblem>[];
    final tools = ProjectTool.read(
      loadYaml('''
gen-tables:
  entry: tool/gen_tables.dart
  description: Writes the tables.
  inputs: ["data/*.csv"]
  outputs: [lib/src/tables.g.dart]
  freshness: [--check]
Bad: {entry: x.dart}
nodart: {entry: tool/x.py}
odd: {entry: tool/o.dart, colour: red}
'''),
      file: 'p/buildkit.yaml',
      problems: problems,
    );
    final t = tools['gen-tables']!;
    expect(t.entry, 'tool/gen_tables.dart');
    expect(t.description, 'Writes the tables.');
    expect(t.inputs, ['data/*.csv']);
    expect(t.outputs, ['lib/src/tables.g.dart']);
    expect(t.freshness, ['--check']);
    expect(tools.keys, ['gen-tables']);
    expect(problems.map((x) => x.key), [
      'tools.Bad',
      'tools.nodart',
      'tools.odd',
    ]);
  });

  test('AIBBAS-TLS-2: the schema of buildkit.yaml declares tools: and '
      'testkit: testers: [2026-12-22]', () {
    expect(
      validateSchema(buildkitSchema, {
        'tools': {
          'gen': {
            'entry': 'tool/gen.dart',
            'freshness': ['--check'],
          },
        },
        'testkit': {
          'testers': [
            {'name': 'conformance', 'tool': 'gen', 'report': 'tap'},
            {'name': 'golden', 'command': 'sh run.sh'},
          ],
        },
      }),
      isEmpty,
    );
    expect(
      validateSchema(buildkitSchema, {
        'tools': {
          'gen': {'entry': 'tool/gen.py'},
        },
        'testkit': {
          'testers': [
            {'name': 'neither'},
          ],
        },
      }).map((v) => v.pointer),
      ['/tools/gen/entry', '/testkit/testers/0'],
    );
  });

  group('the compile cache', () {
    late Directory project;
    late ToolCache cache;
    const tool = ProjectTool(name: 'hello', entry: 'tool/hello.dart');

    setUpAll(() {
      final tmp = Directory.systemTemp.createTempSync('aibb_tls_');
      project = Directory(p.join(tmp.path, 'pkg'))..createSync();
      File(
        p.join(project.path, 'pubspec.yaml'),
      ).writeAsStringSync('name: pkg\nenvironment:\n  sdk: ^3.5.0\n');
      File(p.join(project.path, 'tool', 'hello.dart'))
        ..parent.createSync()
        ..writeAsStringSync(
          "void main(List<String> a) => print('hello \${a.join(' ')}');\n",
        );
      cache = ToolCache(p.join(tmp.path, 'cache'));
    });
    tearDownAll(() => project.parent.deleteSync(recursive: true));

    test('AIBBAS-TLS-3: the first use compiles (resolving the package '
        'first), the next comes from the cache; the binary runs '
        '[2026-12-22]', () async {
      final logs = <String>[];
      final first = await cache.ensure(
        projectDir: project.path,
        projectId: 'PKG',
        tool: tool,
        log: logs.add,
      );
      expect(first.compiled, isTrue);
      expect(logs.first, contains('dart pub get'));
      expect(first.binary, p.join(cache.folder, 'PKG', 'hello', 'hello'));
      final run = Process.runSync(first.binary, ['a', 'b']);
      expect('${run.stdout}'.trim(), 'hello a b');
      final second = await cache.ensure(
        projectDir: project.path,
        projectId: 'PKG',
        tool: tool,
      );
      expect(second.compiled, isFalse);
      expect(second.key, first.key);
    });

    test('AIBBAS-TLS-4: a changed source or lock changes the key and '
        'compiles again; a missing entry or a compile error is refused '
        '[2026-12-22]', () async {
      final before = cache.keyOf(project.path, tool);
      File(p.join(project.path, 'lib', 'more.dart'))
        ..parent.createSync()
        ..writeAsStringSync('const x = 1;\n');
      final afterSource = cache.keyOf(project.path, tool);
      expect(afterSource, isNot(before));
      final lock = File(p.join(project.path, 'pubspec.lock'));
      lock.writeAsStringSync('${lock.readAsStringSync()}\n# changed\n');
      expect(cache.keyOf(project.path, tool), isNot(afterSource));
      final again = await cache.ensure(
        projectDir: project.path,
        projectId: 'PKG',
        tool: tool,
      );
      expect(again.compiled, isTrue);
      await expectLater(
        cache.ensure(
          projectDir: project.path,
          projectId: 'PKG',
          tool: const ProjectTool(name: 'gone', entry: 'tool/gone.dart'),
        ),
        throwsA(isA<ToolCacheException>()),
      );
      File(
        p.join(project.path, 'tool', 'broken.dart'),
      ).writeAsStringSync('void main() { undefined(); }\n');
      await expectLater(
        cache.ensure(
          projectDir: project.path,
          projectId: 'PKG',
          tool: const ProjectTool(name: 'broken', entry: 'tool/broken.dart'),
        ),
        throwsA(
          isA<ToolCacheException>().having(
            (e) => e.message,
            'message',
            contains('dart compile exe'),
          ),
        ),
      );
    });
  });
}
