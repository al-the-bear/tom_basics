/// The fleet-skill commands of the area `dirty` (build_tom 04_wst2): their
/// definitions and executors, wired into agentkit by
/// `agentkit_commands.dart` and `agentkit_executors.dart`.
///
/// The public API the other skills call lives in `dirty_preflight.dart`:
/// `skillDirtyLocalPreflight` (a lone skill's preflight) and
/// `skillDirtyRenderDecisionDoc` / `skillDirtyAnnounce` (the fleet run's
/// decision document from a multi-host scan).
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../agentkit_commands.dart' show fleetSkillsGroup;
import '../skill_messages.dart' show skillUsageExitCode;
import 'dirty_work_executor.dart';

export 'dirty_preflight.dart'
    show
        skillDirtyAnnounce,
        skillDirtyLocalPreflight,
        skillDirtyRenderDecisionDoc,
        dwScanTsv,
        dwScanTsvPath;

/// Options for skill-dirty-work (build_tom 04_wst2).
const skillDirtyWorkOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'scan',
    description:
        'This host only, machine-readable: DIRTY, GROUP, UNKNOWN, SCANNED rows',
  ),
  OptionDefinition.flag(
    name: 'fleet',
    description:
        'Scan every reachable host; write ONE decision document for all of them',
  ),
  OptionDefinition.flag(
    name: 'apply',
    description:
        'Carry out the answers of the decision document named after it '
        '(commit, stash or leave per group)',
  ),
  OptionDefinition.option(
    name: 'unanswered',
    description:
        'With --apply: leave (default) or recommended — what an unanswered '
        'group gets',
    valueName: 'leave|recommended',
  ),
  OptionDefinition.flag(
    name: 'baseline',
    description:
        'Record what is uncommitted now in the file named after it (relative '
        'to the root)',
  ),
  OptionDefinition.flag(
    name: 'apply-group',
    description:
        'One group on this host: <root> <repo> <group> <fingerprint> '
        '<commit|stash> [<message-base64>]',
  ),
  OptionDefinition.option(
    name: 'hosts',
    description: 'With --fleet: only these hosts (comma-separated ids)',
    valueName: 'id,id,...',
  ),
  OptionDefinition.option(
    name: 'from',
    description: 'With --fleet: the id this host goes by in the fleet setup',
    valueName: 'id',
  ),
  OptionDefinition.option(
    name: 'dirty',
    description:
        'With --fleet: ask or hold (taken as the fleet run takes it; '
        '--fleet always asks)',
    valueName: 'ask|hold',
  ),
  OptionDefinition.option(
    name: 'rounds',
    description: 'With --fleet: taken as the fleet run takes it; unused here',
    valueName: 'n',
  ),
  OptionDefinition.flag(
    name: 'strict',
    description: 'With --fleet: an unreachable host stops the run',
  ),
  OptionDefinition.flag(
    name: 'no-vpn-check',
    description: 'With --fleet: skip the VPN preflight (taken; none runs here)',
  ),
  OptionDefinition.flag(
    name: 'no-staleness-check',
    description: 'With --fleet: taken; the staleness sweep is off for this run',
  ),
  OptionDefinition.flag(
    name: 'no-driver-check',
    description: 'With --fleet: taken as the fleet run takes it',
  ),
  OptionDefinition.flag(
    name: 'no-lock',
    description: 'Refused: this skill takes no fleet lock',
  ),
  OptionDefinition.flag(
    name: 'force-lock',
    description: 'Refused: this skill takes no fleet lock',
  ),
  OptionDefinition.flag(
    name: 'quiet',
    description: 'Leave the [info] lines out',
  ),
  OptionDefinition.flag(
    name: 'dry-run',
    description:
        'Report what would be done: no commit, no stash, no decision '
        'document (--fleet skips its preflight)',
  ),
];

/// `:skill-dirty-work`, the skill tom_dirty_work.
const skillDirtyWorkCommand = CommandDefinition(
  name: dirtyWorkCommandName,
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      'Find the uncommitted work on every fleet host and carry out what the '
      'user decides for it, as tom_dirty_work does',
  details: '''
The skill tom_dirty_work. No skill commits work it did not make: a skill
that meets it stops with exit 3 and ONE decision document for all hosts,
grouped per host and repository into secret / generated / modified / new
files, with a recommendation per group and per repository. Show the
document with tomAi_askInMdBrowser (Apply my answers / Apply,
recommendations for the rest), then --apply it.

  --scan                this host: first the lock safety net (each modified
                        tracked application pubspec.lock whose pub get
                        --enforce-lockfile passes is committed as
                        Locks: refresh (<host>), buildkit :locks
                        --commit-dirty; its log on stderr), then the rows
                          DIRTY <root> <repo> <group> <xy> <age> <path>
                                <kind> <step> <fresh>
                          GROUP <root> <repo> <group> <count> <newest> <fp>
                                <as-generated>
                          UNKNOWN <root> <rel path>
                          SCANNED <repositories walked>
                        A scan that did not finish prints no SCANNED row.
  --fleet               every reachable host of .tom/fleet.yaml (--hosts,
                        --from, --strict); writes ztmp/tom_dirty_work_<ts>.md
  --apply <doc>         commit a group (message after (a)), stash it (named
                        tom_dirty_work ..., for tom_stash_triage) or leave
                        it, on every host the document names; each group is
                        checked against its fingerprint first; the results
                        are appended to the document. --unanswered=recommended
                        gives unanswered groups their recommendation.
  --baseline <file>     record what is uncommitted now (for
                        :skill-reconcile-code --own-since)
  --apply-group <root> <repo> <group> <fingerprint> <commit|stash> [<msg64>]
                        one group on this host; exit 4 when it changed

The generated group follows the model's table of generated kinds; each file
is named with its kind and writing step. A file whose kind has a freshness
check (generated.fresh: D4rt bridges, reflection files) that the check does
not confirm is listed as modified, for a decision of its own. A generated
group every file of which the check confirms is offered "commit as
generated": one commit by path whose message names the writing steps.

The scan walks the code, fork and upstream entries of repos.yaml and the
root, the run worktrees under .worktrees/, and reports every repository
under the root that is no entry (UNKNOWN). _ai and the binaries are not
scanned. It needs the fleet setup (.tom/fleet.yaml naming this host); in a
test tree (..._wsnew) it runs only with that folder's GIT_CONFIG_GLOBAL.
Commits made by --apply are local; re-run the stopped skill with
--dirty=hold. Started by a person; never scheduled.
''',
  exitCodes: {
    0: 'ok (--fleet: every host scanned and clean)',
    1:
        'failure: a scan did not finish, a host returned no scan, a group '
        'failed, the answers could not be read',
    2: 'usage; no root or fleet setup naming this host; an unguarded test tree',
    3: 'decision needed (--fleet): the document is written and announced',
    4:
        'refused (--apply-group): the group changed since the scan, or a '
        'secret-like group asked to be committed',
  },
  options: skillDirtyWorkOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-dirty-work --scan',
    'buildkit :skill-dirty-work --fleet --no-vpn-check',
    'buildkit :skill-dirty-work --apply ztmp/tom_dirty_work_20261224_101500.md',
    'buildkit :skill-dirty-work --apply <doc> --unanswered=recommended',
    'buildkit :skill-dirty-work --baseline ztmp/base.tsv',
  ],
);

/// The command definitions of the area, each with `group: fleetSkillsGroup`.
const List<CommandDefinition> dirtySkillCommands = [skillDirtyWorkCommand];

/// The executors of the area, by command name.
Map<String, CommandExecutor> dirtySkillExecutors() => {
  dirtyWorkCommandName: SkillDirtyWorkExecutor(),
};
