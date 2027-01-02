/// The fleet-skill commands of the area `stash` (build_tom 04_wst2): their
/// definitions and executors, wired into agentkit by
/// `agentkit_commands.dart` and `agentkit_executors.dart`.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../agentkit_commands.dart' show fleetSkillsGroup;
import '../skill_messages.dart' show skillUsageExitCode;
import 'stash_triage_executor.dart';

/// Options for skill-stash-triage (build_tom 04_wst2).
const skillStashTriageOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'export',
    description:
        "Write every stash's patch here before anything else "
        '(default <root>/ztmp/stash_triage_<host>_<YYYYMMDD>/)',
    valueName: 'dir',
  ),
  OptionDefinition.flag(
    name: 'drop-upstream',
    description:
        'Drop, by sha, the stashes that provably carry nothing '
        '(already here, empty, trail/generated/whitespace/format only)',
  ),
  OptionDefinition.option(
    name: 'repo',
    description:
        'Look at this one repository only (it need not be inside a workspace)',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'quiet',
    description: 'Leave the [info] lines out',
  ),
  OptionDefinition.flag(
    name: 'dry-run',
    description:
        "Taken as the skill takes it; changes nothing (the report itself drops "
        'nothing without --drop-upstream)',
  ),
];

/// `:skill-stash-triage`, the skill tom_stash_triage.
const skillStashTriageCommand = CommandDefinition(
  name: 'skill-stash-triage',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'Every git stash on this machine read, exported and judged, as '
      'tom_stash_triage does; drops only with --drop-upstream',
  details: '''
The skill tom_stash_triage. It walks the root, every cloned entry of
repos.yaml whatever its kind and hosts: (_ai is the kind: ai entry), and the
repo-based quests of _ai checked out here (a worktree of a multi-quest
repository judges only the stashes made on its own branch). A run worktree
under .worktrees/ shares its repository's stash list and is not walked.
--repo <path> looks at one repository only.

Every stash's patch is written to --export first (default
<root>/ztmp/stash_triage_<host>_<YYYYMMDD>/). Then each gets two
judgements:
  CLASS    already-upstream (reverse-applies, does not forward-apply),
           applies-cleanly, conflicts, empty
  CONTENT  substantive, trail-only, generated-only, whitespace-only,
           format-only (a dart format reformat: needs dart or TST_DART;
           without it not measured), unknown (names no files)
A stash carries nothing when its class is already-upstream or empty, or
its content is trail/generated/whitespace/format only; unknown never.
Without --drop-upstream nothing is dropped; with it those stashes are
dropped by sha, and never one whose content could not be judged.

It needs the fleet setup (.tom/fleet.yaml naming this host) of the root
(TOM_WS_ROOT, else the folder at or above holding .tom/tom_root.yaml). In a
test tree (..._wsnew) it runs only with that folder's GIT_CONFIG_GLOBAL.
Started by a person; never scheduled.
''',
  exitCodes: {
    0: 'the walk completed, whatever it found',
    1: 'the export folder cannot be made, or a stash could not be dropped',
    2: 'no root or fleet setup naming this host; an unguarded test tree',
  },
  options: skillStashTriageOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-stash-triage',
    'buildkit :skill-stash-triage --export ztmp/stashes --quiet',
    'buildkit :skill-stash-triage --repo tom_ai/core',
    'buildkit :skill-stash-triage --drop-upstream',
  ],
);

/// The command definitions of the area, each with `group: fleetSkillsGroup`.
const List<CommandDefinition> stashSkillCommands = [skillStashTriageCommand];

/// The executors of the area, by command name.
Map<String, CommandExecutor> stashSkillExecutors() => {
  'skill-stash-triage': SkillStashTriageExecutor(),
};
