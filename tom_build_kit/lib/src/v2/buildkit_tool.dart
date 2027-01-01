/// The buildkit tool: its definition from tom_build_kit_base's generic
/// commands and the commands that stay with buildkit (check, model, the ws
/// commands, the fleet skills, the merge drivers).
library;

import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/commands.dart';

import '../version.versioner.dart';
import 'skill/skill_messages.dart'
    show skillAllMessages, skillJsonTopic, skillUsageExitCode;
import 'ws/ws_messages.dart' show wsAllMessages;
import 'merge_drivers/merge_drivers_commands.dart' show mergeDriverCommands;
import 'ws/ws_install_command.dart' show wsinstallCommand;
import 'ws/ws_topics.dart';
import 'skill/dirty/dirty_commands.dart' show dirtySkillCommands;
import 'skill/stash/stash_commands.dart' show stashSkillCommands;
import 'skill/fleet_status/fleet_status_commands.dart'
    show fleetStatusSkillCommands;
import 'skill/fleet_run/fleet_run_commands.dart' show fleetRunSkillCommands;
import 'skill/code/code_commands.dart' show codeSkillCommands;
import 'skill/ai/ai_commands.dart' show aiSkillCommands;
import 'skill/misc/misc_commands.dart' show miscSkillCommands;

/// Options for the model command.
const modelOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'json',
    description:
        'Print the model as one JSON document '
        '(buildkit_model.schema.json)',
  ),
];

/// Options for the check command.
const checkOptions = <OptionDefinition>[
  OptionDefinition.multi(
    name: 'rule',
    description:
        'Only this rule, or a group (`links` selects `links.*`); a name '
        'that is no rule of the run is refused; repeatable or '
        'comma-separated',
    valueName: 'id',
  ),
  OptionDefinition.multi(
    name: 'path',
    description:
        'Only the projects at, below or above this path, and the '
        'repositories holding them (relative to the folder buildkit runs '
        'in; a path that does not exist is refused); repeatable or '
        'comma-separated',
    valueName: 'path',
  ),
  OptionDefinition.multi(
    name: 'repo',
    description:
        'Only this repository: its projects and its item of a repository '
        'rule (its path, relative to the folder buildkit runs in; a path '
        'that is no repository is refused); repeatable or comma-separated',
    valueName: 'path',
  ),
  OptionDefinition.multi(
    name: 'scope',
    description:
        'Only the items whose scope is at or below this path (relative to '
        'the folder buildkit runs in when it is there, else to the Tom '
        'root; `_ai`: the AI state\'s rules); repeatable or '
        'comma-separated',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'changed',
    description:
        'Run the full selection (served from the cache) and report '
        'the findings in changed files and the new ones',
  ),
  OptionDefinition.flag(
    name: 'staged',
    description:
        'Judge the commit being made (the git index against HEAD), with the '
        'rules that judge a commit, uncached: the pre-commit hook\'s run',
  ),
  OptionDefinition.flag(
    name: 'no-cache',
    description: 'Run every item; use no cached verdict',
  ),
  OptionDefinition.flag(
    name: 'fix',
    description:
        'Apply the repairs of the selected rules that have one first, then '
        'report what is left (not with --staged)',
  ),
  OptionDefinition.flag(
    name: 'json',
    description: 'Print the run\'s record as one JSON document',
  ),
  OptionDefinition.flag(
    name: 'timings',
    description: 'Print the parts, each batch and the slowest items',
  ),
  OptionDefinition.option(
    name: 'jobs',
    description:
        'Worker isolates the batches run in (default: the CPU '
        'count, at most 8; 1 runs them in this process)',
    valueName: 'n',
  ),
  OptionDefinition.option(
    name: 'd4rt-jobs',
    description:
        'Of the workers, how many run D4rt rule batches, each '
        'warming its interpreter once (default: all of them)',
    valueName: 'n',
  ),
];

const modelCommand = CommandDefinition(
  name: 'model',
  description:
      'Print the workspace model (with --json: the model as JSON, for the '
      'Buildkit Editor)',
  details: '''
`buildkit :model [--json]` discovers the workspace model (tom_aibuild_base)
from the workspace folder at or above the current folder and prints a
summary; with `--json` it prints the model as one JSON document whose schema
is `buildkit_model.schema.json` in the Tom root's `.tom/json-schema/buildkit/`
(written by `buildkit :config-schemas`): the root, workspace folders,
repositories, projects with their effective navigation and rule settings
(each with its origin and file), every `buildkit_master.yaml` and
`buildkit.yaml` with its content, the rules of `:check` as declared, the
quests, and the discovery and configuration problems. Paths are relative to
the Tom root. stdout holds only the JSON; discovery's messages go to stderr.
Edits go through `:config-set`, `:config-add` and `:config-remove`.
''',
  exitCodes: {0: 'printed'},
  options: modelOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: ['buildkit :model', 'buildkit :model --json'],
);

const checkCommand = CommandDefinition(
  name: 'check',
  description:
      'Run the workspace\'s rules over a selection, with a verdict cache, '
      'exceptions and one record',
  details: '''
`buildkit :check [-p <project>] [--repo <path>] [--path <path>] [--rule <id>]
[--scope <path>] [--changed] [--staged] [--no-cache] [--json] [--timings]
[--jobs <n>] [--d4rt-jobs <n>]`
runs the rules of the workspace tooling (tom_aibuild_base) over the workspace
folder: one item per rule and scope, the items of a project (or repository)
run as one batch on its snapshot, the batches spread over worker isolates,
workspace rules once.

Rules written as D4rt scripts are declared in the build files (`checks:
scripts:`) and run on the embedded interpreter; only `--d4rt-jobs` of the
workers run them, each warming its interpreter once for the run. A rule's
condition (`checks: when:`, a script's `applies:`) is an eval callback: where
it is false the item is skipped.

Every verdict is cached, failing ones with their findings, keyed by the rule
and its version, the tool and SDK versions, the settings and every declared
input's content (`.dart_tool/buildkit/check-cache/`); `--no-cache` runs every
item. Settings, severities, rules switched off and exceptions come from the
`checks:` sections of `buildkit_master.yaml` (with its repository `scopes:`)
and `buildkit.yaml`. An excepted finding is reported as such; an exception
matching nothing is `checks.stale-exception`, one past its `until` or whose
todo is completed `checks.expired-exception`.

`--changed` runs the same items, served from the cache, and reports the
findings in files changed against HEAD and the new ones elsewhere. The run's
record (the one result format) is stored in `testlog/results/`.

`--scope <path>` keeps the items whose scope is at or below the path: from the
Tom root, `--scope _ai` runs the AI state's rules (the todo corpus, its
documents, the layout, the quest records, the releases) and nothing else.
`--staged` judges the commit being made, as a pre-commit hook does: only the
rules that judge a commit run (the commit guard and the commit scope of `_ai`;
a rule declares it), they read the git index against HEAD, and no verdict is
cached. The `_ai` hook runs `buildkit :check --scope _ai --staged`.
''',
  exitCodes: {
    0: 'every item passed',
    1: 'an item failed',
    2:
        'a refused command line: --fix with --staged, a --repo that is no '
        'repository, a --path that does not exist, a --repo / --path / '
        '--scope selection that matched no item, a --rule that is no rule or '
        'group of the run (or runs only with / without --staged), a --rule '
        'whose every item is switched off',
  },
  options: checkOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :check',
    'buildkit :check --rule config --timings',
    'buildkit -p tom_core_kernel :check --no-cache',
    'buildkit :check --changed --json',
    'buildkit :check --scope _ai',
    'buildkit :check --scope _ai --staged',
  ],
);

/// Options for the md-links command.
const mdLinksOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'dead',
    description:
        'List only the links that open nothing (exit 1 when there are)',
  ),
  OptionDefinition.flag(name: 'json', description: 'Print the links as JSON'),
];

/// Options for the md-relink command.
const mdRelinkOptions = <OptionDefinition>[
  OptionDefinition.multi(
    name: 'map',
    description:
        '<name>=<location> or <old-location>/<name>=<location>; repeatable. '
        'Both locations are paths read from the working directory, not from '
        'the file being relinked',
    valueName: 'mapping',
  ),
  OptionDefinition.flag(
    name: 'dry-run',
    description: 'Report what would change, write nothing',
  ),
];

const mdLinksCommand = CommandDefinition(
  name: 'md-links',
  description:
      'List the links of Markdown files, the ones that open nothing marked',
  details: '''
`buildkit :md-links <file.md|folder>... [--dead] [--json]` lists the inline
links to local files of the Markdown files given (a folder: its `*.md` files
below it): `[text](target)`, not a URL, not a bare `#anchor`, not inside
fenced code or a code span. A link whose target is not on disk is `noFile`
and one whose fragment names no heading, HTML id or DocSpecs heading id of
the Markdown file it opens is `noAnchor` — the verdicts `links.dead` and
`links.anchor` of `buildkit :check` report, so the two agree; a target in a
repository `repos.yaml` lists but this host has not cloned is `notCloned`
(SKIP), which `links.dead` leaves unjudged. Use it to plan a move before
`:md-relink`.
''',
  exitCodes: {
    0: 'listed (with --dead: no link opens nothing)',
    1: 'with --dead: a link opens nothing',
    2: 'no path, or a path that does not exist',
  },
  options: mdLinksOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :md-links tom_ai/ai_build/tom_specs_model/doc',
    'buildkit :md-links --dead --json README.md doc',
  ],
);

const mdRelinkCommand = CommandDefinition(
  name: 'md-relink',
  description:
      'Rewrite the links to moved or copied Markdown documents by mappings',
  details: '''
`buildkit :md-relink --map <mapping>... <file.md|folder>... [--dry-run]`
rewrites the inline links of the Markdown files given (a folder: its `*.md`
files below it) so a moved or copied document links again:

* `<name>=<location>` — every link to a file named `<name>`, wherever it
  points now, goes to `<location>`;
* `<old-location>/<name>=<location>` — only the links that resolve to the
  file `<old-location>/<name>` go to `<location>`, so two versions of one
  document (the copy of a round, the document of record) are moved apart.

Locations are paths as given on the command line (relative to the working
directory, or absolute); each rewritten link is written relative to the file
that holds it, its anchor kept, its spelling of spaces (`%20`) and a trailing
`/` kept. Fenced code is not touched.
''',
  exitCodes: {
    0: 'relinked (with --dry-run: reported, nothing written)',
    2:
        'no mapping or path, a mapping that is no <name>=<location>, or a path '
        'that does not exist',
  },
  options: mdRelinkOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :md-relink --map acme.sbp.tomspecs.md=tom_uam/tom_specs/documents/acme.sbp.tomspecs.md step/02',
    'buildkit :md-relink --dry-run --map old/guide.md=doc/guide.md README.md',
  ],
);

/// Options for the diskcare command.
const diskcareOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'dry-run',
    description: 'Measure and report what would be deleted; delete nothing',
  ),
  OptionDefinition.flag(
    name: 'json',
    description: 'The report as JSON (for the extension)',
  ),
];

const diskcareCommand = CommandDefinition(
  name: 'diskcare',
  description:
      'Measure disk use, compare it with the day before, delete by its rules '
      'only what nothing uses, and report',
  details: '''
`buildkit :diskcare [--dry-run] [--json]`

Run once a day on a machine whose disk fills up. It walks the Tom root above
the current folder and:

- measures a fixed list of places: every ztmp, the build, .dart_tool and Rust
  target folders, the Go build cache, Docker (images, build cache, volumes,
  Docker.raw), the tom_binaries .git, ~/Backups/bigbeast and the free space;
  each day is kept in ~/.tom/diskcare/history.json and compared with the day
  before;
- deletes, only what no process holds (lsof, checked again just before) and
  git does not track:
  - the publish probes and old published_tests copies in the root's ztmp;
  - ztmp entries by the ztmp rule (tracked, open, named by an open todo or by
    a tracked file: kept; tool-named and a day old, or named by the rule and
    3 days old: deleted; anything else: listed for you);
  - Rust target folders above 10 GB (no cargo or rustc running);
  - the Go build cache above 10 GB (`go clean -cache`, no go command running);
  - build and .dart_tool folders of Dart projects whose sources did not
    change for 2 days;
  - Docker images no container used for 7 days, by name and tag (an untagged
    build leftover by id) - never a prune, never -f, never an image pulled by
    digest - and build cache older than 7 days;
- reports the free space, what grew most, what it deleted and what needs you
  (unexplained growth, Docker volumes or backups growing, entries it cannot
  judge), as text or JSON; below 100 GB free it posts a Needs-attention
  warning.

It never deletes source code, uncommitted or unpushed work, backups, Docker
volumes or containers, the Trash, /Library, ~/.omlx, or anything not on its
list. `--dry-run` deletes nothing and records nothing.
''',
  exitCodes: {0: 'done', 1: 'a deletion failed'},
  options: diskcareOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: ['buildkit :diskcare --dry-run', 'buildkit :diskcare --json'],
);

/// Options for ws-push (buildkit_ws_commands.md § 1.3, § 1.8).
const wspushOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'message',
    abbr: 'm',
    description: 'The commit message of every repository (default: "ws-push on <host> at <iso time>")',
    valueName: 'msg',
  ),
  OptionDefinition.flag(
    name: 'json',
    description:
        'The report as one JSON document (every message with its options)',
  ),
  OptionDefinition.flag(
    name: 'ignore-active',
    description:
        'Run although a Tom AI window on this host is sending or running (ws-active): '
        'what those sessions wrote so far is committed, possibly half done',
  ),
  OptionDefinition.multi(
    name: 'skip-file',
    description: 'Leave matching files uncommitted (ws-secret, ws-large); the run then exits 1',
    valueName: 'glob',
  ),
  OptionDefinition.multi(
    name: 'allow-file',
    description: 'Commit matching files although they are on the secret list or over 50 MB',
    valueName: 'glob',
  ),
  OptionDefinition.flag(
    name: 'commit-binaries',
    description: 'Commit and push the uncommitted binaries of tom_binaries (ws-binaries)',
  ),
  OptionDefinition.multi(
    name: 'skip',
    description:
        'Leave these repositories out of this run (the run then exits 1)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'include-unknown',
    description:
        'Treat these unknown clones as entries for this run (ws-unknown)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'rescue-detached',
    description: 'Put their detached commits on ws-push/<host>/<yymmdd-hhmm>, push it, return to the branch (ws-detached)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'push-current',
    description: 'Commit and push the branch they are on (ws-off-branch)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'to-branch',
    description: 'Commit, switch to the expected branch and merge the current one into it (ws-off-branch)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'set-branch',
    description: "Record the current branch as the entry's branch: in repos.yaml (ws-off-branch)",
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'merge-branch',
    description: 'On a conflict or a rejected push, push to ws-push/<host>/<yymmdd-hhmm> instead (ws-conflict)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'ours',
    description: 'On a conflict, merge again with your side winning, then push (ws-conflict)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'theirs',
    description: 'On a conflict, merge again with the incoming side winning, then push (ws-conflict)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'leave-conflict',
    description: 'On a conflict, leave it in the working tree for you to resolve (ws-conflict)',
    valueName: 'repos',
  ),
];

const wspushCommand = CommandDefinition(
  name: 'ws-push',
  description:
      'Commit, merge and push everything this machine has, in every repository '
      'of the tree (repos.yaml), _ai included',
  details: '''
The tree: the repositories of the repos.yaml at or above the folder you start
in (or --manifest): the root, the code, fork, ai and binaries entries and the
quest clones. _ai and the leaves first, the root last; status and fetch run
eight repositories at a time.

1. Checks, before anything changes (each refuses the run, exit 2):
   ws-active       a Tom AI window on this host is sending or running
   ws-secret       a file on the secret list would be committed
   ws-large        a file over 50 MB would be committed
   ws-driver       a merge driver a .gitattributes names is not registered
   ws-in-progress  a repository is mid-merge, mid-rebase or mid-cherry-pick
   ws-manifest     no repos.yaml, or an invalid one
2. Per repository: a detached HEAD is put back on its branch when nothing is
   lost (else ws-detached); off its expected branch: ws-off-branch. Then
   git add -A and one commit with the run's message, fetch, merge
   origin/<branch> with the merge drivers (a fork on its own branch), push.
   A conflict is aborted and nothing is pushed for the repository
   (ws-conflict); a rejected push is merged once more and retried once
   (ws-push-rejected). Nothing is ever force-pushed.
3. tom_binaries is pushed only with local commits; uncommitted binaries are
   a warning (ws-binaries). Unknown clones are skipped (ws-unknown, exit 1),
   upstreams too (ws-upstream-dirty). ws-rescue-open lists unmerged
   ws-push/* branches; ws-fetch-failed when the remote cannot be reached.

Every problem is reported with the options that resolve it and the command
line to repeat; an option given repositories (--<option> <repo>[,<repo>...])
acts only on those. A repository is named by its last path segment when that
is unique, else by its path from the root. buildkit help <code> explains each
message (ws-conflict, ...). -n shows the whole plan and changes nothing.
''',
  exitCodes: {
    0: 'nothing is uncommitted anywhere and origin/<branch> contains HEAD everywhere',
    1: 'something needs you (or a repository or file was left out): see "Needs you"',
    2: 'refused before anything changed, or a usage error (an unknown repository name)',
  },
  options: wspushOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :ws-push -m "Evening state"',
    'buildkit :ws-push -n',
    'buildkit :ws-push --merge-branch core',
    'buildkit :ws-push --skip-file secrets/local.env --skip tom_brain',
    'buildkit :ws-push --json',
  ],
);

/// Options for ws-update (buildkit_ws_commands.md § 1.4, § 1.8).
const wsupdateOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'message',
    abbr: 'm',
    description: 'The message of a --commit-first commit (default: "ws-update on <host> at <iso time>")',
    valueName: 'msg',
  ),
  OptionDefinition.flag(
    name: 'json',
    description:
        'The report as one JSON document (every message with its options)',
  ),
  OptionDefinition.multi(
    name: 'skip',
    description:
        'Leave these repositories out of this run (the run then exits 1)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'commit-first',
    description: 'Commit the uncommitted files the merge would overwrite, then merge; not pushed (ws-held)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'stash-merge',
    description: 'Stash them, merge, put them back; a conflict on the way back leaves the stash (ws-held)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'merge-fork',
    description: 'Merge origin/<branch> into these forks like code instead of fast-forward only (ws-fork-diverged)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'include-unknown',
    description: 'Update these unknown clones from their own origin for this run; nothing pushed (ws-unknown-seen)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'push-current',
    description: 'Bring the branch they are on up to its origin and push it; the recorded branch stays (ws-off-branch)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'to-branch',
    description: 'Commit (-m), switch to the expected branch, merge the current one into it, then update it; not pushed (ws-off-branch)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'set-branch',
    description: "Record the current branch as the entry's branch: in repos.yaml, then update it (ws-off-branch)",
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'rescue-detached',
    description: 'Put their detached commits on ws-push/<host>/<yymmdd-hhmm>, push that branch, return to the branch (ws-detached)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'merge-branch',
    description: 'On a conflict, push your commits to ws-push/<host>/<yymmdd-hhmm> and put the branch on origin (ws-conflict)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'ours',
    description:
        'On a conflict, merge again with your side winning (ws-conflict)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'theirs',
    description: 'On a conflict, merge again with the incoming side winning (ws-conflict)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'leave-conflict',
    description: 'On a conflict, leave it in the working tree for you to resolve (ws-conflict)',
    valueName: 'repos',
  ),
];

const wsupdateCommand = CommandDefinition(
  name: 'ws-update',
  description:
      'Bring every repository of the tree (repos.yaml) up to its remote: clone '
      'what is missing, merge what is incoming; nothing is pushed',
  details: '''
The tree: the repositories of the repos.yaml at or above the folder you start
in (or --manifest).

1. Checks, before anything changes (each refuses the run, exit 2):
   ws-manifest     no repos.yaml, or an invalid one
   ws-driver       a merge driver a .gitattributes names is not registered
   ws-in-progress  a repository is mid-merge, mid-rebase or mid-cherry-pick
2. The root first: fetch and merge (it holds repos.yaml); then repos.yaml is
   read again.
3. Missing entries for this host are cloned (an upstream at its pin:
   ws-clone-failed when it fails); a changed origin URL is re-pointed; a moved
   entry (its URL checked out at another path) is moved when clean and fully
   pushed, else ws-move-blocked.
4. Every repository: put on its branch (ws-off-branch, ws-detached), fetch,
   merge origin/<branch>. Forks only fast-forward (ws-fork-diverged); an
   upstream goes to its pin (a dirty one is left alone: ws-upstream-dirty);
   tom_binaries takes the remote (latest wins). Uncommitted files the merge
   would overwrite hold the repository (ws-held); otherwise the merge goes
   through with them in place. A conflict is aborted: ws-conflict.
5. The parents' generated ignore blocks are written (as wssetup); unknown
   clones are reported (ws-unknown-seen).

Nothing is pushed but what an option given for a repository pushes: a
--rescue-detached or --merge-branch branch ws-push/<host>/<yymmdd-hhmm>, and
the branch a --push-current repository is on. Every problem is
reported with the options that resolve it and the command line to repeat; an
option given repositories acts only on those, named by their last path
segment when unique, else by their path. buildkit help <code> explains each
message. -n shows the plan and changes nothing.
''',
  exitCodes: {
    0: 'every repository is at or ahead of origin/<branch> (forks and upstreams by their rules)',
    1: 'something needs you (held, a conflict, a diverged fork, a failed clone, ...) or a repository was left out',
    2: 'refused before anything changed, or a usage error (an unknown repository name)',
  },
  options: wsupdateOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :ws-update',
    'buildkit :ws-update -n',
    'buildkit :ws-update --commit-first core -m "Before the update"',
    'buildkit :ws-update --stash-merge basics',
    'buildkit :ws-update --merge-fork tom_dcli',
    'buildkit :ws-update --json',
  ],
);

/// Options for ws-repo-cleanup (buildkit_ws_commands.md § 1.5, § 1.8).
const wsrepocleanupOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'apply',
    description: 'Move every removable surplus clone to <root>/ztmp/<yymmdd>_ws_repo_cleanup/<path>',
  ),
  OptionDefinition.flag(
    name: 'delete',
    description: 'Delete the removable surplus clones instead of moving them (with or without --apply)',
  ),
  OptionDefinition.flag(
    name: 'json',
    description:
        'The report as one JSON document (every message with its options)',
  ),
  OptionDefinition.multi(
    name: 'force-remove',
    description: 'Move these clones even with uncommitted work, unpushed commits or stashes; never deleted (ws-not-removable)',
    valueName: 'repos',
  ),
  OptionDefinition.multi(
    name: 'skip',
    description: 'Leave these clones out of this run (the run then exits 1)',
    valueName: 'repos',
  ),
];

const wsrepocleanupCommand = CommandDefinition(
  name: 'ws-repo-cleanup',
  description:
      'Report the surplus clones of the tree (on disk, not in repos.yaml); '
      'with --apply move, with --delete delete the removable ones',
  details: '''
A surplus clone is on disk under the root of the repos.yaml at or above the
folder you start in (or --manifest), is no entry, is not listed under
unmanaged:, is no quest clone or tool's clone, and is not inside _ai
(nothing under an _ai folder is ever touched).

Per clone the report shows its origin and branch, its uncommitted files, the
commits on no remote branch, the branches without an upstream, its stashes and
what is inside it, and what each option would do with it:

  ws-surplus        removable: clean, every commit on a remote branch, no
                    stash, nothing inside (a warning; --apply, --delete)
  ws-not-removable  it has work that removing would lose (--force-remove, or
                    buildkit :ws-push --include-unknown <repo> first), or it
                    holds an entry or another clone below it: never moved as a
                    whole, the report names what is inside

Default: report only, nothing changes. --apply moves every removable clone to
<root>/ztmp/<yymmdd>_ws_repo_cleanup/<path>, to delete by hand later;
--delete (with or without --apply) deletes them instead. --force-remove moves
the named clones with their work, never deletes them. -n shows the plan.
''',
  exitCodes: {
    0: 'nothing needs you (removable clones are only reported, or removed)',
    1: 'a surplus clone is not removable, or a clone was left out (--skip)',
    2: 'refused (no or an invalid repos.yaml), or a usage error (an unknown clone name)',
  },
  options: wsrepocleanupOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :ws-repo-cleanup',
    'buildkit :ws-repo-cleanup --apply',
    'buildkit :ws-repo-cleanup --apply --delete',
    'buildkit :ws-repo-cleanup --apply --force-remove old_experiment',
    'buildkit :ws-repo-cleanup --json',
  ],
);

/// Options for skill-reconcile-code (buildkit_ws_commands.md § 1.6).
const skillreconcileOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'dirty',
    description: 'ask (default): stop with exit 3 when there is uncommitted work; hold: leave it where it is and go on',
    valueName: 'ask|hold',
  ),
  OptionDefinition.option(
    name: 'own-since',
    description: 'Commit the files this run wrote after this baseline (buildkit :skill-dirty-scan --baseline <file>), nothing else',
    valueName: 'file',
  ),
  OptionDefinition.option(
    name: 'targets',
    description: 'Merge the commit the driver recorded per repository (<repository path> TAB <commit> per line) instead of the newest origin/<branch>',
    valueName: 'file',
  ),
  OptionDefinition.option(
    name: 'role',
    description: 'driver (default) or peer (default: TOM_FR_ROLE): a peer puts its build artefacts back to the committed files, drops local artefact-only commits and takes the target\'s side for artefacts in a merge',
    valueName: 'driver|peer',
  ),
  OptionDefinition.flag(
    name: 'json',
    description: 'The report as one JSON document (buildkit help skill-json)',
  ),
  OptionDefinition.flag(
    name: 'quiet',
    description: 'Without --json: leave out the [info] lines of the skill',
  ),
];

const skillreconcileCommand = CommandDefinition(
  name: 'skill-reconcile-code',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description:
      "This host's code repositories reconciled as tom_reconcile_code does: "
      'merged with origin and pushed, never forced, uncommitted work never committed',
  details: '''
The per-host part of the skill tom_reconcile_code, under its rules. The tree:
the repos.yaml at or above the folder you start in (or --manifest).

1. A repository under the root that is no entry of repos.yaml stops the run
   before anything is touched (skill-unknown, exit 1).
2. The merge drivers generated-newer-wins and pubspec-lock-last-changed must
   be registered (skill-driver, exit 1; .claude/skills/install.sh registers
   them).
3. Uncommitted work is never committed. A lone run with any stops first
   (skill-decision, exit 3: the skill writes the decision document);
   --dirty=hold, a fleet run (TOM_FR_FLEET_RUN=1) and -n go on.
4. The code, fork and upstream entries of this host, deepest first, then the
   root: a missing one is cloned (an upstream at its pin); code is put on its
   branch, fetched, origin/<branch> merged and pushed (a rejected push is
   merged and retried once); a fork is only fast-forwarded (a diverged one
   fails); an upstream is put at its pin. A repository whose uncommitted
   files the merge would overwrite is held (skill-held), not merged. With
   --own-since the files written after the baseline are committed, nothing
   else.

The rules for pull and reconcile (repo_skills.md § 2.4):

- --targets <file>: each repository merges the commit the driver recorded
  when the fleet run started (one `<repository path> TAB <commit>` per line,
  `.` the root), not the newest origin/<branch>; a repository the file does
  not name, or whose commit is not on origin after the fetch, merges
  origin/<branch> and is named (skill-untargeted). A push origin rejects
  because it moved past the target is held for the next round.
- --role peer (or TOM_FR_ROLE=peer): a modified build artefact (the kinds of
  the Tom root's .tom/build_artefacts.yaml) is put back to the committed file
  before anything merges; local commits on no remote that change only build
  artefacts are dropped (a backup ref under refs/tom/dropped/ keeps them); in
  a merge the target's side wins for build artefacts. The skill runs no lock
  safety net on a peer.
- A conflict of real changes is aborted (nothing changed) and reported per
  file with its ours, theirs and base commits (skill-failed, and the
  "conflicts" list of the JSON).

-n shows what would change. --json: the report and a "reconcile" section.
''',
  exitCodes: {
    0: 'every repository reconciled or held',
    1: 'a repository failed, an unknown repository stopped the run, or the merge drivers are missing',
    2: 'a usage error or a refusal (no or an invalid repos.yaml)',
    3: 'a decision is needed on uncommitted work; nothing changed',
  },
  options: skillreconcileOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :skill-reconcile-code',
    'buildkit :skill-reconcile-code --dirty=hold',
    'buildkit :skill-reconcile-code --dirty=hold --own-since=ztmp/base.tsv',
    'buildkit :skill-reconcile-code --role peer --targets ztmp/targets.tsv --json',
    'buildkit :skill-reconcile-code -n --json',
  ],
);

/// The heading the `:skill-*` commands are listed under in the help
/// (DP-part-commands-4).
const fleetSkillsGroup = 'Fleet skills';

/// Options for skill-repos (build_tom 04_wst1).
const skillreposOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'query',
    description:
        'The rows repos.py answers: entries, links, unknown, validate, '
        'workspaces, root-branch, root-url, ai-rows, ai-url, ai-plain, '
        'binaries, binaries-url',
    valueName: 'query',
  ),
  OptionDefinition.option(
    name: 'branch-of',
    description: "The branch the entry at this path follows (the skills' tom_repo_branch; exit 1 for an upstream or no entry)",
    valueName: 'path',
  ),
  OptionDefinition.option(
    name: 'host',
    description: 'This host (fleet id): an entry whose hosts: does not name it is left out; --check: the host checked',
    valueName: 'id',
  ),
  OptionDefinition.option(
    name: 'kind',
    description: 'entries: only these kinds (code, fork, ai, binaries, upstream, workspace; code takes the workspaces)',
    valueName: 'k,...',
  ),
  OptionDefinition.flag(
    name: 'all-hosts',
    description: 'entries: every entry, whatever its hosts:',
  ),
  OptionDefinition.flag(
    name: 'all-workspaces',
    description: "entries: an absent workspace's own entry too",
  ),
  OptionDefinition.flag(
    name: 'with-workspace',
    description: 'entries: a 7th column, the workspace whose file lists the entry (`.` the root\'s)',
  ),
  OptionDefinition.option(
    name: 'root',
    description: 'The root to check (--check, --apply, --split); default -R, else the Tom root above the folder started in, else the nearest repos.yaml',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'check',
    description: 'Every difference between repos.yaml and the tree for this host (the default; exit 1 on a finding)',
  ),
  OptionDefinition.flag(
    name: 'apply',
    description: "Write each parent's generated .gitignore block (commits nothing); with --split: write the workspace files",
  ),
  OptionDefinition.flag(
    name: 'split',
    description: "Move every row below a kind: workspace entry into that workspace's own repos.yaml (a dry run without --apply)",
  ),
];

const skillreposCommand = CommandDefinition(
  name: 'skill-repos',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: "repos.yaml read and checked as the skills do: repos.py's rows, tom_repos' --check, --apply and --split",
  details: '''
The skill tom_repos and the reads of its library repos.py, byte for byte.
The view is composed: the root's repos.yaml (the one at or above the folder
you start in, or --manifest) and the repos.yaml of every workspace cloned
here, each path prefixed with its workspace's; a workspace that is not
cloned is only its own entry, and nothing below it is in the view.

--query <q> prints repos.py's rows (TAB-separated, `-` for no value):
  entries      this host's entries, deepest first: <abs> <rel> <kind>
               <branch> <pin> <url> (--with-workspace: <workspace>)
  links        the symlinks: <abs> <rel> <target>
  unknown      every clone under the root that is no entry (ztmp*,
               node_modules, .dart_tool, .worktrees, build, symlinks and a
               repo-based quest of an _ai are not entered)
  workspaces   every workspace: <abs> <rel> present|absent <branch> <url>
               <parent>
  ai-rows, ai-plain, ai-url, binaries, binaries-url, root-branch, root-url,
  validate     as repos.py names them
Exit 2 for a usage error, 3 for a repos.yaml that is not valid.

Without --query it is tom_repos: --check (the default) reports, for this
host (--host, TOM_REPOS_HOST, else .tom/fleet.yaml), every difference
between repos.yaml and the tree (missing, url, branch, pin, link, unknown,
nesting, block, description, duplicate, placement) and exits 1 on any;
--apply rewrites each parent's generated .gitignore block; --split moves
the rows below a workspace into its own repos.yaml.
''',
  exitCodes: {
    0: 'done; --check: clean',
    1: '--check: a finding; --split: a workspace file exists or cannot be written',
    2: 'a usage error, no repos.yaml, no fleet setup',
    3: '--query: repos.yaml is not valid',
  },
  options: skillreposOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-repos --query entries --host mbp --kind code,fork',
    'buildkit :skill-repos --query unknown',
    'buildkit :skill-repos --branch-of tom_ai/basics',
    'buildkit :skill-repos --check',
    'buildkit :skill-repos --apply',
    'buildkit :skill-repos --split',
  ],
);

/// Options for skill-workspaces (build_tom 04_wst1).
const skillworkspacesOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'list',
    description: "Every workspace entry: present / absent, branch, clean, ahead / behind, repositories (the skill's --list)",
  ),
  OptionDefinition.option(
    name: 'add',
    description: 'Clone the workspace, then its own entries for this host round by round, and its links',
    valueName: 'workspace',
  ),
  OptionDefinition.flag(name: 'quiet', description: 'No [info] lines'),
  OptionDefinition.flag(name: 'json', description: 'The list as JSON'),
  OptionDefinition.option(
    name: 'host',
    description:
        'The list counts the repositories below each workspace for this host',
    valueName: 'id',
  ),
  OptionDefinition.option(
    name: 'register',
    description:
        'Register a new kind: workspace entry at this path (with --url)',
    valueName: 'path',
  ),
  OptionDefinition.option(
    name: 'url',
    description: '--register: its git@ or https:// URL',
    valueName: 'url',
  ),
  OptionDefinition.option(
    name: 'branch',
    description: '--register: its branch (default main)',
    valueName: 'branch',
  ),
  OptionDefinition.option(
    name: 'description',
    description: '--register: what it holds',
    valueName: 'text',
  ),
  OptionDefinition.option(
    name: 'remove',
    description: "Delete the workspace's folder from this machine, when everything in it is clean and pushed",
    valueName: 'workspace',
  ),
  OptionDefinition.option(
    name: 'yes-delete',
    description: '--remove without a terminal: the workspace name, typed',
    valueName: 'name',
  ),
  OptionDefinition.option(
    name: 'resolve',
    description: "The entry's root-relative path, by its path or its name",
    valueName: 'workspace',
  ),
];

const skillworkspacesCommand = CommandDefinition(
  name: 'skill-workspaces',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: 'The workspaces of the root listed, registered, removed or resolved, as tom_workspaces does',
  details: '''
The skill tom_workspaces (but --add, which clones with the skills'
library). A workspace is an entry of kind: workspace, a folder with its own
repos.yaml.

Without an option it lists every workspace, nested ones too: present or
absent, its branch and the one checked out, clean, ahead / behind its
origin branch, and how many of the repositories below it for --host are
present (--json: the same as JSON).
--register <path> --url <url> [--branch B] [--description T] writes the
entry into the parent repos.yaml (the root's, or the deepest present
workspace's holding the path), brings the parent's generated ignore block
in step and commits both by path there (not pushed); -n prints the row.
--remove <workspace> deletes the workspace's folder from this machine only
when every repository in it is clean, pushed, without stashes or an
operation in progress, and the name is typed (--yes-delete <name> without
a terminal); -n runs the checks only.
--resolve <workspace> prints the entry's root-relative path.
''',
  exitCodes: {0: 'done', 1: 'refused or failed (named)', 2: 'a usage error'},
  options: skillworkspacesOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-workspaces',
    'buildkit :skill-workspaces --json',
    'buildkit :skill-workspaces --register inhouse/new_ws --url git@github.com:me/new_ws.git',
    'buildkit :skill-workspaces --remove new_ws',
    'buildkit :skill-workspaces --resolve new_ws',
  ],
);

/// Options for skill-setup-workspace (build_tom 04_wst1).
const skillsetupworkspaceOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'show',
    description: 'The setup and its findings (the default)',
  ),
  OptionDefinition.flag(
    name: 'this-host',
    description: "This machine's hostname, user, root, shell, platform",
  ),
  OptionDefinition.flag(
    name: 'check',
    description: 'Exit 1 while the setup is not complete for this machine',
  ),
  OptionDefinition.option(
    name: 'root-url',
    description: 'Write a repos.yaml with only its root row',
    valueName: 'url',
  ),
  OptionDefinition.option(
    name: 'branch',
    description: '--root-url: its branch (default main)',
    valueName: 'branch',
  ),
  OptionDefinition.flag(name: 'quiet', description: 'No [info] lines'),
  OptionDefinition.option(
    name: 'query',
    description: "fleet_setup.py's answers: machine (this host's id), hosts (one row per host), driver, check (every finding; exit 3), private-re",
    valueName: 'query',
  ),
  OptionDefinition.option(
    name: 'write',
    description: 'Write .tom/fleet.yaml from a JSON document of its shape, after the check',
    valueName: 'json',
  ),
];

const skillsetupworkspaceCommand = CommandDefinition(
  name: 'skill-setup-workspace',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: "The fleet setup .tom/fleet.yaml read, checked and written, as tom_setup_workspace's library does",
  details: '''
The fleet setup of a Tom root (the root at or above the folder you start
in, or --root): the machines, how the driver reaches each, the driver, the
builders. Every skill reads it; a root without it stops with "run
/tom_setup_workspace to set up this workspace's machines".

--query machine     this host's id (.tom/machine_id, else the first host
                    whose hostnames match `hostname -s`)
--query hosts       one row per host: id ssh root shell ai build platform
--query driver      the driver's id
--query check       every finding (the schema, ids twice, the driver, a
                    missing ssh destination, this host); exit 3 on one
--query private-re  the extended regular expression of this fleet's
                    private names (tom_release refuses a file matching it)
--write <json>      writes .tom/fleet.yaml after the check
''',
  exitCodes: {
    0: 'done',
    2: 'a usage error',
    3: 'the setup is missing or broken; check: a finding',
  },
  options: skillsetupworkspaceOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-setup-workspace --query machine',
    'buildkit :skill-setup-workspace --query hosts',
    'buildkit :skill-setup-workspace --query check',
  ],
);

/// Options for skill-status (buildkit_ws_commands.md § 1.6).
const skillstatusOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'json',
    description: 'The report as one JSON document (buildkit help skill-json)',
  ),
  OptionDefinition.flag(
    name: 'rows',
    description: 'The rows status_probe.sh prints (REPO, RUNBRANCH, OLDTREE, PROBED), byte for byte',
  ),
];

const skillstatusCommand = CommandDefinition(
  name: 'skill-status',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: 'The state of every repository of this host against origin, as the fleet status probe reports it',
  details: '''
What status_probe.sh answers on a host, for tom_fleet_status: the root, then
this host's entries of repos.yaml (every kind), deepest first. After a fetch
(none with -n), per repository: its state (ok, missing, offpin: an upstream
not at its pin, nobranch: origin has no such branch), HEAD, commits behind
and ahead of origin/<branch> with the time of the oldest of each, uncommitted
files, and the last sync in the reflog. Then the run branches under
.worktrees/ that are not merged, and the folders <root>_old* beside the root
with their size. Read-only, except git fetch; the verdict is the skill's.
''',
  exitCodes: {
    0: 'the probe finished',
    2: 'refused (no or an invalid repos.yaml)',
  },
  options: skillstatusOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :skill-status',
    'buildkit :skill-status --json',
    'buildkit :skill-status --rows',
  ],
);

/// Options for skill-dirty-scan (buildkit_ws_commands.md § 1.6).
const skilldirtyscanOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'json',
    description: 'The report as one JSON document (buildkit help skill-json)',
  ),
  OptionDefinition.flag(
    name: 'rows',
    description: 'The rows of tom_dirty_work --scan (DIRTY, GROUP, UNKNOWN, SCANNED), byte for byte',
  ),
  OptionDefinition.option(
    name: 'baseline',
    description: 'Record every path uncommitted now in this file (for :skill-reconcile-code --own-since) instead of scanning',
    valueName: 'file',
  ),
  OptionDefinition.option(
    name: 'role',
    description: 'driver (default) or peer (default: TOM_FR_ROLE): on a peer the modified build artefacts are left out of the groups (the reconcile puts them back) and the rows add ARTEFACT and UNPUSHED',
    valueName: 'driver|peer',
  ),
];

const skilldirtyscanCommand = CommandDefinition(
  name: 'skill-dirty-scan',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: "The uncommitted work of this host's repositories, grouped as tom_dirty_work scans it",
  details: '''
The scan behind tom_dirty_work: this host's code, fork and upstream entries,
deepest first, each followed by its run worktrees under .worktrees/, then the
root. Every uncommitted path in its group (secret, generated, modified, new)
with the group's fingerprint (what tom_dirty_work --apply-group checks), and
the repositories under the root that are no entry. _ai and tom_binaries are
not scanned. Read-only; the decision document stays in the skill.

The JSON also lists per repository the local commits that change real files
and are on no remote (rule 6: a pull asks about them), and the untracked
files that are not ignored are the group "new" (rule 8: reported, never
committed). With --role peer (or TOM_FR_ROLE=peer) a modified build artefact
(.tom/build_artefacts.yaml) is no group of its own: the reconcile puts it
back, nobody is asked; --rows adds an ARTEFACT row for each and an UNPUSHED
row for each local commit with real changes.
''',
  exitCodes: {
    0: 'the scan finished',
    2: 'refused (no or an invalid repos.yaml)',
  },
  options: skilldirtyscanOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :skill-dirty-scan',
    'buildkit :skill-dirty-scan --json',
    'buildkit :skill-dirty-scan --baseline ztmp/base.tsv',
    'buildkit :skill-dirty-scan --role peer --rows',
  ],
);

/// Options for skill-build-binaries and skill-build-all-binaries.
const skillbuildbinariesOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'binaries',
    description: 'The tom_binaries clone (default: the binaries entry of repos.yaml, else <workspace>/tom_binaries)',
    valueName: 'dir',
  ),
  OptionDefinition.flag(
    name: 'json',
    description: 'The report (or the --list) as one JSON document',
  ),
  OptionDefinition.flag(
    name: 'as-committed',
    description:
        'Build the committed state and leave every repository as it was: no '
        ':versioner, pub get --enforce-lockfile (pub upgrade where the lock '
        'is untracked), no :d4rtgen or '
        ':reflectiongenerator (a stale generated file is reported), no '
        'commit; what the build touched is put back (the fleet skill '
        'tom_create_all_binaries builds this way)',
  ),
];

const _skillBuildDetails = '''
The release set is the sum of two declarations, an entry in both is fine:
`compiler: executables: <name>: {release: true}` in a project's buildkit.yaml,
and the `binaries:` list of buildkit_master.yaml (any project's executable,
the bundled applications and libraries, the binaries another tool builds, the
short names, the platforms an entry exists on). --list (the common option)
prints it and where each entry is declared, and builds nothing.

The build baseline: buildkit_master.yaml's `build-baseline: {dart, flutter}`
names the exact SDKs every build host builds with. A host whose `dart
--version` or `flutter --version` differs from it, in either direction, builds
nothing and regenerates nothing (bin-baseline, exit 2), so a generated file is
never rewritten by another SDK. Without the key nothing is checked.

1. The generators first (tom_d4rt_generator, tom_reflection_generator:
   :versioner :pubget :compiler).
2. :skill-build-binaries: the projects that compile a release executable;
   :skill-build-all-binaries: every project (the check that everything
   compiles). By a buildkit subprocess with TOM_BINARY_PATH=tom_binaries/tom,
   as every build of the layer (the shared step records in .buildkit/steps
   stay where the other hosts find them): :versioner :pubget :d4rtgen
   :reflectiongenerator --no-cache :compiler. Before :d4rtgen regenerates a
   consumer, its tom_d4rt_generator lock is moved to the installed generator
   (pub upgrade of that package alone), so its freshness test certifies the
   bridges the build writes; a consumer whose constraint does not admit the
   installed generator is not regenerated and is reported.
3. Every binary the run wrote into tom/<platform>/ that is no release binary
   moves to tom_binaries/all/<platform>/, which tom_binaries/.gitignore
   ignores (/all/; the run refuses without it).
4. buildkit, findproject and wssetup (tom_build_kit opts out of being
   compiled by buildkit) are compiled to <name>.new beside their target, the
   target renamed aside to <name>.old (a running executable can be renamed,
   also on Windows), the new one given its name; *.old is deleted on the next
   run. When the running buildkit is too old for this command,
   tom_build_kit/bootstrap_binaries.sh builds buildkit instead.
5. The short names: a symlink on macOS and Linux; on Windows a Git Bash
   script and a .cmd, and a hard link (bk.exe).
6. What the build wrote into the workspace's repositories (version stamps,
   generator locks, regenerated *.b.dart bridges) is committed by path, one
   commit per repository; a file of those kinds that had changes before the
   run is held (reported, not committed), and so are the bridges of a project
   whose lock is held (lock and bridges are one pair). tom_binaries itself
   is committed and pushed by :skill-push-binaries.

The binaries another tool builds (tom_bs's extension copy, tomspecs, the
Tom Secrets Manager) and the bundled ones (MarkText, pdfium, sqlite_vec) are
named and left as they are. -n shows the commands and changes nothing.

--as-committed builds the state the repositories have committed and leaves
them as they were (the fleet skill tom_create_all_binaries builds this way;
a build by hand without it behaves as described above):

- no :versioner: the committed version stamps are compiled as they are;
- :pubget --enforce-lockfile --upgrade-untracked (a project with a tracked
  pubspec.lock gets exactly its lock; one whose lock is untracked gets pub
  upgrade, the newest resolution its constraints allow, the same on every
  host: what a host resolved months ago is no part of the committed state,
  and the freshness check judges a library's generated files against it);
- no :d4rtgen and no :reflectiongenerator: :regenerate --check --only
  bridges --only reflection runs instead, and a generated file that is not
  current is reported (not-current), never rewritten;
- buildkit itself is compiled without a :versioner, its pub get enforcing
  its lock;
- no commit (step 6): every tracked file the build changed is put back and
  every file it added is removed, so git status of every repository walked
  is what it was before the run; each is named (restored). A file that was
  already changed before the run gets its earlier content back.

:skill-build-core-binaries builds the core binaries only (buildkit with
findproject and wssetup, testkit, issuekit, d4rtgen, reflectiongenerator,
astgen, tom_bs), with the same steps and the same --as-committed.
''';

const skillbuildbinariesCommand = CommandDefinition(
  name: 'skill-build-binaries',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: 'Build the release binaries into tom_binaries/tom/<platform>/, buildkit itself included',
  details: _skillBuildDetails,
  exitCodes: {
    0: 'every release binary of this platform was built and is in place',
    1: 'a build step failed or a release binary was not written',
    2: 'refused (the release set does not add up, no tom_binaries, all/ not ignored)',
  },
  options: skillbuildbinariesOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :skill-build-binaries --list',
    'buildkit :skill-build-binaries',
    'buildkit :skill-build-binaries -n',
    'buildkit :skill-build-binaries --json',
  ],
);

const skillbuildallbinariesCommand = CommandDefinition(
  name: 'skill-build-all-binaries',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: 'Build every binary of every project (the check that everything compiles): the release ones into tom/<platform>/, the others into the ignored all/<platform>/',
  details: _skillBuildDetails,
  exitCodes: {
    0: 'the full build passed and every release binary is in place',
    1: 'a build step failed or a release binary was not written',
    2: 'refused (the release set does not add up, no tom_binaries, all/ not ignored)',
  },
  options: skillbuildbinariesOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :skill-build-all-binaries',
    'buildkit :skill-build-all-binaries -n',
  ],
);

const skillbuildcorebinariesCommand = CommandDefinition(
  name: 'skill-build-core-binaries',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: 'Build the core binaries into tom_binaries/tom/<platform>/: buildkit (bk, findproject, wssetup), testkit, issuekit, d4rtgen, reflectiongenerator, astgen, tom_bs',
  details: _skillBuildDetails,
  exitCodes: {
    0: 'every core binary of this platform was built and is in place',
    1: 'a build step failed or a core binary was not written',
    2: 'refused (the release set does not add up, no tom_binaries, all/ not ignored)',
  },
  options: skillbuildbinariesOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :skill-build-core-binaries',
    'buildkit :skill-build-core-binaries --as-committed',
    'buildkit :skill-build-core-binaries -n',
  ],
);

/// Options for skill-push-binaries.
const skillpushbinariesOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'binaries',
    description: 'The tom_binaries clone (default: the kind: binaries entry of repos.yaml for this host)',
    valueName: 'dir',
  ),
  OptionDefinition.flag(
    name: 'quiet',
    description: 'No [info] lines (the skills\' --quiet)',
  ),
  OptionDefinition.flag(
    name: 'json',
    description:
        'The run report as one JSON document instead of the skill\'s log lines',
  ),
];

const skillpushbinariesCommand = CommandDefinition(
  name: 'skill-push-binaries',
  usageExitCode: skillUsageExitCode,
  group: fleetSkillsGroup,
  description: 'Commit tom_binaries and push it, rebased onto what the other platforms pushed; never forced',
  details: '''
The skill tom_push_binaries on this host's kind: binaries entry of
repos.yaml, with its log lines and exit codes: git add -A; a clean tree
without unpushed commits is a no-op. One commit "chore: refresh binaries
(<platforms>) at <iso time>" (the platforms of the staged paths, never the
host). Fetch; a clone whose history shares no commit with origin's is
refused (origin was recreated: delete it and clone it fresh). Behind
origin, the build is rebased onto what the other platforms pushed; a path
both sides changed (the same platform built elsewhere too) is taken from
this build. A rebase git refuses before it starts (on Windows a fresh .exe
held open) is tried again TOM_BIN_REBASE_TRIES times (default 6),
TOM_BIN_REBASE_WAIT seconds apart (default 10); the rebase counts only
when HEAD contains origin/<default branch>. Push, never forced; origin
moved meanwhile: fetch, rebase, push again, three rounds at most. A host
without the clone has nothing to push (exit 0). --dry-run logs the
commands; --quiet leaves out the [info] lines. --json writes the run
report instead (no fleet setup needed; the clone from --binaries, else
repos.yaml, else <workspace>/tom_binaries).
''',
  exitCodes: {
    0: 'pushed, nothing to push, or not cloned',
    1: 'the add, commit, fetch, rebase or push failed, the history is unrelated to origin\'s, or repos.yaml names no binaries clone',
    2: 'no fleet setup naming this machine (without --json)',
  },
  options: skillpushbinariesOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  needsEnvironment: false,
  examples: [
    'buildkit :skill-push-binaries',
    'buildkit :skill-push-binaries --dry-run',
    'buildkit :skill-push-binaries --quiet',
    'buildkit :skill-push-binaries --json',
  ],
);

/// Buildkit tool definition.
final buildkitTool = ToolDefinition(
  name: 'buildkit',
  description: 'Pipeline-based build orchestration tool',
  version: BuildkitVersionInfo.version,
  versionString: 'BuildKit ${BuildkitVersionInfo.versionLong}',
  mode: ToolMode.multiCommand,
  wiringFile: ToolDefinition.kAutoWiringFile,
  helpTopics: [
    ...defaultHelpTopics,
    ...gitstatusMessages.helpTopics,
    wsTopic,
    wsOptionsTopic({
      ':ws-push': {for (final o in wspushOptions) o.name},
      ':ws-update': {for (final o in wsupdateOptions) o.name},
      ':ws-repo-cleanup': {for (final o in wsrepocleanupOptions) o.name},
    }),
    ...wsAllMessages.helpTopics,
    ...skillAllMessages.helpTopics,
    skillJsonTopic,
    ...binAllMessages.helpTopics,
  ],
  features: const NavigationFeatures(
    projectTraversal: true,
    gitTraversal: true,
    recursiveScan: true,
    interactiveMode: false,
    dryRun: true,
    jsonOutput: false,
    verbose: true,
  ),
  globalOptions: const [
    OptionDefinition.flag(
      name: 'guide',
      abbr: 'g',
      description:
          'Ask the questions of a guided flow first (the git commands that '
          'have one), then run with the answers',
    ),
    OptionDefinition.flag(
      name: 'list',
      abbr: 'l',
      description:
          'Run nothing; list the commands and pipelines, or with a '
          'command the projects it would run on',
    ),
    OptionDefinition.flag(
      name: 'workspace-recursion',
      abbr: 'w',
      description:
          'Also run in the sub-workspaces the scan skips (each with its own '
          'buildkit_master.yaml)',
    ),
  ],
  commands: [
    // Build tools
    buildCommand,
    cleanCommand,
    versionerCommand,
    bumpversionCommand,
    bumppubspecCommand,
    compilerCommand,
    runnerCommand,
    cleanupCommand,
    dependenciesCommand,
    boundariesCommand,
    apidocCommand,
    apisummaryCommand,
    apireferenceCommand,
    doccheckCommand,
    mdformatCommand,
    mdLinksCommand,
    mdRelinkCommand,
    configSchemasCommand,
    statsCommand,
    checkCommand,
    locksCommand,
    publishCommand,
    docIndexCommand,
    licensesCommand,
    doctorCommand,
    diskcareCommand,
    modelCommand,
    toolCommand,
    regenerateCommand,
    runCommand,
    benchCommand,
    pipelineCommand,
    packageCommand,
    bundleNativeCommand,
    releaseCommand,
    configSetCommand,
    configAddCommand,
    configRemoveCommand,
    docsiteCommand,
    publisherCommand,
    projectsCommand,
    statusCommand,
    buildsorterCommand,
    unreferencedCommand,
    executeCommand,
    // Pub commands
    pubgetCommand,
    pubgetallCommand,
    pubupdateCommand,
    pubupdateallCommand,
    // Git tools
    gitCommand,
    gitstatusCommand,
    gitcommitCommand,
    gitpushCommand,
    gitpullCommand,
    // Workspace commands
    wspushCommand,
    wsupdateCommand,
    wsrepocleanupCommand,
    wsinstallCommand,
    skillreconcileCommand,
    skillstatusCommand,
    skilldirtyscanCommand,
    skillbuildbinariesCommand,
    skillbuildallbinariesCommand,
    skillbuildcorebinariesCommand,
    skillpushbinariesCommand,
    skillreposCommand,
    skillworkspacesCommand,
    skillsetupworkspaceCommand,
    ...mergeDriverCommands,
    ...dirtySkillCommands,
    ...stashSkillCommands,
    ...fleetStatusSkillCommands,
    ...fleetRunSkillCommands,
    ...codeSkillCommands,
    ...aiSkillCommands,
    ...miscSkillCommands,
    gitbranchCommand,
    gittagCommand,
    gitcheckoutCommand,
    gitresetCommand,
    gitcleanCommand,
    gitsyncCommand,
    gitpruneCommand,
    gitstashCommand,
    gitunstashCommand,
    gitcompareCommand,
    gitmergeCommand,
    gitsquashCommand,
    gitrebaseCommand,
    // Other
    findProjectCommand,
    wssetupCommand,
    dcliCommand,
  ],
  helpFooter: '''
Execution Modes:
  Project Mode (default): Runs from current directory with -s . -r -b defaults
  Workspace Mode:         Runs from workspace root (triggered by -R, -s <path>, -i, -o)

Pipeline Execution:
  Pipelines are defined in buildkit_master.yaml under pipelines: (not in a project's buildkit.yaml).
  Run a pipeline by name: buildkit <pipeline-name>

Configuration:
  buildkit_master.yaml — Workspace-level configuration
  buildkit.yaml        — Project-level configuration
''',
);
