import 'option_definition.dart';

/// Git traversal order when both inner-first and outer-first are valid.
enum GitTraversalOrder {
  /// Submodules processed before parent repos.
  innerFirst,

  /// Parent repos processed before submodules.
  outerFirst,
}

/// Definition of a command within a multi-command tool.
///
/// Used to declare commands for tools like buildkit, enabling automatic
/// help generation, nature-based filtering, and traversal configuration.
class CommandDefinition {
  /// Command name (without : prefix, e.g., 'cleanup', 'compile').
  final String name;

  /// Human-readable description for help text.
  final String description;

  /// Alternative names for the command (e.g., 'ls' for 'list').
  final List<String> aliases;

  /// Command-specific options.
  final List<OptionDefinition> options;

  // Nature Requirements

  /// Folder MUST have ALL of these natures to run this command.
  /// null means command can run on any folder.
  final Set<Type>? requiredNatures;

  /// Natures this command can meaningfully work with.
  /// Used for documentation and filtering guidance.
  final Set<Type> worksWithNatures;

  /// Natures by name (declared natures, `buildkit.yaml` custom natures, or
  /// any name [natureNamesOf] gives) of which a folder must have one for the
  /// command to run there; empty: no restriction by name. With no
  /// [worksWithNatures] the command visits every folder ([FsFolder]) and
  /// runs only where one of these names holds.
  final Set<String> worksWithNatureNames;

  // Traversal Support

  /// Whether command supports project traversal (--project, --exclude-projects, etc.).
  final bool supportsProjectTraversal;

  /// Whether command supports git traversal (--modules, --skip-modules, etc.).
  /// When true, allows git traversal if user specifies -i or -o.
  /// When false, errors if user attempts git traversal.
  final bool supportsGitTraversal;

  /// Whether command requires git traversal mode.
  /// When true, errors if user doesn't specify -i or -o.
  final bool requiresGitTraversal;

  /// Default git traversal order when command supports git traversal.
  /// null means user must explicitly specify.
  final GitTraversalOrder? defaultGitOrder;

  /// Whether command supports per-command --project/--exclude filters.
  final bool supportsPerCommandFilter;

  // Execution

  /// Whether command requires workspace traversal to run.
  /// false for commands like --help, --version.
  final bool requiresTraversal;

  /// Usage examples for help text.
  final List<String> examples;

  /// Whether this command can run as a standalone binary.
  final bool canRunStandalone;

  /// Whether command is hidden from help.
  final bool hidden;

  /// Whether the command's projects are independent of each other (no
  /// build order, no shared state): ToolRunner then runs up to `--jobs`
  /// of them at once, each project's printed output kept together.
  final bool parallel;

  /// Whether the command's build order counts `dev_dependencies` too,
  /// wherever they make no cycle: a command whose step resolves them for
  /// each project (`:publish`, whose `pub publish --dry-run` resolves dev
  /// dependencies) needs a selected dev dependency handled first. Off by
  /// default: a dev dependency is not needed to build a package.
  final bool devDependencyOrder;

  /// Whether the command needs the tool's `required-environment` (the
  /// binaries, variables and folders it runs). False for a command that only
  /// reads the tree, such as a listing: a run made of such commands only is
  /// not stopped by a missing build environment.
  final bool needsEnvironment;

  /// The exit code an argument error of a run naming this command ends with
  /// (an option it does not declare, a malformed value), when it is not the
  /// tool's [ToolDefinition.usageErrorExitCode]; null: the tool's. A command
  /// that stands in for a script with its own convention sets it (the fleet
  /// skills refuse an unknown argument with 2).
  final int? usageExitCode;

  /// Text shown in the command's help after [description]: what it does
  /// step by step, its rules. Plain text, lines kept.
  final String? details;

  /// The command's exit codes and what each means, listed in its help.
  final Map<int, String>? exitCodes;

  /// The heading the command is listed under in the tool's help (`Fleet
  /// skills`); null lists it under Commands. Commands of one group are
  /// listed together, in the order of the tool's commands, after the
  /// ungrouped ones.
  final String? group;

  const CommandDefinition({
    required this.name,
    required this.description,
    this.aliases = const [],
    this.options = const [],
    this.requiredNatures,
    this.worksWithNatures = const {},
    this.worksWithNatureNames = const {},
    this.supportsProjectTraversal = true,
    this.supportsGitTraversal = false,
    this.requiresGitTraversal = false,
    this.defaultGitOrder,
    this.supportsPerCommandFilter = false,
    this.requiresTraversal = true,
    this.examples = const [],
    this.canRunStandalone = false,
    this.hidden = false,
    this.parallel = false,
    this.devDependencyOrder = false,
    this.needsEnvironment = true,
    this.usageExitCode,
    this.details,
    this.exitCodes,
    this.group,
  });

  /// Get all options including traversal options if supported.
  List<OptionDefinition> get allOptions {
    final result = <OptionDefinition>[...options];
    if (supportsProjectTraversal) {
      result.addAll(projectTraversalOptions);
    }
    if (supportsGitTraversal) {
      result.addAll(gitTraversalOptions);
    }
    return result;
  }

  /// Format for help text (e.g., ':cleanup, :clean').
  String get usage {
    final buf = StringBuffer(':$name');
    for (final alias in aliases) {
      buf.write(', :$alias');
    }
    return buf.toString();
  }

  @override
  String toString() => 'CommandDefinition($name)';
}
