# Changelog

## 2.86.0

### Added

- A build order that counts `dev_dependencies` too wherever they make no
  cycle: `BuildOrderComputer.computeBuildOrder(..., preferDev: true)` takes
  every dev-dependency edge, drops those inside a cycle so the dependencies
  decide, and fails only on a cycle of dependencies. A command asks for it
  with `CommandDefinition.devDependencyOrder` (the runner sets
  `ProjectTraversalInfo.preferDevDependencies`); `--include-dev` still
  includes every dev dependency. For `:publish`, whose `pub publish
  --dry-run` resolves dev dependencies. BO-COMP-13, BLDBAS-RUN-86.

## 2.85.0

### Added

- `ToolDefinition.configName` (default: the tool's `name`): the name every
  configuration file is found by — `<configName>_master.yaml` (pipelines,
  defines, macros, wiring, required environment), its `<configName>:`
  section, the projects' `<configName>.yaml`, `<configName>_skip.yaml` and the
  nested workspaces' master files. A superset of another tool reads that
  tool's configuration (agentkit: `configName: 'buildkit'`). `copyWith`
  keeps a set `configName`; one that only defaulted follows a new `name`.
  `--dump-definitions` writes it as `config_name:`. BLDBAS-CFGN-1..4.

## 2.84.2

### Fixed

- `--dump-definitions` writes valid YAML: a description or default holding
  a flow indicator (`[`, `]`, `{`, `}`, `,`), a backslash, a leading
  indicator, a reserved word (`true`, `null`, a number) or an empty string
  is double-quoted with escapes, so it reads back as written; an option
  description with `[n]` broke the whole document, and one with a comma
  was split inside its `{ ... }`.

## 2.84.1

### Fixed

- A `shell`, `shell-scan` or `stdin` pipeline step and `ProcessRunner.runShell`
  on Windows: a command holding a double quote (a quoted path, a quoted
  pipeline argument) failed, since Dart escapes a quote inside a process
  argument as `\"`, which `cmd` does not read. The command now reaches
  `cmd /s /c` with each quote written as `%TOM_CMD_QUOTE%`, which `cmd`
  expands in the same pass as the command's own variables
  (`tomCmdArguments`, `tomCmdEnvironment`). BLDBAS-PARG-8 runs its quoted
  arguments on Windows too; BLDBAS-PARG-11.

## 2.84.0

### Added

- Pipeline arguments: the words after `--` (`<tool> :pipeline ci -- :test`,
  `<tool> ci -- :test`, also with `-p`) are the pipeline's arguments; with
  none, its `defaultArgs:` (a list, or one string of words). A step names
  them as `%{args}`, `%{args.<n>}` and `%{args.count}`: `shell`,
  `shell-scan` and `stdin` steps get each quoted for bash (`cmd` on
  Windows, the C runtime's rules), a tool step gets them in its argument
  list as they are, a step handler gets them quoted in its body and as
  `PipelineStepRequest.arguments`. Nested-workspace delegation passes them
  on. `tomSplitCommandWords`, `tomPosixShellQuote`, `tomCmdQuote` and the
  expansion functions are exported (`pipeline_arguments.dart`).
  `help pipelines` and `help placeholders` describe them. BLDBAS-PARG-1..10.

## 2.83.0

### Fixed

- `renderConsoleMarkdown` (every tool's output in `runWithConsoleMarkdown`, a
  `ConsoleMarkdownSink`): a backslash is an escape only before a character
  console markdown gives a meaning (`*`, `_`, `` ` ``, `<`, `>`, `~`, `[`, `]`,
  `#`, `|`, a backslash), as in CommonMark; `\\` is one backslash. Every
  other backslash is written as it is: console_markdown dropped them all, so
  a Windows path came out as `libsrcbridgesx.b.dart` or `C:Codeal_the_bear`
  (d4rtgen's `would change` lines and warnings on Windows). BLDBAS-LIT-11;
  BLDBAS-ORIGIN-5 no longer expects an unmarked Windows path to lose them.

## 2.82.0

### Fixed

- A command given more than once in one run runs once per occurrence, each
  with its own options and positionals (`tool :a x :a y` runs `:a x`, then
  `:a y`). The parser kept one state per command name, so the second
  occurrence replaced the first one's arguments and both ran with the last
  (`tomspecs :spec-validate a :spec-validate b` validated `b` twice).
  A one-value option counts once per occurrence. New:
  `CliArgs.commandOccurrences` and `CliArgs.forOccurrence(i)`; a repeated
  command's `afterTraversal` runs once. BLDBAS-RPC-1..5.

## 2.81.0

### Added

- `CommandDefinition.usageExitCode`: the exit code a run's argument errors
  end with (an option the command does not declare, a malformed value) when
  it names that command, instead of the tool's `usageErrorExitCode`; the
  highest wins when several of the run's commands set one. For a command that
  stands in for a script with its own convention (buildkit's fleet-skill
  commands refuse an unknown argument with 2). BLDBAS-CUEC-1..2.

## 2.80.2

### Fixed

- A run-wide flag after a wired command (`buildkit :d4rtgen --force`) was
  refused as an option the command lacks once 2.80.0 parsed the arguments
  again against the wired commands. The host leaves checking a wired
  command's options to the nested tool, as before (`CliArgParser`
  `wiredCommands`). BLDBAS-WOV-4.

## 2.80.1

### Fixed

- Nested tools are wired from the workspace `-R` names: a tool started outside
  the workspace it works on (`buildkit -R <workspace> :testkit`) read the
  `nested_tools:` of the folder it was started in and refused the chained
  command as unknown. BLDBAS-WOV-3.

## 2.80.0

### Added

- A nested tool gets what the user typed after the command: its positional
  arguments are forwarded after its options, and `TOM_NESTED_HOST_DIR`
  (`nestedHostDirVariable`) names the folder the host was started in, since
  the nested tool runs in the project's folder. `CliArgs.invocationDirectory`
  and `CliArgs.resolveInvocationPath` resolve a path the user gave against
  it. `runBinaryStreaming` takes an `environment`. BLDBAS-NIF-1..4.

### Fixed

- A wired nested command's value options: the arguments were parsed before
  lazy wiring added the command, so `--dir <folder>` reached the nested tool
  as a bare `--dir` and its value was lost. The runner parses them again once
  wiring has added commands (refusing bad arguments as before).
  BLDBAS-WOV-1..2.

## 2.79.0

### Added

- Project pipelines: `pipelines:` in a project's `<tool>.yaml`, with the
  steps and options of the workspace's (`ToolPipelineConfigLoader.loadProject`,
  `findProjectFile`, `parsePipelines`; `ToolPipelineConfig.isProject`).
  `<tool> <name>` inside the project runs the project's pipeline in its
  folder, before a workspace pipeline of the same name; a project pipeline is
  never delegated to nested workspaces; `--list` names the project's
  pipelines too (build_tom 04_wst7, DP-part-commands-3). BLDBAS-PLC-13, 14,
  BLDBAS-RUN-84, 85.

## 2.78.0

### Added

- `CommandDefinition.group`: the heading a command is listed under in the
  tool's help. The commands of a group follow the ungrouped Commands under
  their own heading, in the tool's order (buildkit's `Fleet skills`).
  Test BLDBAS-HLP-50.

## 2.77.0

### Fixed

- The recursive walks — the project scan (`FolderScanner.scan`, so
  `listProjects`), the git walk (`GitRepoFinder.findAll`) and
  `scanForDartProjects` — no longer descend into a directory symlink. A
  macOS DMG staging folder links `/Applications`, so following links walked
  the machine's applications (issuekit `:validate`'s quest phase ran 25
  minutes); a link back up the tree looped. A link's target is scanned where
  it lives when it is part of the workspace. Test BLDBAS-V2-SCN-LNK-1.

## 2.76.0

### Added — the fork registry in repos.yaml

- `RepoEntry.upstream`, `license`, `package` and `consumers`: a fork entry's
  record in the fork registry (the pubspecs that take it, `<pubspec>@<ref>`
  a git pin, `<pubspec>` its package by version or path; `packageName`, the
  package or the folder's name). Validated as the JSON schema says; on an
  entry of another kind the keys are notes (BLDBAS-RSET-15).

## 2.75.0

### Added — declared natures

- A chained tool or the workspace declares the natures it recognises in
  YAML: a name and tests (`buildkit:` key paths, `file:` globs with
  `pattern:`, `key:` + `in:` in YAML / JSON / TOML files, `dependency:` in
  the manifests of every language — `projectDependencies`). Declared in a
  `nested_tools:` entry or the top-level `natures:` of `buildkit_master.yaml`,
  or in a tool's own definition (`ToolDefinition.natureDeclarations`,
  `natures:` in `--dump-definitions`). `NatureDetector` detects them
  (`DeclaredNatureFolder`), `natureName` and the listing name them, `--nature`
  selects by them (`NatureDeclaration`, `NatureRegistry`,
  `hasDeclaredNature`; BLDBAS-DNAT-1..10).
- `CommandDefinition.worksWithNatureNames` and
  `ToolDefinition.worksWithNatureNames` (lower-case names in a YAML
  definition's `works_with_natures`): a command runs only in folders with one
  of the names.

### Changed

- The generator natures `d4rt` and `reflection` are built-in declarations
  (`builtinNatureDeclarationsYaml`) instead of code, with the same results;
  `D4rtGeneratorFolder` and `ReflectionGeneratorFolder` are now
  `DeclaredNatureFolder`s (their constructors take the declaration) and
  `configuredIn` reads the declaration in effect, so a workspace may redefine
  them.
- `natureNamesOf` and `ListedProject.natures` name each nature once.
- `works_with_natures` in a YAML definition reads `DartConsoleFolder`,
  `DartPackageFolder`, `VsCodeExtensionFolder`, `BuildRunnerFolder`,
  `BuildkitMasterFolder` and `DeclaredNatureFolder` too.

## 2.74.0

### Added — executors that apply to some projects only

- `CommandExecutor.appliesTo(context, args)` (default true): a project an
  executor answers false for is passed over quietly, as one without the
  command's natures is — no header, no result line, nothing in the run's
  summary, not listed under `--list` (the stand-in asks the executor it
  replaces). buildkit's generators use it to run only on the projects with
  their nature (BLDBAS-APL-1..3).

## 2.73.0

### Added — the generator natures `d4rt` and `reflection`

- `D4rtGeneratorFolder` (`d4rt`): a folder whose `buildkit.yaml` has a
  `d4rtgen:` section; `ReflectionGeneratorFolder` (`reflection`): one with a
  `tom_reflection_generator:` or `tom_reflector:` section, or a `build.yaml`
  configuring the `tom_reflection` builder. `NatureDetector` detects them
  beside the language nature, `natureName` names them, so `--nature d4rt`
  selects by them and `ListedProject.natures` lists them (BLDBAS-NAT-42).

## 2.72.0

### Added — pipeline step handlers

- `ToolRunner.pipelineStepHandlers`: a tool registers handlers by prefix; a
  pipeline command `<prefix> <body>` then runs in the tool's process through
  its handler (`PipelineStepHandler`, `PipelineStepRequest`), previewed on a
  dry run. `PipelineCommandSpec.handler` names the handler (the
  `PipelineCommandPrefix` enum is unchanged: a handler command's prefix is
  `print`, so a tool that does not know handlers only prints it);
  `PipelineCommandPrefixParser.parse` and `ToolPipelineConfigLoader.load`
  take the handler prefixes (BLDBAS-PLC-12, PLX-10, RUN-81). buildkit's
  `d4rt <script>` step is the first.

## 2.71.0

### Added — a command's own run record

- `RunRecorder.contribute(record)`: a command that builds its own record
  (buildkit's `:check`, rule items with their findings) hands it over, and
  `ToolRunner.runToCompletion` writes it instead of the generic record, with
  the run's startup parts, its arguments and the load added
  (BLDBAS-REC-5). `RunRecord.copyWith`.

## 2.70.0

### Added — the one result format and run records

- The result format of the build tools (`RunRecord`, `ResultItem`,
  `Finding` and their parts): the run (command, scope, host, versions, start,
  end, timed parts, the 1-minute load at start and end), its items (kind, id,
  scope, status `pass` / `fail` / `skip` / `error` / `timed-out` with the
  sub-statuses `expected-failure` and `cannot-run`, duration, cache, inputs'
  hash, findings, test details, log path) and their findings; JSON both ways
  (BLDBAS-RES-1..6).
- `renderRunText`: the run report's text for people, one total line with
  `quiet`.
- `ResultStore`: records per project in `testlog/results/`, a run over
  several projects also at the workspace folder; `last.json`; the last 20
  runs per place (BLDBAS-RST-1..4).
- The timing hook: `ToolRunner(recorder: RunRecorder(...))` records every
  command and pipeline run of `runToCompletion`, with the startup phases,
  each command and each pipeline step as timed parts
  (`ToolPipelineExecutor.onStep`); `TOM_NO_RUN_RECORD=1` turns it off
  (BLDBAS-REC-1..4). `doc/run_records.md` describes it all.

## 2.69.0

### Fixed — the workspace root is not looked for outside an unmanaged clone

- `findWorkspaceRootOrNull` stops at a clone that a `repos.yaml` above lists
  under `unmanaged:` (the build tools' workspace clone): a start inside it
  without a `buildkit_master.yaml` of its own has no workspace. With a
  `buildkit_master.yaml` at the al_the_bear root, a test in the clone that
  removes the clone's own file found the root's instead, and `:define` /
  `:macro` wrote into it (BLDBAS workspace_utils; build_tom 01a_wst5).

## 2.68.0

### Added — a lenient read of the repository view, for the workspace model

- `ReposManifest.read(file, collectProblems: true)` composes the view without
  throwing over what the composition finds wrong: an entry listed in two
  files keeps the first file's place, a workspace's file that does not read
  contributes nothing, and each is named in the new `ReposManifest.problems`.
  The workspace model of tom_aibuild_base reads the tree this way, so such an
  entry is a discovery problem, not an error that stops discovery
  (BLDBAS-RWS-11; build_tom 01a_wst3).
- `ReposManifest.read` reads a workspace's own `repos.yaml` (`workspace:`,
  no `root:`) as the top of a tree of its own, its paths relative to its
  folder: a workspace cloned without its root, such as the build tools'
  workspace clone (BLDBAS-RWS-12).
- `RepoSet.load(manifest: ...)` takes a manifest already read, and
  `RepoSet.covers` (was private) says whether a path belongs to the tree a
  root describes: not inside an unmanaged clone or a skipped folder
  (BLDBAS-RWS-13).
- `listProjects(info, visit: ...)` hands each listed project with its
  traversal context (natures, the `buildkit.yaml` as read), so the workspace
  model keeps a project's folder without reading it again.

## 2.67.1

### Fixed — the root is found from inside a workspace

- `findReposRoot` passes over a workspace's own `repos.yaml` (`workspace:`,
  no `root:`) and finds the root's above it. Since the split of al_the_bear's
  repos.yaml (wsrepos2) every git-mode run started inside tom_agent_container
  took the workspace's file for the root's and refused it; `RepoSet.discover`,
  `upstreamPaths` and wssetup read the root's again. A workspace cloned
  without its root has none (BLDBAS-RWS-10; al_the_bear wsrepos3).
- `tom_attention --version` reports this release (it still said 2.66.0).

### Fixed — a repository a run did not start with

- `RepoNames.nameOf` names a path the run was not given when it started (a
  repository a merged repos.yaml added, which buildkit's `:skill-reconcile-code`
  now walks in the same run) by its path, instead of failing
  (BLDBAS-REP-5; al_the_bear wsrepos3).

## 2.67.0

### Added — workspaces in repos.yaml (version 2)

- `RepoKind.workspace`: a workspace folder with its own `repos.yaml`
  (`workspace:` instead of `root:`, version 2, paths relative to its folder;
  nested workspaces allowed). A workspace entry has no `hosts:` (presence
  decides); a version 1 root file is read as before (al_the_bear wsrepos2).
- `ReposManifest.read(file, {root})` composes the view: the root's file and
  the file of every workspace cloned here, each entry with its `workspace`.
  A workspace that is not cloned is only its own entry (`present` false,
  `presentEntries` leaves it out), nothing below it is in the view; an entry
  listed in two files is a problem. `ReposManifest.parse(text,
  workspaceFile:)` checks one file.
- `RepoSet` (git mode, the `:ws-*` and `:skill-*` commands) and
  `upstreamPaths` read the composed view; an absent workspace is no missing
  clone (BLDBAS-RWS-1..9).

## 2.66.0

### Changed — a tool's own `doctor`

- A tool that defines a `doctor` command of its own runs it in place of the
  base's required-environment report (`tsm doctor`, tom_secrets_manager
  tsm_next0b); its environment is checked first, as for every command
  (BLDBAS-ENV-11). A tool without one keeps the base's `doctor`.

## 2.65.0

### Added — Needs attention from Dart and scripts

- `TomAttention` posts items to the Needs attention tab of the Tom AI Q&A
  editor: the store `~/.tom/attention/` in the format of the extension's
  `doc/needs_attention_store.md` (needattn1). `post` generates the id, fills
  in the source (host, script, cwd, pid) and writes atomically;
  `waitForAnswer`, `answerOf`, `close`, `item` and `list` read and close
  items as the extension does (build_tom tomattn1, BLDBAS-ATT-1..9).
- The command `tom_attention` (`post`, `post --wait`, `wait`, `close`,
  `list`), built on the CLI base and released into `tom_binaries`
  (BLDBAS-ATTCMD-1..9).

## 2.64.0

### Changed — a code span is literal in all console output

- `renderConsoleMarkdown`, and so every `print` inside
  `runWithConsoleMarkdown` and every `ConsoleMarkdownSink`, writes the
  content of a code span as it is (build_tom codespanlit1). console_markdown
  dropped the backticks but read the content as markdown: `` `C:\a\b` ``
  printed as `C:ab`, `` `lib/**/*.dart` `` as `lib/*/.dart`. The span keeps
  console_markdown's dim style on a terminal and is plain when piped; an
  escaped backtick opens no span. Help text already protected its code spans
  (`HelpGenerator.helpText`, 2.60.0); now all output does
  (BLDBAS-LIT-7..10).

## 2.63.1

### Fixed

- `<tool> version` prints the binary's path as it is. The origin line under
  the version (`binary: <path>`) went through console markdown, which takes a
  backslash as an escape: on Windows `C:\Code\...\d4rtgen.exe` printed as
  `C:Code...d4rtgen.exe` (build_tom originpath1, BLDBAS-ORIGIN-5..6).

## 2.63.0

### Changed — a command's own option wins over the framework's of the same name

- After a command, an option the command declares is the command's, also
  where the framework handles an option of that name (build_tom optcoll1).
  It used to hold only for value options and in strict tools, so
  `:document --exclude x` went into the exclude patterns, `tsm grants
  --dry-run` became the run's dry-run (refused by a tool without one),
  `clean --force` set `args.force` while the command read its own options,
  and `testkit :mutations --list` started the framework's list mode.
  Written before the commands such an option is the framework's, as before;
  `--help` and a value option given without a value stay the framework's
  (BLDBAS-COP-1..6).
- `CliArgs.flagFor(command, name)` reads a flag from both places: the
  command's options or the framework field (`force`, `dryRun`, `listOnly`,
  `dumpConfig`, `verbose`). An executor whose command declares such a flag
  reads it this way.
- `MkLinkExecutor` reads `--force` with `flagFor`; its `extraOptions['force']`
  lookup was dead (the parser never puts `force` there).

## 2.62.0

### Added — `--verbose` shows what a nested tool is given

- With `--verbose` a host prints each nested tool's invocation before it
  runs it, `[nested] <binary> --nested --verbose --force ...`. It also names
  each host option it leaves out because the nested tool does not declare it
  (`--force not forwarded: <tool> does not declare it`). Which options reach
  a nested tool used to be visible only from their effect
  (`NestedToolExecutor.invocationLines`; build_tom nestedargsv1,
  BLDBAS-NIV-1..3).

## 2.61.2

### Fixed — the Dart executable beside a Flutter `bin/` on PATH

- `resolveDartExecutable` finds the Dart SDK bundled with a Flutter on PATH:
  after `<folder>/dart` it tries `<folder>/cache/dart-sdk/bin/dart`. On
  Windows Flutter's `bin/` holds only `dart.bat`, which `Process.run` cannot
  start without a shell. Without `DART_SDK` or `FLUTTER_ROOT` the resolver
  fell back to a bare `dart.exe`, so `d4rtgen --verify-output` could not run
  `dart analyze` (`ProcessException: Das System kann die angegebene Datei
  nicht finden` in 9 packages of the 2026-12-13 Windows build on
  legiondary01) (build_tom dartexe1, BLDBAS-DARTEXE-8).

## 2.61.1

### Fixed

- The help of `--include-test-projects`, `--test-projects-only` and
  `--no-skip` keeps its globs: `zom_*` and `*_skip.yaml` are code spans, so
  console markdown no longer takes their asterisks for emphasis (`Include
  zom_ test projects`) (BLDBAS-HLP-41).

## 2.61.0

### Changed — a tool accepts exactly the options its help lists

- **An option the tool does not support is refused** (build_tom unkopt1).
  It used to be stored in `CliArgs.extraOptions` (or a command's options)
  and ignored, so a typo (`--ouput`), an option the tool dropped, or a
  framework option it does not read (`reflector --config x`) did nothing and
  the run reported success. `CliArgParser` with a tool definition now adds an
  argument error, so the run stops before anything runs with the tool's
  `usageErrorExitCode`, naming the closest option (`Did you mean
  --barrel?`) and where the options are listed (`OptionSupport`).
  - After a command: an option of neither the command nor the tool is
    refused, naming the command. One of the tool's own global options
    written after a command is the tool's (`testkit :test --tui`).
  - Before the commands: an option only commands declare must be declared by
    one of the run's commands (or the default command).
  - `--config`, `--guide`, `--dump-config` and `--force` are read by tools,
    not the runner: a tool that reads one declares it.
  - The options after a command the definition does not know at parse time
    (a wired nested tool's) are left to the nested tool. `--help` is shown
    whatever else the command line holds. A parser without a definition
    keeps every option as given.
- **The help lists every option the runner acts on.** `commonOptions`:
  `--root` (`-R`) replaces `--execution-root`, and `--include-test-projects`
  / `--test-projects-only` replace `--test` / `--test-only`, which nothing
  handled; `--list` (`-l`) and `-V` are added, `--list` and `--nested` for
  every tool. `projectTraversalOptions` adds `--workspace-recursion`.
- **A host forwards `--force` only to a nested tool that declares it**
  (`NestedToolExecutor.supportsForce`, read from its `--dump-definitions`),
  as it does `--dry-run`.

## 2.60.1

### Fixed — a nested tool's help is rendered once

- **`help <wired command>` writes the nested tool's help as it printed it.**
  The nested tool renders its help itself; the host rendered it a second time,
  so a glob in it lost its asterisks again (`lib/**/*.dart` printed as
  `lib/*/.dart`). The host now writes that output literally
  (BLDBAS-HELPCMD-9).

## 2.60.0

### Added — literal text in help

- **A code span in help text is literal.** A tool's description,
  `helpFooter`, a command's or option's description and a help topic are
  console markdown, so a glob lost its asterisks (`lib/**/*.dart` printed as
  `lib//.dart`). Text in backticks is now written as it is, without the
  backticks, and protected from the rendering (`HelpGenerator.helpText`), on
  every help path: `HelpGenerator` (rendered or piped), the plain help of
  `special_commands.dart`, and a nested tool's help, which its wiring tool
  prints from the text `--dump-definitions` hands over. A command's `examples`
  are written exactly as they are (BLDBAS-HLP-37..40).

## 2.59.0

### Fixed — literal text survives the console-markdown rendering

- **`markConsoleLiteral(text)` / `consoleLiteral(text)`** mark text that
  `renderConsoleMarkdown` writes as it is: a path, glob, id or user data that
  holds console-markdown characters. Before, `src/__tests__/a.ts` came out as
  `src/tests/a.ts` (underlined on a terminal, the underscores gone in a pipe),
  `lib/*.dart` lost its asterisk and `~/x` its tilde. The markup around a
  marked span still renders. `consoleLiteral` marks only where `print` is
  rendered (`isConsoleMarkdownActive`), so a plain sink never sees a marker.
- **Item messages and errors are data.** The runner writes every
  `ItemResult` message and error literally, in its `-> :command` status
  line and in the run summary, when its output renders console markdown
  (`renderRunSummary(literal:)`). `issuekit :validate` prints
  `src/utils/__tests__/...` as written. BLDBAS-LIT-1..6.

## 2.58.0

### Changed

- **A nested tool gets the host's `--force`.** `NestedToolExecutor.buildNestedArgs`
  forwards the global `--force` as it forwards `--verbose` (a `--force` the
  command's own options already carry is not given twice): `buildkit --force
  :d4rtgen` now reaches d4rtgen, which rewrites the generated files whose code
  is unchanged only when forced (build_tom binstamps1).

## 2.57.0

### Fixed

- **A command's own positional arguments survive placeholder resolution.**
  `CliArgs.withResolvedStrings` rebuilt each command's arguments without its
  positionals, so `tool :a x` reached `:a`'s executor with
  `commandArgs['a'].positionalArgs` empty (the run's `positionalArgs` kept
  them). They are carried and resolved like the run's. BLDBAS-CLI-105.

## 2.56.0

### Changed

- **Quest records.** The repository set reads a repo-based quest's branch and
  URL from its records instead of `_ai/quests.yaml`: the descriptor
  `_ai/quest_repos/<id>.quest.yaml` (the id is the file name), else the
  checkout's own `_ai/quests/<id>/quest.yaml`. A `repo` quest expects its
  `branch` (default `main`), a `multi` quest `quest/<id>` with the shared
  repository's `repo.url`; a descriptor of a quest not checked out adds no
  member. The help and `--help` texts name `_ai/quest_repos/`. BLDBAS-RSET-14.

## 2.55.0

### Added

- **Project identity.** `projectIdError(id)` (a `project_id` is
  `^[A-Z][A-Z0-9]{1,7}$`), `projectNameError(name, others)` (not empty, not
  another project's name) and `customNatureError(name)`
  (`^[a-z][a-z0-9-]*$`, none of `detectedNatureNames`): null when valid,
  else the reason (`project_identity.dart`). BB-PID-1..3.
- **`ListedProject.idFromBuildkit`**: whether `id` is a `project_id`; an
  added JSON field. BB-PID-4.
- **Custom natures**: the `natures:` key of `buildkit.yaml` (a list of names,
  or one name) is read with the project's identity
  (`BuildkitFolder.customNatures`) and carried in `ListedProject.natures`
  after the detected natures and on its own in `customNatures`, an added
  JSON field. BB-PID-5.
- **`--nature=<name>`**, a project traversal option of every tool: only the
  projects with one of the natures, detected (by their listing names) or
  custom. A nature no scanned project has fails the run like an unmatched
  `--project` (`unmatchedNatures`, `describeUnmatchedNatures`;
  `--allow-empty`). BB-PID-6..8.

## 2.54.0

### Changed

- **Folders with `@` are skipped by every walk.** A feature worktree beside
  its main clone (`<main clone folder>@<branch>`) is a second copy of that
  clone's projects and links to the clones inside it; no walk enters a folder
  with `@` in its name from above: the folder scanner, git mode
  (`GitRepoFinder`), `scanForDartProjects`, the nested-workspace walk of
  pipelines, the package search (`prefixedPackagesIn`), the repository set
  (`RepoSet`) and the repository id lookup. `--no-skip` does not enter them
  either. A walk started inside such a folder works on it as usual.
  `isSkippedFolderName` (hidden or `@`) is the one rule they share; each
  keeps its own list of skipped names on top. A folder of yours with `@` in
  its name is no longer seen by the tools. BB-ATF-1..9.

## 2.53.2

### Fixed

- `--nested`: an executor that implements only `execute()` runs it on the
  current directory again, for a single-command tool and for a command that
  does not require traversal (BB-RUN-75, BB-RUN-76). Since 2.30.0 the nested
  call returned success and did nothing, so a generator buildkit runs nested
  (`buildkit :d4rtgen`, `:reflectiongenerator`, `:reflector`) generated
  nothing, `--force` included, while buildkit recorded the step as done.
  2.39.2 fixed the same for a run without `--nested`.

## 2.53.1

### Fixed

- Command help: an option whose `--name=<value>` is wider than the option
  column no longer runs into its description; the description goes on the
  next line at the column (`buildkit :ws-push --help`: `--include-unknown`,
  `--leave-conflict`). BB-HLP-36.

## 2.53.0

### Fixed

- `nested_tools:`: a standalone entry's host command is its YAML key, not its
  `binary:` value: `d4rtgen: {binary: /opt/x/d4rtgen, mode: standalone}` is
  `:d4rtgen` and runs `/opt/x/d4rtgen` (it was `:/opt/x/d4rtgen`).
  `ToolWiringEntry.name` carries the command; without it (a code-level
  `defaultIncludes` entry) the command is the base name of the binary. A YAML
  entry replaces the code entry of the same command (`ToolWiringEntry.key`);
  `WiringLoader.effectiveWiring` shows the merged entries.

## 2.52.0

### Changed

- `repos.yaml`: a key the reader does not know — at the top level, in
  `root:`, an entry, a link or an `unmanaged:` item — is no error any more:
  it is passed over and named in the new `ReposManifest.notes`
  (``repos/3: unknown key `team` (ignored)``), so a newer format or keys you
  add for yourself are read, and a check can still show a misspelt key. A
  `version:` above 1 is read as version 1, with a note; only a version
  below 1 (or none) is an error.

## 2.51.0

### Added

- `repos.yaml`: an optional one-line `description` on every entry and on
  `root:` (what the repository holds and what it is for), as
  `repos.schema.json` allows it. `RepoEntry.description` and
  `ReposManifest.rootDescription` carry it; a missing one is fine, an empty
  or multi-line one is a problem. Unknown keys of `root:` are now reported
  like those of an entry.

## 2.50.0

### Added

- `CommandDefinition(details:, exitCodes:)`: a command's help shows its
  details (what it does step by step) after the description and its exit
  codes in their own section before the examples.

## 2.49.0

### Added — run reports and their messages

- `RunReport` (`lib/src/v2/report/run_report.dart`): the one report a run
  ends with (buildkit's coming `:ws-*` and `:skill-*` commands). A command
  defines its messages once (`MessageDefinition`: code, level, label,
  summary, description, options with their explanations; `MessageCatalog`)
  and gets from them the text report (header, summary with the exit code,
  Refused, Needs you, Warnings, Done, footer; `-v`), the JSON, the command
  line to repeat for every option (`RepeatCommand`), and one help topic per
  code (`MessageCatalog.helpTopics`).
- `RepoNames` / `RepoSelections`: a repository is named by its last path
  segment when unique, else by its path; an unknown or ambiguous name is a
  `RepoNameException` naming the candidates; an option acts only on the
  repositories it names.
- `ReportExitCode`: 0, 1 (needs you), 2 (refused, usage), 3 (a decision
  about uncommitted work).

## 2.48.0

### Added — git mode on the combined repository set of `repos.yaml`

- The `repos.yaml` reader (`ReposManifest`, `RepoEntry`, `RepoKind`,
  `RepoLink`, the host filter, `unmanaged:`, `links:`) moved here from
  tom_build_kit's `wssetup`, with `findReposRoot` and `reposHostId`.
- `RepoSet`: the entries for this host and every clone on disk, each in its
  class (entry with kind, quest clone, unmanaged, tool-owned, unknown,
  missing) with the branch it should be on (`branch:`, `root.branch`,
  `_ai/quests.yaml`). When a `repos.yaml` is at or above the start folder,
  or the new `--manifest <file>` names one, git mode runs on it: the root,
  the code, fork, ai and binaries entries and the quest clones; upstreams,
  unmanaged and tool-owned clones are skipped; build skip markers no longer
  hide a repository; `_ai` is included. A nested workspace stops the run only
  where it is a repository of the set, so `-w` never runs a repository twice
  (the test fixture workspaces inside a repository). A run started inside an
  unmanaged clone or a scratch folder walks the folders as before.
- Executors get the repository: `CommandContext.repo` (kind, branch, pin,
  URL, class, expected branch); `:execute` and pipelines `%{repo.kind}`,
  `%{repo.class}`, `%{repo.branch}`, `%{repo.pin}`, `%{repo.url}`,
  `%{repo.path}`, `%{repo.exists}`.
- Project mode skips every `kind: upstream` path of `repos.yaml` without a
  marker file (`FolderScanner(skipPaths:)`, `upstreamPaths`).

## 2.47.2

### Fixed

- The recreate command 2.47.1 prints for an unfollowable required folder
  names the link with backslashes on Windows: `$HOME/tac` expands to a mixed
  path, and `cmd`'s `rmdir` / `mklink` take a `/` for an option.

## 2.47.1

### Fixed — a required folder that is a link which cannot be followed

- `required-environment: folders:` reported a folder that is a link whose
  target cannot be followed as missing. The message now names the link, its
  target, whether the target is there, and the command that recreates it
  (`mklink /J` on Windows, `ln -sfn` elsewhere): `requiredFolderLinkNote`.
  On Windows a junction made by Git Bash (MSYS) with forward slashes, or
  without `\??\`, in its substitute name is such a link: Windows and Dart do
  not follow it, while .NET's `Directory.Exists` says it is there
  (legiondary01's `~\tac`).

## 2.47.0

### Added — a wrapper around the wired nested commands

- `ToolRunner(wiredExecutorWrapper:)`: called once per wired nested command
  with its name and `NestedToolExecutor`; the executor it returns runs
  instead (buildkit puts its input fingerprint around the generators).
  `help <command>` still shows the nested tool's own help.

### Fixed — a wired multi-command tool runs in its projects

- Reading a nested tool's `--dump-definitions` dropped each command's
  `works_with_natures` and `required_natures`, so a host command wired to a
  multi-command tool matched no project and ran nowhere. They are read now.

## 2.46.0

### Fixed — `-w` and delegated pipelines start the program itself

- The runs a tool hands on (each sub-workspace of `-w`, each delegated
  pipeline) were started as the tool's name looked up on the PATH: a tool
  called by its full path with none on the PATH failed every sub-workspace
  (`could not start buildkit`), and another one on the PATH ran there with
  another version. They now start the running program itself:
  `selfInvocation()` / `runSelf()` (a compiled binary runs itself; under the
  Dart VM the VM with its flags and the script; the PATH only when the
  program cannot name itself).
- A skip file (`tom_skip.yaml`, `<tool>_skip.yaml`) now wins over a
  workspace marker in the same folder: a marked folder with a
  `buildkit_master.yaml` is left out instead of being run by `-w` (project
  and git mode, the workspace walk, the pipelines' nested workspaces).

## 2.45.0

### Fixed — `-w` reaches the sub-workspaces with a direct command

- `-w` / `--workspace-recursion` worked only for pipelines: a direct command
  (`buildkit -w :pubget`) still skipped every sub-workspace (a folder with
  its own `buildkit_master.yaml`). Now, after the run, the tool shells out
  to each sub-workspace the traversal skipped, from that folder, with the
  run's arguments without the scan roots; `-w` goes along, so a
  sub-workspace runs its own. `-l` lists their projects too. An option that
  pins the traversal (`--root`, `--project`, `--exclude`, `--group`) keeps
  them out, with the existing message; a failing run there fails the run.
- `FolderScanner.skippedWorkspaces`, `GitRepoFinder.skippedWorkspaces`,
  `ProcessingResult.skippedWorkspaces`: the nested workspaces a traversal
  passed over. `ToolRunner(workspaceRunner:)` runs the tool in one (default
  `runBinary`); `argsForNestedWorkspace()`.

## 2.44.0

### Added — C built by Ceedling

- `NativeBuildSystem.ceedling`: a `project.yml` that holds Ceedling's
  `:project:` section, beside C or C++ sources, marks a C / C++ project
  (after make, CMake, Meson and Bazel). `isCeedlingProjectFile()`,
  `ceedlingProjectFile`; `isProjectFolder()` knows it.

## 2.43.0

### Added — C and C++ built with Meson or Bazel

- `NativeBuildSystem.meson` and `NativeBuildSystem.bazel`: a C or C++
  project is also marked by a `meson.build` that declares the `project(...)`
  (the `meson.build` of a `subdir()` does not) or by a Bazel workspace file
  (`MODULE.bazel`, `WORKSPACE.bazel`, `WORKSPACE`), beside its sources. A
  `Makefile` or `CMakeLists.txt` in the same folder comes first.
- `isMesonProjectFile()` and `bazelWorkspaceFiles`; `isProjectFolder()`
  knows both.

## 2.42.0

### Added — Scala projects

- `ScalaFolder`, a language nature for an sbt build (`build.sbt`): its
  `name :=` and `version :=` give the project name and version.
  - `%{scala.exists}`; `%{language}` is `scala`.
  - `ProjectVersionFile` reads and writes `build.sbt`'s version.
  - The project listing places Scala after Rust.
- A folder with `build.sbt` is a project folder.

## 2.41.0

### Changed

- `--modules` / `--skip-modules` select repositories by path, so an
  independent clone (a `.git` directory) is selected like a submodule
  checkout. A name or path is compared with whole path segments,
  case-insensitive: `tom_basics` no longer selects `tom_basics_console`
  (before, any substring of the path matched). A repository ID or configured
  `name:` from `tom_repository.yaml` selects the folder holding that file
  and everything below it, so `WEBWK` selects `app_webwork` although its name
  is `webwork`. A submodule checkout still also matches by its submodule
  name. New: `RepositoryIdLookup.resolveToFolder`.
- Git mode orders repositories at the same depth by path (`-i` and `-o`);
  before, they kept the order of the directory walk, which differs between
  machines and file systems.
- `GitFolder.isSubmodule` / `%{git.isSubmodule}` are documented as what they
  are: true when `.git` is a file (a submodule checkout or a worktree);
  information only, no filter or order depends on them.

### Fixed

- Git mode (`-i` / `-o`, `GitRepoFinder.findAll`) skips what project mode
  skips: every name in `kAlwaysSkipDirectories` (`ztmp`, `_ai`, `build`, ...)
  besides hidden folders, the folders holding `tom_skip.yaml` or
  `buildkit_skip.yaml` with everything below them (a repository holding one is
  not listed), and nested workspaces (a `buildkit_master.yaml` below the
  execution root). It listed the scratch copies under `ztmp/` and the `_ai`
  mount, so a `:gitcommit -i` committed in them. `--no-skip` lifts the skip
  markers and nested workspaces (`GitTraversalInfo.ignoreSkipMarkers`,
  `GitRepoFinder(ignoreSkipMarkers:)`).
- The error for an option a command does not declare
  (`strictCommandOptions`) names the tool (`specs :one --help`); it said
  `tool :one --help`.

## 2.40.0

### Added — stand-alone commands: one binary for several tools

For a tool whose commands each stand alone (no traversal, each with its own
options), such as several former binaries gathered into one:

- `ToolDefinition.strictCommandOptions` (default false). After a command:
  - an option the command does not declare is an argument error (`--help`,
    `--verbose`, `--version` and the tool's own global options stay run-wide);
  - a flag the command declares is its own even under a global name (its
    `-v`, `--dry-run`);
  - each command of the run gets the declared defaults of the options it was
    not given;
  - a value outside `allowedValues`, a missing `mandatory` option, a value
    option without a value and a flag given a value are argument errors.
- `ToolDefinition.usageErrorExitCode` (default 1): the exit code of a run that
  stops on a usage error (an argument error, an unknown or ambiguous command,
  no command). `ToolResult.failure` takes an `exitCode`
  (`ToolResult.failureExitCode`).
- `ToolRunner.errorOutput` (default: `output`): where the usage errors go, so a
  command's standard output stays its own.
- `ToolDefinition.builtInHelpTopics` (default true): off leaves the master-YAML
  help topics out of a multi-command tool's help.
- `PerCommandArgs.positionalArgs`: the positionals written after a command and
  before the next one (`CliArgs.positionalArgs` still holds them all).
- `OptionDefinition.multi(splitCommas: true)` splits `--x a,b` into `[a, b]`;
  the serializer writes and reads it as `split_commas`.
- A command's help lists an option's `allowedValues` ("One of: …").

### Fixed

- `--no-x` written after a command set `no-x: true` in its options; for a flag
  `x` the command declares `negatable: true` it now sets `x` to false, as the
  run's own negatable flags already did.
- Whether an option written after a command takes a value followed the first
  declaration of that name in any command; the command's own declaration now
  decides, so a flag of one command no longer swallows the next argument
  because another command declares a value option of the same name.

## 2.39.3

### Added — commands that need no build environment

`CommandDefinition.needsEnvironment` (default true). A run made only of
commands that declare it false (a listing that reads the tree and runs no
tool) is not stopped by the `required-environment` check, which since 2.39.0
runs before every command: the VS Code extension runs `buildkit :projects
--all --json` from a process without `TOM_BINARY_PATH` or dart on its PATH,
and the listing was refused.

## 2.39.2

### Fixed — a single-command tool without traversal that implements only `execute`

Since 2.30.0 a single-command tool that visits no projects runs its executor's
`executeWithoutTraversal`; an executor that implements only `execute` (one that
works on the package it is run in, such as dart-editor-bundler) got the default
no-op and the run did nothing, exit 0. Such an executor now has `execute` run
on the current directory, as before 2.30.0. `hasNoRunWithoutTraversal` tells
the default result from an executor's own.

## 2.39.1

### Fixed — a run started in a deleted directory

The required-environment checks, which now run before every command, read the
working directory and threw when it no longer existed (testkit's exit-code
tests run there). They find no workspace and check nothing.

## 2.39.0

### Changed — `required-environment` is checked before every run

The checks of `required-environment:` in `<tool>_master.yaml` ran in `doctor`
only. They now run before every command: a missing environment variable,
folder or binary at error level stops the run, and the output says how to fix
it (`setup.instructions`, and ``Run `<tool> <setup-pipeline>` ``). Not checked:
help, version, `--list`, `--nested` runs, the setup pipeline itself, and runs
with `TOM_BOOTSTRAP_ALLOW_MISSING_SETUP` set. Warnings show with `-v` and in
`doctor`; version tests run in `doctor` only. A binary is looked up in the file
system: `binaryPath`, its `<os>-<arch>/` folder, then PATH.

### Fixed — `%{version-constraint}` in a missing binary's `error` / `warning`

Only `version-error` had the placeholder substituted.

### Added — a project's `recursive: false`

A project whose `buildkit.yaml` says `recursive: false` keeps every tool's walk
out of its subfolders, also with `-r`. The check read a tool-named file and
only for `buildkit`.

### Added — tool sections without defines

`TomBuildConfig.readToolSection`, `withoutDefines` and `isDefinesKey`: a tool
reads its section of `buildkit.yaml` without the `defines:` /
`<MODE>-defines:` ToolRunner takes from it. `TomBuildConfig.toolOptions`
leaves them out too.

### Fixed — `:define` / `:macro` keep the master file's comments

`:define`, `:undefine`, `:macro` and `:unmacro` edit `<tool>_master.yaml` in
place (yaml_edit) instead of rewriting it, so its comments and schema line stay.

## 2.38.2

### Fixed — no `:default` in the output of a single-command tool

`--list` of a single-command tool (astgen, d4rtgen, ...) printed
`probe  :default  not run (--list)` and `:default runs once, ...`: `default` is
the executor's key, which the user never types. The line now names the tool
(`probe  astgen  not run (--list)`); a multi-command tool keeps `:<command>`.
The run summary lists a failed or skipped project of such a tool without
`:default` too.

## 2.38.1

### Fixed — `help <command>` for a wired nested command

A bare `help` did not count as help mode for the lazy wiring, so `buildkit help
d4rtgen` wired no nested tool and answered `Unknown help topic`. It now wires
the nested tools as `--help` does (a missing binary is reported, not an error),
and the help of a wired command comes from its nested tool.

## 2.38.0

### Fixed — `<tool> help <command>` prints the command's help

`buildkit help compiler` answered `Unknown help topic: compiler`, and
`buildkit help :compiler` printed the tool overview: the bare `help` looked only
at help topics and the built-in macro help. It now prints the command's help,
the same text as `:<command> --help`, for a command's name, an alias, an
unambiguous prefix and the `:name` form; an ambiguous prefix lists its
commands. A help topic is still looked up first, and a name that is neither
stays an unknown help topic. A wired nested command's help is taken from its
tool, and a nested tool now answers `--nested help <command>` (the way a host
asks for it) with that command's help instead of running its default command.

## 2.37.0

### Changed — no ANSI styling in pipes, files or under NO_COLOR

Console markdown (`**bold**`, backticks, `<cyan>`) became ANSI escape codes
whether or not stdout was a terminal, so `buildkit --help | cat -v`, logs,
files written with `>` and tests capturing stdout got `^[[1m...` codes. The
zone's `print()`, `ConsoleMarkdownSink` and the uncaught-error line now style
only a terminal (`stdioType`); piped or redirected output, and any output under
`NO_COLOR`, gets the plain text, markers removed and escape codes dropped.
`FORCE_COLOR` forces the styling through a pipe; `NO_COLOR` wins over it.
New: `consoleStylingEnabled()`, `streamStylingEnabled()`,
`renderConsoleMarkdown(text, styled:)`, `ConsoleMarkdownSink(sink, styled:)`.
BB-STYLE-1..6.

## 2.36.0

### Changed — a one-value option given twice is refused

The parser kept the last value of an option given twice without a word, so
`testkit -s tom_ai/basics -s tom_ai/devops :report` reported `tom_ai/devops`
alone and looked complete. Now any option that takes one value — `--scan`,
`--root`, `--config`, `--completion`, `--jobs`, a tool's own one-value options
and a command's — given twice in the same scope is an argument error that
names the option and both values, and the run stops before anything runs.
Options that take several values and flags may be repeated as before.

### Added — several scan roots

`--scan` takes several roots written once, comma-separated
(`--scan tom_ai/basics,tom_ai/devops`): the traversal visits each, a project
once, and every root must lie in the workspace.
`ProjectTraversalInfo.scanRoots`, `BuildBase.scanRoots`,
`validateScanRootsWithinRoot`. BB-REP-1..8.

### Fixed — a pipeline step's short-form options

A pipeline step that writes `-s` / `-R` (and `-v`, `-n`, `-r`, `-p`, `-x`)
keeps its own value; the run's `--scan` / `--root` is no longer appended to
it, which would now be the option given twice. BB-PLX-9.

## 2.35.2

### Fixed — `navigation: exclude` on Windows

On Windows a folder path has `\` separators, so the exclude patterns of
`buildkit_master.yaml` (`xternal/**`, `ai_build/**`, ...) and `--exclude`
matched nothing there: buildkit walked 43 excluded projects on legiondary01
(the forks under `xternal/` among them) and none on macOS or Linux. The path
filters now compare paths and patterns with `/` and match globs in the POSIX
context, on every host: `--exclude` / navigation excludes, `--exclude-projects`
and `--project` path patterns, and `--recursion-exclude`.
`FilterPipeline(pathContext:)` computes relative paths in a given context
(tests run the filters under `p.windows`); `FolderScanner.matchesRecursionExclude`
is the scanner's match. BB-WINX-1..6.

## 2.35.1

### Fixed — help of a tool with commands without the colon

The tool help, the command help and the usage summary of a
`prefixlessCommands` tool name its commands as they are typed
(`tsm get`), not `:get`. BB-HLP-34.

## 2.35.0

### Added — commands without the colon, `--`, a command's own short flags

For tools whose command line is not a project walk (`tsm get <ref>`,
`tsm run … -- <command> [args…]`):

- `ToolDefinition(prefixlessCommands: true)`: a first positional word that
  names a command (or an alias, or an unambiguous prefix) is that command, as
  if written with its `:`. Off by default, so a tool whose first positional
  is a path or a pipeline name reads it as before.
- A bare `--` ends the options: every argument after it is kept as given in
  `CliArgs.passthroughArgs`, never read as an option or a command.
- A short flag the current command declares is its own, ahead of the
  navigation letters: a command's `-n` is not `--dry-run`.

BB-CLI-102, BB-CLI-103, BB-CLI-104.

## 2.34.2

### Fixed — the pipeline timing block repeated step text

A multi-line step (`stdin` with its piped text) is named by its first line
and an ellipsis (`…`), not repeated whole; a dry run prints no timing block, since it
measures nothing. Both had made the step's text appear as if it ran.
SUMM20.

## 2.34.1

### Fixed — the Timing section of a run whose projects ran at once

With `--jobs` the projects' summed time exceeds the run's: the summary now
says `Total 22.7s; the projects ran at once (2m 53.2s of project time)`
instead of a startup share clamped to zero. A command whose projects took
next to no time (`--list`) gets no slowest list. SUMM18, SUMM19.

## 2.34.0

### Added — independent projects run at once (`--jobs`)

A command whose projects are independent declares
`CommandDefinition(parallel: true)`; ToolRunner then runs up to `--jobs <n>`
of its projects at once (default: the CPU count, at most 8; `--jobs 1` one
after another), in both traversal paths. Each project's printed output is
held back and printed in one piece when it is done; the results keep the
traversal order; a failure does not stop the others. A run of several
commands runs folders at once only when every one is parallel; `--list` and
every other command keep the build order. `--jobs` is a navigation option
(before or after the command). BB-JOBS-1..5.

## 2.33.0

### Added — the run summary shows where the time went

ToolRunner times every project it runs a command on (`ItemResult.duration`)
and `runToCompletion` the whole run; the end-of-run summary gets a
**Timing** section before its footer: per command the projects it ran on,
their summed time and the three slowest, then the total and how much of it
was startup and traversal. A pipeline prints its own block,
`=== Pipeline <name>: timing ===`, with each command's time and the total.
`formatDuration` writes `0.3s`, `12.4s`, `2m 05.4s`. SUMM14–SUMM17.

## 2.32.0

### Added — top-level variables in the declaration scans, on request

`topLevelDeclarations(source, includeVariables: true)` and
`exportedDeclarationsOf(entryPoint, includeVariables: true)` also report
top-level variables (kind `variable`): every declarator of a statement
(`var a = 1, b = f(2, 3), c;`), with or without an initializer, generic types
read correctly. Without the flag nothing changes, so the import and seam
scans see what they saw. For buildkit's `:apisummary`, whose API listing
needs exported constants. SEAMS-SRC-6, SEAMS-GRAPH-9.

## 2.31.0

### Added — `CommandExecutor.afterTraversal`

An executor can sum up over the projects it visited: ToolRunner calls
`afterTraversal(results, args)` once per command after its traversal, with
the results that command's `execute` returned (in visit order; with several
commands, each gets its own). A returned `ItemResult` joins the run's
results, so a failure there (a report that could not be written) fails the
run; an exception becomes a failure item. The default answers null and
changes nothing. Not called under `--list`. Used by testkit's `:report`.
BB-AFT-1..5.

## 2.30.1

### Fixed — help shows only the options a tool has

- `--help` printed hidden options (`OptionDefinition(hidden: true)`); it no
  longer does.
- A tool that visits no projects (neither project nor git traversal) no
  longer lists the options that only steer a traversal or a nested run
  (`--exclude`, `--test`, `--test-only`, `--execution-root`, `--modes`,
  `--nested`) in its help and shell completion. Parsing is unchanged.
  BB-STA-5.

## 2.30.0

### Added — single-command tools that visit no projects

A `ToolMode.singleCommand` tool whose features have neither project nor git
traversal (`NavigationFeatures.minimal`) runs its default executor's
`executeWithoutTraversal` once, in the current directory, instead of walking
the workspace: daemons and servers (the process monitor, the ledger server)
get the shared `--help`, `--version` and option parsing without a traversal.
Single-command tools with traversal are unchanged.

### Changed — a tool's own global options keep their short forms

A short form a tool declares for one of its own global options now means
that option even where a navigation option has the same letter (`-p` was
always `--project`, `-f` always `--force`): a server's `-p` is its port. No
tool declared such a clash before, so nothing else changes. BB-STA-1..4.

## 2.29.0

### Fixed — `--list` runs nothing

`--list` (`-l`) is documented as a listing, but given with a command it ran
the command: `buildkit --list :pubgetall` ran `pub get` in every project.
Alone it said "No command specified". Now:

- alone it lists the commands and the pipelines;
- with commands it lists the projects each would run on, one line per
  project and command (`<path>  :<command>  not run (--list)`), and calls no
  executor;
- with a pipeline name it lists the pipeline's steps and runs none;
- the built-in macro / define commands, which write `<tool>_master.yaml`, are
  named, not run.

### Added — `CommandExecutor.handlesListMode`

An executor whose own `--list` mode (`CliArgs.listOnly`) lists what it would
work on, writing nothing and running no process, returns true and is called
under `--list` as before; every other executor is replaced by the stand-in
above. Default false. BB-LIST-1..7.

## 2.28.0

### Changed — `-X-` is refused, not read as an option with the value `-`

`buildkit :versioner -s-` read `-s-` as `-s` with the value `-`, a global
`--scan -`, and failed later with a puzzling "matched no project ... (scanned
`<root>/-`)". The guide described `-X-` as taking an option away from one command
of a multi-command run, but the commands of a run share one traversal, so
there is nothing per command to take an option from. The parser now refuses
`-X-` (one letter) and `--name-` with a clear message in
`CliArgs.argumentErrors`, and `ToolRunner` prints each as `Error: ...` and
fails before anything runs. Values ending in a dash are unchanged (`-sdir-` is
`--scan dir-`). BB-SUPP-1..4.

### Deprecated

`WorkspaceNavigationArgs.toArgs(suppress:)`: nothing passes it, and the
suppression it served does not exist. Removed in the next major release.

## 2.27.0

### Fixed — a tool whose output is cut off exits quietly

`buildkit --version | head -1` (any tool on this package, piped into
something that stops reading) printed its line and then died with
`Uncaught error: FileSystemException: writeFrom failed ... (OS Error: Broken
pipe, errno = 32)`. `runWithConsoleMarkdown` now treats a broken pipe on
stdout or stderr as the reader having gone away, wherever it surfaces (a
write that throws at once, the zone's error handler, the sink's `done`
future): the process exits quietly with the exit code it has so far (0 for a
run that went well). Other write errors still surface. `isBrokenPipe(error)`
tells EPIPE (32; Windows 109 / 232) from the rest. BB-PIPE-1..3.

### Changed — dcli is `tom_dcli`

`tom_dcli` ^10.4.7+tom.1 in place of `dcli`: the Tom Framework's fork of dcli
10.4.7, which reads INI files with its own `IniConfig` instead of the LGPL-3.0
`ini` package. Every tool built on this package compiled `ini` in, and no
compiled Dart program can meet the LGPL's relinking requirement. Same API
under `package:tom_dcli/...`.

### Added — the projects as the tools see them

- `listProjects(ProjectTraversalInfo)` / `listProjectsFor(cliArgs,
  executionRoot:)`: the projects a project command would visit, as
  `ListedProject`s (id and name from `buildkit.yaml`, path, language, primary
  nature, natures, version, description; `toJson()`), for
  `buildkit :projects --json` and the VS Code extension, which no longer reads
  a generated workspace manifest. `navigationDefaults: false` lists every
  project of the tree, past the `navigation:` excludes. BB-PLS-1..7.
- `primaryProjectNature` (moved here from buildkit) and `natureName`.
- `TraversalDefaults.load(basePath)`: the `navigation:` section of the
  workspace's `buildkit_master.yaml`, formerly private to `ToolRunner`.

### Changed — the workspace-root nature is `BuildkitMasterFolder`

- `TomBuildMasterFolder` is renamed `BuildkitMasterFolder` (and
  `hasTomMasterYaml` `hasBuildkitMasterYaml`): it marks `buildkit_master.yaml`,
  not the archived Tom build stack. The old names stay as deprecated aliases.

## 2.26.1

### Fixed — `ToolRunner` matched natures by its own copy of the rule

`ToolRunner` decided which folders a command runs on with a private copy of
the nature matching that knew only `DartProjectFolder` as an abstract type, so
a command working with `LanguageProjectFolder` (2.26.0) ran on no language
project. Both now use `BuildBase.matchesNature`. BB-LNG-16.

## 2.26.0

### Added — natures for every SOM runtime language

- `JavaScriptFolder` (`package.json` without `tsconfig.json`), `PythonFolder`
  (`pyproject.toml` / `setup.py` / `setup.cfg`), `JavaFolder` (`pom.xml` /
  Gradle), `GoFolder` (`go.mod`), `RustFolder` (`Cargo.toml`), `CFolder` and
  `CppFolder` (`Makefile` / `CMakeLists.txt`, the language decided by the
  sources beside it). With `TypeScriptFolder` (now also `version`, `scripts`)
  they are `LanguageProjectFolder`s; C and C++ are `NativeProjectFolder`s.
  Both abstract types select their subtypes in `worksWithNatures` /
  `requiredNatures`, and every nature can be named in a YAML tool definition.
- `%{javascript.exists}`, `%{python.exists}`, `%{java.exists}`,
  `%{go.exists}`, `%{rust.exists}`, `%{c.exists}`, `%{cpp.exists}`,
  `%{language}`.
- `ProjectVersionFile` reads and writes a project's version in `pubspec.yaml`,
  `package.json`, `pyproject.toml`, `Cargo.toml` or `pom.xml`, keeping the
  rest of the file.
- The folder scanner treats every language project like a Dart project: it is
  descended into only with `--recursive` (`isProjectFolder`). On the workspace
  the Dart projects found are unchanged (206).
- Tests BB-LNG-1..15.

## 2.25.0

### Changed — `buildkit.yaml` is the one project file

- `BuildkitFolder` carries the project's identity from the top level of
  `buildkit.yaml`: `project_id`, `name`, and new `description` and `license`.
  The id was read from a `project-id` key no file used, so an id written in
  `buildkit.yaml` was never matched by `--project`; it is now.
- `tom_project.yaml` is no longer read: the `TomBuildFolder` nature is not
  detected any more and is deprecated, as are `ExecutePlaceholderContext`'s
  `hasTomProject` / `tomProject`; the `%{tom-project.exists}` placeholder is
  gone. `--project` matches ids and names from `buildkit.yaml` (and pubspec
  names) only.
- Tests BB-NAT-14, 37, 39–41 and the BB-FLT id/name filters run on
  `buildkit.yaml` fixtures.

## 2.24.0

### Added — `--group`, groups derived from the directory walk

`--group <name>` (comma-separated or repeated, before or after the command)
selects the projects of the named groups. Groups are not listed anywhere: every
git repository (a `.git` directory or a submodule's `.git` file) is a group
named by its folder name and by its path relative to the execution root, and a
directory holding `buildkit_group.yaml` is a group named by its `name:` or its
folder name (`projectGroupsOf`, `kBuildkitGroupYaml`). A name no scanned project
belongs to fails the run like an unmatched `--project` selector
(`ProcessingResult.unmatchedGroups`, `describeUnmatchedGroups`;
`--allow-empty` accepts it). Pipelines pass `--group` on to nested tools.
Tests BB-GRP-1..7.

## 2.23.0

### Changed — `buildkit_master.yaml` is the one workspace marker

- New `findWorkspaceRootOrNull(startPath)`: the nearest directory at or above
  `startPath` holding `buildkit_master.yaml`, or null. `tom.code-workspace` no
  longer marks a workspace, and a stray `tom_workspace.yaml` or `.tom_metadata/`
  below the root is not mistaken for one.
- `findWorkspaceRoot` and `kTomCodeWorkspace` are deprecated. `findWorkspaceRoot`
  keeps its fallback to `startPath`, so existing callers compile and behave as
  before apart from the dropped marker.
- `resolveWorkspaceRoot` (seams) finds the workspace by `buildkit_master.yaml`
  instead of `.tom_metadata/`, and names it in its error.
- Inside the tool runner, every lookup decides what no workspace means: the
  execution root and a bare `-R` stay the current directory; a tool's master
  yaml, its defines, macros, pipelines, traversal defaults and required
  environment are read only inside a workspace, and the missing-master message
  says when the directory is not in one.

## 2.22.1

### Fixed — a repeated multi option kept only its last value

`OptionDefinition.multi` options given more than once (`testkit :mutations
--module cache --module cmdline`, `testkit :fuzz --target a --target b`) were
stored one over the other, so only the last value reached the command, in
either position. Repeated values are now kept as a list; a single occurrence
stays a plain string, as before. Tests BB-MULTI-1..5.

## 2.22.0

### Added — an item's own exit code, and `killProcessTree`

- `ItemResult.failure(exitCode: n)` lets a command say how badly an item
  failed (testkit's mutation sweep exits with its count of surviving and
  invalid mutants). `ToolResult.exitCode` is 0 on success, else the sum of the
  failed items' codes (1 for an item without one), capped at 125 — an exit
  status is one byte, and 256 would read as success. `runToCompletion` sets
  the process exit code to it; the result tagging kept every field but this
  one, and now carries it too.
- `killProcessTree(pid)` kills a process and every process it started
  (`pgrep -P` walk, then SIGKILL; `taskkill /T /F` on Windows), for a hung
  `dart test` whose test VMs would otherwise keep running.

Tests BB-EXIT-1..4, BB-KILL-1.

## 2.21.0

### Added — the context-boundary check

A package built as several bounded contexts keeps them apart only by
convention. `checkContextBoundaries` reads the contexts from a `boundaries:`
section of the package's `buildkit.yaml` (the libraries forming each context as
globs under `lib/`, its public entries, the contexts it may depend on, and
optionally its tests under `test/`) and checks the package's import and export
graph against them: an import of another context's internal library
(`internal-import`), or of a context not in `dependsOn`
(`undeclared-dependency`), is a violation naming file, line and imported
library. A rule that matches nothing, a library two contexts claim, an unknown
dependency or an invalid section is a rule error, so a rotted rule is reported
rather than skipped; a package without the section is not measured, never
clean. `scanDartDirectives` reads the directives without the analyzer,
ignoring comments and strings. buildkit runs the check as `:boundaries`.
Tests BB-CB-1..14.

## 2.20.1

### Changed — `-r` / `--recursive` says what it does

The help every tool printed for `-r` was "Recurse into subdirectories", which
reads as if a non-recursive scan stayed in the top folder. It does not: folders
without a `pubspec.yaml` (containers) are always scanned, and `-r` only adds
descent into projects, for the projects nested inside them (`test/` and
`example/` fixtures). The help now says so, as do `TraversalInfo.recursive` and
the navigation docs. Behaviour is unchanged; TRV-PROJ-2 pins it.

## 2.20.0

### Added — `isFlutterPackage` / `pubspecDeclaresFlutterSdk`

One public answer to "is this a Flutter package?": the pubspec declares
`dependencies: flutter: sdk: flutter`. Three copies existed — the nature
detector's private check (any `sdk:` key), `ciIsFlutterPackage` (which threw on
an unreadable pubspec) and one in testkit, which picks `flutter test` by it. The
nature detector and `ciIsFlutterPackage` now use it, and a missing or
unreadable pubspec is not a Flutter package. Tests BB-FLP-1..8.

## 2.19.1

### Fixed — a package search does not enter scratch or build folders

`prefixedPackagesIn` (`seams.dart`) skipped only hidden folders and
`node_modules`, so a tool that unpacks published archives into `ztmp/`
(`ztmp/path_deps_archives/tom_forge_core-2.0.0/`) made that folder a repository
of the prefix, and a licence audit over it read 47 unresolved scratch copies as
packages. It now also skips `ztmp`, `build` and `testlog`; the set is
`unsearchedPackageFolders`.

## 2.19.0

### Changed — build order ignores `dev_dependencies` by default

A dev dependency is not needed to build a package, and pub allows a cycle
through one (a package whose tests use a tool that depends on the package, e.g.
tom_reflection → tom_reflection_generator, tom_ast_generator → tom_d4rt_exec).
Counting them made buildkit's build order fail on every run over the workspace.
`ProjectTraversalInfo.includeDevDependencies` now defaults to `false`;
`--include-dev` (`CliArgs.includeDev`, `NavigationArgs.includeDev`) opts in, and
`--exclude-dev`, now the default, still wins when both are given.

### Changed — the cycle report names the cycles, not everything behind them

`BuildOrderResult.cycleParticipants` lists only the members of a cycle (its
strongly connected component), no longer every project that merely depends on
one; `BuildOrderResult.cycles` gives each cycle with its edges
(`BuildOrderCycle`, `BuildOrderEdge`, dev edges marked). The traversal warning
prints one line per cycle with its edges. Tests BO-COMP-9..12, BO-TRAV-5,
BB-CLI-8c, BB-CLI-32c.

## 2.18.0

### Removed — `short-id` in tom_project.yaml

`NatureDetector` reads a project's id from `project_id` only; the hyphenated
`short-id` it also accepted is no longer read, so `TomBuildFolder.shortId` is
null for a tom_project.yaml that still names it. Every tom_project.yaml in the
workspace uses `project_id`; the three zom fixtures that still said `short-id`
now say `project_id`. Tests BB-NAT-39 and BB-NAT-40.

## 2.17.2

### Fixed — an absolute `--project` path through a symbolic link selects its project

2.17.1 stopped rejecting such a path; `FilterPipeline.matchesProjectPattern`
still compared it with the scanned folders literally, so it selected nothing
(`--project selector matched no project: '/var/.../_build' (scanned
/private/var/...)`). An absolute pattern that does not match literally is now
compared again with symbolic links resolved on both sides. A link to another
folder still does not match.

## 2.17.1

### Fixed — a `--project` path through a symbolic link is no longer rejected

`validateProjectPathsWithinRoot` compared the execution root and an absolute
`--project` path lexically. The cwd a tool reports is the resolved path, so a
workspace reached through a link (on macOS everything under `/var` is
`/private/var`) rejected its own projects: `project path is outside the
workspace and was rejected: /var/.../_build (workspace root: /private/var/...)`.
Both sides are now resolved before the comparison, as
`validateScanPathWithinRoot` already did; a link inside the root that points
outside it is now rejected, where the lexical check let it through.

## 2.17.0

### Added — `ci.dart`, a framework for a CI run by hand

`CiRun` runs a repository's stages strictly in order, past any red, each
step's child processes under the workspace flutter lock (`CiLock`) with every
output line written to its log as it arrives (`CiProcessRunner`), every log
kept in one timestamped folder with a `summary.txt`, and one summary line at
the end naming every red step and its log (`ciSummaryLine`). What a stage does
is the repository's: a `CiStageRunner` callback. `ciToolDefinition` and
`ciToolRunner` put the stages on the tool framework (one command per stage
plus `all`). It came from Webwork's manual CI, which keeps only its stage
list.

### Added — `seams.dart`, the engine of a package-boundary audit

Reading source without a parser (`directiveUris`, `stripDartComments`,
`dartCodeWithoutComments`, `topLevelDeclarations`, `callArgumentsFrom`), the
import graph (`importClosureOf`, `siblingImportClosureOf`, `reachableNamesOf`,
`packageImportsUnder`, `exportedDeclarationsOf`), the package graph (`Pubspec`,
`packagesIn`, `prefixedPackagesIn`, `resolvedPackagesOf`, `dependencyReach`,
`declaredTypeNamesUnder`), entry-point rules (`EntryPointRule`,
`auditEntryPointRules`), the counted-root detector (`upwardPathDerivations`)
and the runner (`SeamAudit`, `runSeamAudits`, `resolveRepositoryRoot`,
`resolveWorkspaceRoot`). It came from Webwork's seam audit, which keeps its
rules. A one-line `/* … */` comment before the directives no longer ends the
directive scan.

## 2.16.1

### Fixed — `FolderScanner` honours `kAlwaysSkipDirectories`; `_ai` added (binbuild2)

buildkit's pipelines walk with `FolderScanner`, but only `scanForDartProjects`
applied the always-skip list. A recursive scan therefore descended into nested
`ztmp/` scratch copies, `build/` outputs and the AI state mount: on
tom_agent_container it processed 15 non-projects, among them
`_ai/quests/tom_brain/bench` and 14 packages under nested `ztmp/` folders
(one of them a `build/` dir). `FolderScanner` now skips every directory in
`kAlwaysSkipDirectories`, and `_ai` (tom_agent_state) joins the list — quests
park experiment packages there that must never be versioned or built.

## 2.16.0

### Added — `resolveDartExecutable`, so a compiled tool can spawn `dart` (sce51)

`Platform.resolvedExecutable` is the Dart runtime ONLY under `dart run`. An
AOT-compiled tom CLI **is** its own `resolvedExecutable`, so
`Process.run(Platform.resolvedExecutable, ['analyze', ...])` re-invokes the
tool.

That is not hypothetical. d4rtgen's `--verify-output` did exactly this: the
child parsed `analyze` as a positional, generated bridges in the working
directory, printed nothing the parent recognised as a diagnostic and exited 0 —
so the parent reported "N generated file(s) analysed clean" having analysed
nothing. **The verification was a silent no-op in every compiled run.** It only
became visible when the flag was made default-on, at which point the child
verified too and it became a fork bomb; 69 processes made the point that three
years of green "analysed clean" lines had not.

`resolveDartExecutable` answers the same "is this process the Dart runtime?"
question `toolOriginLine` already asks, and lives beside it. Order: the
executable itself when it IS `dart`, then `DART_SDK`, then `FLUTTER_ROOT`'s
bundled SDK, then `PATH`, then the bare name `dart`. The last resort is
deliberately a bare name rather than the current executable — a command that
cannot be found fails loudly, where one that re-enters the tool does not fail
at all.

Seven tests; the load-bearing one asserts only that an AOT tool never resolves
to ITSELF, because every other answer is survivable and that one is not.

## 2.15.0

### Added — negatable flags and flag defaults in the v2 CLI parser (sce51)

`OptionDefinition` has carried `negatable` and `defaultValue` since v2, and the
parser read neither. The consequence was not cosmetic: **a default-on flag was
not expressible at all.** `--no-x` fell through to the generic branch and landed
in `extraOptions` under the key `no-x`, so the opt-out silently did nothing and
the flag still read as unset at every call site.

Now:

- `--no-<flag>` sets a DECLARED `negatable: true` flag to `false` under its own
  key, so one read site answers both forms.
- A declared flag with `defaultValue: 'true'` is seeded into `extraOptions`
  when the command line does not mention it — a tool no longer has to invert
  the test at each read site, which is the same bug waiting in each of them.
- `--help` names the opt-out and the default, because a default the reader
  cannot see is a trap.

**Narrowed on purpose.** Only a declared negatable flag is recognised, so
`--no-anything-else` keeps its old meaning — an extra option whose key starts
with `no-`. The globals resolved by name (`--no-skip`) are matched before the
negation path and are unchanged. Eight tests pin both the new behaviour and
that narrowing; the suite is 900 passing.

The first consumer is `d4rtgen --verify-output`, which becomes default-on with
`--no-verify-output` to opt out.

## 2.14.0

### Added — the pub-cache pre-flight is now reachable from the tools that compile

`PubCacheIntegrity` (2.9.0) turns "a locked package is missing from the cache"
from `Undefined name` at every use site into one line naming the package. It
shipped with one caller, testkit — but the sighting that motivated it was an
AOT compile, where the same cause surfaces as `Bad state: Generating AOT kernel
dill failed!` from inside the compiler and names nothing at all.

Two entry points so a call site is an `if` rather than a paragraph:

- `PubCacheIntegrity.preflight(projectPath:)` returns the report, or null when
  the cache can supply everything. For any tool — the bridge and reflection
  generators have no executor, they just open an analysis context.
- `CommandExecutor.pubCachePreflight(context)` returns a failure `ItemResult`,
  or null. For a buildkit-style executor:

      final preflight = pubCachePreflight(context);
      if (preflight != null) return preflight;

**This is opt-in by design and is NOT called from `ToolRunner`.** Most commands
read no package sources, would pay a stat per dependency for nothing, and a
check that fires everywhere is a check that gets muted. An executor calls it
once it knows it has real work to do.

`src/v2/core/pub_cache_integrity.dart` is now exported from the
`tom_build_base_v2.dart` barrel as well. `pubCachePreflight` is part of that
barrel's surface, so a tool importing only v2 could call the helper but could
not name the type to use it directly.

An unresolved project stays silent: no lock means nothing is locked, so nothing
can be missing from it. Reporting there would fire on every fresh checkout.

## 2.13.0

### Added — `CliArgs.optionsFor`, so an option means the same in either position

The parser routes an option by WHERE it is written: before the command name it
lands in `extraOptions`, after it in `commandArgs[<command>].options`. An
executor reading only one silently ignored the other, and the documented form
is the trailing one — `CLAUDE.md` shows `testkit :test --test-args="..."` and
testkit's own help prints `testkit :baseline --test-args="--tags e2e"`. So the
form everyone is told to use was the one being dropped:
`testkit :baseline --test-args="--name nomatch"` ran the whole suite and
reported on tests the caller never asked about.

`optionsFor(commandName, {aliases})` merges both, per-command winning, so an
executor asks what its options ARE rather than where they were typed.

`aliases` is not optional in practice: the parser keys per-command options by
the name the CALLER typed, so `testkit :b --test-args=X` keys them under `b`.
A command with short forms must name them. BB-OPTPOS-5 pins that, including
that the lookup finds nothing without them.

This belongs here rather than in each tool. buildkit had already worked around
it privately in EIGHT executors — bumpversion, compiler, publisher, runner,
cleanup, versioner, dependencies and buildsorter — each carrying its own copy
of "per-command options for this command, else global". Those copies also only
chose between the two rather than merging them.

## 2.12.0

### Fixed — `-n` / `--dry-run` is refused by tools that do not implement it

Every tool built on `tom_build_base` accepted `-n` and `--dry-run`, because
`cli_arg_parser` parses them as global flags for all tools. A tool's
`NavigationFeatures.dryRun` did not gate that, or anything else: the only read
of the field in the package was the serializer that writes `dry_run:` into
`--dump-definitions` output. The declaration was decorative, so a tool that
declared `dryRun: false` still ran normally when asked for a preview -- which
is how `d4rtgen -n` used to regenerate files for real.

It was also advertised. The help text offered `-n, --dry-run  Show what would
be done` for every tool, from a hardcoded line in the command-help generator
and from `commonOptions`, so a tool that ignored the flag also promised it.

Four changes make the declaration load-bearing:

- `ToolRunner` refuses a run whose args carry `dryRun` while the tool declares
  `dryRun: false`, naming the tool, before any wiring, traversal or executor
  runs. `--help` and `--version` are unaffected, so `-n --help` still prints
  help rather than an error.
- `allGlobalOptions` filters `--dry-run` out of `commonOptions` for such a
  tool, and the command-help generator gates its own Common Options line.
- `NestedToolExecutor` forwards `--dry-run` only to a nested tool that declares
  a dry-run mode, and a host dry run reports `[DRY RUN] would run <tool>` for
  one that does not, rather than running it. The capability is read from the
  nested tool's own `--dump-definitions`, which the wiring already queries.

**This changes behaviour for callers.** `<tool> -n` on a tool with
`dryRun: false` now exits non-zero instead of doing the work. That is the
point -- the caller asked for a preview -- but a script that passed `-n` and
relied on the work happening will now fail. The tools declaring `dryRun: false`
at this release are `testkit`, `issuekit`, the reflection generator, and the
`tom_reflector` analyzer / reflection-analyzer / reflector tools.

Two tests that pinned the old behaviour were rewritten to the new contract:
`BB-TDF-20` asserted dry-run was present "regardless of the dryRun feature
flag", and `BB-NTE-3` asserted unconditional forwarding.

## 2.11.0

### Changed — `dcli` constraint widened to admit both majors

`dcli` is now `>=8.4.2 <11.0.0` rather than `^8.4.2`, so a consumer may
resolve either the 8.x or the 10.x line.

The constraint was the binding reason no package in the workspace could move
to `dcli` 10: `tom_build_base` is a transitive dependency of nearly every tom
CLI, so its caret pin propagated a 8.x ceiling to all of them, and version
solving failed for any package that asked for `^10.0.0`.

A major bump to `^10.0.0` would have swapped the problem for its mirror —
twelve packages still declare `dcli: ^8.4.2`, and forcing them off 8.x in one
step is a migration, not a constraint fix. Widening unblocks the 10.x
consumers without moving anyone who is not ready.

The widening is safe because this package's dcli surface is four symbols —
`exists`, `read`, `toParagraph` (`lib/src/build_config.dart`) and
`createSymLink` (`lib/src/v2/core/mklink_executor.dart`) — and all four are
unchanged between 8.4.2 and 10.0.0. The 9.0 removals were of deprecated APIs
and entry-point libraries this package never imported, and 10.0's rename of
`stacktrace` to `stackTrace` on `DCliException` touches no call site here.
Verified against dcli 10.0.0: analyzer clean, suite 864/0/0.

## 2.10.0

### Added — `--version` says WHERE the tool is running from (sce8)

Every tom CLI's version banner gains a second line naming the copy that
answered:

    d4rtgen v1.26.2+7
    binary: /Users/dev/.tom/bin/darwin_arm64/d4rtgen

    d4rtgen v1.26.2+7
    source: /work/tom_d4rt_generator/bin/d4rtgen.dart

A version alone cannot distinguish a working tree carrying an unpublished fix
from a pub-cache copy, or from a precompiled binary on `PATH` out of a
DIFFERENT clone of the workspace — a real arrangement on at least one
developer's machine. SCC70 discarded a whole bridge-regeneration batch because
a stale binary and the working-tree source printed the same banner and nobody
could attribute the output.

`binary:` when the process IS the tool, `source:` when a Dart runtime is
executing it — in which case the runtime is the same string for every tool in
the workspace and the entry point is the thing worth naming. The source kind
is not labelled: a working tree, a `.pub-cache` copy and a `.dart_tool/pub/bin`
snapshot are told apart by their paths, which is what a reader needs and what
cannot go out of date.

**The first line is unchanged**, byte for byte, so anything parsing the banner
is unaffected.

It lives here rather than in each tool because the banner does — `ToolRunner`
prints it, so every tom CLI gains the line at once and none of them can word
it differently.

## 2.9.0

### Added — `PubCacheIntegrity`: a locked package missing from the cache is named, not left to the compiler (scd8_aicx)

A hosted package whose `pubspec.lock` entry has no directory in the pub cache
produces no resolution error. The lock is satisfiable, so `dart pub get`
reports success, and the failure lands later as `Error: Undefined name
'<Symbol>'` at every use site — followed by `AOT compilation failed` when
compiling. That points at the file *using* the symbol, so it reads as an API
renamed upstream, and nothing in the output mentions the cache. Measured twice
in one session (`tom_build_base-2.7.1`, then `tom_d4rt-1.29.0`), and the
misreading is deterministic: no compiler output can distinguish an absent cache
directory from an absent symbol.

`PubCacheIntegrity.checkProject(projectPath:)` stats every hosted lock entry
and returns a `PubCacheProblem` per package the cache cannot supply —
`missingDirectory` (repaired by `dart pub get`) or `missingPubspec`, the shape
where the directory exists but is empty, which `dart pub get` walks straight
past because pub treats the directory as installed. `describe()` renders them
with the package, the expected path and the repair. `path` and `sdk` entries are
not checked: they do not live in the cache and fail on their own terms.

Consumers call it as a pre-flight — `tom_test_kit` runs it before launching the
test runner, so the workspace regression gate names the package instead of
reporting a compile error.

## 2.8.0

### Fixed

- **`--exclude-dev` no longer disappears when placeholders are resolved.**
  `CliArgs.withResolvedStrings` rebuilt the instance by naming 39 of the class's
  40 fields, and `excludeDev` was the one it left out. Because the field
  defaults to `false`, the loss was silent: the rebuilt `CliArgs` reported that
  dev dependencies should be included, so any tool that resolved placeholders
  before traversing went back to ordering its projects by their dev
  dependencies as well — the exact thing the caller had asked it not to do.
  Covered by BB-CLI-100.

  This is the third field to be dropped this way (`nested` and
  `dumpDefinitions` were the first two, hence BB-CLI-79/80), so the fix
  addresses the shape rather than the field — see below.

### Added

- **`CliArgs.copyWith(...)`** — a copy that starts from the current instance,
  so a caller names only what it changes. `withResolvedStrings` is now written
  in terms of it and mentions just the three fields it actually resolves
  (`positionalArgs`, `commandArgs`, `extraOptions`); everything else is carried
  over by construction instead of by transcription.

  `copyWith` still lists the fields once, so the guarantee is held by tests
  rather than by the type system: BB-CLI-96 reads the constructor's parameter
  list out of the source and fails if a field is missing from the test's field
  projection, BB-CLI-97 requires the round-trip fixture to differ from the
  defaults in every field, and BB-CLI-98/99 assert field-for-field equality
  across `withResolvedStrings` and `copyWith`. Together they fail when a field
  is added to `CliArgs` without being carried through, which is what the
  previous field-at-a-time tests could not do.

  Null means "unchanged", following `WorkspaceNavigationArgs.copyWith` in
  `navigation_bridge.dart`; a nullable field such as `scan` or `configPath`
  cannot be cleared through `copyWith`.

## 2.7.1

### Fixed

- **A pipeline `shell-scan` step no longer passes for having run nowhere.** The
  unmatched-selector rule added in 2.7.0 covered the tool paths but not
  `shell-scan`, which reported success whenever every selected folder
  succeeded — trivially true of no folders. It now reports the unmatched
  selector and fails the step, and honours `--allow-empty` like everything
  else. Covered by BB-PLX-8.

### Added

- **`describeUnmatchedProjectPatterns(patterns, scanRoot:)`** and
  **`ProjectTraversalInfo.absoluteScanRoot`** — the message wording and the
  "where did it look" resolution, shared so every caller that rejects an
  unmatched selector words it identically.

## 2.7.0

### Changed

- **A `--project` selector that matches no project now fails the run.**
  Previously any selector that matched nothing — a mistyped id or name, a
  partial id such as `core/tom_core_d4rt` instead of the full
  `tom_ai/core/tom_core_d4rt`, or a glob like `./*` — produced a silent,
  successful no-op: nothing selected, nothing executed, exit 0. A mistyped
  selector was therefore indistinguishable from a run that did its job. Such
  patterns are now reported individually and the run exits non-zero, naming the
  pattern and the root it was searched under. Nothing is executed, so a
  selection containing one bad selector never runs half of itself.

  The two existing path guards (out-of-workspace absolute paths, and non-glob
  paths naming a missing directory) only covered the *path* shape of a
  selector; ids, names and globs were exempt by design because they "may match
  zero". The audit replaces that shape-based exemption with the general rule:
  whatever its form, a selector is checked against the projects that were
  actually scanned.

  The check runs against the scanned projects, *before* the exclude filters, so
  `--project a --exclude-projects a` remains a coherent (empty, successful)
  request rather than an unmatched selector. Covered by BB-RUN-69..74.

### Added

- **`--allow-empty`** — opts out of the rule above for callers that use a
  selector as an "if present" filter, e.g. a shared script run across
  workspaces that do not all contain the project. Available on every tool with
  project traversal.
- **`FilterPipeline.unmatchedProjectPatterns(folders, patterns, executionRoot:)`**
  — the audit primitive: the subset of `patterns` matching none of `folders`,
  in pattern order, each at most once.
- **`ProcessingResult.unmatchedProjectPatterns`** plus
  `BuildBase.traverse`'s `additionalProjectPatterns` and
  `allowUnmatchedProjectPatterns` parameters, so callers that apply further
  `--project` selectors of their own (per-command patterns in `ToolRunner`) get
  them audited by the same rule.

### Fixed

- `FilterPipeline.applyProjectFilters` inlined a duplicate of
  `matchesProjectPattern`'s five-way match; it now calls the method, so filter
  and audit cannot disagree about what a pattern matches.

## 2.6.32

### Added

- **Shell completion delivery (`--completion <shell>`)** — every tool built on
  the v2 `ToolRunner` now accepts a global `--completion bash|zsh|fish` option
  that prints a shell completion script generated from the tool's own command
  and option definitions, then exits. Intercepted early (alongside
  `--dump-definitions`), so it runs anywhere without traversal. An unknown shell
  prints an error and exits non-zero. The generation itself
  (`CompletionGenerator`) already existed; this wires it into the framework so
  the capability is delivered uniformly with no per-tool code. See
  `doc/cli_shell_completion.md`.
- **`BuildOrderComputer.computeBuildOrderResult`** — a cycle-aware variant of
  `computeBuildOrder` returning a `BuildOrderResult` (the ordered paths, or the
  names of the projects participating in a dependency cycle). `computeBuildOrder`
  is retained and now delegates to it.
- **`ToolRunner.normalizeArgs`** — the legacy single-dash flag normalization
  (`-help` → `--help`, `-version` → `--version`, at any position) that `run`
  already applied internally is now exposed as a public static method. Tools
  that pre-parse arguments *before* delegating to `run` (e.g. testkit's `--tui`
  detection, issuekit's pre-token help/version early-exit) can call the shared
  method instead of carrying their own duplicate helper. Covered by BB-RUN-67.
- **Canonical `OutputFormat` / `OutputSpec`** (`src/v2/core/output_format.dart`,
  exported from `tom_build_base_v2.dart`) — the shared CLI output-format enum
  (`plain`/`csv`/`json`/`md`, with `text`/`markdown` aliases) and the
  `<format>[:<file>]` spec parser that testkit and issuekit each duplicated.
  `OutputSpec` carries `format` + optional `filePath` (with `hasFile` and a
  `defaultSpec` of plain→stdout), splits at the first colon so file paths may
  contain colons, and treats a trailing empty file part (`csv:`) as "no file".
  Consumers migrate onto it (issuekit's `filename` field reconciled to
  `filePath`) once published. Covered by BB-OUT-1..10.
- **`ToolRunner.runToCompletion`** — folds the shared CLI entrypoint tail
  (`run` → print `renderRunSummary()` when non-empty → set `exitCode = 1` on
  failure, never `exit()`) that buildkit/testkit/issuekit each repeated into a
  single method, so the exit-code contract in `doc/cli_error_handling.md` cannot
  drift per tool. Returns the `ToolResult`; leaves `exitCode` untouched on
  success. Consumers collapse their tail to a single call once published.
  Covered by BB-RUN-68.

### Changed

- **Build-order traversal now reports dependency cycles instead of silently
  falling back to scan order.** Previously a circular dependency made
  `computeBuildOrder` return `null`, which `BuildBase.traverse` swallowed with
  `?? []`, so build-order mode quietly proceeded in scan order. It now emits a
  clear `stderr` warning naming the projects involved in the cycle before
  falling back, so callers can trust (and debug) execution-order semantics.
- **Pipeline `shell`/`stdin` dry-run previews now carry a `[DRY RUN]`
  indicator.** `ToolPipelineExecutor._runShell`/`_runStdin` previewed a dry-run
  step under the same `[PIPELINE:shell]`/`[PIPELINE:stdin]` marker used for
  verbose real runs, so the only cue that a step was skipped was the *absence*
  of execution output — ambiguous, since a real command may also be silent.
  Dry-run previews are now prefixed `[DRY RUN] [PIPELINE:shell] …` /
  `[DRY RUN] [PIPELINE:stdin] …`, consistent with the mklink/versioner
  executors' `[DRY RUN]` precedent; verbose real runs keep the bare marker.
  Covered by BB-PLX-6/BB-PLX-7.

### Fixed

- **`--project` path guards now also cover command-level patterns.** The
  within-root and existence guards (`validateProjectPathsWithinRoot`,
  `validateProjectPathsExist`) were only applied to the global
  `cliArgs.projectPatterns`, so a bad path passed *after* the command
  (`tool :cmd --project sub/nonexistent`, which lands in
  `commandArgs[cmd].projectPatterns`) slipped past both guards — an
  out-of-root or non-existent path scanned, matched nothing, and exited `0`.
  Both guard sites now validate the combined global + per-command pattern list
  via a shared `_guardProjectPaths` helper, preserving the
  within-root-before-existence ordering. Covered by BB-RUN-63..66.

## 2.6.31

### Fixed

- **Nested tool output is no longer swallowed in the traversal path** — when a
  host tool (e.g. `buildkit`) ran a wired nested tool during project traversal,
  `NestedToolExecutor` captured the child's stdout/stderr and only echoed it
  when `--verbose` was set, the child failed, or the output happened to contain
  the words "error"/"warn"/"fail". On a quiet, successful run this hid all
  legitimate output: a flag like `--show-cache-status` ran correctly but its
  report never reached the terminal, making the option look like a no-op, and
  per-file progress was invisible. The executor now streams the child's
  stdout/stderr live (via `runBinaryStreaming`/`inheritStdio`), matching how the
  pipeline path already runs nested tools (`ToolPipelineExecutor._runToolCommand`).
  Failure is determined by the child's exit code.

## 2.6.30

### Fixed

- **Non-existent `--project` path now fails loudly instead of exiting 0** —
  passing a non-glob `--project` *path* that does not exist (e.g.
  `--project _build/nonexistent`) previously scanned, matched nothing, and
  exited `0` with no output, masking the typo (the bug #19 regression that
  `dependencies_test`'s DEP_ERR01 guards). `ToolRunner` now validates such
  path patterns up front via the new `validateProjectPathsExist` and returns a
  failure with a clear `project path not found: …` message. Project ids,
  names, and glob path patterns are unaffected — they may legitimately match
  zero projects and are never existence-checked.

## 2.6.29

### Fixed

- **Pipeline rejects unknown/unprefixed commands with a clear stdout error** — a
  pipeline command that is neither a built-in tool command (prefixed with the
  tool name) nor an explicitly allowed `shell` / `shell-scan` / `stdin` /
  `print` command — e.g. a bare `rm -rf /` — must never reach process
  execution. The pipeline parser already rejected such commands, but the
  `FormatException` it threw escaped to **stderr** as an unhandled error
  (exit 255) and its message read "Unsupported pipeline command prefix",
  surfacing nothing actionable on stdout. The message is now reworded to
  "Unknown command \"…\" … Only built-in tool commands … are allowed", and
  `ToolRunner` catches the `FormatException` at the pipeline-invocation site,
  writing the rejection to stdout (`Error: …`) and returning a failure result
  (non-zero exit) instead of crashing. Covered by new `pipeline_config`
  (`BB-PLC-11`) and `tool_runner` (`BB-RUN-58`) tests; satisfies
  `tom_build_kit`'s `SEC_CMD01`.

## 2.6.28

### Fixed

- **`--scan` now rejects paths outside the workspace** — `--scan` names the real
  directory the traversal walks (`Directory(scan)`: a relative value resolves
  against the current directory, an absolute value is used as-is), so either an
  absolute path like `/tmp` or a relative `../../sibling` could escape the
  workspace. Previously such a scan returned an empty result and exit `0`,
  masking that the tool was pointed at a location it must not walk. The new
  `validateScanPathWithinRoot` helper (`workspace_utils.dart`) canonicalises both
  the scan path and the execution root (resolving symlinks so a symlinked temp
  root is not confused with its real target) and requires the scan to equal or be
  contained within the root; both `ToolRunner` project-traversal paths now reject
  an out-of-root scan before scanning with a clear `Error: scan path is outside
  the workspace ...` message and a non-zero exit. Covered by new `workspace_utils`
  regression tests.

## 2.6.27

### Fixed

- **`--project` now rejects absolute paths outside the workspace** — a `--project`
  pattern is a filter resolved against the scanned tree (project id, project name,
  folder-name glob, or relative path), all of which are contained by construction.
  The one way to escape the workspace is an **absolute path** that resolves outside
  the execution root. Previously such a path silently matched nothing and the tool
  exited `0`, looking like a successful no-op while actually being pointed at a path
  it must never operate on. The new `validateProjectPathsWithinRoot` helper
  (`workspace_utils.dart`) checks every absolute `--project` pattern against the
  resolved execution/workspace root; the `ToolRunner` traversal paths now reject an
  out-of-root path before any scanning with a clear `Error: project path is outside
  the workspace ...` message and a non-zero exit. Covered by new `workspace_utils`
  regression tests.

## 2.6.26

### Fixed

- **`ztmp` scratch directory is no longer scanned for projects** — `ztmp` is the workspace's canonical gitignored scratch dir, but the recursive project scanner descended into it and discovered stale full-project copies (e.g. `ztmp/d4gen199`, `ztmp/refgen112`) left over from debugging. Those carry outdated dependency constraints, so `:pubupdate` and the build pipeline picked up versions far behind the published ones. `ztmp` is now in `kAlwaysSkipDirectories` and the repository-id lookup ignore set, and the **non-recursive** scan branch now honors `kAlwaysSkipDirectories` too (it previously only skipped dot- and `zom_`-prefixed dirs). Covered by a new `workspace_utils` regression test.

## 2.6.25

### Added

- **Shared end-of-run summary block for every `tom_build_base` tool** — `ToolResult.renderRunSummary()` produces a single, consistent errors/skips report so outcomes are easy to read after a long run, instead of each tool re-implementing its own footer. The block lists a `=== Skipped ===` section (deliberately skipped items) above either a `=== Errors ===` section naming every failed item with an `N error(s) in M project(s).` tally, or the clean `Done. No errors.` footer when nothing failed. It returns an empty string when no items were processed (e.g. `--version`/`--help`/single-shot commands), so callers can print it unconditionally without a spurious footer. New `ItemResult.skipped(...)` constructor + `ItemResult.skipped` flag distinguish a configured/conditional skip (a non-failing success that never affects the exit code) from real work; the runner preserves the flag when tagging results. Covered by regression tests `SUMM01`–`SUMM13`.

## 2.6.24

### Fixed

- **Non-ASCII tool/subprocess output now renders correctly on Windows** — added a UTF-8 console + process-output guard (`console_encoding.dart`). `ProcessRunner.run`/`runShell` and the shell executor now capture raw bytes and decode them as UTF-8 (`decodeProcessOutput`, tolerating malformed sequences) instead of relying on the host's ANSI code page, which previously turned UTF-8 diagnostics such as `dart compile`'s "für" into double-mojibake ("fÃƒÂ¼r"). `ToolRunner.run` calls `enableUtf8Console()` at startup, which switches the Windows console code pages to UTF-8 (`CP_UTF8`, the `chcp 65001` equivalent via kernel32) and routes the `stdout`/`stderr` sinks through UTF-8. No-op on non-Windows hosts and idempotent. Streaming decoders now tolerate malformed bytes so a single bad chunk no longer aborts the rest of the stream. Covered by regression tests `ENC01`–`ENC09`.

## 2.6.23

### Fixed

- **Per-command value options no longer shadowed by colliding global flags** — a command that declares its own value-bearing option (e.g. versioner's `--version <v>` override) now receives the value when invoked as `buildkit :versioner --version 9.9.9`, instead of the token being captured by the global `--version` print-version flag. A bare `--version` (no value) still prints the tool version. Covered by regression tests `BB-CLI-93`–`BB-CLI-95`.

## 2.6.22

### Fixed

- **`--help` no longer advertises macros/defines/pipelines in an ineligible context** — the runtime macro / persistent define help appendix is now gated on `_isMacroDefineFeatureEligible()` (a `<tool>_master.yaml` exists in the workspace), matching the gating already applied to the commands themselves. Previously the appendix was shown whenever the tool was `multiCommand`, even with no master yaml present, misleading users about unavailable features.
- **`--project <absolute path>` now matches the target project on every platform** — `FilterPipeline` project matching previously only recognised path patterns containing `/`, and never compared a folder's full path. A `--project` argument given as an absolute filesystem path (e.g. `versioner --project C:\repo\_build` on Windows, or any absolute POSIX path) therefore matched zero projects. Project/path matching is now separator-agnostic (`/` and `\` are equivalent) and absolute paths are compared against each folder's own path (case-insensitively on Windows). Covered by regression tests `BB-FLT-41`–`BB-FLT-44`.

## 2.6.21

### Fixed

- **Nested mode executes per-project logic** — `_runNestedMode` and `_runNestedCommand` now create a `CommandContext` from CWD and call `execute()` instead of the no-op `executeWithoutTraversal()`. This fixes nested tools (e.g., d4rtgen called via buildkit) silently doing nothing.

## 2.6.20

### Fixed

- **Cross-platform path display** — `CommandContext.relativePath` now always uses forward slashes, preventing backslash stripping by console markdown on Windows.

## 2.6.19

### Added

- **`ItemResult.commandName`** — Optional field to track which command produced each result (e.g., `'runner'`, `'compiler'`). Populated by `ToolRunner` when executing command chains.

### Changed

- **Compact tool output** — `ToolRunner` now always prints one-line-per-command status (`-> :cmd message`) instead of verbose multi-line output. Project headers (`>>> path`) are always shown.
- **Nested tool output buffering** — `NestedToolExecutor` buffers subprocess stdout/stderr and only displays on error, signal words, or `--verbose` mode.

## 2.6.18

### Changed

- **Project-name alias matching** — Project resolution and filtering now treat `pubspec.yaml` `name` as a first-class project-name alias alongside `tom_project.yaml` and `buildkit.yaml` metadata.
- **Workspace boundary markers** — `tom_workspace.yaml` is no longer used as a workspace boundary marker; workspace boundary detection now relies on `buildkit_master.yaml`.

## 2.6.14

### Added

- **`print` pipeline prefix** — Added a dedicated `print <message>` command prefix for pipelines to emit resolved messages without shell invocation.
- **Mklink executor API** — Added dcli-backed symlink execution support (`MkLinkExecutor`) for reusable cross-platform link creation in tool implementations.

### Changed

- **Pipeline help examples** — Updated built-in help topic examples to use `print` for message output instead of shell-based echo commands.

## 2.6.13

### Changed

- **Repository ID lookup source** — `RepositoryIdLookup` now reads `repository_id` and `name` from `tom_repository.yaml` files in the workspace instead of using a hardcoded ID map.
- **Module filter resolution** — `--modules` and `--skip-modules` resolution now uses workspace metadata (`tom_repository.yaml`) via execution-root-aware lookup.

### Added

- **Lookup cache controls** — Added `RepositoryIdLookup.clearCache()` for test/runtime cache invalidation when repository metadata changes.

## 2.6.12

### Fixed

- **Bootstrap environment bypass** — `TOM_BOOTSTRAP_ALLOW_MISSING_SETUP=1` environment variable now correctly bypasses `required-environment` checks in `ToolRunner.run()`. This allows `bootstrap_binaries.sh` to run the versioner step even when optional binaries (astgen, reflector) are not yet installed. The `:doctor` command always runs full checks regardless of the bypass.

## 2.6.6

### Fixed

- **FolderScanner recursive semantics** — The `recursive` flag now correctly controls recursion **inside project directories** only. Non-project (container) directories are always traversed to find projects, which is the fundamental purpose of scanning. Previously, `recursive: false` (the default) stopped all descent after the scan root, meaning nested projects inside container directories were never found.

### Documentation

- Corrected `FolderScanner.scan()` doc to explain that `recursive` controls descent into project folders (containing `pubspec.yaml`), not overall directory traversal.
- Corrected `CliArgs.toProjectTraversalInfo()` doc: hardcoded default is `recursive: false`, and clarified that non-project directories are always traversed regardless of the flag.

## 2.6.5

### Fixed

- **Pipeline nested workspace discovery** — `_discoverNestedWorkspaces` now skips `test/`, `build/`, `node_modules/`, and `example/` directories when searching for nested workspaces to delegate pipeline execution to. Previously, `buildkit_master.yaml` files inside test fixtures (e.g., `test/fixtures/`) were incorrectly treated as real nested workspaces, causing pipeline delegation failures.

## 2.6.4

### Fixed

- **Nature parsing in tool wiring** — `ToolDefinitionSerializer.fromYamlMap()` now correctly parses `works_with_natures` and `required_natures` fields from `--dump-definitions` YAML output. Previously, these fields were only serialized (via `toYaml()`) but not parsed when deserializing, causing nested tool commands to fail with "has no nature configuration" errors during wiring.

### Added

- **Private helpers** — Added `_stringToType()` to convert nature type names ("DartProjectFolder", "FsFolder", etc.) back to `Type` objects, and `_parseNaturesList()` to parse YAML lists to `Set<Type>`.

## 2.6.3

- **`versionString` support** — Added optional `versionString` field to `ToolDefinition` for custom version display format. When set, `--version` will output this string instead of the default "name version" format.

## 2.6.2

- **Build fixes** — Minor fixes for tool compilation.

## 2.6.1

- **Fix:** Added missing `WorkspaceScanner` export to both barrel files (`tom_build_base.dart` and `tom_build_base_v2.dart`)

## 2.6.0

### Breaking Changes

- **Removed V1 API** — The following V1 classes, functions, and files have been removed:
  - `ConfigLoader`, `LoadedConfig`, `PlaceholderDefinition`, `PlaceholderContext`, `resolvePlaceholders()` (config_loader.dart)
  - `ConfigMerger` (config_merger.dart)
  - `ProcessingResult` — V1 version removed (processing_result.dart); V2 `ToolResult`/`ItemResult` remains
  - `isPathContained()`, `validatePathContainment()` (path_utils.dart)
  - `isBuildYamlBuilderDefinition()`, `hasBuildYamlConsumerConfig()`, `isBuildYamlBuilderEnabled()`, `getBuildYamlBuilderOptions()` (build_yaml_utils.dart)
  - `showVersions()`, `ShowVersionsResult`, `ShowVersionsOptions`, `readPubspecVersion()` (show_versions.dart)
  - `bin/show_versions.dart` CLI tool
- **Unified barrel** — `tom_build_base.dart` now exports the full API (framework + utility classes). The `tom_build_base_v2.dart` barrel is still available for backwards compatibility.
- **Retained utility classes** — `TomBuildConfig`, `hasTomBuildConfig()`, `ProcessRunner`, `ToolLogger`, `yamlToMap()`, `yamlListToList()`, `toStringList()` remain available.

## 2.5.16

### Added

- **Comprehensive help topics** — Added `definesHelpTopic`, `macrosHelpTopic`, `pipelinesHelpTopic`, `wiringHelpTopic` as built-in help topics. All multiCommand tools automatically expose these via `help defines`, `help macros`, `help pipelines`, `help wiring`.
- **`--modes` in global help** — Added `--modes` to `commonOptions` so it appears in `--help` output for all tools.
- **`{TOOL}` placeholder in help topics** — `generateTopicHelp()` now replaces `{TOOL}` with the tool name in help topic content.
- **Placeholder resolution in pipeline shell/stdin** — `shell` and `stdin` pipeline commands now resolve standard `%{...}` placeholders (root, current-os, current-platform, etc.) before execution. `shell-scan` already had full placeholder support.

### Changed

- **Pipeline help** — Converted hardcoded pipeline help from `tool_runner.dart` to a proper `HelpTopic`. Updated documentation to use correct `%{...}` placeholder syntax.
- **Macro/define help routing** — `help defines` and `help macros` now show comprehensive topic documentation instead of brief command summaries.
- **Help appendix** — Global help appendix now lists all 5 help topics (defines, macros, pipelines, placeholders, wiring).

## 2.5.15

### Added

- **`cli_arg_parser.dart`** — Added `--modes` as a recognized global CLI flag. Accepts comma-separated mode names (e.g., `--modes DEV` or `--modes DEV,CI`). Parsed into `CliArgs.modes` as `List<String>`.
- **`tool_runner.dart`** — `@[name]` define placeholders are now resolved per-folder during traversal. Defines are loaded from `{tool}_master.yaml` (default + mode-specific sections based on `--modes`), then merged with per-project `buildkit.yaml` defines (project overrides master). Resolution happens after `%{name}` placeholder resolution and before executor execution.
- **`tool_runner.dart`** — Per-project `buildkit.yaml` define loading: project-level `buildkit.yaml` files can override master defines via `defines:` or `{tool}: defines:` sections, including mode-specific `{MODE}-defines:` sections.

## 2.5.14

### Fixed

- **`macro_expansion.dart`** — Missing positional arguments (`$1`–`$9`) in macros are now treated as empty strings instead of throwing `MacroExpansionException`. This allows macros like `@vc` to be invoked without arguments even when the macro value contains placeholders.

## 2.5.13

### Improved

- **`tool_runner.dart`** — When `:macro`, `:define`, `:defines`, `:undefine`, `:unmacro`, or `:macros` commands are used but `{tool}_master.yaml` cannot be found, a clear error message is shown explaining which file is missing and the detected workspace root. Previously these commands silently fell through to "Unknown command".
- **`tool_runner.dart`** — Help text for macro/define/pipeline commands is now shown even when the master yaml is missing, so users can understand how to set things up.

## 2.5.12

### Fixed

- **`tool_runner.dart`** — Macro expansion (`@macroName`) now actually works. The `expandMacros()` function from `macro_expansion.dart` was never called during `run()`, so `@macro` invocations were passed through unparsed. Expansion now happens before arg parsing, after loading persisted macros.

## 2.5.11

### Added

- **`tool_definition.dart`** — Added `versionString` property to `ToolDefinition` for custom `--version` output. When provided, this string (typically from versioner-generated code) is shown instead of the default "name vX.X.X" format.
- **`tool_runner.dart`** — `:define` and `:undefine` commands now support `-m MODE` or `--mode MODE` flag for mode-specific defines (e.g., `buildkit :define -m DEV DEBUG=true`).
- **`tool_runner.dart`** — `:defines` command now lists all defines including mode-specific ones (e.g., `DEV-defines:`, `CI-defines:`).
- **`tool_runner.dart`** — Macros now stored in `{tool}_master.yaml` under `macros:` section instead of separate `{tool}_macros.yaml` file.
- **`tool_runner.dart`** — Defines stored under `{tool}:` section in master.yaml with structure: `{tool}: defines:` for default and `{tool}: {MODE}-defines:` for mode-specific.

### Changed

- **`cli_arg_parser.dart`** — Extended special-case greedy argument handling to include `:undefine` command (all args after `:undefine` are treated as positional to allow `-m MODE name` syntax).

## 2.5.10

### Fixed

- **`tool_runner.dart`** — Runtime macros (`:macro`, `:macros`, `:unmacro`) now persist to `{workspace_root}/{tool_name}_macros.yaml`. Previously, macros defined in one `buildkit` invocation were lost in the next invocation because they were stored only in an in-memory map. The file is written on every `add`/`remove` and loaded lazily on the first macro operation of each invocation; it is deleted automatically when the last macro is removed.

## 2.5.9

### Fixed

- **`cli_arg_parser.dart`** — `:command` tokens appearing after a `:macro` or `:define` command are now treated as positional arguments (part of the macro value) rather than being dispatched as separate commands. Previously, `buildkit :macro vc=:v $1 :comp $2` would execute `:comp` immediately and store only `:v` as the macro value. Now the full token sequence is captured as the value.

## 2.5.6

### Fixed

- **`cli_arg_parser.dart`** — Global navigation/feature flags (`--dry-run`, `--verbose`, `-n`, `-v`, `--force`, `--list`, etc.) now route to global state regardless of whether they appear before or after a command name. Previously `buildkit :compiler --dry-run` was silently ignored; now it works identically to `buildkit --dry-run :compiler`.

## 2.5.5

### Added

- **`tool_runner.dart`** — Added required-environment validation support from `<tool>_master.yaml` (including `buildkit_master.yaml` fallback for `buildkit`), with checks for environment variables, folders, binaries, and caret-version constraints.
- **`tool_runner.dart`** — Added doctor-mode execution flow for tools: doctor requests now print requirement warnings/errors and return success/failure based on hard requirement violations.

### Fixed

- **`tool_runner.dart`** — Normalized doctor token detection so both `doctor` and `:doctor` forms are recognized consistently in positional and command argument paths.

## 2.5.4

### Fixed

- **`cli_arg_parser.dart`** — Fixed short option abbreviation collision when multiple commands share the same abbreviation (e.g. `-c` used by both `runner` and `execute`). `_shortToLong` now prioritizes the current command's options before falling through to all commands.

## 2.5.3

### Changed

- **`execute_placeholder.dart`** — Migrated placeholder syntax from `${...}` to `%{...}` to avoid shell variable expansion (`${}`) and YAML comment stripping (`#{}` after whitespace). All regex patterns, error messages, and help text updated.
- **`builtin_help_topics.dart`** — Updated all placeholder documentation to use `%{...}` syntax.

## 2.5.2

### Changed

- **`repository_id_lookup.dart`** — Removed `CRPT` (tom_module_crypto) and `COM` (tom_module_communication) repository IDs after module consolidation into tom_module_basics.

## 2.5.1

### Fixed

- **`builtin_help_topics.dart`** — Escaped `*` in placeholders help topic context reference table to prevent console_markdown from consuming it as italic markup.

## 2.5.0

### Added

- **`console_markdown_zone.dart`** — Central console_markdown integration via Dart zones. Provides `runWithConsoleMarkdown()` (async) and `runWithConsoleMarkdownSync()` to wrap CLI tool execution in a zone that renders markdown syntax (`**bold**`, `<cyan>text</cyan>`, etc.) to ANSI escape codes.
- **`console_markdown_zone.dart`** — `ConsoleMarkdownSink` wrapper class for `StringSink` that applies `.toConsole()` rendering to all writes, enabling markdown rendering on `stdout`/`stderr` sinks.
- **`console_markdown_zone.dart`** — `isConsoleMarkdownActive` getter and `kConsoleMarkdownZoneKey` zone key for double-processing detection. Prevents nested zones (e.g. when tom_d4rt_dcli already wraps output).
- **`tool_runner.dart`** — `ToolRunner` now automatically wraps its output sink with `ConsoleMarkdownSink` when running inside a console_markdown zone, so all `output.writeln()` calls render markdown.
- **`pubspec.yaml`** — Added `console_markdown: ^0.0.3` dependency.

## 2.4.0

### Added

- **`execute_placeholder.dart`** — `resolveCommand()` now accepts `skipUnknown` parameter. When true, unrecognized placeholders are left as-is instead of throwing, enabling multi-phase resolution (e.g., general placeholders first, then compiler-specific ones).
- **`execute_placeholder.dart`** — Added `ExecutePlaceholderContext.fromCommandContext()` factory for easy creation from traversal's `CommandContext`.
- **`cli_arg_parser.dart`** — Added `CliArgs.withResolvedStrings()` method to create a copy with placeholders resolved in positional args, extra options, and per-command options.
- **`tool_runner.dart`** — ToolRunner now automatically resolves general placeholders (`${folder}`, `${dart.name}`, etc.) in all CLI args per folder during traversal, giving universal placeholder support to all commands.
- **`tom_build_base_v2.dart`** — Exported `execute_placeholder.dart` from the v2 barrel.

## 2.3.0

### Added

- **`help_topic.dart`** — New `HelpTopic` class for named help sections (topic content, summary, name).
- **`builtin_help_topics.dart`** — Built-in `placeholdersHelpTopic` with comprehensive placeholder documentation.
- **`tool_definition.dart`** — Added `helpTopics` field and `findHelpTopic()` method.
- **`help_generator.dart`** — Added `generateTopicHelp()` and "Help Topics" section in tool help.
- **`special_commands.dart`** — Help topic lookup in `handleSpecialCommands()` and `generatePlainToolHelp()`.
- **`tool_runner.dart`** — Help topic lookup before "Unknown command" error.

## 2.2.0

### Added

- **`filter_pipeline.dart`** — Added `_matchesRelativePath()` and `_isPathPattern()` for path-based pattern matching in `--exclude-projects` and `--project` filters. Patterns containing `/` (e.g., `core/tom_core_kernel`) are now matched against relative paths using glob matching, enabling directory-scoped project exclusion.
- **`filter_pipeline.dart`** — Updated `matchesProjectPattern()` to accept optional `executionRoot` parameter for path-based matching.
- **`tool_runner.dart`** — `ToolRunner.run()` now handles bare `version` as a positional arg (in addition to `--version`/`-V`), consistent with `handleSpecialCommands`.
- **`help_generator.dart`** — `generateCommandHelp()` now includes a "Common Options" section showing `--help`, `--verbose`, and `--dry-run`.
- **`tool_runner.dart`** — Per-command `matchesProjectPattern()` calls now pass `executionRoot` for path-based pattern support.

## 2.1.0

### Added

- **`navigation_bridge.dart`** — Re-introduces `WorkspaceNavigationArgs`, `addNavigationOptions()`, `preprocessRootFlag()`, `parseNavigationArgs()`, `resolveExecutionRoot()`, `isVersionCommand()`, `isHelpCommand()` as v2-clean code (dart:io only, no DCli dependency). These bridge the `package:args` ArgParser to the v2 traversal system for tools that use `ArgParser` for global option parsing.
- Exported from both `tom_build_base.dart` and `tom_build_base_v2.dart` barrels.

## 2.0.0

### Breaking Changes — V1 Navigation System Removed

Deleted the entire v1 project navigation/discovery system:

- **`workspace_mode.dart`** — `WorkspaceNavigationArgs`, `ExecutionMode`, `addNavigationOptions()`, `parseNavigationArgs()`, `preprocessRootFlag()`, `resolveExecutionRoot()`, and related helpers are removed.
- **`project_discovery.dart`** — `ProjectDiscovery` class (including `scanForProjects()`, `resolveProjectPatterns()`, `hasSkipFile()`, `getSkipFileName()`, `applyModulesFilter()`, `findGitRepositories()`, `filterByModules()`, `resolveModulePaths()`) is removed.
- **`project_navigator.dart`** — `ProjectNavigator`, `NavigationConfig`, `NavigationResult`, `NavigationDefaults` are removed.
- **`project_scanner.dart`** — `ProjectScanner` class is removed.

### Migration

All these APIs have v2 replacements in `tom_build_base_v2.dart`:

| Removed V1 API | V2 Replacement |
| --- | --- |
| `WorkspaceNavigationArgs` | `CliArgs` (from `cli_arg_parser.dart`) |
| `addNavigationOptions` / `parseNavigationArgs` | `CliArgParser` + `OptionDefinition` |
| `ProjectDiscovery.scanForProjects` | `FolderScanner` + `BuildBase.traverse` |
| `ProjectNavigator.navigate` | `BuildBase.traverse` |
| `ProjectScanner` | `FolderScanner` |
| `ProjectDiscovery.hasSkipFile` | `FolderScanner` skip logic |
| `ProjectDiscovery.applyModulesFilter` | `FilterPipeline` module filtering |

### Preserved APIs

- **`findWorkspaceRoot()`** — Moved to `workspace_utils.dart` (exported from both barrels). Same API, now uses `dart:io` instead of DCli.
- **`kBuildkitMasterYaml`**, **`kTomWorkspaceYaml`**, **`kTomCodeWorkspace`**, **`kBuildkitSkipYaml`** — Constants moved to `workspace_utils.dart`.
- **`isWorkspaceBoundary()`** — Moved to `workspace_utils.dart`.
- All shared utility files (`build_config.dart`, `config_loader.dart`, `config_merger.dart`, `tool_logging.dart`, `path_utils.dart`, `processing_result.dart`, `yaml_utils.dart`, `build_yaml_utils.dart`, `show_versions.dart`) are unchanged.

### Internal

- `show_versions.dart` — Migrated from `ProjectDiscovery`/`ProjectScanner` to inline directory scanning with `dart:io` and `glob`.
- Removed v1-specific tests (10 tests removed; 547 remaining tests pass).

## 1.15.0

### Breaking Changes

- **Renamed `--all` / `-a` to `--no-skip`** — The global CLI option that ignores skip markers (`tom_skip.yaml`, `*_skip.yaml`) has been renamed from `--all` / `-a` to `--no-skip` (no abbreviation). This resolves conflicts with per-command `-a/--all` options in buildkit tools (dependencies, publisher, gitcommit, gitbranch).

### Features

- **`--no-skip` flag in v1 system** — Added `noSkip` field to `WorkspaceNavigationArgs`, wired through `addNavigationOptions()`, `parseNavigationArgs()`, `ProjectDiscovery.scanForProjects()`, and `ProjectNavigator`. Both v1 (buildkit ArgParser) and v2 (CliArgs) systems now support `--no-skip`.

- **`--no-skip` in `projectTraversalOptions`** — Added to the standard v2 option definitions for consistent help output.

## 1.14.0

### Features

- **`AnchorWalker` class** — New utility for walking up the directory tree to find workspace/repository root "anchor" directories. Anchors are identified by `.git` (directory or file), `tom_workspace.yaml`, or `buildkit_master.yaml` markers. Enables reusable upward-search logic for tools like `goto`.

## 1.13.0

### Features

- **`--all` / `-a` flag** — New CLI option to traverse into folders that would normally be skipped (subworkspaces, `tom_skip.yaml`, `<tool>_skip.yaml`). Skip messages still print but traversal continues. *(Renamed to `--no-skip` in 1.15.0)*

- **Skip messages to stderr** — FolderScanner now always prints skip messages to stderr when encountering workspace boundaries or skip marker files: "Skipping subworkspace: \<folder\>", "Skipping - tom_skip.yaml found: \<folder\>", "Skipping - \<tool\>_skip.yaml found: \<folder\>".

### Bug Fixes

- **`allGlobalOptions` dedup precedence** — Fixed option deduplication to use first-wins (`putIfAbsent`) instead of last-wins. User-defined `globalOptions` now correctly take precedence over `commonOptions` defaults.

### Code Quality

- Fixed `unnecessary_brace_in_string_interps` lint issues in `completion_generator.dart`.
- Fixed `curly_braces_in_flow_control_structures` lint issues in `nature_detector.dart`.

## 1.12.0

### Features

- **`BuildkitFolder.projectName`** — BuildkitFolder nature now reads the `name` field from `buildkit.yaml`, enabling project name matching for buildkit-configured projects.

- **`--project` ID and name matching** — FilterPipeline now matches `--project` values against project IDs and names from both `tom_project.yaml` and `buildkit.yaml`:
  - `TomBuildFolder`: matches `project_id` and `short-id` fields
  - `BuildkitFolder`: matches `id` and `name` fields
  - Case-insensitive matching

- **`handleSpecialCommands()`** — New utility function for tools to handle `help` and `version` commands consistently without custom parsing.

- **`BuildOrderComputer`** — Topological sort (Kahn's algorithm) moved from tom_build_kit to tom_build_base. Available for any tool that needs dependency-ordered traversal.

### Breaking Changes

- **Nature filtering is now mandatory** — `BuildBase.traverse()` throws `ArgumentError` if neither `requiredNatures` nor `worksWithNatures` is configured. Previously, `null` `requiredNatures` silently visited all folders. Tools that want all folders must now set `requiredNatures: {FsFolder}` or `worksWithNatures: {FsFolder}` explicitly.

- **ToolRunner validates nature config** — `ToolRunner._runWithTraversal()` returns `ToolResult.failure` with an error message before traversal starts if no nature configuration is present on the command.

### Bug Fixes

- **Nature detection before filter application** — Fixed `BuildBase.traverse()` to detect folder natures before applying project filters. Previously, `applyProjectFilters()` was called before `detectNatures()`, causing ID/name-based `--project` matching to always fail.

- **`tom_project.yaml` field name** — `NatureDetector._createTomProjectNature()` now reads `project_id` (underscore) in addition to `short-id` (hyphen) from `tom_project.yaml`.

### Internal

- **ToolLogger / ProcessRunner** — Central logging infrastructure with `--verbose` support for consistent tool output.

---

## 1.11.0

### Features

- **Command prefix matching** — `findCommand()` now supports unambiguous command prefixes.
  - `:vers` matches `:versioner` if no other command starts with "vers"
  - `:co` is ambiguous if both `:compiler` and `:config` exist, returns null
  - Exact matches (name or alias) always take priority over prefix matches
  - `findCommandsWithPrefix()` returns all commands matching a prefix (for error messages)

- **Improved error messages** — When a prefix is ambiguous, tool shows all matching commands.

---

## 1.10.0

### Features

- **ExecutePlaceholderResolver** — New placeholder resolution system for execute commands.
  - Path placeholders: `${root}`, `${folder}`, `${folder.name}`, `${folder.relative}`
  - Platform placeholders: `${current-os}`, `${current-arch}`, `${current-platform}`
  - Nature existence (boolean): `${dart.exists}`, `${flutter.exists}`, `${git.exists}`, etc.
  - Nature attributes: `${dart.name}`, `${dart.version}`, `${git.branch}`, etc.
  - Ternary syntax: `${condition?(true-value):(false-value)}` for boolean placeholders
  - `checkCondition()` for filtering based on boolean placeholders

- **ExecutePlaceholderContext** — Context class holding folder, root, and natures for resolution.

- **UnresolvedPlaceholderException** — Exception thrown when placeholder cannot be resolved.

---

## 1.9.0

### Breaking Changes

- **Default traversal behavior changed**:
  - Default is now `--scan . -R --not-recursive` (workspace mode, single directory)
  - Previously defaulted to current directory without workspace root detection
  - Use `-r` flag to explicitly enable recursive traversal

### Features

- **Traversal cascade**: CLI options > buildkit_master.yaml navigation > hardcoded defaults
- **Explicit CLI tracking**: `scanExplicitlySet` and `recursiveExplicitlySet` fields in CliArgs
- **TraversalDefaults class**: Loads navigation defaults from buildkit_master.yaml
- **Git mode validation**: `toGitTraversalInfo()` now returns null if git mode not specified
- **WorkspaceScanner**: Unified scanning API with FolderScanner + NatureDetector
- **Top repository navigation** (`-T, --top-repo`): Traverse up to find topmost git repo
- **DartProjectFolder.isPublishable**: Check if package can be published to pub.dev

### Classes Modified

- `CliArgs` — Added `scanExplicitlySet`, `recursiveExplicitlySet` fields
- `TraversalDefaults` — New class for config defaults with `fromMap()` factory
- `ToolRunner._runWithTraversal()` — Loads defaults, applies cascade, validates git mode
- `_ParseState` — Tracks explicit CLI options

---

## 1.11.0 (second entry)

### Features

- **WorkspaceScanner** — Unified scanning API combining FolderScanner + NatureDetector.
  - `scan()` returns `ScanResults` with type-safe `byNature<T>()` filtering.
  - `findGitRepos()`, `findDartProjects()`, `findPublishable()` — Nature-based queries.
  - `findGitRepoPaths()`, `findDartProjectPaths()`, `findPublishablePaths()` — Path convenience methods.
  - `FolderContext` provides folder + natures together with `hasNature<T>()`, `getNature<T>()`.

- **DartProjectFolder.isPublishable** — New getter to check if package can be published to pub.dev.

### Exports

- V2 traversal API now exported from main barrel: `WorkspaceScanner`, `GitFolder`, `DartProjectFolder`, etc.

---

## 1.10.0 (second entry)

### Features

- **Top repository navigation** (`-T, --top-repo`) — New git traversal option.
  - Traverses UP the directory tree to find the topmost (outermost) git repository.
  - Uses that repository as the root for subsequent traversal.
  - Can be combined with `-i` (inner-first-git) or `-o` (outer-first-git).
  - Added `GitRepoFinder.findTopRepo()` method for upward git repo discovery.
  - Example: `buildkit -T -i :compile` — finds top repo, then processes inner repos first.

### Classes Modified

- `CliArgs` — Added `topRepo` field.
- `WorkspaceNavigationArgs` — Added `topRepo` field and updated execution mode detection.
- `GitRepoFinder` — Added `findTopRepo(String startPath)` method.
- `ProjectNavigator` — Integrated `topRepo` option in navigation.
- `CliArgParser` — Added parsing for `-T` and `--top-repo` flags.
- `OptionDefinition` — Added `top-repo` to `gitTraversalOptions`.

---

## 1.9.0 (second entry)

### Features

- **DCli integration** — Refactored file operations to use DCli library for improved code readability.
  - `File(path).existsSync()` → `exists(path)`
  - `File(path).readAsStringSync()` → `read(path).toParagraph()`
  - `Directory(path).listSync()` → `find('*', types: [Find.directory])`
  - Improved directory filtering with DCli's `find()` type filtering.

### Dependencies

- Added `dcli` package as dependency for file and directory operations.

### Files Refactored

- `build_config.dart` — Config file loading
- `build_yaml_utils.dart` — Build.yaml utilities
- `config_loader.dart` — Configuration loading with placeholders
- `project_discovery.dart` — Project discovery and scanning
- `project_scanner.dart` — Project validation and scanning
- `show_versions.dart` — Version display functionality
- `workspace_mode.dart` — Workspace navigation utilities

---

## 1.8.0

### Features

- **`ConfigLoader` class** — New unified configuration loader with mode processing and placeholder resolution.
  - Loads `{basename}_master.yaml` (workspace) and `{basename}.yaml` (project) configuration files.
  - Processes mode-prefixed keys (e.g., `DEV-target`, `CI-enabled`) with merging behavior.
  - Resolves `@[...]` define placeholders from the `defines:` section.
  - Resolves `@{...}` tool placeholders (project-path, project-name, workspace-root, etc.).
  - Custom tool placeholders via `PlaceholderDefinition`.

- **Mode system** — Workspace-wide configuration dimensions.
  - `--modes` CLI option to override active modes (e.g., `--modes=DEV,CI`).
  - Mode sources: CLI option (highest) → `tom_workspace.yaml` default.
  - UPPERCASE mode prefixes merge in order, later modes override earlier.

- **Skip file system** — Directory-level skip markers.
  - `tom_skip.yaml` — Skips directory for ALL tools.
  - `{basename}_skip.yaml` — Skips directory for specific tool only.
  - Skip reason readable from YAML `reason:` field.

- **`resolvePlaceholders()` function** — Standalone placeholder resolution utility.
  - Supports `@[...]` defines, `@{...}` tool placeholders.
  - Environment variable resolution with `$VAR` and `$[VAR]` syntax.
  - Recursive resolution (max depth 10).

### API Changes

- New `config_loader.dart` exported from `tom_build_base.dart`.
- `WorkspaceNavigationArgs.modes` — New field for active modes.
- `addNavigationOptions()` registers `--modes` option.
- `parseNavigationArgs()` parses modes as comma-separated, uppercased values.
- `ProjectNavigator` accepts optional `toolBasename` parameter for tool-specific skip files.
- `ProjectDiscovery.hasSkipFile(basename)` — Updated signature with basename parameter.
- `ProjectDiscovery.getSkipFileName(basename)` — Returns tool-specific skip filename.
- `ProjectDiscovery.globalSkipFileName` — Constant for `tom_skip.yaml`.
- **v2 `FolderScanner`** — Now supports tool-specific skip files:
  - Constructor accepts `toolBasename` parameter (defaults to 'buildkit').
  - Checks for `tom_skip.yaml` (global skip for all tools).
  - Checks for `{toolBasename}_skip.yaml` (tool-specific skip).
  - New `skipFilename` getter returns tool-specific skip filename.
  - New `kTomSkipYaml` constant exported.

## 1.7.1

- Changelog update for 1.7.0 features.

## 1.7.0

### Features

- **`ProjectNavigator` class** — New unified project navigation and discovery class that can be shared across CLI tools. Supports all navigation modes: project patterns, directory scanning, git-based traversal.
- **`NavigationConfig` class** — Configurable opt-in/opt-out for navigation features (path exclude, name exclude, modules filter, skip files, master config defaults, build order, git traversal).
- **`NavigationDefaults` class** — Navigation defaults loaded from master config.
- **`NavigationResult` class** — Result container with discovered paths and metadata.
- **Build order sorting** — `ProjectNavigator.sortByBuildOrder()` uses Kahn's algorithm for dependency-based topological sorting.
- **Git repository discovery** — `ProjectNavigator.findGitRepositories()` recursively scans for `.git` folders.
- **Static filter methods** — `filterByPath()`, `filterByName()`, `filterSkippedProjects()`, `hasSkipFile()`.
- **Master config loading** — `loadNavigationDefaults()` and `loadMasterExcludeProjects()` static methods.

### API Changes

- New `project_navigator.dart` exported from `tom_build_base.dart`.
- `kBuildkitSkipYaml` constant now exported from `workspace_mode.dart`.
- `toStringList()` utility added to `yaml_utils.dart`.

## 1.6.0

### Features

- **`--no-recursive` support** — The `--recursive` flag is now negatable. Pass `--no-recursive` to suppress recursion when applied via `buildkit.yaml` or parent directories.
- **`--no-build-order` support** — The `--build-order` flag is now negatable. Pass `--no-build-order` to skip dependency-based sorting.
- **`recursiveExplicitlySet` field** — `WorkspaceNavigationArgs` now tracks whether the `-r, --recursive` flag was explicitly set by the user, allowing downstream tools to distinguish between defaulted and explicit values.

### API Changes

- `WorkspaceNavigationArgs.recursiveExplicitlySet` — New boolean field indicating explicit user setting.
- `parseNavigationArgs()` now uses `wasParsed('recursive')` to detect explicit usage.
- `withDefaults()` and `withProjectModeDefaults()` respect explicit settings and don't override them.

## 1.5.0

### Features

- **`--modules` / `-m` navigation option** — New include filter to limit project discovery to specific git modules (repositories). Comma-separated list of module names (e.g., `--modules tom_module_d4rt,tom_module_basics`). Use "root" or "tom" to reference the main repository.
- **`ProjectDiscovery.findGitRepositories()`** — Static method to discover all git repositories in a workspace.
- **`ProjectDiscovery.resolveModulePaths()`** — Resolve module names to absolute paths.
- **`ProjectDiscovery.filterByModules()`** — Filter project list to only those within specified modules.
- **`ProjectDiscovery.applyModulesFilter()`** — Convenience method combining resolution and filtering.

### API Changes

- `WorkspaceNavigationArgs` now includes a `modules` field (`List<String>`).
- `addNavigationOptions()` registers the `-m, --modules` option.
- `parseNavigationArgs()` parses the modules option as comma-separated values.
- Help text updated with modules documentation.

## 1.3.2

### Internal

- **Config filename standardization** — Updated all code references from `tom_build.yaml` to `buildkit.yaml`. The `TomBuildConfig.projectFilename` constant was already correct; this release ensures `hasTomBuildConfig()` and `ProjectDiscovery.getProjectRecursiveSetting()` use the constant instead of hardcoded strings.

## 1.3.0

### Features

- **`yamlToMap()` utility** — Public function to recursively convert `YamlMap` to plain `Map<String, dynamic>`. Eliminates private YAML-to-Map conversion duplicated across build tools.
- **`yamlListToList()` utility** — Companion function to recursively convert `YamlList` to plain `List<dynamic>`.

### Internal

- Replaced private `_convertYamlToMap` in `build_config.dart` and `_yamlToMap`/`_yamlListToList` in `build_yaml_utils.dart` with the shared public utilities.

## 1.2.0

### Features

- **`show_versions` CLI tool** — New executable in `bin/show_versions.dart`. Run via `dart run tom_build_base:show_versions [workspace-path]` or install globally with `dart pub global activate tom_build_base`.
- **`showVersions()` library function** — Importable API in `lib/src/show_versions.dart` that discovers projects and reads their pubspec versions. Returns a structured `ShowVersionsResult`.
- **`readPubspecVersion()` helper** — Reusable function to read the `version:` field from any project's `pubspec.yaml`.

### Improvements

- Example file now delegates to the library function instead of reimplementing the logic.

## 1.1.0

### Improvements

- **Comprehensive example** — Rewrote the example as a `show_versions` CLI tool that exercises every library feature: config loading & merging, project scanning & discovery, build.yaml utilities, path validation, and result tracking.
- **Updated user guide** — Complete rewrite of `doc/build_base_user_guide.md` with accurate API signatures, `ConfigMerger` documentation, `ProjectDiscovery` section, and an API quick-reference table.
- **Updated README** — Refreshed usage examples to cover `ConfigMerger`, `ProjectDiscovery`, and all `build.yaml` utility functions.

## 1.0.0

### Features

- **TomBuildConfig**: Unified configuration loading from `tom_build.yaml` files with support for project paths, glob patterns, scan directories, recursive traversal, exclusion patterns, and tool-specific options.
- **ProjectScanner**: Directory traversal with configurable project validation. Finds subprojects, scans directories recursively, supports glob-based project matching, and applies exclusion patterns.
- **ProjectDiscovery**: Advanced project discovery with proper scan vs recursive semantics. Scans until it hits a project boundary; recursive mode also looks inside found projects for nested projects. Supports comma-separated glob patterns with brace group handling.
- **build.yaml utilities**: Detect builder definitions (`isBuildYamlBuilderDefinition`) vs consumer configurations (`hasBuildYamlConsumerConfig`) — so CLI tools can skip packages that define builders and only process consumer packages.
- **Path utilities**: Path containment validation (`isPathContained`) and multi-path validation (`validatePathContainment`) for security.
- **ProcessingResult**: Simple success/failure/file-count tracking for batch operations.
- **Multi-project support**: `--project` option accepts comma-separated lists and glob patterns (e.g., `tom_*`, `xternal/tom_module_*/*`).
- **`--list` flag support**: Tools can list discovered projects without processing.
