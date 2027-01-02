/// Buildkit v2 — Build orchestration tool using tom_build_base v2.
///
/// This file defines the buildkit tool using the v2 CLI framework.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../version.versioner.dart';
import '../wssetup/wssetup_tool.dart' show wssetupOptions;
import 'executors/git_executors.dart' show gitstatusMessages;
import 'binaries/binaries_messages.dart' show binAllMessages;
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

// =============================================================================
// Common Options
// =============================================================================

/// Options for versioner command.
/// `--dump-config` of the commands whose executors read it
/// ([CliArgs.dumpConfig]): a tool accepts only the options it declares.
const dumpConfigOption = OptionDefinition.flag(
  name: 'dump-config',
  description: 'Show the configuration the command would use; run nothing',
);

const versionerOptions = <OptionDefinition>[
  dumpConfigOption,
  OptionDefinition.flag(
    name: 'force',
    abbr: 'f',
    description:
        'Run it in every project, also where its inputs did not change '
        'since its last successful run',
  ),
  OptionDefinition.option(
    name: 'output',
    abbr: 'O',
    description: 'Output file path relative to project',
    defaultValue: 'lib/src/version.versioner.dart',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'no-git',
    description: 'Skip git commit hash in version file',
  ),
  OptionDefinition.option(
    name: 'version',
    description: 'Override version string (instead of pubspec.yaml)',
    valueName: 'version',
  ),
  OptionDefinition.option(
    name: 'variable-prefix',
    description:
        'Prefix for generated class name (e.g., "myApp" → MyAppVersionInfo)',
    valueName: 'name',
  ),
];

/// Options for bumpversion command.
const bumpversionOptions = <OptionDefinition>[
  dumpConfigOption,
  OptionDefinition.multi(
    name: 'minor',
    description: 'Projects to bump minor version (comma-separated or repeated)',
    valueName: 'projects',
  ),
  OptionDefinition.multi(
    name: 'major',
    description: 'Projects to bump major version (comma-separated or repeated)',
    valueName: 'projects',
  ),
  OptionDefinition.flag(
    name: 'versioner',
    description: 'Run versioner after bumping to regenerate version files',
  ),
  OptionDefinition.flag(
    name: 'changelog',
    description:
        'Draft the new version\'s CHANGELOG.md section from the commits '
        'since the version last changed (an existing section is kept)',
  ),
];

/// Options for bumppubspec command.
const bumppubspecOptions = <OptionDefinition>[
  dumpConfigOption,
  OptionDefinition.multi(
    name: 'refs',
    description: 'Package names to update (comma-separated or repeated); defaults to auto-discovery',
    valueName: 'package',
  ),
  OptionDefinition.flag(
    name: 'replace-any',
    description: 'Replace "any" dependency constraints',
  ),
  OptionDefinition.flag(
    name: 'replace-path',
    description: 'Replace path: dependencies with concrete versions',
  ),
  OptionDefinition.flag(
    name: 'replace-git',
    description: 'Replace git: dependencies with concrete versions',
  ),
];

/// Options for compiler command.
const compilerOptions = <OptionDefinition>[
  dumpConfigOption,
  OptionDefinition.flag(
    name: 'force',
    abbr: 'f',
    description:
        'Run it in every project, also where its inputs did not change '
        'since its last successful run',
  ),
  OptionDefinition.flag(
    name: 'no-cache',
    description:
        'Compile instead of copying a binary from the build cache, and do not '
        'store the result in it',
  ),
  OptionDefinition.flag(
    name: 'all-platforms',
    description:
        'Compile every target a section lists, not only the current '
        'platform (cross-compilation reaches Linux targets only)',
  ),
  OptionDefinition.multi(
    name: 'targets',
    abbr: 't',
    description:
        'Compile the listed targets a section matches '
        '(e.g., linux-x64,darwin-arm64)',
    valueName: 'platform',
  ),
  OptionDefinition.multi(
    name: 'executable',
    abbr: 'e',
    description:
        'Executable file(s) filter (e.g., buildkit.dart,compiler.dart)',
    valueName: 'file',
  ),
];

/// Options for runner command.
const runnerOptions = <OptionDefinition>[
  dumpConfigOption,
  OptionDefinition.flag(
    name: 'force',
    abbr: 'f',
    description:
        'Run it in every project, also where its inputs did not change '
        'since its last successful run',
  ),
  OptionDefinition.option(
    name: 'command',
    abbr: 'c',
    description: 'Build runner command (build, watch, clean)',
    valueName: 'cmd',
  ),
  OptionDefinition.multi(
    name: 'include-builders',
    abbr: 'I',
    description: 'Only run these builders',
    valueName: 'builder',
  ),
  OptionDefinition.multi(
    name: 'exclude-builders',
    description: 'Exclude these builders',
    valueName: 'builder',
  ),
  OptionDefinition.option(
    name: 'config',
    description: 'Build config name',
    valueName: 'name',
  ),
  OptionDefinition.flag(name: 'release', description: 'Build in release mode'),
  OptionDefinition.flag(
    name: 'delete-conflicting',
    description: 'Delete conflicting outputs without prompting',
  ),
];

/// Options for cleanup command.
const cleanupOptions = <OptionDefinition>[
  dumpConfigOption,
  OptionDefinition.flag(
    name: 'force',
    abbr: 'f',
    description: 'Skip safety check on file count',
  ),
  OptionDefinition.option(
    name: 'max-files',
    abbr: 'M',
    description: 'Maximum files to delete without --force (default: 100)',
    valueName: 'count',
  ),
];

/// Options for dependencies command.
const dependenciesOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'dev',
    abbr: 'd',
    description: 'Show dev dependencies only',
  ),
  OptionDefinition.flag(
    name: 'all',
    abbr: 'a',
    description: 'Show all dependencies (normal + dev)',
  ),
  OptionDefinition.flag(
    name: 'deep',
    abbr: 'D',
    description: 'Show recursive dependency tree',
  ),
];

/// Options for publisher command.
const publisherOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'show-all',
    abbr: 'a',
    description: 'Include projects with publish_to: none',
  ),
  OptionDefinition.flag(
    name: 'fix',
    abbr: 'f',
    description: 'Attempt to fix common publishing issues',
  ),
];

/// Options for pubget/pubupdate commands.
const pubOptions = <OptionDefinition>[
  OptionDefinition.flag(name: 'offline', description: 'Use cached packages'),
];

/// Options for the pubget commands.
const pubgetOptions = <OptionDefinition>[
  ...pubOptions,
  OptionDefinition.flag(
    name: 'enforce-lockfile',
    description:
        'pub get --enforce-lockfile where pubspec.lock is tracked: exactly '
        'the committed lock, never a write or an upgrade (an untracked lock '
        'resolves as always)',
  ),
  OptionDefinition.flag(
    name: 'upgrade-untracked',
    description:
        'pub upgrade where pubspec.lock is not tracked (a library): the '
        'newest resolution its constraints allow, the same on every host; a '
        'tracked lock is left to pub get (or --enforce-lockfile)',
  ),
  OptionDefinition.flag(
    name: 'no-lock-repair',
    description:
        'Do not repair the library lock first (by default a stale tom_* '
        'resolution against pub.dev gets pub upgrade --unlock-transitive of '
        'it before pub get)',
  ),
];

/// Options for status command.
/// Options for the boundaries command.
const boundariesOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'json',
    description: 'One JSON report per project, one per line',
  ),
  OptionDefinition.flag(
    name: 'tests',
    description: 'Also check test/ (overrides the rules\' tests: flag)',
  ),
];

/// Options for the apidoc command.
const apidocOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'output',
    description:
        'Folder for the API docs, relative to each package '
        '(default build/api_doc; never inside doc/)',
    valueName: 'dir',
  ),
];

/// Options for the apisummary command.
const apisummaryOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'strict',
    description:
        'Exit 1 when a summary misses public API or names API '
        'that does not exist',
  ),
];

/// Options for the apireference command.
const apireferenceOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'output',
    description:
        'Folder for the reference, relative to each package '
        '(default build/api_reference; never inside doc/)',
    valueName: 'dir',
  ),
  OptionDefinition.option(
    name: 'md2pdf',
    description:
        'The tom_md2pdf executable (default: md2pdf of the binaries layer, '
        'on PATH)',
    valueName: 'path',
  ),
  OptionDefinition.option(
    name: 'timeout',
    description:
        'Seconds md2pdf may take per package before it is stopped '
        '(default 600)',
    valueName: 'seconds',
  ),
];

/// Options for the doccheck command.
const doccheckOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'strict',
    description: 'Exit 1 when a package lacks a document or README section',
  ),
];

/// Options for the mdformat command.
const mdformatOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'check',
    description:
        'Write nothing; list the files that are not formatted and exit 1 '
        'when there is one',
  ),
  OptionDefinition.multi(
    name: 'exclude',
    description:
        'Leave out the files matching this glob (relative to the current '
        'folder, e.g. `doc/legacy/**`); repeatable',
    valueName: 'glob',
  ),
];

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

/// Options for the config-schemas command.
const configSchemasOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'check',
    description:
        'Write nothing; list the schema files that are not current and exit 1 '
        'when there is one',
  ),
  OptionDefinition.option(
    name: 'out',
    description:
        'Write into this folder instead of the Tom root\'s '
        '.tom/json-schema/buildkit/',
    valueName: 'folder',
  ),
];

/// Options for the tool command.
const toolOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'list',
    description: 'List the programs the projects declare under tools:',
  ),
  OptionDefinition.flag(
    name: 'fresh',
    description:
        'Run the program with its freshness: arguments (a check '
        'that writes nothing; exit 0 when its outputs are current)',
  ),
  OptionDefinition.flag(
    name: 'rebuild',
    description: 'Compile the program again, whatever its cache holds',
  ),
];

/// Options for the regenerate command.
const regenerateOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'check',
    description:
        'Say whether the outputs are current, writing none of them '
        '(exit 1 when a step is not)',
  ),
  OptionDefinition.multi(
    name: 'only',
    description:
        'Only this step (an entry\'s name, d4rtgen, reflectiongenerator) or '
        'kind (fixtures, schemas, openapi, migrations, assets, bridges, '
        'reflection); repeatable or comma-separated',
    valueName: 'step',
  ),
  OptionDefinition.multi(
    name: 'path',
    description:
        'Only the projects at, below or above this path; repeatable or '
        'comma-separated',
    valueName: 'path',
  ),
  OptionDefinition.multi(
    name: 'repo',
    description:
        'Only the projects of this repository (its path); repeatable or '
        'comma-separated',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'force',
    description: 'Run every step, whatever its hashes say',
  ),
];

/// Options for the model command.
const modelOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'json',
    description:
        'Print the model as one JSON document '
        '(buildkit_model.schema.json)',
  ),
];

/// Options for the config-set, config-add and config-remove commands.
const configEditOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'value',
    description:
        'The value, instead of the third argument (for a value that '
        'starts with `-`)',
    valueName: 'yaml',
  ),
  OptionDefinition.flag(
    name: 'string',
    description: 'Take the value as a string, not as YAML (`3` stays "3")',
  ),
  OptionDefinition.flag(
    name: 'force',
    description: 'Write an edit that breaks the file\'s schema',
  ),
  OptionDefinition.flag(
    name: 'json',
    description: 'Print the result as one JSON document',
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

/// Options for the publish command.
const publishOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'no-raise',
    description:
        'Step 7: leave a consumer whose own constraint excludes the release '
        'held (by default it is raised to ^<version> and kept when analyze '
        'passes)',
  ),
  OptionDefinition.flag(
    name: 'scan',
    description:
        'Only say whether each package is on pub.dev as it is here '
        '(NOT-ON-PUB, AHEAD, DRIFT, SAME, INTERNAL); publishes nothing',
  ),
  OptionDefinition.flag(
    name: 'verify',
    description:
        'Run each published package\'s own tests from its archive on pub.dev, '
        'against hosted dependencies; publishes nothing',
  ),
  OptionDefinition.flag(
    name: 'preflight',
    description:
        'With --verify: each package\'s own tests on the local tree, before '
        'a publish',
  ),
  OptionDefinition.flag(
    name: 'allow-drift',
    description:
        'With --verify: run the archive even when the local package is not '
        'what is published',
  ),
  OptionDefinition.flag(
    name: 'strict',
    description: 'With --verify: a skipped package fails',
  ),
  OptionDefinition.option(
    name: 'jobs',
    description: 'Dependent versions probed at once (default 4)',
    valueName: 'n',
  ),
  OptionDefinition.flag(
    name: 'newest-only',
    description: 'Probe only the newest line of each published dependent',
  ),
];

/// Options for the doc-index command.
const docIndexOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'check',
    description: 'Write nothing; exit 1 when the section is stale',
  ),
];

/// Options for the licenses command.
const licensesOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'write',
    description: 'Also write the overview as Markdown to this file',
    valueName: 'file.md',
  ),
  OptionDefinition.flag(
    name: 'offline',
    description: 'Do not ask GitHub: every visibility is unknown',
  ),
  OptionDefinition.flag(
    name: 'strict',
    description: 'Exit 1 when there is a finding',
  ),
  OptionDefinition.flag(name: 'quiet', description: 'Only the findings'),
];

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

/// Options for the doctor command.
const doctorOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'path',
    description:
        'Where the package configs are looked for (default the workspace '
        'folder)',
    valueName: 'folder',
  ),
  OptionDefinition.flag(
    name: 'summary',
    description: 'Count the missing package roots instead of listing them',
  ),
  OptionDefinition.flag(name: 'quiet', description: 'Only the findings'),
];

/// Options for the locks command.
const locksOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'check',
    description:
        'The default: every application tracks its lock, and no tracked '
        'lock is behind pub.dev',
  ),
  OptionDefinition.flag(
    name: 'all',
    description:
        'With --check: judge the currency of every lock below the walk, '
        'not only the tracked application locks',
  ),
  OptionDefinition.flag(
    name: 'apply',
    description:
        'Write the anchored `!/pubspec.lock` re-include where an '
        'application\'s lock is ignored (commits nothing)',
  ),
  OptionDefinition.flag(
    name: 'enforce',
    description:
        '`pub get --enforce-lockfile` in every application with a tracked '
        'lock; exit 1 naming each that does not match its pubspec',
  ),
  OptionDefinition.flag(
    name: 'refresh',
    description:
        'Where --enforce-lockfile fails, `pub get` (never upgrades) and name '
        'the lock it rewrote',
  ),
  OptionDefinition.option(
    name: 'upgrade-for',
    description:
        '`pub upgrade` in this Dart package and every application that '
        'depends on it; list each tracked lock it changed',
    valueName: 'package path',
  ),
  OptionDefinition.option(
    name: 'consumers-of',
    description:
        'After a release: move every lock resolving an older hosted version '
        'of this package onto the newest one',
    valueName: 'package',
  ),
  OptionDefinition.option(
    name: 'target-version',
    description:
        'With --consumers-of: the version to move to (default: pub.dev\'s '
        'latest)',
    valueName: 'version',
  ),
  OptionDefinition.flag(
    name: 'test',
    description: 'With --consumers-of: testkit in every upgraded package',
  ),
  OptionDefinition.flag(
    name: 'no-raise',
    description:
        'With --consumers-of: leave a consumer whose own constraint excludes '
        'the release held (by default it is raised to ^<version> and kept '
        'when analyze passes)',
  ),
  OptionDefinition.flag(
    name: 'upgrade',
    description:
        'The repair: `pub upgrade --unlock-transitive <the stale tom_* '
        'packages>` in every lock with one (nothing else moves), then the '
        'packages that reach a moved one by path',
  ),
  OptionDefinition.flag(
    name: 'libraries-only',
    description:
        'With --upgrade: move only the ignored (library) locks; the tracked '
        'application locks are left as committed (the step the fleet pull '
        'runs on every host). A library lock held by a resolution of its own '
        'lock gets a plain `pub upgrade`',
  ),
  OptionDefinition.flag(
    name: 'commit-dirty',
    description:
        'Commit each modified tracked application lock that resolves '
        '(the safety net of push and reconcile)',
  ),
  OptionDefinition.option(
    name: 'host',
    description:
        'With --commit-dirty: the host named in the commit message '
        '(default: this machine\'s name)',
    valueName: 'host',
  ),
  OptionDefinition.option(
    name: 'path',
    description:
        'Only the packages at or below this folder (relative to here, else '
        'to the Tom root)',
    valueName: 'path',
  ),
];

/// Options for the stats command.
const statsOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'days',
    description: 'The window: the runs of the last <n> days (default 30)',
    valueName: 'n',
  ),
  OptionDefinition.option(
    name: 'top',
    description: 'How many entries each list shows (default 10)',
    valueName: 'n',
  ),
  OptionDefinition.option(
    name: 'command',
    description:
        'Only the runs of this command (`compiler` or `:compiler`) '
        'or pipeline',
    valueName: 'name',
  ),
  OptionDefinition.flag(
    name: 'json',
    description: 'Print the summary as one JSON document',
  ),
  OptionDefinition.flag(
    name: 'last',
    description:
        'Print the latest run of the current project (else the '
        'workspace folder) as the run report',
  ),
  OptionDefinition.flag(
    name: 'scripts',
    description:
        'List the scripts buildkit ran, from the run statistics '
        '(testlog/results/script-stats.json of the workspace folder and '
        'the Tom root): runs, last run, last and average duration, code',
  ),
];

/// Options for the docsite command.
const docsiteOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'output',
    description:
        'Folder for the site, relative to the workspace root '
        '(default build/doc_site; never inside doc/)',
    valueName: 'dir',
  ),
  OptionDefinition.option(
    name: 'api-doc',
    description:
        'Each package\'s dartdoc output, relative to the package '
        '(default build/api_doc, where :apidoc writes)',
    valueName: 'dir',
  ),
];

/// Options for the projects command.
const projectsOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'json',
    description:
        'One JSON document on stdout: {formatVersion, tool, root, count, '
        'projects: [{id, idFromBuildkit, name, path, absolutePath, language, '
        'type, natures, customNatures, version?, description?}]}; with '
        '--check-ids {findings: [...]}, with --natures {natures: [...]}',
  ),
  OptionDefinition.flag(
    name: 'check-ids',
    description:
        'Check the projects\' identity: a missing project_id, an id breaking '
        '^[A-Z][A-Z0-9]{1,7}\$, an id or name used twice (with every path), a '
        'custom nature breaking ^[a-z][a-z0-9-]*\$ or taking a detected '
        'nature\'s name; exit 1 on findings. Run it after adding a project',
  ),
  OptionDefinition.flag(
    name: 'natures',
    description:
        'Every nature in use, detected and custom (buildkit.yaml natures:), '
        'with its project count',
  ),
  OptionDefinition.flag(
    name: 'all',
    description:
        'Every project of the tree: leave out the navigation: excludes of '
        'buildkit_master.yaml (skip markers and the selection options still '
        'apply)',
  ),
];

const statusOptions = <OptionDefinition>[
  OptionDefinition.flag(name: 'json', description: 'Output in JSON format'),
  OptionDefinition.flag(
    name: 'skip-binaries',
    description: 'Skip binary version checks',
  ),
  OptionDefinition.flag(
    name: 'skip-git',
    description: 'Skip git status checks',
  ),
];

// =============================================================================
// Git Command Options
// =============================================================================

/// Options for gitstatus command.
const gitstatusOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'details',
    abbr: 'd',
    description: 'Show detailed status information',
  ),
  OptionDefinition.flag(
    name: 'no-fetch',
    description: 'Skip fetching from remote before status',
  ),
  OptionDefinition.flag(name: 'stash', description: 'Show stash information'),
  OptionDefinition.flag(
    name: 'json',
    description:
        'One JSON document on stdout: the run report (command, root, host, '
        'exitCode, summary, messages with code, level, repository) and '
        'repositories: [{path, name, kind, class, branch, detached, head, '
        'expectedBranch, expectedFrom, offBranch, compareWith, ahead, '
        'behind, changes, pin?, offPin?}]',
  ),
];

/// Options for gitcommit command.
const gitcommitOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'message',
    abbr: 'm',
    description: 'Commit message',
    valueName: 'msg',
  ),
  OptionDefinition.multi(
    name: 'only',
    description:
        'Stage and commit exactly these paths (repeatable or comma-separated; '
        'relative to each repository, or absolute); a path of another '
        'repository is ignored there',
    valueName: 'path',
  ),
  OptionDefinition.flag(
    name: 'all',
    abbr: 'a',
    description:
        'Stage every change first (git add -A). Without --only or --all '
        'nothing is staged: what is already staged is committed',
  ),
  OptionDefinition.flag(name: 'amend', description: 'Amend last commit'),
  OptionDefinition.flag(
    name: 'push',
    description: 'Push the checked-out branch after the commit (never forced)',
  ),
];

/// Options for gitpull command.
const gitpullOptions = <OptionDefinition>[
  OptionDefinition.flag(name: 'rebase', description: 'Rebase instead of merge'),
  OptionDefinition.flag(name: 'ff-only', description: 'Fast-forward only'),
];

/// Options for gitbranch command.
const gitbranchOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'create',
    abbr: 'c',
    description: 'Create new branch',
    valueName: 'name',
  ),
  OptionDefinition.option(
    name: 'delete',
    abbr: 'd',
    description: 'Delete branch',
    valueName: 'name',
  ),
  OptionDefinition.flag(
    name: 'all',
    abbr: 'a',
    description: 'Show all branches (including remotes)',
  ),
];

/// Options for gittag command.
const gittagOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'create',
    abbr: 'c',
    description: 'Create new tag',
    valueName: 'name',
  ),
  OptionDefinition.option(
    name: 'message',
    abbr: 'm',
    description: 'Tag message (creates annotated tag)',
    valueName: 'msg',
  ),
  OptionDefinition.option(
    name: 'delete',
    abbr: 'd',
    description: 'Delete tag',
    valueName: 'name',
  ),
  OptionDefinition.flag(name: 'push', description: 'Push tags after creating'),
];

/// Options for gitcheckout command.
const gitcheckoutOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'branch',
    abbr: 'b',
    description: 'Branch to checkout',
    valueName: 'name',
  ),
  OptionDefinition.flag(
    name: 'create',
    abbr: 'c',
    description: 'Create branch if it doesn\'t exist',
  ),
];

/// Options for gitreset command.
const gitresetOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'hard',
    description: 'Hard reset (discard changes)',
  ),
  OptionDefinition.flag(
    name: 'soft',
    description: 'Soft reset (keep changes staged)',
  ),
  OptionDefinition.option(
    name: 'to',
    description: 'Reset to specific commit/ref',
    valueName: 'ref',
  ),
];

/// Options for gitclean command.
const gitcleanOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'directories',
    abbr: 'd',
    description: 'Remove untracked directories too',
  ),
  OptionDefinition.flag(name: 'force', abbr: 'f', description: 'Force removal'),
];

/// Options for gitsync command.
const gitsyncOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'rebase',
    description: 'Rebase instead of merge when pulling',
  ),
];

/// Options for gitprune command.
const gitpruneOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'remote',
    description: 'Remote to prune (default: origin)',
    valueName: 'name',
  ),
];

/// Options for gitstash command.
const gitstashOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'message',
    abbr: 'm',
    description: 'Stash message',
    valueName: 'msg',
  ),
  OptionDefinition.flag(
    name: 'include-untracked',
    abbr: 'u',
    description: 'Include untracked files',
  ),
];

/// Options for gitunstash command.
const gitunstashOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'pop',
    description: 'Pop stash (remove after applying)',
  ),
  OptionDefinition.option(
    name: 'index',
    description: 'Stash index to restore',
    valueName: 'n',
  ),
];

/// Options for gitcompare command.
const gitcompareOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'base',
    description: 'Base branch/ref to compare against',
    valueName: 'ref',
  ),
  OptionDefinition.flag(name: 'stat', description: 'Show diffstat only'),
];

/// Options for gitmerge command.
const gitmergeOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'branch',
    abbr: 'b',
    description: 'Branch to merge from',
    valueName: 'name',
  ),
  OptionDefinition.flag(
    name: 'no-ff',
    description: 'Create merge commit even for fast-forward',
  ),
  OptionDefinition.flag(
    name: 'squash',
    description: 'Squash commits before merging',
  ),
];

/// Options for gitsquash command.
const gitsquashOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'count',
    abbr: 'n',
    description: 'Number of commits to squash',
    valueName: 'n',
  ),
  OptionDefinition.option(
    name: 'message',
    abbr: 'm',
    description: 'Squash commit message',
    valueName: 'msg',
  ),
];

/// Options for gitrebase command.
const gitrebaseOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'onto',
    description: 'Rebase onto branch',
    valueName: 'branch',
  ),
  OptionDefinition.flag(
    name: 'interactive',
    abbr: 'i',
    description: 'Interactive rebase',
  ),
  OptionDefinition.flag(
    name: 'continue',
    description: 'Continue rebase after resolving conflicts',
  ),
  OptionDefinition.flag(name: 'abort', description: 'Abort rebase'),
];

/// Options for git passthrough command.
const gitOptions = <OptionDefinition>[
  // Git passthrough takes all arguments after --
];

// =============================================================================
// Other Command Options
// =============================================================================

/// Options for buildsorter command.
const buildsorterOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'reverse',
    description: 'Show reverse build order',
  ),
  OptionDefinition.flag(
    name: 'names',
    description: 'Show package names instead of paths',
  ),
];

/// Options for execute command.
const executeOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'condition',
    abbr: 'c',
    description:
        'Boolean placeholder condition to filter folders (e.g., dart.exists)',
    valueName: 'placeholder',
  ),
  OptionDefinition.flag(
    name: 'summary',
    abbr: 'S',
    description: 'Print a summary of executed commands with project names',
  ),
];

/// Options for dcli command.
const dcliOptions = <OptionDefinition>[
  OptionDefinition.option(
    name: 'init-source',
    description: 'Custom init source file',
    valueName: 'file',
  ),
  OptionDefinition.flag(
    name: 'no-init-source',
    description: 'Skip loading init source',
  ),
];

/// Options for findproject command.
const findProjectOptions = <OptionDefinition>[];

// =============================================================================
// Command Definitions - Build Tools
// =============================================================================

const versionerCommand = CommandDefinition(
  name: 'versioner',
  description: 'Generate version.versioner.dart files with build metadata',
  aliases: ['v', 'ver'],
  options: versionerOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :versioner',
    'buildkit :versioner --output lib/src/version.versioner.dart',
    'buildkit :versioner --variable-prefix myApp',
    'buildkit :versioner --force',
  ],
);

const bumpversionCommand = CommandDefinition(
  name: 'bumpversion',
  description:
      'Bump project versions across projects (pubspec.yaml, package.json, '
      'pyproject.toml, Cargo.toml, pom.xml)',
  aliases: ['bump'],
  options: bumpversionOptions,
  worksWithNatures: {DartProjectFolder, LanguageProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit -p tom_build_kit :bumpversion',
    'buildkit -p tom_build_kit :bumpversion --minor tom_build_kit --versioner',
    'buildkit -p tom_build_kit :bumpversion --minor tom_build_kit --changelog',
  ],
);

const bumppubspecCommand = CommandDefinition(
  name: 'bumppubspec',
  description: 'Update package version references in pubspec.yaml files',
  aliases: ['bumprefs'],
  options: bumppubspecOptions,
  worksWithNatures: {DartProjectFolder},
  requiresTraversal: false,
  supportsProjectTraversal: true,
  examples: [
    'buildkit -s . -r :bumppubspec',
    'bumppubspec --refs tom_build_base --replace-path',
  ],
);

const compilerCommand = CommandDefinition(
  name: 'compiler',
  description: 'Cross-platform Dart compilation',
  aliases: ['c', 'comp'],
  options: compilerOptions,
  worksWithNatures: {DartConsoleFolder, BuildkitFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :compiler',
    'buildkit :compiler --all-platforms',
    'buildkit :compiler --targets=linux-x64,darwin-arm64',
    'buildkit :compiler --executable=buildkit.dart,compiler.dart',
    'buildkit :compiler -e buildkit.dart -t linux-x64',
    'buildkit :compiler --force',
    'buildkit :compiler --force --no-cache',
  ],
);

const runnerCommand = CommandDefinition(
  name: 'runner',
  description: 'Build_runner wrapper with builder filtering',
  details: '''
Runs `dart run build_runner` in each project, for builders that need it
(freezed, json_serializable, ...). Reflection is not generated this way:
`:reflectiongenerator` runs the shared reflectiongenerator binary, which
writes the seeds and segments and checks them (`--check`, `--segment-only`);
the workspace pipelines (build, buildupdate, setup) run it, not :runner.''',
  options: runnerOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :runner',
    'buildkit :runner --command=watch',
    'buildkit :runner --include-builders=freezed',
    'buildkit :runner --force',
  ],
);

const cleanupCommand = CommandDefinition(
  name: 'cleanup',
  description: 'Clean generated and temporary files',
  aliases: ['cl'],
  options: cleanupOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :cleanup',
    'buildkit :cleanup --force',
    'buildkit :cleanup --max-files=200',
  ],
);

/// The natures `:build` and `:clean` work on: Dart projects and every other
/// SOM runtime language. (Tests are testkit's: `testkit :test`.)
const _projectActionNatures = {DartProjectFolder, LanguageProjectFolder};

const buildCommand = CommandDefinition(
  name: 'build',
  description:
      'Build each project with its language\'s tool, or with --profile a '
      'build profile or its application',
  details: '''
`buildkit :build` builds each selected project with its language's tool (or
the `build:` step of its `buildkit.yaml`).

`--profile <name>` runs the project's `build-profiles:` entry of that name
instead: its shell steps in order in the project folder, with its `env:`,
then each of its `outputs:` must match a file. `--profile application`
builds the project's `application:` for the host's platform and
`--profile <platform>` (`macos`, `linux`, `windows`, `web`, `android`,
`ios`) for that platform: a Dart entry with `dart compile exe` (the host's
platform) or `dart compile js` (web) into `<output>/<platform>/` with the
`bundle:` files beside it, a Flutter app with `flutter build <platform>`. A
project without that profile is passed over; `--dry-run` prints the
commands.
''',
  options: [
    OptionDefinition.option(
      name: 'profile',
      description:
          'A build-profiles: entry, application (the host\'s platform) or a '
          'platform of the application',
      valueName: 'name',
    ),
  ],
  worksWithNatures: _projectActionNatures,
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit -s tom_ai/ai_build -r --project "tom_som_*_runtime" :build',
    'buildkit :build --dry-run',
    'buildkit -p tom_brain :build --profile application',
    'buildkit :build --profile web',
  ],
);

const runCommand = CommandDefinition(
  name: 'run',
  description:
      'Run a project\'s run: profile (a Flutter app on a device, a Dart '
      'program, a command)',
  details: '''
`buildkit :run --profile <name> [--device <id>] [--config <c>]` runs the
`run:` profile of that name of the project of the current folder (or the
one `-p` names, or the only one that has it): its `command:` with its
`args:`, else `flutter run` for a Flutter app (`-d <device>`, `--debug`,
`--profile` or `--release`, `-t <target>`), else `dart run [<target>]`, in
the project folder with the profile's `env:`. `--device` and `--config`
override the profile's; the exit code is the program's; `--dry-run` prints
the command line.
''',
  exitCodes: {0: 'the program exited with 0', 2: 'no such profile'},
  options: [
    OptionDefinition.option(
      name: 'profile',
      description: 'The run: profile',
      valueName: 'name',
    ),
    OptionDefinition.option(
      name: 'device',
      description: 'The Flutter device, instead of the profile\'s',
      valueName: 'id',
    ),
    OptionDefinition.option(
      name: 'config',
      description: 'debug, profile or release, instead of the profile\'s',
      valueName: 'c',
    ),
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :run --profile gateways',
    'buildkit -p tom_webwork_app :run --profile desktop --device macos',
  ],
);

const benchCommand = CommandDefinition(
  name: 'bench',
  description:
      'Run the benchmarks (bench:) and their [PERF] lines; --collect keeps a '
      'run, --compare compares two',
  details: '''
`buildkit :bench [--only <name>] [--collect [--label <l>]] [--compare
[<before.csv> <after.csv>]]` runs the `bench:` programs of the selected
projects (`-p`, `--path`; default the project of the current folder, else
every project declaring one) and shows the `[PERF] op=<name> ms=<n>
[key=value ...]` lines they print.

`--collect` keeps each run as `testlog/bench/<bench>_<YYYYMMDD-HHMM>[-<label>].csv`
(header: bench, run, started, host, Dart version, commit, command).
`--compare` compares the two newest runs of each benchmark op by op (or the
two run files given): before, after, the ratio, and the ops beyond
`1 ± --tolerance` (default 0.25) named SLOWER or faster; ops under
`--noise-floor` ms (default 50) in both runs are noise.
`--fail-on-regression` exits 1 when an op got slower. With `--collect` and
`--compare` the run is kept and then compared with the one before.
''',
  exitCodes: {
    0: 'the benchmarks ran (with --compare --fail-on-regression: none slower)',
    1: 'a benchmark failed or printed no [PERF] line, or an op regressed',
    2: 'no selected project declares a benchmark',
  },
  options: [
    OptionDefinition.multi(
      name: 'only',
      description: 'Only this benchmark; repeatable or comma-separated',
      valueName: 'name',
    ),
    OptionDefinition.multi(
      name: 'path',
      description: 'Only the projects at, below or above this path',
      valueName: 'path',
    ),
    OptionDefinition.flag(
      name: 'collect',
      description: 'Keep each run as a run file in testlog/bench/',
    ),
    OptionDefinition.option(
      name: 'label',
      description: 'With --collect: appended to the run file\'s name',
      valueName: 'label',
    ),
    OptionDefinition.flag(
      name: 'compare',
      description:
          'Compare the two newest runs of each benchmark (or the two run '
          'files given)',
    ),
    OptionDefinition.option(
      name: 'tolerance',
      description: 'The ratio beyond 1 that counts as moved (default 0.25)',
      valueName: 'x',
    ),
    OptionDefinition.option(
      name: 'noise-floor',
      description: 'Ops under this many ms in both runs are noise (default 50)',
      valueName: 'ms',
    ),
    OptionDefinition.flag(
      name: 'fail-on-regression',
      description: 'With --compare: exit 1 when an op got slower',
    ),
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :bench',
    'buildkit -p tom_reflector :bench --collect --label cache',
    'buildkit :bench --compare --fail-on-regression',
    'buildkit :bench --compare testlog/bench/a.csv testlog/bench/b.csv',
  ],
);

const pipelineCommand = CommandDefinition(
  name: 'pipeline',
  description:
      'Run a pipeline of the project (pipelines: of its buildkit.yaml) or of '
      'the workspace',
  details: '''
`buildkit :pipeline <name>` runs the pipeline of that name of the project of
the current folder (or the one `-p` names): `pipelines:` of its
`buildkit.yaml`, with the steps and options of the workspace's pipelines
(`buildkit <tool command>`, `shell`, `shell-scan`, `stdin`, `print`,
`d4rt <script>`), run in the project folder; else the workspace's pipeline
of that name. `buildkit <name>` in the project runs the same; inside the
project its pipeline wins over the workspace's of the same name. A `d4rt`
step runs in the process's one D4rt interpreter, created on first use and
kept for the whole run; a chained tool is a `buildkit :<tool>` step.

`buildkit :pipeline <name> -- <args>...` (and `buildkit <name> -- <args>...`)
passes the words after `--` to the pipeline; a step names them as `%{args}`,
`%{args.0}`, `%{args.1}`, ... and `%{args.count}`. Without them the
pipeline's `defaultArgs:` (a list, or one string of words) are used. Each
argument reaches the step as one argument: a `shell`, `shell-scan` or `stdin`
step gets it quoted for bash (cmd on Windows), a `buildkit` step in its
argument list as it is, a `d4rt` step as one of its script's `c.args`
(`buildkit help pipelines`).
''',
  exitCodes: {
    0: 'every step passed',
    1: 'a step failed',
    2: 'no such pipeline',
  },
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :pipeline bundle',
    'buildkit -p tom_brain :pipeline release',
    'buildkit bundle',
    'buildkit :pipeline ci -- :test :licences',
    'buildkit ci -- :test',
  ],
);

const bundleNativeCommand = CommandDefinition(
  name: 'bundle-native',
  description:
      'Place the native binaries of bundle-native: in the project\'s macOS '
      'app bundle, signed ad hoc (an Xcode Run Script phase)',
  details: '''
`buildkit :bundle-native [--app <bundle>] [--configuration <c>]
[--platform <p>]` places the files `bundle-native:` of the project's
`buildkit.yaml` declares (the project of the current folder, or of
`PROJECT_DIR`, or the one `-p` names) inside the application bundle: each
from the binaries layer (`TOM_BINARIES_ROOT`, else the parent of
`TOM_BINARY_PATH`, else the section's `root:`, else the workspace's
repository of kind binaries; `{platform}` the host's, e.g. darwin-arm64) to
its folder of the bundle. A file with `sign:` is copied to a new file,
signed ad hoc (`codesign --force --sign - --identifier <sign>`) and renamed
into place: overwriting a signed executable in place leaves the kernel's
cached signature stale and later starts hang.

Called from an Xcode Run Script phase it reads the build settings: the
bundle is `TARGET_BUILD_DIR`/`WRAPPER_NAME`, the configuration
`CONFIGURATION`. Release and Profile builds bundle; Debug skips unless the
section says `debug: true`; `TOM_BUNDLE_NATIVE_BINARIES=YES` always
bundles, `NO` never. A required binary that is missing fails the run before
anything is copied, naming it and the remedies. `--dry-run` prints every
step and does none.
''',
  exitCodes: {
    0: 'the files are placed, or the build skips them',
    1: 'a binary is missing or a step failed',
    2: 'no project declares bundle-native:, or no bundle, configuration or binaries layer',
  },
  options: [
    OptionDefinition.option(
      name: 'app',
      description:
          'The application bundle (default TARGET_BUILD_DIR/WRAPPER_NAME)',
      valueName: 'bundle',
    ),
    OptionDefinition.option(
      name: 'configuration',
      description: 'The build configuration (default CONFIGURATION)',
      valueName: 'c',
    ),
    OptionDefinition.option(
      name: 'platform',
      description:
          'The binaries platform {platform} stands for (default the host\'s)',
      valueName: 'p',
    ),
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :bundle-native',
    'buildkit -p tom_forge_app :bundle-native --app build/Tom.app --configuration Release --dry-run',
  ],
);

const packageCommand = CommandDefinition(
  name: 'package',
  description:
      'Build the project\'s packages (package: of its buildkit.yaml): VSIX, '
      'Debian, MSIX, macOS',
  details: '''
`buildkit :package [--only <kind>] [--platform <p>] [--install]
[--reinstall-for-testing] [--sign]` builds the packages `package:` of the
project's `buildkit.yaml` declares (the project of the current folder, or
the one `-p` names, or the only one that declares any):

- `vsix`: the `prepare:` commands, then per target platform (`platforms:`,
  `--platform` one of them; none: one universal VSIX) the `binaries:`
  copied in, `vsce package --target <p> -o <output>`, the copies removed.
  `--install` installs the host's VSIX (`code --install-extension`);
  `--reinstall-for-testing` first writes the time into the reinstall
  marker (`reinstall-marker:`, default `~/.vscode-tom-test-reinstall`).
- `deb`: per architecture a staging folder with `DEBIAN/control` and the
  `files:`, built with `dpkg-deb --build --root-owner-group` (in the
  `container:` image when dpkg-deb is not on the PATH).
- `msix`: `AppxManifest.xml` and the `files:`, `makeappx pack`; `--sign`
  signs it with `signtool` and the `certificate:` (its password from
  TOM_MSIX_CERT_PASSWORD).
- `macos`: the `app:` zipped with `ditto` (`output:`, or the zip path
  `--output` names). `--sign` signs it first, inside out with the hardened
  runtime and no `--deep`: every Mach-O file but the main executable, each
  nested `.framework`, `.bundle`, `.xpc` and `.app` (deepest first), then
  the app with its `entitlements:`; then `codesign --verify --deep
  --strict`. The identity: `--identity`, else `identity:`, else the team's
  `Developer ID Application: ... (<team>)` in the keychain (`--team`);
  without one the app is signed ad hoc, not notarised, with a warning. It
  notarises a zip of the signed app (`xcrun notarytool`,
  `notarize-profile:`) and prints the notary log when Apple rejects it,
  staples the app, assesses it (`spctl --assess`) and zips it.

`--dry-run` prints every step and runs none.
''',
  exitCodes: {
    0: 'every package was built',
    1: 'a step failed',
    2: 'no selected project declares the package',
  },
  options: [
    OptionDefinition.multi(
      name: 'only',
      description: 'Only this kind (vsix, deb, msix, macos); repeatable',
      valueName: 'kind',
    ),
    OptionDefinition.option(
      name: 'platform',
      description:
          'Only this target: a VSIX platform (darwin-arm64, ...) or a Debian '
          'architecture (amd64, arm64)',
      valueName: 'p',
    ),
    OptionDefinition.flag(
      name: 'install',
      description: 'Install the host\'s VSIX in VS Code',
    ),
    OptionDefinition.flag(
      name: 'reinstall-for-testing',
      description: 'Write the reinstall marker, then install the host\'s VSIX',
    ),
    OptionDefinition.flag(
      name: 'sign',
      description: 'Sign the MSIX; sign, notarise and staple the macOS app',
    ),
    OptionDefinition.option(
      name: 'team',
      description:
          'macOS: the Apple team whose Developer ID Application identity '
          'signs, found in the keychain',
      valueName: 'id',
    ),
    OptionDefinition.option(
      name: 'identity',
      description: 'macOS: the signing identity by its keychain name',
      valueName: 'name',
    ),
    OptionDefinition.option(
      name: 'output',
      description:
          'macOS: the zip to write (absolute, or relative to the project), '
          'instead of output: of the package',
      valueName: 'zip',
    ),
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :package --only vsix --platform darwin-arm64 --install',
    'buildkit -p tom_vscode_extension :package --reinstall-for-testing',
    'buildkit -p tom_secrets_build :package --only deb --dry-run',
    'buildkit :package --only macos --sign',
    'buildkit :package --only macos --sign --team 76GL2352WM --output release/1.2.0/Demo.zip',
  ],
);

const releaseCommand = CommandDefinition(
  name: 'release',
  description:
      'Publish a repository\'s release entries of a kind (release: of '
      'buildkit_master.yaml): snapshot, apt, vsix, website',
  details: '''
`buildkit :release --kind <kind> [<name> ...] [--repo <path>]
[--allow-dirty] [--suite <suite>[,<suite>]]` publishes the `release:` entries of that kind: those
named, else those of the repository `--repo` names, else those of the
repository holding the current folder, else every entry of the kind. A
`buildkit_master.yaml` holds the entries of its own repository at its top
level and those of other repositories in their `scopes:` entry; paths are
relative to the repository.

- `snapshot` with `url:`: the committed tree of the repository (or its
  `source:` folder) as ONE commit on `branch:` of the public repository
  `url:`, its history not published: refused with uncommitted tracked
  changes, fleet-private names in the tree or gitleaks findings (lines
  matching `allow:` let through); nothing to do when the public tree is
  the same. With `workspace:` it runs `buildkit :skill-release
  <workspace>`.
- `apt`: the `debs:` included into each of the `suites:` of the APT
  repository `url:` (with `--suite`, only into the suites named, each one
  of the entry's; the others keep what they hold) with reprepro (in an
  ubuntu:24.04 container, signed with `key:` from the keyring `gnupg:`,
  default TSM_APT_GNUPGHOME or `~/.tom/apt/gnupg`; the keyring copied in
  without an agent's sockets), every suite in `conf/distributions` with
  Origin and Label `origin:` and the Description `description:`
  (`{suite}` replaced by the suite), the public key exported as
  `<key-name>.gpg` and `.asc` (default the origin), the `extra-files:`
  copied in, pushed as one orphan commit. `{version}` in `debs:` is the
  version of `version-file:`.
- `vsix`: the repository committed and pushed, then the `files:` uploaded
  to the GitHub release `tag:` of `repository:` (created when missing,
  `--clobber`), and to `version-tag:` with the version of `version-file:`.
- `website`: the `build:` and `test:` commands, then the built `dir:`
  synced into a clone of `url:` (`clone:` kept, else a temporary one;
  `.git` and `keep:` stay), committed and pushed; refused when it holds
  secret files.

`--dry-run` runs every check (clean tree, scans, packages, keyring, clone)
and publishes nothing.
''',
  exitCodes: {
    0: 'every entry was published (or had nothing new)',
    1: 'a check refused an entry or a step failed',
    2: 'no such entry, or no --kind',
  },
  options: [
    OptionDefinition.option(
      name: 'kind',
      description: 'snapshot, apt, vsix or website',
      valueName: 'kind',
    ),
    OptionDefinition.option(
      name: 'repo',
      description: 'The entries of the repository at this path',
      valueName: 'path',
    ),
    OptionDefinition.flag(
      name: 'allow-dirty',
      description: 'A snapshot or vsix release with uncommitted changes',
    ),
    OptionDefinition.option(
      name: 'suite',
      description:
          'apt: include the packages into these suites only (comma-separated)',
      valueName: 'suite',
    ),
  ],
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :release --kind snapshot uam-public --dry-run',
    'buildkit :release --kind apt --repo app_secrets_manager',
    'buildkit :release --kind apt --suite testing --dry-run',
    'buildkit :release --kind vsix',
    'buildkit :release --kind website --dry-run',
  ],
);

const cleanCommand = CommandDefinition(
  name: 'clean',
  description:
      'Remove each project\'s build outputs with its language\'s tool '
      '(for buildkit.yaml cleanup: globs, see :cleanup)',
  worksWithNatures: _projectActionNatures,
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :clean', 'buildkit :clean --dry-run'],
);

const dependenciesCommand = CommandDefinition(
  name: 'dependencies',
  description: 'Dependency tree visualization',
  aliases: ['deps'],
  options: dependenciesOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :dependencies',
    'buildkit :deps --dev',
    'buildkit :deps --deep',
  ],
);

const boundariesCommand = CommandDefinition(
  name: 'boundaries',
  description:
      'Context-boundary check: imports across the bounded contexts in '
      'buildkit.yaml',
  options: boundariesOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :boundaries',
    'buildkit :boundaries --json',
    'buildkit -s . -r :boundaries --tests',
  ],
);

const apidocCommand = CommandDefinition(
  name: 'apidoc',
  description:
      'Generate the dartdoc API documentation of each Dart package into '
      'build/api_doc (not doc/) and count its warnings',
  options: apidocOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :apidoc',
    'buildkit -s tom_ai/basics :apidoc',
    'buildkit -s . -r :apidoc --output build/apidoc',
  ],
);

const apisummaryCommand = CommandDefinition(
  name: 'apisummary',
  description:
      'Compare each package\'s public API with its doc/api/api_summary_*.md: '
      'API the summary misses, and names it gives that do not exist',
  options: apisummaryOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :apisummary',
    'buildkit -s tom_ai/core :apisummary',
    'buildkit -p tom_core_message_bus :apisummary --strict',
  ],
);

const apireferenceCommand = CommandDefinition(
  name: 'apireference',
  description:
      'Render each documented package\'s combined API reference PDF '
      '(index, module summaries, guides) with tom_md2pdf into '
      'build/api_reference',
  options: apireferenceOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :apireference',
    'buildkit -p tom_core_message_bus :apireference',
    'buildkit -s tom_ai/core -r :apireference --output build/reference',
  ],
);

const doccheckCommand = CommandDefinition(
  name: 'doccheck',
  description:
      'Report the documents each package lacks: README and its sections, '
      'attribution, CHANGELOG, example, doc/, a guidelines index',
  options: doccheckOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :doccheck',
    'buildkit -s tom_ai/basics :doccheck',
    'buildkit -p tom_build_kit :doccheck --strict',
  ],
);

const mdformatCommand = CommandDefinition(
  name: 'mdformat',
  description:
      'Format Markdown in the workspace layout: compact tables, blank lines '
      'around blocks, fence languages, `-` list markers, no trailing spaces',
  details: '''
`buildkit :mdformat [--check] [<path>...]` formats the Markdown files under
the paths given (files or folders; default the current folder) so that the
workspace's markdownlint configuration accepts their layout. Only the
layout changes: no line is rewrapped, fence contents, front matter and HTML
comments stay as they are (DocSpecs' docspec line and heading ids,
markdownlint comments), and the review notation (inline marks, comment and
question blocks) is kept. A pipe inside a code span of a table cell is
written `\\|`, so the span stays in its cell.

A line starting with `+` and a space right under a prose line (or indented
under a list item's line) is a sentence wrapped before a plus sign, which
Markdown reads as a list item: it is left as it is, listed with its file and
line, and fails the run (exit 1) in either mode; rewrap it.

A folder walk leaves out hidden folders, build output (build, node_modules,
testlog, generated-doc), ztmp, nested repositories that are forks, upstream
clones, binaries or the AI state (repos.yaml), and generated renditions
(`*.tomspecs.md`, `*.readable.md`, written by their generators). A file named
on the command line is formatted wherever it is, unless it is generated.
''',
  exitCodes: {
    0: 'formatted (with --check: every file is formatted)',
    1:
        'with --check: a file is not formatted; in either mode: a line to fix '
        'by hand (a `+` line under prose), listed with file and line',
    2: 'a path that does not exist',
  },
  options: mdformatOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :mdformat doc/user_guide.md README.md',
    'buildkit :mdformat tom_ai/ai_build/tom_core_codespecs/doc',
    'buildkit :mdformat --check .',
  ],
);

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

const configSchemasCommand = CommandDefinition(
  name: 'config-schemas',
  description:
      'Write the JSON schemas of buildkit_master.yaml, buildkit.yaml and the '
      'model\'s JSON from their Dart declarations (tom_aibuild_base)',
  details: '''
`buildkit :config-schemas [--check] [--out <folder>]` writes
`buildkit_master.schema.json`, `buildkit.schema.json` and
`buildkit_model.schema.json` (the JSON of `buildkit :model --json`) into the
Tom root's
`.tom/json-schema/buildkit/` (the configuration folder `.tom/tom_root.yaml`
names) from the declarations in tom_aibuild_base. Dart is the source of the
configuration's types: change a declaration there, then run this command and
commit the schema files. A file already current is not written again.
''',
  exitCodes: {
    0: 'written (with --check: every schema is current)',
    1: 'with --check: a schema file is not current',
    2: 'no Tom root above the current folder, and no --out',
  },
  options: configSchemasOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: ['buildkit :config-schemas', 'buildkit :config-schemas --check'],
);

const toolCommand = CommandDefinition(
  name: 'tool',
  description:
      'Run a program a project declares under tools: in its buildkit.yaml, '
      'compiled AOT on first use',
  details: '''
`buildkit :tool <name> [args] [-- args]` runs a program a project declares in
the `tools:` section of its `buildkit.yaml` (entry point, inputs, outputs,
freshness), with no entry in `buildkit_master.yaml` and nothing on the PATH.
The program is found in the project of the current folder, else among the
projects `-p` selects, else in the only project declaring that name. It is
compiled AOT on first use into the workspace folder's
`.dart_tool/buildkit/tools/<project id>/<name>/` and compiled again when its
sources (its package's and its path dependencies' `lib/`, `bin/`, `tool/`),
its `pubspec.yaml` or its `pubspec.lock` change; then it runs in its project
folder with the arguments (options for the program after `--`), and its exit
code is the command's.

`--list` lists the declared programs; `--fresh` runs a program's `freshness:`
arguments (a check that writes nothing: exit 0 when its outputs are current);
`--rebuild` compiles it again; `--dry-run` compiles it and prints the command
line instead of running it.
''',
  exitCodes: {
    0: 'the program exited with 0 (with --fresh: its outputs are current)',
    2: 'no such program, several projects declare it, or it does not compile',
  },
  options: toolOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :tool --list',
    'buildkit :tool gen-tables',
    'buildkit -p tom_core_kernel :tool gen-tables -- --verbose',
    'buildkit :tool gen-tables --fresh',
  ],
);

const regenerateCommand = CommandDefinition(
  name: 'regenerate',
  description:
      'Regenerate the generated artefacts (regenerate: entries, D4rt bridges, '
      'reflection files) whose inputs changed; --check says whether they are '
      'current',
  details: '''
`buildkit :regenerate [-p <project>] [--path <path>] [--repo <path>]
[--only <step>] [--check] [--force]` runs the generators of the selected
projects (default: every project of the workspace folder): the entries of
the `regenerate:` section of their `buildkit.yaml` (kinds `fixtures`,
`schemas`, `openapi`, `migrations`, `assets`, each with its inputs, outputs
and generator: a `command:` or a `tools:` program), then `d4rtgen` on a
`d4rt` project and `reflectiongenerator` on a `reflection` project.

A step runs only when the hashes of its inputs, its outputs or its
generator (an entry as declared and its program's sources, a driven
generator's version) changed since its last successful run; the hashes are
kept in the project's `.dart_tool/buildkit/regenerate.json`. `--force` runs
every step. Each file a generator changed is named (`generated-changed`); a
generator that fails has every file it changed put back.

`--check` writes no file of the project: a step whose hashes are unchanged
is current by a lookup; otherwise its own check runs (`d4rtgen --dry-run`,
`reflectiongenerator --check`, an entry's `check:` command, a tool's
`freshness:` arguments), and an entry without one is regenerated in place,
compared and put back; a file it writes outside its outputs is a finding
(`writes-undeclared`). A current step's hashes are kept, so the next check
is a lookup. `--only` takes step names and kinds (`bridges`, `reflection`
for the driven generators); `--dry-run` names the steps that would run.

A file is NOT CURRENT when the generator, run on this host's checkout,
would write it differently: its sources changed, the generator changed, or a
dependency it reads resolves to another version. That last one depends on
the host for a project whose pubspec.lock is not tracked (a library): each
host's lock decides the version the bridges are compared with; such a
library states that version as its lower bound. A project without a lock
fails the check instead of being judged. An output git ignores (a D4rt
project's bin/d4rtrun.b.dart) is named, never judged: it is no part of the
committed state.
''',
  exitCodes: {
    0: 'every step ran or was up to date (with --check: every step is current)',
    1: 'a step failed (with --check: or is not current)',
  },
  options: regenerateOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :regenerate',
    'buildkit -p tom_secrets_protocol :regenerate --only schemas',
    'buildkit :regenerate --check',
    'buildkit :regenerate --path tom_ai/d4rt --only bridges --check',
  ],
);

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

const _configEditDetails = '''
The edit commands change one place of a `buildkit_master.yaml` or
`buildkit.yaml` and keep the file's comments, key order and layout
(`yaml_edit`). `<file>` is relative to the current folder or absolute;
`<pointer>` is a JSON Pointer (`/checks/off/docs.as-is`; `~1` for `/`, `~0`
for `~`; the leading `/` may be left out): a segment naming an item of a
list is its index, `-` the place after its last item. `<value>` is YAML
(`true`, `3`, `[a, b]`, `{x: 1}`, JSON), or a string with `--string`, or
`--value <yaml>` for a value that starts with `-`.

An edit that brings in a violation of the file's schema
(`buildkit_master.schema.json`, `buildkit.schema.json`) is refused and
writes nothing (exit 2, the violations listed); violations already in the
file do not block it; `--force` writes it anyway. `--dry-run` prints the
text it would write. `--json` prints the result: `ok`, `file`, `kind`, `op`,
`path` (the pointer resolved), `changed`, `written`, `refused`,
`violations`.
''';

const configSetCommand = CommandDefinition(
  name: 'config-set',
  description:
      'Set a value in buildkit_master.yaml or buildkit.yaml, keeping '
      'comments and layout',
  details: '''
`buildkit :config-set <file> <pointer> <value>` sets the value at the
pointer, creating the mappings on the way that are missing; a missing file
is created.

$_configEditDetails''',
  exitCodes: {
    0: 'written, or nothing to change',
    2: 'refused (a schema violation, a bad pointer, value or file)',
  },
  options: configEditOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :config-set buildkit.yaml /project_id TOMCORE',
    'buildkit :config-set buildkit_master.yaml /checks/severity/links.dead '
        'warning',
    'buildkit :config-set buildkit.yaml /description "1.0" --string --json',
  ],
);

const configAddCommand = CommandDefinition(
  name: 'config-add',
  description:
      'Append an entry to a list in buildkit_master.yaml or buildkit.yaml',
  details: '''
`buildkit :config-add <file> <pointer> <value>` appends the value to the
list at the pointer, in the list's own layout; a missing list is created.

$_configEditDetails''',
  exitCodes: {
    0: 'written',
    2:
        'refused (a schema violation, no list there, a bad pointer, value or '
        'file)',
  },
  options: configEditOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :config-add buildkit.yaml /natures tom-server',
    'buildkit :config-add buildkit_master.yaml /navigation/exclude '
        '"gen/**"',
  ],
);

const configRemoveCommand = CommandDefinition(
  name: 'config-remove',
  description:
      'Remove a key or list entry from buildkit_master.yaml or buildkit.yaml',
  details: '''
`buildkit :config-remove <file> <pointer> [<value>]` removes the value at
the pointer (a key, or a list item by its index); with a value, it removes
every item of the list at the pointer equal to it. Nothing there: nothing
changes.

$_configEditDetails''',
  exitCodes: {
    0: 'removed, or nothing to remove',
    2: 'refused (a schema violation, a bad pointer, value or file)',
  },
  options: configEditOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :config-remove buildkit.yaml /checks/off/format.dart',
    'buildkit :config-remove buildkit.yaml /natures/0',
    'buildkit :config-remove buildkit.yaml /natures tom-server',
  ],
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

const publishCommand = CommandDefinition(
  name: 'publish',
  description:
      'Publish the selected packages to pub.dev from a staged copy, in build '
      'order: segment, stage, dry run, dependents, upload, consumers; --scan, '
      '--verify',
  details: '''
`buildkit [selection] :publish [--dry-run] [--jobs <n>] [--newest-only]`
`buildkit [selection] :publish --scan`
`buildkit [selection] :publish --verify [--preflight] [--allow-drift] [--strict]`

Each selected Dart package goes to pub.dev in build order (a dependency before
its consumers, and a selected hosted dev dependency before the package whose
dry run resolves it; a cycle through a dev dependency gives way to the
dependencies); the first that fails before its upload stops the run. Per
package:

1. A package already on pub.dev at its version is passed (`--dry-run` stages
   and checks it all the same). pub.dev takes at
   most 12 versions of a package per rolling 24 hours: when it has 12 in the
   last day, the wait until the oldest is a day old is computed before
   anything is staged, and waited out (`--dry-run` only says it).
2. Its reflection segment must be current and committed (`reflectiongenerator
   --check --segment-only`; the shared binary, or TOM_REFLECTION_GENERATOR).
3. The stage `ztmp/publish_stage/<name>/` of the workspace folder: its files
   as committed (HEAD), path dependencies as `^<version>`, path and git dev
   dependencies left out (and `test/` with them unless every dev dependency
   is hosted), `publish_to`, `dependency_overrides`, `pubspec_overrides.yaml`
   and `pubspec.lock` left out, a CHANGELOG over pub.dev's 256 KB limit cut to
   its newest sections. A version bump that is not committed is refused.
4. `pub publish --dry-run` on the stage must show no error and no warning but
   those the package accepts in its `buildkit.yaml` (`publish:
   accepted-warnings: [{contains, reason}]`; a stale acceptance is reported).
   A dependency published a moment ago that does not resolve yet is waited
   for (every 30 s, five minutes).
5. The dependents check: every published package depending on it (pub.dev's
   `dependency*:` search), the newest version of each of its minor lines,
   compiled against the stage in a probe under `ztmp/dependents_check/`. An
   error that only the candidate brings (BREAKS) refuses the release; NOT
   ADMITTED (no constraint accepts it), NOT USED and BROKEN BEFORE do not.
6. The upload (`pub publish --force`), waited out on the rate limit; then
   until pub.dev's API lists the version, so the next package resolves it.
7. The consumers' locks: `:locks --consumers-of <name> --target-version
   <version>` over the Tom root (the folder holding `.tom/tom_root.yaml`):
   the pub cache's version listing of the package is dropped, every lock
   that resolves an older hosted version moves onto the release, and
   `LOCK <repository> TAB <lock>` names each tracked lock it changed, to
   commit by path once `dart analyze` passes. A consumer whose own
   constraint excludes the release is raised to `^<version>` when analyze
   then passes (`RAISED <repository> TAB <pubspec>`; `--no-raise` leaves it
   held). A lock that takes the package
   by path (a path dependency or a `pubspec_overrides.yaml`) at the version
   it had gets `pub get` (`refreshed`; a test, example or template folder
   and the forks are left as they are), its LOCK line too. A held or failed
   consumer fails the package (exit 1; file it in its quest), but the
   release is out and the run goes on with the next package.

A package with `publish_to: none` is left out. `--dry-run` stops after step 5;
a package already on pub.dev (step 1) moves no consumers.

`--scan` reads only: NOT-ON-PUB, AHEAD (the local version is not on pub.dev),
DRIFT (on pub.dev, but `lib/`, `bin/` or the dependency names differ from its
archive; generated `*.reflection.dart` and `*.g.dart` left out), SAME,
INTERNAL. It reads the working tree. Like every command it walks the
selection's navigation: a folder the workspace's navigation excludes (in the
agent container `tom_ai/ai_build` and `tom_ai/xternal`) is scanned by running
it inside that folder.

`--verify` runs each package's own tests from its archive on pub.dev, against
dependencies resolved from pub.dev, in `ztmp/published_tests/`; a package that
is not SAME is refused (`--allow-drift` runs it anyway). NONE: it ships no
tests by design (no `test/`, a `.pubignore` keeping `test/` out, or dev
dependencies that are not all hosted). `--preflight` runs each package's own
tests on the local tree instead, before a publish; `--strict` fails a skip.
''',
  exitCodes: {
    0: 'every package published (passed, left out), or read',
    1:
        'a package failed or was refused (nothing after it was published), '
        'or a consumer of a published package was held or failed',
  },
  options: publishOptions,
  worksWithNatures: {DartProjectFolder},
  // `pub publish --dry-run` resolves dev dependencies: a selected package's
  // hosted dev dependency goes to pub.dev first.
  devDependencyOrder: true,
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  examples: [
    'buildkit -p tom_build_base :publish --dry-run',
    'buildkit -p tom_build_base,tom_aibuild_base :publish',
    'buildkit -s tom_ai/basics -r :publish --scan',
    'buildkit -p tom_som_dart_runtime :publish --verify --strict',
    'buildkit -p tom_specs_model :publish --verify --preflight',
  ],
);

const docIndexCommand = CommandDefinition(
  name: 'doc-index',
  description:
      'Write the package section of _doc/README.md from the package tree '
      '(--check: is it current)',
  details: '''
`buildkit :doc-index [--check]`

The packages are the Dart and Flutter packages under `tom_ai/` of the
workspace folder that `buildkit :projects --all` lists. Samples, fixtures,
templates, examples and test packages are left out (a folder below the group
named test, tests, example, examples, samples, fixtures, template, issues,
conformance or tool, or a folder or package name ending in _test, _tests,
_samples or _example). A package's group is its folder under `tom_ai/`; a
group's title links its README when it has one.

Each row links the package's README.md and its doc/ folder (when git tracks a
file in it) and says whether it is published (no `publish_to: none`). The
section sits between `<!-- package-index:start -->` and
`<!-- package-index:end -->` of `_doc/README.md`; the rest of the file is
written by hand.
''',
  exitCodes: {
    0: 'written, or up to date',
    1: 'with --check: the section is stale',
    2: 'not measured: no _doc/README.md or no markers',
  },
  options: docIndexOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: ['buildkit :doc-index', 'buildkit :doc-index --check'],
);

const licensesCommand = CommandDefinition(
  name: 'licenses',
  description:
      'The licence overview of every repository and package of the tree: '
      'GPL anywhere, missing licences in public repositories, mismatches',
  details: '''
`buildkit :licenses [--write <file.md>] [--offline] [--strict] [--quiet]`

Per repository of the tree (the root and every cloned code, fork and workspace
entry of the repos.yaml files, each with its own `git ls-files`): its licence
files (LICENSE*, LICENCE*, COPYING*), classified by their text; its packages
(every tracked pubspec.yaml / package.json outside test, example and fixture
folders), each covered by the nearest licence file in its folder or above;
package.json's `license` field against the file; its GitHub visibility
(`gh api`, unless --offline).

Findings:

- GPL: a GPL, LGPL or AGPL licence anywhere, vendored code included.
- MISSING: a package of a public repository without a licence file in its
  folder or above; a public repository with no package and no licence.
- MISMATCH: a manifest `license` field naming another licence than the file.
- UNKNOWN: a licence text that is none of the known licences.
- NOT_MEASURED: a package without a licence in a repository whose visibility
  could not be read.

Forks (as GitHub marks them) and code below xternal/, vendor/, vendored/ or
third_party/ are checked for copyleft only. A package without a licence in a
private repository is listed in the overview, not a finding. The buildkit
binaries' own dependency closure is held to the same rule: a GPL or LGPL
package is replaced, never linked.
''',
  exitCodes: {
    0: 'measured (findings are listed; with --strict, none)',
    1: 'with --strict: a finding',
    2: 'not measured: a NOT_MEASURED finding, or fewer than 50 packages read',
  },
  options: licensesOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :licenses',
    'buildkit :licenses --offline --quiet',
    'buildkit :licenses --write ztmp/licences.md',
  ],
);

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

const doctorCommand = CommandDefinition(
  name: 'doctor',
  description:
      'Check the pub cache and the package configs that read it for missing '
      'or damaged packages',
  details: '''
`buildkit :doctor [--path <folder>] [--summary] [--quiet]`

The pub cache (PUB_CACHE, else ~/.pub-cache) has lost package content more
than once, and the damage reads as a defect elsewhere: a broken test harness,
an API break in an unrelated library. Two views:

- The cache: every hosted package folder that is empty, or has content but no
  pubspec.yaml (pub treats the folder as installed and never fetches it
  again). Leftovers in `_temp/` are interrupted extractions and harmless.
- The consumers: every `.dart_tool/package_config.json` under the workspace
  folder (or --path; .git, node_modules, build, and _ai and ztmp at the top
  left out) that names a package root which is gone or has no pubspec.yaml. A
  package folder that is gone entirely is invisible in the cache.

It reports and never repairs: `dart pub get` in the package named (a folder
without a pubspec deleted first), or `dart pub cache repair` for several
damaged cache packages. See the guideline `dart/pub_cache_troubleshooting.md`.
''',
  exitCodes: {
    0: 'healthy',
    1: 'a damaged cache package or a package config naming a missing root',
    2: 'no hosted cache to check, and nothing damaged',
  },
  options: doctorOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :doctor',
    'buildkit :doctor --summary',
    'buildkit :doctor --path tom_ai/d4rt --quiet',
  ],
);

const locksCommand = CommandDefinition(
  name: 'locks',
  description:
      'The lock policy: application locks tracked and current; upgrades for '
      'a package, after a release, of stale locks; refresh',
  details: '''
`buildkit :locks [--check [--all] | --apply | --enforce | --refresh |
--upgrade-for <package path> | --consumers-of <package> [--target-version <v>]
[--test] | --upgrade [--libraries-only] | --commit-dirty [--host <h>]]
[--path <folder>]
[--dry-run]`

Application packages (a tracked `bin/*.dart`, or a Flutter app with a tracked
`lib/main.dart`) track their `pubspec.lock`; libraries keep it ignored. The
walk is the Tom root and its cloned repositories of kind code, fork and
workspace; the
forks under `tom_ai/xternal`, `zom_` fixtures, templates and packages in a
test or example folder are left out, and so is a library with a convenience
executable (named with its reason).

A lock is stale when a hosted `tom_*` resolution is behind the newest version
on pub.dev that its constraint allows (read once per run, kept for an hour in
`~/.tom/cache/pub_dev/`, read again when a lock resolves a version the kept
answer lacks); a newer version that needs something the lock does
not resolve holds it (HELD, with the constraint), and so does a newer release
the package's own constraint excludes when it allows none (HELD, needs its
constraint raised: a decision); neither is a finding. The rules
`locks.tracked` and `locks.current` of `:check` judge the same way.

- `--check` (the default): every application tracks its lock (FAIL), and no
  tracked lock is stale (STALE); `--all` judges every lock below the walk.
  A tracked application lock that records a package taken by path at a
  version its pubspec no longer declares is STALE too (`(path; repair:
  ...)`, judged without pub.dev): `pub get --enforce-lockfile` refuses it.
  Offline the currency is NOT MEASURED (exit 2 when nothing else failed).
- `--apply`: the anchored re-include in each application's `.gitignore`.
- `--enforce` / `--refresh`: `pub get --enforce-lockfile` in each application
  with a tracked lock; `--refresh` runs `pub get` where it fails.
- `--upgrade-for <package path>`: the step a todo that modified a Dart package
  runs before its checks: `pub upgrade` (never `--major-versions`) in it and in
  every application that depends on it, then `LOCK <repository> TAB <lock>`
  for each tracked lock it changed, to commit with the todo.
- `--consumers-of <package>`: after a release, `pub upgrade --unlock-transitive
  <package>` in every package whose lock resolves an older hosted version,
  after dropping the pub cache's version listing of the package (not with
  `--dry-run`); `upgraded`, `held` (tried twice) or `failed` per package,
  then LOCK lines as above for the upgraded tracked locks; `--test` runs
  testkit in each upgraded one. A consumer held by its own constraint on
  the package (`^0.9.0` against 0.10.1, `^1.4.0` against 2.0.0: on 0.x every
  minor is breaking, on 1.x every major) is raised: the constraint
  rewritten to `^<version>` (format kept), `pub upgrade --unlock-transitive
  <package>`, `dart|flutter analyze --no-fatal-warnings`; kept when analyze
  reports no error (`raised`, `RAISED <repository> TAB <pubspec>` to commit,
  `needs release` for a published consumer), else put back and held with
  the first error. `--no-raise` leaves such a consumer held. A lock that takes the package by path at a
  version its pubspec no longer declares gets `pub get` (`refreshed`, its
  LOCK line too); a test, example or template folder and the forks are
  left as they are (a frozen fixture). `:publish` runs it after each upload.
- `--upgrade`: the repair of a stale lock: `pub upgrade --unlock-transitive
  <the stale tom_* packages>` in every lock with one (never a plain
  `pub upgrade`, so no third-party package moves), then the packages that
  reach a moved one by `path:` with the moved names they lock; HELD for a
  resolution that cannot move; LOCK lines as above; the summary
  `locks: <n> moved, <m> held`. With `--libraries-only` only the ignored
  (library) locks move and the tracked ones are left as committed: the step
  `tom_pull_code` runs on every host after its pull, since each host's
  library locks are its own and a release reaches them only there. A
  library lock HELD by a resolution of its own lock (a locked `test` that
  keeps analyzer below what the release needs), not by the package's own
  constraint, then gets a plain `pub upgrade` (never `--major-versions`):
  the lock is never committed, and a plain upgrade gives it what a fresh
  clone's `pub get` gives. It is assessed again: `upgraded ... (...; plain
  pub upgrade)`, or HELD with what still cannot move.
- `--commit-dirty`: each modified tracked application lock whose
  `pub get --enforce-lockfile` passes is committed by path as
  `Locks: refresh (<host>)` (LOCKCOMMIT / LOCKFAIL lines).
''',
  exitCodes: {
    0: 'nothing to report',
    1: 'a problem, a stale lock, a held or failed upgrade',
    2: 'not measured (pub.dev unreachable), a usage error or a refusal',
  },
  options: locksOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :locks',
    'buildkit :locks --check --all --path tom_ai/d4rt',
    'buildkit :locks --upgrade-for tom_ai/basics/tom_build_base',
    'buildkit :locks --consumers-of tom_build_base --dry-run',
    'buildkit :locks --upgrade --path tom_ai/d4rt --dry-run',
    'buildkit :locks --upgrade --libraries-only',
  ],
);

const statsCommand = CommandDefinition(
  name: 'stats',
  description:
      'What the run records say: the slowest and most frequent commands and '
      'parts, and their trend',
  details: '''
`buildkit :stats [--days <n>] [--top <n>] [--command <name>] [--json]`
reads the run records of the workspace folder and of every project
(`testlog/results/`, the one result format every buildkit command and
pipeline writes, and the scripts' `_bin/tom_run_record.py`), each run once,
and lists the slowest commands and parts (by median), the most frequent
commands, and each command's median per week. `--last` prints the latest run
of the current project (else of the workspace folder) as the run report:
its failures, the passed groups (`-v` every item) and the total line.
`--scripts` lists the scripts of the run statistics instead
(`testlog/results/script-stats.json` of the workspace folder and of the Tom
root): per script its runs, last run, last and average duration, and the
code `wrapped` for one started through `:script` (`--json`: one document).
''',
  exitCodes: {0: 'printed', 2: 'with --last: no run recorded here'},
  options: statsOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :stats',
    'buildkit :stats --days 7 --command compiler',
    'buildkit :stats --last -v',
    'buildkit :stats --scripts',
  ],
);

/// Options for the script command.
const scriptOptions = <OptionDefinition>[];

const scriptCommand = CommandDefinition(
  name: 'script',
  description:
      'Run a script that is not yet Dart (Python, shell, Node, ...) with the '
      'interpreter its shebang or extension names, and count the run',
  details: '''
`buildkit :script <path> [args] [-- args]` runs the script with the
interpreter its shebang line names (`#!/usr/bin/env python3`), else its
extension (`.py`, `.sh`, `.bash`, `.dart`, `.js`, `.mjs`, `.cjs`, `.ts`,
`.rb`, `.pl`, `.ps1`), in the current folder, and passes stdin, stdout,
stderr and the exit code through; options for the script go after `--`.
The run counts in the run statistics of the workspace folder
(`testlog/results/script-stats.json`) under the script's path, with the code
`wrapped`: the script runs through buildkit but is still not integrated.
`buildkit :stats --scripts` lists them.
''',
  exitCodes: {
    0: 'the script exited with 0 (else its exit code)',
    2: 'no path, no such file, or no interpreter for it',
  },
  options: scriptOptions,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :script _bin/tom_run_record.py',
    'buildkit :script .claude/skills/_lib/dirty_work.py -- covered --scan x.tsv',
  ],
);

const docsiteCommand = CommandDefinition(
  name: 'docsite',
  description:
      'Assemble the selected packages\' dartdoc output (:apidoc) into one '
      'browsable site with an index page, in build/doc_site',
  options: docsiteOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit -s tom_ai/basics :apidoc :docsite',
    'buildkit -s tom_ai/basics :docsite',
    'buildkit -s . -r :docsite --output build/site',
  ],
);

const publisherCommand = CommandDefinition(
  name: 'publisher',
  description: 'Show publishing status for all projects',
  aliases: ['pub'],
  options: publisherOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :publisher', 'buildkit :publisher --show-all'],
);

const projectsCommand = CommandDefinition(
  name: 'projects',
  description:
      'List the projects buildkit works on: id, name, path, language, natures',
  aliases: ['proj'],
  options: projectsOptions,
  worksWithNatures: {DartProjectFolder, LanguageProjectFolder},
  requiresTraversal: false,
  supportsProjectTraversal: true,
  canRunStandalone: true,
  // A listing reads the tree and runs no tool: the VS Code extension calls
  // it from a process without TOM_BINARY_PATH or dart on its PATH.
  needsEnvironment: false,
  examples: [
    'buildkit :projects',
    'buildkit :projects --json',
    'buildkit :projects --all --json',
    'buildkit -r --group basics :projects',
    'buildkit :projects --all --check-ids',
    'buildkit :projects --all --natures',
    'buildkit --nature tom-framework :projects',
  ],
);

const statusCommand = CommandDefinition(
  name: 'status',
  description: 'Show buildkit version, binary status, and git state',
  aliases: [],
  options: statusOptions,
  worksWithNatures: {DartProjectFolder},
  requiresTraversal: false,
  supportsProjectTraversal: true,
  // `-i` / `-o` report every repository git mode walks, not only the one
  // holding the execution root.
  supportsGitTraversal: true,
  examples: [
    'buildkit :status',
    'status --json --skip-git',
    'buildkit :status -i',
  ],
);

const pubgetCommand = CommandDefinition(
  name: 'pubget',
  description:
      'Run dart/flutter pub get on projects, after repairing a stale tom_* '
      'resolution of an untracked lock (pub upgrade --unlock-transitive, '
      'summary line `locks: <n> moved, <m> held`; --no-lock-repair turns it '
      'off); a version-solving failure with git packages in an untracked '
      'lock is retried once with pub upgrade of those packages',
  aliases: ['pg'],
  options: pubgetOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  examples: ['buildkit :pubget'],
  parallel: true,
);

const pubgetallCommand = CommandDefinition(
  name: 'pubgetall',
  description: 'Shortcut for :pubget (defaults to recursive)',
  aliases: ['pga'],
  options: pubgetOptions,
  worksWithNatures: {DartProjectFolder},
  requiresTraversal: true,
  supportsProjectTraversal: true,
  examples: ['buildkit :pubgetall'],
  parallel: true,
);

const pubupdateCommand = CommandDefinition(
  name: 'pubupdate',
  description: 'Run dart/flutter pub upgrade on projects',
  aliases: ['pu'],
  options: pubOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  examples: ['buildkit :pubupdate'],
  parallel: true,
);

const pubupdateallCommand = CommandDefinition(
  name: 'pubupdateall',
  description: 'Shortcut for :pubupdate (defaults to recursive)',
  aliases: ['pua'],
  options: pubOptions,
  worksWithNatures: {DartProjectFolder},
  requiresTraversal: true,
  supportsProjectTraversal: true,
  examples: ['buildkit :pubupdateall'],
  parallel: true,
);

const buildsorterCommand = CommandDefinition(
  name: 'buildsorter',
  description: 'Show projects in dependency build order',
  aliases: ['sort'],
  options: buildsorterOptions,
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: false,
  canRunStandalone: true,
  examples: ['buildkit :buildsorter'],
);

const unreferencedCommand = CommandDefinition(
  name: 'unreferenced',
  description:
      'Audit exported symbols that no lib/ or bin/ file names, per the '
      '`unreferenced:` section of buildkit.yaml',
  aliases: ['unref'],
  worksWithNatures: {DartProjectFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit -p . :unreferenced',
    'buildkit -p . :unreferenced --verbose   # list the allowlisted symbols',
  ],
);

const executeCommand = CommandDefinition(
  name: 'execute',
  description:
      'Execute shell command in each traversed folder with placeholder support',
  aliases: ['exec', 'x'],
  options: executeOptions,
  worksWithNatures: {FsFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: true,
  requiresTraversal: true,
  canRunStandalone: false,
  examples: [
    'buildkit :execute echo %{folder.name}',
    'buildkit :execute --condition dart.exists dart pub get',
    'buildkit :execute --condition dart.exists echo %{dart.publishable?(Publishable):(Not publishable)}',
    'buildkit -g :execute --condition git.exists git status',
  ],
);

// =============================================================================
// Command Definitions - Git Tools
// =============================================================================

const gitCommand = CommandDefinition(
  name: 'git',
  description: 'Run git commands in each repository',
  aliases: [],
  options: gitOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: null, // User must specify -i or -o
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :git -i -- log --oneline -5',
    'buildkit :git -o -- stash list',
  ],
);

const gitstatusCommand = CommandDefinition(
  name: 'gitstatus',
  description:
      'Show each repository: branch, changes, ahead / behind '
      'origin/<expected branch>, detached, off branch, upstream off its pin',
  aliases: ['gs'],
  options: gitstatusOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst,
  // It walks the repository set itself, so --json is the only output.
  requiresTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :gitstatus',
    'buildkit -w :gitstatus --no-fetch',
    'buildkit -w :gitstatus --json',
  ],
);

const gitcommitCommand = CommandDefinition(
  name: 'gitcommit',
  description:
      'Commit in each repository: --only <paths> or --all (nothing is '
      'staged without them)',
  aliases: ['gc'],
  options: gitcommitOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: [
    'buildkit :gitcommit -m "feat: add feature" --only lib/a.dart,test/a_test.dart',
    'buildkit :gitcommit -m "Evening state" --all --push',
    'gitcommit --amend',
  ],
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
    description: 'ask (default): stop with exit 3 when there is uncommitted work; hold: leave it where it is and go on; usual: apply the usual rules (repo_skills.md § 2.5), stop only for a group none covers',
    valueName: 'ask|hold|usual',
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
  OptionDefinition.flag(
    name: 'repair',
    description: "The usual rules' repair instead of the scan (rule 1): a repository with untracked files in a never-tracked folder gets the folder in its own .gitignore, committed alone; prints REPAIRED, WOULDREPAIR (-n) or REPAIRHELD lines. Nothing on a peer",
  ),
  OptionDefinition.flag(
    name: 'no-leases',
    description: "Rule 4 without the lease tables (no fetch): only the in-progress todos name a group's owner",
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

The usual rules (the root's repo_skills.md § 2.5): an untracked file in a
folder that is never tracked (neverTracked: of .tom/build_artefacts.yaml,
testlog/, build/, ...) is no group but an IGNORED row per folder (rule 1;
--repair adds the folder to the repository's .gitignore); a file whose change
is its build stamp alone (stamps:, .generated-by) is a STAMP row (rule 3); a
group every file of which a running todo claims - a lease of this host's
queue runs, or an in-progress todo's scope.projects / resources - gets an
OWNER row naming it (rule 4).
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
    'buildkit :skill-dirty-scan --repair',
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
   :reflectiongenerator --no-cache :compiler. The full build runs :pubget
   only for the projects that compile something on this platform and those
   whose bridges or reflection files the freshness check reads (a checked
   project the navigation keeps from the traversal is resolved from its own
   folder); the plan names how many were left out (no compile, not
   checked). Before :d4rtgen regenerates a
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

const gitpushCommand = CommandDefinition(
  name: 'gitpush',
  description:
      'Push the checked-out branch of each repository to origin (never '
      'forced; a rejected push is reported)',
  aliases: ['gp'],
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst,
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitpush', 'buildkit -w :gitpush'],
);

const gitpullCommand = CommandDefinition(
  name: 'gitpull',
  description: 'Pull latest from all repositories',
  aliases: ['gpl'],
  options: gitpullOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.outerFirst, // Fixed: outer first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitpull', 'gitpull --rebase'],
);

const gitbranchCommand = CommandDefinition(
  name: 'gitbranch',
  description: 'Branch management across repositories',
  aliases: ['gb'],
  options: gitbranchOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitbranch', 'gitbranch --create feature-x'],
);

const gittagCommand = CommandDefinition(
  name: 'gittag',
  description: 'Tag management across repositories',
  aliases: ['gt'],
  options: gittagOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gittag', 'gittag --create v1.0.0 --push'],
);

const gitcheckoutCommand = CommandDefinition(
  name: 'gitcheckout',
  description: 'Checkout branches/tags across repositories',
  aliases: ['gco'],
  options: gitcheckoutOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.outerFirst, // Fixed: outer first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitcheckout --branch=main'],
);

const gitresetCommand = CommandDefinition(
  name: 'gitreset',
  description: 'Reset repositories to specific state',
  aliases: ['grst'],
  options: gitresetOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.outerFirst, // Fixed: outer first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitreset --hard'],
);

const gitcleanCommand = CommandDefinition(
  name: 'gitclean',
  description: 'Clean untracked files from repositories',
  aliases: ['gcl'],
  options: gitcleanOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitclean -df'],
);

const gitsyncCommand = CommandDefinition(
  name: 'gitsync',
  description: 'Sync (fetch + merge/rebase) all repositories',
  aliases: ['gsync'],
  options: gitsyncOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.outerFirst, // Fixed: outer first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitsync'],
);

const gitpruneCommand = CommandDefinition(
  name: 'gitprune',
  description: 'Remove stale remote-tracking branches',
  aliases: ['gpr'],
  options: gitpruneOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.outerFirst, // Fixed: outer first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitprune'],
);

const gitstashCommand = CommandDefinition(
  name: 'gitstash',
  description: 'Stash uncommitted changes across repositories',
  aliases: ['gst'],
  options: gitstashOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitstash -m "wip"'],
);

const gitunstashCommand = CommandDefinition(
  name: 'gitunstash',
  description: 'Restore stashed changes across repositories',
  aliases: ['gust'],
  options: gitunstashOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.outerFirst, // Fixed: outer first (reverse)
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitunstash --pop'],
);

const gitcompareCommand = CommandDefinition(
  name: 'gitcompare',
  description: 'Compare branches across repositories',
  aliases: ['gcmp'],
  options: gitcompareOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitcompare --base=main'],
);

const gitmergeCommand = CommandDefinition(
  name: 'gitmerge',
  description: 'Merge branches across repositories',
  aliases: ['gm'],
  options: gitmergeOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitmerge --branch=feature-x'],
);

const gitsquashCommand = CommandDefinition(
  name: 'gitsquash',
  description: 'Squash commits across repositories',
  aliases: ['gsq'],
  options: gitsquashOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitsquash -n 3 -m "combined commit"'],
);

const gitrebaseCommand = CommandDefinition(
  name: 'gitrebase',
  description: 'Rebase across repositories',
  aliases: ['grb'],
  options: gitrebaseOptions,
  worksWithNatures: {GitFolder},
  supportsProjectTraversal: false,
  supportsGitTraversal: true,
  requiresGitTraversal: true,
  defaultGitOrder: GitTraversalOrder.innerFirst, // Fixed: inner first
  requiresTraversal: true,
  canRunStandalone: true,
  examples: ['buildkit :gitrebase --onto=main'],
);

// =============================================================================
// Command Definitions - Other
// =============================================================================

const findProjectCommand = CommandDefinition(
  name: 'findproject',
  description: 'Resolve project by name/ID/folder and print its path',
  aliases: ['fp'],
  options: findProjectOptions,
  worksWithNatures: {DartProjectFolder},
  requiresTraversal: false,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  canRunStandalone: true,
  examples: [
    'buildkit :findproject tom_build_kit',
    'findproject buildkit',
    'findproject "Tom Build Kit"',
    r'goto() { local d; d="$(findproject "$@" 2>/dev/null)"; if [[ -n "$d" && -d "$d" ]]; then cd "$d"; else findproject "$@"; return 1; fi; }',
  ],
);

/// `:wssetup` runs the standalone `wssetup`: clones the repositories
/// `repos.yaml` lists that are missing (the tree, or one workspace folder).
/// Only wssetup reads repos.yaml; buildkit's traversal never does.
const wssetupCommand = CommandDefinition(
  name: 'wssetup',
  description:
      'Set up the tree after a checkout: clone the repositories repos.yaml '
      'lists that are missing (runs wssetup)',
  options: wssetupOptions,
  requiresTraversal: false,
  supportsProjectTraversal: false,
  supportsGitTraversal: false,
  canRunStandalone: true,
  // A setup run comes before any build tool is installed.
  needsEnvironment: false,
  examples: [
    'buildkit :wssetup -n',
    'buildkit :wssetup --folder inhouse/second_wind/c2dart',
    'wssetup --only inhouse/second_wind/c2dart/c_samples/libgit2',
  ],
);

const dcliCommand = CommandDefinition(
  name: 'dcli',
  description: 'Run a DCli script or expression in-process (embedded D4rt)',
  aliases: [],
  options: dcliOptions,
  worksWithNatures: {FsFolder},
  supportsProjectTraversal: true,
  supportsGitTraversal: false,
  requiresTraversal: false,
  examples: [
    'buildkit :dcli ~s/build_hook.dart',
    'buildkit :dcli "print(DateTime.now())"',
  ],
);

// =============================================================================
// Tool Definition
// =============================================================================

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
    OptionDefinition.option(
      name: 'count-as',
      description:
          'Count this run for a script in the run statistics '
          '(testlog/results/script-stats.json): what a hook\'s or skill\'s '
          'wrapper passes',
      valueName: 'script id',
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
    scriptCommand,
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
