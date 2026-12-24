import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../fixtures/repo_shapes.dart';

void main() {
  group('BLDBAS-V2-SCN: FolderScanner Skip Files [2026-02-14]', () {
    late Directory tempDir;
    late String tempPath;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('folder_scanner_test_');
      tempPath = tempDir.path;
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void createDir(String relativePath) {
      Directory(p.join(tempPath, relativePath)).createSync(recursive: true);
    }

    void createFile(String relativePath, [String content = '']) {
      final file = File(p.join(tempPath, relativePath));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    test(
      'BLDBAS-V2-SCN-1: skips directory with tom_skip.yaml (global skip)',
      () async {
        // Setup: root with two subdirectories, one with tom_skip.yaml
        createDir('project_included');
        createFile('project_included/pubspec.yaml');
        createDir('project_skipped');
        createFile('project_skipped/pubspec.yaml');
        createFile('project_skipped/tom_skip.yaml', 'reason: Test skip');

        final scanner = FolderScanner();
        final results = await scanner.scan(tempPath, recursive: true);

        final paths = results.map((f) => p.basename(f.path)).toList();

        expect(paths, contains('project_included'));
        expect(
          paths,
          isNot(contains('project_skipped')),
          reason: 'Directory with tom_skip.yaml should be skipped',
        );
      },
    );

    test(
      'BLDBAS-V2-SCN-2: skips directory with tool-specific skip file (buildkit_skip.yaml)',
      () async {
        // Setup: root with two subdirectories, one with buildkit_skip.yaml
        createDir('project_included');
        createFile('project_included/pubspec.yaml');
        createDir('project_skipped');
        createFile('project_skipped/pubspec.yaml');
        createFile(
          'project_skipped/buildkit_skip.yaml',
          'reason: Buildkit skip',
        );

        final scanner = FolderScanner(); // Default toolBasename = 'buildkit'
        final results = await scanner.scan(tempPath, recursive: true);

        final paths = results.map((f) => p.basename(f.path)).toList();

        expect(paths, contains('project_included'));
        expect(
          paths,
          isNot(contains('project_skipped')),
          reason: 'Directory with buildkit_skip.yaml should be skipped',
        );
      },
    );

    test(
      'BLDBAS-V2-SCN-3: skips directory with custom tool skip file (issuekit_skip.yaml)',
      () async {
        // Setup: root with two subdirectories, one with issuekit_skip.yaml
        createDir('project_included');
        createFile('project_included/pubspec.yaml');
        createDir('project_skipped');
        createFile('project_skipped/pubspec.yaml');
        createFile(
          'project_skipped/issuekit_skip.yaml',
          'reason: Issuekit skip',
        );

        // Use issuekit as tool basename
        final scanner = FolderScanner(toolBasename: 'issuekit');
        final results = await scanner.scan(tempPath, recursive: true);

        final paths = results.map((f) => p.basename(f.path)).toList();

        expect(paths, contains('project_included'));
        expect(
          paths,
          isNot(contains('project_skipped')),
          reason: 'Directory with issuekit_skip.yaml should be skipped',
        );
      },
    );

    test(
      'BLDBAS-V2-SCN-4: tool-specific skip does not affect other tools',
      () async {
        // Setup: directory with buildkit_skip.yaml
        createDir('project');
        createFile('project/pubspec.yaml');
        createFile('project/buildkit_skip.yaml', 'reason: Buildkit only');

        // Scan with issuekit - should NOT be skipped by buildkit_skip.yaml
        final issuekitScanner = FolderScanner(toolBasename: 'issuekit');
        final issuekitResults = await issuekitScanner.scan(
          tempPath,
          recursive: true,
        );

        // Scan with buildkit - SHOULD be skipped
        final buildkitScanner = FolderScanner(toolBasename: 'buildkit');
        final buildkitResults = await buildkitScanner.scan(
          tempPath,
          recursive: true,
        );

        final issuekitPaths = issuekitResults
            .map((f) => p.basename(f.path))
            .toList();
        final buildkitPaths = buildkitResults
            .map((f) => p.basename(f.path))
            .toList();

        expect(
          issuekitPaths,
          contains('project'),
          reason: 'issuekit should not be affected by buildkit_skip.yaml',
        );
        expect(
          buildkitPaths,
          isNot(contains('project')),
          reason: 'buildkit should be skipped by buildkit_skip.yaml',
        );
      },
    );

    test('BLDBAS-V2-SCN-5: tom_skip.yaml affects all tools', () async {
      // Setup: directory with tom_skip.yaml
      createDir('project');
      createFile('project/pubspec.yaml');
      createFile('project/tom_skip.yaml', 'reason: Global skip');

      // Scan with different tools - all should be skipped
      final buildkitScanner = FolderScanner(toolBasename: 'buildkit');
      final issuekitScanner = FolderScanner(toolBasename: 'issuekit');
      final testkitScanner = FolderScanner(toolBasename: 'testkit');

      final buildkitResults = await buildkitScanner.scan(
        tempPath,
        recursive: true,
      );
      final issuekitResults = await issuekitScanner.scan(
        tempPath,
        recursive: true,
      );
      final testkitResults = await testkitScanner.scan(
        tempPath,
        recursive: true,
      );

      final buildkitPaths = buildkitResults
          .map((f) => p.basename(f.path))
          .toList();
      final issuekitPaths = issuekitResults
          .map((f) => p.basename(f.path))
          .toList();
      final testkitPaths = testkitResults
          .map((f) => p.basename(f.path))
          .toList();

      expect(
        buildkitPaths,
        isNot(contains('project')),
        reason: 'buildkit should be skipped by tom_skip.yaml',
      );
      expect(
        issuekitPaths,
        isNot(contains('project')),
        reason: 'issuekit should be skipped by tom_skip.yaml',
      );
      expect(
        testkitPaths,
        isNot(contains('project')),
        reason: 'testkit should be skipped by tom_skip.yaml',
      );
    });

    test(
      'BLDBAS-V2-SCN-6: skip file in nested directory stops descent',
      () async {
        // Setup: nested structure with skip file in middle
        createDir('parent/child_included');
        createFile('parent/child_included/pubspec.yaml');
        createDir('parent/child_skipped/grandchild');
        createFile('parent/child_skipped/pubspec.yaml');
        createFile('parent/child_skipped/grandchild/pubspec.yaml');
        createFile(
          'parent/child_skipped/tom_skip.yaml',
          'reason: Skip subtree',
        );

        final scanner = FolderScanner();
        final results = await scanner.scan(tempPath, recursive: true);

        final paths = results.map((f) => p.basename(f.path)).toList();

        expect(paths, contains('parent'));
        expect(paths, contains('child_included'));
        expect(
          paths,
          isNot(contains('child_skipped')),
          reason: 'child_skipped should be skipped',
        );
        expect(
          paths,
          isNot(contains('grandchild')),
          reason: 'grandchild should be skipped (subtree of skipped folder)',
        );
      },
    );

    test('BLDBAS-V2-SCN-7: skipFilename getter returns correct filename', () {
      final buildkitScanner = FolderScanner(); // Default
      final issuekitScanner = FolderScanner(toolBasename: 'issuekit');
      final testkitScanner = FolderScanner(toolBasename: 'testkit');

      expect(buildkitScanner.skipFilename, equals('buildkit_skip.yaml'));
      expect(issuekitScanner.skipFilename, equals('issuekit_skip.yaml'));
      expect(testkitScanner.skipFilename, equals('testkit_skip.yaml'));
    });

    test('BLDBAS-V2-SCN-8: kTomSkipYaml constant is correct', () {
      expect(kTomSkipYaml, equals('tom_skip.yaml'));
    });
  });

  group(
    'BLDBAS-V2-SCN-ALWAYS: FolderScanner honours kAlwaysSkipDirectories [2026-10-08]',
    () {
      // buildkit's pipelines walk with FolderScanner, which ignored the
      // always-skip list (only scanForDartProjects used it): a recursive scan
      // descended into nested ztmp/ scratch copies, build/ outputs and the _ai
      // state mount (it built _ai/quests/tom_brain/bench). al_the_bear binbuild2.
      late Directory tempDir;
      late String tempPath;

      setUp(() {
        tempDir = Directory.systemTemp.createTempSync('folder_scanner_always_');
        tempPath = tempDir.path;
      });

      tearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      void createFile(String relativePath, [String content = '']) {
        final file = File(p.join(tempPath, relativePath));
        file.parent.createSync(recursive: true);
        file.writeAsStringSync(content);
      }

      test(
        'BLDBAS-V2-SCN-ALWAYS-1: nested ztmp, build, node_modules and _ai are not scanned',
        () async {
          createFile('pkg/real/pubspec.yaml');
          createFile('pkg/real/ztmp/copy/pubspec.yaml');
          createFile('pkg/real/build/out/pubspec.yaml');
          createFile('tools/ztmp/doc_blocks/pubspec.yaml');
          createFile('web/node_modules/dep/pubspec.yaml');
          createFile('_ai/quests/q/bench/pubspec.yaml');

          final results = await FolderScanner().scan(tempPath, recursive: true);
          final rel = results
              .map((f) => p.relative(f.path, from: tempPath))
              .toList();

          expect(rel, contains(p.join('pkg', 'real')));
          for (final skipped in ['ztmp', 'build', 'node_modules', '_ai']) {
            expect(
              rel.where((r) => p.split(r).contains(skipped)),
              isEmpty,
              reason: '$skipped must never be scanned (found: $rel)',
            );
          }
        },
      );

      test(
        'BLDBAS-V2-SCN-ALWAYS-2: a symlinked _ai mount is not scanned either',
        () async {
          createFile('state/quests/q/bench/pubspec.yaml');
          createFile('container/app/pubspec.yaml');
          Link(
            p.join(tempPath, 'container', '_ai'),
          ).createSync(p.join(tempPath, 'state'));

          final results = await FolderScanner().scan(
            p.join(tempPath, 'container'),
            recursive: true,
          );
          final rel = results
              .map(
                (f) => p.relative(f.path, from: p.join(tempPath, 'container')),
              )
              .toList();

          expect(rel, contains('app'));
          expect(
            rel.where((r) => p.split(r).contains('_ai')),
            isEmpty,
            reason: 'the _ai link must not be followed (found: $rel)',
          );
        },
      );

      test('BLDBAS-V2-SCN-ALWAYS-4: --no-skip lifts skip markers, not the '
          'always-skip folders', () async {
        createFile('pkg/real/pubspec.yaml');
        createFile('marked/tom_skip.yaml');
        createFile('marked/inner/pubspec.yaml');
        createFile('tools/ztmp/doc_blocks/pubspec.yaml');
        createFile('pkg/real/build/out/pubspec.yaml');

        final results = await FolderScanner(
          ignoreSkipMarkers: true,
        ).scan(tempPath, recursive: true);
        final rel = results
            .map((f) => p.relative(f.path, from: tempPath))
            .toList();

        expect(
          rel,
          contains(p.join('marked', 'inner')),
          reason: '--no-skip walks into a folder with a skip marker',
        );
        for (final skipped in ['ztmp', 'build']) {
          expect(
            rel.where((r) => p.split(r).contains(skipped)),
            isEmpty,
            reason: '$skipped is never scanned, --no-skip or not (found: $rel)',
          );
        }
      });

      test('BLDBAS-V2-SCN-ALWAYS-3: _ai is in kAlwaysSkipDirectories', () {
        expect(
          kAlwaysSkipDirectories,
          containsAll(<String>['ztmp', '_ai', 'build']),
        );
      });
    },
  );

  group('BLDBAS-V2-SCN-REC: FolderScanner Project Recursion [2026-06-15]', () {
    // These tests pin the recursion contract that keeps `:compiler` (and every
    // other scanning tool) from building a project's test/example *fixture*
    // projects by default.
    //
    // Contract: the scanner ALWAYS descends through non-project container
    // directories to find projects, but only descends INTO a project directory
    // (one containing pubspec.yaml) when `recursive: true`. Tools default to
    // `recursive: false` (see ProjectTraversalInfo.recursive and the CLI
    // `--not-recursive` default), so a fixture project nested under a real
    // project's `test/` or `example/` is reached ONLY with `-r`/`--recursive`.
    //
    // Real-world case: tom_build_kit/test/fixtures/build_project/_build is a
    // (deliberately broken) fixture project that must not be compiled by a
    // default workspace build — only by an explicit recursive test run.
    late Directory tempDir;
    late String tempPath;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('folder_scanner_rec_test_');
      tempPath = tempDir.path;
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void createFile(String relativePath, [String content = '']) {
      final file = File(p.join(tempPath, relativePath));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    // A real project that nests fixture projects under test/ and example/,
    // mirroring tom_build_kit's layout.
    void createProjectWithNestedFixtures() {
      createFile('tool_project/pubspec.yaml', 'name: tool_project\n');
      createFile(
        'tool_project/test/fixtures/build_project/_build/pubspec.yaml',
        'name: _build\n',
      );
      createFile('tool_project/example/demo/pubspec.yaml', 'name: demo\n');
    }

    test(
      'BLDBAS-V2-SCN-REC-1: non-recursive scan skips a project\'s test/example '
      'fixture projects',
      () async {
        createProjectWithNestedFixtures();

        final scanner = FolderScanner();
        final results = await scanner.scan(
          tempPath,
        ); // recursive: false default

        final names = results.map((f) => p.basename(f.path)).toList();

        expect(
          names,
          contains('tool_project'),
          reason: 'the real project itself is always discovered',
        );
        expect(
          names,
          isNot(contains('_build')),
          reason:
              'a fixture project under test/ must NOT be entered by default; '
              'this is what keeps `:compiler` from building test fixtures',
        );
        expect(
          names,
          isNot(contains('demo')),
          reason:
              'a fixture project under example/ must NOT be entered by '
              'default',
        );
        expect(
          names,
          isNot(contains('test')),
          reason:
              'the scanner stops at the project boundary and never even '
              'descends into the project\'s test/ container',
        );
      },
    );

    test(
      'BLDBAS-V2-SCN-REC-2: recursive (-r) is the only way to descend into a '
      'project\'s nested fixture projects',
      () async {
        createProjectWithNestedFixtures();

        final scanner = FolderScanner();
        final results = await scanner.scan(tempPath, recursive: true);

        final names = results.map((f) => p.basename(f.path)).toList();

        expect(names, contains('tool_project'));
        expect(
          names,
          contains('_build'),
          reason: '`-r` descends into the project and finds nested fixtures',
        );
        expect(
          names,
          contains('demo'),
          reason: '`-r` also reaches example/ fixture projects',
        );
      },
    );

    test(
      'BLDBAS-V2-SCN-REC-3: container directories above a project are always '
      'traversed regardless of recursion',
      () async {
        // A top-level container (no pubspec.yaml) holding a project — this is
        // the normal workspace shape and must always be discovered.
        createFile('container/app/pubspec.yaml', 'name: app\n');

        final scanner = FolderScanner();
        final nonRecursive = await scanner.scan(tempPath);
        final names = nonRecursive.map((f) => p.basename(f.path)).toList();

        expect(
          names,
          contains('app'),
          reason:
              'scanning descends through plain containers to find '
              'projects even when non-recursive — only project boundaries '
              'gate recursion',
        );
      },
    );
  });

  group('BLDBAS-V2-SCN-WS: FolderScanner Workspace Boundaries [2026-02-14]', () {
    late Directory tempDir;
    late String tempPath;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('folder_scanner_ws_test_');
      tempPath = tempDir.path;
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void createDir(String relativePath) {
      Directory(p.join(tempPath, relativePath)).createSync(recursive: true);
    }

    void createFile(String relativePath, [String content = '']) {
      final file = File(p.join(tempPath, relativePath));
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(content);
    }

    test(
      'BLDBAS-V2-SCN-WS-2: stops at tool master config (buildkit_master.yaml)',
      () async {
        createDir('project');
        createFile('project/pubspec.yaml');
        createDir('sub_workspace/project');
        createFile('sub_workspace/buildkit_master.yaml');
        createFile('sub_workspace/project/pubspec.yaml');

        final scanner = FolderScanner(); // toolBasename = 'buildkit'
        final results = await scanner.scan(tempPath, recursive: true);

        final paths = results.map((f) => p.basename(f.path)).toList();

        expect(paths, contains('project'));
        expect(
          paths,
          isNot(contains('sub_workspace')),
          reason: 'Sub-workspace with buildkit_master.yaml should be skipped',
        );
      },
    );

    test(
      'BLDBAS-V2-SCN-WS-3: tool-specific master config for different tool',
      () async {
        createDir('project');
        createFile('project/pubspec.yaml');
        createDir('sub_workspace/project');
        createFile('sub_workspace/issuekit_master.yaml');
        createFile('sub_workspace/project/pubspec.yaml');

        // Scan with issuekit - should stop at issuekit_master.yaml
        final issuekitScanner = FolderScanner(toolBasename: 'issuekit');
        final issuekitResults = await issuekitScanner.scan(
          tempPath,
          recursive: true,
        );

        // Scan with buildkit - should NOT stop (different tool)
        final buildkitScanner = FolderScanner(toolBasename: 'buildkit');
        final buildkitResults = await buildkitScanner.scan(
          tempPath,
          recursive: true,
        );

        final issuekitPaths = issuekitResults
            .map((f) => p.basename(f.path))
            .toList();
        final buildkitPaths = buildkitResults
            .map((f) => p.basename(f.path))
            .toList();

        expect(
          issuekitPaths,
          isNot(contains('sub_workspace')),
          reason: 'issuekit should stop at issuekit_master.yaml',
        );
        expect(
          buildkitPaths,
          contains('sub_workspace'),
          reason: 'buildkit should not stop at issuekit_master.yaml',
        );
      },
    );
  });

  group('BLDBAS-V2-GIT: GitRepoFinder.findTopRepo [2026-02-14]', () {
    late Directory tempDir;
    late String tempPath;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('git_repo_finder_test_');
      tempPath = tempDir.path;
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    void createDir(String relativePath) {
      Directory(p.join(tempPath, relativePath)).createSync(recursive: true);
    }

    test('BLDBAS-V2-GIT-1: returns null when no git repo in path', () {
      createDir('project');

      final finder = GitRepoFinder();
      final result = finder.findTopRepo(p.join(tempPath, 'project'));

      expect(
        result,
        isNull,
        reason: 'Should return null when no .git found in path',
      );
    });

    test('BLDBAS-V2-GIT-2: finds single git repo in path', () {
      createDir('repo/.git');
      createDir('repo/project');

      final finder = GitRepoFinder();
      final result = finder.findTopRepo(p.join(tempPath, 'repo/project'));

      expect(
        result,
        equals(p.join(tempPath, 'repo')),
        reason: 'Should find the repo containing .git',
      );
    });

    test('BLDBAS-V2-GIT-3: finds topmost git repo with nested repos', () {
      // Outer repo
      createDir('outer/.git');
      // Inner (nested) repo
      createDir('outer/inner/.git');
      createDir('outer/inner/project');

      final finder = GitRepoFinder();
      final result = finder.findTopRepo(
        p.join(tempPath, 'outer/inner/project'),
      );

      expect(
        result,
        equals(p.join(tempPath, 'outer')),
        reason: 'Should find the topmost (outermost) repo',
      );
    });

    test(
      'BLDBAS-V2-GIT-4: finds topmost git repo with multiple nesting levels',
      () {
        // Level 1 (topmost)
        createDir('l1/.git');
        // Level 2
        createDir('l1/l2/.git');
        // Level 3
        createDir('l1/l2/l3/.git');
        createDir('l1/l2/l3/project');

        final finder = GitRepoFinder();
        final result = finder.findTopRepo(p.join(tempPath, 'l1/l2/l3/project'));

        expect(
          result,
          equals(p.join(tempPath, 'l1')),
          reason: 'Should find the topmost repo with deep nesting',
        );
      },
    );

    test('BLDBAS-V2-GIT-5: works when starting from repo root', () {
      createDir('repo/.git');

      final finder = GitRepoFinder();
      final result = finder.findTopRepo(p.join(tempPath, 'repo'));

      expect(
        result,
        equals(p.join(tempPath, 'repo')),
        reason: 'Should find repo when starting at repo root',
      );
    });

    test('BLDBAS-V2-GIT-6: handles .git file (submodule worktree)', () {
      // .git can be a file in submodules pointing to the real .git directory
      createDir('repo');
      File(
        p.join(tempPath, 'repo/.git'),
      ).writeAsStringSync('gitdir: ../.git/modules/repo');
      createDir('repo/project');

      final finder = GitRepoFinder();
      final result = finder.findTopRepo(p.join(tempPath, 'repo/project'));

      expect(
        result,
        equals(p.join(tempPath, 'repo')),
        reason: 'Should detect .git file as well as .git directory',
      );
    });
  });

  group('BLDBAS-V2-GIT-7: findTopRepo over nested repositories of both shapes '
      '[2026-11-17]', () {
    for (final shape in RepoShape.values) {
      test('nested repositories as ${shape.name}', () {
        final tempDir = Directory(
          Directory.systemTemp
              .createTempSync('git_top_shapes_')
              .resolveSymbolicLinksSync(),
        );
        addTearDown(() => tempDir.deleteSync(recursive: true));
        final top = p.join(tempDir.path, 'l1');
        makeRepo(top, '.', shape);
        makeRepo(top, 'l2', shape);
        makeRepo(top, 'l2/l3', shape);
        Directory(p.join(top, 'l2/l3/project')).createSync(recursive: true);

        final finder = GitRepoFinder();
        expect(finder.findTopRepo(p.join(top, 'l2/l3/project')), top);
        expect(finder.findTopRepo(p.join(top, 'l2')), top);
      });
    }
  });

  group('a project that says recursive: false', () {
    late Directory root;
    setUp(() => root = Directory.systemTemp.createTempSync('bb_rec_'));
    tearDown(() => root.deleteSync(recursive: true));

    void package(String rel, {String? buildkitYaml}) {
      final dir = Directory(p.join(root.path, rel))
        ..createSync(recursive: true);
      File(
        p.join(dir.path, 'pubspec.yaml'),
      ).writeAsStringSync('name: ${p.basename(rel)}\n');
      if (buildkitYaml != null) {
        File(p.join(dir.path, 'buildkit.yaml')).writeAsStringSync(buildkitYaml);
      }
    }

    List<String> names(List<FsFolder> found) =>
        [for (final f in found) p.basename(f.path)]..sort();

    test(
      'BLDBAS-REC-1: its buildkit.yaml keeps every tool out of its subfolders, '
      'also with -r [2026-11-16]',
      () async {
        package('outer', buildkitYaml: 'recursive: false\n');
        package('outer/test/fixtures/inner');
        package('other');
        package('other/example/nested');
        for (final tool in ['buildkit', 'testkit', 'issuekit']) {
          final found = await FolderScanner(
            toolBasename: tool,
          ).scan(root.path, recursive: true);
          expect(
            names(found),
            containsAll(['outer', 'other', 'nested']),
            reason: tool,
          );
          expect(names(found), isNot(contains('inner')), reason: tool);
        }
      },
    );

    test('BLDBAS-REC-2: only the top-level key counts; recursive: true and a '
        'nested recursive: false do not stop the walk [2026-11-16]', () async {
      package('a', buildkitYaml: 'recursive: true\n');
      package('a/fixtures/a_inner');
      package('b', buildkitYaml: 'compiler:\n  recursive: false\n');
      package('b/fixtures/b_inner');
      final found = await FolderScanner().scan(root.path, recursive: true);
      expect(names(found), containsAll(['a_inner', 'b_inner']));
    });
  });

  group('a directory symlink', () {
    late Directory tmp;
    late String root;
    late String outside;
    setUp(() {
      tmp = Directory.systemTemp.createTempSync('folder_scanner_links_');
      root = p.join(tmp.resolveSymbolicLinksSync(), 'ws');
      outside = p.join(tmp.resolveSymbolicLinksSync(), 'outside');
      for (final d in [
        'ws/pkg/lib',
        'ws/release/dmg',
        'outside/Big.app/pkg_out/lib',
      ]) {
        Directory(p.join(tmp.path, d)).createSync(recursive: true);
      }
      File(
        p.join(root, 'pkg', 'pubspec.yaml'),
      ).writeAsStringSync('name: pkg\n');
      File(
        p.join(outside, 'Big.app', 'pkg_out', 'pubspec.yaml'),
      ).writeAsStringSync('name: pkg_out\n');
      // A DMG staging folder links /Applications; a loop links back up.
      Link(p.join(root, 'release', 'dmg', 'Applications')).createSync(outside);
      Link(p.join(root, 'release', 'loop')).createSync(root);
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    test('BLDBAS-V2-SCN-LNK-1: the project scan, the git walk and '
        'scanForDartProjects do not descend into it: no escape out of the '
        'workspace, no loop [2026-12-24]', () async {
      final found = await FolderScanner()
          .scan(root, recursive: true)
          .timeout(const Duration(seconds: 30));
      final names = [for (final f in found) p.basename(f.path)];
      expect(names, contains('pkg'));
      expect(names, isNot(contains('pkg_out')));
      expect(names, isNot(contains('Applications')));
      expect(names, isNot(contains('loop')));
      expect(
        [
          for (final d in scanForDartProjects(root, recursive: true))
            p.basename(d),
        ],
        ['pkg'],
      );
      Process.runSync('git', ['init', '-q', p.join(outside, 'Big.app')]);
      final repos = await GitRepoFinder()
          .findAll(root)
          .timeout(const Duration(seconds: 30));
      expect([
        for (final r in repos) r.path,
      ], isNot(contains(endsWith('Big.app'))));
    });
  });
}
