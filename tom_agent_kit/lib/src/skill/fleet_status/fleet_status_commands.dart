/// The fleet-skill commands of the area `fleet_status` (build_tom 04_wst2): their
/// definitions and executors, wired into agentkit by
/// `agentkit_commands.dart` and `agentkit_executors.dart`.
///
/// * `:skill-fleet-status` — the skill `tom_fleet_status`
///   ([FleetStatusRun]).
/// * `:skill-fleet-verify` — the skill `tom_fleet_verify`
///   ([FleetVerifyRun]).
///
/// Both walk the fleet with [FleetWalk] (`fleet_walk.dart`), the public walk
/// the fleet-run commands reuse.
library;

import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../agentkit_commands.dart' show fleetSkillsGroup;
import '../skill_fleet.dart';
import '../skill_messages.dart' show skillUsageExitCode;
import 'fleet_skill_support.dart';
import 'fleet_status_run.dart';
import 'fleet_verify_run.dart';
import 'fleet_walk.dart';

const _quiet = OptionDefinition.flag(
  name: 'quiet',
  description: 'Leave out the [info] lines',
);

/// Options for skill-fleet-status.
const skillfleetstatusOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'max-lag-hours',
    description:
        'A repository missing work this long or longer is STALE (default 24)',
    valueName: 'N',
  ),
  OptionDefinition.option(
    name: 'max-sync-days',
    description:
        'A host whose lead repository took no work in this long is listed (default 14; never changes the exit code)',
    valueName: 'N',
  ),
  OptionDefinition.option(
    name: 'layer',
    description: 'The layers probed: ai, code or all (default all)',
    valueName: 'ai|code|all',
  ),
  OptionDefinition.option(
    name: 'hosts',
    description:
        'Only these hosts are asked (the others are rows "not asked (--hosts)")',
    valueName: 'id,id,...',
  ),
  OptionDefinition.option(
    name: 'findings',
    description:
        'Write the findings here, tab-separated: `threshold <hours>`, then `stale <host> <layer> <behind> <lag> <verdict>` per stale layer',
    valueName: 'file',
  ),
  _quiet,
];

/// `buildkit :skill-fleet-status`.
const skillfleetstatusCommand = CommandDefinition(
  name: 'skill-fleet-status',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'Ask every fleet host how far behind it is, per repository of repos.yaml, and say so',
  details: '''
The skill tom_fleet_status. Per host of .tom/fleet.yaml one probe: the host
this runs on in-process (:skill-status and its repo-based quests), every
other host over ssh (BatchMode, keepalives; a Windows host through Git
Bash), the probe sent on stdin so only the host's buildkit (1.40.1 or later)
has to be there. A host that does not answer is a row "unreachable"; one
whose buildkit has no :skill-status is a row "not probed" naming what it has
and tom_pull_binaries.

One row per host and layer: code (the root and the code, workspace, fork
and upstream entries) and ai (the ai entry and the repo-based quests a host
has, on a host with ai: true). The verdict names the worst repository and
how many are stale: STALE (missing work for --max-lag-hours or longer, with
+ UNCOMMITTED n when it also holds edits), behind, current, + UNPUSHED,
+ ahead, + MISSING, + OFF PIN, + NO BRANCH ON ORIGIN. LAG is the age of the
oldest missing commit, never the age of HEAD; SYNCED when the lead
repository last took work in (information only).

Under the table: every repository that is not level, the workspaces per
host, unmerged run branches of .worktrees/, old trees beside the root, how
each host was probed. TOM_FLEET_WS_SUFFIX probes every host's test root
<parent><suffix>/<root folder> instead. Read-only: the one side effect on a
host is git fetch.
''',
  exitCodes: {
    0: 'every host asked was probed and is level',
    1: 'a host is stale, holds old unpushed work, misses a clone, is off a pin, or could not be probed; no repos.yaml',
    2: 'usage (--layer), no fleet setup naming this host, an unguarded test tree',
  },
  options: skillfleetstatusOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :skill-fleet-status',
    'buildkit :skill-fleet-status --hosts mbp,bigbeast --layer code',
    'buildkit :skill-fleet-status --findings ztmp/stale.tsv --quiet',
  ],
);

/// `buildkit :skill-fleet-verify`.
const skillfleetverifyCommand = CommandDefinition(
  name: 'skill-fleet-verify',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      "The todo guard's toolchain versions and verdict per fleet host; an unreachable host is named, never dropped",
  details: '''
The skill tom_fleet_verify. Per host of .tom/fleet.yaml, in its _ai: HEAD,
the python / PyYAML / jsonschema versions (reported, never asserted), the
guard suite schemas/test_todo_schema_guard.py (N/M passed: green, red, or
NOT MEASURED without a verdict), and whether the todo-corpus sweep
(report_todo_corpus_sweep.sh) ran, found a defect, or skipped (with its
reason). Every registry host is a row; an unreachable one or one without an
_ai clone is NOT MEASURED and named in the summary line.

Then whether the CI matrix of _ai/.github/workflows/todo-schema.yml pins
every jsonschema version measured.
''',
  exitCodes: {
    0: 'every registry host was measured and every suite passed',
    1: 'a host is unreachable, unmeasurable or red, or a sweep found a corpus defect',
    2: 'no fleet setup naming this host',
  },
  options: [_quiet],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :skill-fleet-verify',
    'buildkit :skill-fleet-verify --quiet',
  ],
);

/// The command definitions of the area, each with `group: fleetSkillsGroup`.
const List<CommandDefinition> fleetStatusSkillCommands = [
  skillfleetstatusCommand,
  skillfleetverifyCommand,
];

/// The executors of the area, by command name.
Map<String, CommandExecutor> fleetStatusSkillExecutors() => {
  'skill-fleet-status': SkillFleetStatusExecutor(),
  'skill-fleet-verify': SkillFleetVerifyExecutor(),
};

ToolResult _exit(int code, String what) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure(what, exitCode: code);

Future<ItemResult> _noTraversal(CommandContext context, String command) async =>
    ItemResult.failure(
      path: context.path,
      name: context.name,
      error: ':$command runs over the whole tree, without the traversal',
    );

String? _str(Object? v) => v == null || v == '' || v == false ? null : '$v';

/// The root, the setup and this host's id, as `tom_parse_flags` checks them
/// (exit 2 with the reason when the setup is missing or names no host).
({String? root, Map<String, Object?>? setup, String? id, ToolResult? refused})
_fleetSetup(
  CliArgs args,
  FleetLog log,
  Map<String, String> env,
  String? hostname,
) {
  final root = fleetWsRoot(given: args.root, environment: env);
  if (root == null) {
    log.error(fleetNoRootMessage(Directory.current.path));
    return (root: null, setup: null, id: null, refused: _exit(2, 'no root'));
  }
  try {
    final setup = fleetLoad(root);
    final id = fleetMachine(root, data: setup, hostname: hostname);
    return (root: root, setup: setup, id: id, refused: null);
  } on FleetSetupMissing catch (e) {
    log.error(e.message);
    return (root: root, setup: null, id: null, refused: _exit(2, e.message));
  }
}

/// `buildkit :skill-fleet-status` (see [FleetStatusRun]).
class SkillFleetStatusExecutor extends CommandExecutor {
  /// An executor; the injections are for tests (sinks, the process runner
  /// every ssh goes through, the environment, the hostname, now).
  SkillFleetStatusExecutor({
    this.out,
    this.err,
    this.runner,
    this.environment,
    this.hostname,
    this.now,
  });

  final StringSink? out;
  final StringSink? err;
  final FleetProcessRunner? runner;
  final Map<String, String>? environment;
  final String? hostname;
  final int? now;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) =>
      _noTraversal(context, 'skill-fleet-status');

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final o = out ?? stdout;
    final opts = args.optionsFor('skill-fleet-status');
    final env = environment ?? Platform.environment;
    final log = FleetLog(o, err ?? stderr, quiet: opts['quiet'] == true);
    final found = _fleetSetup(args, log, env, hostname);
    if (found.refused != null) return found.refused!;
    final layer = _str(opts['layer']) ?? 'all';
    if (!const ['ai', 'code', 'all'].contains(layer)) {
      log.error('--layer must be ai|code|all');
      return _exit(2, 'usage');
    }
    final root = found.root!;
    final refusal = fleetTestTreeRefusal(
      'tom_fleet_status',
      root,
      environment: env,
    );
    if (refusal != null) {
      refusal.forEach(log.error);
      return _exit(2, 'test tree');
    }
    if (!File('$root/repos.yaml').existsSync()) {
      log.error('tom_fleet_status: no repos.yaml at the root $root');
      return _exit(1, 'no repos.yaml');
    }
    final code = await FleetStatusRun(
      root: root,
      localId: found.id!,
      setup: found.setup!,
      walk: FleetWalk(
        localId: found.id!,
        runner: runner,
        environment: environment,
      ),
      log: log,
      out: o,
      options: FleetStatusOptions(
        maxLagHours: int.tryParse(_str(opts['max-lag-hours']) ?? '') ?? 24,
        maxSyncDays: int.tryParse(_str(opts['max-sync-days']) ?? '') ?? 14,
        layer: layer,
        findings: _str(opts['findings']),
        onlyHosts: _str(opts['hosts']),
      ),
      suffix: env['TOM_FLEET_WS_SUFFIX'] ?? '',
      oldTreeSeconds: env['TFS_OLD_DU_SECONDS'],
      environment: environment,
      now: now,
    ).run();
    return _exit(code, 'the fleet is not level');
  }
}

/// `buildkit :skill-fleet-verify` (see [FleetVerifyRun]).
class SkillFleetVerifyExecutor extends CommandExecutor {
  /// An executor; the injections are for tests.
  SkillFleetVerifyExecutor({
    this.out,
    this.err,
    this.runner,
    this.environment,
    this.hostname,
  });

  final StringSink? out;
  final StringSink? err;
  final FleetProcessRunner? runner;
  final Map<String, String>? environment;
  final String? hostname;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) =>
      _noTraversal(context, 'skill-fleet-verify');

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final o = out ?? stdout;
    final opts = args.optionsFor('skill-fleet-verify');
    final env = environment ?? Platform.environment;
    final log = FleetLog(o, err ?? stderr, quiet: opts['quiet'] == true);
    final found = _fleetSetup(args, log, env, hostname);
    if (found.refused != null) return found.refused!;
    final code = await FleetVerifyRun(
      wsRoot: found.root,
      localId: found.id!,
      setup: found.setup!,
      walk: FleetWalk(
        localId: found.id!,
        runner: runner,
        environment: environment,
      ),
      log: log,
      out: o,
    ).run();
    return _exit(code, 'the fleet is not verified');
  }
}
