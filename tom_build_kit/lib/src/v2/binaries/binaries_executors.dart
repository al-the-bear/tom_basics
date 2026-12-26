/// The executors of `:skill-build-binaries`, `:skill-build-all-binaries` and
/// `:skill-push-binaries`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../platform_utils.dart';
import '../skill/ai/ai_paths.dart';
import '../skill/code/code_commands.dart' show SkillCodeExecutor;
import '../skill/code/skill_git.dart';
import 'binaries_build.dart';
import 'binaries_push.dart';
import 'release_set.dart';

String _json(RunReport report, String key, Map<String, Object?> data) =>
    const JsonEncoder.withIndent('  ').convert({...report.toJson(), key: data});

ToolResult _result(String command, int code) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure('$command: exit $code', exitCode: code);

/// `:skill-build-binaries` ([all] false), `:skill-build-all-binaries` and
/// `:skill-build-core-binaries` ([core]).
class SkillBuildBinariesExecutor extends CommandExecutor {
  SkillBuildBinariesExecutor({
    required this.all,
    this.core = false,
    this.out,
    this.now,
    this.buildkit,
    this.compileSelf,
    this.progress,
    this.platform,
    this.generatorVersionOf,
    this.sdkVersions,
  });

  final bool all;

  /// The host's SDK versions (tests: a fake).
  final BinSdkProbe? sdkVersions;

  /// Only the core binaries ([binCoreBinaries]).
  final bool core;
  final StringSink? out;
  final DateTime? now;
  final BinBuildkitRunner? buildkit;
  final BinSelfCompiler? compileSelf;
  final StringSink? progress;
  final String? platform;

  /// What a generator binary answers to `--version` (tests).
  final String Function(String binary)? generatorVersionOf;

  String get _name => all
      ? 'skill-build-all-binaries'
      : core
      ? 'skill-build-core-binaries'
      : 'skill-build-binaries';

  /// `--list` prints the release set.
  @override
  bool get handlesListMode => true;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':$_name runs over the whole workspace, without the traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final opts = args.optionsFor(_name);
    final json = opts['json'] == true;
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = releaseWorkspaceRoot(start);
    if (root == null) {
      sink.writeln('Error: no buildkit_master.yaml at or above $start.');
      return ToolResult.failure(
        'no workspace',
        exitCode: ReportExitCode.refused,
      );
    }
    final set = ReleaseSet.load(root);
    final plat = platform ?? PlatformUtils.getCurrentPlatform();
    if (args.listOnly) {
      sink.writeln(
        json
            ? const JsonEncoder.withIndent('  ').convert({
                'root': root,
                'platform': plat,
                'binaries': [for (final b in set.binaries) b.toJson()],
                'onPlatform': [for (final b in set.forPlatform(plat)) b.name],
                'problems': set.problems,
              })
            : binListText(set, plat),
      );
      return set.problems.isEmpty
          ? const ToolResult.success()
          : ToolResult.failure('release set', exitCode: ReportExitCode.refused);
    }
    final run = SkillBinariesBuild(
      set: set,
      binaries: binTomBinaries(root, given: opts['binaries'] as String?),
      all: all,
      core: core,
      asCommitted: opts['as-committed'] == true,
      platform: plat,
      dryRun: args.dryRun,
      now: now,
      buildkit: buildkit,
      compileSelf: compileSelf,
      progress: progress,
      generatorVersionOf: generatorVersionOf,
      sdkVersions: sdkVersions,
    );
    await run.run();
    sink.writeln(
      json
          ? _json(run.report, 'build', run.toJson())
          : [
              run.report.renderText(verbose: args.verbose),
              if (args.dryRun) ...[
                'Would run:',
                for (final c in run.planned) '  $c',
              ],
            ].join('\n'),
    );
    return _result(':$_name', run.report.exitCode);
  }
}

/// `:skill-push-binaries`: without `--json` the skill `tom_push_binaries`
/// itself ([SkillPushBinaries]: its log lines, its exit codes 0 / 1 / 2);
/// with `--json` the run report of [SkillPushBinariesRun].
class SkillPushBinariesExecutor extends SkillCodeExecutor {
  SkillPushBinariesExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    this.now,
    this.gitEnvironment,
    this.sleep,
  });

  final DateTime? now;

  /// The environment git runs with when [environment] is not given (tests).
  final Map<String, String>? gitEnvironment;

  /// The wait between two tries of a rebase that cannot start (tests).
  final SkillPushSleep? sleep;

  @override
  String get command => 'skill-push-binaries';

  @override
  String get skill => skillPushBinariesName;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error:
            ':skill-push-binaries runs on tom_binaries, without the traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) {
    final opts = args.optionsFor(command);
    return opts['json'] == true ? _report(args) : _skill(args);
  }

  /// `tom_push_binaries.sh`: the fleet setup (exit 2 without it), the clone
  /// (`tom_binaries_path`, or `--binaries`; exit 1 without it), the push.
  Future<ToolResult> _skill(CliArgs args) async {
    final log = logFor(args);
    final setup = fleetSetup(args, log);
    if (setup == null) return _result(':$command', 2);
    final git = SkillGit(
      log,
      environment: environment ?? gitEnvironment,
      root: setup.root,
    );
    final given = args.optionsFor(command)['binaries'];
    final repo = given is String && given.isNotEmpty
        ? p.normalize(p.absolute(given))
        : AiPaths(root: setup.root, host: setup.host, git: git).binariesPath();
    if (repo == null) return _result(':$command', 1);
    final code = await SkillPushBinaries(
      binaries: repo,
      git: git,
      environment: env,
      now: now,
      sleep: sleep,
    ).run();
    return _result(':$command', code);
  }

  /// `--json`: the run report.
  Future<ToolResult> _report(CliArgs args) async {
    final sink = out ?? stdout;
    final opts = args.optionsFor(command);
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = releaseWorkspaceRoot(start) ?? start;
    final run = SkillPushBinariesRun(
      binaries: binTomBinaries(root, given: opts['binaries'] as String?),
      dryRun: args.dryRun,
      now: now,
      gitEnvironment: gitEnvironment ?? environment,
    );
    await run.run();
    sink.writeln(
      _json(run.report, 'push', {
        'binaries': run.binaries,
        'outcome': run.outcome,
      }),
    );
    return _result(':skill-push-binaries', run.report.exitCode);
  }
}
