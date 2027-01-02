/// `buildkit :ws-install` — its definition and executor (build_tom 04_wst4).
library;

import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../skill/code/skill_log.dart';
import 'ws_install.dart';

/// `:ws-install`.
const wsinstallCommand = CommandDefinition(
  name: 'ws-install',
  description:
      'Set up a new host\'s tree from the root\'s repository: the root, the '
      'workspaces, every entry, the _ai state and links, hooks, merge drivers, '
      'entry points and PATH',
  details: '''
The second of a new host's two steps:

  1. git clone <tom_binaries url>
  2. <tom_binaries>/tom/<platform>/buildkit :ws-install <url> <target>

Prerequisites first, nothing written before all pass (exit 2): git with a user
name and e-mail; the URL readable (git ls-remote); the target empty or absent
(or this tree: a re-run); the platform one of darwin-arm64, linux-x64,
win32-x64 with its folder in the tom_binaries this buildkit runs from
(--binaries names another clone); free disk space (--min-free-gb, default 5:
repos.yaml estimates no sizes); on Windows the right to create symbolic links.
Node, the Dart SDK and Docker are reported when missing.

Then the root (on its branch, the host id in .tom/machine_id: --host, else
the root's .tom/fleet.yaml), the workspaces round by round, tom_binaries as a
link to the clone this buildkit runs from (where repos.yaml has the entry),
every other entry by wssetup (--only: only these entries, on-demand and
other hosts' ones included), the _ai clone,
the AI-state clones, the links and the repo-based quests (--workspace picks
them), every clone's core.hooksPath, the merge drivers (:merge-drivers
--register and the generated-file drivers), the skills' entry points in
~/.tom/bin (TOM_BIN_DIR), TOM_BINARY_PATH and the PATH block at the top of
~/.zshenv and ~/.bashrc (on Windows the user environment), ~/tac (the folder
holding tom_binaries) when absent, and the report
with the tail of :skill-repos --check.

A re-run on the tree repairs and never pulls: what is cloned is left as it is,
what is missing is cloned, branches are reported, PATH, hooks, drivers and
entry points are written again.
''',
  exitCodes: {
    0: 'the tree is set up (or repaired)',
    1: 'a step failed (each named in the report)',
    2: 'a prerequisite failed or a usage error; nothing written',
  },
  options: [
    OptionDefinition.option(
      name: 'host',
      description:
          "This host's fleet id (default: the root's .tom/fleet.yaml finds it)",
      valueName: 'id',
    ),
    OptionDefinition.multi(
      name: 'only',
      description:
          "Only these entries (also on-demand ones and other hosts'); repeatable",
      valueName: 'path',
    ),
    OptionDefinition.option(
      name: 'workspace',
      description: 'The repo-based quests of this workspace only',
      valueName: 'name',
    ),
    OptionDefinition.option(
      name: 'binaries',
      description:
          'The tom_binaries clone (default: the one this buildkit runs from)',
      valueName: 'dir',
    ),
    OptionDefinition.option(
      name: 'min-free-gb',
      description: 'The least free disk space at the target (default 5)',
      valueName: 'GiB',
    ),
    OptionDefinition.flag(name: 'quiet', description: 'No [info] lines'),
  ],
  examples: [
    'buildkit :ws-install git@github.com:al-the-bear/al_the_bear.git ~/Code/al_the_bear',
    'buildkit -n :ws-install <url> <target>',
  ],
  canRunStandalone: true,
  requiresTraversal: false,
  needsEnvironment: false,
);

/// `:ws-install`.
class WsInstallExecutor extends CommandExecutor {
  WsInstallExecutor({
    this.out,
    this.err,
    this.environment,
    this.platform,
    this.buildkit,
    this.hostname,
    this.skillsLib,
  });
  final StringSink? out;
  final StringSink? err;
  final Map<String, String>? environment;
  final String? platform;
  final String? buildkit;
  final String? hostname;

  /// The skills' library (tests); default the new tree's.
  final String? skillsLib;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':ws-install runs without the traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final opts = args.optionsFor('ws-install');
    final log = SkillLog(
      out: out ?? stdout,
      err: err ?? stderr,
      dryRun: args.dryRun,
      quiet: opts['quiet'] == true,
    );
    final positionals =
        args.commandArgs['ws-install']?.positionalArgs ?? const [];
    if (positionals.length != 2) {
      log.error(
        'usage: buildkit :ws-install <url> <target> [--host <id>] '
        '[--only <path>]... [--workspace <name>] [--dry-run]',
      );
      return ToolResult.failure('usage', exitCode: 2);
    }
    String? str(String k) => opts[k] is String && (opts[k] as String).isNotEmpty
        ? opts[k] as String
        : null;
    final only = switch (opts['only']) {
      final List l => [for (final v in l) '$v'],
      final String s when s.isNotEmpty => [s],
      _ => <String>[],
    };
    final minFree = int.tryParse(str('min-free-gb') ?? '');
    if (str('min-free-gb') != null && minFree == null) {
      log.error('--min-free-gb takes a whole number of GiB');
      return ToolResult.failure('usage', exitCode: 2);
    }
    final code = await WsInstall(
      request: WsInstallRequest(
        url: positionals[0],
        target: positionals[1],
        host: str('host'),
        only: only,
        workspace: str('workspace'),
        dryRun: args.dryRun,
        binaries: str('binaries'),
        minFreeGb: minFree ?? 5,
      ),
      log: log,
      environment: environment,
      platform: platform,
      buildkit: buildkit,
      hostname: hostname,
      skillsLib: skillsLib,
    ).run();
    return code == 0
        ? const ToolResult.success()
        : ToolResult.failure(':ws-install: exit $code', exitCode: code);
  }
}
