/// Declared natures: a chained tool (or the workspace) declares a nature
/// and the tests that detect it; it is detected like a standard one — the
/// listing names it, `--nature` selects by it, a command restricts its runs
/// to it (`works_with_natures`) — in a Dart and in a non-Dart project.
///
/// Test IDs: BLDBAS-DNAT-1..10.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

List<NatureDeclaration> _parse(String yaml) =>
    NatureDeclaration.parseAll(loadYaml(yaml), source: 'tool');

class _Recording extends CommandExecutor {
  final calls = <String>[];

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    calls.add(p.basename(context.path));
    return ItemResult.success(path: context.path, name: context.name);
  }
}

void main() {
  late Directory root;

  setUp(() {
    root = Directory(
      Directory.systemTemp
          .createTempSync('bb_dnat_')
          .resolveSymbolicLinksSync(),
    );
  });
  tearDown(() {
    root.deleteSync(recursive: true);
    NatureRegistry.instance.reset();
  });

  void write(String relative, String content) =>
      File(p.join(root.path, relative))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(content);

  bool holds(String yaml, [String dir = '.']) =>
      _parse('n:\n  when:\n$yaml').single.matches(p.join(root.path, dir));

  test('BLDBAS-DNAT-1: a declaration reads its tests; a malformed one is '
      'refused naming where and what [2026-12-23]', () {
    final d = _parse('''
orm:
  description: An ORM is configured
  when:
    - dependency: sqlalchemy
    - key: tool.orm
      in: pyproject.toml
    - file: '*.orm.yaml'
      pattern: '^entities:'
''').single;
    expect(d.name, 'orm');
    expect(d.source, 'tool');
    expect(d.description, 'An ORM is configured');
    expect(d.when, hasLength(3));
    expect(d.toMap()['when'], [
      {'dependency': 'sqlalchemy'},
      {'key': 'tool.orm', 'in': 'pyproject.toml'},
      {'file': '*.orm.yaml', 'pattern': '^entities:'},
    ]);

    void refused(String yaml, String message) => expect(
      () => _parse(yaml),
      throwsA(
        isA<NatureDeclarationException>().having(
          (e) => e.message,
          'message',
          contains(message),
        ),
      ),
      reason: yaml,
    );
    refused('dart:\n  when: [{buildkit: x}]\n', 'standard nature');
    refused('Big:\n  when: [{buildkit: x}]\n', 'lower case');
    refused('my_nature:\n  when: [{buildkit: x}]\n', 'lower case');
    refused('x:\n  when: [{nope: y}]\n', 'unknown test nope');
    refused('x:\n  when: [{key: a}]\n', 'key: needs in:');
    refused('x:\n  when: [{in: a.yaml}]\n', 'a file alone is file:');
    refused('x:\n  when: [{pattern: a}]\n', 'pattern: needs file: or in:');
    refused('x:\n  when: [{file: "lib/**.dart"}]\n', 'not **');
    refused('x:\n  when: [{file: a, pattern: "("}]\n', 'no regular expression');
    refused('x:\n  when: []\n', 'lists no test');
    refused('x:\n  when:\n    buildkit: a\n', 'when: is a list');
    refused('x:\n  when: [{}]\n', 'has no test');
    refused('x:\n  other: 1\n', 'unknown key other');
    refused('- x\n', 'natures: is a map');
  });

  test('BLDBAS-DNAT-2: buildkit:, key: in YAML / JSON / TOML, file: globs and '
      'pattern: test the folder; all tests of an entry must hold, any entry '
      'is enough [2026-12-23]', () {
    write('buildkit.yaml', 'gen:\n  deep:\n    key: 1\n');
    write('package.json', '{"contributes": {"commands": []}, "name": "x"}');
    write('pyproject.toml', '''
[project]
name = "x"
dependencies = [
  "requests[socks]>=2",
]

[tool.orm.settings]
dialect = "pg"
a.b = 1
''');
    write('schema/a.orm.yaml', 'entities:\n  - User\n');

    expect(holds('    - buildkit: gen.deep.key\n'), isTrue);
    expect(holds('    - buildkit: gen.other\n'), isFalse);
    expect(
      holds('    - key: contributes.commands\n      in: package.json\n'),
      isTrue,
    );
    expect(holds('    - key: tool.orm\n      in: pyproject.toml\n'), isTrue);
    expect(
      holds('    - key: tool.orm.settings.a.b\n      in: pyproject.toml\n'),
      isTrue,
    );
    expect(
      holds('    - key: project.dependencies\n      in: pyproject.toml\n'),
      isTrue,
      reason: 'a multi-line array is one key',
    );
    expect(holds('    - key: tool.x\n      in: pyproject.toml\n'), isFalse);
    expect(holds('    - file: schema/*.orm.yaml\n'), isTrue);
    expect(holds('    - file: "*.orm.yaml"\n'), isFalse, reason: 'own folder');
    expect(
      holds("    - file: schema/*.orm.yaml\n      pattern: '^entities:'\n"),
      isTrue,
    );
    expect(
      holds("    - file: schema/*.orm.yaml\n      pattern: '^views:'\n"),
      isFalse,
    );
    expect(
      holds(
        "    - key: name\n      in: package.json\n      pattern: '\"x\"'\n",
      ),
      isTrue,
    );
    // All tests of an entry, any entry.
    expect(holds('    - buildkit: gen\n      file: missing.txt\n'), isFalse);
    expect(holds('    - file: missing.txt\n    - buildkit: gen\n'), isTrue);
  });

  test('BLDBAS-DNAT-3: dependency: reads the manifest of every language '
      '[2026-12-23]', () {
    Set<String> depsOf(Map<String, String> files) {
      final dir = Directory(
        p.join(root.path, 'p${files.length}_${files.keys.first.hashCode}'),
      )..createSync();
      for (final e in files.entries) {
        File(p.join(dir.path, e.key)).writeAsStringSync(e.value);
      }
      return projectDependencies(dir.path);
    }

    expect(
      depsOf({
        'pubspec.yaml':
            'name: a\ndependencies:\n  drift: ^2.0.0\ndev_dependencies:\n  test: any\n',
      }),
      containsAll(['drift', 'test']),
    );
    expect(
      depsOf({
        'package.json':
            '{"dependencies": {"react": "1"}, "devDependencies": {"@types/node": "1"}}',
      }),
      containsAll(['react', '@types/node']),
    );
    expect(
      depsOf({
        'pyproject.toml': '''
[project]
dependencies = ["SQLAlchemy>=2", 'pkg[extra]~=1.0']

[project.optional-dependencies]
dev = ["Pytest"]

[tool.poetry.dependencies]
python = "^3.11"
Flask_Login = "*"
''',
        'requirements.txt': '# pinned\nnumpy==1.26\n-r other.txt\n',
      }),
      allOf(
        containsAll(['sqlalchemy', 'pkg', 'pytest', 'flask-login', 'numpy']),
        isNot(contains('python')),
      ),
    );
    expect(
      depsOf({
        'Cargo.toml': '''
[package]
name = "a"

[dependencies]
serde = { version = "1", features = ["derive"] }

[dev-dependencies.tokio]
version = "1"

[target.'cfg(unix)'.dependencies]
libc = "0.2"
''',
      }),
      allOf(containsAll(['serde', 'tokio', 'libc']), isNot(contains('name'))),
    );
    expect(
      depsOf({
        'go.mod':
            'module x\n\nrequire github.com/spf13/cobra v1.8.0\n\nrequire (\n\tgolang.org/x/sync v0.6.0 // indirect\n)\n',
      }),
      containsAll([
        'github.com/spf13/cobra',
        'cobra',
        'golang.org/x/sync',
        'sync',
      ]),
    );
    expect(
      depsOf({
        'pom.xml':
            '<project><artifactId>me</artifactId><dependencies><dependency><groupId>org.hibernate</groupId><artifactId>hibernate-core</artifactId></dependency></dependencies></project>',
      }),
      allOf(
        containsAll(['hibernate-core', 'org.hibernate:hibernate-core']),
        isNot(contains('me')),
      ),
    );
    expect(
      depsOf({
        'build.gradle.kts':
            'dependencies { implementation("io.ktor:ktor-server-core:2.3.0") }\n',
      }),
      containsAll(['ktor-server-core', 'io.ktor:ktor-server-core']),
    );
    expect(
      depsOf({
        'build.sbt':
            'libraryDependencies += "org.typelevel" %% "cats-core" % "2.10.0"\n',
      }),
      containsAll(['cats-core', 'org.typelevel:cats-core']),
    );
    expect(
      depsOf({
        'CMakeLists.txt':
            'find_package(Boost REQUIRED)\nFetchContent_Declare(googletest URL x)\n',
      }),
      containsAll(['Boost', 'googletest']),
    );

    write('py/pyproject.toml', '[project]\ndependencies = ["SQLAlchemy"]\n');
    expect(holds('    - dependency: sqlalchemy\n', 'py'), isTrue);
    expect(holds('    - dependency: SQL_Alchemy\n', 'py'), isFalse);
    expect(
      holds('    - dependency: SQLAlchemy\n', 'py'),
      isTrue,
      reason: 'normalised as Python names are',
    );
  });

  test('BLDBAS-DNAT-4: the generator natures are declared ones, detected as '
      'D4rtGeneratorFolder and ReflectionGeneratorFolder [2026-12-23]', () {
    expect(NatureRegistry.builtin.map((d) => '${d.name}:${d.source}'), [
      'd4rt:tom_build_base',
      'reflection:tom_build_base',
    ]);
    write('g/pubspec.yaml', 'name: g\n');
    write('g/buildkit.yaml', 'd4rtgen:\n  modules: []\n');
    final natures = NatureDetector().detectNatures(
      FsFolder(path: p.join(root.path, 'g')),
    );
    final d4rt = natures.whereType<D4rtGeneratorFolder>().single;
    expect(d4rt.natureName, 'd4rt');
    expect(d4rt.declaration.source, 'tom_build_base');
    expect(natureNamesOf(natures), contains('d4rt'));
    expect(natures.whereType<ReflectionGeneratorFolder>(), isEmpty);
    expect(D4rtGeneratorFolder.configuredIn(p.join(root.path, 'g')), isTrue);
  });

  test('BLDBAS-DNAT-5: the registry: built-in, then tool definitions, then '
      'the nearest buildkit_master.yaml (nested_tools, then its own '
      'natures:), a later one replacing a name; a changed file is read again '
      '[2026-12-23]', () async {
    final registry = NatureRegistry();
    String sourceOf(String name, String dir) => registry
        .forFolder(p.join(root.path, dir))
        .singleWhere((d) => d.name == name)
        .source;
    write('a/pubspec.yaml', 'name: a\n');
    expect(sourceOf('d4rt', 'a'), 'tom_build_base');
    registry.register(_parse('d4rt:\n  when: [{file: x}]\n'));
    expect(sourceOf('d4rt', 'a'), 'tool');
    write('buildkit_master.yaml', '''
nested_tools:
  d4rtgen:
    binary: d4rtgen
    natures:
      d4rt:
        when: [{buildkit: d4rtgen}]
      api:
        when: [{file: openapi.yaml}]
natures:
  api:
    when: [{file: api.yaml}]
''');
    expect(sourceOf('d4rt', 'a'), 'd4rtgen');
    expect(sourceOf('api', 'a'), 'workspace');
    // A nested workspace: its own file, not the outer one.
    write(
      'nested/buildkit_master.yaml',
      'natures:\n  web:\n    when: [{file: index.html}]\n',
    );
    write('nested/b/pubspec.yaml', 'name: b\n');
    final nested = registry.forFolder(p.join(root.path, 'nested', 'b'));
    expect(nested.map((d) => d.name), containsAll(['web', 'd4rt']));
    expect(nested.map((d) => d.name), isNot(contains('api')));
    // A changed file is read again.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    write(
      'buildkit_master.yaml',
      'natures:\n  cli:\n    when: [{file: bin}]\n',
    );
    expect(
      registry.forFolder(p.join(root.path, 'a')).map((d) => d.name),
      containsAll(['cli', 'd4rt', 'reflection']),
    );
    expect(sourceOf('d4rt', 'a'), 'tool');
    // A malformed declaration is an error of its file.
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    write('buildkit_master.yaml', 'natures:\n  dart:\n    when: [{file: x}]\n');
    expect(
      () => registry.forFolder(p.join(root.path, 'a')),
      throwsA(
        isA<NatureDeclarationException>().having(
          (e) => e.message,
          'message',
          allOf(contains('buildkit_master.yaml'), contains('standard nature')),
        ),
      ),
    );
  });

  group('a chained tool declares a nature', () {
    setUp(() {
      // The chained tool `ormgen` brings `orm`: a Dart project depending on
      // drift, a Python project on SQLAlchemy, or a buildkit.yaml section.
      write('buildkit_master.yaml', '''
nested_tools:
  ormgen:
    binary: ormgen
    mode: standalone
    natures:
      orm:
        description: An ORM is configured
        when:
          - dependency: drift
          - dependency: sqlalchemy
          - buildkit: ormgen
''');
      write(
        'dartapp/pubspec.yaml',
        'name: dartapp\ndependencies:\n  drift: ^2.0.0\n',
      );
      write(
        'pyapp/pyproject.toml',
        '[project]\nname = "pyapp"\ndependencies = ["SQLAlchemy>=2"]\n',
      );
      write('plain/pubspec.yaml', 'name: plain\n');
      write('gopkg/go.mod', 'module example.com/gopkg\n');
      write('gopkg/buildkit.yaml', 'ormgen:\n  out: gen\n');
    });

    test('BLDBAS-DNAT-6: the listing names it in a Dart, a Python and a Go '
        'project [2026-12-23]', () async {
      final listed = {
        for (final l in await listProjects(
          ProjectTraversalInfo(executionRoot: root.path, scan: root.path),
        ))
          l.name: l,
      };
      expect(listed.keys, containsAll(['dartapp', 'pyapp', 'plain', 'gopkg']));
      expect(listed['dartapp']!.natures, containsAll(['dart', 'orm']));
      expect(listed['pyapp']!.natures, containsAll(['python', 'orm']));
      expect(listed['gopkg']!.natures, containsAll(['go', 'orm']));
      expect(listed['plain']!.natures, isNot(contains('orm')));
      expect(
        listed['pyapp']!.customNatures,
        isEmpty,
        reason: 'a declared nature, not a buildkit.yaml one',
      );
      expect(listed['pyapp']!.toJson()['natures'], contains('orm'));
    });

    test('BLDBAS-DNAT-7: --nature selects by it [2026-12-23]', () async {
      final names = <String>[];
      final result = await BuildBase.traverse(
        info: ProjectTraversalInfo(
          executionRoot: root.path,
          scan: root.path,
          natureSelectors: const ['orm'],
        ),
        worksWithNatures: const {DartProjectFolder, LanguageProjectFolder},
        run: (ctx) async {
          names.add(ctx.name);
          return true;
        },
      );
      expect(names..sort(), ['dartapp', 'gopkg', 'pyapp']);
      expect(result.unmatchedNatures, isEmpty);
    });

    test('BLDBAS-DNAT-8: a command restricted to it by name runs only there, '
        'in a multi-command and a single-command tool [2026-12-23]', () async {
      final orm = _Recording();
      final all = _Recording();
      final out = StringBuffer();
      final nav = ['-R', root.path, '-s', root.path, '-r'];
      final result = await ToolRunner(
        tool: const ToolDefinition(
          name: 'dnat',
          description: 'declared natures',
          features: NavigationFeatures.all,
          commands: [
            CommandDefinition(
              name: 'orm',
              description: 'ORM projects only',
              worksWithNatureNames: {'orm'},
            ),
            CommandDefinition(
              name: 'all',
              description: 'every project',
              worksWithNatures: {DartProjectFolder, LanguageProjectFolder},
            ),
          ],
        ),
        output: out,
        executors: {'orm': orm, 'all': all},
      ).run([...nav, ':orm', ':all']);
      expect(result.success, isTrue, reason: '$out');
      expect(orm.calls..sort(), ['dartapp', 'gopkg', 'pyapp']);
      expect(all.calls..sort(), ['dartapp', 'gopkg', 'plain', 'pyapp']);

      final single = _Recording();
      final singleResult = await ToolRunner(
        tool: const ToolDefinition(
          name: 'dnat1',
          description: 'declared natures, one command',
          mode: ToolMode.singleCommand,
          features: NavigationFeatures.all,
          worksWithNatureNames: {'orm'},
        ),
        output: StringBuffer(),
        executors: {'default': single},
      ).run(nav);
      expect(singleResult.success, isTrue);
      expect(single.calls..sort(), ['dartapp', 'gopkg', 'pyapp']);
    });
  });

  test('BLDBAS-DNAT-9: a tool definition brings its natures and its '
      'works_with_natures names through --dump-definitions; its run '
      'registers them [2026-12-23]', () async {
    final tool = ToolDefinition(
      name: 'ormgen',
      description: 'ORM generator',
      mode: ToolMode.singleCommand,
      features: NavigationFeatures.all,
      worksWithNatures: const {DartProjectFolder},
      worksWithNatureNames: const {'orm'},
      natureDeclarations: _parse('''
orm:
  description: 'An ORM: configured'
  when:
    - dependency: drift
    - file: '*.orm.yaml'
      pattern: '^entities:'
'''),
      commands: const [
        CommandDefinition(
          name: 'gen',
          description: 'generate',
          worksWithNatures: {DartProjectFolder},
          worksWithNatureNames: {'orm'},
        ),
      ],
    );
    final yaml = ToolDefinitionSerializer.toYaml(tool);
    final back = ToolDefinitionSerializer.fromYamlMap(
      loadYaml(yaml) as YamlMap,
    );
    expect(back.worksWithNatures, {DartProjectFolder});
    expect(back.worksWithNatureNames, {'orm'});
    expect(back.commands.single.worksWithNatureNames, {'orm'});
    final orm = back.natureDeclarations.single;
    expect(orm.source, 'ormgen');
    expect(orm.description, 'An ORM: configured');
    expect(orm.toMap(), tool.natureDeclarations.single.toMap());
    // An unknown type name is still ignored, not taken for a nature name.
    final old = ToolDefinitionSerializer.fromYamlMap(
      loadYaml(
            'name: t\nversion: 1\ndescription: t\nmode: single_command\n'
            'works_with_natures: [SomeOldFolder, DartPackageFolder]\n',
          )
          as YamlMap,
    );
    expect(old.worksWithNatures, {DartPackageFolder});
    expect(old.worksWithNatureNames, isEmpty);

    // The tool's own run registers its declarations.
    write('x/pubspec.yaml', 'name: x\ndependencies:\n  drift: any\n');
    final calls = _Recording();
    await ToolRunner(
      tool: tool.copyWith(commands: const []),
      output: StringBuffer(),
      executors: {'default': calls},
    ).run(['-R', root.path, '-s', root.path, '-r']);
    expect(calls.calls, ['x']);
    expect(
      NatureRegistry.instance
          .forFolder(p.join(root.path, 'x'))
          .map((d) => d.name),
      contains('orm'),
    );
  });

  test('BLDBAS-DNAT-10: a declared name a project also lists as a custom '
      'nature is named once [2026-12-23]', () {
    write(
      'buildkit_master.yaml',
      'natures:\n  web:\n    when: [{file: index.html}]\n',
    );
    write('w/pubspec.yaml', 'name: w\n');
    write('w/index.html', '<html></html>');
    write('w/buildkit.yaml', 'natures: [web]\n');
    final natures = NatureDetector().detectNatures(
      FsFolder(path: p.join(root.path, 'w')),
    );
    expect(natureNamesOf(natures).where((n) => n == 'web'), hasLength(1));
  });
}
