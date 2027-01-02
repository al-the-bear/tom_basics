import 'dart:io';

import 'package:path/path.dart' as p;

import '../folder/fs_folder.dart';
import '../folder/run_folder.dart';
import '../folder/natures/dart_project_folder.dart';
import '../folder/natures/git_folder.dart';
import '../folder/natures/language_folders.dart';
import 'build_order.dart';
import 'command_context.dart';
import 'filter_pipeline.dart';
import 'folder_scanner.dart';
import 'nature_detector.dart';
import '../repos/repo_set.dart';
import 'project_groups.dart';
import 'traversal_info.dart';
import 'project_listing.dart' show natureNamesOf;

/// Result of a traversal operation.
class ProcessingResult {
  final List<String> _successes = [];
  final List<String> _failures = [];
  final Map<String, Object> _errors = {};
  List<String> _unmatchedProjectPatterns = const [];

  /// `--project` selectors that matched none of the scanned projects.
  ///
  /// Non-empty means the caller asked for projects that are not there — a
  /// mistyped id, name, path, or glob. Unless the traversal was told to allow
  /// it, nothing was executed, so the result is empty *because of* these
  /// patterns rather than because there was no work to do. Callers that map a
  /// traversal onto an exit code should treat a non-empty list as a failure
  /// and name the patterns; see `ToolRunner`.
  List<String> get unmatchedProjectPatterns =>
      List.unmodifiable(_unmatchedProjectPatterns);

  List<String> _unmatchedGroups = const [];

  /// `--group` names no scanned project belongs to. Like an unmatched
  /// `--project` selector, nothing is executed while one is present.
  List<String> get unmatchedGroups => List.unmodifiable(_unmatchedGroups);

  List<String> _unmatchedNatures = const [];

  /// `--nature` names no scanned project has. Like an unmatched `--project`
  /// selector, nothing is executed while one is present.
  List<String> get unmatchedNatures => List.unmodifiable(_unmatchedNatures);

  /// Whether a `--project`, `--group` or `--nature` selector matched nothing.
  bool get hasUnmatchedSelectors =>
      _unmatchedProjectPatterns.isNotEmpty ||
      _unmatchedGroups.isNotEmpty ||
      _unmatchedNatures.isNotEmpty;

  /// Paths that were processed successfully.
  List<String> get successes => List.unmodifiable(_successes);

  /// Paths that failed processing (command returned false).
  List<String> get failures => List.unmodifiable(_failures);

  /// Paths that threw errors, with the error objects.
  Map<String, Object> get errors => Map.unmodifiable(_errors);

  /// Total number of folders processed.
  int get total => _successes.length + _failures.length + _errors.length;

  /// Number of successful operations.
  int get successCount => _successes.length;

  /// Number of failures (including errors).
  int get failureCount => _failures.length + _errors.length;

  /// Whether all operations succeeded.
  bool get allSucceeded => _failures.isEmpty && _errors.isEmpty;

  void recordSuccess(String path) => _successes.add(path);
  void recordFailure(String path) => _failures.add(path);
  void recordError(String path, Object error) => _errors[path] = error;
  void recordUnmatchedProjectPatterns(List<String> patterns) =>
      _unmatchedProjectPatterns = List<String>.of(patterns);

  /// The nested workspaces (folders with their own `buildkit_master.yaml`)
  /// the scan passed over, absolute, each once: a run with `-w` shells out
  /// to each of them.
  List<String> get skippedWorkspaces => List.unmodifiable(_skippedWorkspaces);
  final List<String> _skippedWorkspaces = [];

  void recordSkippedWorkspaces(Iterable<String> paths) {
    for (final path in paths) {
      final abs = p.normalize(p.absolute(path));
      if (!_skippedWorkspaces.contains(abs)) _skippedWorkspaces.add(abs);
    }
  }

  void recordUnmatchedGroups(List<String> groups) =>
      _unmatchedGroups = List<String>.of(groups);

  void recordUnmatchedNatures(List<String> natures) =>
      _unmatchedNatures = List<String>.of(natures);

  @override
  String toString() =>
      'ProcessingResult(success: $successCount, failed: $failureCount, total: $total)';
}

/// The error message for [ProcessingResult.unmatchedProjectPatterns].
///
/// Names both the patterns and [scanRoot], because the same selector is right
/// or wrong depending on where the tool was pointed — "no such project" is only
/// actionable together with "looked here". Shared so that every caller that
/// turns unmatched selectors into a failure words it identically.
String describeUnmatchedProjectPatterns(
  List<String> patterns, {
  required String scanRoot,
}) {
  final quoted = patterns.map((pattern) => "'$pattern'").join(', ');
  final label = patterns.length == 1 ? 'selector' : 'selectors';
  return '--project $label matched no project: $quoted (scanned $scanRoot)';
}

/// The error message for [ProcessingResult.unmatchedGroups], worded like
/// [describeUnmatchedProjectPatterns].
String describeUnmatchedGroups(
  List<String> groups, {
  required String scanRoot,
}) {
  final quoted = groups.map((group) => "'$group'").join(', ');
  final label = groups.length == 1 ? 'selector' : 'selectors';
  return '--group $label matched no project: $quoted (scanned $scanRoot; '
      'groups are git repositories and $kBuildkitGroupYaml directories)';
}

/// The error message for [ProcessingResult.unmatchedNatures], worded like
/// [describeUnmatchedProjectPatterns].
String describeUnmatchedNatures(
  List<String> natures, {
  required String scanRoot,
}) {
  final quoted = natures.map((nature) => "'$nature'").join(', ');
  final label = natures.length == 1 ? 'selector' : 'selectors';
  return '--nature $label matched no project: $quoted (scanned $scanRoot; '
      'natures are the detected ones and buildkit.yaml\'s natures:)';
}

/// Main entry point for workspace traversal.
///
/// Provides static methods for scanning, filtering, and executing
/// commands on folders across a workspace.
abstract class BuildBase {
  /// Traverse folders and execute callback on each.
  ///
  /// [info] - ProjectTraversalInfo or GitTraversalInfo configuration.
  /// [run] - Callback for each matching folder.
  /// [requiredNatures] - Nature filter (see below).
  /// [worksWithNatures] - Supported natures (see below).
  ///
  /// ## Nature Filtering Logic
  ///
  /// At least one of the two nature parameters must be configured. If neither
  /// is set, an [ArgumentError] is thrown. To traverse all folders, set
  /// `requiredNatures: {FsFolder}` or `worksWithNatures: {FsFolder}`.
  ///
  /// 1. **requiredNatures is non-empty** → Folder MUST have ALL required
  ///    natures. `worksWithNatures` is ignored.
  /// 2. **worksWithNatures is non-empty** → Folder must have at least ONE
  ///    of the supported natures.
  /// 3. **Both unset/empty** → [ArgumentError] is thrown.
  ///
  /// **Special types:**
  /// - [FsFolder] in either set always matches (every folder is an FsFolder).
  /// - [DartProjectFolder] matches any Dart project subtype (hierarchy check).
  ///
  /// ## Unmatched project selectors
  ///
  /// A `--project` pattern that matches none of the scanned projects is a
  /// mistake, not an empty request: the run would otherwise do nothing and
  /// report success, which is indistinguishable from a run that worked. Such
  /// patterns are collected into [ProcessingResult.unmatchedProjectPatterns]
  /// and, unless [allowUnmatchedProjectPatterns] is set, nothing is executed.
  ///
  /// [additionalProjectPatterns] lets a caller that applies further `--project`
  /// selectors of its own (per-command patterns in `ToolRunner`, which are
  /// filtered inside [run] rather than by the pipeline) have them audited by
  /// the same rule.
  static Future<ProcessingResult> traverse({
    required BaseTraversalInfo info,
    required Future<bool> Function(CommandContext) run,
    Set<Type>? requiredNatures,
    Set<Type> worksWithNatures = const {},
    bool verbose = false,
    List<String> additionalProjectPatterns = const [],
    bool allowUnmatchedProjectPatterns = false,
  }) async {
    final detector = NatureDetector();
    final filter = FilterPipeline();
    final sorter = FolderSorter();
    final result = ProcessingResult();

    // Get folders based on traversal type
    List<FsFolder> folders;
    switch (info) {
      case ProjectTraversalInfo pi:
        final scanner = FolderScanner(
          verbose: verbose,
          ignoreSkipMarkers: pi.ignoreSkipMarkers,
          skipPaths: upstreamPaths(pi.executionRoot),
        );
        folders = await scanRoots(scanner, pi);
        result.recordSkippedWorkspaces(scanner.skippedWorkspaces);
      case GitTraversalInfo gi:
        final set = RepoSet.discover(
          gi.executionRoot,
          manifestPath: gi.manifestPath,
        );
        if (set == null) {
          final finder = GitRepoFinder(ignoreSkipMarkers: gi.ignoreSkipMarkers);
          folders = await finder.findAll(gi.executionRoot);
          result.recordSkippedWorkspaces(finder.skippedWorkspaces);
        } else {
          final scope = set.scope(
            gi.executionRoot,
            stopAtWorkspaces: !gi.ignoreSkipMarkers,
          );
          folders = [
            for (final m in scope.members) FsFolder(path: m.path)..repo = m,
          ];
          for (final w in scope.nestedWorkspaces) {
            stderr.writeln('Skipping subworkspace: ${p.basename(w)}');
          }
          result.recordSkippedWorkspaces(scope.nestedWorkspaces);
        }
      default:
        folders = [];
    }

    // Detect natures FIRST (needed for project ID/name filtering)
    for (final folder in folders) {
      final natures = detector.detectNatures(folder);
      // Store natures in folder for filter pipeline access
      folder.natures.addAll(natures);
    }

    // Preserve unfiltered list for build order computation.
    // Build order must be computed from ALL scanned folders so that
    // dependency ordering is correct even when filters are applied.
    final allScannedFolders = List<FsFolder>.of(folders);

    // Audit the project selectors against what was actually scanned, before
    // the exclude filters run: "select A, exclude A" names A correctly and is
    // a coherent (if empty) request, whereas a selector matching nothing at
    // all is a typo the caller needs to hear about.
    if (info case ProjectTraversalInfo pi) {
      result.recordUnmatchedProjectPatterns(
        filter.unmatchedProjectPatterns(allScannedFolders, [
          ...pi.projectPatterns,
          ...additionalProjectPatterns,
        ], executionRoot: pi.executionRoot),
      );
      result.recordUnmatchedGroups(
        unmatchedGroups(
          allScannedFolders.map((f) => f.path),
          pi.groups,
          pi.executionRoot,
        ),
      );
      if (pi.natureSelectors.isNotEmpty) {
        final present = <String>{
          for (final f in allScannedFolders)
            ...natureNamesOf(f.natures.whereType<RunFolder>().toList()),
        };
        result.recordUnmatchedNatures([
          for (final n in pi.natureSelectors)
            if (!present.contains(n)) n,
        ]);
      }
    }

    // Apply filters AFTER nature detection (so ID/name matching works)
    switch (info) {
      case ProjectTraversalInfo pi:
        folders = filter.applyProjectFilters(folders, pi);
      case GitTraversalInfo gi:
        folders = filter.applyGitFilters(folders, gi);
      default:
        break;
    }

    // Create contexts from filtered folders
    final contexts = <CommandContext>[];
    for (final folder in folders) {
      contexts.add(
        CommandContext(
          fsFolder: folder,
          natures: folder.natures.whereType<RunFolder>().toList(),
          executionRoot: info.executionRoot,
          traversal: info,
        ),
      );
    }

    // Apply ordering based on traversal type
    List<CommandContext> ordered;
    switch (info) {
      case GitTraversalInfo gi:
        ordered = gi.gitMode == GitTraversalMode.innerFirst
            ? sorter.sortByInnerFirst(contexts, (c) => c.path)
            : sorter.sortByOuterFirst(contexts, (c) => c.path);
      case ProjectTraversalInfo pi when pi.buildOrder:
        // Build order: compute order from ALL scanned folders (pre-filter),
        // then sort the filtered contexts by that global order.
        final allDartPaths = allScannedFolders
            .where((f) => File('${f.path}/pubspec.yaml').existsSync())
            .map((f) => f.path)
            .toList();
        final orderResult = BuildOrderComputer.computeBuildOrderResult(
          allDartPaths,
          includeDev: pi.includeDevDependencies,
          preferDev: pi.preferDevDependencies,
        );
        if (orderResult.hasCycle) {
          // A dependency cycle means no valid build order exists. Rather than
          // silently proceeding in scan order, warn clearly and name each
          // cycle with its edges, so the reader sees where to cut it.
          final buffer = StringBuffer(
            'Warning: circular dependency detected; a valid build order could '
            'not be computed. Falling back to scan order for build-order '
            'traversal.',
          );
          for (final cycle in orderResult.cycles) {
            buffer.write(
              '\n  cycle: ${cycle.members.join(', ')}'
              '\n    edges: ${cycle.edges.join(', ')}',
            );
          }
          stderr.writeln(buffer);
        }
        final globalOrder = orderResult.order ?? [];
        ordered = sorter.sortByBuildOrder(contexts, (c) => c.path, globalOrder);
      default:
        ordered = contexts;
    }

    // Validate nature configuration — at least one must be set.
    // Tools that want all folders must explicitly use FsFolder.
    final hasRequired = requiredNatures != null && requiredNatures.isNotEmpty;
    final hasWorksWith = worksWithNatures.isNotEmpty;
    if (!hasRequired && !hasWorksWith) {
      throw ArgumentError(
        'Neither requiredNatures nor worksWithNatures is configured. '
        'Set requiredNatures or worksWithNatures (use FsFolder for all folders).',
      );
    }

    // A selection built on a selector that matched nothing is not the
    // selection the caller asked for. Execute none of it, so the caller sees a
    // reported mistake instead of a partial run.
    if (result.hasUnmatchedSelectors && !allowUnmatchedProjectPatterns) {
      return result;
    }

    // Execute on each context
    for (final ctx in ordered) {
      // Nature filtering:
      // 1. non-empty requiredNatures → must have ALL required
      // 2. non-empty worksWithNatures → must have at least ONE
      if (!_shouldInvokeForNatures(
        ctx.natures,
        requiredNatures,
        worksWithNatures,
      )) {
        continue;
      }

      try {
        final success = await run(ctx);
        success
            ? result.recordSuccess(ctx.path)
            : result.recordFailure(ctx.path);
      } catch (e) {
        result.recordError(ctx.path, e);
      }
    }

    return result;
  }

  /// Determine whether a folder should be invoked based on nature filtering.
  ///
  /// Caller must ensure at least one nature set is configured (validated
  /// at the start of [traverse]).
  ///
  /// 1. `requiredNatures` non-empty → true only if folder has ALL required
  /// 2. `worksWithNatures` non-empty → true if folder has at least ONE
  static bool _shouldInvokeForNatures(
    List<RunFolder> natures,
    Set<Type>? requiredNatures,
    Set<Type> worksWithNatures,
  ) {
    if (requiredNatures != null && requiredNatures.isNotEmpty) {
      // Must have ALL required natures
      return requiredNatures.every((type) => matchesNature(natures, type));
    }

    if (worksWithNatures.isNotEmpty) {
      // Must have at least ONE supported nature
      return worksWithNatures.any((type) => matchesNature(natures, type));
    }

    // Should not reach here — validated at traverse() entry
    throw StateError(
      'Neither requiredNatures nor worksWithNatures is configured.',
    );
  }

  /// Check whether a list of natures satisfies a single type requirement.
  ///
  /// Special cases:
  /// - [FsFolder] always matches (every folder is an FsFolder by definition)
  /// - [DartProjectFolder], [LanguageProjectFolder] and
  ///   [NativeProjectFolder] match any of their subtypes
  ///
  /// The one rule for every caller (traversal and `ToolRunner`), so a
  /// command's natures select the same folders however it is run.
  static bool matchesNature(List<RunFolder> natures, Type type) {
    // FsFolder always matches — every traversed folder is an FsFolder
    if (type == FsFolder) return true;

    // Check actual natures using type hierarchy
    return natures.any((nature) {
      // Exact runtime type match
      if (nature.runtimeType == type) return true;
      // Abstract natures: any subtype satisfies.
      if (type == DartProjectFolder) return nature is DartProjectFolder;
      if (type == LanguageProjectFolder) return nature is LanguageProjectFolder;
      if (type == NativeProjectFolder) return nature is NativeProjectFolder;
      return false;
    });
  }

  /// The folders under every root of [info] (`--scan a,b`), each once, in
  /// the order of the roots.
  static Future<List<FsFolder>> scanRoots(
    FolderScanner scanner,
    ProjectTraversalInfo info,
  ) async {
    final seen = <String>{};
    final folders = <FsFolder>[];
    for (final root in info.scanRoots) {
      for (final folder in await scanner.scan(
        root,
        recursive: info.recursive,
        recursionExclude: info.recursionExclude,
      )) {
        if (seen.add(p.normalize(p.absolute(folder.path)))) {
          folders.add(folder);
        }
      }
    }
    return folders;
  }

  /// Get list of projects without executing anything.
  ///
  /// Useful for scripts that need to iterate manually or preview results.
  static Future<List<CommandContext>> findProjects({
    String scan = '.',
    bool recursive = true,
    List<String>? include,
    List<String>? exclude,
    Set<Type>? requiredNatures,
  }) async {
    final info = ProjectTraversalInfo(
      scan: scan,
      recursive: recursive,
      executionRoot: Directory.current.path,
      projectPatterns: include ?? [],
      excludeProjects: exclude ?? [],
    );

    final scanner = FolderScanner();
    final filter = FilterPipeline();
    final detector = NatureDetector();

    final folders = await scanRoots(scanner, info);

    final filtered = filter.applyProjectFilters(folders, info);

    return filtered
        .map((folder) {
          final natures = detector.detectNatures(folder);
          folder.natures.addAll(natures);
          return CommandContext(
            fsFolder: folder,
            natures: natures,
            executionRoot: info.executionRoot,
          );
        })
        .where(
          (ctx) =>
              requiredNatures == null ||
              requiredNatures.every(
                (t) => ctx.natures.any((n) => n.runtimeType == t),
              ),
        )
        .toList();
  }

  /// Convenience method to iterate over all Dart projects.
  static Future<ProcessingResult> forEachDartProject(
    Future<bool> Function(CommandContext ctx) run, {
    String scan = '.',
    bool recursive = true,
    List<String>? include,
    List<String>? exclude,
  }) async {
    final info = ProjectTraversalInfo(
      scan: scan,
      recursive: recursive,
      executionRoot: Directory.current.path,
      projectPatterns: include ?? [],
      excludeProjects: exclude ?? [],
    );

    return traverse(
      info: info,
      worksWithNatures: {DartProjectFolder},
      run: run,
    );
  }

  /// Convenience method to iterate over all git repositories.
  static Future<ProcessingResult> forEachGitRepo(
    Future<bool> Function(CommandContext ctx) run, {
    GitTraversalMode mode = GitTraversalMode.innerFirst,
    List<String>? modules,
    List<String>? skipModules,
  }) async {
    final info = GitTraversalInfo(
      executionRoot: Directory.current.path,
      gitMode: mode,
      modules: modules ?? [],
      skipModules: skipModules ?? [],
    );

    return traverse(info: info, worksWithNatures: {GitFolder}, run: run);
  }
}
