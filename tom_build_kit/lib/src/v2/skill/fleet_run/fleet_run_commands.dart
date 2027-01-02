/// The fleet-skill commands of the area `fleet_run` (build_tom 04_wst2):
/// their definitions and executors, wired into buildkit by
/// `buildkit_tool.dart` and `buildkit_executors.dart`.
///
/// * `:skill-full-reconcile-code` — `tom_full_reconcile_code`: the fleet
///   run ([FleetRun.run]) of `tom_reconcile_code` over every host;
/// * `:skill-full-reconcile-ai` — `tom_full_reconcile_ai`: the fleet run of
///   `tom_reconcile_ai` over the `ai: true` hosts;
/// * `:skill-full-reconcile` — `tom_full_reconcile`: both, ONE report
///   ([FleetRun.runComposite]);
/// * `:skill-pull`, `:skill-push`, `:skill-reconcile` — `tom_pull`,
///   `tom_push`, `tom_reconcile`: the single-host composites
///   ([SkillLocalComposite]).
///
/// The fleet run's engine is `fleet_run_engine.dart`; its pure decisions
/// are `fleet_run_decisions.dart`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../buildkit_tool.dart' show fleetSkillsGroup;
import '../code/skill_log.dart';
import '../code/skill_repo_steps.dart'
    show
        skillCurrentMachine,
        skillTestTreeRefusal,
        skillTomRoot,
        skillTomRootError;
import '../fleet_status/fleet_walk.dart';
import '../skill_fleet.dart';
import '../skill_messages.dart' show skillUsageExitCode;
import 'fleet_run_create_all_binaries.dart';
import 'fleet_run_decisions.dart';
import 'fleet_run_engine.dart';
import 'fleet_run_process.dart';
import 'fleet_run_skills.dart';

export 'fleet_run_create_all_binaries.dart';
export 'fleet_run_decisions.dart';
export 'fleet_run_engine.dart';
export 'fleet_run_process.dart';
export 'fleet_run_skills.dart';

const _quiet = OptionDefinition.flag(
  name: 'quiet',
  description: 'No [info] lines (warnings, errors and steps stay)',
);

/// The orchestrator options of the fleet runs (`_fr_parse_args`).
const fleetRunOptionDefinitions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'rounds',
    description: 'Passes over the hosts (default 2: the round-trip)',
    valueName: 'N',
  ),
  OptionDefinition.flag(
    name: 'strict',
    description: 'Abort when a peer is unreachable (default: skip and report)',
  ),
  OptionDefinition.option(
    name: 'from',
    description: 'Treat <id> as this machine (default: current_machine)',
    valueName: 'id',
  ),
  OptionDefinition.option(
    name: 'hosts',
    description: 'Walk only these hosts; the others are `skipped`',
    valueName: 'id,id,...',
  ),
  OptionDefinition.flag(
    name: 'no-vpn-check',
    description: 'Skip the VPN preflight (a deliberate single-host run)',
  ),
  OptionDefinition.flag(
    name: 'no-staleness-check',
    description: 'Skip the staleness preflight (tom_fleet_status)',
  ),
  OptionDefinition.flag(
    name: 'no-driver-check',
    description: 'Skip the merge-driver preflight (not advised)',
  ),
  OptionDefinition.flag(
    name: 'no-busy-check',
    description:
        'Skip the stop for a peer that is writing (a binaries build, a queue '
        "run's lease; rule 11)",
  ),
  OptionDefinition.option(
    name: 'dirty',
    description:
        'ask (default): stop with ONE decision document; hold: leave '
        'uncommitted work where it is and go on; usual: apply the usual '
        'rules (repo_skills.md § 2.5), the document only for a group none '
        'covers',
    valueName: 'ask|hold|usual',
  ),
  OptionDefinition.flag(
    name: 'no-lock',
    description: 'Refused: there is no fleet lock',
    hidden: true,
  ),
  OptionDefinition.flag(
    name: 'force-lock',
    description: 'Refused: there is no fleet lock',
    hidden: true,
  ),
  _quiet,
];

const _fleetExitCodes = {
  0: 'every host covered and ok',
  1: 'a failure, an uncovered (unreachable) host, or no convergence',
  2: 'a usage error, no fleet setup, or the test-tree guard refused',
  3: 'a decision about uncommitted work is needed (ONE decision document)',
};

const _fleetDetails = '''
Before the passes: the VPN preflight (refuses when the tunnel is down on this
machine; not probed under --dry-run), the reachability sweep and the online /
offline split, the plan with every host's root (printed before the walk), the
test-tree guard on every host, the staleness preflight (tom_fleet_status,
advisory), the skill-drift preflight (advisory) and the merge-driver preflight
(blocks).

Then the symmetric double round-trip (--rounds, default 2): in round 1 every
host merges what was pushed so far and pushes, the last one holds the union;
round 2 brings every earlier host to it. After them: the convergence check and
the run report (one row per registry host with its network state and result,
covered / NOT covered, the driver, the ADVISORY section).

On each host the sub-skill runs as the bash skills ran it: the host's own
skill script <root>/.claude/skills/<sub>/<sub>.sh with TOM_FR_FLEET_RUN=1 (the
driver locally, a peer over ssh after cd into its root, through Git Bash on a
gitbash host), so a host whose buildkit predates this command still works.

Fleet tests: TOM_FLEET_WS_SUFFIX=_wsnew walks every host's test root
(<registry root's parent>_wsnew/<root folder>) with that folder's
GIT_CONFIG_GLOBAL (TOM_FLEET_TEST_GITCONFIG, default gitconfig). Started by a
person, never scheduled.
''';

/// `:skill-full-reconcile-code`.
const skillFullReconcileCodeCommand = CommandDefinition(
  name: 'skill-full-reconcile-code',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'tom_reconcile_code on every online host of the fleet by the symmetric '
      'double round-trip, as tom_full_reconcile_code does',
  details:
      'The skill tom_full_reconcile_code: tom_reconcile_code on every online '
      'host of .tom/fleet.yaml. Uncommitted work on the hosts is asked about '
      'once (exit 3 with ONE decision document; --dirty=hold goes on).\n\n'
      '$_fleetDetails',
  exitCodes: _fleetExitCodes,
  options: fleetRunOptionDefinitions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-full-reconcile-code',
    'buildkit :skill-full-reconcile-code --dry-run',
    'buildkit :skill-full-reconcile-code --hosts mac1,linux1 --dirty=hold',
    'TOM_FLEET_WS_SUFFIX=_wsnew buildkit :skill-full-reconcile-code',
  ],
);

/// `:skill-full-reconcile-ai`.
const skillFullReconcileAiCommand = CommandDefinition(
  name: 'skill-full-reconcile-ai',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'tom_reconcile_ai on every online ai:true host of the fleet by the '
      'symmetric double round-trip, as tom_full_reconcile_ai does',
  details:
      'The skill tom_full_reconcile_ai: tom_reconcile_ai (the `_ai` state) '
      'on every online host with ai: true, so every `_ai` clone converges to '
      'one HEAD; a host left one round behind but fast-forwardable to the '
      "fleet's union is the accepted live-driver lag. The todo-corpus sweep "
      'runs once on the driver after the passes.\n\n'
      '$_fleetDetails',
  exitCodes: _fleetExitCodes,
  options: fleetRunOptionDefinitions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-full-reconcile-ai',
    'buildkit :skill-full-reconcile-ai --dry-run --rounds 1',
  ],
);

/// `:skill-full-reconcile`.
const skillFullReconcileCommand = CommandDefinition(
  name: 'skill-full-reconcile',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'Both writable layers fleet-wide, code then AI, each by the symmetric '
      'double round-trip, with ONE run report, as tom_full_reconcile does',
  details:
      'The skill tom_full_reconcile: tom_reconcile_code on every online host, '
      'then tom_reconcile_ai on every online ai:true host, ONE run report. '
      'A decision needed on uncommitted work (exit 3) stops the run before '
      'either half; the todo-corpus sweep runs once, on the driver, after the '
      'AI passes.\n\n'
      '$_fleetDetails',
  exitCodes: _fleetExitCodes,
  options: fleetRunOptionDefinitions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-full-reconcile',
    'buildkit :skill-full-reconcile --dry-run',
    'buildkit :skill-full-reconcile --dirty=hold --strict',
  ],
);

/// `:skill-create-all-binaries`.
const skillCreateAllBinariesCommand = CommandDefinition(
  name: 'skill-create-all-binaries',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'Every platform built once from what its builder has checked out (in '
      'parallel, one builder per platform, the committed state, no '
      'reconcile, no pull) and its binaries pushed, as tom_create_all_binaries '
      'does',
  details: '''
The skill tom_create_all_binaries builds what each builder has checked out:
it runs no reconcile and no pull (bring the hosts to another state first
with a pull or a reconcile skill).

1. Plan: the hosts of the fleet (VPN, reachability, --hosts, the staleness
   warnings), the test-tree guard on every host (a refusal stops the run,
   nothing builds), the skill-drift warning.
2. Election: one builder per platform among the online hosts (the preferred
   builder, build: true, else another online host of that platform). A
   platform with no reachable host is NOT BUILT and fails the run; a
   reachable host that is no builder is skipped.
3. Builds IN PARALLEL on every builder: build_binaries.sh --as-committed
   (build_binaries.ps1 -AsCommitted on a Git Bash host; at the top of the one
   repository of repos.yaml that has it; --core adds --core / -Core: only the
   core binaries) with TOM_BINARY_PATH pinned to the host's tom_binaries/tom,
   under the watchdog (--build-timeout, default 21600 s; 0 off; a killed
   build fails that host only), then tom_push_binaries. Each line carries the
   host. The build compiles the committed state and leaves every repository
   as it was (buildkit --as-committed: no versioner, the tracked locks
   enforced, nothing regenerated, nothing committed).
4. ONE run report, the builders and any NOT BUILT platform named.

Every host runs what the bash skill runs there: the build script as a plain
command and the host's own tom_push_binaries. No repository of repos.yaml
with build_binaries.sh, more than one, or no `kind: binaries` entry: exit 2.

$_fleetDetails''',
  exitCodes: {
    0: 'every platform built and pushed',
    1: 'a failure, an uncovered host, or a platform NOT BUILT',
    2: 'a usage error, no fleet setup, a refusal, or the build paths are not clear',
  },
  options: [
    ...fleetRunOptionDefinitions,
    OptionDefinition.option(
      name: 'build-timeout',
      description:
          'The per-host build watchdog in seconds (default 21600; 0 off; '
          'TOM_CAB_BUILD_TIMEOUT)',
      valueName: 'seconds',
    ),
    OptionDefinition.flag(
      name: 'core',
      description:
          'Build only the core binaries (buildkit :skill-build-core-binaries); '
          'every build is of the committed state (--as-committed)',
    ),
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-create-all-binaries',
    'buildkit :skill-create-all-binaries --dry-run',
    'buildkit :skill-create-all-binaries --hosts mac1,linux1 --build-timeout 7200',
    'buildkit :skill-create-all-binaries --core',
  ],
);

/// `:skill-pull`.
const skillPullCommand = CommandDefinition(
  name: 'skill-pull',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'This host pulled in all layers: tom_pull_code, tom_pull_ai, '
      'tom_pull_binaries, as tom_pull does',
  details: '''
The skill tom_pull: tom_pull_code (the code repositories), tom_pull_ai (the
_ai state), tom_pull_binaries (the binaries), each its own skill script run as
its own process, in that order. The run goes on after a failed step; a step
that stops for a decision on uncommitted work (exit 3) counts as failed here:
run that skill on its own.
''',
  exitCodes: {
    0: 'every step ok',
    1: 'a step failed (each named)',
    2: 'a usage error, no fleet setup, or the test-tree guard refused',
  },
  options: [_quiet],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: ['buildkit :skill-pull', 'buildkit :skill-pull --dry-run'],
);

/// `:skill-push`.
const skillPushCommand = CommandDefinition(
  name: 'skill-push',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      "This host's writable layers pushed: tom_push_ai, tom_push_binaries, "
      'tom_push_code, as tom_push does',
  details: '''
The skill tom_push: tom_push_ai (the _ai state), tom_push_binaries (the
binaries), tom_push_code (the code repositories), each its own skill script
run as its own process, in that order. The run goes on after a failed step; a
step that stops for a decision on uncommitted work (exit 3) counts as failed
here: run that skill on its own.
''',
  exitCodes: {
    0: 'every step ok',
    1: 'a step failed (each named)',
    2: 'a usage error, no fleet setup, or the test-tree guard refused',
  },
  options: [_quiet],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: ['buildkit :skill-push', 'buildkit :skill-push --quiet'],
);

/// `:skill-reconcile`.
const skillReconcileCommand = CommandDefinition(
  name: 'skill-reconcile',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'This host reconciled: tom_reconcile_code, then tom_reconcile_ai, as '
      'tom_reconcile does',
  details: '''
The skill tom_reconcile: tom_reconcile_code (the code repositories, with
--dirty), then tom_reconcile_ai (the _ai state), each its own skill script run
as its own process. When the code half stops for a decision on uncommitted
work (exit 3) or refuses (exit 2), the AI half does not run: decide once and
run it again with --dirty=hold. Started by a person, never scheduled.
''',
  exitCodes: {
    0: 'both halves ok',
    1: 'a half failed',
    2: 'a usage error, no fleet setup, or a refusal (the code half included)',
    3: 'a decision is needed on uncommitted work; the AI half did not run',
  },
  options: [
    OptionDefinition.option(
      name: 'dirty',
      description: 'Passed to the code half (ask, hold or usual)',
      valueName: 'ask|hold|usual',
    ),
    _quiet,
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-reconcile',
    'buildkit :skill-reconcile --dirty=hold',
  ],
);

/// The command definitions of the area, each with `group: fleetSkillsGroup`.
const List<CommandDefinition> fleetRunSkillCommands = [
  skillPullCommand,
  skillPushCommand,
  skillReconcileCommand,
  skillFullReconcileCommand,
  skillFullReconcileCodeCommand,
  skillFullReconcileAiCommand,
  skillCreateAllBinariesCommand,
];

/// The executors of the area, by command name.
Map<String, CommandExecutor> fleetRunSkillExecutors() => {
  'skill-pull': SkillPullExecutor(),
  'skill-push': SkillPushExecutor(),
  'skill-reconcile': SkillReconcileExecutor(),
  'skill-full-reconcile': SkillFullReconcileExecutor(),
  'skill-full-reconcile-code': SkillFullReconcileCodeExecutor(),
  'skill-full-reconcile-ai': SkillFullReconcileAiExecutor(),
  'skill-create-all-binaries': SkillCreateAllBinariesExecutor(),
};

ToolResult _exit(int code, String command) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure(':$command: exit $code', exitCode: code);

/// What the executors of the area share: the injected streams, environment
/// and process runners, and the preamble (`tom_parse_flags` /
/// `tom_require_fleet_setup`, the unknown arguments, the test-tree guard).
abstract class FleetRunSkillExecutor extends CommandExecutor {
  /// An executor; every injection is for tests.
  FleetRunSkillExecutor({
    this.out,
    this.err,
    this.environment,
    this.hostname,
    this.runner,
    this.streamer,
    this.skillsDir,
    this.ssh = 'ssh',
  });

  /// The ssh client (a test's stand-in).
  final String ssh;

  /// stdout and stderr.
  final StringSink? out;
  final StringSink? err;

  /// The environment the skill reads and its processes run with.
  final Map<String, String>? environment;

  /// This machine's host name for the fleet setup.
  final String? hostname;

  /// The process runner of probes and captured output (a stand-in ssh).
  final FleetProcessRunner? runner;

  /// What streams a sub-skill's output (default: through [runner] when
  /// given, else real processes).
  final FleetRunStreamer? streamer;

  /// The skills folder (default `<root>/.claude/skills`).
  final String? skillsDir;

  /// The command's name, without the colon.
  String get command;

  /// The skill's name in its messages.
  String get skill;

  /// The options the command declares.
  Set<String> get declared => const {'quiet'};

  /// The environment.
  Map<String, String> get env => environment ?? Platform.environment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':$command runs over the whole tree, without the traversal',
      );

  /// The command's options.
  Map<String, dynamic> optionsOf(CliArgs args) => args.optionsFor(command);

  /// The arguments the command does not know, as written.
  List<String> unknownArguments(CliArgs args) => [
    for (final e in optionsOf(args).entries)
      if (!declared.contains(e.key))
        e.value == true ? '--${e.key}' : '--${e.key}=${e.value}',
    ...?args.commandArgs[command]?.positionalArgs,
  ];

  /// The skill's log for [args].
  SkillLog logFor(CliArgs args, {StringSink? o, StringSink? e}) => SkillLog(
    out: o ?? out,
    err: e ?? err,
    dryRun: args.dryRun,
    quiet: optionsOf(args)['quiet'] == true,
  );

  /// `tom_require_fleet_setup`: the root and this host, or null after the
  /// error line.
  ({String root, String host})? fleetSetup(CliArgs args, SkillLog log) {
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = skillTomRoot(start, env);
    if (root == null) {
      log.error(skillTomRootError(start));
      return null;
    }
    try {
      return (root: root, host: skillCurrentMachine(root, hostname: hostname));
    } on FleetSetupMissing catch (e) {
      log.error('$e');
      return null;
    }
  }

  /// `tom_refuse_unguarded_test_tree`: true when the run may go on.
  bool guard(String root, SkillLog log) {
    final refusal = skillTestTreeRefusal(root, env, who: skill);
    refusal?.forEach(log.error);
    return refusal == null;
  }

  /// `fwd`: `--dry-run` and `--quiet`, as the sub-skills take them.
  List<String> forwardOf(SkillLog log) => [
    if (log.dryRun) '--dry-run',
    if (log.quiet) '--quiet',
  ];

  /// The streamer onto [log]'s sinks.
  FleetRunStreamer streamerFor(SkillLog log) =>
      streamer ??
      (runner != null
          ? fleetRunStreamerOf(runner!, log.out, log.err)
          : fleetRunStreamProcess(log.out, log.err));
}

/// `buildkit :skill-pull` / `:skill-push` (`tom_pull`, `tom_push`).
abstract class _StepsExecutor extends FleetRunSkillExecutor {
  _StepsExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.skillsDir,
  });

  List<String> get steps;
  String get okNote;

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = logFor(args);
    final setup = fleetSetup(args, log);
    if (setup == null) return _exit(2, command);
    final unknown = unknownArguments(args);
    if (unknown.isNotEmpty) {
      log.error('$skill: unknown argument(s): ${unknown.join(' ')}');
      return _exit(2, command);
    }
    if (!guard(setup.root, log)) return _exit(2, command);
    final code = await SkillLocalComposite(
      skill: skill,
      skillsDir: skillsDir ?? '${setup.root}/.claude/skills',
      log: log,
      streamer: streamerFor(log),
      forward: forwardOf(log),
      environment: environment,
    ).runSteps(steps, machine: setup.host, okNote: okNote);
    return _exit(code, command);
  }
}

/// `buildkit :skill-pull` (`tom_pull`).
class SkillPullExecutor extends _StepsExecutor {
  SkillPullExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.skillsDir,
  });

  @override
  String get command => 'skill-pull';
  @override
  String get skill => 'tom_pull';
  @override
  List<String> get steps => skillPullSteps;
  @override
  String get okNote => 'all four layers synced';
}

/// `buildkit :skill-push` (`tom_push`).
class SkillPushExecutor extends _StepsExecutor {
  SkillPushExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.skillsDir,
  });

  @override
  String get command => 'skill-push';
  @override
  String get skill => 'tom_push';
  @override
  List<String> get steps => skillPushSteps;
  @override
  String get okNote => 'all writable layers pushed';
}

/// `buildkit :skill-reconcile` (`tom_reconcile`).
class SkillReconcileExecutor extends FleetRunSkillExecutor {
  SkillReconcileExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.skillsDir,
  });

  @override
  String get command => 'skill-reconcile';
  @override
  String get skill => 'tom_reconcile';
  @override
  Set<String> get declared => const {'quiet', 'dirty'};

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = logFor(args);
    final setup = fleetSetup(args, log);
    if (setup == null) return _exit(2, command);
    final unknown = unknownArguments(args);
    if (unknown.isNotEmpty) {
      log.error("$skill: unknown argument '${unknown.first}'");
      return _exit(2, command);
    }
    if (!guard(setup.root, log)) return _exit(2, command);
    final dirty = optionsOf(args)['dirty'];
    final code = await SkillLocalComposite(
      skill: skill,
      skillsDir: skillsDir ?? '${setup.root}/.claude/skills',
      log: log,
      streamer: streamerFor(log),
      forward: forwardOf(log),
      environment: environment,
    ).reconcile(dirty: dirty == null || dirty == true ? null : '$dirty');
    return _exit(code, command);
  }
}

/// The fleet runs: `:skill-full-reconcile`, `-code` and `-ai`.
abstract class _FleetRunExecutor extends FleetRunSkillExecutor {
  _FleetRunExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.ssh,
    this.localAddresses,
    this.todoCorpusSweep,
    this.now,
  });

  /// This machine's addresses for the VPN preflight (tests).
  final FleetRunLocalAddresses? localAddresses;

  /// The todo-corpus sweep (default the driver's `tom_check_todo_corpus`).
  final FleetRunTodoCorpusSweep? todoCorpusSweep;

  /// Now (tests).
  final DateTime? now;

  @override
  Set<String> get declared => {
    for (final o in fleetRunOptionDefinitions) o.name,
  };

  /// Runs the skill's fleet run on [run] with the flags [fwd].
  Future<int> body(FleetRun run, List<String> fwd);

  /// The skill's own flags taken out of what `_fr_parse_args` left: the
  /// arguments nobody knows, and the error that refuses the run (exit 2,
  /// after the unknown ones). Default: none of its own.
  ({List<String> unknown, String? error}) ownFlags(List<String> rest) =>
      (unknown: rest, error: null);

  /// The orchestrator flags as `_fr_parse_args` reads them.
  List<String> _flagArgs(CliArgs args) {
    final out = <String>[];
    for (final e in optionsOf(args).entries) {
      final k = e.key;
      final v = e.value;
      if (k == 'quiet' || v == false || v == null) continue;
      if (v == true) {
        out.add('--$k');
      } else if (k == 'rounds' || k == 'from' || k == 'hosts') {
        out.addAll(['--$k', '$v']);
      } else {
        out.add('--$k=$v');
      }
    }
    return [...out, ...?args.commandArgs[command]?.positionalArgs];
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    var log = logFor(args);
    final setup = fleetSetup(args, log);
    if (setup == null) return _exit(2, command);
    final parsed = fleetRunParseArgs(
      _flagArgs(args),
      base: FleetRunOptions.fromEnvironment(
        env,
        FleetRunOptions(dryRun: log.dryRun, quiet: log.quiet),
      ),
    );
    if (parsed.error != null) {
      log.error(parsed.error!);
      return _exit(2, command);
    }
    final own = ownFlags(parsed.remaining);
    if (own.unknown.isNotEmpty) {
      log.error('$skill: unknown argument(s): ${own.unknown.join(' ')}');
      return _exit(2, command);
    }
    if (own.error != null) {
      log.error(own.error!);
      return _exit(2, command);
    }
    if (!guard(setup.root, log)) return _exit(2, command);
    final options = parsed.options.copyWith(skillName: skill, guardHosts: true);
    final progress = await FleetRunProgressLog.setup(
      name: skill,
      root: setup.root,
      out: log.out,
      err: log.err,
      environment: env,
      dryRun: log.dryRun,
      quiet: log.quiet,
      now: now,
    );
    log = logFor(args, o: progress.out, e: progress.err);
    try {
      final run = FleetRun(
        options: options,
        log: log,
        registry: fleetHosts(setup.root),
        localId: options.from.isEmpty ? setup.host : options.from,
        driverRoot: setup.root,
        host: setup.host,
        runner: runner,
        streamer: streamer,
        environment: progress.environmentFor(env),
        localAddresses: localAddresses,
        todoCorpusSweep: todoCorpusSweep,
        now: now,
        ssh: ssh,
      );
      return _exit(await body(run, forwardOf(log)), command);
    } finally {
      await progress.close();
    }
  }
}

/// `buildkit :skill-full-reconcile` (`tom_full_reconcile`).
class SkillFullReconcileExecutor extends _FleetRunExecutor {
  SkillFullReconcileExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.ssh,
    super.localAddresses,
    super.todoCorpusSweep,
    super.now,
  });

  @override
  String get command => 'skill-full-reconcile';
  @override
  String get skill => 'tom_full_reconcile';

  @override
  Future<int> body(FleetRun run, List<String> fwd) =>
      run.runComposite('tom_reconcile_code', 'tom_reconcile_ai', fwd);
}

/// `buildkit :skill-full-reconcile-code` (`tom_full_reconcile_code`).
class SkillFullReconcileCodeExecutor extends _FleetRunExecutor {
  SkillFullReconcileCodeExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.ssh,
    super.localAddresses,
    super.todoCorpusSweep,
    super.now,
  });

  @override
  String get command => 'skill-full-reconcile-code';
  @override
  String get skill => 'tom_full_reconcile_code';

  @override
  Future<int> body(FleetRun run, List<String> fwd) =>
      run.run('tom_reconcile_code', false, fwd);
}

/// `buildkit :skill-full-reconcile-ai` (`tom_full_reconcile_ai`).
class SkillFullReconcileAiExecutor extends _FleetRunExecutor {
  SkillFullReconcileAiExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.ssh,
    super.localAddresses,
    super.todoCorpusSweep,
    super.now,
  });

  @override
  String get command => 'skill-full-reconcile-ai';
  @override
  String get skill => 'tom_full_reconcile_ai';

  @override
  Future<int> body(FleetRun run, List<String> fwd) =>
      run.run('tom_reconcile_ai', true, fwd);
}

/// `buildkit :skill-create-all-binaries` (`tom_create_all_binaries`).
class SkillCreateAllBinariesExecutor extends _FleetRunExecutor {
  SkillCreateAllBinariesExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.runner,
    super.streamer,
    super.ssh,
    super.localAddresses,
    super.todoCorpusSweep,
    super.now,
  });

  int _timeout = skillCreateAllBinariesTimeout;
  var _core = false;

  @override
  String get command => 'skill-create-all-binaries';
  @override
  String get skill => skillCreateAllBinariesName;
  @override
  Set<String> get declared => {...super.declared, 'build-timeout', 'core'};

  @override
  ({List<String> unknown, String? error}) ownFlags(List<String> rest) {
    final fromEnv = env['TOM_CAB_BUILD_TIMEOUT'] ?? '';
    _core = rest.contains('--core');
    final r = fleetRunParseBuildTimeout([
      for (final a in rest)
        if (a != '--core') a,
    ], fallback: fromEnv.isEmpty ? '$skillCreateAllBinariesTimeout' : fromEnv);
    _timeout = r.seconds;
    return (unknown: r.unknown, error: r.error);
  }

  @override
  Future<int> body(FleetRun run, List<String> fwd) async {
    final paths = fleetRunBuildPaths(run.driverRoot!, run.host);
    if (paths.error != null) {
      run.log.error(paths.error!);
      return 2;
    }
    return FleetRunCreateAllBinaries(
      run,
      binRel: paths.binRel,
      buildSubdir: paths.buildSubdir,
      forward: fwd,
      buildTimeout: _timeout,
      core: _core,
      now: now,
    ).execute();
  }
}
