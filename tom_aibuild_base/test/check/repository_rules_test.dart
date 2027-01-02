/// The build-file, version-stamp, test-root and retired-reference rules:
/// check_buildkit_schemas.py, check_version_stamps.py,
/// check_build_tool_test_roots.py's and check_build_cleanup_references.py's
/// tests ported.
///
/// Test IDs: AIBBAS-REP-1..17.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_rep_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  Future<List<String>> run(
    CheckRule rule,
    String scope, {
    RuleRunClass runClass = RuleRunClass.project,
    Map<String, Object?> settings = const {},
  }) async {
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(runClass, scope),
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
        '${f.code} ${f.file}${f.line == null ? '' : ':${f.line}'}',
    ];
  }

  group('buildfile.schema and buildfile.master-schema', () {
    test('AIBBAS-REP-1: the schema line and the schema; a valid file is '
        'clean [2026-12-23]', () async {
      write(
        'ws/pkg/buildkit.yaml',
        '${schemaLine('ws/pkg/buildkit.yaml', buildkitSchema)}\n'
            'project_id: PKG\n',
      );
      expect(await run(const BuildFileSchemaRule(), 'ws/pkg'), isEmpty);
      expect(
        schemaLine('ws/pkg/buildkit.yaml', buildkitSchema),
        r'# yaml-language-server: $schema=../../.tom/json-schema/buildkit/buildkit.schema.json',
      );
    });

    test('AIBBAS-REP-2: a missing schema line and an invalid value are '
        'findings [2026-12-23]', () async {
      write('ws/pkg/buildkit.yaml', 'project_id: TOOLONGID9\n');
      expect(await run(const BuildFileSchemaRule(), 'ws/pkg'), [
        'buildfile.schema.schema-line ws/pkg/buildkit.yaml:1',
        'buildfile.schema.invalid ws/pkg/buildkit.yaml',
      ]);
    });

    test('AIBBAS-REP-14: the build files of projects nested in the project '
        '(an example, a sub-package, a test fixture, a zom_ project), which no '
        'project item visits, are judged too; `exclude` leaves some out '
        '[2026-12-31, every buildkit.yaml 2027-01-02]', () async {
      String valid(String rel, String id) =>
          '${schemaLine(rel, buildkitSchema)}\nproject_id: $id\n';
      write('ws/pkg/buildkit.yaml', valid('ws/pkg/buildkit.yaml', 'PKG'));
      write(
        'ws/pkg/example/buildkit.yaml',
        valid('ws/pkg/example/buildkit.yaml', 'FORGESHAREDUIEX'),
      );
      write(
        'ws/pkg/serverless/buildkit.yaml',
        valid('ws/pkg/serverless/buildkit.yaml', 'PKGSL'),
      );
      write('ws/pkg/test/fixture/buildkit.yaml', 'project_id: TOOLONGID9\n');
      write('ws/pkg/zom_tool/buildkit.yaml', 'project_id: TOOLONGID9\n');
      expect(await run(const BuildFileSchemaRule(), 'ws/pkg'), [
        'buildfile.schema.invalid ws/pkg/example/buildkit.yaml',
        'buildfile.schema.schema-line ws/pkg/test/fixture/buildkit.yaml:1',
        'buildfile.schema.invalid ws/pkg/test/fixture/buildkit.yaml',
        'buildfile.schema.schema-line ws/pkg/zom_tool/buildkit.yaml:1',
        'buildfile.schema.invalid ws/pkg/zom_tool/buildkit.yaml',
      ]);
      expect(
        await run(
          const BuildFileSchemaRule(),
          'ws/pkg',
          settings: {
            'exclude': <String>['test/**', 'zom_*/**'],
          },
        ),
        ['buildfile.schema.invalid ws/pkg/example/buildkit.yaml'],
      );
    });

    test('AIBBAS-REP-3: every master file of the workspace listing, minus '
        'the exclude globs [2026-12-23]', () async {
      write(
        'ws/buildkit_master.yaml',
        '${schemaLine('ws/buildkit_master.yaml', buildkitMasterSchema)}\n'
            'checks: {}\n',
      );
      write('ws/fixtures/buildkit_master.yaml', 'checks: 3\n');
      expect(
        await run(
          const BuildMasterSchemaRule(),
          'ws',
          runClass: RuleRunClass.workspace,
        ),
        [
          'buildfile.master-schema.schema-line ws/fixtures/buildkit_master.yaml:1',
          'buildfile.master-schema.invalid ws/fixtures/buildkit_master.yaml',
        ],
      );
      expect(
        await run(
          const BuildMasterSchemaRule(),
          'ws',
          runClass: RuleRunClass.workspace,
          settings: {
            'exclude': ['fixtures/**'],
          },
        ),
        isEmpty,
      );
    });
  });

  group('versions.stamp', () {
    const stamp = "class X {\n  static const String version = '1.2.0';\n}\n";
    test('AIBBAS-REP-4: a stamp matching its pubspec is clean; a stale one '
        'is a finding, noting a package the versioner skips '
        '[2026-12-23]', () async {
      write('pkg/pubspec.yaml', 'name: pkg\nversion: 1.2.0\n');
      write('pkg/lib/src/version.versioner.dart', stamp);
      expect(await run(const VersionStampRule(), 'pkg'), isEmpty);
      write('pkg/pubspec.yaml', 'name: pkg\nversion: 1.3.0\n');
      final found = await const VersionStampRule().check(
        RuleContext(
          scope: const RuleScope(RuleRunClass.project, 'pkg'),
          parameters: const {},
          snapshot: ScopeSnapshot(
            tomRoot: root,
            scopePath: 'pkg',
            files: listScopeFiles(root, p.join(root, 'pkg')),
          ),
        ),
      );
      expect(found.single.code, 'versions.stamp.stale');
      expect(found.single.message, contains('no `versioner:` section'));
      write('pkg/buildkit.yaml', 'versioner:\n');
      expect(await run(const VersionStampRule(), 'pkg'), [
        'versions.stamp.stale pkg/lib/src/version.versioner.dart',
      ]);
    });

    test('AIBBAS-REP-5: a stamp outside lib/ is none of the package\'s '
        '[2026-12-23]', () async {
      write('pkg/pubspec.yaml', 'name: pkg\nversion: 2.0.0\n');
      write('pkg/test/fixture/lib/version.versioner.dart', stamp);
      expect(await run(const VersionStampRule(), 'pkg'), isEmpty);
    });
  });

  group('tests.clone-root', () {
    List<String> kinds(String source) => [
      for (final (_, kind, _) in cloneRootFindings(source)) kind,
    ];

    test('AIBBAS-REP-15: a program the test carries in a multi-line string '
        '(raw or not) is no code of the test: its climbs are no finding; a '
        'climb after the string is [2027-01-02]', () {
      const source = """
const _copy = r'''
import 'dart:io';
void main(List<String> args) {
  final files = Directory('../lib_pkg/src').listSync();
  File('../lib_pkg/gen/all.txt').writeAsStringSync('x');
}
''';
const _other = '''
  File('../x').readAsStringSync();
''';
final bad = File('../../tom_workspace.yaml');
""";
      expect(cloneRootFindings(source), [
        (11, 'climb', "final bad = File('../../tom_workspace.yaml');"),
      ]);
    });

    test('AIBBAS-REP-17: a program a single-line string carries (a fixture '
        'the test writes) is no code either; a climb in code on the same '
        'line still is [2027-01-02]', () {
      const source = r'''
write('example/a.dart', "var f = File('../../elsewhere/thing.yaml');");
write('b.dart', "Directory.current.parent"); File('../out.txt');
''';
      expect(cloneRootFindings(source), [
        (2, 'climb', '''write('b.dart', "Directory.current.parent"); File('../out.txt');'''),
      ]);
    });

    test('AIBBAS-REP-6: walkers, finders from the current directory, climbs, '
        'a context from the current directory, a live root without the '
        'clone [2026-12-23]', () {
      expect(kinds('final r = nearestGitRoot();'), ['walker']);
      expect(kinds('final r = workspaceRootDir();'), ['walker']);
      expect(kinds('Directory _findWorkspaceRoot() {'), ['walker']);
      expect(kinds('final r = _repoRoot();'), ['walker']);
      expect(kinds('final r = findWorkspaceRoot();'), ['walker']);
      expect(kinds('tomFindWorkspaceRoot()'), ['finder']);
      expect(kinds('finder.findTopRepo(Directory.current.path)'), ['finder']);
      expect(kinds('finder.findTopRepo(p.join(tempPath, \'x\'))'), isEmpty);
      expect(kinds('tomFindWorkspaceRoot(from: Directory(tmp))'), isEmpty);
      expect(kinds('Directory.current.parent.path'), ['climb']);
      expect(kinds("p.join(Directory.current.path, '..', '..')"), ['climb']);
      expect(kinds("File('../../tom_workspace.yaml')"), ['climb']);
      expect(kinds('await ToolContext.load();'), ['context']);
      expect(
        kinds('await ToolContext.load(workspacePath: clone.root.path);'),
        isEmpty,
      );
      expect(kinds('final live = TomWorkspaceClone.findLiveRoot();'), ['live']);
      expect(
        kinds(
          'final live = TomWorkspaceClone.findLiveRoot();\n'
          'await TomWorkspaceClone.acquire(liveRoot: live);',
        ),
        isEmpty,
      );
    });

    test('AIBBAS-REP-7: directives, string data and comments are none; a '
        'marker with a reason lifts a finding, one without does not '
        '[2026-12-23]', () {
      expect(kinds("import '../../fixtures/zom_fixture.dart';"), isEmpty);
      expect(kinds("export '../helpers/x.dart';"), isEmpty);
      expect(kinds('\'"rootUri":"../../cache/hosted"\''), isEmpty);
      expect(kinds('// used to call nearestGitRoot() here'), isEmpty);
      expect(kinds('/// see [workspaceRootDir]'), isEmpty);
      expect(
        kinds('final r = _repoRoot(); // live-root: ok -- reads live locks'),
        isEmpty,
      );
      expect(
        kinds('// live-root: ok -- reads live locks\nfinal r = _repoRoot();'),
        isEmpty,
      );
      expect(kinds('final r = _repoRoot(); // live-root: ok'), ['walker']);
    });

    test('AIBBAS-REP-8: only the build-tool packages\' test/ files, fixture '
        'projects below test/ left out [2026-12-23]', () async {
      write('pkg/pubspec.yaml', 'name: tom_build_kit\n');
      write('pkg/test/a_test.dart', 'final r = nearestGitRoot();\n');
      write('pkg/lib/a.dart', 'final r = nearestGitRoot();\n');
      write('pkg/test/fixtures/proj/pubspec.yaml', 'name: proj\n');
      write(
        'pkg/test/fixtures/proj/lib/b.dart',
        'final r = nearestGitRoot();\n',
      );
      write('other/pubspec.yaml', 'name: other\n');
      write('other/test/a_test.dart', 'final r = nearestGitRoot();\n');
      expect(await run(const CloneRootRule(), 'pkg'), [
        'tests.clone-root.walker pkg/test/a_test.dart:1',
      ]);
      expect(await run(const CloneRootRule(), 'other'), isEmpty);
    });
  });

  group('retired.build-references', () {
    List<String> families(String text, [String path = 'doc/a.md']) => [
      for (final (f, _, _) in retiredReferences(path, text)) f,
    ];

    test('AIBBAS-REP-9: each family of retired names; the layout\'s '
        '.tom/tom_workspace.yaml is none [2026-12-23]', () {
      expect(families('see tom_workspace.yaml'), ['metadata-files']);
      expect(families('tom_project.yml'), ['metadata-files']);
      expect(families('workspace_state.yaml'), ['metadata-files']);
      expect(families('tom_build_state.json'), ['build-state']);
      expect(families('run ws_analyzer_all'), ['analyzer']);
      expect(families('class WorkspaceAnalyzer {'), ['analyzer']);
      expect(families('pubspec.yaml.tomplate'), ['analyzer']);
      expect(families('tom_build_cli'), ['tom-cli']);
      expect(families("import 'package:tom_build/tom_build.dart';"), [
        'tom-build-package',
      ]);
      expect(families('open tom.code-workspace'), ['code-workspace']);
      expect(families('TomBuildMasterFolder'), ['build-folder-natures']);
      expect(
        families('`<workspace>/.tom/tom_workspace.yaml` sets defaults'),
        isEmpty,
      );
      expect(
        families("write(path.join(ws, '.tom', 'tom_workspace.yaml'), x)"),
        isEmpty,
      );
      expect(
        families('the defaults of `tom_root.yaml` / `tom_workspace.yaml`'),
        isEmpty,
      );
    });

    test('AIBBAS-REP-10: the tom invocations and the binary; near misses '
        '[2026-12-23]', () {
      expect(families('tom :build'), ['tom-cli']);
      expect(families('  tom !release'), ['tom-cli']);
      expect(families('dart compile exe bin/tom.dart'), ['tom-cli']);
      expect(families(r'$TOM_BINARY_PATH/darwin-arm64/tom --version'), [
        'tom-cli',
      ]);
      expect(families('the `tom` binary'), ['tom-cli']);
      expect(families('tom_binaries/tom/darwin-arm64/tom'), ['tom-cli']);
      expect(families('custom :value and atom !x'), isEmpty);
      expect(families('the tenant `tom` is seeded'), isEmpty);
      expect(families('tom_binaries/tom/darwin-arm64/testkit'), isEmpty);
      expect(families('tom_build_base and tom_build_kit'), isEmpty);
      expect(families('my_tom.code-workspace'), isEmpty);
      expect(families('TomBuildFolderish'), isEmpty);
    });

    test('AIBBAS-REP-11: a tom_build dependency only in a pubspec, hand-kept '
        'groups only in a workspace file; a retired file is itself a '
        'finding; findings carry their line [2026-12-23]', () {
      expect(families('  tom_build: ^1.0.0', 'pkg/pubspec.yaml'), [
        'tom-build-package',
      ]);
      expect(families('  tom_build: ^1.0.0', 'pkg/other.yaml'), isEmpty);
      expect(families('groups:', 'tom_workspace.yaml'), [
        'metadata-files',
        'groups',
      ]);
      expect(families('groups:', 'buildkit_master.yaml'), ['groups']);
      expect(families('groups:', 'lib/x.yaml'), isEmpty);
      expect(families('buildkit --group uam'), isEmpty);
      expect(families('tom :groups uam'), ['tom-cli', 'groups']);
      expect(families('', 'ws/.tom/tom_workspace.yaml'), isEmpty);
      expect(
        [
          for (final (_, line, _) in retiredReferences(
            'a.md',
            'x\ny\nsee tom_build_state.json\n',
          ))
            line,
        ],
        [3],
      );
    });

    test('AIBBAS-REP-12: the rule reads the repository\'s tracked files '
        'through include and exclude [2026-12-23]', () async {
      Process.runSync('git', ['init', '-q', p.join(root, 'repo')]);
      write('repo/doc/a.md', 'run tom :build\n');
      write('repo/CHANGELOG.md', 'removed tom_build_cli\n');
      write('repo/.claude/b.md', 'tom_build_state.json\n');
      write('repo/untracked.md', 'tom :x\n');
      Process.runSync('git', [
        '-C',
        p.join(root, 'repo'),
        'add',
        'doc/a.md',
        'CHANGELOG.md',
        '.claude/b.md',
      ]);
      expect(
        await run(
          const RetiredBuildReferencesRule(),
          'repo',
          runClass: RuleRunClass.repository,
        ),
        [
          'retired.build-references.build-state repo/.claude/b.md:1',
          'retired.build-references.tom-cli repo/doc/a.md:1',
        ],
      );
      expect(
        await run(
          const RetiredBuildReferencesRule(),
          'repo',
          runClass: RuleRunClass.repository,
          settings: {
            'include': ['.claude/**'],
          },
        ),
        ['retired.build-references.build-state repo/.claude/b.md:1'],
      );
    });

    test('AIBBAS-REP-16: an include that reads no tracked file is a '
        'read-nothing finding, never a silent pass [2027-01-02]', () async {
      Process.runSync('git', ['init', '-q', p.join(root, 'repo')]);
      write('repo/doc/a.md', 'plain\n');
      Process.runSync('git', ['-C', p.join(root, 'repo'), 'add', 'doc/a.md']);
      expect(
        await run(
          const RetiredBuildReferencesRule(),
          'repo',
          runClass: RuleRunClass.repository,
          settings: {
            'include': ['nowhere/**'],
          },
        ),
        ['retired.build-references.read-nothing repo'],
      );
      expect(
        await run(
          const RetiredBuildReferencesRule(),
          'repo',
          runClass: RuleRunClass.repository,
        ),
        isEmpty,
      );
    });

    test('AIBBAS-REP-13: a .tom_metadata file and a bare ws_prepper are '
        'findings; a line naming the layout\'s .tom/tom_workspace.yaml and '
        'a retired tom_project.yaml is still one [2026-12-29]', () {
      expect(families('.tom_metadata/tom_master_test.yaml'), [
        'metadata-files',
      ]);
      expect(families('ws_prepper'), ['analyzer']);
      expect(families('`.tom/tom_workspace.yaml` and `tom_project.yaml`'), [
        'metadata-files',
      ]);
    });
  });
}
