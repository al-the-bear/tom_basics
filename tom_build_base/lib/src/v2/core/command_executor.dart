import 'dart:io';

import '../../console_encoding.dart';
import 'cli_arg_parser.dart';
import 'pub_cache_integrity.dart';
import 'tool_runner.dart';
import '../traversal/command_context.dart';

/// The result of [CommandExecutor.executeWithoutTraversal]'s default
/// implementation: one instance of its own, so it is told apart from a
/// success an executor returns itself.
// ignore: prefer_const_constructors
final ToolResult _noRunWithoutTraversal = ToolResult.success();

/// Whether [result] is what [CommandExecutor.executeWithoutTraversal] returns
/// when the executor does not implement it: the executor has no run of its
/// own without traversal.
bool hasNoRunWithoutTraversal(ToolResult result) =>
    identical(result, _noRunWithoutTraversal);

/// Base class for command executors.
///
/// Implement this to create custom command logic that integrates
/// with the ToolRunner traversal system.
abstract class CommandExecutor {
  /// Execute command on a single folder.
  ///
  /// Called by ToolRunner for each folder during traversal.
  /// Returns an [ItemResult] describing the outcome.
  Future<ItemResult> execute(CommandContext context, CliArgs args);

  /// Execute command without traversal.
  ///
  /// Called for commands that don't require folder traversal
  /// (e.g., --help, --version, or commands that operate globally).
  /// The default implementation does nothing and succeeds; its result is
  /// one [hasNoRunWithoutTraversal] recognises, so a single-command tool that
  /// visits no projects runs [execute] on the current directory instead.
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    return _noRunWithoutTraversal;
  }

  /// Whether this executor has its own `--list` mode ([CliArgs.listOnly]):
  /// it then lists what it would work on, writes nothing and runs no
  /// process. ToolRunner calls such an executor under `--list`; every other
  /// executor is replaced by a stand-in that names the project and runs
  /// nothing, so `--list` never runs a command.
  bool get handlesListMode => false;

  /// Whether this executor has work in [context]'s project. A project it
  /// has none in is passed over quietly, as one without the command's
  /// natures is: no header, no result line, nothing in the summary. The
  /// default is true; an executor that decides by the project's
  /// configuration (a generator without its section) overrides it, and
  /// still answers true where the user named the project, so that its
  /// [execute] can say why it skips it.
  bool appliesTo(CommandContext context, CliArgs args) => true;

  /// Called once after the traversal of this executor's command, with the
  /// results [execute] returned for the projects it visited, in visit order.
  /// An executor that sums up over projects (a report table, a total) writes
  /// that here; per-project output stays in [execute].
  ///
  /// A returned [ItemResult] joins the run's results, so a failure (e.g. a
  /// report file that could not be written) fails the run; null adds nothing.
  /// Not called under `--list`, where the executor does not run.
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async => null;

  /// A failure [ItemResult] when [context]'s project locks packages the pub
  /// cache cannot supply, or null when it can supply them all.
  ///
  /// A locked package missing from the cache is not a resolution error — the
  /// lock is satisfiable, so `dart pub get` reports success — and the work
  /// fails much later wearing someone else's face: `Undefined name` at every
  /// use site, or `Bad state: Generating AOT kernel dill failed!` from inside
  /// the AOT compiler. One stat per dependency names the package instead.
  ///
  /// This is opt-in BY DESIGN and is not called from ToolRunner. Most commands
  /// read no package sources and would pay the sweep for nothing, and a check
  /// that fires everywhere is a check that gets muted. Executors whose work
  /// actually consumes resolved packages call it themselves, once they know
  /// they have work to do:
  ///
  /// ```dart
  /// final preflight = pubCachePreflight(context);
  /// if (preflight != null) return preflight;
  /// ```
  ItemResult? pubCachePreflight(
    CommandContext context, {
    String? pubCachePath,
  }) {
    final report = PubCacheIntegrity.preflight(
      projectPath: context.path,
      pubCachePath: pubCachePath,
    );
    if (report == null) return null;
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: report,
    );
  }
}

/// Callback-based command executor.
///
/// Convenient way to create executors from function callbacks
/// without creating a full class.
class CallbackExecutor extends CommandExecutor {
  /// Callback executed for each folder.
  final Future<ItemResult> Function(CommandContext context, CliArgs args)
  onExecute;

  /// Callback for non-traversal execution.
  final Future<ToolResult> Function(CliArgs args)? onExecuteWithoutTraversal;

  CallbackExecutor({required this.onExecute, this.onExecuteWithoutTraversal});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) {
    return onExecute(context, args);
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) {
    if (onExecuteWithoutTraversal != null) {
      return onExecuteWithoutTraversal!(args);
    }
    return super.executeWithoutTraversal(args);
  }
}

/// Synchronous callback-based executor.
///
/// For simple commands that don't need async operations.
class SyncExecutor extends CommandExecutor {
  /// Synchronous callback.
  final ItemResult Function(CommandContext context, CliArgs args) onExecute;

  SyncExecutor({required this.onExecute});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return onExecute(context, args);
  }
}

/// No-op executor that just lists folders.
///
/// Useful for --list mode or debugging traversal.
class ListExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: 'Listed',
    );
  }
}

/// Executor that runs a shell command in each folder.
class ShellExecutor extends CommandExecutor {
  /// Shell command to execute.
  final String shellCommand;

  /// Whether to print command output.
  final bool printOutput;

  /// Working directory override (null = use context.path).
  final String? workingDirectory;

  ShellExecutor({
    required this.shellCommand,
    this.printOutput = true,
    this.workingDirectory,
  });

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    try {
      final dir = workingDirectory ?? context.path;
      // Capture raw bytes and decode as UTF-8 ourselves so non-ASCII output is
      // not mangled by the host's locale code page. See [decodeProcessOutput].
      final result = await Process.run(
        'sh',
        ['-c', shellCommand],
        workingDirectory: dir,
        stdoutEncoding: null,
        stderrEncoding: null,
      );

      if (result.exitCode != 0) {
        return ItemResult.failure(
          path: context.path,
          name: context.name,
          error: decodeProcessOutput(result.stderr),
        );
      }

      return ItemResult.success(
        path: context.path,
        name: context.name,
        message: printOutput ? decodeProcessOutput(result.stdout) : null,
      );
    } catch (e) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: e.toString(),
      );
    }
  }
}

/// Executor that invokes a Dart function for each project.
class DartExecutor extends CommandExecutor {
  /// Dart function to execute.
  final Future<bool> Function(CommandContext context) dartFunction;

  /// Success message generator.
  final String Function(CommandContext context)? successMessage;

  DartExecutor({required this.dartFunction, this.successMessage});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    try {
      final success = await dartFunction(context);
      if (success) {
        return ItemResult.success(
          path: context.path,
          name: context.name,
          message: successMessage?.call(context),
        );
      } else {
        return ItemResult.failure(
          path: context.path,
          name: context.name,
          error: 'Dart function returned false',
        );
      }
    } catch (e) {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: e.toString(),
      );
    }
  }
}
