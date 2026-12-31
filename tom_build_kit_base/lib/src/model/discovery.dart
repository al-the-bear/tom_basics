/// Discovery: one pass that fills the layout of the workspace model from the
/// readers of tom_build_base (part Model, "Discovery").
///
/// 1. Find the root ([findModelRoot]).
/// 2. Compose the repositories from the `repos.yaml` files
///    (`ReposManifest.read`, collecting what is wrong instead of throwing)
///    and class the clones on disk against them (`RepoSet`).
/// 3. Walk the project scope once with the skip markers, as every build
///    command does (`listProjects`), keeping each folder's natures and
///    `buildkit.yaml` as the walk read them.
/// 4. Index projects and repositories (in `WorkspaceModel`).
library;

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart' show TomRootFile;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

import 'config_file.dart';
import 'discovery_problem.dart';
import 'layout.dart';
import 'paths.dart';
import 'wsom_files.dart';

/// The `.tom` marker of a Tom root.
const kTomRootFile = '.tom/tom_root.yaml';

/// The project files a project folder may hold, in the order
/// [Project.manifestFiles] lists them.
const kProjectFileNames = [
  'pubspec.yaml',
  'package.json',
  'tsconfig.json',
  'pyproject.toml',
  'setup.py',
  'pom.xml',
  'build.gradle',
  'build.gradle.kts',
  'go.mod',
  'Cargo.toml',
  'build.sbt',
  'CMakeLists.txt',
  'meson.build',
  'Makefile',
  kProjectConfigFile,
];

/// Where the tree a start folder belongs to has its root, and the
/// `repos.yaml` the repository view is read from.
class ModelRoot {
  const ModelRoot({
    required this.path,
    required this.standalone,
    this.manifestPath,
    this.manifest,
    this.manifestError,
    this.tomRootFile,
  });

  final String path;
  final bool standalone;
  final String? manifestPath;
  final ReposManifest? manifest;
  final List<String>? manifestError;
  final String? tomRootFile;
}

/// The root of the tree holding [start] (absolute):
///
/// - the Tom root: the folder of the root's `repos.yaml` at or above [start]
///   (`findReposRoot`), else the folder holding `.tom/tom_root.yaml`;
/// - unless [start] lies where that root's tree does not reach (inside an
///   unmanaged clone such as the workspace clone, or a skipped folder): then,
///   and without a Tom root, the tree is standalone and its root is the
///   topmost folder below the boundary holding a `repos.yaml` (a workspace's
///   own), else the `buildkit_master.yaml` workspace, else [start].
ModelRoot findModelRoot(String start) {
  final from = p.normalize(p.absolute(start));
  final reposRoot = findReposRoot(from);
  if (reposRoot != null) {
    final read = _readManifest(p.join(reposRoot, kReposManifestFile));
    final manifest = read.manifest;
    if (manifest == null || RepoSet.covers(reposRoot, manifest, from)) {
      return ModelRoot(
        path: reposRoot,
        standalone: false,
        manifestPath: p.join(reposRoot, kReposManifestFile),
        manifest: manifest,
        manifestError: read.error,
        tomRootFile: _tomRootFileIn(reposRoot),
      );
    }
    return _standaloneRoot(
      from,
      top: _outermostUncovered(from, reposRoot, manifest),
    );
  }
  final tomRoot = _findUp(from, (d) => _tomRootFileIn(d) != null);
  if (tomRoot != null) {
    return ModelRoot(
      path: tomRoot,
      standalone: false,
      tomRootFile: _tomRootFileIn(tomRoot),
    );
  }
  return _standaloneRoot(from);
}

/// The outermost folder at or above [from], below [root], that [root]'s
/// tree does not reach (an unmanaged clone, a skipped folder).
String _outermostUncovered(String from, String root, ReposManifest manifest) {
  var outermost = from;
  for (var dir = from; dir != root; dir = p.dirname(dir)) {
    if (!RepoSet.covers(root, manifest, dir)) outermost = dir;
    if (p.dirname(dir) == dir) break;
  }
  return outermost;
}

/// The root of a standalone tree holding [from]: the topmost folder holding
/// a `repos.yaml` from [from] up to [top] (default: the file system's root),
/// else the `buildkit_master.yaml` workspace there, else [from].
ModelRoot _standaloneRoot(String from, {String? top}) {
  String? topmost;
  for (var dir = from; ; dir = p.dirname(dir)) {
    if (File(p.join(dir, kReposManifestFile)).existsSync()) topmost = dir;
    if (dir == top || p.dirname(dir) == dir) break;
  }
  if (topmost != null) {
    final file = p.join(topmost, kReposManifestFile);
    final read = _readManifest(file);
    return ModelRoot(
      path: topmost,
      standalone: true,
      manifestPath: file,
      manifest: read.manifest,
      manifestError: read.error,
    );
  }
  final workspace = findWorkspaceRootOrNull(from);
  final inside =
      workspace != null &&
      (top == null || workspace == top || p.isWithin(top, workspace));
  return ModelRoot(path: inside ? workspace : from, standalone: true);
}

({ReposManifest? manifest, List<String>? error}) _readManifest(String file) {
  try {
    return (
      manifest: ReposManifest.read(file, collectProblems: true),
      error: null,
    );
  } on ReposManifestException catch (e) {
    return (manifest: null, error: e.problems);
  } on FileSystemException catch (e) {
    return (manifest: null, error: ['${e.message}: ${e.path}']);
  }
}

String? _tomRootFileIn(String dir) {
  final file = p.join(dir, p.joinAll(kTomRootFile.split('/')));
  return File(file).existsSync() ? file : null;
}

String? _findUp(String from, bool Function(String dir) test) {
  for (var dir = from; ; dir = p.dirname(dir)) {
    if (test(dir)) return dir;
    if (p.dirname(dir) == dir) return null;
  }
}

/// The `defaults:` of `.tom/tom_root.yaml` [file], as strings: read into
/// the generated [TomRootFile] (`readTomRootFile`); a file the generated
/// reader refuses is read as plain YAML, so a key it does not know yet
/// costs no default (the refusal is a `WorkspaceModel.wsomProblems` entry).
Map<String, String> tomRootDefaults(String? file) {
  if (file == null) return const {};
  final record = readTomRootFile(file).record;
  if (record != null) {
    return {
      for (final e
          in record.defaults?.toJson().entries ??
              const <MapEntry<String, Object?>>[])
        e.key: '${e.value}',
    };
  }
  try {
    final doc = loadYaml(File(file).readAsStringSync());
    final defaults = doc is YamlMap ? doc['defaults'] : null;
    if (defaults is! YamlMap) return const {};
    return {for (final e in defaults.entries) '${e.key}': '${e.value}'};
  } on Exception {
    return const {};
  }
}

/// The repositories of [set], each with its worktrees and parent, and the
/// problems their classes show.
({List<Repository> repositories, List<DiscoveryProblem> problems})
repositoriesOf(RepoSet set, ModelPaths paths) {
  final runWorktrees = <RepoSetMember>[];
  final members = <RepoSetMember>[];
  for (final m in set.members) {
    final isRunWorktree =
        m.repoClass == RepoClass.toolOwned &&
        m.relPath.split('/').contains(kWorktreesFolder);
    (isRunWorktree ? runWorktrees : members).add(m);
  }
  final repositories = <Repository>[];
  final listings = <String, List<Directory>>{};
  for (final m in members) {
    repositories.add(
      Repository(
        path: m.relPath,
        absolutePath: m.path,
        repoClass: m.repoClass,
        entry: m.entry,
        isRoot: m.isRoot,
        url: m.url,
        branch: m.expectedBranch,
        parent: m.isRoot ? null : _parentOf(m.relPath, members),
        worktrees: _releaseWorktrees(m, paths, listings),
      ),
    );
  }
  for (final w in runWorktrees) {
    final owner = _ownerOf(w.relPath, repositories, paths);
    owner?.worktrees.add(Worktree(path: w.relPath, kind: WorktreeKind.run));
  }
  repositories
    ..addAll(_unmanagedNotWalked(set, repositories, paths))
    ..sort((a, b) => a.path.compareTo(b.path));
  return (repositories: repositories, problems: _classProblems(members));
}

/// The unmanaged clones the walk of [set] does not reach (one in a hidden
/// folder, such as the `.tom_binaries` clone a VSIX packaging makes): an
/// `unmanaged:` path holding a clone is one, wherever it lies.
List<Repository> _unmanagedNotWalked(
  RepoSet set,
  List<Repository> found,
  ModelPaths paths,
) {
  final known = {for (final r in found) paths.key(r.path)};
  return [
    for (final rel in set.manifest.unmanaged)
      if (!known.contains(paths.key(rel)) &&
          FileSystemEntity.typeSync(p.join(paths.join(rel), '.git')) !=
              FileSystemEntityType.notFound)
        Repository(
          path: rel,
          absolutePath: paths.join(rel),
          repoClass: RepoClass.unmanaged,
          parent: _parentPath(rel, found),
        ),
  ];
}

String _parentPath(String rel, List<Repository> repos) {
  var best = '';
  for (final r in repos) {
    if (r.path.isNotEmpty &&
        rel.startsWith('${r.path}/') &&
        r.path.length > best.length) {
      best = r.path;
    }
  }
  return best;
}

String _parentOf(String rel, List<RepoSetMember> members) {
  var best = '';
  for (final m in members) {
    if (m.relPath.isNotEmpty &&
        rel.startsWith('${m.relPath}/') &&
        m.relPath.length > best.length) {
      best = m.relPath;
    }
  }
  return best;
}

/// The repository holding the `.worktrees/` folder [rel] lies in.
Repository? _ownerOf(String rel, List<Repository> repos, ModelPaths paths) {
  final folder = rel.substring(0, rel.lastIndexOf('/$kWorktreesFolder'));
  Repository? best;
  for (final r in repos) {
    if (paths.isAtOrBelow(r.path, folder) &&
        (best == null || r.path.length > best.path.length)) {
      best = r;
    }
  }
  return best;
}

final _releaseSuffix = RegExp(r'^@release-(.+)$');

/// The release worktrees beside [m]'s clone: `<clone>@release-<version>`.
/// [listings] caches each parent folder's subfolders for the discovery.
List<Worktree> _releaseWorktrees(
  RepoSetMember m,
  ModelPaths paths,
  Map<String, List<Directory>> listings,
) {
  if (m.isRoot || !m.onDisk) return [];
  final parent = p.dirname(m.path);
  final name = p.basename(m.path);
  final out = <Worktree>[];
  for (final d in listings[parent] ??= _directoriesOf(parent)) {
    final base = p.basename(d.path);
    if (!base.startsWith('$name@')) continue;
    final match = _releaseSuffix.firstMatch(base.substring(name.length));
    if (match == null) continue;
    if (FileSystemEntity.typeSync(p.join(d.path, '.git')) ==
        FileSystemEntityType.notFound) {
      continue;
    }
    final rel = paths.relative(d.path);
    if (rel == null) continue;
    out.add(
      Worktree(path: rel, kind: WorktreeKind.release, release: match.group(1)),
    );
  }
  return out;
}

List<Directory> _directoriesOf(String dir) {
  try {
    return Directory(dir)
        .listSync(followLinks: false)
        .whereType<Directory>()
        .toList();
  } on FileSystemException {
    return [];
  }
}

List<DiscoveryProblem> _classProblems(List<RepoSetMember> members) => [
  for (final m in members)
    if (m.repoClass == RepoClass.unknown)
      DiscoveryProblem(
        DiscoveryProblemCode.unknownClone,
        m.relPath,
        'a clone no repos.yaml lists (give it an entry, list it under '
        'unmanaged:, or move it out)',
      )
    else if (m.repoClass == RepoClass.missing)
      DiscoveryProblem(
        DiscoveryProblemCode.missingClone,
        m.relPath,
        'listed for this host but not cloned',
      ),
];

/// The problems of [manifest] itself: what its composition collected, and
/// each entry listed above the deepest present workspace holding its folder.
List<DiscoveryProblem> manifestProblems(ReposManifest manifest) {
  final out = <DiscoveryProblem>[
    for (final problem in manifest.problems) _composedProblem(problem),
  ];
  final workspaces = [
    for (final e in manifest.entries)
      if (e.kind == RepoKind.workspace && e.present) e.path,
  ];
  for (final e in manifest.entries) {
    for (final w in workspaces) {
      final holds = e.path.startsWith('$w/');
      final listedInside = e.workspace == w || e.workspace.startsWith('$w/');
      if (holds && !listedInside) {
        out.add(
          DiscoveryProblem(
            DiscoveryProblemCode.listedAboveWorkspace,
            e.path,
            'listed in ${e.workspace.isEmpty ? 'the root\'s' : '${e.workspace}\'s'} '
            'repos.yaml; it lies in workspace $w, whose own repos.yaml lists it',
          ),
        );
        break;
      }
    }
  }
  return out;
}

DiscoveryProblem _composedProblem(String problem) {
  final colon = problem.indexOf(': ');
  final path = colon < 0 ? '' : problem.substring(0, colon);
  return problem.contains('listed in two files')
      ? DiscoveryProblem(DiscoveryProblemCode.listedTwice, path, problem)
      : DiscoveryProblem(DiscoveryProblemCode.manifestInvalid, '', problem);
}

/// The projects of the traversal [selection] (every project of the project
/// scope by default), each with its `buildkit.yaml`, project files and
/// groups, as `buildkit :projects` lists them. Lines the walk prints go to
/// [log].
Future<List<({ListedProject listing, CommandContext context})>>
traverseProjects(
  ProjectTraversalInfo selection, {
  void Function(String line)? log,
}) async {
  final found = <({ListedProject listing, CommandContext context})>[];
  await runZoned(
    () => listProjects(
      selection,
      visit: (listing, context) =>
          found.add((listing: listing, context: context)),
    ),
    zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => log?.call(line),
    ),
  );
  return found;
}

/// The project files of [folder] (names, [kProjectFileNames] order).
List<String> projectFilesIn(String folder) => [
  for (final name in kProjectFileNames)
    if (File(p.join(folder, name)).existsSync()) name,
];
