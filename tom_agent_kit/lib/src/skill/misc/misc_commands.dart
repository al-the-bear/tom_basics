/// The fleet-skill commands of the area `misc` (build_tom 04_wst2): their
/// definitions and executors, wired into agentkit by
/// `agentkit_commands.dart` and `agentkit_executors.dart`.
///
/// * `:skill-clone` — `tom_clone` ([SkillClone]);
/// * `:skill-release` — `tom_release` ([SkillRelease]);
/// * `:skill-pull-binaries` — `tom_pull_binaries` ([SkillPullBinaries]);
/// * `:skill-app-locks` — `tom_app_locks` ([SkillAppLocks]).
///
/// What `tom_workspaces.sh` and `tom_setup_workspace.sh` do beyond
/// `:skill-workspaces` and `:skill-setup-workspace` is in
/// [skillWorkspacesSkill] and [skillSetupWorkspaceSkill], with the readers
/// [skillWorkspacesRequestOf] and [skillSetupRequestOf] their executors
/// call.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../agentkit_commands.dart' show fleetSkillsGroup;
import '../ai/ai_support.dart';
import '../code/skill_git.dart';
import '../code/skill_log.dart';
import '../code/skill_repo_steps.dart';
import '../fleet_run/fleet_run_commands.dart' show SkillPullExecutor;
import '../skill_messages.dart' show skillUsageExitCode;
import 'misc_support.dart';
import 'skill_app_locks.dart';
import 'skill_clone.dart';
import 'skill_pull_binaries.dart';
import 'skill_release.dart';
import 'skill_setup_workspace_skill.dart';
import 'skill_workspaces_skill.dart';

export 'skill_app_locks.dart';
export 'skill_clone.dart';
export 'skill_pull_binaries.dart';
export 'skill_release.dart';
export 'skill_setup_workspace_skill.dart';
export 'skill_workspaces_skill.dart';

const _quiet = OptionDefinition.flag(
  name: 'quiet',
  description: 'No [info] lines (warnings, errors and steps stay)',
);

/// `:skill-clone`.
const skillCloneCommand = CommandDefinition(
  name: 'skill-clone',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      "A new machine's tree of independent clones set up from repos.yaml, as "
      'tom_clone does',
  details: '''
The skill tom_clone (positional: the target folder).

1. A target that exists with content is refused (an empty folder is fine),
   and a target in a …_wsnew test folder without that folder's
   GIT_CONFIG_GLOBAL.
2. The root is cloned from --url and put on repos.yaml's root: branch. This
   machine is --host (written to .tom/machine_id, kept out of the clone's
   status), else TOM_REPOS_HOST, else the host of the root's .tom/fleet.yaml
   whose hostnames match; when none names it the run stops (exit 2).
3. The workspaces (kind: workspace), round by round, so the entries their
   own repos.yaml lists are known; then tom_binaries, the entries whose
   folders hold it first.
4. Every other entry for this host: tom_binaries/tom/<platform>/wssetup
   (--only handed on), else entry by entry (named in the output).
5. The _ai clone, the plain AI-state clones, the links, the repo-based
   quests of _ai this machine lacks (--workspace: only those
   _ai/workspaces/<name>.yaml picks), the merge drivers (registered, the
   _ai ones probed) and every clone's hooks.
6. The report: every entry for this host cloned or not, then the last 15
   lines of tom_repos --check on the new tree.

--dry-run names what would run and clones nothing.
''',
  exitCodes: {
    0: 'the tree is complete',
    1: 'something failed (named)',
    2: 'a usage error or a refusal (a taken target, an unguarded test folder, this machine unnamed)',
  },
  options: [
    OptionDefinition.option(
      name: 'url',
      description: "The root repository's origin URL",
      valueName: 'url',
    ),
    OptionDefinition.option(
      name: 'host',
      description: "This machine's fleet id (written to .tom/machine_id)",
      valueName: 'id',
    ),
    OptionDefinition.multi(
      name: 'only',
      description:
          'An entry cloned although it is on-demand (hosts: []) or another host\'s; repeatable',
      valueName: 'path',
    ),
    OptionDefinition.option(
      name: 'workspace',
      description:
          'Only the repo-based quests _ai/workspaces/<name>.yaml picks',
      valueName: 'name',
    ),
    _quiet,
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-clone ~/Code/al_the_bear --url git@github.com:me/al_the_bear.git --host mbp',
    'buildkit :skill-clone ~/Code/al_the_bear --url git@github.com:me/al_the_bear.git --only up/ondemand',
    'buildkit :skill-clone ~/Code/al_the_bear --url git@github.com:me/al_the_bear.git --dry-run',
  ],
);

/// `:skill-release`.
const skillReleaseCommand = CommandDefinition(
  name: 'skill-release',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      "A workspace folder's public code repositories published as one commit "
      'in a release repository, as tom_release does',
  details: '''
The skill tom_release (positional: the workspace folder by its name, `root`
for the whole tree).

Into a release go repos.yaml's code (and workspace) entries at or below the
workspace folder that are cloned here and public on GitHub (gh, or the file
TOM_RELEASE_VISIBILITY names); never forks, upstreams, _ai, tom_binaries,
anything below an xternal/external folder, or a private repository (the
workspace folder's own goes in with own_repository: true in its
.tom/release.yaml, which also takes exclude: and allow: fleet_names / gitleaks).

1. tom_pull (unless --no-pull); then each repository on its branch,
   committed and pushed, else the run is refused (a dry run names it, builds
   the folder anyway and ends with exit 1).
2. The release repository's tree emptied (all but .git), each repository's
   committed tree exported at its path (git archive HEAD), shallowest first.
3. The checks: fleet-private names (not with --private) and gitleaks
   (--allow REGEX: known false positives).
4. RELEASE.yaml; then commit `release v<n> <timestamp>`, tag v<n>, push
   (never forced).

--dry-run builds the release in a plain folder (--out, default
<root's parent>/<workspace>_release_dryrun) and shows the difference to the
last release; no repository is written. Requires git, gitleaks and gh.
''',
  exitCodes: {
    0: 'released, the dry run is clean, or nothing changed since the last release',
    1: 'a check refused the run (named)',
    2: 'a usage error, no such workspace, a missing tool or release repository',
  },
  options: [
    OptionDefinition.option(
      name: 'out',
      description: '--dry-run: the folder the release is built in',
      valueName: 'dir',
    ),
    OptionDefinition.flag(
      name: 'no-pull',
      description: 'No tom_pull first (the repositories are still checked)',
    ),
    OptionDefinition.option(
      name: 'allow',
      description:
          'gitleaks findings whose matched text matches it are known false positives',
      valueName: 'regex',
    ),
    OptionDefinition.option(
      name: 'release-dir',
      description:
          "The release repository's clone (default <root's parent>/<workspace>_release)",
      valueName: 'dir',
    ),
    OptionDefinition.option(
      name: 'release-url',
      description:
          "Its origin (default the root's GitHub owner + <workspace>_release)",
      valueName: 'url',
    ),
    OptionDefinition.flag(
      name: 'private',
      description: 'The release repository is private: no fleet-name check',
    ),
    _quiet,
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-release root --dry-run',
    'buildkit :skill-release tom_agent_container',
    'buildkit :skill-release root --no-pull --allow "EXAMPLE_KEY"',
  ],
);

/// `:skill-pull-binaries`.
const skillPullBinariesCommand = CommandDefinition(
  name: 'skill-pull-binaries',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'tom_binaries synced with "latest wins" (fetched, reset to origin), as '
      'tom_pull_binaries does',
  details: '''
The skill tom_pull_binaries on this host's kind: binaries entry: fetched,
then reset hard to origin/<default branch> (uncommitted files are
discarded). Refused while the clone holds commits origin lacks (a build
whose push failed: push it with tom_push_binaries) and when its history is
unrelated to origin's (origin recreated: delete and clone it fresh). A
missing clone is skipped. --dry-run shows the commands.
''',
  exitCodes: {
    0: 'at origin, or not cloned',
    1: 'a fetch or reset failed, or the clone was refused (named)',
    2: 'no fleet setup naming this machine',
  },
  options: [_quiet],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-pull-binaries',
    'buildkit :skill-pull-binaries --dry-run',
  ],
);

/// `:skill-app-locks`.
const skillAppLocksCommand = CommandDefinition(
  name: 'skill-app-locks',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'The tracked pubspec.lock files kept to the derived rule, as '
      'tom_app_locks does (the rule of buildkit :locks)',
  details: '''
The skill tom_app_locks over the root and this host's cloned code and fork
entries (deepest first, the root last): application packages (a tracked
bin/*.dart, or a Flutter app) track their lock, libraries keep it ignored.

--check (default) exit 1 naming each application whose lock is ignored or
           untracked. Read-only.
--apply    write `!/pubspec.lock` (anchored) into the package .gitignore
           where it is missing. Commits nothing.
--enforce  `dart|flutter pub get --enforce-lockfile` per tracked
           application lock; a lock that does not match fails.
--refresh  where --enforce-lockfile fails, `pub get` (never upgrades) and
           name each lock it rewrote.
--upgrade-for <package>
           `pub upgrade` in the package and every application depending on
           it, then each tracked lock it changed as `LOCK <repository> TAB
           <lock>`; --dry-run names the packages and runs nothing.

The same rule as buildkit :locks, with the skill's walk and texts; :locks
also judges the locks against pub.dev.
''',
  exitCodes: {
    0: 'ok',
    1: 'a problem found (named)',
    2: 'a usage error, no fleet setup, or the test-tree guard refused',
  },
  options: [
    OptionDefinition.flag(
      name: 'check',
      description: 'The rule checked (default)',
    ),
    OptionDefinition.flag(
      name: 'apply',
      description: 'The re-includes written',
    ),
    OptionDefinition.flag(
      name: 'enforce',
      description: 'pub get --enforce-lockfile per tracked application lock',
    ),
    OptionDefinition.flag(
      name: 'refresh',
      description: 'pub get where --enforce-lockfile fails',
    ),
    OptionDefinition.option(
      name: 'upgrade-for',
      description: 'pub upgrade in the package and its dependent applications',
      valueName: 'package',
    ),
    _quiet,
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-app-locks',
    'buildkit :skill-app-locks --apply',
    'buildkit :skill-app-locks --upgrade-for tom_ai/basics/tom_build_base --dry-run',
  ],
);

/// The command definitions of the area, each with `group: fleetSkillsGroup`.
const List<CommandDefinition> miscSkillCommands = [
  skillCloneCommand,
  skillReleaseCommand,
  skillPullBinariesCommand,
  skillAppLocksCommand,
];

/// The executors of the area, by command name.
Map<String, CommandExecutor> miscSkillExecutors() => {
  'skill-clone': SkillCloneExecutor(),
  'skill-release': SkillReleaseExecutor(),
  'skill-pull-binaries': SkillPullBinariesExecutor(),
  'skill-app-locks': SkillAppLocksExecutor(),
};

/// `buildkit :skill-clone` (`tom_clone`).
class SkillCloneExecutor extends MiscSkillExecutor {
  SkillCloneExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.skillsLib,
    super.workingDirectory,
    this.platform,
    this.platformGiven = false,
  });

  /// The wssetup platform (tests); with [platformGiven], null is none.
  final ({String platform, String exe})? platform;
  final bool platformGiven;

  @override
  String get command => 'skill-clone';
  @override
  String get skill => skillCloneName;

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = logFor(args);
    final pos = positionals(args);
    if (pos.length > 1) {
      log.error('$skillCloneName: one target only');
      return miscExit(2, command);
    }
    final url = value(args, 'url');
    if (pos.isEmpty || url == null) {
      log.error(skillCloneUsage);
      return miscExit(2, command);
    }
    final target = p.isAbsolute(pos.single)
        ? pos.single
        : p.join(cwd, pos.single);
    final code = await SkillClone(
      request: (
        target: target,
        url: url,
        host: value(args, 'host'),
        only: values(args, 'only'),
        workspace: value(args, 'workspace'),
      ),
      log: log,
      environment: env,
      skillsLib: skillsLib,
      hostname: hostname,
      platform: platform,
      platformGiven: platformGiven,
    ).run();
    return miscExit(code, command);
  }
}

/// `buildkit :skill-release` (`tom_release`).
class SkillReleaseExecutor extends MiscSkillExecutor {
  SkillReleaseExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.skillsLib,
    super.workingDirectory,
    this.pull,
    this.now,
  });

  /// `tom_pull` (tests); default `:skill-pull` in-process.
  final SkillReleasePull? pull;
  final DateTime? now;

  @override
  String get command => 'skill-release';
  @override
  String get skill => skillReleaseName;

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = logFor(args);
    final pos = positionals(args);
    if (pos.length > 1) {
      log.error('$skillReleaseName: one workspace only (${pos[0]}, ${pos[1]})');
      return miscExit(2, command);
    }
    final setup = fleetSetup(args, log);
    if (setup == null) return miscExit(2, command);
    if (pos.isEmpty) {
      log.error(
        "$skillReleaseName: name the workspace (root, or a workspace folder's name); --help says more",
      );
      return miscExit(2, command);
    }
    if (!guard(setup.root, log)) return miscExit(2, command);
    for (final tool in const ['git', 'gitleaks']) {
      if (aiWhich(tool, env) == null) {
        log.error('$skillReleaseName: $tool not found (brew install $tool)');
        return miscExit(2, command);
      }
    }
    if ((env['TOM_RELEASE_VISIBILITY'] ?? '').isEmpty &&
        aiWhich('gh', env) == null) {
      log.error(
        '$skillReleaseName: gh not found - it tells which repositories are public',
      );
      return miscExit(2, command);
    }
    final steps = stepsFor(setup.root, setup.host, log);
    final code = await SkillRelease(
      request: (
        workspace: pos.single,
        out: _abs(value(args, 'out')),
        noPull: flag(args, 'no-pull'),
        allow: value(args, 'allow') ?? '',
        releaseDir: _abs(value(args, 'release-dir')),
        releaseUrl: value(args, 'release-url'),
        private: flag(args, 'private'),
      ),
      steps: steps,
      log: log,
      environment: env,
      workingDirectory: cwd,
      pull: pull ?? () => _pullInProcess(setup.root),
      now: now,
    ).run();
    return miscExit(code, command);
  }

  String? _abs(String? path) =>
      path == null || p.isAbsolute(path) ? path : p.join(cwd, path);

  Future<int> _pullInProcess(String root) async {
    final r =
        await SkillPullExecutor(
          out: out,
          err: err,
          environment: environment,
          hostname: hostname,
        ).executeWithoutTraversal(
          CliArgs(
            root: root,
            commandArgs: {
              'skill-pull': const PerCommandArgs(commandName: 'skill-pull'),
            },
          ),
        );
    return r.exitCode;
  }
}

/// `buildkit :skill-pull-binaries` (`tom_pull_binaries`).
class SkillPullBinariesExecutor extends MiscSkillExecutor {
  SkillPullBinariesExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
  });

  @override
  String get command => 'skill-pull-binaries';
  @override
  String get skill => skillPullBinariesName;

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = logFor(args);
    final setup = fleetSetup(args, log);
    if (setup == null) return miscExit(2, command);
    final code = await SkillPullBinaries(
      root: setup.root,
      host: setup.host,
      git: SkillGit(log, environment: environment, root: setup.root),
    ).run();
    return miscExit(code, command);
  }
}

/// `buildkit :skill-app-locks` (`tom_app_locks`).
class SkillAppLocksExecutor extends MiscSkillExecutor {
  SkillAppLocksExecutor({
    super.out,
    super.err,
    super.environment,
    super.hostname,
    super.locksRunner,
    super.workingDirectory,
  });

  @override
  String get command => 'skill-app-locks';
  @override
  String get skill => skillAppLocksName;

  /// The mode of the command line. The script takes the last mode flag;
  /// buildkit's options keep no order, so the later in this list wins:
  /// check, apply, enforce, refresh, upgrade-for.
  SkillAppLocksMode modeOf(CliArgs args) {
    if (value(args, 'upgrade-for') != null) return SkillAppLocksMode.upgradeFor;
    for (final m in const [
      (SkillAppLocksMode.refresh, 'refresh'),
      (SkillAppLocksMode.enforce, 'enforce'),
      (SkillAppLocksMode.apply, 'apply'),
    ]) {
      if (flag(args, m.$2)) return m.$1;
    }
    return SkillAppLocksMode.check;
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = logFor(args);
    final mode = modeOf(args);
    String? target;
    if (mode == SkillAppLocksMode.upgradeFor ||
        args.optionsFor(command)['upgrade-for'] == true) {
      final given = value(args, 'upgrade-for') ?? '';
      final abs = given.isEmpty
          ? ''
          : (p.isAbsolute(given) ? given : p.join(cwd, given));
      if (given.isEmpty || !File(p.join(abs, 'pubspec.yaml')).existsSync()) {
        log.error(
          "$skillAppLocksName: --upgrade-for needs a Dart package folder (with pubspec.yaml): '$given'",
        );
        return miscExit(2, command);
      }
      target = p.normalize(abs);
    }
    final setup = fleetSetup(args, log);
    if (setup == null) return miscExit(2, command);
    if (!guard(setup.root, log)) return miscExit(2, command);
    final steps = stepsFor(setup.root, setup.host, log);
    final List<String> repos;
    try {
      repos = skillAppLocksRepositories(steps);
    } on SkillReposUnreadable catch (e) {
      if (e.message != null) log.err.writeln(e.message);
      log.error('$skillAppLocksName: could not read repos.yaml');
      return miscExit(2, command);
    }
    final locks = SkillAppLocks(
      ws: setup.root,
      repos: repos,
      out: log.out,
      runner: locksRunner,
    );
    final code = target != null
        ? await locks.upgradeFor(target, dryRun: args.dryRun)
        : await locks.run(mode);
    return miscExit(code, command);
  }
}

/// The `tom_workspaces.sh` command line as `:skill-workspaces` parses it
/// (with the options `--list`, `--add` declared): what [skillWorkspacesSkill]
/// takes. [command] is the command's name.
SkillWorkspacesRequest skillWorkspacesRequestOf(
  CliArgs args, [
  String command = 'skill-workspaces',
]) {
  final o = args.optionsFor(command);
  String? v(String name) => miscValue(o[name]);
  return (
    list: o['list'] == true,
    json: o['json'] == true,
    add: o['add'] == true ? '' : v('add'),
    register: v('register'),
    url: v('url'),
    remove: v('remove'),
    yesDelete: v('yes-delete'),
    resolve: v('resolve'),
    description: v('description'),
    branch: v('branch'),
    host: v('host'),
    extra: args.commandArgs[command]?.positionalArgs ?? const [],
  );
}

/// Whether `:skill-workspaces`' command line is the skill's (it names
/// `--list` or `--add`, a positional, or nothing at all): the executor then
/// hands it to [skillWorkspacesSkill].
bool skillWorkspacesIsSkillLine(SkillWorkspacesRequest r) =>
    r.list || r.add != null || r.extra.isNotEmpty || skillWorkspacesNoAction(r);

/// The `tom_setup_workspace.sh` command line as `:skill-setup-workspace`
/// parses it (with `--show`, `--this-host`, `--check`, `--root-url`,
/// `--branch` declared); null when it is the library's (`--query`).
SkillSetupRequest? skillSetupRequestOf(
  CliArgs args, [
  String command = 'skill-setup-workspace',
]) {
  final o = args.optionsFor(command);
  if (miscValue(o['query']) != null) return null;
  String? v(String name) => miscValue(o[name]);
  final mode = v('root-url') != null || o['root-url'] == true
      ? SkillSetupMode.rootUrl
      : v('write') != null || o['write'] == true
      ? SkillSetupMode.write
      : o['check'] == true
      ? SkillSetupMode.check
      : o['this-host'] == true
      ? SkillSetupMode.thisHost
      : SkillSetupMode.show;
  return (
    mode: mode,
    json: v('write'),
    url: v('root-url'),
    branch: v('branch') ?? 'main',
  );
}

/// Runs [skillSetupWorkspaceSkill] for an executor: the root from `-R` or
/// the folder started in, the log of the run.
ToolResult skillSetupWorkspaceRun(
  CliArgs args,
  SkillSetupRequest r, {
  StringSink? out,
  StringSink? err,
  Map<String, String>? environment,
  String? hostname,
}) {
  final log = SkillLog(
    out: out,
    err: err,
    dryRun: args.dryRun,
    quiet: args.optionsFor('skill-setup-workspace')['quiet'] == true,
  );
  final code = skillSetupWorkspaceSkill(
    r,
    start: p.normalize(p.absolute(args.root ?? Directory.current.path)),
    log: log,
    environment: environment,
    hostname: hostname,
  );
  return miscExit(code, 'skill-setup-workspace');
}

/// Runs [skillWorkspacesSkill] for an executor.
Future<ToolResult> skillWorkspacesRun(
  CliArgs args,
  SkillWorkspacesRequest r, {
  StringSink? out,
  StringSink? err,
  Map<String, String>? environment,
  String? hostname,
}) async {
  final log = SkillLog(
    out: out,
    err: err,
    dryRun: args.dryRun,
    quiet: args.optionsFor('skill-workspaces')['quiet'] == true,
  );
  final code = await skillWorkspacesSkill(
    r,
    start: p.normalize(p.absolute(args.root ?? Directory.current.path)),
    log: log,
    environment: environment,
    hostname: hostname,
  );
  return miscExit(code, 'skill-workspaces');
}
