/// `:projects`: the projects buildkit works on, as a table or one JSON
/// document (build_tom build_cleanup8; the VS Code extension reads the JSON).
///
/// `:projects` needs no build environment: a missing `required-environment`
/// entry of buildkit_master.yaml does not stop it (the extension runs it from
/// a process without TOM_BINARY_PATH or dart on PATH).
///
/// Test IDs: BK-PRJ-1..14.
@Timeout(Duration(minutes: 2))
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';
import 'package:tom_build_kit_base/src/v2/executors/projects_executor.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

void main() {
  late Directory ws;

  setUp(() {
    ws = Directory.systemTemp.createTempSync('bk_projects_');
    ws = Directory(ws.resolveSymbolicLinksSync());
    void write(String rel, String text) => File(p.join(ws.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write('buildkit_master.yaml', '');
    write('pkgs/core/pubspec.yaml', 'name: core_x\nversion: 2.0.0\n');
    write('pkgs/core/lib/src/a.dart', '');
    write('pkgs/core/buildkit.yaml', 'project_id: CX\nname: Core X\n');
    write('pkgs/core/test/fixture/pubspec.yaml', 'name: fixture\n');
    write('rt/py/pyproject.toml', '[project]\nname = "pyrt"\n');
    write('skipped/pubspec.yaml', 'name: skipped\n');
    write('skipped/buildkit_skip.yaml', '');
  });
  tearDown(() => ws.deleteSync(recursive: true));

  Future<(ToolResult, String)> buildkit(List<String> args) async {
    final out = StringBuffer();
    final previous = Directory.current;
    Directory.current = ws;
    try {
      final result = await ToolRunner(
        tool: buildkitTool,
        executors: {
          ...createBuildkitExecutors(),
          'projects': ProjectsExecutor(out: out),
        },
        output: StringBuffer(),
      ).run(args);
      return (result, out.toString());
    } finally {
      Directory.current = previous;
    }
  }

  test('BK-PRJ-1: --json prints one document: every project with identity, '
      'language and natures', () async {
    final (result, text) = await buildkit([':projects', '--json']);
    expect(result.success, isTrue, reason: result.errorMessage);
    final doc = jsonDecode(text) as Map<String, dynamic>;
    expect(doc['formatVersion'], projectsJsonFormatVersion);
    expect(doc['tool'], 'buildkit');
    expect(doc['root'], ws.path);
    expect(doc['count'], 2);
    final byPath = {
      for (final e in (doc['projects'] as List).cast<Map<String, dynamic>>())
        e['path']: e,
    };
    expect(byPath.keys.toSet(), {'pkgs/core', 'rt/py'});
    expect(byPath['pkgs/core'], {
      'id': 'CX',
      'idFromBuildkit': true,
      'name': 'Core X',
      'path': 'pkgs/core',
      'absolutePath': p.join(ws.path, 'pkgs', 'core'),
      'language': 'dart',
      'type': 'dart_package',
      'natures': ['dart_package', 'buildkit'],
      'customNatures': <String>[],
      'version': '2.0.0',
    });
    expect(byPath['rt/py']!['language'], 'python');
  });

  test('BK-PRJ-2: the selection options of every project command apply '
      '(-r, -p, --exclude-projects)', () async {
    final (_, recursive) = await buildkit(['-r', ':projects', '--json']);
    expect([
      for (final e in jsonDecode(recursive)['projects']) e['path'],
    ], contains('pkgs/core/test/fixture'));
    final (_, selected) = await buildkit(['-p', 'CX', ':projects', '--json']);
    expect([for (final e in jsonDecode(selected)['projects']) e['id']], ['CX']);
    final (_, excluded) = await buildkit([
      '--exclude-projects',
      'py',
      ':projects',
      '--json',
    ]);
    expect(jsonDecode(excluded)['count'], 1);
  });

  test('BK-PRJ-3: without --json a table and the count', () async {
    final (result, text) = await buildkit([':projects']);
    expect(result.success, isTrue);
    expect(text, contains('pkgs/core'));
    expect(text, contains('CX'));
    expect(text.trim().split('\n').last, '2 project(s)');
  });

  test('BK-PRJ-4: with -R from another directory the listing is of that '
      'root', () async {
    final out = StringBuffer();
    final result = await ToolRunner(
      tool: buildkitTool,
      executors: {
        ...createBuildkitExecutors(),
        'projects': ProjectsExecutor(out: out),
      },
      output: StringBuffer(),
    ).run(['-R', ws.path, '-s', ws.path, ':projects', '--json']);
    expect(result.success, isTrue, reason: result.errorMessage);
    expect(jsonDecode(out.toString())['count'], 2);
  });

  test('BK-PRJ-5: --all leaves out the navigation excludes of '
      'buildkit_master.yaml', () async {
    File(
      p.join(ws.path, 'buildkit_master.yaml'),
    ).writeAsStringSync("navigation:\n  exclude:\n    - 'rt/**'\n");
    final (_, defaults) = await buildkit([':projects', '--json']);
    expect(jsonDecode(defaults)['count'], 1);
    expect(jsonDecode(defaults)['all'], isFalse);
    final (_, all) = await buildkit([':projects', '--all', '--json']);
    expect(jsonDecode(all)['count'], 2);
    expect(jsonDecode(all)['all'], isTrue);
  });

  test('BK-PRJ-6: a missing required environment does not stop the listing; '
      'it still stops a command that needs it [2026-11-17]', () async {
    File(p.join(ws.path, 'buildkit_master.yaml')).writeAsStringSync('''
required-environment:
  env-variables:
    - name: BK_PRJ_SURELY_NOT_SET
      error: BK_PRJ_SURELY_NOT_SET is not set.
''');
    final (listed, text) = await buildkit([':projects', '--all', '--json']);
    expect(listed.success, isTrue, reason: listed.errorMessage);
    expect(jsonDecode(text)['count'], 2);
    final (proj, _) = await buildkit([':proj', '--json']);
    expect(proj.success, isTrue, reason: proj.errorMessage);

    final (versioner, _) = await buildkit([':versioner']);
    expect(versioner.success, isFalse);
    expect(versioner.errorMessage, 'Installation requirements not met');
  });

  group('--check-ids and --natures', () {
    void write(String rel, String text) => File(p.join(ws.path, rel))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);

    /// Beside core (CX) and py (no buildkit.yaml): an id breaking the rule,
    /// an id and a name used twice, custom natures right and wrong.
    void identityTree() {
      write('rt/py/buildkit.yaml', 'project_id: PY\n');
      write('a/one/pubspec.yaml', 'name: one_x\n');
      write(
        'a/one/buildkit.yaml',
        'project_id: TOM_SPEC_ENGINE\nnatures: [tom-framework]\n',
      );
      write('a/two/pubspec.yaml', 'name: two_x\n');
      write(
        'a/two/buildkit.yaml',
        'project_id: CX\nnatures: [Bad_Name, dart]\n',
      );
      write('b/c/CMakeLists.txt', 'project(c)\n');
      write('b/c/main.c', '');
      write('d/c/CMakeLists.txt', 'project(c)\n');
      write('d/c/main.c', '');
    }

    test('BK-PRJ-7: --check-ids on a clean tree reports nothing and exits 0 '
        '[2026-12-02]', () async {
      write('rt/py/buildkit.yaml', 'project_id: PY\nnatures: [tom-server]\n');
      final (result, text) = await buildkit([':projects', '--check-ids']);
      expect(result.success, isTrue, reason: text);
      expect(text, contains('no findings'));
      final (json, doc) = await buildkit([
        ':projects',
        '--check-ids',
        '--json',
      ]);
      expect(json.success, isTrue);
      expect(jsonDecode(doc)['findings'], isEmpty);
      expect(jsonDecode(doc)['count'], 2);
    });

    test('BK-PRJ-8: --check-ids reports a missing id, an id breaking the '
        'rule, an id and a name used twice with every path, a custom nature '
        'breaking the pattern or taking a detected name; exit 1 '
        '[2026-12-02]', () async {
      identityTree();
      final (result, doc) = await buildkit([
        ':projects',
        '--all',
        '--check-ids',
        '--json',
      ]);
      expect(result.success, isFalse);
      expect(result.exitCode, 1);
      final findings = (jsonDecode(doc)['findings'] as List)
          .cast<Map<String, dynamic>>();
      Iterable<Map<String, dynamic>> kind(String k) =>
          findings.where((f) => f['kind'] == k);
      expect(
        {for (final f in kind('missing-id')) f['paths'].single},
        {'b/c', 'd/c'},
      );
      final invalid = kind('invalid-id').single;
      expect(invalid['id'], 'TOM_SPEC_ENGINE');
      expect(invalid['paths'], ['a/one']);
      expect(invalid['reason'], contains('2 to 8'));
      final dupId = kind('duplicate-id').single;
      expect(dupId['id'], 'CX');
      expect(dupId['paths'], ['a/two', 'pkgs/core']);
      final dupName = kind('duplicate-name').single;
      expect(dupName['name'], 'c');
      expect(dupName['paths'], ['b/c', 'd/c']);
      final natures = kind('invalid-nature').toList();
      expect({for (final f in natures) f['nature']}, {'Bad_Name', 'dart'});
      expect(natures.every((f) => f['paths'].single == 'a/two'), isTrue);
      expect(
        natures.firstWhere((f) => f['nature'] == 'dart')['reason'],
        contains('detects'),
      );
    });

    test('BK-PRJ-12: --check-ids reports a project id that is also a quest '
        'key, a retired quest\'s reserved key included [2026-12-09]', () async {
      write('rt/py/buildkit.yaml', 'project_id: PY\n');
      write('_ai/quests/alpha/quest.yaml', 'type: folder\nkey: PY\n');
      write('_ai/quests/beta/quest.yaml', 'type: folder\nkey: BE\n');
      write(
        '_ai/quest_repos/gone.quest.yaml',
        'type: folder\nkey: CX\nretired: 2026-11-30\n',
      );
      final (result, doc) = await buildkit([
        ':projects',
        '--check-ids',
        '--json',
      ]);
      expect(result.exitCode, 1, reason: doc);
      final findings = (jsonDecode(doc)['findings'] as List)
          .cast<Map<String, dynamic>>()
          .where((f) => f['kind'] == 'quest-key')
          .toList();
      expect(
        {for (final f in findings) f['id']: f['paths']},
        {
          'PY': ['rt/py'],
          'CX': ['pkgs/core'],
        },
      );
      expect(
        findings.firstWhere((f) => f['id'] == 'PY')['reason'],
        contains('quest alpha'),
      );
      expect(
        findings.firstWhere((f) => f['id'] == 'CX')['reason'],
        contains('quest gone'),
      );
    });

    test('BK-PRJ-9: --check-ids as text names each finding with its paths '
        '[2026-12-02]', () async {
      identityTree();
      final (result, text) = await buildkit([':projects', '--check-ids']);
      expect(result.exitCode, 1);
      expect(text, contains('missing-id'));
      expect(text, contains('duplicate-name  c'));
      expect(text, contains('b/c'));
      expect(text, contains('d/c'));
      expect(text, contains('TOM_SPEC_ENGINE'));
      expect(text.trim().split('\n').last, contains('finding(s)'));
    });

    test('BK-PRJ-10: --natures counts every nature in use, detected and '
        'custom [2026-12-02]', () async {
      identityTree();
      final (result, text) = await buildkit([':projects', '--natures']);
      expect(result.success, isTrue, reason: text);
      expect(text, contains('tom-framework'));
      final (_, doc) = await buildkit([':projects', '--natures', '--json']);
      final natures = {
        for (final n
            in (jsonDecode(doc)['natures'] as List)
                .cast<Map<String, dynamic>>())
          n['name']: n,
      };
      expect(natures['buildkit']!['count'], 4);
      expect(natures['buildkit']!['custom'], isFalse);
      expect(natures['dart_package']!['count'], 1, reason: 'core has lib/');
      expect(natures['dart']!['count'], 2, reason: 'one and two (custom dart)');
      expect(natures['dart']!['custom'], isTrue, reason: 'two declares it');
      expect(natures['tom-framework']!['count'], 1);
      expect(natures['tom-framework']!['custom'], isTrue);
      expect(natures['c']!['count'], 2);
    });

    test(
      'BK-PRJ-11: --nature selects by a custom nature [2026-12-02]',
      () async {
        identityTree();
        final (result, doc) = await buildkit([
          '--nature',
          'tom-framework',
          ':projects',
          '--json',
        ]);
        expect(result.success, isTrue, reason: doc);
        expect(
          [for (final e in jsonDecode(doc)['projects']) e['path']],
          ['a/one'],
        );
      },
    );

    test('BK-PRJ-14: a nature a chained tool declares in nested_tools: is '
        'listed, counted with who declared it and selected by --nature, in a '
        'Dart and a Python project [2026-12-23]', () async {
      write('buildkit_master.yaml', '''
nested_tools:
  ormgen:
    binary: ormgen
    natures:
      orm:
        when:
          - dependency: drift
          - dependency: sqlalchemy
''');
      write(
        'pkgs/core/pubspec.yaml',
        'name: core_x\ndependencies:\n  drift: any\n',
      );
      write(
        'rt/py/pyproject.toml',
        '[project]\nname = "pyrt"\ndependencies = ["SQLAlchemy>=2"]\n',
      );
      final (_, listed) = await buildkit([':projects', '--json']);
      final natures = {
        for (final e in jsonDecode(listed)['projects']) e['path']: e['natures'],
      };
      expect(natures['pkgs/core'], contains('orm'));
      expect(natures['rt/py'], contains('orm'));
      final (_, counted) = await buildkit([':projects', '--natures', '--json']);
      final orm = (jsonDecode(counted)['natures'] as List)
          .cast<Map<String, dynamic>>()
          .singleWhere((n) => n['name'] == 'orm');
      expect(orm['count'], 2);
      expect(orm['custom'], isFalse);
      expect(orm['declaredBy'], 'ormgen');
      final (_, text) = await buildkit([':projects', '--natures']);
      expect(text, contains('(declared by ormgen)'));
      final (result, selected) = await buildkit([
        '--nature',
        'orm',
        ':projects',
        '--json',
      ]);
      expect(result.success, isTrue, reason: selected);
      expect(
        [for (final e in jsonDecode(selected)['projects']) e['path']]..sort(),
        ['pkgs/core', 'rt/py'],
      );
    });
  });

  test('BK-PRJ-13: --all lists the projects of the workspace model, the same '
      'entries in the same order as the traversal [2026-12-21]', () async {
    File(
      p.join(ws.path, 'buildkit_master.yaml'),
    ).writeAsStringSync('navigation:\n  exclude: [rt/**]\n');
    final (result, doc) = await buildkit([':projects', '--all', '--json']);
    expect(result.success, isTrue, reason: doc);
    final model = await WorkspaceModel.discover(ws.path);
    final traversal = await listProjects(
      ProjectTraversalInfo(scan: ws.path, executionRoot: ws.path),
    );
    final printed = [for (final e in jsonDecode(doc)['projects']) e];
    expect(printed, [for (final x in model.projects) x.listing.toJson()]);
    expect(printed, [for (final x in traversal) x.toJson()]);
    expect([for (final e in printed) e['path']], contains('rt/py'));
  });
}
