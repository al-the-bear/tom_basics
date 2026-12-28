import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:yaml/yaml.dart';

import 'binary_helpers.dart' show nestedHostDirVariable;
import 'command_definition.dart';
import 'option_definition.dart';
import 'option_support.dart';
import 'tool_definition.dart';
import '../traversal/traversal_info.dart';
import '../workspace_utils.dart';

/// Traversal defaults loaded from buildkit_master.yaml navigation section.
///
/// Used as fallback when CLI options are not explicitly provided.
/// Priority cascade: CLI > config defaults > hardcoded defaults.
class TraversalDefaults {
  /// Starting scan path (default: '.').
  final String? scan;

  /// Whether to descend into **project** directories to find nested projects.
  ///
  /// Null means "unset" (fall back to the effective default, which is `false` /
  /// `--not-recursive`). Recursing into a project — e.g. to reach its `test/`
  /// or `example/` fixture projects — requires `-r`/`--recursive`.
  final bool? recursive;

  /// Exclude patterns for paths.
  final List<String>? exclude;

  /// Exclude patterns for project names.
  final List<String>? excludeProjects;

  /// Patterns to skip during recursive descent.
  final List<String>? recursionExclude;

  const TraversalDefaults({
    this.scan,
    this.recursive,
    this.exclude,
    this.excludeProjects,
    this.recursionExclude,
  });

  /// Create from a navigation defaults map (from buildkit_master.yaml).
  factory TraversalDefaults.fromMap(Map<String, dynamic>? navMap) {
    if (navMap == null) return const TraversalDefaults();
    return TraversalDefaults(
      scan: navMap['scan'] as String?,
      recursive: navMap['recursive'] as bool?,
      exclude: _toStringList(navMap['exclude']),
      excludeProjects: _toStringList(
        navMap['exclude-projects'] ?? navMap['excludeProjects'],
      ),
      recursionExclude: _toStringList(
        navMap['recursion-exclude'] ?? navMap['recursionExclude'],
      ),
    );
  }

  /// The `navigation:` section of the `buildkit_master.yaml` of the
  /// workspace [basePath] lies in, or null when there is none (no workspace,
  /// no section, or a file that does not parse).
  static TraversalDefaults? load(String basePath) {
    final wsRoot = findWorkspaceRootOrNull(basePath);
    if (wsRoot == null) return null;
    final masterFile = File('$wsRoot/$kBuildkitMasterYaml');
    if (!masterFile.existsSync()) return null;
    try {
      final yaml = loadYaml(masterFile.readAsStringSync());
      if (yaml is! YamlMap) return null;
      final nav = yaml['navigation'];
      if (nav is! YamlMap) return null;
      return TraversalDefaults.fromMap(Map<String, dynamic>.from(nav));
    } catch (_) {
      return null;
    }
  }

  static List<String>? _toStringList(dynamic value) {
    if (value == null) return null;
    if (value is List) return value.map((e) => e.toString()).toList();
    return null;
  }
}

/// Parsed command-line arguments.
///
/// Provides the raw parsed values from command-line arguments before
/// conversion to TraversalInfo objects.
class CliArgs {
  // Scan/traversal options
  final String? scan;
  final bool recursive;
  final bool notRecursive;
  final String? root;
  final bool bareRoot;

  // Track whether options were explicitly set via CLI
  // (used for defaults cascade: CLI > config > hardcoded)
  final bool scanExplicitlySet;
  final bool recursiveExplicitlySet;

  // Exclude/include patterns
  final List<String> excludePatterns;
  final List<String> excludeProjects;
  final List<String> recursionExclude;
  final List<String> projectPatterns;

  /// `--group` names: select the projects of these groups (derived from the
  /// directory walk: git repositories and `buildkit_group.yaml` directories).
  final List<String> groups;

  /// `--nature` names: select the projects with one of these natures, the
  /// detected ones by their listing names (`dart_package`, `python`, ...) and
  /// the custom ones of `buildkit.yaml`'s `natures:`.
  final List<String> natureSelectors;

  /// Accept `--project` selectors that match no project (`--allow-empty`).
  ///
  /// Off by default: an unmatched selector is normally a typo and fails the
  /// run. Scripts that share one invocation across differing workspaces and
  /// use a selector as an "if present" filter set this to opt out.
  final bool allowEmpty;

  // Mode options
  final List<String> modes;

  // Git options
  final List<String> modules;
  final List<String> skipModules;
  final bool innerFirstGit;
  final bool outerFirstGit;
  final bool topRepo;

  // Build options
  final bool buildOrder;
  final bool excludeDev;
  final bool includeDev;
  final bool workspaceRecursion;

  // Common options
  final bool verbose;
  final bool dryRun;
  final bool listOnly;
  final bool force;
  final bool guide;
  final bool dumpConfig;
  final String? configPath;
  final bool help;
  final bool version;
  final bool noSkip;

  /// `--manifest <file>`: the `repos.yaml` git mode builds its repository set
  /// from, when none is at or above the start folder (or another one).
  final String? manifest;

  // Nested tool options
  final bool nested;
  final bool dumpDefinitions;

  /// Requested shell for `--completion <shell>` (bash|zsh|fish), or null.
  ///
  /// When set, the tool prints a shell completion script and exits without
  /// traversing or running any command.
  final String? completion;

  // Test project options
  final bool includeTestProjects;
  final bool testProjectsOnly;

  // Positional args and commands
  final List<String> positionalArgs;

  /// Every argument after a bare `--`, as given: never read as an option or
  /// a command (a command line a tool passes on, `tsm run -- cmd -v`).
  final List<String> passthroughArgs;
  final List<String> commands;
  final Map<String, PerCommandArgs> commandArgs;

  /// The arguments of each occurrence of a command, in the order of
  /// [commands] (index `i` belongs to `commands[i]`). [commandArgs] holds one
  /// entry per command name; for a command given more than once
  /// (`tool :a x :a y`) that entry is its last occurrence's, and
  /// [forOccurrence] gives the view in which an earlier occurrence's own
  /// options and positionals are the command's.
  final List<PerCommandArgs> commandOccurrences;

  // Extra options captured as key-value pairs
  final Map<String, dynamic> extraOptions;

  /// Arguments the parser refused, one message each (e.g. `-s-`: per-command
  /// option suppression is not supported). [ToolRunner] reports them and
  /// stops before anything runs; a caller parsing by hand checks it itself.
  final List<String> argumentErrors;

  const CliArgs({
    this.scan,
    this.recursive = false,
    this.notRecursive = false,
    this.root,
    this.bareRoot = false,
    this.scanExplicitlySet = false,
    this.recursiveExplicitlySet = false,
    this.excludePatterns = const [],
    this.excludeProjects = const [],
    this.recursionExclude = const [],
    this.projectPatterns = const [],
    this.groups = const [],
    this.natureSelectors = const [],
    this.allowEmpty = false,
    this.modes = const [],
    this.modules = const [],
    this.skipModules = const [],
    this.innerFirstGit = false,
    this.outerFirstGit = false,
    this.topRepo = false,
    this.buildOrder = true,
    this.excludeDev = false,
    this.includeDev = false,
    this.workspaceRecursion = false,
    this.verbose = false,
    this.dryRun = false,
    this.listOnly = false,
    this.force = false,
    this.guide = false,
    this.dumpConfig = false,
    this.configPath,
    this.help = false,
    this.version = false,
    this.noSkip = false,
    this.manifest,
    this.nested = false,
    this.dumpDefinitions = false,
    this.completion,
    this.includeTestProjects = false,
    this.testProjectsOnly = false,
    this.positionalArgs = const [],
    this.passthroughArgs = const [],
    this.commands = const [],
    this.commandArgs = const {},
    this.commandOccurrences = const [],
    this.extraOptions = const {},
    this.argumentErrors = const [],
  });

  /// Convert to ProjectTraversalInfo.
  ///
  /// Applies defaults cascade: CLI > [configDefaults] > hardcoded defaults.
  /// Hardcoded defaults are `scan: '.'`, `recursive: false`.
  ///
  /// **Note:** `recursive` controls whether to descend into **project**
  /// directories (those containing `pubspec.yaml`) to find nested projects.
  /// Non-project (container) directories are always traversed regardless.
  ///
  /// Requires [executionRoot] to be provided if not set in args.
  /// [configDefaults] is optional config from buildkit_master.yaml navigation section.
  ProjectTraversalInfo toProjectTraversalInfo({
    String? executionRoot,
    TraversalDefaults? configDefaults,
  }) {
    final effectiveRoot = root ?? executionRoot ?? '.';

    // Resolve scan: CLI > config > default '.'
    final effectiveScan = scanExplicitlySet
        ? (scan ?? '.')
        : (configDefaults?.scan ?? scan ?? '.');

    // Resolve recursive: CLI > config > default false
    // Default is --not-recursive (don't recurse into project folders)
    // -r explicitly enables recursion into project folders
    final bool effectiveRecursive;
    if (notRecursive) {
      effectiveRecursive = false;
    } else if (recursiveExplicitlySet) {
      effectiveRecursive = recursive;
    } else {
      effectiveRecursive =
          configDefaults?.recursive ?? false; // Default: not recursive
    }

    // Merge exclude patterns: CLI + config
    final mergedExclude = <String>[
      ...excludePatterns,
      ...?configDefaults?.exclude,
    ];
    final mergedExcludeProjects = <String>[
      ...excludeProjects,
      ...?configDefaults?.excludeProjects,
    ];
    final mergedRecursionExclude = <String>[
      ...recursionExclude,
      ...?configDefaults?.recursionExclude,
    ];

    return ProjectTraversalInfo(
      scan: effectiveScan,
      recursive: effectiveRecursive,
      executionRoot: effectiveRoot,
      excludePatterns: mergedExclude,
      excludeProjects: mergedExcludeProjects,
      recursionExclude: mergedRecursionExclude,
      projectPatterns: projectPatterns,
      groups: groups,
      natureSelectors: natureSelectors,
      buildOrder: buildOrder,
      // Dev dependencies stay out of the build order unless --include-dev;
      // --exclude-dev (the default) wins when both are given.
      includeDevDependencies: includeDev && !excludeDev,
      includeTestProjects: includeTestProjects,
      testProjectsOnly: testProjectsOnly,
      ignoreSkipMarkers: noSkip,
    );
  }

  /// Convert to GitTraversalInfo.
  ///
  /// Requires [executionRoot] to be provided if not set in args.
  /// [commandDefaultGitOrder] is the command's default git order if specified.
  ///
  /// Git traversal mode must be determined from one of:
  /// 1. CLI flags (--inner-first-git or --outer-first-git)
  /// 2. Command's default git order
  ///
  /// Returns null if git mode cannot be determined (caller should emit error).
  GitTraversalInfo? toGitTraversalInfo({
    String? executionRoot,
    GitTraversalOrder? commandDefaultGitOrder,
  }) {
    final effectiveRoot = root ?? executionRoot ?? '.';

    // Determine git mode: CLI > command default
    final GitTraversalMode? mode;
    if (innerFirstGit) {
      mode = GitTraversalMode.innerFirst;
    } else if (outerFirstGit) {
      mode = GitTraversalMode.outerFirst;
    } else if (commandDefaultGitOrder != null) {
      mode = commandDefaultGitOrder == GitTraversalOrder.innerFirst
          ? GitTraversalMode.innerFirst
          : GitTraversalMode.outerFirst;
    } else {
      // No git mode specified and no command default - caller must handle error
      return null;
    }

    return GitTraversalInfo(
      executionRoot: effectiveRoot,
      excludePatterns: excludePatterns,
      modules: modules,
      skipModules: skipModules,
      gitMode: mode,
      includeTestProjects: includeTestProjects,
      testProjectsOnly: testProjectsOnly,
      ignoreSkipMarkers: noSkip,
      manifestPath: manifest,
    );
  }

  /// Whether git traversal mode is explicitly specified via CLI.
  bool get gitModeExplicitlySet => innerFirstGit || outerFirstGit;

  /// Whether effective recursive mode is on.
  bool get effectiveRecursive => recursive && !notRecursive;

  /// Whether help or version was requested.
  bool get isHelpOrVersion => help || version;

  /// The folder the user started the tool in: for a nested run the host's
  /// start folder ([nestedHostDirVariable] in [environment], default the
  /// process's), else the current folder. A nested tool runs in the
  /// project's folder, so the current folder is not where the user typed.
  String invocationDirectory([Map<String, String>? environment]) {
    if (nested) {
      final host = (environment ?? Platform.environment)[nestedHostDirVariable];
      if (host != null && host.isNotEmpty) return host;
    }
    return Directory.current.path;
  }

  /// [path], as the user typed it, made absolute against
  /// [invocationDirectory] and normalized; an absolute path is only
  /// normalized.
  String resolveInvocationPath(
    String path, [
    Map<String, String>? environment,
  ]) => p.normalize(
    p.isAbsolute(path) ? path : p.join(invocationDirectory(environment), path),
  );

  /// Whether this is a help-related mode (help, version, list, guide, or the
  /// bare `help` word: `tool help <command>`).
  bool get isHelpMode =>
      help ||
      version ||
      listOnly ||
      guide ||
      positionalArgs.firstOrNull == 'help';

  /// The options that apply to [commandName], written in EITHER position.
  ///
  /// The parser routes an option by where it appears: one written before the
  /// command name lands in [extraOptions], one written after it in
  /// `commandArgs[<command>].options`. An executor that reads only one of
  /// those silently ignores the other position — and the documented form is
  /// the trailing one (`testkit :baseline --test-args="..."`), so the option
  /// everyone is told to pass was the one being dropped.
  ///
  /// Both are merged here, with the per-command value winning, so an executor
  /// asks what its options ARE rather than where they were typed.
  ///
  /// [aliases] matters because the parser keys per-command options by the name
  /// the CALLER typed: `testkit :b --test-args=X` keys them under `b`, not
  /// `baseline`. A command with short forms must name them, exactly as its
  /// [CommandDefinition] declares them.
  Map<String, dynamic> optionsFor(
    String commandName, {
    List<String> aliases = const [],
  }) {
    final merged = <String, dynamic>{...extraOptions};
    for (final key in [commandName, ...aliases]) {
      final perCommand = commandArgs[key];
      if (perCommand != null) merged.addAll(perCommand.options);
    }
    return merged;
  }

  /// Whether the flag [name] is on for [commandName], written in EITHER
  /// position.
  ///
  /// A command that declares a flag the framework also handles (`--force`,
  /// `--dry-run`, `--list`, `--dump-config`, `--verbose`) gets it when it is
  /// written after the command, in its own options; written before the
  /// commands it is the framework's field ([force], [dryRun], [listOnly],
  /// [dumpConfig], [verbose]). Any other flag is read from [optionsFor].
  /// [aliases] as for [optionsFor].
  bool flagFor(
    String commandName,
    String name, {
    List<String> aliases = const [],
  }) {
    if (optionsFor(commandName, aliases: aliases)[name] == true) return true;
    return switch (name) {
      'force' => force,
      'dry-run' => dryRun,
      'list' => listOnly,
      'dump-config' => dumpConfig,
      'verbose' => verbose,
      _ => false,
    };
  }

  /// Create a copy of this instance with the given fields replaced.
  ///
  /// Every field defaults to the current value, so a caller only names what it
  /// changes. Passing `null` means "leave unchanged" — a nullable field such as
  /// [scan] or [configPath] cannot be cleared through here; construct a new
  /// [CliArgs] for that.
  ///
  /// **When adding a field to [CliArgs], add it here too.** Every copy in the
  /// codebase goes through this method, so a field missing from it is silently
  /// reset to its default on every copy. `BLDBAS-CLI-96` in
  /// `test/v2/core/cli_arg_parser_test.dart` fails if that happens.
  CliArgs copyWith({
    String? scan,
    bool? recursive,
    bool? notRecursive,
    String? root,
    bool? bareRoot,
    bool? scanExplicitlySet,
    bool? recursiveExplicitlySet,
    List<String>? excludePatterns,
    List<String>? excludeProjects,
    List<String>? recursionExclude,
    List<String>? projectPatterns,
    List<String>? groups,
    List<String>? natureSelectors,
    bool? allowEmpty,
    List<String>? modes,
    List<String>? modules,
    List<String>? skipModules,
    bool? innerFirstGit,
    bool? outerFirstGit,
    bool? topRepo,
    bool? buildOrder,
    bool? excludeDev,
    bool? includeDev,
    bool? workspaceRecursion,
    bool? verbose,
    bool? dryRun,
    bool? listOnly,
    bool? force,
    bool? guide,
    bool? dumpConfig,
    String? configPath,
    bool? help,
    bool? version,
    bool? noSkip,
    String? manifest,
    bool? nested,
    bool? dumpDefinitions,
    String? completion,
    bool? includeTestProjects,
    bool? testProjectsOnly,
    List<String>? positionalArgs,
    List<String>? passthroughArgs,
    List<String>? commands,
    Map<String, PerCommandArgs>? commandArgs,
    List<PerCommandArgs>? commandOccurrences,
    Map<String, dynamic>? extraOptions,
    List<String>? argumentErrors,
  }) {
    return CliArgs(
      scan: scan ?? this.scan,
      recursive: recursive ?? this.recursive,
      notRecursive: notRecursive ?? this.notRecursive,
      root: root ?? this.root,
      bareRoot: bareRoot ?? this.bareRoot,
      scanExplicitlySet: scanExplicitlySet ?? this.scanExplicitlySet,
      recursiveExplicitlySet:
          recursiveExplicitlySet ?? this.recursiveExplicitlySet,
      excludePatterns: excludePatterns ?? this.excludePatterns,
      excludeProjects: excludeProjects ?? this.excludeProjects,
      recursionExclude: recursionExclude ?? this.recursionExclude,
      projectPatterns: projectPatterns ?? this.projectPatterns,
      groups: groups ?? this.groups,
      natureSelectors: natureSelectors ?? this.natureSelectors,
      allowEmpty: allowEmpty ?? this.allowEmpty,
      modes: modes ?? this.modes,
      modules: modules ?? this.modules,
      skipModules: skipModules ?? this.skipModules,
      innerFirstGit: innerFirstGit ?? this.innerFirstGit,
      outerFirstGit: outerFirstGit ?? this.outerFirstGit,
      topRepo: topRepo ?? this.topRepo,
      buildOrder: buildOrder ?? this.buildOrder,
      excludeDev: excludeDev ?? this.excludeDev,
      includeDev: includeDev ?? this.includeDev,
      workspaceRecursion: workspaceRecursion ?? this.workspaceRecursion,
      verbose: verbose ?? this.verbose,
      dryRun: dryRun ?? this.dryRun,
      listOnly: listOnly ?? this.listOnly,
      force: force ?? this.force,
      guide: guide ?? this.guide,
      dumpConfig: dumpConfig ?? this.dumpConfig,
      configPath: configPath ?? this.configPath,
      help: help ?? this.help,
      version: version ?? this.version,
      noSkip: noSkip ?? this.noSkip,
      manifest: manifest ?? this.manifest,
      nested: nested ?? this.nested,
      dumpDefinitions: dumpDefinitions ?? this.dumpDefinitions,
      completion: completion ?? this.completion,
      includeTestProjects: includeTestProjects ?? this.includeTestProjects,
      testProjectsOnly: testProjectsOnly ?? this.testProjectsOnly,
      positionalArgs: positionalArgs ?? this.positionalArgs,
      passthroughArgs: passthroughArgs ?? this.passthroughArgs,
      commands: commands ?? this.commands,
      commandArgs: commandArgs ?? this.commandArgs,
      commandOccurrences: commandOccurrences ?? this.commandOccurrences,
      extraOptions: extraOptions ?? this.extraOptions,
      argumentErrors: argumentErrors ?? this.argumentErrors,
    );
  }

  /// The view of this run for the occurrence [index] of [commands]: for a
  /// command given more than once (`tool :a x :a y`), its
  /// [commandArgs] entry is that occurrence's own (options, project
  /// patterns, positionals) and [positionalArgs] holds the run's leading
  /// positionals (before any command) and that occurrence's, so each
  /// occurrence runs as its own invocation. A command given once is
  /// unchanged: the run as it is.
  CliArgs forOccurrence(int index) {
    if (index < 0 ||
        index >= commands.length ||
        index >= commandOccurrences.length) {
      return this;
    }
    final name = commands[index];
    if (commands.where((c) => c == name).length < 2) return this;
    final own = commandOccurrences[index];
    final afterCommands = commandOccurrences.fold<int>(
      0,
      (n, o) => n + o.positionalArgs.length,
    );
    final leading = positionalArgs.length >= afterCommands
        ? positionalArgs.sublist(0, positionalArgs.length - afterCommands)
        : const <String>[];
    return copyWith(
      commandArgs: {...commandArgs, name: own},
      positionalArgs: [...leading, ...own.positionalArgs],
    );
  }

  /// Create a copy with placeholders resolved in user-provided string values.
  ///
  /// Resolves placeholders in [positionalArgs], string values in
  /// [extraOptions], and per-command [PerCommandArgs.options] and
  /// [PerCommandArgs.positionalArgs].
  /// Other fields (flags, patterns, traversal config) are carried over
  /// unchanged by [copyWith].
  ///
  /// The [resolver] function is called for each string value.
  /// Typically wraps [ExecutePlaceholderResolver.resolveCommand].
  CliArgs withResolvedStrings(String Function(String) resolver) {
    return copyWith(
      positionalArgs: positionalArgs.map(resolver).toList(),
      commandArgs: commandArgs.map(
        (k, v) => MapEntry(
          k,
          PerCommandArgs(
            commandName: v.commandName,
            projectPatterns: v.projectPatterns,
            excludePatterns: v.excludePatterns,
            options: _resolveMapValues(v.options, resolver),
            positionalArgs: v.positionalArgs.map(resolver).toList(),
          ),
        ),
      ),
      extraOptions: _resolveMapValues(extraOptions, resolver),
    );
  }

  /// Resolve string values in a map, leaving non-strings unchanged.
  static Map<String, dynamic> _resolveMapValues(
    Map<String, dynamic> map,
    String Function(String) resolver,
  ) {
    return map.map((k, v) {
      if (v is String) return MapEntry(k, resolver(v));
      if (v is List) {
        return MapEntry(
          k,
          v.map((e) => e is String ? resolver(e) : e).toList(),
        );
      }
      return MapEntry(k, v);
    });
  }
}

/// Per-command arguments for multi-command tools.
class PerCommandArgs {
  /// Command name (without : prefix).
  final String commandName;

  /// Command-specific project patterns.
  final List<String> projectPatterns;

  /// Command-specific exclude patterns.
  final List<String> excludePatterns;

  /// Extra command-specific options.
  final Map<String, dynamic> options;

  /// The positional arguments written after this command and before the next
  /// one (`tool :a x :b y` gives `:a` `[x]` and `:b` `[y]`). They are in
  /// [CliArgs.positionalArgs] too, which holds every positional of the run.
  final List<String> positionalArgs;

  const PerCommandArgs({
    required this.commandName,
    this.projectPatterns = const [],
    this.excludePatterns = const [],
    this.options = const {},
    this.positionalArgs = const [],
  });
}

/// Parser for command-line arguments.
///
/// Parses arguments using the flexible buildkit/Tom CLI conventions:
/// - Short options: -s, -r, -v
/// - Long options: --scan, --recursive, --verbose
/// - Values: -s ., --scan=., --scan .
/// - Multi-value: -p pattern1 -p pattern2, --project=pattern1,pattern2
/// - Commands: :command, :cleanup, :compile
/// - Per-command args: :cmd --project=x (after :cmd until next :cmd)
class CliArgParser {
  final ToolDefinition? toolDefinition;
  final List<OptionDefinition> allowedOptions;

  /// The commands a nested tool provides (lazy wiring). Their declarations
  /// say which options take a value; the nested tool, not the host, refuses
  /// an option it lacks, so [ToolDefinition.strictCommandOptions] does not
  /// apply to them and a run-wide flag after one (`:d4rtgen --force`) stays
  /// the host's.
  final Set<String> wiredCommands;

  CliArgParser({
    this.toolDefinition,
    this.allowedOptions = const [],
    this.wiredCommands = const {},
  });

  /// What [toolDefinition]'s command line may name; null without a
  /// definition, which leaves every option as given (nothing to check it
  /// against).
  late final OptionSupport? _support = toolDefinition == null
      ? null
      : OptionSupport(toolDefinition!);

  /// Parse command-line arguments.
  /// `-X-` (one letter) or `--name-`: the per-command suppression syntax.
  /// `-sdir-` stays `-s` with the value `dir-`.
  static final _suppressionForm = RegExp(
    r'^(-[A-Za-z]|--[A-Za-z][A-Za-z0-9-]*)-$',
  );

  CliArgs parse(List<String> args) {
    final result = _ParseState();

    var i = 0;
    while (i < args.length) {
      final arg = args[i];

      // Special case: macro/define/undefine commands consume all remaining
      // tokens as positional args (the value may contain :command references,
      // placeholder tokens, and flags like -m that must not be parsed).
      if (result.currentCommand == 'macro' ||
          result.currentCommand == 'define' ||
          result.currentCommand == 'undefine') {
        result.positionalArgs.add(arg);
        i++;
        continue;
      }

      // A bare `--` ends the options: the rest is passed through as given.
      if (arg == '--') {
        result.passthroughArgs.addAll(args.sublist(i + 1));
        break;
      }

      // A command named without its prefix, where the tool allows it: the
      // first positional word, before any command, naming one.
      if (!arg.startsWith('-') &&
          !arg.startsWith(':') &&
          (toolDefinition?.prefixlessCommands ?? false) &&
          result.commands.isEmpty &&
          result.positionalArgs.isEmpty &&
          toolDefinition!.findCommand(arg) != null) {
        final cmdName = toolDefinition!.findCommand(arg)!.name;
        result.startCommand(cmdName);
        i++;
        continue;
      }

      // Check for command (starts with :)
      if (arg.startsWith(':')) {
        final cmdName = arg.substring(1);
        result.startCommand(cmdName);
        i++;
        continue;
      }

      // `-X-` / `--name-` would take an option away from one command of a
      // multi-command run, but the run's commands share one traversal, so
      // there is nothing per command to take it from. Refused rather than
      // read as an option with the value `-` (`-s-` used to become
      // `--scan -`).
      if (_suppressionForm.hasMatch(arg)) {
        result.argumentErrors.add(
          '`$arg`: per-command option suppression is not supported. The '
          'options of a run apply to all of its commands; run the command on '
          'its own without the option instead.',
        );
        i++;
        continue;
      }

      // Check for long option
      if (arg.startsWith('--')) {
        i = _parseLongOption(args, i, result);
        continue;
      }

      // Check for short option
      if (arg.startsWith('-') && arg.length > 1) {
        i = _parseShortOption(args, i, result);
        continue;
      }

      // Positional argument
      result.positionalArgs.add(arg);
      final current = result.currentCommand;
      if (current != null) {
        result.commandArgs[current]?.positionalArgs.add(arg);
      }
      i++;
    }

    _checkOptionsBeforeCommands(result);
    _applyFlagDefaults(result);
    _applyCommandOptionRules(result);
    return result.toCliArgs();
  }

  int _parseLongOption(List<String> args, int index, _ParseState state) {
    final arg = args[index];
    final withoutPrefix = arg.substring(2);

    // Check for = separator
    final eqIndex = withoutPrefix.indexOf('=');
    String name;
    String? value;

    if (eqIndex >= 0) {
      name = withoutPrefix.substring(0, eqIndex);
      value = withoutPrefix.substring(eqIndex + 1);
    } else {
      name = withoutPrefix;
      // Check if next arg is a value (not an option or command)
      if (index + 1 < args.length &&
          !args[index + 1].startsWith('-') &&
          !args[index + 1].startsWith(':')) {
        // Only consume as value if option expects a value
        if (_optionExpectsValue(name, currentCommand: state.currentCommand)) {
          value = args[index + 1];
          index++;
        }
      }
    }

    _setOption(state, name, value);
    return index + 1;
  }

  int _parseShortOption(List<String> args, int index, _ParseState state) {
    final arg = args[index];
    final cmd = state.currentCommand;

    // Handle bundled short options like -rv
    if (arg.length > 2 &&
        !_optionExpectsValue(
          _shortToLong(arg[1], currentCommand: cmd),
          currentCommand: cmd,
        )) {
      // Multiple flags bundled together
      for (var i = 1; i < arg.length; i++) {
        final shortName = arg[i];
        final longName = _shortToLong(shortName, currentCommand: cmd);
        _setOption(state, longName, null);
      }
      return index + 1;
    }

    // Single short option
    final shortName = arg.substring(1, 2);
    final longName = _shortToLong(shortName, currentCommand: cmd);

    String? value;
    if (arg.length > 2) {
      // Value attached: -svalue
      value = arg.substring(2);
    } else if (index + 1 < args.length &&
        !args[index + 1].startsWith('-') &&
        !args[index + 1].startsWith(':') &&
        _optionExpectsValue(longName, currentCommand: cmd)) {
      // Value as next arg
      value = args[index + 1];
      index++;
    }

    _setOption(state, longName, value);
    return index + 1;
  }

  void _setOption(_ParseState state, String name, String? value) {
    if (_refuseUnsupported(state, name)) return;
    // Handle per-command options
    if (state.currentCommand != null) {
      final cmdState = state.commandArgs[state.currentCommand!]!;
      final cmdDef = toolDefinition?.findCommand(state.currentCommand!);
      // `--no-x` for a flag `x` the command declares negatable: `x` is false.
      // (The run's own negatable flags are handled the same way below.)
      final negated = _commandNegatableStem(cmdDef, name);
      if (negated != null) {
        cmdState.options[negated] = false;
        return;
      }
      if ((toolDefinition?.strictCommandOptions ?? false) &&
          cmdDef != null &&
          !wiredCommands.contains(cmdDef.name)) {
        final declared = _commandOption(cmdDef, name);
        if (declared == null) {
          if (!_strictGlobalAllowed(name)) {
            state.argumentErrors.add(
              '`:${cmdDef.name}` has no option `${_dashed(name)}`. '
              'Its options: `${toolDefinition!.name} :${cmdDef.name} --help`.',
            );
            return;
          }
          // Fall through: a run-wide flag (--help, --verbose, --version) or
          // one of the tool's own global options.
        } else if (declared.type == OptionType.flag &&
            declared.name != 'help') {
          if (value != null) {
            state.argumentErrors.add(
              '`--${declared.name}` is a flag of `:${cmdDef.name}` and takes '
              'no value (`--${declared.name}=$value`).',
            );
            return;
          }
          cmdState.options[declared.name] = true;
          return;
        } else if (declared.type != OptionType.flag && value == null) {
          state.argumentErrors.add(
            '`--${declared.name}` of `:${cmdDef.name}` needs a value.',
          );
          return;
        } else if (declared.type != OptionType.flag) {
          final multi = declared.type == OptionType.multiOption;
          if (!multi) {
            _noteSingleValue(state, state.commandScope, declared.name, value!);
          }
          _store(cmdState.options, declared.name, value!, multi: multi);
          return;
        }
      }
      // An option the current command declares is the command's, also where
      // the framework handles an option of that name (build_tom optcoll1):
      // `:document --exclude x` reaches the command, `tsm grants --dry-run`
      // is its own flag, `buildkit :versioner --version 9.9.9` its version
      // override. Before the commands the framework keeps it
      // ([CliArgs.flagFor] reads both). A value option given without a value
      // (`buildkit :versioner --version`) and `--help` stay the framework's.
      final own = cmdDef == null ? null : _commandOption(cmdDef, name);
      if (own != null && own.name != 'help') {
        if (own.type == OptionType.flag) {
          cmdState.options[own.name] = value ?? true;
          return;
        }
        if (value != null) {
          final multi = own.type == OptionType.multiOption;
          if (!multi) {
            _noteSingleValue(state, state.commandScope, own.name, value);
          }
          _store(cmdState.options, own.name, value, multi: multi);
          return;
        }
      }
      if (name == 'project' || name == 'p') {
        if (value != null) cmdState.projectPatterns.addAll(_splitValue(value));
        return;
      }
      if (name == 'exclude' || name == 'exclude-projects') {
        if (value != null) cmdState.excludePatterns.addAll(_splitValue(value));
        return;
      }
      // Global navigation/feature flags remain global even when placed after
      // a command name, so `buildkit :cmd --dry-run` works the same as
      // `buildkit --dry-run :cmd`.
      // One of the tool's own global options, written after a command the
      // option is not declared by, is the tool's: `testkit :test --tui`.
      if (!_isGlobalNavigationFlag(name) && !_isToolGlobalOnly(cmdDef, name)) {
        if (value != null && _declaresMultiOption(name, state.currentCommand)) {
          _store(cmdState.options, name, value, multi: true);
        } else {
          if (value != null) {
            _noteSingleValue(state, state.commandScope, name, value);
          }
          cmdState.options[name] = value ?? true;
        }
        return;
      }
      // Fall through to global handling.
    }

    // Global options
    switch (name) {
      case 'scan':
      case 's':
        if (value != null) _noteSingleValue(state, '', 'scan', value);
        state.scan = value;
        state.scanExplicitlySet = true;
        break;
      case 'recursive':
      case 'r':
        state.recursive = true;
        state.recursiveExplicitlySet = true;
        break;
      case 'not-recursive':
        state.notRecursive = true;
        state.recursiveExplicitlySet = true;
        break;
      case 'root':
      case 'R':
        if (value != null) _noteSingleValue(state, '', 'root', value);
        state.root = value;
        if (value == null) state.bareRoot = true;
        break;
      case 'exclude':
      case 'x':
        if (value != null) state.excludePatterns.addAll(_splitValue(value));
        break;
      case 'exclude-projects':
        if (value != null) state.excludeProjects.addAll(_splitValue(value));
        break;
      case 'recursion-exclude':
        if (value != null) state.recursionExclude.addAll(_splitValue(value));
        break;
      case 'project':
      case 'p':
        if (value != null) state.projectPatterns.addAll(_splitValue(value));
        break;
      case 'group':
        if (value != null) state.groups.addAll(_splitValue(value));
        break;
      case 'nature':
        if (value != null) state.natureSelectors.addAll(_splitValue(value));
        break;
      case 'allow-empty':
        state.allowEmpty = true;
        break;
      case 'modes':
        if (value != null) state.modes.addAll(_splitValue(value));
        break;
      case 'modules':
      case 'm':
        if (value != null) state.modules.addAll(_splitValue(value));
        break;
      case 'skip-modules':
        if (value != null) state.skipModules.addAll(_splitValue(value));
        break;
      case 'inner-first-git':
      case 'i':
        state.innerFirstGit = true;
        break;
      case 'outer-first-git':
      case 'o':
        state.outerFirstGit = true;
        break;
      case 'top-repo':
      case 'T':
        state.topRepo = true;
        break;
      case 'build-order':
      case 'b':
        state.buildOrder = true;
        break;
      case 'exclude-dev':
        state.excludeDev = true;
        break;
      case 'include-dev':
        state.includeDev = true;
        break;
      case 'workspace-recursion':
        state.workspaceRecursion = true;
        break;
      case 'verbose':
      case 'v':
        state.verbose = true;
        break;
      case 'dry-run':
      case 'n':
        state.dryRun = true;
        break;
      case 'list':
      case 'l':
        state.listOnly = true;
        break;
      case 'force':
      case 'f':
        state.force = true;
        break;
      case 'guide':
        state.guide = true;
        break;
      case 'dump-config':
        state.dumpConfig = true;
        break;
      case 'config':
        if (value != null) _noteSingleValue(state, '', 'config', value);
        state.configPath = value;
        break;
      case 'help':
      case 'h':
      case '?':
        state.help = true;
        break;
      case 'version':
      case 'V':
        state.version = true;
        break;
      case 'no-skip':
        state.noSkip = true;
        break;
      case 'manifest':
        if (value != null) _noteSingleValue(state, '', 'manifest', value);
        state.manifest = value;
        break;
      case 'nested':
        state.nested = true;
        break;
      case 'dump-definitions':
        state.dumpDefinitions = true;
        break;
      case 'completion':
        if (value != null) _noteSingleValue(state, '', 'completion', value);
        state.completion = value;
        break;
      case 'include-test-projects':
        state.includeTestProjects = true;
        break;
      case 'test-projects-only':
        state.testProjectsOnly = true;
        break;
      default:
        final negated = _negatableFlagStem(name);
        if (negated != null) {
          state.extraOptions[negated] = false;
        } else if (value != null && _declaresMultiOption(name, null)) {
          _store(state.extraOptions, name, value, multi: true);
        } else {
          if (value != null) _noteSingleValue(state, '', name, value);
          state.extraOptions[name] = value ?? true;
        }
    }
  }

  /// Refuses [name] when the tool does not support it at this place
  /// ([OptionSupport]): after a command, an option of neither the command
  /// nor the tool; before the commands, one that no command and not the tool
  /// declares (one a command declares is checked against the run's commands
  /// at the end, [_checkOptionsBeforeCommands]). The options after a command
  /// the definition does not know (a wired nested tool's, which checks them
  /// itself, or an unknown command, reported as such) are left as given.
  bool _refuseUnsupported(_ParseState state, String name) {
    final support = _support;
    if (support == null) return false;
    final current = state.currentCommand;
    if (current != null) {
      final cmd = toolDefinition!.findCommand(current);
      if (cmd == null ||
          wiredCommands.contains(cmd.name) ||
          support.commandSupports(cmd, name) ||
          support.supportsGlobally(name)) {
        return false;
      }
      state.unsupportedOptions.add(support.unknownForCommand(cmd, name));
      return true;
    }
    if (support.supportsGlobally(name)) return false;
    if (support.commandsDeclaring(name).isNotEmpty) {
      state.optionsBeforeCommands.add(name);
      return false;
    }
    state.unsupportedOptions.add(support.unknownForTool(name));
    return true;
  }

  /// An option written before the commands that only commands declare must
  /// be declared by one of the run's commands (the default command when none
  /// is named). Not checked when the run names a command the definition does
  /// not know, or none at all without a default (a pipeline run).
  /// The refusals go to [CliArgs.argumentErrors], unless the run asks for
  /// `--help`: help is shown whatever else the command line holds.
  void _checkOptionsBeforeCommands(_ParseState state) {
    _checkRunCommandsDeclare(state);
    if (!state.help) state.argumentErrors.addAll(state.unsupportedOptions);
  }

  void _checkRunCommandsDeclare(_ParseState state) {
    final support = _support;
    if (support == null || state.optionsBeforeCommands.isEmpty) return;
    final def = toolDefinition!;
    final names = state.commands.isNotEmpty
        ? state.commands
        : [?def.defaultCommand];
    final run = [for (final n in names) def.findCommand(n)];
    if (run.isEmpty || run.contains(null)) return;
    final commands = run.cast<CommandDefinition>();
    for (final name in state.optionsBeforeCommands) {
      if (commands.any((c) => support.commandSupports(c, name))) continue;
      state.unsupportedOptions.add(support.notForCommands(name, commands));
    }
  }

  /// Whether [name] is one of the tool's own global options that [command]
  /// does not declare itself.
  bool _isToolGlobalOnly(CommandDefinition? command, String name) {
    if (command != null && _commandOption(command, name) != null) return false;
    for (final opt in _declaredGlobalFlags()) {
      if (opt.name == name || opt.abbr == name) return true;
    }
    return false;
  }

  /// Records [value] of the single-value option [name] in [scope] (a command,
  /// or '' for the run's options). Given a second time, the option is an
  /// argument error: the parser used to keep the last value without a word,
  /// so `-s a -s b` scanned `b` alone and the run looked complete
  /// (build_completion30).
  static void _noteSingleValue(
    _ParseState state,
    String scope,
    String name,
    String value,
  ) {
    final key = '$scope\u0000$name';
    final first = state.singleValues[key];
    if (first == null) {
      state.singleValues[key] = value;
      return;
    }
    state.argumentErrors.add(
      name == 'scan'
          ? '`--scan` given twice (`$first`, then `$value`). It takes one '
                'value, written once; several scan roots are written '
                'comma-separated: `--scan $first,$value`.'
          : '`--$name` given twice (`$first`, then `$value`). It takes one '
                'value: give it once.',
    );
  }

  /// Stores [value] under [name]; a [multi] option given again keeps every
  /// value as a list (a single occurrence stays a plain string).
  static void _store(
    Map<String, dynamic> options,
    String name,
    String value, {
    required bool multi,
  }) {
    final previous = options[name];
    if (!multi || previous == null || previous is bool) {
      options[name] = value;
    } else if (previous is List) {
      previous.add(value);
    } else {
      options[name] = <String>['$previous', value];
    }
  }

  /// Whether [name] is a multi option of [command] (of any command, or a
  /// global one, when [command] is null).
  bool _declaresMultiOption(String name, String? command) {
    final def = toolDefinition;
    if (def == null) return false;
    bool matches(OptionDefinition opt) =>
        (opt.name == name || opt.abbr == name) &&
        opt.type == OptionType.multiOption;
    if (command != null) {
      for (final cmd in def.commands) {
        if (cmd.name == command || cmd.aliases.contains(command)) {
          return cmd.options.any(matches);
        }
      }
      return false;
    }
    return def.globalOptions.any(matches) ||
        def.commands.any((c) => c.options.any(matches));
  }

  /// For `--no-x`, the name `x` when a DECLARED flag `x` is `negatable: true`.
  ///
  /// `OptionDefinition` has carried `negatable` since v2 and nothing read it,
  /// so `--no-verify-output` landed in `extraOptions` under the key
  /// `no-verify-output` and every tool saw its flag as unset. A default-on flag
  /// was therefore not expressible at all: the opt-out silently did nothing.
  ///
  /// Only a declared negatable flag is recognised, so `--no-anything-else`
  /// keeps its old meaning — an extra option whose key happens to start with
  /// `no-`. The globals handled by name above (`--no-skip`) never reach here.
  String? _negatableFlagStem(String name) {
    if (!name.startsWith('no-') || name.length <= 3) return null;
    final stem = name.substring(3);
    for (final opt in _declaredGlobalFlags()) {
      if (opt.name == stem && opt.negatable) return stem;
    }
    return null;
  }

  /// For `--no-x` written after a command: `x` when [command] declares a
  /// negatable flag `x`, else null.
  static String? _commandNegatableStem(
    CommandDefinition? command,
    String name,
  ) {
    if (command == null || !name.startsWith('no-') || name.length <= 3) {
      return null;
    }
    final stem = name.substring(3);
    for (final opt in command.options) {
      if (opt.name == stem && opt.type == OptionType.flag && opt.negatable) {
        return stem;
      }
    }
    return null;
  }

  /// The option [command] declares under the name or abbreviation [name].
  static OptionDefinition? _commandOption(
    CommandDefinition command,
    String name,
  ) {
    for (final opt in command.options) {
      if (opt.name == name || opt.abbr == name) return opt;
    }
    return null;
  }

  /// Under [ToolDefinition.strictCommandOptions], the options a command line
  /// may still give after a command without the command declaring them: the
  /// run-wide `--help`, `--verbose` and `--version`, and the tool's own
  /// global options.
  bool _strictGlobalAllowed(String name) {
    const runWide = {'help', 'h', 'verbose', 'v', 'version', 'V'};
    if (runWide.contains(name)) return true;
    for (final opt in _declaredGlobalFlags()) {
      if (opt.name == name || opt.abbr == name) return true;
    }
    return false;
  }

  static String _dashed(String name) => name.length == 1 ? '-$name' : '--$name';

  /// Under [ToolDefinition.strictCommandOptions], for each command of the
  /// run: the declared defaults of the options it was not given, then the
  /// checks of what it was given (`allowedValues`, `mandatory`). A multi
  /// option declared `splitCommas` is split at commas in every tool.
  void _applyCommandOptionRules(_ParseState state) {
    final def = toolDefinition;
    if (def == null) return;
    // Every occurrence: a command given twice has two sets of options.
    for (var i = 0; i < state.occurrences.length; i++) {
      final cmd = def.findCommand(state.commands[i]);
      if (cmd == null) continue;
      final options = state.occurrences[i].options;
      for (final opt in cmd.options) {
        if (opt.type == OptionType.multiOption && opt.splitCommas) {
          final given = options[opt.name];
          if (given is String) {
            options[opt.name] = _splitValue(given);
          } else if (given is List) {
            options[opt.name] = [for (final v in given) ..._splitValue('$v')];
          }
        }
      }
      if (!def.strictCommandOptions) continue;
      for (final opt in cmd.options) {
        final given = options[opt.name];
        if (given == null) {
          if (opt.mandatory) {
            state.argumentErrors.add('`:${cmd.name}` needs `--${opt.name}`.');
          } else if (opt.defaultValue != null) {
            options[opt.name] = opt.type == OptionType.flag
                ? opt.defaultValue == 'true'
                : opt.type == OptionType.multiOption
                ? <String>[opt.defaultValue!]
                : opt.defaultValue;
          }
          continue;
        }
        final allowed = opt.allowedValues;
        if (allowed == null || allowed.isEmpty) continue;
        final values = given is List ? given : [given];
        for (final v in values) {
          if (v is String && !allowed.contains(v)) {
            state.argumentErrors.add(
              '`--${opt.name}` of `:${cmd.name}` is `$v`; it takes one of '
              '${allowed.join(', ')}.',
            );
          }
        }
      }
    }
  }

  /// Every globally declared option, from both places a tool can declare one.
  Iterable<OptionDefinition> _declaredGlobalFlags() sync* {
    yield* allowedOptions;
    final definition = toolDefinition;
    if (definition != null) yield* definition.globalOptions;
  }

  /// Seed declared flag defaults for flags the command line did not mention.
  ///
  /// `OptionDefinition.defaultValue` was likewise declarative only. Without
  /// this, a tool wanting a default-on flag has to invert the test at every
  /// read site — which is the same bug waiting in each of them.
  void _applyFlagDefaults(_ParseState state) {
    for (final opt in _declaredGlobalFlags()) {
      if (opt.type != OptionType.flag) continue;
      if (opt.defaultValue == null) continue;
      if (state.extraOptions.containsKey(opt.name)) continue;
      state.extraOptions[opt.name] = opt.defaultValue == 'true';
    }
  }

  /// Returns true for flags that always route to global state, even when placed
  /// after a command name (e.g. `buildkit :compiler --dry-run`).
  ///
  /// This ensures that navigation and feature flags work regardless of
  /// whether they appear before or after the command name.
  static bool _isGlobalNavigationFlag(String name) {
    const globalFlags = {
      // Feature/navigation flags
      'dry-run', 'n',
      'verbose', 'v',
      'force', 'f',
      'list', 'l',
      'help', 'h',
      'version', 'V',
      // Traversal flags
      'scan', 's',
      'recursive', 'r',
      'not-recursive',
      'root', 'R',
      'build-order', 'b',
      'exclude-dev',
      'include-dev',
      'workspace-recursion',
      'inner-first-git', 'i',
      'outer-first-git', 'o',
      'top-repo', 'T',
      'recursion-exclude',
      'group',
      'nature',
      'allow-empty',
      'modes',
      'modules', 'm',
      'skip-modules',
      'no-skip',
      'manifest',
      'nested',
      'dump-definitions',
      'completion',
      'include-test-projects',
      'test-projects-only',
      'guide',
      'dump-config',
      'config',
      'jobs',
    };
    return globalFlags.contains(name);
  }

  bool _optionExpectsValue(String name, {String? currentCommand}) {
    // An option the current command declares takes a value exactly when it
    // is declared with one, whatever other commands declare under the name.
    if (currentCommand != null) {
      final cmd = toolDefinition?.findCommand(currentCommand);
      final own = cmd == null ? null : _commandOption(cmd, name);
      if (own != null) return own.type != OptionType.flag;
    }
    // Known global options that expect values
    const valueOptions = {
      'scan',
      's',
      'root',
      'R',
      'exclude',
      'x',
      'exclude-projects',
      'recursion-exclude',
      'project',
      'p',
      'group',
      'nature',
      'modes',
      'modules',
      'm',
      'skip-modules',
      'manifest',
      'config',
      'completion',
      'jobs',
    };
    if (valueOptions.contains(name)) return true;

    // Check allowed options
    for (final opt in allowedOptions) {
      if ((opt.name == name || opt.abbr == name) &&
          opt.type != OptionType.flag) {
        return true;
      }
    }

    // Check tool definition global options and command options
    if (toolDefinition != null) {
      for (final opt in toolDefinition!.globalOptions) {
        if ((opt.name == name || opt.abbr == name) &&
            opt.type != OptionType.flag) {
          return true;
        }
      }
      for (final cmd in toolDefinition!.commands) {
        for (final opt in cmd.options) {
          if ((opt.name == name || opt.abbr == name) &&
              opt.type != OptionType.flag) {
            return true;
          }
        }
      }
    }

    return false;
  }

  String _shortToLong(String short, {String? currentCommand}) {
    // A short form the tool declares for one of its own global options is
    // that option, even where a navigation option has the same letter: a
    // server's `-p` is its port, not `--project`.
    for (final opt in toolDefinition?.globalOptions ?? const []) {
      if (opt.abbr == short) return opt.name;
    }
    // So is one the current command declares: its `-n` is its own, not
    // `--dry-run`.
    if (currentCommand != null) {
      final cmd = toolDefinition?.findCommand(currentCommand);
      for (final opt in cmd?.options ?? const <OptionDefinition>[]) {
        if (opt.abbr == short) return opt.name;
      }
    }

    const mapping = {
      's': 'scan',
      'r': 'recursive',
      'R': 'root',
      'x': 'exclude',
      'p': 'project',
      'm': 'modules',
      'i': 'inner-first-git',
      'o': 'outer-first-git',
      'T': 'top-repo',
      'b': 'build-order',
      'v': 'verbose',
      'n': 'dry-run',
      'l': 'list',
      'f': 'force',
      'h': 'help',
      'V': 'version',
    };
    if (mapping.containsKey(short)) return mapping[short]!;

    // Check tool definition for abbreviation mapping
    if (toolDefinition != null) {
      // Check global options first
      for (final opt in toolDefinition!.globalOptions) {
        if (opt.abbr == short) return opt.name;
      }

      // When inside a command, prioritize that command's options to avoid
      // collisions with same abbreviation in other commands (e.g. -c used
      // by both 'runner' and 'execute' commands).
      if (currentCommand != null) {
        for (final cmd in toolDefinition!.commands) {
          if (cmd.name == currentCommand) {
            for (final opt in cmd.options) {
              if (opt.abbr == short) return opt.name;
            }
            break;
          }
        }
      }

      // Fall back to searching all commands
      for (final cmd in toolDefinition!.commands) {
        for (final opt in cmd.options) {
          if (opt.abbr == short) return opt.name;
        }
      }
    }

    // Check allowed options
    for (final opt in allowedOptions) {
      if (opt.abbr == short) return opt.name;
    }

    return short;
  }

  List<String> _splitValue(String value) {
    // Split on comma for multi-value options
    return value
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
  }

  /// Parse a command-line string (for REPL use).
  ///
  /// Handles shell-like quoting.
  static CliArgs parseCommandLine(
    String commandLine, {
    CommandDefinition? commandDefinition,
    ToolDefinition? toolDefinition,
  }) {
    final args = splitCommandLine(commandLine);
    final parser = CliArgParser(toolDefinition: toolDefinition);
    return parser.parse(args);
  }

  /// Split a command line string into arguments, respecting quotes.
  static List<String> splitCommandLine(String line) {
    final args = <String>[];
    final current = StringBuffer();
    var inSingleQuote = false;
    var inDoubleQuote = false;
    var escaped = false;

    for (var i = 0; i < line.length; i++) {
      final char = line[i];

      if (escaped) {
        current.write(char);
        escaped = false;
        continue;
      }

      if (char == '\\') {
        escaped = true;
        continue;
      }

      if (char == "'" && !inDoubleQuote) {
        inSingleQuote = !inSingleQuote;
        continue;
      }

      if (char == '"' && !inSingleQuote) {
        inDoubleQuote = !inDoubleQuote;
        continue;
      }

      if (char == ' ' && !inSingleQuote && !inDoubleQuote) {
        if (current.isNotEmpty) {
          args.add(current.toString());
          current.clear();
        }
        continue;
      }

      current.write(char);
    }

    if (current.isNotEmpty) {
      args.add(current.toString());
    }

    return args;
  }
}

// Internal parse state
class _ParseState {
  final List<String> argumentErrors = [];

  /// The first value of each single-value option, by `<scope>\u0000<name>`
  /// (scope: the command, or '' for the run's options).
  final Map<String, String> singleValues = {};

  /// Options written before the commands that only commands declare
  /// (checked against the run's commands once they are all known).
  final Set<String> optionsBeforeCommands = {};

  /// The refusals of options the tool does not support.
  final List<String> unsupportedOptions = [];
  String? scan;
  bool scanExplicitlySet = false;
  bool recursive = false;
  bool recursiveExplicitlySet = false;
  bool notRecursive = false;
  String? root;
  bool bareRoot = false;
  final List<String> excludePatterns = [];
  final List<String> excludeProjects = [];
  final List<String> recursionExclude = [];
  final List<String> projectPatterns = [];
  final List<String> groups = [];
  final List<String> natureSelectors = [];
  bool allowEmpty = false;
  final List<String> modes = [];
  final List<String> modules = [];
  final List<String> skipModules = [];
  bool innerFirstGit = false;
  bool outerFirstGit = false;
  bool topRepo = false;
  bool buildOrder = true;
  bool excludeDev = false;
  bool includeDev = false;
  bool workspaceRecursion = false;
  bool verbose = false;
  bool dryRun = false;
  bool listOnly = false;
  bool force = false;
  bool guide = false;
  bool dumpConfig = false;
  String? configPath;
  bool help = false;
  bool version = false;
  bool noSkip = false;
  String? manifest;
  bool nested = false;
  bool dumpDefinitions = false;
  String? completion;
  bool includeTestProjects = false;
  bool testProjectsOnly = false;
  final List<String> positionalArgs = [];
  final List<String> passthroughArgs = [];
  final List<String> commands = [];
  final Map<String, _PerCommandState> commandArgs = {};

  /// One state per occurrence, aligned with [commands]; [commandArgs] maps a
  /// name to its latest occurrence's state (the one being filled).
  final List<_PerCommandState> occurrences = [];

  /// A new occurrence of the command [name]: its own state, current until
  /// the next command.
  void startCommand(String name) {
    final state = _PerCommandState();
    commands.add(name);
    currentCommand = name;
    commandArgs[name] = state;
    occurrences.add(state);
  }

  /// The scope a command's single-value option is counted in: the current
  /// occurrence, so `:a --x 1 :a --x 2` gives each occurrence its own.
  String get commandScope => '$currentCommand#${occurrences.length}';
  final Map<String, dynamic> extraOptions = {};
  String? currentCommand;

  CliArgs toCliArgs() {
    return CliArgs(
      scan: scan,
      scanExplicitlySet: scanExplicitlySet,
      recursive: recursive,
      recursiveExplicitlySet: recursiveExplicitlySet,
      notRecursive: notRecursive,
      root: root,
      bareRoot: bareRoot,
      excludePatterns: excludePatterns,
      excludeProjects: excludeProjects,
      recursionExclude: recursionExclude,
      projectPatterns: projectPatterns,
      groups: groups,
      natureSelectors: natureSelectors,
      allowEmpty: allowEmpty,
      modes: modes,
      modules: modules,
      skipModules: skipModules,
      innerFirstGit: innerFirstGit,
      outerFirstGit: outerFirstGit,
      topRepo: topRepo,
      buildOrder: buildOrder,
      excludeDev: excludeDev,
      includeDev: includeDev,
      workspaceRecursion: workspaceRecursion,
      verbose: verbose,
      dryRun: dryRun,
      listOnly: listOnly,
      force: force,
      guide: guide,
      dumpConfig: dumpConfig,
      configPath: configPath,
      help: help,
      version: version,
      noSkip: noSkip,
      manifest: manifest,
      nested: nested,
      dumpDefinitions: dumpDefinitions,
      completion: completion,
      includeTestProjects: includeTestProjects,
      testProjectsOnly: testProjectsOnly,
      positionalArgs: positionalArgs,
      passthroughArgs: passthroughArgs,
      commands: commands,
      commandArgs: Map.fromEntries(
        commandArgs.entries.map(
          (e) => MapEntry(e.key, e.value.toPerCommandArgs()),
        ),
      ),
      commandOccurrences: [
        for (var i = 0; i < occurrences.length; i++)
          occurrences[i].toPerCommandArgs(),
      ],
      extraOptions: extraOptions,
      argumentErrors: argumentErrors,
    );
  }
}

class _PerCommandState {
  final List<String> projectPatterns = [];
  final List<String> excludePatterns = [];
  final Map<String, dynamic> options = {};
  final List<String> positionalArgs = [];

  PerCommandArgs toPerCommandArgs() {
    return PerCommandArgs(
      commandName: '', // Will be set by caller
      projectPatterns: projectPatterns,
      excludePatterns: excludePatterns,
      options: options,
      positionalArgs: positionalArgs,
    );
  }
}
