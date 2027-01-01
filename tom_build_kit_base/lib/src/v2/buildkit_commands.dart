/// buildkit's generic commands: their options and command definitions
/// (tom_build_base's v2 CLI framework). An application assembles its tool
/// definition from them and its own commands (`buildkitTool` in
/// tom_build_kit).
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../wssetup/wssetup_tool.dart' show wssetupOptions;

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
- `macos`: the `app:` zipped with `ditto`; `--sign` signs it first
  (`codesign`, hardened runtime, `entitlements:`), notarises the zip
  (`xcrun notarytool`, `notarize-profile:`), staples the app and zips again.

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
its consumers); the first that fails before its upload stops the run. Per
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
not resolve holds it (HELD, with the constraint), and is no finding. The rules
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
