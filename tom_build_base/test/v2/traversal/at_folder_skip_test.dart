/// A folder with `@` in its name (a feature worktree beside its main clone,
/// `<main clone folder>@<branch>`) is entered by no walk from above: the
/// folder scanner, the git repository finder, the Dart project scan, the
/// package search and the repository set skip it, `--no-skip` included. A
/// walk started inside one works normally.
///
/// Test IDs: BLDBAS-ATF-1..9.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/seams.dart' show prefixedPackagesIn;
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  late Directory root;

  void file(String rel, [String text = '']) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void package(String rel) =>
      file('$rel/pubspec.yaml', 'name: ${p.basename(rel)}\n');

  /// A worktree's `.git` is a file naming its main clone's git folder.
  void worktreeGit(String rel) => file('$rel/.git', 'gitdir: /elsewhere\n');

  Set<String> rels(Iterable<String> paths) => {
    for (final path in paths) p.relative(path, from: root.path),
  };

  setUp(() {
    root = Directory(
      Directory.systemTemp.createTempSync('bb_atf_').resolveSymbolicLinksSync(),
    );
    // The main clone and its feature worktree beside it.
    Directory(p.join(root.path, 'code', '.git')).createSync(recursive: true);
    package('code/pkg');
    worktreeGit('code@feature-x');
    package('code@feature-x/pkg');
    // A worktree of a repository that holds other repositories links to
    // their main clones.
    Link(
      p.join(root.path, 'code@feature-x', 'neighbour'),
    ).createSync(p.join(root.path, 'code', 'pkg'));
  });
  tearDown(() => root.deleteSync(recursive: true));

  test('BLDBAS-ATF-1: the shared predicate skips hidden folders and folders '
      'with @ [2026-12-02]', () {
    expect(isSkippedFolderName('code@feature-x'), isTrue);
    expect(isSkippedFolderName('vscode@fix-issue-42'), isTrue);
    expect(isSkippedFolderName('.dart_tool'), isTrue);
    expect(isSkippedFolderName('code'), isFalse);
    expect(isSkippedFolderName('tom_build_base'), isFalse);
  });

  test('BLDBAS-ATF-2: the folder scanner finds no project under an @ folder '
      'from the root, --no-skip included, and the neighbour a symlink '
      'there points to only once [2026-12-02]', () async {
    for (final ignoreSkipMarkers in [false, true]) {
      final found = await FolderScanner(
        ignoreSkipMarkers: ignoreSkipMarkers,
      ).scan(root.path, recursive: true);
      final paths = rels([for (final f in found) f.path]);
      expect(
        paths,
        contains('code/pkg'),
        reason: '--no-skip $ignoreSkipMarkers',
      );
      expect(
        paths.where((x) => x.contains('@')),
        isEmpty,
        reason: '--no-skip $ignoreSkipMarkers',
      );
      expect(
        found.where((f) => f.path.endsWith('pkg')).length,
        1,
        reason: 'code/pkg once',
      );
    }
  });

  test('BLDBAS-ATF-3: a scan started inside an @ folder finds its projects '
      '[2026-12-02]', () async {
    final found = await FolderScanner().scan(
      p.join(root.path, 'code@feature-x'),
      recursive: true,
    );
    expect(
      rels([for (final f in found) f.path]),
      contains('code@feature-x/pkg'),
    );
  });

  test('BLDBAS-ATF-4: the git repository finder lists no repository under an @ '
      'folder from the root, --no-skip included; started inside it lists '
      'it [2026-12-02]', () async {
    for (final ignoreSkipMarkers in [false, true]) {
      final found = await GitRepoFinder(
        ignoreSkipMarkers: ignoreSkipMarkers,
      ).findAll(root.path);
      expect(rels([for (final f in found) f.path]), {'code'});
    }
    final inside = await GitRepoFinder().findAll(
      p.join(root.path, 'code@feature-x'),
    );
    expect(rels([for (final f in inside) f.path]), {'code@feature-x'});
  });

  test('BLDBAS-ATF-5: the Dart project scan skips an @ folder from the root and '
      'works started inside it [2026-12-02]', () {
    expect(rels(scanForDartProjects(root.path, recursive: true)), {'code/pkg'});
    expect(rels(scanForDartProjects(root.path)), isEmpty);
    package('top@branch');
    expect(rels(scanForDartProjects(root.path)), isEmpty, reason: 'one level');
    expect(
      rels(
        scanForDartProjects(
          p.join(root.path, 'code@feature-x'),
          recursive: true,
        ),
      ),
      contains('code@feature-x/pkg'),
    );
  });

  test('BLDBAS-ATF-6: the package search finds no package under an @ folder '
      '[2026-12-02]', () {
    package('code/tom_alpha');
    package('code@feature-x/tom_alpha');
    expect(
      rels([
        for (final x in prefixedPackagesIn(root.path, 'tom_')) x.directory,
      ]),
      {'code/tom_alpha'},
    );
  });

  test('BLDBAS-ATF-7: the repository set classes no clone under an @ folder '
      '[2026-12-02]', () {
    Directory(p.join(root.path, '.git')).createSync();
    file(
      'repos.yaml',
      'version: 1\n'
          'root: {url: https://example.com/root.git, branch: main}\n'
          'repos:\n'
          '  - {path: code, url: https://example.com/code.git, kind: code, '
          'branch: main}\n',
    );
    final set = RepoSet.load(root: root.path, host: 'h');
    expect([for (final m in set.members) m.relPath], ['', 'code']);
  });

  test('BLDBAS-ATF-8: a run started inside an @ folder is a tree of its own for '
      'the repository set [2026-12-02]', () {
    file(
      'repos.yaml',
      'version: 1\n'
          'root: {url: https://example.com/root.git, branch: main}\n'
          'repos: []\n',
    );
    expect(RepoSet.discover(p.join(root.path, 'code@feature-x')), isNull);
    expect(RepoSet.discover(p.join(root.path, 'code')), isNotNull);
  });

  test('BLDBAS-ATF-9: the repository id lookup registers no tom_repository.yaml '
      'under an @ folder [2026-12-02]', () {
    file('code/tom_repository.yaml', 'repository_id: CODE\n');
    file('code@feature-x/tom_repository.yaml', 'repository_id: WTREE\n');
    RepositoryIdLookup.clearCache(executionRoot: root.path);
    addTearDown(() => RepositoryIdLookup.clearCache(executionRoot: root.path));
    expect(RepositoryIdLookup.allIds(executionRoot: root.path), ['CODE']);
    expect(
      RepositoryIdLookup.resolveToFolder('CODE', executionRoot: root.path),
      p.join(root.path, 'code'),
    );
  });
}
