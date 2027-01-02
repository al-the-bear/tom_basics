import '../folder/natures/declared_natures.dart';
import 'command_definition.dart';
import 'help_topic.dart';
import 'option_definition.dart';
import 'tool_wiring_entry.dart';

/// Mode in which a tool can operate.
enum ToolMode {
  /// Multi-command tool like buildkit (supports :command syntax).
  multiCommand,

  /// Single-command tool.
  singleCommand,

  /// Tool that can operate in both modes.
  hybrid,
}

/// Navigation features supported by a tool.
/// The common options that only steer a traversal or a nested run.
const _traversalOnlyOptions = {
  'exclude',
  'include-test-projects',
  'test-projects-only',
  'root',
  'modes',
};

class NavigationFeatures {
  /// Whether tool supports project traversal.
  final bool projectTraversal;

  /// Whether tool supports git traversal.
  final bool gitTraversal;

  /// Whether tool supports recursive folder scanning.
  final bool recursiveScan;

  /// Whether tool supports interactive mode.
  final bool interactiveMode;

  /// Whether tool supports dry-run mode.
  final bool dryRun;

  /// Whether tool supports JSON output.
  final bool jsonOutput;

  /// Whether tool supports verbose output.
  final bool verbose;

  const NavigationFeatures({
    this.projectTraversal = true,
    this.gitTraversal = false,
    this.recursiveScan = true,
    this.interactiveMode = false,
    this.dryRun = false,
    this.jsonOutput = false,
    this.verbose = true,
  });

  /// All navigation features enabled.
  static const all = NavigationFeatures(
    projectTraversal: true,
    gitTraversal: true,
    recursiveScan: true,
    interactiveMode: true,
    dryRun: true,
    jsonOutput: true,
    verbose: true,
  );

  /// Minimal features (only verbose).
  static const minimal = NavigationFeatures(
    projectTraversal: false,
    gitTraversal: false,
    recursiveScan: false,
    interactiveMode: false,
    dryRun: false,
    jsonOutput: false,
    verbose: true,
  );

  /// Default project tool features.
  static const projectTool = NavigationFeatures(
    projectTraversal: true,
    gitTraversal: false,
    recursiveScan: true,
    interactiveMode: false,
    dryRun: false,
    jsonOutput: false,
    verbose: true,
  );

  /// Default git tool features.
  static const gitTool = NavigationFeatures(
    projectTraversal: false,
    gitTraversal: true,
    recursiveScan: true,
    interactiveMode: false,
    dryRun: false,
    jsonOutput: false,
    verbose: true,
  );

  @override
  String toString() {
    final enabled = <String>[];
    if (projectTraversal) enabled.add('projectTraversal');
    if (gitTraversal) enabled.add('gitTraversal');
    if (recursiveScan) enabled.add('recursiveScan');
    if (interactiveMode) enabled.add('interactiveMode');
    if (dryRun) enabled.add('dryRun');
    if (jsonOutput) enabled.add('jsonOutput');
    if (verbose) enabled.add('verbose');
    return 'NavigationFeatures(${enabled.join(', ')})';
  }
}

/// Definition of a CLI tool for buildkit and similar applications.
///
/// Provides metadata for automatic help generation, argument parsing,
/// and traversal configuration.
class ToolDefinition {
  /// Tool name (e.g., 'buildkit', 'ws_tools').
  final String name;

  /// Human-readable description for help text.
  final String description;

  /// Version string (e.g., '2.0.0').
  final String version;

  /// Full version string for --version output.
  ///
  /// If provided, this is shown instead of the default "name v{version}".
  /// Typically includes build number, git commit, and build time.
  /// Example: "1.0.0+42.abc1234 (2026-02-01T10:30:00.000Z)"
  final String? versionString;

  /// Tool mode (multi-command, single-command, hybrid).
  final ToolMode mode;

  /// The name the tool's configuration is found by: `<configName>_master.yaml`
  /// (its pipelines, defines and macros), its `<configName>:` section and the
  /// projects' `<configName>.yaml`.
  ///
  /// Defaults to [name]. A tool that is a superset of another reads that
  /// tool's configuration: agentkit, which has every buildkit command, reads
  /// `buildkit_master.yaml` (`configName: 'buildkit'`).
  final String configName;

  /// Prefix used for delegated pipeline command entries.
  ///
  /// Example: for buildkit this is usually `buildkit`, enabling
  /// pipeline entries like `buildkit :versioner ...`.
  ///
  /// Defaults to [name] when not explicitly provided.
  final String pipelineName;

  /// Navigation features supported by this tool.
  final NavigationFeatures features;

  /// Tool-level options (applied before command).
  final List<OptionDefinition> globalOptions;

  /// Available commands (empty for single-command tools).
  final List<CommandDefinition> commands;

  /// Default command when none specified (multi-command tools).
  final String? defaultCommand;

  /// Footer text for help output.
  final String? helpFooter;

  /// Help topics available via `tool help <topic>`.
  ///
  /// Topics provide documentation sections that are separate from commands.
  /// Use [defaultHelpTopics] from `builtin_help_topics.dart` for built-in topics.
  final List<HelpTopic> helpTopics;

  /// Nature types that ALL must be present on a folder for the tool to run.
  ///
  /// Used for singleCommand tools where there is no [CommandDefinition].
  /// If non-empty, [worksWithNatures] is ignored.
  final Set<Type>? requiredNatures;

  /// Nature types where at least ONE must be present on a folder.
  ///
  /// Used for singleCommand tools where there is no [CommandDefinition].
  /// Only used when [requiredNatures] is null or empty.
  final Set<Type> worksWithNatures;

  /// Natures by name a folder must have one of for the tool to run there
  /// (singleCommand tools; see [CommandDefinition.worksWithNatureNames]).
  final Set<String> worksWithNatureNames;

  /// The natures the tool declares (declared_natures.dart): registered with
  /// [NatureRegistry.instance] when the tool runs and when a host loads its
  /// wiring, written to and read from its `--dump-definitions` (`natures:`).
  final List<NatureDeclaration> natureDeclarations;

  /// File that contains nested tool wiring configuration.
  ///
  /// - `null` (default): Tool does not host nested tools.
  ///   Most tools use this (d4rtgen, astgen, findproject).
  /// - `''` (empty / [kAutoWiringFile]): Convention-based discovery.
  ///   Looks for `{toolname}_master.yaml` in the workspace root.
  ///   Example: buildkit → `buildkit_master.yaml`.
  /// - `'testkit_master.yaml'`: Explicit filename.
  ///   Looks for this exact file in the workspace root.
  ///
  /// Ignored when `--nested` is active (no nested-nested).
  final String? wiringFile;

  /// Sentinel value for convention-based wiring file discovery.
  ///
  /// When [wiringFile] is set to this value, the framework looks for
  /// `{toolname}_master.yaml` in the workspace root.
  static const kAutoWiringFile = '';

  /// Default nested tools wired into this tool at the code level.
  ///
  /// These are always included regardless of YAML configuration.
  /// YAML `nested_tools:` entries are merged on top (YAML wins on conflict).
  ///
  /// - `null` (default): No code-level includes.
  /// - `[ToolWiringEntry(...)]`: Explicit wiring entries.
  final List<ToolWiringEntry>? defaultIncludes;

  /// Whether a command may be named without its `:` prefix: when the
  /// command line names no `:command` yet and its first positional word is
  /// the name or an alias of one of [commands], that word is the command
  /// (`tsm get <ref>` as `tsm :get <ref>`). Off by default: a tool whose
  /// first positional is a path or a pipeline name keeps reading it so.
  final bool prefixlessCommands;

  /// Whether a command's options are held to what the command declares — for
  /// a tool whose commands each stand alone (no traversal), like the commands
  /// of a former set of separate binaries. On (off by default):
  /// - an option a command does not declare is an argument error, but for
  ///   `--help`, `--verbose`, `--version` and the tool's own global options;
  /// - a flag the command declares is the command's, also when it shares a
  ///   name with a global flag (a command's `--verbose`, `--dry-run`);
  /// - after parsing, each command of the run gets the declared defaults of
  ///   the options it was not given, and a value outside `allowedValues`, a
  ///   missing `mandatory` option, a value option without a value and a flag
  ///   given a value are argument errors.
  final bool strictCommandOptions;

  /// The exit code of a run that stops on a usage error — an argument error
  /// or an unknown command — before any command ran. 1 by default; 2 is the
  /// `package:args` convention.
  final int usageErrorExitCode;

  /// Whether the master-YAML help topics (defines, macros, pipelines, wiring)
  /// are added to a multi-command tool's help. On by default; a tool that
  /// reads no master YAML turns it off.
  final bool builtInHelpTopics;

  const ToolDefinition({
    required this.name,
    required this.description,
    this.version = '1.0.0',
    this.versionString,
    this.mode = ToolMode.multiCommand,
    String? configName,
    String? pipelineName,
    this.features = const NavigationFeatures(),
    this.globalOptions = const [],
    this.commands = const [],
    this.defaultCommand,
    this.helpFooter,
    this.helpTopics = const [],
    this.requiredNatures,
    this.worksWithNatures = const {},
    this.worksWithNatureNames = const {},
    this.natureDeclarations = const [],
    this.wiringFile,
    this.defaultIncludes,
    this.prefixlessCommands = false,
    this.strictCommandOptions = false,
    this.usageErrorExitCode = 1,
    this.builtInHelpTopics = true,
  }) : configName = configName ?? name,
       pipelineName = pipelineName ?? name;

  /// Whether this tool has any wiring configuration (code-level or file-level).
  bool get hasWiring => wiringFile != null || defaultIncludes != null;

  /// Find a help topic by name.
  ///
  /// Returns null if no topic matches.
  HelpTopic? findHelpTopic(String name) {
    for (final topic in helpTopics) {
      if (topic.name == name) return topic;
    }
    return null;
  }

  /// Find command by name, alias, or unambiguous prefix.
  ///
  /// Search order:
  /// 1. Exact match on name
  /// 2. Exact match on alias
  /// 3. Unambiguous prefix match on name (e.g., 'vers' → 'versioner')
  /// 4. Unambiguous prefix match on alias
  ///
  /// Returns null if no match or multiple commands match the prefix.
  CommandDefinition? findCommand(String nameOrAlias) {
    // 1. Exact match on name
    for (final cmd in commands) {
      if (cmd.name == nameOrAlias) {
        return cmd;
      }
    }

    // 2. Exact match on alias
    for (final cmd in commands) {
      if (cmd.aliases.contains(nameOrAlias)) {
        return cmd;
      }
    }

    // 3. Prefix match on name
    final nameMatches = <CommandDefinition>[];
    for (final cmd in commands) {
      if (cmd.name.startsWith(nameOrAlias)) {
        nameMatches.add(cmd);
      }
    }
    if (nameMatches.length == 1) {
      return nameMatches.first;
    }

    // 4. Prefix match on aliases (only if no name prefix matches)
    if (nameMatches.isEmpty) {
      final aliasMatches = <CommandDefinition>[];
      for (final cmd in commands) {
        if (cmd.aliases.any((alias) => alias.startsWith(nameOrAlias))) {
          aliasMatches.add(cmd);
        }
      }
      if (aliasMatches.length == 1) {
        return aliasMatches.first;
      }
    }

    return null;
  }

  /// Find all commands matching a prefix.
  ///
  /// Useful for error messages when a prefix is ambiguous.
  List<CommandDefinition> findCommandsWithPrefix(String prefix) {
    final matches = <CommandDefinition>[];
    for (final cmd in commands) {
      if (cmd.name.startsWith(prefix) ||
          cmd.aliases.any((alias) => alias.startsWith(prefix))) {
        matches.add(cmd);
      }
    }
    return matches;
  }

  /// Get all visible commands (not hidden).
  List<CommandDefinition> get visibleCommands {
    return commands.where((c) => !c.hidden).toList();
  }

  /// Get all global options including feature-based options.
  List<OptionDefinition> get allGlobalOptions {
    final result = <OptionDefinition>[...globalOptions];

    if (features.projectTraversal) {
      result.addAll(projectTraversalOptions);
    }
    if (features.gitTraversal) {
      result.addAll(gitTraversalOptions);
    }

    // Add common options (standard options like --help, --version).
    // `--dry-run` is offered only by tools that implement it: ToolRunner
    // refuses the flag when `features.dryRun` is false, so advertising it
    // there would promise a mode the tool does not have.
    // A tool that visits no projects (neither project nor git traversal) has
    // no use for the options that steer a traversal or a nested run.
    final visitsNoProjects =
        !features.projectTraversal && !features.gitTraversal;
    result.addAll(
      commonOptions.where(
        (o) =>
            (features.dryRun || o.name != 'dry-run') &&
            !(visitsNoProjects && _traversalOnlyOptions.contains(o.name)),
      ),
    );

    // Add feature-specific options (not in commonOptions)
    if (features.jsonOutput) {
      result.add(
        const OptionDefinition.flag(
          name: 'json',
          description: 'Output results in JSON format',
        ),
      );
    }
    if (features.interactiveMode) {
      result.add(
        const OptionDefinition.flag(
          name: 'interactive',
          abbr: 'i',
          description: 'Run in interactive mode',
        ),
      );
    }

    // Deduplicate by name, keeping first occurrence so user-defined
    // globalOptions take precedence over commonOptions defaults.
    final deduped = <String, OptionDefinition>{};
    for (final option in result) {
      deduped.putIfAbsent(option.name, () => option);
    }

    return deduped.values.toList();
  }

  @override
  String toString() => 'ToolDefinition($name v$version)';

  /// Create a modified copy of this tool definition.
  ///
  /// All parameters are optional — only the ones you specify are changed.
  /// This is the primary mechanism for tool inheritance (Part A of the
  /// tool composition design).
  ///
  /// ```dart
  /// final derived = baseTool.copyWith(
  ///   name: 'supertool',
  ///   commands: baseTool.commands
  ///       .without({'dcli'})
  ///       .replacing('runner', myRunner)
  ///       .plus([extraCommand]),
  /// );
  /// ```
  ToolDefinition copyWith({
    String? name,
    String? description,
    String? version,
    String? versionString,
    ToolMode? mode,
    String? configName,
    String? pipelineName,
    NavigationFeatures? features,
    List<OptionDefinition>? globalOptions,
    List<CommandDefinition>? commands,
    String? defaultCommand,
    String? helpFooter,
    List<HelpTopic>? helpTopics,
    Set<Type>? requiredNatures,
    Set<Type>? worksWithNatures,
    Set<String>? worksWithNatureNames,
    List<NatureDeclaration>? natureDeclarations,
    String? wiringFile,
    List<ToolWiringEntry>? defaultIncludes,
    bool? prefixlessCommands,
    bool? strictCommandOptions,
    int? usageErrorExitCode,
    bool? builtInHelpTopics,
  }) {
    return ToolDefinition(
      name: name ?? this.name,
      description: description ?? this.description,
      version: version ?? this.version,
      versionString: versionString ?? this.versionString,
      mode: mode ?? this.mode,
      // A configName that only defaulted to the name follows a new name.
      configName:
          configName ?? (this.configName == this.name ? null : this.configName),
      pipelineName: pipelineName ?? this.pipelineName,
      features: features ?? this.features,
      globalOptions: globalOptions ?? this.globalOptions,
      commands: commands ?? this.commands,
      defaultCommand: defaultCommand ?? this.defaultCommand,
      helpFooter: helpFooter ?? this.helpFooter,
      helpTopics: helpTopics ?? this.helpTopics,
      requiredNatures: requiredNatures ?? this.requiredNatures,
      worksWithNatures: worksWithNatures ?? this.worksWithNatures,
      worksWithNatureNames: worksWithNatureNames ?? this.worksWithNatureNames,
      natureDeclarations: natureDeclarations ?? this.natureDeclarations,
      wiringFile: wiringFile ?? this.wiringFile,
      defaultIncludes: defaultIncludes ?? this.defaultIncludes,
      prefixlessCommands: prefixlessCommands ?? this.prefixlessCommands,
      strictCommandOptions: strictCommandOptions ?? this.strictCommandOptions,
      usageErrorExitCode: usageErrorExitCode ?? this.usageErrorExitCode,
      builtInHelpTopics: builtInHelpTopics ?? this.builtInHelpTopics,
    );
  }
}

/// Extension methods for manipulating command lists.
///
/// Provides fluent operations for building derived tool definitions
/// via [ToolDefinition.copyWith].
///
/// ```dart
/// final commands = baseTool.commands
///     .without({'dcli', 'findproject'})
///     .replacing('runner', myCustomRunner)
///     .plus([newCommand]);
/// ```
extension CommandListOps on List<CommandDefinition> {
  /// Return a new list with the named commands removed.
  List<CommandDefinition> without(Set<String> names) =>
      where((c) => !names.contains(c.name)).toList();

  /// Return a new list with the named command replaced (keeps position).
  ///
  /// If no command with [name] exists, the list is returned unchanged.
  List<CommandDefinition> replacing(
    String name,
    CommandDefinition replacement,
  ) => map((c) => c.name == name ? replacement : c).toList();

  /// Return a new list with [additions] appended.
  List<CommandDefinition> plus(List<CommandDefinition> additions) => [
    ...this,
    ...additions,
  ];
}
