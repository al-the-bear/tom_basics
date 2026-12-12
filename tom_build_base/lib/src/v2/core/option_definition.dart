/// Type of option value.
enum OptionType {
  /// Boolean flag (--verbose, --no-verbose).
  flag,

  /// Single value option (--config=path).
  option,

  /// Multiple value option, can be repeated (--exclude=a --exclude=b).
  multiOption,
}

/// Definition of a CLI option.
///
/// Used to declare options for tools and commands, enabling automatic
/// help generation, argument parsing, and shell completion.
class OptionDefinition {
  /// Option name (without dashes, e.g., 'verbose', 'config').
  final String name;

  /// Short abbreviation (single character, e.g., 'v', 'c').
  final String? abbr;

  /// Human-readable description for help text.
  final String description;

  /// Type of option (flag, option, multiOption).
  final OptionType type;

  /// Default value (as string, null if no default).
  final String? defaultValue;

  /// Allowed values (for validation and completion).
  final List<String>? allowedValues;

  /// Whether this option is mandatory.
  final bool mandatory;

  /// Whether flag can be negated (--no-X).
  final bool negatable;

  /// Value name for help text (e.g., 'path', 'pattern').
  final String? valueName;

  /// Whether this option is hidden from help.
  final bool hidden;

  /// For a multi-value option: whether a value is split at commas
  /// (`--x a,b` as `--x a --x b`), as `package:args`' `addMultiOption` does
  /// by default. Off by default here: a value holding a comma stays whole.
  final bool splitCommas;

  const OptionDefinition({
    required this.name,
    this.abbr,
    required this.description,
    this.type = OptionType.flag,
    this.defaultValue,
    this.allowedValues,
    this.mandatory = false,
    this.negatable = false,
    this.valueName,
    this.hidden = false,
    this.splitCommas = false,
  });

  /// Create a flag option.
  const OptionDefinition.flag({
    required this.name,
    this.abbr,
    required this.description,
    this.defaultValue,
    this.negatable = false,
    this.hidden = false,
  }) : type = OptionType.flag,
       allowedValues = null,
       mandatory = false,
       valueName = null,
       splitCommas = false;

  /// Create a single-value option.
  const OptionDefinition.option({
    required this.name,
    this.abbr,
    required this.description,
    this.defaultValue,
    this.allowedValues,
    this.mandatory = false,
    this.valueName,
    this.hidden = false,
  }) : type = OptionType.option,
       negatable = false,
       splitCommas = false;

  /// Create a multi-value option.
  const OptionDefinition.multi({
    required this.name,
    this.abbr,
    required this.description,
    this.allowedValues,
    this.mandatory = false,
    this.valueName,
    this.hidden = false,
    this.splitCommas = false,
  }) : type = OptionType.multiOption,
       defaultValue = null,
       negatable = false;

  /// Format for help text (e.g., '-v, --verbose').
  String get usage {
    final buf = StringBuffer();
    if (abbr != null) {
      buf.write('-$abbr, ');
    } else {
      buf.write('    ');
    }
    buf.write('--$name');
    if (type != OptionType.flag && valueName != null) {
      buf.write('=<$valueName>');
    }
    return buf.toString();
  }

  @override
  String toString() => 'OptionDefinition($name)';
}

// ============================================================================
// Standard option definitions used across tools
// ============================================================================

/// Standard options for project traversal.
const List<OptionDefinition> projectTraversalOptions = [
  OptionDefinition.option(
    name: 'jobs',
    description:
        'Projects run at once by a command whose projects are independent, '
        'such as :pubget (default: the CPU count, at most 8; 1 runs them '
        'one after another)',
    valueName: 'n',
  ),
  OptionDefinition.option(
    name: 'scan',
    abbr: 's',
    description:
        'Starting path for scan; several roots comma-separated (a,b), '
        'each visited, a project once',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'recursive',
    abbr: 'r',
    description:
        'Also scan inside projects for nested projects (e.g. test/ fixtures); '
        'folders without a pubspec.yaml are always scanned',
  ),
  OptionDefinition.flag(
    name: 'not-recursive',
    description: 'Do not recurse (overrides -r)',
  ),
  OptionDefinition.multi(
    name: 'recursion-exclude',
    description: 'Patterns to skip during descent',
    valueName: 'pattern',
  ),
  OptionDefinition.multi(
    name: 'project',
    abbr: 'p',
    description: 'Project names/IDs to include',
    valueName: 'pattern',
  ),
  OptionDefinition.multi(
    name: 'exclude-projects',
    description: 'Project names to exclude',
    valueName: 'name',
  ),
  OptionDefinition.multi(
    name: 'group',
    description:
        'Only projects of these groups (git repositories, buildkit_group.yaml '
        'directories)',
    valueName: 'name',
  ),
  OptionDefinition.multi(
    name: 'nature',
    description:
        'Only projects with one of these natures (dart_package, python, ... '
        'or a custom one of buildkit.yaml\'s natures:)',
    valueName: 'name',
  ),
  OptionDefinition.flag(
    name: 'allow-empty',
    description: 'Succeed even if a --project selector matches nothing',
  ),
  OptionDefinition.flag(
    name: 'build-order',
    abbr: 'b',
    description: 'Sort by dependency order (default)',
  ),
  OptionDefinition.flag(
    name: 'include-dev',
    description: 'Include dev_dependencies in build-order sorting',
  ),
  OptionDefinition.flag(
    name: 'exclude-dev',
    description:
        'Exclude dev_dependencies from build-order sorting (the default)',
  ),
  OptionDefinition.flag(
    name: 'no-skip',
    description: 'Ignore skip markers (`tom_skip.yaml`, `*_skip.yaml`)',
  ),
  OptionDefinition.flag(
    name: 'workspace-recursion',
    description:
        'Also run in the nested workspaces below the root (their own '
        'buildkit_master.yaml)',
  ),
];

/// Standard options for git traversal.
const List<OptionDefinition> gitTraversalOptions = [
  OptionDefinition.multi(
    name: 'modules',
    abbr: 'm',
    description:
        'Repositories to include: a repository ID, or a name or path '
        'matched as whole path segments',
    valueName: 'name',
  ),
  OptionDefinition.multi(
    name: 'skip-modules',
    description:
        'Repositories to exclude: a repository ID, or a name or path '
        'matched as whole path segments',
    valueName: 'name',
  ),
  OptionDefinition.flag(
    name: 'inner-first-git',
    abbr: 'i',
    description: 'Process inner repos (nested repositories) first',
  ),
  OptionDefinition.flag(
    name: 'outer-first-git',
    abbr: 'o',
    description: 'Process outer repos first',
  ),
  OptionDefinition.flag(
    name: 'top-repo',
    abbr: 'T',
    description: 'Find topmost git repo and use as root (requires -i or -o)',
  ),
  OptionDefinition.option(
    name: 'manifest',
    description:
        'The repos.yaml the repository set is built from (default: the one '
        'at or above the start folder)',
    valueName: 'file',
  ),
];

/// Common options for all tools.
const List<OptionDefinition> commonOptions = [
  OptionDefinition.multi(
    name: 'exclude',
    abbr: 'x',
    description: 'Path patterns to exclude',
    valueName: 'pattern',
  ),
  OptionDefinition.flag(
    name: 'include-test-projects',
    description: 'Include `zom_*` test projects',
  ),
  OptionDefinition.flag(
    name: 'test-projects-only',
    description: 'ONLY process `zom_*` test projects',
  ),
  OptionDefinition.option(
    name: 'root',
    abbr: 'R',
    description: 'Workspace root path (bare -R: the workspace root)',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'list',
    abbr: 'l',
    description:
        'List what would run (the projects, the commands of a '
        'multi-command tool) without running it',
  ),
  OptionDefinition.multi(
    name: 'modes',
    description: 'Active modes for mode-specific defines (e.g., DEV, CI)',
    valueName: 'mode',
  ),
  OptionDefinition.flag(
    name: 'verbose',
    abbr: 'v',
    description: 'Enable verbose output',
  ),
  OptionDefinition.flag(
    name: 'dry-run',
    abbr: 'n',
    description: 'Show what would be done without doing it',
  ),
  OptionDefinition.flag(
    name: 'help',
    abbr: 'h',
    description: 'Show help message',
  ),
  OptionDefinition.flag(
    name: 'version',
    abbr: 'V',
    description: 'Show version',
  ),
  OptionDefinition.flag(
    name: 'nested',
    description: 'Run in nested mode (skip traversal, single-project)',
  ),
  OptionDefinition.flag(
    name: 'dump-definitions',
    description:
        'Dump complete tool definition as YAML (tool info + all commands)',
  ),
  OptionDefinition.option(
    name: 'completion',
    description:
        'Print a shell completion script for the tool and exit '
        '(bash, zsh, or fish)',
    allowedValues: ['bash', 'zsh', 'fish'],
    valueName: 'shell',
  ),
];
