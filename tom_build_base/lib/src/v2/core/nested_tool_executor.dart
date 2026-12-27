import 'binary_helpers.dart';
import 'cli_arg_parser.dart';
import 'command_executor.dart';
import 'console_markdown_zone.dart';
import 'tool_runner.dart';
import '../traversal/command_context.dart';

/// Executor that delegates to an external tool binary.
///
/// Created dynamically at startup from wiring configuration +
/// `--dump-definitions` output. When the host tool invokes a wired
/// command, this executor shells out to the nested tool with
/// appropriate flags.
///
/// ```dart
/// final executor = NestedToolExecutor(
///   binary: 'testkit',
///   hostCommandName: 'buildkittest',
///   nestedCommand: 'test',
/// );
///
/// // For standalone tools:
/// final astgenExec = NestedToolExecutor(
///   binary: 'astgen',
///   hostCommandName: 'astgen',
///   isStandalone: true,
/// );
/// ```
class NestedToolExecutor extends CommandExecutor {
  /// Name of the external binary (must be on PATH).
  final String binary;

  /// Command name in the external tool (e.g., 'test').
  /// Null for standalone tools.
  final String? nestedCommand;

  /// Whether this is a standalone (single-command) tool.
  final bool isStandalone;

  /// The host command name (may differ from nestedCommand due to renames).
  final String hostCommandName;

  /// Whether the nested tool implements a dry-run mode.
  ///
  /// Read from the nested tool's own `--dump-definitions` output during
  /// wiring. Defaults to false: forwarding `--dry-run` to a tool that ignores
  /// it is what makes a host dry run write for real, so an unknown capability
  /// is treated as "does not support it".
  final bool supportsDryRun;

  /// Whether the nested tool (or the nested command) declares `--force`.
  ///
  /// Read from the nested tool's `--dump-definitions` during wiring. A tool
  /// refuses an option it does not declare, so the host's `--force` goes
  /// only to one that does.
  final bool supportsForce;

  NestedToolExecutor({
    required this.binary,
    required this.hostCommandName,
    this.nestedCommand,
    this.isStandalone = false,
    this.supportsDryRun = false,
    this.supportsForce = false,
  });

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    // A dry run of a pipeline means "tell me what you would do". A nested tool
    // with no dry-run mode cannot answer that, and forwarding the flag would
    // make it do the work instead -- so report the step and skip it.
    if (args.dryRun && !supportsDryRun) {
      final label = isStandalone ? binary : '$binary :$nestedCommand';
      return ItemResult.success(
        path: context.path,
        name: context.name,
        commandName: hostCommandName,
        message: '[DRY RUN] would run $label',
      );
    }

    final cmdArgs = buildNestedArgs(
      hostArgs: args,
      hostCommandName: hostCommandName,
      nestedCommand: nestedCommand ?? '',
      isStandalone: isStandalone,
      nestedSupportsDryRun: supportsDryRun,
      nestedSupportsForce: supportsForce,
    );
    if (args.verbose) {
      for (final line in invocationLines(hostArgs: args, nestedArgs: cmdArgs)) {
        print(line);
      }
    }

    // Stream the nested tool's stdout/stderr live, so its own output (progress,
    // `--show-cache-status` reports, warnings) reaches the user as it happens.
    // This matches how the pipeline path runs nested tools
    // (`ToolPipelineExecutor._runToolCommand` → `runBinaryStreaming`); the
    // traversal path used to capture-and-conditionally-echo, which silently
    // swallowed nested output on quiet successful runs and made nested options
    // look like no-ops. Failure is determined by the child's exit code.
    final exitCode = await runBinaryStreaming(
      binary,
      cmdArgs,
      context.path,
      environment: {nestedHostDirVariable: args.invocationDirectory()},
    );

    if (exitCode == 0) {
      return ItemResult.success(path: context.path, name: context.name);
    } else {
      final resolved = resolveBinary(binary);
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: '$resolved exited with code $exitCode',
      );
    }
  }

  /// What `--verbose` prints before the nested tool runs: the invocation,
  /// `[nested] <binary> <arguments>` (the arguments as [buildNestedArgs] made
  /// them, written literally), and for each host option the nested tool does
  /// not declare and so does not get, a line such as
  /// `--force not forwarded: <tool> does not declare it`. Which options reach
  /// a nested tool is otherwise visible only from their effect.
  List<String> invocationLines({
    required CliArgs hostArgs,
    required List<String> nestedArgs,
  }) {
    final tool = binary.split(RegExp(r'[/\\]')).last;
    return [
      '[nested] ${consoleLiteral([binary, ...nestedArgs].map(_shellWord).join(' '))}',
      if (hostArgs.force && !supportsForce)
        '--force not forwarded: ${consoleLiteral(tool)} does not declare it',
    ];
  }

  /// [word] as a shell would need it: quoted when it is empty or holds a
  /// space or a quote, so the printed line can be run as it stands.
  static String _shellWord(String word) {
    if (word.isNotEmpty && !word.contains(RegExp('[\\s\'"]'))) return word;
    return "'${word.replaceAll("'", "'\\''")}'";
  }

  /// Build CLI args for the nested tool invocation.
  ///
  /// Forwards:
  /// - `--nested` (always)
  /// - `--verbose` when given, `--dry-run` only when the nested tool declares
  ///   a dry-run mode, `--force` only when it declares `--force` (a tool
  ///   refuses an option it does not declare)
  /// - The nested command name (for multi-command tools)
  /// - Command-specific options from the host invocation
  ///
  /// - The command's positional arguments, after its options
  ///
  /// Does NOT forward:
  /// - Traversal options (`-s`, `-r`, `-R`, etc.)
  /// - Host-specific global options (`--list`, `--workspace-recursion`)
  static List<String> buildNestedArgs({
    required CliArgs hostArgs,
    required String hostCommandName,
    required String nestedCommand,
    required bool isStandalone,
    bool nestedSupportsDryRun = false,
    bool nestedSupportsForce = false,
  }) {
    final args = <String>['--nested'];

    // Forward behavioral globals. `--dry-run` goes only to a tool that
    // implements it; the nested tool would otherwise refuse the flag (or,
    // before that refusal existed, silently do the work).
    if (hostArgs.verbose) args.add('--verbose');
    if (hostArgs.dryRun && nestedSupportsDryRun) args.add('--dry-run');
    // `--force` goes to a nested tool that declares it, as its own (d4rtgen
    // rewrites generated files whose code is unchanged). The command's own
    // `--force`, below, is not given twice.
    final perCmdForce =
        hostArgs.commandArgs[hostCommandName]?.options['force'] == true;
    if (hostArgs.force && nestedSupportsForce && !perCmdForce) {
      args.add('--force');
    }

    // For multi-command tools, add the nested command
    if (!isStandalone) {
      args.add(':$nestedCommand');
    }

    // Forward command-specific options
    final perCmd = hostArgs.commandArgs[hostCommandName];
    if (perCmd != null) {
      for (final entry in perCmd.options.entries) {
        final name = entry.key;
        final value = entry.value;
        if (value == true) {
          args.add('--$name');
        } else if (value == false) {
          // Skip false flags
          continue;
        } else if (value is String && value.isNotEmpty) {
          args.addAll(['--$name', value]);
        } else if (value is List) {
          for (final v in value) {
            args.addAll(['--$name', v.toString()]);
          }
        }
      }
      // The command's positionals (`:export translations/out`) after its
      // options; a relative path among them is the nested tool's to resolve
      // against the host's start folder (nestedHostDirVariable).
      args.addAll(perCmd.positionalArgs);
    }

    return args;
  }

  @override
  String toString() =>
      'NestedToolExecutor($binary'
      '${isStandalone ? ', standalone' : ', :$nestedCommand'}'
      ' → host :$hostCommandName)';
}
