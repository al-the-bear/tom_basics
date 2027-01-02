/// Buildkit v2 command executors.
///
/// All buildkit commands are implemented as native v2 [CommandExecutor]s.
/// Project/git traversal is handled by the v2 ToolRunner framework based
/// on each command's [CommandDefinition.requiresTraversal] flag.
///
/// - Traversal executors implement [execute] (called per folder).
/// - Non-traversal executors implement [executeWithoutTraversal].
library;

import 'dart:io';

import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show
        ConfigEditOp,
        HttpPubDevIndex,
        LockRepairOutcome,
        LockRepairReport,
        LockRepairRunner,
        PubDevIndex,
        repairLocks;
import 'package:tom_build_base/tom_build_base.dart';

import '../builtin_commands.dart';
import 'executors/project_action_executor.dart';
import 'executors/apidoc_executor.dart';
import 'executors/apireference_executor.dart';
import 'executors/apisummary_executor.dart';
import 'executors/boundaries_executor.dart';
import 'executors/bundle_native_executor.dart';
import 'executors/doccheck_executor.dart';
import 'executors/config_schemas_executor.dart';
import 'executors/check_executor.dart';
import 'executors/locks_executor.dart';
import 'workspace_commands/doc_index.dart';
import 'workspace_commands/diskcare/diskcare.dart';
import 'workspace_commands/doctor.dart';
import 'workspace_commands/licenses.dart';
import 'workspace_commands/publish/publish_executor.dart';
import 'executors/model_executor.dart';
import 'executors/package_release_executors.dart';
import 'executors/profile_executors.dart';
import 'executors/regenerate_executor.dart';
import 'executors/tool_executor.dart';
import 'executors/md_links_executor.dart';
import 'executors/mdformat_executor.dart';
import 'executors/script_executor.dart';
import 'executors/stats_executor.dart';
import 'executors/docsite_executor.dart';
import 'executors/buildsorter_executor.dart';
import 'executors/bumppubspec_executor.dart';
import 'executors/bumpversion_executor.dart';
import 'executors/cleanup_executor.dart';
import 'executors/compiler_executor.dart';
import 'executors/dependencies_executor.dart';
import 'executors/execute_executor.dart';
import 'executors/git_executors.dart';
import 'ws/ws_push.dart';
import 'binaries/binaries_executors.dart';
import 'skill/skill_dirty_scan.dart';
import 'skill/skill_fleet_executors.dart';
import 'skill/skill_reconcile_code.dart';
import 'merge_drivers/merge_drivers_commands.dart' show mergeDriverExecutors;
import 'skill/skill_status.dart';
import 'ws/ws_install_command.dart' show WsInstallExecutor;
import 'skill/dirty/dirty_commands.dart' show dirtySkillExecutors;
import 'skill/stash/stash_commands.dart' show stashSkillExecutors;
import 'skill/fleet_status/fleet_status_commands.dart'
    show fleetStatusSkillExecutors;
import 'skill/fleet_run/fleet_run_commands.dart' show fleetRunSkillExecutors;
import 'skill/code/code_commands.dart' show codeSkillExecutors;
import 'skill/ai/ai_commands.dart' show aiSkillExecutors;
import 'skill/misc/misc_commands.dart' show miscSkillExecutors;
import 'ws/ws_repo_cleanup.dart';
import 'ws/ws_update.dart';
import 'executors/findproject_executor.dart';
import '../wssetup/wssetup_tool.dart' show WssetupExecutor;
import 'executors/publisher_executor.dart';
import 'executors/runner_executor.dart';
import 'executors/projects_executor.dart';
import 'executors/status_executor.dart';
import 'executors/unreferenced_executor.dart';
import 'executors/versioner_executor.dart';
import 'incremental/step_inputs.dart';
import 'pub_get_runner.dart';

// =============================================================================
// Pub Command Executors
// =============================================================================

/// Executor for :pubget - runs `dart pub get` or `flutter pub get` per project.
///
/// Uses framework traversal to work on each project individually.
/// Detects Flutter projects and uses appropriate command.
class PubGetExecutor extends CommandExecutor {
  /// [index] and [runner] are the lock repair's (tests hand stubs); default
  /// pub.dev with the day cache, and pub itself.
  PubGetExecutor({this.index, LockRepairRunner? runner})
    : _runner = runner ?? _runLockRepair;

  /// Where the published versions come from; default pub.dev.
  final PubDevIndex? index;
  final LockRepairRunner _runner;

  /// The repair's counts over the run, for the summary line.
  int _moved = 0, _held = 0, _failed = 0, _repaired = 0;
  String? _notMeasured;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final projectPath = context.path;

    // Detect if this is a Flutter project
    final isFlutter = context.hasNature<FlutterProjectFolder>();
    final executable = isFlutter ? 'flutter' : 'dart';

    if (!_lockRepairOff(args)) await _repairLock(projectPath, args.dryRun);

    if (args.dryRun) {
      print(
        '  [DRY RUN] $executable pub get in ${consoleLiteral(context.name)}',
      );
      return ItemResult.success(
        path: projectPath,
        name: context.name,
        message: 'dry-run',
      );
    }

    if (args.verbose) {
      print('  Running: $executable pub get');
      print('  Working directory: ${consoleLiteral(context.name)}');
    }

    return _pubGetItem(
      context,
      executable,
      enforceLockfile: [
        'pubget',
        'pubgetall',
      ].any((c) => args.optionsFor(c)['enforce-lockfile'] == true),
      upgradeUntracked: [
        'pubget',
        'pubgetall',
      ].any((c) => args.optionsFor(c)['upgrade-untracked'] == true),
    );
  }

  static bool _lockRepairOff(CliArgs args) => [
    'pubget',
    'pubgetall',
  ].any((c) => args.optionsFor(c)['no-lock-repair'] == true);

  /// The pre-step: the targeted repair of the project's library lock
  /// (tom_aibuild_base `repairLocks`; a tracked lock is left alone), one
  /// line per moved, held or failed package.
  Future<void> _repairLock(String projectPath, bool dryRun) async {
    if (_notMeasured != null) return;
    final LockRepairReport report = await repairLocks(
      packages: [projectPath],
      index: index ?? HttpPubDevIndex(),
      runner: _runner,
      dryRun: dryRun,
    );
    if (report.notMeasured != null) {
      _notMeasured = report.notMeasured;
      return;
    }
    for (final r in report.results) {
      _repaired++;
      switch (r.outcome) {
        case LockRepairOutcome.moved:
          _moved++;
          print('  locks: moved ${r.moved.join(', ')}');
        case LockRepairOutcome.wouldMove:
          _moved++;
          print('  [DRY RUN] locks: ${r.command.join(' ')} (${r.reason})');
        case LockRepairOutcome.held:
          _held++;
          print('  locks: held ${r.held.join('; ')}');
        case LockRepairOutcome.failed:
          _failed++;
          print('  locks: `${r.command.join(' ')}` failed: ${r.detail}');
        case LockRepairOutcome.unchanged:
          break;
      }
    }
  }

  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    if (_lockRepairOff(args)) return null;
    if (_notMeasured != null) {
      print('locks: not measured ($_notMeasured); nothing repaired');
    } else if (_repaired > 0 || results.isNotEmpty) {
      final failed = _failed > 0 ? ', $_failed failed' : '';
      print(
        args.dryRun
            ? 'locks: $_moved to move, $_held held$failed (dry run)'
            : 'locks: $_moved moved, $_held held$failed',
      );
    }
    // The executor may serve another run in this process.
    _moved = _held = _failed = _repaired = 0;
    _notMeasured = null;
    return null;
  }
}

/// Runs a pub command for the lock repair; on Windows through the shell.
Future<(int, String)> _runLockRepair(List<String> command, String cwd) async {
  try {
    final r = await Process.run(
      command.first,
      command.sublist(1),
      workingDirectory: cwd,
      runInShell: Platform.isWindows,
    );
    return (r.exitCode, '${r.stderr}\n${r.stdout}');
  } on ProcessException catch (e) {
    return (127, e.message);
  }
}

/// Executor for :pubgetall - alias for :pubget with full recursive.
///
/// Deprecated: Use `:pubget` which now defaults to recursive.
/// Kept for backwards compatibility.
class PubGetAllExecutor extends PubGetExecutor {}

/// Executor for :pubupdate - runs `dart pub upgrade` or `flutter pub upgrade` per project.
///
/// Uses framework traversal to work on each project individually.
/// Detects Flutter projects and uses appropriate command.
class PubUpdateExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final projectPath = context.path;

    // Detect if this is a Flutter project
    final isFlutter = context.hasNature<FlutterProjectFolder>();
    final executable = isFlutter ? 'flutter' : 'dart';

    if (args.dryRun) {
      print(
        '  [DRY RUN] $executable pub upgrade in ${consoleLiteral(context.name)}',
      );
      return ItemResult.success(
        path: projectPath,
        name: context.name,
        message: 'dry-run',
      );
    }

    if (args.verbose) {
      print('  Running: $executable pub upgrade');
      print('  Working directory: ${consoleLiteral(context.name)}');
    }

    // Printed, not streamed: under --jobs the projects run at once, and
    // ToolRunner keeps each project's printed output together.
    final run = await ProcessRunner.run(
      executable,
      ['pub', 'upgrade'],
      workingDirectory: projectPath,
      runInShell: Platform.isWindows,
    );
    _printProcessOutput(run.stdout, run.stderr);
    final exitCode = run.exitCode;

    if (exitCode != 0) {
      return ItemResult.failure(
        path: projectPath,
        name: context.name,
        error: '$executable pub upgrade failed (exit $exitCode)',
      );
    }

    return ItemResult.success(
      path: projectPath,
      name: context.name,
      message: 'pub upgrade OK',
    );
  }
}

/// Executor for :pubupdateall - alias for :pubupdate with full recursive.
///
/// Deprecated: Use `:pubupdate` which now defaults to recursive.
/// Kept for backwards compatibility.
class PubUpdateAllExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    // Delegate to same logic as PubUpdateExecutor
    final projectPath = context.path;
    final isFlutter = context.hasNature<FlutterProjectFolder>();
    final executable = isFlutter ? 'flutter' : 'dart';

    if (args.dryRun) {
      print(
        '  [DRY RUN] $executable pub upgrade in ${consoleLiteral(context.name)}',
      );
      return ItemResult.success(
        path: projectPath,
        name: context.name,
        message: 'dry-run',
      );
    }

    if (args.verbose) {
      print('  Running: $executable pub upgrade');
      print('  Working directory: ${consoleLiteral(context.name)}');
    }

    // Printed, not streamed: under --jobs the projects run at once, and
    // ToolRunner keeps each project's printed output together.
    final run = await ProcessRunner.run(
      executable,
      ['pub', 'upgrade'],
      workingDirectory: projectPath,
      runInShell: Platform.isWindows,
    );
    _printProcessOutput(run.stdout, run.stderr);
    final exitCode = run.exitCode;

    if (exitCode != 0) {
      return ItemResult.failure(
        path: projectPath,
        name: context.name,
        error: '$executable pub upgrade failed (exit $exitCode)',
      );
    }

    return ItemResult.success(
      path: projectPath,
      name: context.name,
      message: 'pub upgrade OK',
    );
  }
}

// =============================================================================
// Other Executors
// =============================================================================

/// Executor for :dcli command: the script runs in the buildkit process on
/// the embedded D4rt interpreter ([BuiltinCommands.runDcli]).
class DcliExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: 'dcli uses executeWithoutTraversal',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    if (args.positionalArgs.isEmpty) {
      return const ToolResult.failure('Missing dcli script or expression');
    }

    final dcliArgs = <String>[];

    // In either position: `buildkit :dcli --init-source x` (the documented
    // form) puts it in the command's options, not in extraOptions.
    final options = args.optionsFor('dcli');
    final initSource = options['init-source'];
    if (initSource is String) {
      dcliArgs.addAll(['-init-source', initSource]);
    }
    if (options['no-init-source'] == true) {
      dcliArgs.add('-no-init-source');
    }
    dcliArgs.addAll(args.positionalArgs);

    if (args.dryRun) {
      print('[DRY RUN] Would run: dcli ${dcliArgs.join(' ')}');
      return const ToolResult.success();
    }

    // In this process, on the embedded D4rt interpreter (DP-part-d4rt-2),
    // in the folder buildkit runs in.
    final here = Directory.current.path;
    final ok = await BuiltinCommands(
      projectPath: here,
      rootPath: findWorkspaceRootOrNull(here) ?? here,
      verbose: args.verbose,
      dryRun: false,
    ).runDcli(dcliArgs, command: true);
    return ok
        ? const ToolResult.success()
        : const ToolResult.failure('dcli script failed');
  }
}

// =============================================================================
// Factory Function
// =============================================================================

/// Create all buildkit executors.
///
/// All tool commands use native v2 executors. Git executors are defined
/// in `git_executors.dart`. Project tool executors are in individual files
/// under `executors/`.
///
Map<String, CommandExecutor> createBuildkitExecutors() {
  return {
    // Build tools
    'build': ProjectActionExecutor(ProjectAction.build),
    'clean': ProjectActionExecutor(ProjectAction.clean),
    'versioner': IncrementalStep(VersionerExecutor()),
    'bumpversion': BumpVersionExecutor(),
    'bumppubspec': BumpPubspecExecutor(),
    'compiler': IncrementalStep(CompilerExecutor()),
    'runner': IncrementalStep(RunnerExecutor()),
    'cleanup': CleanupExecutor(),
    'dependencies': DependenciesExecutor(),
    'boundaries': BoundariesExecutor(),
    'apidoc': ApidocExecutor(),
    'apisummary': ApisummaryExecutor(),
    'apireference': ApireferenceExecutor(),
    'doccheck': DoccheckExecutor(),
    'mdformat': MdformatExecutor(),
    mdLinksCommandName: MdLinksExecutor(),
    mdRelinkCommandName: MdRelinkExecutor(),
    configSchemasCommandName: ConfigSchemasExecutor(),
    statsCommandName: StatsExecutor(),
    checkCommandName: CheckExecutor(),
    locksCommandName: LocksExecutor(),
    publishCommandName: PublishExecutor(),
    docIndexCommandName: DocIndexExecutor(),
    licensesCommandName: LicensesExecutor(),
    doctorCommandName: DoctorExecutor(),
    diskcareCommandName: DiskcareExecutor(),
    modelCommandName: ModelExecutor(),
    toolCommandName: ToolExecutor(),
    scriptCommandName: ScriptExecutor(),
    regenerateCommandName: RegenerateExecutor(),
    runCommandName: RunExecutor(),
    benchCommandName: BenchExecutor(),
    pipelineCommandName: PipelineExecutor(),
    packageCommandName: PackageExecutor(),
    bundleNativeCommandName: BundleNativeExecutor(),
    releaseCommandName: ReleaseExecutor(),
    configSetCommandName: ConfigEditExecutor(ConfigEditOp.set),
    configAddCommandName: ConfigEditExecutor(ConfigEditOp.add),
    configRemoveCommandName: ConfigEditExecutor(ConfigEditOp.remove),
    'docsite': DocsiteExecutor(),
    'publisher': PublisherExecutor(),
    'projects': ProjectsExecutor(),
    'status': StatusExecutor(),
    'buildsorter': BuildSorterExecutor(),
    'unreferenced': UnreferencedExecutor(),
    'execute': ExecuteExecutor(),

    // Pub commands (have their own non-ToolBase API)
    'pubget': PubGetExecutor(),
    'pubgetall': PubGetAllExecutor(),
    'pubupdate': PubUpdateExecutor(),
    'pubupdateall': PubUpdateAllExecutor(),

    // Git tools
    'git': GitPassthroughExecutor(),
    'gitstatus': GitStatusExecutor(),
    'gitcommit': GitCommitExecutor(),
    'gitpush': GitPushExecutor(),
    'ws-push': WsPushExecutor(),
    'ws-update': WsUpdateExecutor(),
    'ws-repo-cleanup': WsRepoCleanupExecutor(),
    'ws-install': WsInstallExecutor(),
    'skill-reconcile-code': SkillReconcileExecutor(),
    'skill-status': SkillStatusExecutor(),
    'skill-dirty-scan': SkillDirtyScanExecutor(),
    'skill-build-binaries': SkillBuildBinariesExecutor(all: false),
    'skill-build-all-binaries': SkillBuildBinariesExecutor(all: true),
    'skill-build-core-binaries': SkillBuildBinariesExecutor(
      all: false,
      core: true,
    ),
    'skill-push-binaries': SkillPushBinariesExecutor(),
    'skill-repos': SkillReposExecutor(),
    'skill-workspaces': SkillWorkspacesExecutor(),
    'skill-setup-workspace': SkillSetupWorkspaceExecutor(),
    ...mergeDriverExecutors(),
    ...dirtySkillExecutors(),
    ...stashSkillExecutors(),
    ...fleetStatusSkillExecutors(),
    ...fleetRunSkillExecutors(),
    ...codeSkillExecutors(),
    ...aiSkillExecutors(),
    ...miscSkillExecutors(),
    'gitpull': GitPullExecutor(),
    'gitbranch': GitBranchExecutor(),
    'gittag': GitTagExecutor(),
    'gitcheckout': GitCheckoutExecutor(),
    'gitreset': GitResetExecutor(),
    'gitclean': GitCleanExecutor(),
    'gitsync': GitSyncExecutor(),
    'gitprune': GitPruneExecutor(),
    'gitstash': GitStashExecutor(),
    'gitunstash': GitUnstashExecutor(),
    'gitcompare': GitCompareExecutor(),
    'gitmerge': GitMergeExecutor(),
    'gitsquash': GitSquashExecutor(),
    'gitrebase': GitRebaseExecutor(),

    // Other
    'findproject': FindProjectExecutor(),
    'wssetup': WssetupExecutor(),
    'dcli': DcliExecutor(),
  };
}

/// Prints a finished process's output, stdout then stderr, without the
/// trailing blank line.
/// `pub get` in [context]'s project through [runPubGet] (which retries once
/// with `pub upgrade` for a stale git ref in an untracked lock), as an item
/// result.
Future<ItemResult> _pubGetItem(
  CommandContext context,
  String executable, {
  bool enforceLockfile = false,
  bool upgradeUntracked = false,
}) async {
  final outcome = await runPubGet(
    context.path,
    executable,
    enforceLockfile: enforceLockfile,
    upgradeUntracked: upgradeUntracked,
  );
  if (outcome.exitCode != 0) {
    final command = outcome.upgraded.isEmpty ? 'pub get' : 'pub upgrade';
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: '$executable $command failed (exit ${outcome.exitCode})',
    );
  }
  return ItemResult.success(
    path: context.path,
    name: context.name,
    message: outcome.upgraded.isEmpty
        ? 'pub get OK'
        : outcome.upgraded.first == '*'
        ? 'pub upgrade OK (the lock is not tracked)'
        : 'pub get OK after pub upgrade ${outcome.upgraded.join(' ')}',
  );
}

void _printProcessOutput(String out, String err) {
  for (final text in [out, err]) {
    final trimmed = text.trimRight();
    if (trimmed.isNotEmpty) print(trimmed);
  }
}
