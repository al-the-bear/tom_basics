/// The layout types of the workspace model (part Model, slice 1): the root,
/// its workspace folders, its repositories and its projects.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import 'config_file.dart';

/// The root of the tree the model describes.
///
/// A Tom root holds `.tom/tom_root.yaml` and the root's `repos.yaml`. A tree
/// without one (a single workspace checkout, such as the build tools'
/// workspace clone) is [standalone]: its root is the folder of its topmost
/// `repos.yaml`, else of its `buildkit_master.yaml`.
class TomRoot {
  TomRoot({
    required this.path,
    required this.standalone,
    this.tomRootFile,
    this.reposManifestPath,
    this.defaults = const {},
  });

  /// Absolute, normalized.
  final String path;

  /// Whether the tree is a workspace without its Tom root.
  final bool standalone;

  /// `.tom/tom_root.yaml`, absolute, when the root has one.
  final String? tomRootFile;

  /// The `repos.yaml` the repository view is read from (the root's, or a
  /// standalone workspace's own), absolute; null without one.
  final String? reposManifestPath;

  /// `defaults:` of `tom_root.yaml` (`ai`, `guidelines`, `config`: folders
  /// relative to the root), with the convention's values where it names
  /// none.
  final Map<String, String> defaults;

  /// The AI state's folder relative to the root (`_ai` unless
  /// `tom_root.yaml` names another).
  String get aiFolder => defaults['ai'] ?? '_ai';

  /// The configuration folder relative to the root (`.tom`).
  String get configFolder => defaults['config'] ?? '.tom';
}

/// A worktree of a repository: a release worktree beside its main clone
/// (`<clone>@release-<version>`) or a run worktree under `.worktrees/`. It
/// belongs to its main clone's [Repository] and is not counted as one.
class Worktree {
  const Worktree({required this.path, required this.kind, this.release});

  /// Relative to the root, with `/`.
  final String path;

  final WorktreeKind kind;

  /// The version of a release worktree.
  final String? release;
}

/// The kinds of [Worktree].
enum WorktreeKind { release, run }

/// One repository of the tree: an entry of a `repos.yaml` (present on disk
/// or not), the root itself, or a clone found on disk that no entry lists.
class Repository {
  Repository({
    required this.path,
    required this.absolutePath,
    required this.repoClass,
    this.entry,
    this.isRoot = false,
    this.url,
    this.branch,
    this.parent,
    List<Worktree>? worktrees,
  }) : worktrees = worktrees ?? [];

  /// Relative to the root, with `/`; `''` for the root.
  final String path;

  final String absolutePath;

  /// Its class against the disk (an entry, a quest clone, unmanaged,
  /// tool-owned, unknown, missing).
  final RepoClass repoClass;

  /// The `repos.yaml` entry; null for the root and for a clone no entry
  /// lists.
  final RepoEntry? entry;

  final bool isRoot;

  /// The origin remote, as `repos.yaml` (or the quest's record) writes it.
  final String? url;

  /// The branch it follows (absent for an upstream, which has a [pin]).
  final String? branch;

  /// The nearest repository that holds its folder (root-relative path), null
  /// for the root.
  final String? parent;

  /// Its release and run worktrees.
  final List<Worktree> worktrees;

  RepoKind? get kind => entry?.kind;
  String? get pin => entry?.pin;
  List<String>? get hosts => entry?.hosts;
  String? get description => entry?.description;

  /// The workspace whose `repos.yaml` lists it (root-relative, `''` for the
  /// root's file); null when no file lists it.
  String? get listedIn => entry?.workspace;

  /// Whether it is cloned on this host.
  bool get onDisk => repoClass != RepoClass.missing && present;

  /// Whether its entry is in the view on this host: false only for a
  /// workspace not cloned here (nothing below it is in the view).
  bool get present => entry?.present ?? true;
}

/// A workspace folder: a `kind: workspace` entry with its own `repos.yaml`
/// and, usually, its own `buildkit_master.yaml`; or the root of a standalone
/// tree that is a workspace.
class WorkspaceFolder {
  WorkspaceFolder({
    required this.path,
    required this.absolutePath,
    required this.present,
    this.description,
    this.reposManifestPath,
    this.master,
  });

  /// Relative to the root, with `/` (`''` for a standalone workspace).
  final String path;

  final String absolutePath;

  /// Whether it is cloned on this host.
  final bool present;

  /// Its `workspace:` description, when its own `repos.yaml` was read.
  final String? description;

  /// Its own `repos.yaml`, absolute, when present.
  final String? reposManifestPath;

  /// Its `buildkit_master.yaml`, when it has one.
  final ConfigFile? master;
}

/// One project as the build tools see it: the folder a project command
/// visits, with its identity, natures and place in the tree.
class Project {
  Project({
    required this.listing,
    required this.path,
    required this.manifestFiles,
    required this.groups,
    this.config,
    this.workspaceFolder,
    String? Function(String absolutePath)? repositoryOf,
  }) : _repositoryOf = repositoryOf;

  /// The entry `buildkit :projects --json` prints for it (paths relative to
  /// the project scope), as tom_build_base lists it.
  final ListedProject listing;

  /// Relative to the root, with `/`.
  final String path;

  /// The project files found in its folder (`pubspec.yaml`, `package.json`,
  /// `buildkit.yaml`, ...), names only.
  final List<String> manifestFiles;

  /// The project groups it belongs to (its repositories by folder name and
  /// path, and the `buildkit_group.yaml` folders above it).
  final Set<String> groups;

  /// Its `buildkit.yaml`, when it has one.
  final ConfigFile? config;

  final String? Function(String absolutePath)? _repositoryOf;

  /// The repository holding it (root-relative path); found on first use,
  /// when the model classes the clones on disk.
  late final String? repository = _repositoryOf?.call(absolutePath);

  /// The workspace folder holding it (root-relative path).
  final String? workspaceFolder;

  /// `project_id` of its `buildkit.yaml`, else its [name].
  String get id => listing.id;

  /// Whether [id] comes from `buildkit.yaml`.
  bool get idFromBuildkit => listing.idFromBuildkit;

  String get name => listing.name;
  String get absolutePath => listing.absolutePath;

  /// The language of its primary nature (`dart`, `typescript`, ...).
  String get language => listing.language;

  /// The name of its primary nature (`flutter`, `dart_package`, ...).
  String get primaryNature => listing.type;

  /// Every nature, detected then custom.
  List<String> get natures => listing.natures;
  List<String> get customNatures => listing.customNatures;
  String? get version => listing.version;
  String? get description => listing.description;
}
