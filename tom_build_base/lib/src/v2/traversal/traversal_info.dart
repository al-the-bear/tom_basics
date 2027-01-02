import 'package:path/path.dart' as p;

/// Git traversal order mode.
enum GitTraversalMode {
  /// Process inner git repos first (nested repositories before their parent).
  innerFirst,

  /// Process outer git repos first (a parent before its nested repositories).
  outerFirst,
}

/// Base class for traversal configuration.
///
/// Contains options common to both project and git traversal modes.
abstract class BaseTraversalInfo {
  /// Workspace root path (execution root).
  final String executionRoot;

  /// Path patterns to exclude (glob patterns).
  final List<String> excludePatterns;

  /// Include zom_* test projects in results.
  final bool includeTestProjects;

  /// ONLY process zom_* test projects.
  final bool testProjectsOnly;

  const BaseTraversalInfo({
    required this.executionRoot,
    this.excludePatterns = const [],
    this.includeTestProjects = false,
    this.testProjectsOnly = false,
  });

  /// Create a copy with modified fields.
  BaseTraversalInfo copyWith({
    String? executionRoot,
    List<String>? excludePatterns,
    bool? includeTestProjects,
    bool? testProjectsOnly,
  });
}

/// Configuration for project-based traversal.
///
/// Used when traversing by project markers (pubspec.yaml, buildkit.yaml, etc.).
class ProjectTraversalInfo extends BaseTraversalInfo {
  /// Starting path for scan (default: '.').
  final String scan;

  /// The roots [scan] names: several written comma-separated
  /// (`--scan tom_ai/basics,tom_ai/devops`), `.` when it names none. The
  /// traversal visits each root and a project once.
  List<String> get scanRoots {
    final roots = [
      for (final root in scan.split(','))
        if (root.trim().isNotEmpty) root.trim(),
    ];
    return roots.isEmpty ? const ['.'] : roots;
  }

  /// Whether to descend into **project** directories (those with a
  /// `pubspec.yaml`) to find projects nested inside them, e.g. a project's
  /// `test/` or `example/` fixtures. Folders without a `pubspec.yaml`
  /// (containers) are always scanned, so `false` still finds every project
  /// that is not inside another project. See [FolderScanner.scan].
  final bool recursive;

  /// Patterns to skip during recursive descent (e.g., 'node_modules').
  final List<String> recursionExclude;

  /// Project names/IDs to include (glob patterns, empty = all).
  final List<String> projectPatterns;

  /// Project names to exclude.
  final List<String> excludeProjects;

  /// Groups to select (`--group`, empty = all). A project is selected when it
  /// belongs to one of them; groups are derived from the directory walk
  /// (`projectGroupsOf`).
  final List<String> groups;

  /// Natures to select (`--nature`, empty = all). A project is selected when
  /// it has one of them, detected or custom (`natureNamesOf`).
  final List<String> natureSelectors;

  /// Sort by dependency order (based on pubspec.yaml dependencies).
  final bool buildOrder;

  /// Include `dev_dependencies` when computing dependency build order.
  ///
  /// Off by default: a dev dependency is not needed to build a package, and a
  /// cycle through one (allowed by pub) would otherwise break the order. Use
  /// `--include-dev` to opt in.
  final bool includeDevDependencies;

  /// Order by `dev_dependencies` too wherever they make no cycle (a
  /// dev-dependency edge inside a cycle gives way to the dependencies). Set
  /// by a command that asks for it ([CommandDefinition.devDependencyOrder]);
  /// `--include-dev` includes every dev dependency instead.
  final bool preferDevDependencies;

  /// When true, ignore workspace boundaries and *_skip.yaml markers.
  /// Activated by `--no-skip`.
  final bool ignoreSkipMarkers;

  const ProjectTraversalInfo({
    required super.executionRoot,
    super.excludePatterns,
    super.includeTestProjects,
    super.testProjectsOnly,
    this.scan = '.',
    this.recursive = false,
    this.recursionExclude = const [],
    this.projectPatterns = const [],
    this.excludeProjects = const [],
    this.groups = const [],
    this.natureSelectors = const [],
    this.buildOrder = true,
    this.includeDevDependencies = false,
    this.preferDevDependencies = false,
    this.ignoreSkipMarkers = false,
  });

  @override
  ProjectTraversalInfo copyWith({
    String? executionRoot,
    List<String>? excludePatterns,
    bool? includeTestProjects,
    bool? testProjectsOnly,
    String? scan,
    bool? recursive,
    List<String>? recursionExclude,
    List<String>? projectPatterns,
    List<String>? excludeProjects,
    List<String>? groups,
    List<String>? natureSelectors,
    bool? buildOrder,
    bool? includeDevDependencies,
    bool? preferDevDependencies,
    bool? ignoreSkipMarkers,
  }) {
    return ProjectTraversalInfo(
      executionRoot: executionRoot ?? this.executionRoot,
      excludePatterns: excludePatterns ?? this.excludePatterns,
      includeTestProjects: includeTestProjects ?? this.includeTestProjects,
      testProjectsOnly: testProjectsOnly ?? this.testProjectsOnly,
      scan: scan ?? this.scan,
      recursive: recursive ?? this.recursive,
      recursionExclude: recursionExclude ?? this.recursionExclude,
      projectPatterns: projectPatterns ?? this.projectPatterns,
      excludeProjects: excludeProjects ?? this.excludeProjects,
      groups: groups ?? this.groups,
      natureSelectors: natureSelectors ?? this.natureSelectors,
      buildOrder: buildOrder ?? this.buildOrder,
      includeDevDependencies:
          includeDevDependencies ?? this.includeDevDependencies,
      preferDevDependencies:
          preferDevDependencies ?? this.preferDevDependencies,
      ignoreSkipMarkers: ignoreSkipMarkers ?? this.ignoreSkipMarkers,
    );
  }

  /// [scan] resolved against [executionRoot], as an absolute normalized path.
  ///
  /// The directory the scan actually started from — what to name when telling
  /// the user where a project was looked for, since [scan] on its own is
  /// usually the bare default `.` and says nothing.
  String get absoluteScanRoot =>
      p.normalize(p.isAbsolute(scan) ? scan : p.join(executionRoot, scan));

  @override
  String toString() =>
      'ProjectTraversalInfo(scan: $scan, recursive: $recursive)';
}

/// Configuration for git repository traversal.
///
/// Used when traversing git repositories (finds all .git/ folders).
class GitTraversalInfo extends BaseTraversalInfo {
  /// Repositories to include, empty = all (`--modules`): a repository ID or
  /// a name or path compared with whole path segments.
  final List<String> modules;

  /// Repositories to exclude (`--skip-modules`), selected as [modules].
  final List<String> skipModules;

  /// Traversal order (innerFirst or outerFirst).
  final GitTraversalMode gitMode;

  /// When true, skip markers and nested workspaces do not stop the search
  /// for repositories. Activated by `--no-skip`.
  final bool ignoreSkipMarkers;

  /// The `repos.yaml` to build the repository set from (`--manifest`);
  /// null: the one at or above [executionRoot], if any.
  final String? manifestPath;

  const GitTraversalInfo({
    required super.executionRoot,
    super.excludePatterns,
    super.includeTestProjects,
    super.testProjectsOnly,
    this.modules = const [],
    this.skipModules = const [],
    required this.gitMode,
    this.ignoreSkipMarkers = false,
    this.manifestPath,
  });

  @override
  GitTraversalInfo copyWith({
    String? executionRoot,
    List<String>? excludePatterns,
    bool? includeTestProjects,
    bool? testProjectsOnly,
    List<String>? modules,
    List<String>? skipModules,
    GitTraversalMode? gitMode,
    bool? ignoreSkipMarkers,
    String? manifestPath,
  }) {
    return GitTraversalInfo(
      executionRoot: executionRoot ?? this.executionRoot,
      excludePatterns: excludePatterns ?? this.excludePatterns,
      includeTestProjects: includeTestProjects ?? this.includeTestProjects,
      testProjectsOnly: testProjectsOnly ?? this.testProjectsOnly,
      modules: modules ?? this.modules,
      skipModules: skipModules ?? this.skipModules,
      gitMode: gitMode ?? this.gitMode,
      ignoreSkipMarkers: ignoreSkipMarkers ?? this.ignoreSkipMarkers,
      manifestPath: manifestPath ?? this.manifestPath,
    );
  }

  @override
  String toString() => 'GitTraversalInfo(mode: $gitMode)';
}
