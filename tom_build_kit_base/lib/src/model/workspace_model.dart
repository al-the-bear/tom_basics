/// The workspace model: the workspace as typed objects, filled by one
/// discovery, read by every tool through the same API (part Model).
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart'
    show AiWorkspace, ReposFile, TomRootFile;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

import '../config/checks_config.dart';
import '../config/typed_config.dart';
import 'config_file.dart';
import 'discovery.dart';
import 'discovery_problem.dart';
import 'layout.dart';
import 'paths.dart';
import 'wsom_files.dart';

/// A YAML file of the workspace that does not read.
class WorkspaceModelException implements Exception {
  WorkspaceModelException(this.path, this.message);

  /// Relative to the root, with `/`.
  final String path;
  final String message;

  @override
  String toString() => '$path: $message';
}

/// The workspace as buildkit sees it, as typed objects: the root, the
/// workspace folders, the repositories and the projects of the project scope
/// with their configuration. The AI state is read from it by tom_aibuild_base
/// (`AiState.of(model)`, `model.ai`).
///
/// Paths are relative to the root with `/` on every platform and compared as
/// the platform compares them ([ModelPaths]); absolute paths are accepted
/// wherever a path is taken.
class WorkspaceModel {
  WorkspaceModel._({
    required this.root,
    required this.paths,
    required this.host,
    required this.workspaceFolders,
    required this.entries,
    required this.unmanaged,
    required this.links,
    required this.notes,
    required this._layoutProblems,
    required this._loadRepositories,
  });

  /// Discovers the workspace holding [start] (absolute, or relative to the
  /// current directory) in one pass.
  ///
  /// The projects are those of the project scope: [projectRoot] (default:
  /// the `buildkit_master.yaml` workspace holding [start], else the root),
  /// selected as [projectSelection] selects them (default: every project of
  /// the scope, those the `navigation:` excludes keep from the build
  /// commands included, in build order) — the
  /// projects `buildkit :projects --all` lists there. [host] is the fleet id
  /// whose `repos.yaml` entries count (default: this machine's).
  /// [caseSensitive] overrides how paths are compared ([ModelPaths]). Lines
  /// the project walk prints (skipped folders) go to [log].
  static Future<WorkspaceModel> discover(
    String start, {
    String? projectRoot,
    ProjectTraversalInfo? projectSelection,
    String? host,
    bool? caseSensitive,
    void Function(String line)? log,
  }) async {
    final from = p.normalize(p.absolute(start));
    final found = findModelRoot(from);
    final paths = ModelPaths(found.path, caseSensitive: caseSensitive);
    final hostId = host ?? reposHostId(found.path);
    final tomRoot = TomRoot(
      path: found.path,
      standalone: found.standalone,
      tomRootFile: found.tomRootFile,
      reposManifestPath: found.manifestPath,
      defaults: tomRootDefaults(found.tomRootFile),
    );

    final manifest = found.manifest;
    final layoutProblems = <DiscoveryProblem>[
      for (final error in found.manifestError ?? const <String>[])
        DiscoveryProblem(DiscoveryProblemCode.manifestInvalid, '', error),
      if (manifest != null) ...manifestProblems(manifest),
    ];
    final model = WorkspaceModel._(
      root: tomRoot,
      paths: paths,
      host: hostId,
      workspaceFolders: _workspaceFolders(manifest, found, paths),
      entries: [...?manifest?.entries],
      unmanaged: [...?manifest?.unmanaged],
      links: [...?manifest?.links],
      notes: [...?manifest?.notes],
      layoutProblems: layoutProblems,
      loadRepositories: () =>
          _repositoriesOnDisk(found, manifest, hostId, paths),
    );

    final scope = p.normalize(
      p.absolute(projectRoot ?? findWorkspaceRootOrNull(from) ?? found.path),
    );
    final selection =
        projectSelection ??
        ProjectTraversalInfo(scan: scope, executionRoot: scope);
    final listed = await traverseProjects(selection, log: log);
    model._setProjects(paths.relative(scope) ?? '', scope, listed);
    return model;
  }

  /// The repositories of the tree as the clones on disk show them: the
  /// `RepoSet` of the root (its walk of the tree), or the root alone when no
  /// `repos.yaml` describes the tree.
  static ({List<Repository> repositories, List<DiscoveryProblem> problems})
  _repositoriesOnDisk(
    ModelRoot found,
    ReposManifest? manifest,
    String host,
    ModelPaths paths,
  ) {
    if (manifest != null) {
      final set = RepoSet.load(
        root: found.path,
        manifestPath: found.manifestPath,
        host: host,
        manifest: manifest,
      );
      return repositoriesOf(set, paths);
    }
    final isClone =
        FileSystemEntity.typeSync(p.join(found.path, '.git')) !=
        FileSystemEntityType.notFound;
    return (
      repositories: [
        if (isClone)
          Repository(
            path: '',
            absolutePath: found.path,
            repoClass: RepoClass.entry,
            isRoot: true,
          ),
      ],
      problems: const [],
    );
  }

  /// The root of the tree.
  final TomRoot root;

  /// How the model writes and compares paths.
  final ModelPaths paths;

  /// The fleet id whose entries count (`hosts:` of `repos.yaml`).
  final String host;

  /// The folder whose projects [projects] holds, relative to the root.
  String get projectScope => _projectScope;
  String _projectScope = '';

  /// Every workspace folder, present on this host or not.
  final List<WorkspaceFolder> workspaceFolders;

  /// The symlinks `repos.yaml` lists (paths relative to the root).
  final List<RepoLink> links;

  /// Every entry of the composed `repos.yaml` view: every host's, a
  /// workspace not cloned here included ([RepoEntry.present] false); nothing
  /// below an absent workspace. [repositories] holds those of this host and
  /// those on disk.
  final List<RepoEntry> entries;

  /// The fork registry: the present `kind: fork` entries, each with its
  /// `upstream`, `license`, `package` and `consumers` (relative to the
  /// folder of the `repos.yaml` listing it, [RepoEntry.workspace]).
  List<RepoEntry> get forks => [
    for (final e in entries)
      if (e.kind == RepoKind.fork && e.present) e,
  ];

  /// The paths `unmanaged:` lists (relative to the root): clones a tool makes
  /// and owns.
  final List<String> unmanaged;

  /// What the readers passed over without failing (unknown keys, a newer
  /// format version).
  final List<String> notes;

  /// The AI state's folder (`_ai`, or what `tom_root.yaml` names), absolute
  /// and resolved through links once: a root whose `_ai` is a symlink onto
  /// the one clone of the machine names the clone's real path, so a path
  /// through the link and one through the clone name the same file.
  String get aiFolder => _aiFolder ??= _realFolder(paths.join(root.aiFolder));
  String? _aiFolder;

  static String _realFolder(String absolute) {
    try {
      return Directory(absolute).resolveSymbolicLinksSync();
    } on FileSystemException {
      return absolute;
    }
  }

  /// `.tom/tom_root.yaml` read into the generated [TomRootFile] (no record
  /// without the file; a missing file is no problem).
  WsomRead<TomRootFile> get tomRootRecord => _tomRootRecord ??= readTomRootFile(
    root.tomRootFile ?? paths.join(kTomRootFile),
    problemPath: kTomRootFile,
  );
  WsomRead<TomRootFile>? _tomRootRecord;

  /// Every `repos.yaml` of the tree read into the generated [ReposFile],
  /// by its folder relative to the root (`''` for the root's own): the
  /// root's (or a standalone workspace's) and each present workspace
  /// folder's own. The composed view of them all is [entries],
  /// [workspaceFolders], [links] and [unmanaged].
  Map<String, WsomRead<ReposFile>> get reposFiles => _reposFiles ??= {
    for (final file in {
      ?root.reposManifestPath,
      for (final w in workspaceFolders)
        if (w.present) ?w.reposManifestPath,
    })
      paths.relative(p.dirname(file)) ?? p.dirname(file): readReposFile(
        file,
        problemPath: paths.relative(file) ?? file,
      ),
  };
  Map<String, WsomRead<ReposFile>>? _reposFiles;

  /// The AI workspaces of the root's AI folder (`_ai/workspaces/*.yaml`)
  /// read into the generated [AiWorkspace], by workspace name (the file's
  /// name without `.yaml`), sorted; empty without the folder.
  Map<String, WsomRead<AiWorkspace>> get aiWorkspaces =>
      _aiWorkspaces ??= _readAiWorkspaces();
  Map<String, WsomRead<AiWorkspace>>? _aiWorkspaces;

  Map<String, WsomRead<AiWorkspace>> _readAiWorkspaces() {
    final dir = Directory(p.join(aiFolder, 'workspaces'));
    if (!dir.existsSync()) return const {};
    final files = [
      for (final f in dir.listSync().whereType<File>())
        if (f.path.endsWith('.yaml')) f.path,
    ]..sort();
    return {
      for (final file in files)
        p.basenameWithoutExtension(file): readAiWorkspace(
          file,
          problemPath: '${root.aiFolder}/workspaces/${p.basename(file)}',
        ),
    };
  }

  /// What the WSOM files' generated readers found wrong: a file that does
  /// not read into its record, or a record breaking a rule of its
  /// definition ([DiscoveryProblemCode.wsomInvalid]). Read on first use;
  /// not part of [problems], which keeps the discovery's own findings.
  List<DiscoveryProblem> get wsomProblems => [
    ...tomRootRecord.problems,
    for (final r in reposFiles.values) ...r.problems,
    for (final r in aiWorkspaces.values) ...r.problems,
  ];

  final List<DiscoveryProblem> _layoutProblems;
  final ({List<Repository> repositories, List<DiscoveryProblem> problems})
  Function()
  _loadRepositories;

  List<Project> _projects = const [];

  /// The projects of the project scope, in the traversal's order (build
  /// order by default), as `buildkit :projects` lists them.
  List<Project> get projects => _projects;

  ({List<Repository> repositories, List<DiscoveryProblem> problems})? _onDisk;

  ({List<Repository> repositories, List<DiscoveryProblem> problems})
  get _repos {
    final loaded = _onDisk;
    if (loaded != null) return loaded;
    final repos = _onDisk = _loadRepositories();
    for (final r in repos.repositories) {
      _repoByPath[paths.key(r.path)] = r;
    }
    return repos;
  }

  /// Every repository: the root, every entry (missing ones included), every
  /// clone on disk in its class; worktrees are kept with their main clone.
  /// Sorted by path, parents before their children. Classing the clones
  /// walks the tree: it is done on first use of [repositories],
  /// [repositoryOf], [Project.repository] or [problems].
  List<Repository> get repositories => _repos.repositories;

  /// What discovery found wrong in the layout: the `repos.yaml` files, the
  /// clones on disk (classed on first use, see [repositories]) and the
  /// projects' ids. The AI state's own problems are tom_aibuild_base's
  /// `AiState.problems`, found when it is read.
  List<DiscoveryProblem> get problems => [
    ..._layoutProblems,
    ..._repos.problems,
    ..._projectProblems,
  ];

  List<DiscoveryProblem> _projectProblems = const [];

  final Map<String, Repository> _repoByPath = {};
  final Map<String, Project> _projectByPath = {};
  final Map<String, Project> _projectById = {};
  final Map<String, Object?> _yamlCache = {};

  /// The present workspace folders.
  List<WorkspaceFolder> get presentWorkspaceFolders => [
    for (final w in workspaceFolders)
      if (w.present) w,
  ];

  /// The project whose `project_id` (else name) is [id], or null.
  Project? projectById(String id) => _projectById[paths.key(id)];

  /// The project whose folder holds [path] (the deepest one), or null.
  Project? projectAt(String path) =>
      _deepest(path, (rel) => _projectByPath[paths.key(rel)]);

  /// The repository whose folder holds [path] (the deepest one on disk), or
  /// null outside every repository. A path through a symlink (an `_ai`
  /// mount) belongs to the repository its target lies in.
  Repository? repositoryOf(String path) {
    _repos;
    return _deepest(_resolved(path) ?? path, (rel) {
      final r = _repoByPath[paths.key(rel)];
      return r != null && r.onDisk ? r : null;
    });
  }

  /// The workspace folder holding [path] (the deepest present one), or null.
  WorkspaceFolder? workspaceFolderOf(String path) {
    final rel = paths.relative(path);
    if (rel == null) return null;
    WorkspaceFolder? best;
    for (final w in workspaceFolders) {
      if (w.present &&
          paths.isAtOrBelow(w.path, rel) &&
          (best == null || w.path.length > best.path.length)) {
        best = w;
      }
    }
    return best;
  }

  /// The files under [scope] (root-relative, default the root) whose path
  /// relative to [scope] matches [glob], root-relative and sorted. Hidden
  /// folders, the always-skipped folders (`build`, `node_modules`, `ztmp`,
  /// ...), folders holding `tom_skip.yaml`, unmanaged clones and folders
  /// of absent workspaces are left out; a symlinked folder (an `_ai` mount)
  /// is followed once, never a second time when it points into a folder
  /// already walked.
  List<String> files(String glob, {String scope = ''}) {
    final start = paths.relative(scope) ?? scope;
    final matcher = Glob(glob, context: p.posix);
    final skip = <String>{
      for (final r in repositories)
        if (r.repoClass == RepoClass.unmanaged || !r.present) paths.key(r.path),
    };
    final out = <String>[];
    final visited = <String>{};
    void walk(String rel, String abs) {
      String real;
      try {
        real = Directory(abs).resolveSymbolicLinksSync();
      } on FileSystemException {
        return;
      }
      if (!visited.add(real)) return;
      if (rel != start && File(p.join(abs, 'tom_skip.yaml')).existsSync()) {
        return;
      }
      final List<FileSystemEntity> entries;
      try {
        entries = Directory(abs).listSync(followLinks: false)
          ..sort((a, b) => a.path.compareTo(b.path));
      } on FileSystemException {
        return;
      }
      for (final e in entries) {
        final name = p.basename(e.path);
        final childRel = rel.isEmpty ? name : '$rel/$name';
        final isDir =
            e is Directory ||
            (e is Link && FileSystemEntity.isDirectorySync(e.path));
        if (isDir) {
          if (isSkippedFolderName(name) ||
              RepoSet.skippedFolders.contains(name) ||
              skip.contains(paths.key(childRel))) {
            continue;
          }
          walk(childRel, e.path);
        } else if (e is File || e is Link) {
          final inScope = start.isEmpty
              ? childRel
              : childRel.substring(start.length + 1);
          if (matcher.matches(inScope)) out.add(childRel);
        }
      }
    }

    walk(start, paths.join(start));
    return out..sort();
  }

  /// The YAML file [path] (root-relative or absolute) as `package:yaml`
  /// reads it, parsed once per model and cached; null when it does not
  /// exist. Throws [WorkspaceModelException] when it does not read.
  Object? yaml(String path) {
    final abs = paths.absolute(path);
    final key = paths.key(abs);
    if (_yamlCache.containsKey(key)) return _yamlCache[key];
    final file = File(abs);
    if (!file.existsSync()) return _yamlCache[key] = null;
    try {
      return _yamlCache[key] = loadYaml(file.readAsStringSync());
    } on YamlException catch (e) {
      throw WorkspaceModelException(paths.relative(abs) ?? abs, e.message);
    }
  }

  List<WorkspaceConfig>? _workspaceConfigs;
  final Map<String, ProjectConfig> _projectConfigs = {};
  final List<ConfigProblem> _configProblems = [];

  /// The `buildkit_master.yaml` files of the tree, typed: the root's (read
  /// for the AI state and the root's own repository), every present
  /// workspace folder's, and the project scope's (the buildkit workspace the
  /// model was discovered in, also when no `repos.yaml` lists it). Read on
  /// first use.
  List<WorkspaceConfig> get workspaceConfigs =>
      _workspaceConfigs ??= _readWorkspaceConfigs();

  List<WorkspaceConfig> _readWorkspaceConfigs() {
    final seen = <String>{};
    final out = <WorkspaceConfig>[];
    void add(ConfigFile? file) {
      if (file == null || !seen.add(paths.key(file.path))) return;
      out.add(WorkspaceConfig.read(file, problems: _configProblems));
    }

    add(_masterFile(p.join(root.path, kMasterConfigFile), paths));
    for (final w in presentWorkspaceFolders) {
      add(w.master);
    }
    add(
      _masterFile(p.join(paths.join(projectScope), kMasterConfigFile), paths),
    );
    return out;
  }

  /// The `buildkit_master.yaml` that governs [path]: the one of the deepest
  /// folder holding both the file and [path] (a workspace folder's, else
  /// the root's), or null.
  WorkspaceConfig? workspaceConfigOf(String path) {
    final rel = paths.relative(path);
    if (rel == null) return null;
    WorkspaceConfig? best;
    var bestDepth = -1;
    for (final c in workspaceConfigs) {
      final folder = _folderOf(c.file.path);
      final depth = folder.isEmpty ? 0 : folder.split('/').length;
      if (paths.isAtOrBelow(folder, rel) && depth > bestDepth) {
        best = c;
        bestDepth = depth;
      }
    }
    return best;
  }

  /// [project]'s `buildkit.yaml`, typed; null when it has none.
  ProjectConfig? projectConfig(Project project) {
    final file = project.config;
    if (file == null) return null;
    return _projectConfigs[file.path] ??= ProjectConfig.read(
      file,
      problems: _configProblems,
    );
  }

  /// The navigation settings of [project], each with its origin.
  NavigationSettings navigationOf(Project project) =>
      NavigationSettings.resolve(
        workspace: workspaceConfigOf(project.absolutePath),
        project: projectConfig(project),
      );

  /// The repository scopes of [config] that hold [path], outermost first.
  List<RepositoryScope> scopesOf(WorkspaceConfig config, String path) {
    final rel = paths.relative(path);
    if (rel == null) return const [];
    final folder = _folderOf(config.file.path);
    String full(RepositoryScope s) =>
        folder.isEmpty ? s.scope : '$folder/${s.scope}';
    final holding = [
      for (final s in config.scopes)
        if (paths.isAtOrBelow(full(s), rel)) s,
    ]..sort((a, b) => a.scope.length.compareTo(b.scope.length));
    return holding;
  }

  /// [rule]'s configuration at [path]: [defaults] and [defaultSeverity]
  /// (the rule's declaration), then the governing `buildkit_master.yaml`,
  /// its repository scopes holding [path], and the `buildkit.yaml` of the
  /// project holding [path] — each value with its origin.
  RuleSettings ruleSettings(
    String rule,
    String path, {
    Map<String, Object?> defaults = const {},
    CheckSeverity? defaultSeverity,
  }) {
    final levels =
        <({ChecksConfig checks, ConfigOrigin origin, String file})>[];
    final workspace = workspaceConfigOf(path);
    if (workspace != null) {
      levels.add((
        checks: workspace.checks,
        origin: ConfigOrigin.workspace,
        file: workspace.file.path,
      ));
      for (final s in scopesOf(workspace, path)) {
        levels.add((
          checks: s.checks,
          origin: ConfigOrigin.repository,
          file: workspace.file.path,
        ));
      }
    }
    final project = projectAt(path);
    final config = project == null ? null : projectConfig(project);
    if (config != null) {
      levels.add((
        checks: config.checks,
        origin: ConfigOrigin.project,
        file: config.file.path,
      ));
    }
    return RuleSettings.layer(
      rule,
      defaults: defaults,
      defaultSeverity: defaultSeverity,
      levels: levels,
    );
  }

  /// Every rule that runs a program of a project's `tools:` section
  /// (`checks: tools:`), with the scope it checks (as [scriptRules]) and
  /// the project declaring the program: in a `buildkit.yaml` the project
  /// itself, above it the one `project:` names (by id, or by path relative
  /// to the scope); null when it names none that exists.
  List<
    ({
      ToolRuleDeclaration declaration,
      String scopePath,
      ConfigOrigin level,
      String file,
      Project? project,
    })
  >
  get toolRules {
    String join(String folder, String rel) =>
        folder.isEmpty ? rel : '$folder/$rel';
    Project? named(String scope, String? name) {
      if (name == null) return null;
      return projectById(name) ??
          projects
              .where((x) => x.path == p.posix.normalize(join(scope, name)))
              .firstOrNull;
    }

    final out =
        <
          ({
            ToolRuleDeclaration declaration,
            String scopePath,
            ConfigOrigin level,
            String file,
            Project? project,
          })
        >[];
    for (final c in workspaceConfigs) {
      final folder = _folderOf(c.file.path);
      for (final d in c.checks.tools.values) {
        out.add((
          declaration: d,
          scopePath: folder,
          level: ConfigOrigin.workspace,
          file: c.file.path,
          project: named(folder, d.project),
        ));
      }
      for (final s in c.scopes) {
        final scope = join(folder, s.scope);
        for (final d in s.checks.tools.values) {
          out.add((
            declaration: d,
            scopePath: scope,
            level: ConfigOrigin.repository,
            file: c.file.path,
            project: named(scope, d.project),
          ));
        }
      }
    }
    for (final project in projects) {
      final config = projectConfig(project);
      if (config == null) continue;
      for (final d in config.checks.tools.values) {
        out.add((
          declaration: d,
          scopePath: project.path,
          level: ConfigOrigin.project,
          file: config.file.path,
          project: project,
        ));
      }
    }
    return out;
  }

  /// Every rule declared as a D4rt script (`checks: scripts:`), with the
  /// scope it checks: a `buildkit.yaml`'s its project, a repository scope's
  /// its repository, the top of a `buildkit_master.yaml` the workspace
  /// folder; [scriptPath] is the script relative to the Tom root.
  List<
    ({
      ScriptRuleDeclaration declaration,
      String scopePath,
      String scriptPath,
      ConfigOrigin level,
      String file,
      Project? project,
    })
  >
  get scriptRules {
    String join(String folder, String rel) =>
        folder.isEmpty ? rel : '$folder/$rel';
    final out =
        <
          ({
            ScriptRuleDeclaration declaration,
            String scopePath,
            String scriptPath,
            ConfigOrigin level,
            String file,
            Project? project,
          })
        >[];
    for (final c in workspaceConfigs) {
      final folder = _folderOf(c.file.path);
      for (final d in c.checks.scripts.values) {
        out.add((
          declaration: d,
          scopePath: folder,
          scriptPath: join(folder, d.script),
          level: ConfigOrigin.workspace,
          file: c.file.path,
          project: null,
        ));
      }
      for (final s in c.scopes) {
        final scope = join(folder, s.scope);
        for (final d in s.checks.scripts.values) {
          out.add((
            declaration: d,
            scopePath: scope,
            scriptPath: join(scope, d.script),
            level: ConfigOrigin.repository,
            file: c.file.path,
            project: null,
          ));
        }
      }
    }
    for (final project in projects) {
      final config = projectConfig(project);
      if (config == null) continue;
      for (final d in config.checks.scripts.values) {
        out.add((
          declaration: d,
          scopePath: project.path,
          scriptPath: join(project.path, d.script),
          level: ConfigOrigin.project,
          file: config.file.path,
          project: project,
        ));
      }
    }
    return out;
  }

  /// What reading the build files' typed sections found wrong (an off
  /// entry or exception without a reason, a scope naming no repository,
  /// ...); reads every `buildkit_master.yaml` and the projects'
  /// `buildkit.yaml`.
  List<ConfigProblem> get configProblems {
    final configs = workspaceConfigs;
    for (final project in projects) {
      projectConfig(project);
    }
    final scopeProblems = <ConfigProblem>[
      for (final c in configs)
        for (var i = 0; i < c.scopes.length; i++)
          if (_scopeRepository(c, c.scopes[i]) == null)
            ConfigProblem(
              c.file.path,
              'scopes[$i]',
              '`${c.scopes[i].scope}` names no repository of the tree',
            ),
    ];
    return [..._configProblems, ...scopeProblems];
  }

  Repository? _scopeRepository(WorkspaceConfig c, RepositoryScope s) {
    final folder = _folderOf(c.file.path);
    final rel = folder.isEmpty ? s.scope : '$folder/${s.scope}';
    for (final r in repositories) {
      if (paths.key(r.path) == paths.key(rel)) return r;
    }
    return null;
  }

  static String _folderOf(String rel) {
    final slash = rel.lastIndexOf('/');
    return slash < 0 ? '' : rel.substring(0, slash);
  }

  T? _deepest<T>(String path, T? Function(String rel) lookup) {
    final rel = paths.relative(path);
    if (rel == null) return null;
    var current = rel;
    while (true) {
      final hit = lookup(current);
      if (hit != null) return hit;
      if (current.isEmpty) return null;
      final slash = current.lastIndexOf('/');
      current = slash < 0 ? '' : current.substring(0, slash);
    }
  }

  String? _resolved(String path) {
    final abs = paths.absolute(path);
    try {
      final type = FileSystemEntity.typeSync(abs);
      if (type == FileSystemEntityType.notFound) return null;
      final real = type == FileSystemEntityType.directory
          ? Directory(abs).resolveSymbolicLinksSync()
          : File(abs).resolveSymbolicLinksSync();
      final rootReal = Directory(root.path).resolveSymbolicLinksSync();
      final rel = ModelPaths(
        rootReal,
        caseSensitive: paths.caseSensitive,
      ).relative(real);
      return rel == null ? null : paths.join(rel);
    } on FileSystemException {
      return null;
    }
  }

  void _setProjects(
    String scope,
    String scopeRoot,
    List<({ListedProject listing, CommandContext context})> listed,
  ) {
    _projectScope = scope;
    _projects = List.unmodifiable([
      for (final l in listed) _project(l, scopeRoot),
    ]);
    for (final project in _projects) {
      _projectByPath[paths.key(project.path)] = project;
      _projectById.putIfAbsent(paths.key(project.id), () => project);
    }
    _projectProblems = [
      for (final project in _projects)
        if (project.idFromBuildkit)
          if (projectIdError(project.id) case final reason?)
            DiscoveryProblem(
              DiscoveryProblemCode.invalidProjectId,
              project.path,
              '${project.id}: $reason',
            ),
    ];
  }

  Project _project(
    ({ListedProject listing, CommandContext context}) l,
    String scopeRoot,
  ) {
    final abs = l.listing.absolutePath;
    final rel = paths.relative(abs) ?? l.listing.path;
    final buildkit = l.context.tryGetNature<BuildkitFolder>();
    final configRel = rel.isEmpty
        ? kProjectConfigFile
        : '$rel/$kProjectConfigFile';
    return Project(
      listing: l.listing,
      path: rel,
      manifestFiles: projectFilesIn(abs),
      groups: projectGroupsOf(abs, scopeRoot),
      config: buildkit == null
          ? null
          : ConfigFile(
              kind: ConfigFileKind.project,
              path: configRel,
              absolutePath: p.join(abs, kProjectConfigFile),
              raw: Map<String, Object?>.of(buildkit.config),
            ),
      workspaceFolder: workspaceFolderOf(abs)?.path,
      repositoryOf: (path) => repositoryOf(path)?.path,
    );
  }

  static List<WorkspaceFolder> _workspaceFolders(
    ReposManifest? manifest,
    ModelRoot found,
    ModelPaths paths,
  ) {
    WorkspaceFolder folder(String rel, bool present, String? description) {
      final abs = paths.join(rel);
      final repos = p.join(abs, kReposManifestFile);
      final master = p.join(abs, kMasterConfigFile);
      return WorkspaceFolder(
        path: rel,
        absolutePath: abs,
        present: present,
        description: description,
        reposManifestPath: present && File(repos).existsSync() ? repos : null,
        master: present ? _masterFile(master, paths) : null,
      );
    }

    return [
      if (manifest != null && manifest.isWorkspaceFile)
        folder('', true, manifest.workspaceDescription),
      for (final e in manifest?.entries ?? const <RepoEntry>[])
        if (e.kind == RepoKind.workspace)
          folder(e.path, e.present, e.description),
    ];
  }

  static ConfigFile? _masterFile(String abs, ModelPaths paths) {
    final file = File(abs);
    if (!file.existsSync()) return null;
    Object? doc;
    try {
      doc = loadYaml(file.readAsStringSync());
    } on YamlException {
      doc = null;
    }
    return ConfigFile(
      kind: ConfigFileKind.master,
      path: paths.relative(abs)!,
      absolutePath: abs,
      raw: yamlMapOf(doc) ?? const {},
    );
  }
}
