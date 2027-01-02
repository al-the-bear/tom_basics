/// The fleet-skill commands of the area `code` (build_tom 04_wst2): their
/// definitions and executors, wired into buildkit by
/// `buildkit_tool.dart` and `buildkit_executors.dart`.
///
/// * `:skill-pull-code` — `tom_pull_code` ([SkillPullCode]);
/// * `:skill-push-code` — `tom_push_code` ([SkillPushCode]);
/// * `:skill-local-push` — `tom_local_push` ([SkillLocalPush]).
///
/// Each runs the skill's preamble first (the fleet setup, the test-tree
/// guard, the root), then the skill, with its texts on the same streams and
/// its exit codes.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../dirty/dirty_preflight.dart' show skillDirtyPreflightHook;

import '../../buildkit_tool.dart' show fleetSkillsGroup;
import '../../executors/locks_executor.dart';
import '../skill_fleet.dart';
import '../skill_messages.dart' show skillUsageExitCode;
import 'skill_artefacts.dart' show SkillTargets;
import 'skill_code_pull.dart';
import 'skill_code_push.dart';
import 'skill_git.dart';
import 'skill_log.dart';
import 'skill_repo_steps.dart';

const _quiet = OptionDefinition.flag(
  name: 'quiet',
  description: 'No [info] lines (warnings, errors and steps stay)',
);

/// `:skill-pull-code`.
const skillPullCodeCommand = CommandDefinition(
  name: 'skill-pull-code',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'The code others published taken in and the upstreams put at their pin, '
      'per repository of repos.yaml, as tom_pull_code does',
  details: '''
The skill tom_pull_code: the root (it holds repos.yaml) first, then every
code, fork and upstream entry of this host, each on its own.

1. A missing entry is cloned (on its branch, an upstream at its pin); an entry
   whose path changed is found at its old place by its url and moved.
2. Per code and fork repository: an origin that differs from repos.yaml is
   re-pointed (never in a test tree), a clone whose origin history was replaced
   is named and left, the clone is put back on its manifest branch, then
   fast-forwarded. A diverged branch is merged when nothing tracked is
   uncommitted (a fork never); a conflict is aborted for that repository. A
   merge commit stays local (tom_local_push or a reconcile publishes it).
3. Per upstream: checked out at its pin.
4. Entries a pulled repos.yaml added are walked the same way.

A missing merge driver for generated files is registered first. --dry-run
shows the commands that would change something.

The rules for pull and reconcile (the root's repo_skills.md § 2.4):

- rule 6: a run on its own that finds real changes here (uncommitted files
  that are no build artefacts and not untracked, or local commits with real
  changes on no remote) stops before anything moves, with exit 3 and the
  tom_dirty_work decision document (--dirty=ask, the default); --dirty=hold
  pulls around them; under a fleet run (TOM_FR_FLEET_RUN=1) the orchestrator
  asked already;
- rule 3: --targets=<file> (`<repository path> TAB <commit>`) takes the
  recorded commit per repository when it is on origin, else origin/<branch>
  (named);
- rule 5: a conflict of real changes is aborted, nothing changed, printed as
  `TOM_CONFLICT <repo> <file> <ours> <theirs> <base>`; a run on its own puts
  the conflicts into the decision document;
- rule 8: untracked files are reported, never committed.
''',
  exitCodes: {
    0: 'every repository pulled (or nothing to do)',
    1: 'a repository failed or was left (each named)',
    2: 'a usage error, no fleet setup, or the test-tree guard refused',
    3: 'a decision is needed: real changes before the pull, or conflicts that are its only failures',
  },
  options: [
    OptionDefinition.option(
      name: 'dirty',
      description: 'ask (default): stop for a decision on real changes here; hold: pull around them; usual: pull around them when the usual rules cover every group (repo_skills.md § 2.5)',
      valueName: 'ask|hold|usual',
    ),
    OptionDefinition.option(
      name: 'targets',
      description: 'Take the commit the driver recorded per repository (<repository path> TAB <commit> per line) instead of the newest origin/<branch>',
      valueName: 'file',
    ),
    _quiet,
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-pull-code',
    'buildkit :skill-pull-code --dry-run',
    'buildkit :skill-pull-code --quiet',
    'buildkit :skill-pull-code --dirty=hold --targets=ztmp/targets.tsv',
  ],
);

/// `:skill-push-code`.
const skillPushCodeCommand = CommandDefinition(
  name: 'skill-push-code',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'Hand-committed code published per repository as tom_push_code does: '
      'uncommitted work named, never staged',
  details: '''
The skill tom_push_code, over this host's code and fork entries and the root.

0. The lock safety net: a modified tracked application pubspec.lock whose
   `pub get --enforce-lockfile` passes is committed as `Locks: refresh (<host>)`
   (buildkit :locks --commit-dirty); one that fails stays uncommitted, named.
1. Per repository: its uncommitted paths and its commits origin lacks.
2. An uncommitted .env, *.pem or credentials.* refuses the run (exit 2).
3. Uncommitted work is named and never staged; commit it, then run again.
4. Every repository with unpushed commits is pushed: a detached clone put
   back on its branch first; the checked-out branch pushed (a branch origin
   does not have is only named); a rejected push merged and retried once,
   never forced.
''',
  exitCodes: {
    0: 'everything pushed and nothing uncommitted',
    1: 'a push failed or uncommitted work was named',
    2: 'a usage error, no fleet setup, the test-tree guard or the secret scan refused',
  },
  options: [_quiet],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-push-code',
    'buildkit :skill-push-code --dry-run',
  ],
);

/// `:skill-local-push`.
const skillLocalPushCommand = CommandDefinition(
  name: 'skill-local-push',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      "This machine's committed work pushed per repository as tom_local_push "
      'does; uncommitted work asked about, held or committed',
  details: '''
The skill tom_local_push, over this host's code and fork entries and the root
(positional: one commit message for --dirty=commit-all).

1. A clone on a detached HEAD is put back on its manifest branch (a fork only
   fast-forwarded); a clone on another branch than repos.yaml's is left there
   and named, not pushed.
2. Uncommitted work: --dirty=ask (default) stops first with exit 3 and the
   decision document; --dirty=hold pushes the committed work and leaves the
   rest; --dirty=commit-all commits it by path (secret-guarded, never the _ai
   clone or a nested clone) with the message, or `chore: local push - commit
   local work in <repo> on <host> at <iso>`.
3. The checked-out branch is pushed; a rejected push merged and retried once,
   never forced. Upstreams are not touched.

The lock safety net runs first (buildkit :locks --commit-dirty).
''',
  exitCodes: {
    0: 'everything pushed (or nothing to do)',
    1: 'a re-attach, commit or push failed (the repository named)',
    2: 'a usage error, no fleet setup, or the test-tree guard refused',
    3: 'a decision is needed on uncommitted work; nothing committed or pushed',
  },
  options: [
    OptionDefinition.option(
      name: 'dirty',
      description: 'ask (default): stop for a decision; hold: leave it; usual: leave it when the usual rules cover every group (repo_skills.md § 2.5); commit-all: commit it by path',
      valueName: 'ask|hold|usual|commit-all',
    ),
    _quiet,
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-local-push',
    'buildkit :skill-local-push --dirty=hold',
    'buildkit :skill-local-push --dirty=commit-all "wip: experiments"',
  ],
);

/// The command definitions of the area, each with `group: fleetSkillsGroup`.
const List<CommandDefinition> codeSkillCommands = [
  skillPullCodeCommand,
  skillPushCodeCommand,
  skillLocalPushCommand,
];

/// The executors of the area, by command name.
Map<String, CommandExecutor> codeSkillExecutors() => {
  'skill-pull-code': SkillPullCodeExecutor(),
  'skill-push-code': SkillPushCodeExecutor(),
  'skill-local-push': SkillLocalPushExecutor(),
};

ToolResult _exit(int code, String command) => code == 0
    ? const ToolResult.success()
    : ToolResult.failure(':$command: exit $code', exitCode: code);

/// What every executor of the area shares: the injected streams and
/// environment, the preamble (`tom_parse_flags` / `tom_require_fleet_setup`,
/// `tom_refuse_unguarded_test_tree`, `tom_root`) and the steps it builds.
abstract class SkillCodeExecutor extends CommandExecutor {
  SkillCodeExecutor({
    this.out,
    this.err,
    this.environment,
    this.hostname,
    this.skillsLib,
    this.locksRunner,
  });

  /// stdout and stderr (tests).
  final StringSink? out;
  final StringSink? err;

  /// The environment the skill reads and git runs with (tests: hermetic).
  final Map<String, String>? environment;

  /// This machine's host name for the fleet setup (tests).
  final String? hostname;

  /// The skills' library (default the root's `.claude/skills/_lib`).
  final String? skillsLib;

  /// How the lock safety net runs `pub get` (tests: a stub).
  final LocksProcessRunner? locksRunner;

  /// The command's name, without the colon.
  String get command;

  /// The skill's name in its messages.
  String get skill;

  /// The options the command declares.
  Set<String> get declared => const {'quiet'};

  Map<String, String> get env => environment ?? Platform.environment;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':$command runs over the whole tree, without the traversal',
      );

  /// The arguments the command does not know: `--name[=value]` and the
  /// positionals beyond [positionalsAllowed].
  List<String> unknownArguments(CliArgs args, {int positionalsAllowed = 0}) {
    final opts = args.optionsFor(command);
    final positionals = args.commandArgs[command]?.positionalArgs ?? const [];
    return [
      for (final e in opts.entries)
        if (!declared.contains(e.key))
          e.value == true ? '--${e.key}' : '--${e.key}=${e.value}',
      ...positionals.skip(positionalsAllowed),
    ];
  }

  /// The skill's log for [args].
  SkillLog logFor(CliArgs args) => SkillLog(
    out: out,
    err: err,
    dryRun: args.dryRun,
    quiet: args.optionsFor(command)['quiet'] == true,
  );

  /// `tom_require_fleet_setup`: the root and this host, or null after the
  /// error line (the skill exits 2).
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

  /// `tom_refuse_unguarded_test_tree`: `true` when the run may go on, else
  /// after the guard's lines (the skill exits 2).
  bool guard(String root, SkillLog log) {
    final refusal = skillTestTreeRefusal(root, env, who: skill);
    refusal?.forEach(log.error);
    return refusal == null;
  }

  /// The steps of one run on [root] as [host].
  SkillRepoSteps stepsFor(String root, String host, SkillLog log) =>
      SkillRepoSteps(
        root: root,
        host: host,
        git: SkillGit(log, environment: environment, root: root),
        environment: env,
        skillsLib: skillsLib,
        locksRunner: locksRunner,
      );

  /// The preamble of `tom_pull_code` and `tom_push_code`, then [body].
  Future<ToolResult> runSkill(
    CliArgs args,
    Future<int> Function(SkillRepoSteps steps) body,
  ) async {
    final log = logFor(args);
    final setup = fleetSetup(args, log);
    if (setup == null) return _exit(2, command);
    final unknown = unknownArguments(args);
    if (unknown.isNotEmpty) {
      log.error('$skill: unknown argument(s): ${unknown.join(' ')}');
      return _exit(2, command);
    }
    if (!guard(setup.root, log)) return _exit(2, command);
    return _exit(await body(stepsFor(setup.root, setup.host, log)), command);
  }
}

/// `buildkit :skill-pull-code` (`tom_pull_code`).
class SkillPullCodeExecutor extends SkillCodeExecutor {
  SkillPullCodeExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.skillsLib,
    super.locksRunner,
  });

  @override
  String get command => 'skill-pull-code';
  @override
  String get skill => skillPullCodeName;
  @override
  Set<String> get declared => const {'quiet', 'dirty', 'targets'};

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) =>
      runSkill(args, (steps) async {
        final opts = args.optionsFor(command);
        final dirty = opts['dirty'] == null ? 'ask' : '${opts['dirty']}';
        if (!skillPullCodeDirtyModes.contains(dirty)) {
          steps.log.error('$skill: --dirty must be ask, hold or usual');
          return 2;
        }
        SkillTargets? targets;
        final given = opts['targets'];
        if (given != null) {
          final file = p.isAbsolute('$given')
              ? '$given'
              : p.join(steps.root, '$given');
          try {
            targets = SkillTargets.read(file);
          } on FileSystemException {
            steps.log.error('$skill: --targets file not readable: $file');
            return 2;
          } on FormatException catch (e) {
            steps.log.error('$skill: ${e.message}');
            return 2;
          }
        }
        return SkillPullCode(steps, dirty: dirty, targets: targets).run();
      });
}

/// `buildkit :skill-push-code` (`tom_push_code`).
class SkillPushCodeExecutor extends SkillCodeExecutor {
  SkillPushCodeExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.skillsLib,
    super.locksRunner,
  });

  @override
  String get command => 'skill-push-code';
  @override
  String get skill => skillPushCodeName;

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) =>
      runSkill(args, (steps) => SkillPushCode(steps).run());
}

/// `buildkit :skill-local-push` (`tom_local_push`).
class SkillLocalPushExecutor extends SkillCodeExecutor {
  SkillLocalPushExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.skillsLib,
    super.locksRunner,
    this.preflight,
    this.now,
  });

  /// The dirty-work preflight of `--dirty=ask`; default the area `dirty`'s
  /// `tom_dw_local_preflight` ([skillDirtyPreflightHook]).
  final SkillDirtyPreflight? preflight;
  final DateTime? now;

  @override
  String get command => 'skill-local-push';
  @override
  String get skill => skillLocalPushName;
  @override
  Set<String> get declared => const {'quiet', 'dirty'};

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = logFor(args);
    final given = args.optionsFor(command)['dirty'];
    final dirty = given == null ? 'ask' : '$given';
    if (!skillLocalPushDirtyModes.contains(dirty)) {
      log.error(
        "$skill: --dirty must be ask, hold, usual or commit-all (got '$dirty')",
      );
      return _exit(2, command);
    }
    final setup = fleetSetup(args, log);
    if (setup == null) return _exit(2, command);
    final unknown = unknownArguments(args, positionalsAllowed: 1);
    final positionals = args.commandArgs[command]?.positionalArgs ?? const [];
    if (positionals.length > 1) {
      log.error('$skill: one commit message at most');
      return _exit(2, command);
    }
    final message = positionals.firstOrNull;
    if (unknown.isNotEmpty || (message?.startsWith('-') ?? false)) {
      log.error("$skill: unknown option '${message ?? unknown.first}'");
      return _exit(2, command);
    }
    if (!guard(setup.root, log)) return _exit(2, command);
    final code = await SkillLocalPush(
      stepsFor(setup.root, setup.host, log),
      dirty: dirty,
      message: message == null || message.isEmpty ? null : message,
      preflight:
          preflight ??
          skillDirtyPreflightHook(
            root: setup.root,
            host: setup.host,
            log: log,
            environment: environment,
            hostname: hostname,
          ),
      now: now,
    ).run();
    return _exit(code, command);
  }
}
