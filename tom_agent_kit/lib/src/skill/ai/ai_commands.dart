/// The fleet-skill commands of the area `ai` (build_tom 04_wst2): their
/// definitions and executors, wired into agentkit by
/// `agentkit_commands.dart` and `agentkit_executors.dart`.
///
/// * `:skill-pull-ai` — `tom_pull_ai` ([SkillPullAi]);
/// * `:skill-push-ai` — `tom_push_ai` ([SkillPushAi]);
/// * `:skill-reconcile-ai` — `tom_reconcile_ai` ([SkillReconcileAi]);
/// * `:skill-ai-quests` — `ai_quests.py rows | check` ([aiQuestsMain]);
/// * `:skill-todo-corpus-sweep` — `report_todo_corpus_sweep.sh`
///   ([AiTodoCorpus.report]).
///
/// The library the commands are built on is public: [AiPaths] (where `_ai`
/// and tom_binaries are, healing), [aiQuestRegistry] (the repo-based
/// quests), [AiQuestsWalk], [AiTodoCorpus], [AiMergeDrivers] and
/// [aiDriftFastForwardable].
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../agentkit_commands.dart' show fleetSkillsGroup;
import '../code/skill_git.dart';
import '../code/skill_log.dart';
import '../code/skill_repo_steps.dart';
import '../skill_fleet.dart';
import '../skill_messages.dart' show skillUsageExitCode;
import 'ai_merge_drivers.dart';
import 'ai_paths.dart';
import 'ai_quests.dart';
import 'ai_todo_corpus.dart';
import 'skill_ai_sync.dart';

export 'ai_drift.dart';
export 'ai_merge_drivers.dart';
export 'ai_paths.dart';
export 'ai_quests.dart';
export 'ai_quests_walk.dart';
export 'ai_support.dart';
export 'ai_todo_corpus.dart';
export 'skill_ai_sync.dart';

const _quiet = OptionDefinition.flag(
  name: 'quiet',
  description: 'No [info] lines (warnings, errors and steps stay)',
);

const _common = '''
The AI-state clones are the root repos.yaml's `kind: ai` entries for this
host: the agent state `_ai` (one clone; the `links:` mount points are
symlinks onto it and are walked once) and the plain AI-state clones (e.g.
tom_brain_state). The repo-based quests of `_ai` (descriptors
`_ai/quest_repos/<id>.quest.yaml`) this host has checked out follow the
clones: one fetch per multi-quest bare clone and per single-quest clone,
then a merge per checkout.

Before any merge the `_ai` merge drivers are registered in the global git
configuration (the Node bundle <tom_binaries>/merge_drivers/
ai_merge_drivers.cjs, run by this host's Node) and probed by behaviour
(merge_drivers/probe_ai_merge_drivers.py); a failure stops the run. Before
each merge the incoming .gitattributes is adopted, so a driver binding the
merge delivers governs that merge.''';

/// `:skill-pull-ai`.
const skillPullAiCommand = CommandDefinition(
  name: 'skill-pull-ai',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'The remote merged into every AI-state clone and repo-based quest of '
      'this host, as tom_pull_ai does (no push)',
  details:
      '''
The skill tom_pull_ai.

$_common

Per clone: a missing clone or link is healed first (cloned, symlinked), open
writers of AI runtime files are named (lsof; a warning), then fetch and merge
origin/<default branch>. A conflict is left for manual resolution (the files
named). After the merge the `*.todo.yaml` guard of `_ai` is armed. Last, the
fleet-wide todo-corpus sweep, throttled to once per
TOM_TODO_SWEEP_INTERVAL_MIN minutes (default 60); advisory, its own step line.
''',
  exitCodes: {
    0: 'every clone synced (or no AI-state clone on this host)',
    1: 'a clone or quest failed, or the merge drivers failed their check',
    2: 'no fleet setup naming this host',
  },
  options: [_quiet],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-pull-ai',
    'buildkit :skill-pull-ai --dry-run',
    'buildkit :skill-pull-ai --quiet',
  ],
);

/// `:skill-push-ai`.
const skillPushAiCommand = CommandDefinition(
  name: 'skill-push-ai',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'Every change of the AI-state clones and repo-based quests '
      'snapshotted, the remote absorbed, pushed, as tom_push_ai does',
  details:
      '''
The skill tom_push_ai.

$_common

Per clone: `git add -A` (AI state is machine-written: EVERY change is
committed), the commit `chore: snapshot ai state on <host> at <iso>` with
TOM_AI_WIDE_COMMIT=1 given to that one command (the commit-scope guard lets
the deliberate wide commit pass), fetch, merge origin/<default branch>, push.
A clean clone with nothing unpushed is a no-op. A missing symlink mount is
restored; a missing clone is not cloned.
''',
  exitCodes: {
    0: 'every clone pushed (or no AI-state clone on this host)',
    1: 'a clone or quest failed, or the merge drivers failed their check',
    2: 'no fleet setup naming this host',
  },
  options: [_quiet],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: ['buildkit :skill-push-ai', 'buildkit :skill-push-ai --dry-run'],
);

/// `:skill-reconcile-ai`.
const skillReconcileAiCommand = CommandDefinition(
  name: 'skill-reconcile-ai',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'Every AI-state clone and repo-based quest of this host reconciled in '
      'two passes, as tom_reconcile_ai does',
  details:
      '''
The skill tom_reconcile_ai: two sequential passes, each over every clone
(healed first) and then the repo-based quests: snapshot every change (as
tom_push_ai), fetch, merge origin/<default branch>, push. Two passes leave
every mount of the machine at one HEAD.

$_common

A tree with unmerged paths is never committed, and a merge conflict is
aborted (the tree restored): both stop the whole run. The `*.todo.yaml`
guard is armed on the second pass. After both passes the fleet-wide
todo-corpus sweep runs once (advisory, its own step line) — under a fleet
run (TOM_FR_FLEET_RUN=1) it is left to the orchestrator.
''',
  exitCodes: {
    0: 'every clone reconciled (or no AI-state clone on this host)',
    1:
        'a clone or quest failed, a conflict stopped the run, or the merge '
        'drivers failed their check',
    2: 'no fleet setup naming this host',
  },
  options: [_quiet],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-reconcile-ai',
    'buildkit :skill-reconcile-ai --dry-run',
  ],
);

/// `:skill-ai-quests`.
const skillAiQuestsCommand = CommandDefinition(
  name: 'skill-ai-quests',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      "The repo-based quests of an _ai, as the skills' ai_quests.py prints "
      'them: rows or check',
  details: '''
The skills' ai_quests.py, byte for byte. Positional: the command and the `_ai`.

  rows  <ai> [--workspace W]  every repo-based quest (picked by W's
                              `_ai/workspaces/W.yaml` list when given), one
                              TAB-separated row: id, type, branch, url, bare
                              (multi: the bare clone, repo: `-`), path - both
                              relative to `_ai`; the descriptors' problems on
                              stderr (`ai_quests: ...`)
  check <ai>                  the problems of the descriptors, one per line

A repo-based quest is a descriptor `_ai/quest_repos/<id>.quest.yaml` (type
repo: url, branch; type multi: repo {name, url}), or a checkout
`_ai/quests/<id>/` with a `.git` and its own quest.yaml of type repo or multi.
''',
  exitCodes: {
    0: 'the rows printed, or check found no problem',
    1: 'check found problems, or a usage error (the usage on stderr)',
  },
  options: [
    OptionDefinition.option(
      name: 'workspace',
      description: 'rows: only the quests this workspace picks',
      valueName: 'W',
    ),
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-ai-quests rows _ai',
    'buildkit :skill-ai-quests rows _ai --workspace tom_agent_container',
    'buildkit :skill-ai-quests check _ai',
  ],
);

/// `:skill-todo-corpus-sweep`.
const skillTodoCorpusSweepCommand = CommandDefinition(
  name: 'skill-todo-corpus-sweep',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      "THIS host's todo-corpus sweep and what it did, for tom_fleet_verify "
      '(report_todo_corpus_sweep.sh)',
  details: '''
Runs the fleet-wide `*.todo.yaml` sweep from the canonical `_ai` clone (the
first `kind: ai` entry of repos.yaml) over the root, unthrottled, and prints
its text on stdout (warnings included) and nothing else: the verdict is the
reader's (tom_fleet_verify). Without an `_ai` clone it prints
`todo-corpus sweep: no _ai clone on this host`.
''',
  exitCodes: {0: 'always (the text carries the verdict)'},
  options: [],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: ['buildkit :skill-todo-corpus-sweep'],
);

/// The command definitions of the area, each with `group: fleetSkillsGroup`.
const List<CommandDefinition> aiSkillCommands = [
  skillPullAiCommand,
  skillPushAiCommand,
  skillReconcileAiCommand,
  skillAiQuestsCommand,
  skillTodoCorpusSweepCommand,
];

/// The executors of the area, by command name.
Map<String, CommandExecutor> aiSkillExecutors() => {
  'skill-pull-ai': SkillAiSyncExecutor(AiSkill.pull),
  'skill-push-ai': SkillAiSyncExecutor(AiSkill.push),
  'skill-reconcile-ai': SkillAiSyncExecutor(AiSkill.reconcile),
  'skill-ai-quests': SkillAiQuestsExecutor(),
  'skill-todo-corpus-sweep': SkillTodoCorpusSweepExecutor(),
};

ToolResult _exit(int code, String command) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure(':$command: exit $code', exitCode: code);

/// What the area's executors share: the injected streams and environment
/// and the root.
abstract class SkillAiExecutor extends CommandExecutor {
  SkillAiExecutor({this.out, this.err, this.environment, this.hostname});

  /// stdout and stderr (tests).
  final StringSink? out;
  final StringSink? err;

  /// The environment the skill reads and git runs with (tests: hermetic).
  final Map<String, String>? environment;

  /// This machine's host name for the fleet setup (tests).
  final String? hostname;

  /// The command's name, without the colon.
  String get command;

  Map<String, String> get env => environment ?? Platform.environment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':$command runs over the whole tree, without the traversal',
      );

  /// The folder the run starts in (`-R`, else the current one).
  String start(CliArgs args) =>
      p.normalize(p.absolute(args.root ?? Directory.current.path));

  /// `tom_require_fleet_setup`: the root and this host, or null after the
  /// error line (the skill exits 2).
  ({String root, String host})? fleetSetup(CliArgs args, SkillLog log) {
    final from = start(args);
    final root = skillTomRoot(from, env);
    if (root == null) {
      log.error(skillTomRootError(from));
      return null;
    }
    try {
      return (root: root, host: skillCurrentMachine(root, hostname: hostname));
    } on FleetSetupMissing catch (e) {
      log.error('$e');
      return null;
    }
  }
}

/// The three AI skills.
enum AiSkill { pull, push, reconcile }

/// `buildkit :skill-pull-ai`, `:skill-push-ai`, `:skill-reconcile-ai`.
class SkillAiSyncExecutor extends SkillAiExecutor {
  SkillAiSyncExecutor(
    this.skill, {
    super.out,
    super.err,
    super.environment,
    super.hostname,
    this.skillsLib,
    this.driverCheck,
    this.hotFiles,
    this.snapshotHost,
    this.now,
  });

  final AiSkill skill;

  /// The skills' library (default the root's `.claude/skills/_lib`): the
  /// merge-driver probe.
  final String? skillsLib;

  /// The merge-driver check (default the real registration and probe).
  final AiDriverCheck? driverCheck;

  /// The pull's open-writer check (default `lsof`).
  final AiHotFiles? hotFiles;

  /// The snapshot commits' host name (default `hostname -s`).
  final String? snapshotHost;
  final DateTime? now;

  @override
  String get command => 'skill-${skill.name}-ai';

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = SkillLog(
      out: out,
      err: err,
      dryRun: args.dryRun,
      quiet: args.optionsFor(command)['quiet'] == true,
    );
    final setup = fleetSetup(args, log);
    if (setup == null) return _exit(2, command);
    final run = runFor(setup.root, setup.host, log);
    final code = switch (skill) {
      AiSkill.pull => await SkillPullAi(run).call(),
      AiSkill.push => await SkillPushAi(run).call(),
      AiSkill.reconcile => await SkillReconcileAi(run).call(),
    };
    return _exit(code, command);
  }

  /// The run's parts on [root] as [host].
  AiSkillRun runFor(String root, String host, SkillLog log) {
    final paths = AiPaths(
      root: root,
      host: host,
      git: SkillGit(log, environment: environment, root: root),
    );
    final drivers = AiMergeDrivers(
      paths,
      skillsLib: skillsLib ?? p.join(root, '.claude', 'skills', '_lib'),
      environment: environment,
    );
    return AiSkillRun(
      paths: paths,
      drivers: drivers,
      driverCheck: driverCheck,
      hotFiles: hotFiles ?? aiLsofHotFiles,
      environment: env,
      hostname: snapshotHost,
      now: now,
    );
  }
}

/// `buildkit :skill-ai-quests rows|check <ai> [--workspace W]`.
class SkillAiQuestsExecutor extends SkillAiExecutor {
  SkillAiQuestsExecutor({super.out, super.err});

  @override
  String get command => 'skill-ai-quests';

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final positionals = args.commandArgs[command]?.positionalArgs ?? const [];
    final ws = args.optionsFor(command)['workspace'];
    final argv = [
      ...positionals,
      if (ws != null && ws != true) ...['--workspace', '$ws'],
    ];
    final code = aiQuestsMain(argv, out ?? stdout, err ?? stderr);
    return _exit(code, command);
  }
}

/// `buildkit :skill-todo-corpus-sweep` (`report_todo_corpus_sweep.sh`).
class SkillTodoCorpusSweepExecutor extends SkillAiExecutor {
  SkillTodoCorpusSweepExecutor({super.out, super.environment, super.hostname});

  @override
  String get command => 'skill-todo-corpus-sweep';

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    // `2>&1`: every line on stdout.
    final log = SkillLog(out: sink, err: sink);
    final from = start(args);
    final root = skillTomRoot(from, env);
    String? ai;
    if (root != null) {
      String host;
      try {
        host = skillCurrentMachine(root, hostname: hostname);
      } on FleetSetupMissing {
        host = '';
      }
      final git = SkillGit(
        SkillLog(out: sink, err: StringBuffer()),
        environment: environment,
        root: root,
      );
      ai = AiPaths(root: root, host: host, git: git).eachAiClone()?.firstOrNull;
    }
    await AiTodoCorpus(
      SkillGit(log, environment: environment, root: root),
      environment: env,
    ).report(ai, root);
    return const ToolResult.success();
  }
}
