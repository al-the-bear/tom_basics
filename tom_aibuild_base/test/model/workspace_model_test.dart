/// The workspace model's first slice on a fixture tree (fixture.dart):
/// the root, workspace folders, repositories with their classes and
/// worktrees, projects, the lookups, the problems and the edge cases of part
/// Model.
///
/// Test IDs: AIBBAS-WSM-1..17.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import 'fixture.dart';

void main() {
  late ModelFixture f;
  late WorkspaceModel model;

  Future<WorkspaceModel> discover(String rel, {bool? caseSensitive}) =>
      WorkspaceModel.discover(
        f.abs(rel),
        host: 'h1',
        caseSensitive: caseSensitive,
      );

  setUp(() async {
    f = ModelFixture.create();
    model = await discover('wa/pkg/one/lib');
  });
  tearDown(() => f.delete());

  List<String> codesOf(WorkspaceModel m, DiscoveryProblemCode code) => [
    for (final problem in m.problems)
      if (problem.code == code) problem.path,
  ];

  test('AIBBAS-WSM-1: the root is found from a folder deep inside, with its '
      'tom_root.yaml defaults', () {
    expect(model.root.path, f.root);
    expect(model.root.standalone, isFalse);
    expect(model.root.tomRootFile, f.abs('.tom/tom_root.yaml'));
    expect(model.root.reposManifestPath, f.abs('repos.yaml'));
    expect(model.root.aiFolder, '_ai');
    expect(model.host, 'h1');
  });

  test('AIBBAS-WSM-2: workspace folders, present or not; a present one with '
      'its own repos.yaml and buildkit_master.yaml', () {
    final byPath = {for (final w in model.workspaceFolders) w.path: w};
    expect(byPath.keys, unorderedEquals(['wa', 'wc']));
    final wa = byPath['wa']!;
    expect(wa.present, isTrue);
    expect(wa.description, 'Workspace a.');
    expect(wa.reposManifestPath, f.abs('wa/repos.yaml'));
    expect(wa.master!.kind, ConfigFileKind.master);
    expect(wa.master!.path, 'wa/buildkit_master.yaml');
    expect(wa.master!.raw['navigation'], isNotNull);
    expect(wa.master!.schemaRef, contains('buildkit_master.schema.json'));
    expect(byPath['wc']!.present, isFalse);
    expect(byPath['wc']!.master, isNull);
    expect(model.presentWorkspaceFolders.map((w) => w.path), ['wa']);
  });

  test('AIBBAS-WSM-3: repositories in their classes; nothing below an absent '
      'workspace; an entry for another host is not missing', () {
    final byPath = {for (final r in model.repositories) r.path: r};
    expect(byPath['']!.isRoot, isTrue);
    expect(byPath['tools']!.repoClass, RepoClass.entry);
    expect(byPath['tools']!.kind, RepoKind.code);
    expect(byPath['tools']!.description, 'The tools.');
    expect(byPath['wa/pkg/one']!.branch, 'dev');
    expect(byPath['wa/pkg/one']!.listedIn, 'wa');
    expect(byPath['wa/pkg/one']!.parent, 'wa');
    expect(byPath['tools']!.parent, '');
    expect(byPath['wa/scratch']!.repoClass, RepoClass.unmanaged);
    expect(byPath['stray']!.repoClass, RepoClass.unknown);
    expect(byPath['gone']!.repoClass, RepoClass.missing);
    expect(byPath['gone']!.onDisk, isFalse);
    expect(byPath.containsKey('wc/below'), isFalse);
    expect(byPath.containsKey('other'), isFalse);
    expect(codesOf(model, DiscoveryProblemCode.unknownClone), ['stray']);
    expect(codesOf(model, DiscoveryProblemCode.missingClone), ['gone']);
  });

  test('AIBBAS-WSM-4: release and run worktrees belong to their main clone '
      'and are not counted as repositories', () {
    final tools = model.repositories.singleWhere((r) => r.path == 'tools');
    final worktrees = {for (final w in tools.worktrees) w.path: w};
    expect(
      worktrees.keys,
      unorderedEquals(['tools@release-1.2.0', 'tools/.worktrees/run1']),
    );
    expect(worktrees['tools@release-1.2.0']!.kind, WorktreeKind.release);
    expect(worktrees['tools@release-1.2.0']!.release, '1.2.0');
    expect(worktrees['tools/.worktrees/run1']!.kind, WorktreeKind.run);
    final paths = model.repositories.map((r) => r.path);
    expect(paths, isNot(contains('tools/.worktrees/run1')));
    expect(paths, isNot(contains('tools@release-1.2.0')));
  });

  test('AIBBAS-WSM-5: the projects of the project scope, with their identity, '
      'files, configuration and place; skipped folders are left out', () {
    expect(model.projectScope, 'wa');
    expect(
      model.projects.map((x) => x.path),
      unorderedEquals(['wa/pkg/one', 'wa/pkg/two']),
    );
    final one = model.projectById('ONE')!;
    expect(one.idFromBuildkit, isTrue);
    expect(one.name, 'one_pkg');
    expect(one.version, '1.0.0');
    expect(one.language, 'dart');
    expect(one.natures, contains('tom-framework'));
    expect(one.customNatures, ['tom-framework']);
    expect(one.manifestFiles, ['pubspec.yaml', 'buildkit.yaml']);
    expect(one.config!.path, 'wa/pkg/one/buildkit.yaml');
    expect(one.config!.raw['future_key'], 'kept');
    expect(one.config!.schemaRef, 'x.json');
    expect(one.repository, 'wa/pkg/one');
    expect(one.workspaceFolder, 'wa');
    expect(one.groups, containsAll(['one', 'pkg/one']));
    expect(one.listing.path, 'pkg/one');
  });

  test('AIBBAS-WSM-6: projectAt, repositoryOf and workspaceFolderOf take the '
      'deepest folder holding a path, root-relative or absolute', () {
    expect(model.projectAt('wa/pkg/one/lib/one.dart')!.id, 'ONE');
    expect(model.projectAt(f.abs('wa/pkg/one'))!.id, 'ONE');
    expect(model.projectAt('wa/docs/guide.md'), isNull);
    expect(model.repositoryOf('wa/pkg/one/lib/one.dart')!.path, 'wa/pkg/one');
    expect(model.repositoryOf('wa/docs/guide.md')!.path, 'wa');
    expect(model.repositoryOf('README.md')!.path, '');
    expect(model.repositoryOf('gone/x')!.path, '');
    expect(model.workspaceFolderOf('wa/pkg/one')!.path, 'wa');
    expect(model.workspaceFolderOf('tools'), isNull);
    expect(model.projectById('nope'), isNull);
  });

  test('AIBBAS-WSM-7: a project_id breaking the pattern is a problem, not an '
      'error', () {
    expect(codesOf(model, DiscoveryProblemCode.invalidProjectId), [
      'wa/pkg/two',
    ]);
    expect(model.projectById('bad-id')!.path, 'wa/pkg/two');
  });

  test('AIBBAS-WSM-8: an entry listed in two files, and one listed above the '
      'workspace holding it, are problems; discovery goes on', () async {
    f.delete();
    f = ModelFixture.create(
      rootRepos:
          '$rootReposFile'
          '  - {path: wa/pkg/one, url: "git@example.org:o/one.git", kind: code, branch: main}\n'
          '  - {path: wa/deep, url: "git@example.org:o/deep.git", kind: code, branch: main}\n',
    );
    final m = await discover('wa');
    expect(codesOf(m, DiscoveryProblemCode.listedTwice), ['wa/pkg/one']);
    // wa/pkg/one keeps the place of the file that claimed it first (wa's);
    // wa/deep is listed only in the root's file, above workspace wa.
    expect(codesOf(m, DiscoveryProblemCode.listedAboveWorkspace), ['wa/deep']);
    expect(m.repositories.map((r) => r.path), contains('wa/pkg/one'));
    expect(m.projectById('ONE'), isNotNull);
  });

  test('AIBBAS-WSM-9: files(glob, scope): skip markers, unmanaged clones and '
      'hidden folders are left out; the _ai mount is followed once', () {
    final all = model.files('**.md');
    expect(all, contains('_ai/quests/q1/spec.docspecs.md'));
    expect(all, contains('wa/docs/guide.md'));
    expect(all, isNot(contains('wa/scratch/notes.md')));
    expect(all, isNot(contains('wa/hidden/secret.md')));
    expect(all.where((x) => x.endsWith('spec.docspecs.md')), hasLength(1));
    final inWa = model.files('**.md', scope: 'wa');
    expect(inWa, contains('wa/docs/guide.md'));
    expect(inWa, contains('wa/_ai/quests/q1/spec.docspecs.md'));
    expect(model.files('pkg/*/pubspec.yaml', scope: 'wa'), [
      'wa/pkg/one/pubspec.yaml',
      'wa/pkg/skipped/pubspec.yaml',
      'wa/pkg/two/pubspec.yaml',
    ]);
  });

  test('AIBBAS-WSM-10: yaml(path) is parsed once and cached; a file that '
      'does not read throws with its path', () {
    final doc = model.yaml('wa/buildkit_master.yaml');
    expect(
      identical(doc, model.yaml(f.abs('wa/buildkit_master.yaml'))),
      isTrue,
    );
    expect(model.yaml('wa/none.yaml'), isNull);
    expect(
      () => model.yaml('_ai/quests/bad/quest.yaml'),
      throwsA(
        isA<WorkspaceModelException>().having(
          (e) => e.path,
          'path',
          '_ai/quests/bad/quest.yaml',
        ),
      ),
    );
  });

  test('AIBBAS-WSM-11: a path through the symlinked _ai mount belongs to the '
      '_ai repository', () {
    expect(model.repositoryOf('wa/_ai/quests/q1/quest.yaml')!.path, '_ai');
  });

  test('AIBBAS-WSM-12: inside an unmanaged clone the tree is standalone: its '
      'root is the clone\'s topmost repos.yaml', () async {
    f.write('wa/scratch/repos.yaml', waReposFile.replaceAll('dev', 'main'));
    f.gitInit('wa/scratch/pkg/one');
    final m = await discover('wa/scratch/pkg/one');
    expect(m.root.path, f.abs('wa/scratch'));
    expect(m.root.standalone, isTrue);
    expect(m.workspaceFolders.single.path, '');
    expect(m.workspaceFolders.single.description, 'Workspace a.');
    expect(m.repositories.map((r) => r.path), containsAll(['', 'pkg/one']));
  });

  test('AIBBAS-WSM-13: a tree without .tom and repos.yaml: the buildkit '
      'workspace is the root', () async {
    final lone = Directory.systemTemp.createTempSync('aibb_lone_');
    try {
      final root = lone.resolveSymbolicLinksSync();
      File(p.join(root, 'buildkit_master.yaml')).writeAsStringSync('');
      File(p.join(root, 'app', 'pubspec.yaml'))
        ..parent.createSync()
        ..writeAsStringSync('name: app\n');
      final m = await WorkspaceModel.discover(p.join(root, 'app'));
      expect(m.root.path, root);
      expect(m.root.standalone, isTrue);
      expect(m.repositories, isEmpty);
      expect(m.projects.single.path, 'app');
    } finally {
      lone.deleteSync(recursive: true);
    }
  });

  test(
    'AIBBAS-WSM-14: ids and paths compare as the platform compares them',
    () async {
      final insensitive = await discover('wa', caseSensitive: false);
      expect(insensitive.projectById('one')!.path, 'wa/pkg/one');
      expect(insensitive.repositoryOf('WA/PKG/ONE')!.path, 'wa/pkg/one');
      final sensitive = await discover('wa', caseSensitive: true);
      expect(sensitive.projectById('one'), isNull);
    },
  );

  test('AIBBAS-WSM-15: an unknown key of repos.yaml is a note, kept', () async {
    f.write('repos.yaml', '${rootReposFile}future_list: []\n');
    final m = await discover('wa');
    expect(m.notes, [contains('future_list')]);
    expect(
      m.problems.where((x) => x.code == DiscoveryProblemCode.manifestInvalid),
      isEmpty,
    );
  });

  test('AIBBAS-WSM-16: a root repos.yaml that does not read is a problem; '
      'the projects are still discovered', () async {
    f.write('repos.yaml', 'version: [\n');
    final m = await discover('wa');
    expect(codesOf(m, DiscoveryProblemCode.manifestInvalid), isNotEmpty);
    expect(m.projectById('ONE'), isNotNull);
  });

  test('AIBBAS-WSM-17: an unmanaged clone in a hidden folder is classed '
      'unmanaged although the walk leaves hidden folders out; entries and '
      'unmanaged paths of the view [2026-12-21]', () async {
    f.write(
      'wa/repos.yaml',
      '$waReposFile  - {path: .tool/clone, notes: "a hidden tool clone"}\n',
    );
    f.gitInit('wa/.tool/clone');
    final m = await discover('wa');
    final r = m.repositories.singleWhere((x) => x.path == 'wa/.tool/clone');
    expect(r.repoClass, RepoClass.unmanaged);
    expect(r.parent, 'wa');
    expect(m.unmanaged, containsAll(['wa/scratch', 'wa/.tool/clone']));
    expect(
      m.entries.map((e) => e.path),
      containsAll(['tools', 'wa', 'wc', 'gone', 'other', 'wa/pkg/one']),
    );
    expect(m.entries.singleWhere((e) => e.path == 'wc').present, isFalse);
  });
}
