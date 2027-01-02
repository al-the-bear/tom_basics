# Tom Agent Kit — agentkit User Guide

agentkit is the Tom AI command line. It has every buildkit command — their reference is buildkit's
[user guide](../../tom_build_kit/doc/buildkit_user_guide.md), read with `agentkit` for `buildkit` — and the commands that
need the workspace, fleet or project object models (tom_aibuild_base's WSOM, FOM and POM, and its check engine), which
moved out of buildkit (decision BP-5): the workspace checks, the model, the Markdown links, diskcare, the ws commands,
the fleet skills and the `_ai` merge drivers. Each kept the name, options and output it had in buildkit. This guide is
their reference.

## Table of Contents

- [Check Command](#check-command)
- [Model Command](#model-command)
- [Markdown Links Commands](#markdown-links-commands)
- [Diskcare Command](#diskcare-command)
- [Setting Up a New Host: `:ws-install`](#setting-up-a-new-host-ws-install)
- [Workspace Commands: `:ws-*`](#workspace-commands-ws-)
  - [The Report](#the-report)
- [Fleet Skill Commands: `:skill-*`](#fleet-skill-commands-skill-)
  - [The Release Binaries](#the-release-binaries)
- [The Merge Drivers](#the-merge-drivers)

---

## Check Command

The `check` command runs the rules of the workspace tooling (tom_aibuild_base, `doc/check_runner.md`) over the workspace
folder: one item per rule and scope; the items of one project (or repository) run as one batch on its snapshot, the
batches spread over worker isolates (`--jobs`); workspace rules run once. `config.schemas-fresh` holds the committed
JSON schemas of the build files and of the model's JSON to what `:config-schemas` writes; the shared validations every
project gets are:

| Rule | Run class | What it checks | Settings (`checks: settings: <rule>:`) |
| --- | --- | --- | --- |
| `dart.analyze` | project | every Dart package analyses without an error or a warning: one `dart analyze` per package, its findings at their file and line; a package without `dart pub get` is `dart.analyze.not-resolved` | `infos: true` reports infos too |
| `dart.format` | project | the Dart files changed against HEAD are formatted (`dart format` would not change them); never a whole package, never writing; generated kinds left out | `exclude:` globs (default `**.g.dart`, `**.b.dart`, `**.freezed.dart`, `**.mocks.dart`, `**.gr.dart`, `**.reflection.dart`, `**.versioner.dart`) |
| `markdown.lint` | workspace | the Markdown files changed against HEAD pass markdownlint with the workspace folder's `.markdownlint-cli2.yaml`: one markdownlint-cli2 call per run | `version:` (`0.25.0`), `executable:` (workspace only) |
| `generated.fresh` | project | in a `d4rt` or `reflection` package the generated files are what the generator writes now, compared by content (`d4rtgen --dry-run`, `reflectiongenerator --check`, and the package's own `generators`, each run with a scratch folder for its outputs); nothing is written | `d4rtgen:`, `reflectiongenerator:`, `flutterRoot:` (workspace); `generators:` (project: `{script` or `command, outputs, workingDirectory}`) |
| `links.dead`, `links.absolute`, `links.guideline`, `links.reference`, `links.anchor` | repository | a repository's tracked Markdown: relative links that open nothing, links starting with `/`, links from outside a guidelines folder into one, bracketed code spans with no definition, and fragments no heading or id of the target defines | `exclude:` globs (default the test fixtures) |
| `dartdoc.references` | project | a Dart package's doc comments: `package:` URIs naming no library of a package in its resolution, bracketed private names that exist nowhere in their library; `doc-ref: ok — <reason>` exempts a block | — |
| `dartdoc.vanished-names` | repository | the doc comments of a repository's Dart packages: bracketed public names and past-framed backticked names that appear nowhere in the repository's code or the packages' dependencies | `ownPrefixes:` (default `[Tom]`) |
| `locks.tracked` | project | an application package (a tracked `bin/*.dart`, or a Flutter app) tracks its `pubspec.lock`; a library keeps it ignored | — |
| `docs.config-reference` | project | R-CFG: a Tom library package's configuration reference (`doc/configuration.md`) names every environment variable and setting key its code reads, and every variable it lists is read somewhere; an application once its settings name its reference | `reference:`, `roots:`, `envPrefixes:`, `keySources:`, `ignore:` (every level) |
| `docs.api-names` | project | R-API: the `Tom*` names and members a package's documents (and configured specifications) give exist in the workspace's code — also with type arguments or arguments, and a family by its prefix; with `members:` a member belongs to its type or a supertype, and a member table's rows to the types its lead-in and heading name; with `existence:` no existence table denies a declared type; vocabulary tables match a Dart enum or a JSON list; never cached | `documents:` (files, folders, a `*` in the last segment), `code:`, `ownPrefixes:`, `calls:`, `members:`, `existence:`, `history:`, `vocabularies:` (every level) |
| `docs.api-summary` | project | R-API: a package's `doc/api/` names its public API and nothing else (`:apisummary`'s check: `.missing`, `.stale`); with `modules:` the conventions of a reference organised by module — one summary per module, the index, full `Source:` lists, every type, function, enum and member named — repaired by `--fix` | `alsoFrom:` (packages re-exported and documented as the package's own), `modules:` (`{layer, topLevel?}`) (every level) |
| `docs.api-signatures` | project | R-API: every signature a summary quotes in a ```` ```dart ```` fence agrees with the analyzer's element model of the package — the member, `const` / `factory` / `static`, return and parameter types, kinds and defaults, a class header's modifiers; needs the package resolved (`dart pub get`) | — |
| `docs.overview-types` | project | R-API: a module document's Overview table names every public type the package exports from its module, and no `Tom` type the workspace lacks | `prefixes:` (every level) |
| `docs.class-inventory` | project | R-API: a marked region `<!-- class-inventory: <package>/<dir> extends <Base> -->` lists every class of the folder extending the base, nothing of its vocabulary that does not exist, and is closed | `documents:` (every level) |
| `docs.test-inventory` | project | R-API: a registered document lists exactly its folder's test files; a counting summary mirrors its kinds and the folder's total | `inventories:`, `counts:` (every level; off without them) |
| `docs.kinds` | project | R-API: a `Kind` column names each declaration's kind as Dart declares it (`abstract interface class`, `const String`, `function`), not a role word | `documents:`, `exclude:`, `repositories:` (every level) |
| `docs.module-dependencies` | project | R-API: a module document's `Dependency \| Kind \| Imported by \| For` table is the module's imports, both ways, with each row's importing files | `modules:` (`{root, document}`; every level; off without it) |
| `docs.dependencies` | project | R-API: a package document's Dependencies section names every entry of its pubspec's `dependencies` and `dev_dependencies` | `documents:` (every level; off without it) |
| `docs.dart-blocks` | project | R-API: every ` ```dart ` fence of a package's documents analyzed in a generated scratch package — it parses, its framework names resolve; fences marked `complete`, `intended` or `quote` held to their claim; never cached | `enabled:` (default false), `exclude:` (every level) |
| `docs.dart-samples` | project | R-API: a constructor call in a document's ` ```dart ` fence matches the declared constructor — positional or named, arity, a quoted signature's kind, `const` | `documents:` (every level) |
| `docs.error-keys` | project | R-API: every error key a package raises is named by a test; Error keys sections and module guides name exactly the keys their module raises | `documents:`, `modules:`, `alsoFrom:`, `testedBy:`, `untested:` (every level) |
| `docs.attributions` | project | R-API: prose naming a source file names only types that file declares | `documents:` (every level) |
| `docs.section-refs` | repository | a `§ n` reference names a document a reader can open and a section it has; a rule heading `## [file.md § n] …` of an instruction or guideline file names a file the guideline reader finds and a section it has; never cached | `namedDocuments:`, `standards:`, `exclude:`, `headingFiles:`, `workspaceFolder:`, `documentIndex:`, `crossRepository:` and more (workspace, repository) |
| `docs.source-paths` | repository | a `**Source:**` pointer names a path that exists; a `lib/src/<dir>/` claim names a directory that exists or a removal record names; never cached | `roots:`, `removalRecords:`, `directoryClaims:`, `exclude:` |
| `docs.line-citations` | project | a Dart comment, an SVG figure or a navigating document names a thing, not a line number (`file.ext:42`, `line 42`) | `enabled:` (default false), `guides:`, `documentNames:`, `docFolders:`, `exclude:`, `vocabulary:`, `extensions:` |
| `docs.toc` | repository | a table of contents lists every section of its level, nothing stale, in the document's order | `headings:`, `exclude:` |
| `files.svg-wellformed` | repository | every SVG is well-formed XML | `files:`, `exclude:` |
| `docs.readme-status` | project | a README's `## Status` states the pubspec's version and no test count | `enabled:` (default false), `readme:`, `heading:`, `testCount:`, `required:` |
| `pubspec.boilerplate` | project | no generator placeholder description and no `flutter create` / `dart create` tutorial commentary in the pubspec | `enabled:` (default false), `requireDescription:`, `placeholders:`, `commentary:` |
| `dartdoc.build` | project | `dart doc` builds without a warning or error and every link of the rendered prose lands in a package the writer depends on; never cached | `enabled:` (default false), `links:`, `allow:` |
| `generated.analyze` | project | the generated files the analysis options exclude (`*.reflection.dart`, `*.reflection_segment.dart`) are analyzed by name, a name that no longer resolves reported | `files:`, `severities:` |
| `dart.compiles` | project | `dart analyze` of `lib` and `test` reports no error, the verdict agreeing with what was read; never cached | `enabled:` (default false), `paths:`, `dart:` |
| `dart.shipped-imports` | project | a published package's shipped files (tracked, not `.pubignore`d) import nothing outside the package | `exclude:` |
| `dart.downstream` | workspace | the configured consumers of the workspace resolve and analyze against it as it is; never cached | `consumers:`, `pubGet:`, `infos:`, `generated:` (workspace) |
| `docs.figures` | repository | R-FIG: the number after a `<!-- figure: <query> -->` marker in a tracked document is the count of the query's items (`files`, `dirs`, `matches`, `captures`, `distinct`, `todos`, `rows`, `among`, `sum`); never cached | `exclude:` |
| `docs.index` | repository | R-IDX: the region between `<!-- index: <query> -->` and `<!-- /index -->` lists the query's items, no more, no fewer (`column`, `multiset`, `words`, `contains`); never cached | `exclude:` |
| `docs.prerequisites` | repository | R-PRE: an instruction that sets a secret-named variable names one a `prerequisites.yaml` offers; configured instruction rules say what must stand around it | `instructions:`, `exclude:` |
| `docs.as-is` | project | a package's shipped text (`lib/`, `doc/`, `README.md`) names no work item (quest todo ids, ALL-CAPS and hyphenated plan ids, `Todo 9`) and narrates no history (`used to`, `as before`, `formerly`); packages of `code` and `workspace` repositories | `roots:`, `exclude:`, `knownStems:`, `knownCaps:`, `extraStems:`, `extraCaps:` (every level) |
| `docs.no-ai-citations` | project | a package's shipped text cites no `_ai` path and no quest document by name; never cached, `cannot-run` without the quest tree | `roots:`, `exclude:`, `aiFolders:`, `runtimePaths:`, `runtimeNames:` (every level) |
| `project.id` | project | the project has a `project_id` of 2 to 8 upper-case letters and digits starting with a letter, and its custom natures follow their pattern | — |
| `project.id-unique` | workspace | no `project_id` and no project name is used twice, and no `project_id` is a quest's issue key; never cached | — |
| `forks.pins` | workspace | the fork entries of `repos.yaml` (`upstream:`, `license:`, `package:`, `consumers:` — `<pubspec>@<ref>` a git pin, `<pubspec>` its package) and the tracked pubspecs agree both ways; never cached | — |
| `forks.names` | workspace | GitHub answers each fork's recorded name with itself (a rename leaves only a redirect); `cannot-run` when GitHub cannot be reached | — |
| `buildfile.schema`, `buildfile.master-schema` | project, workspace | `buildkit.yaml` / `buildkit_master.yaml` name their schema on the first line and validate against it; a project's item also judges the `buildkit.yaml` of the projects nested in its folder (an `example/`, a sub-package), which the traversal never visits | `exclude:` (master files; nested build files, by default test fixtures) |
| `tests.clone-root` | project | a build-tool test takes the workspace clone, never the live tree (`live-root: ok -- <reason>` lifts a line) | `packages:`, `exclude:` |
| `retired.build-references` | repository | no tracked file names or is a build file or tool of the retired stack; never cached | `include:`, `exclude:` (every level) |
| `versions.stamp` | project | a `lib/**/version.versioner.dart` states the pubspec's version | — |
| `quests.records`, `quests.short-descriptions` | repository (`_ai`) | archived todos have their progress and documentation-update entries; every active quest has its short description with its repositories line | `quests:`, `since:` |
| `todos.model-schema` | project (`tom_todo_model`) | the todo model and the workspace todo schema agree, the published copies are the schema; never cached | `package:`, `schema:`, `publishedCopies:` |
| `todos.blocks` | repository (`_ai`) | warnings: a blocked todo whose conditions are met, a met blocker entry left, an unknown blocker, an unreadable condition, an `on_done` target gone; reads pub.dev | — |
| `docs.runner-output` | project | no runner output (run folders, `metrics.txt`, `*.result.json`, captured logs, testkit runs and baselines, generated HTML) is tracked under a package's `doc/`; never cached | — |
| `docs.docspecs` | repository | a tracked document declaring a DocSpecs schema validates against it (the SOM runtime's validator); schemas from the `.tom/docspecs-schema/` folders up the tree and `schemaFolders:`; never cached | `schemaFolders:`, `exclude:` |
| `files.json-schema` | repository | a tracked JSON or YAML file that names a JSON Schema (the yaml-language-server line, a top-level `$schema`) validates against it; a schema document against its dialect's meta-schema; schemas relative to the file or by URI from the bundled meta-schemas and `schemaFolders:`, never fetched; build files, quest records, todo files and test fixtures excluded; never cached | `schemaFolders:`, `exclude:` |
| `docs.table-paths` | workspace | every path a configured table column names exists (a tool table's source folders); never cached | `tables:` |
| `files.machine-paths` | repository | no tracked text file names an absolute path of one fleet machine (the configured home roots); never cached | `patterns:`, `exclude:` |
| `files.tracked-generated` | repository | no tracked test log (`testlog/`, `testlogs/`) and no platform file Flutter generates (the plugin registrants of `.tom/build_artefacts.yaml`, `ephemeral/`, `Generated.xcconfig`, `flutter_export_environment.sh`) in our own repositories; forks are not walked; never cached | `exclude:` |
| `code.forbidden-patterns` | project | a configured code shape is used only by its owners (the workspace's: a hand-rolled undo/redo stack outside `tom_undo`); comments and strings are not code; never cached | `patterns:` |
| `code.analyzer-excludes` | project | an analyzer exclusion that hides a file of the package's own `lib/` says what it hides (`# hides:`) | — |
| `code.generator-skew` | workspace | warnings: a bridge consumer resolving an older bridge generator than the newest any of them resolves; never cached | `mixedWriters:` |
| `locks.current` | project | no hosted `tom_*` resolution of an application's tracked lock is behind the newest pub.dev version its constraint allows (read once per run, kept for an hour, read again when a lock resolves a version the kept answer lacks); offline the item is `skip`, `cannot-run` | — |
| `locks.sdk` | project | an application's SDK minimum in `pubspec.yaml` is not below what its tracked lock needs (its `sdks:`); fixed by raising the constraint to the lock's range | — |

markdownlint-cli2 is installed once per host at the pinned version beside the binaries,
`tom_binaries/npm/markdownlint-cli2-<version>/` (the parent folder of `TOM_BINARY_PATH`; npm installs it on the first
run that lints a changed Markdown file); without `TOM_BINARY_PATH` it runs as `npx --yes markdownlint-cli2@<version>`.
A run reads the changed files once (git: modified, staged or untracked, in the repositories of the workspace folder;
unmanaged and tool-owned clones left out), and the cache key of a changed-files rule covers exactly those files.

**Syntax:**

```bash
agentkit :check                                  # every rule over the workspace folder
agentkit -p tom_core_kernel :check --rule config  # one project, one group of rules
agentkit :check --rule docs.as-is,project       # several rules or groups (repeated or comma-separated)
agentkit :check --path tom_ai/core --no-cache    # the projects of a path, every item run again
agentkit :check --changed                        # the same items, the report narrowed to the change
agentkit :check --scope _ai                      # from the Tom root: the AI state's rules only
agentkit :check --scope _ai --staged             # the commit being made in _ai (the pre-commit hook)
agentkit :check --scope _ai --rule ai.claims --rule ai.dispatch --fix   # the _ai guard's two repairs, then what is left
agentkit :check --json                           # the run's record as JSON
agentkit :check --timings                        # the parts, each batch and the slowest items
```

**What it keeps and reads:**

- Every verdict is cached, failing ones with their findings, keyed by the rule and its version, the tool and SDK
  versions, the settings and every declared input's content (`.dart_tool/buildkit/check-cache/` of the workspace
  folder). A rule that reads the network or the clock is never cached.
- Settings, severities, rules switched off and exceptions come from the `checks:` sections of `buildkit_master.yaml`
  (with its repository `scopes:`) and `buildkit.yaml`; a value set at a level the rule does not allow is a
  `checks.not-allowed` finding.
- An excepted finding is reported as such and does not fail its item. An exception matching nothing is
  `checks.stale-exception`; one past its `until` date or whose todo is completed is `checks.expired-exception`. An
  exception in a `buildkit.yaml` covers only its project.
- `--changed` runs the same items, served from the cache, and reports the findings in files changed against HEAD and
  the findings that are new against the last stored run.
- `--repo <path>` and `--path <path>` are relative to the folder agentkit runs in. `--repo` keeps one repository: its
  projects and its item of each repository rule (`--rule dartdoc.vanished-names --repo tom_ai/d4rt` runs the d4rt
  item); `--path` keeps the projects at, below or above the path and the repositories holding them. A `--repo` that is
  no repository of the workspace, a `--path` that does not exist, and a selection that matches no item of the selected
  rules are refused (exit 2): a narrowed run that checked nothing never reports a pass.
- `--scope <path>` keeps the items whose scope is at or below the path: relative to the folder agentkit runs in when it
  names a path there (its links resolved), else relative to the Tom root. `--scope _ai` from the root runs the rules of
  the AI state's repository and nothing else, the workspace rules included. A `--scope` that matches no item is refused
  (exit 2).
- A `--rule` name that is no rule and no group of the run (built-in, D4rt, `checks: tools:`) is refused before anything
  runs (exit 2), naming the nearest known rules; so is a name whose rules run only with `--staged`, or only without it.
  A name whose items are all switched off (`checks: off:`, an opt-in rule not switched on, a false condition) gets a
  note with the reasons; when no selected item ran at all, the run exits 2: a check that selected nothing, or ran
  nothing, never reports a pass.
- `--staged` judges the commit being made, as a pre-commit hook does: only the rules that judge a commit run (they
  declare it: `StagedUse.judge` or `.only`; the `_ai` commit guard and commit scope), they read the git index against
  HEAD, and nothing is served from or written to the cache. The `_ai` hook runs `agentkit :check --scope _ai --staged`.
- `--fix` applies the repairs of the selected rules that declare one (`CheckRule.fix`) before they are checked, and
  then reports what is left: `repaired: <file>` for every file a repair wrote, `left for a human: <note>` for every
  case it declined, and `fix: <n> file(s) repaired   <m> note(s) left for a human` (on stderr with `--json`). Only on
  request, never in a hook: `--fix` with `--staged` is a usage error (exit 2). The `_ai` guard's two repairs are rules'
  repairs: `ai.claims` writes each `ACTIVE SET` header's recomputable values back, `ai.dispatch` sets each abandoned
  `in-progress` mark back to `not-started`.
- Written-off links are exceptions with a reason, e.g. `checks: exceptions: [{rule: links.dead, path: _restructuring/**,
  count: 7, reason: "..."}]` in `buildkit_master.yaml`: a `count` holds the area exactly.
- Every setting example: `checks: settings: dart.analyze: {infos: true}` in `buildkit_master.yaml` (any level the rule
  allows: workspace, a repository's `scopes:` entry, a project's `buildkit.yaml`); `checks: off: {dart.format: "the
  reason"}` switches a rule off.
- The run's record (the one result format) is stored in `testlog/results/` like every buildkit and agentkit run's; `:stats` reads it.
- Rules written as D4rt scripts (`checks: scripts:`) and conditions (`checks: when:`) run on the embedded interpreter; see
  [D4rt Rules, Conditions and Steps](../../tom_build_kit/doc/buildkit_user_guide.md#d4rt-rules-conditions-and-steps). `--d4rt-jobs <n>` limits how many workers run D4rt
  batches (default: every worker; compiled, an interpreter warms in a few milliseconds).
- A project's own program can be a rule: `checks: tools: {<rule id>: {tool: <name>, args: [--check], title: ...}}`
  runs the program of the project's `tools:` section compiled (as `:tool` runs it) in its project folder; exit 0 passes,
  another exit is the finding `<rule>.failed` with the program's last line and the command that repeats it. In
  `buildkit.yaml` it is a project rule, in a `scopes:` entry of `buildkit_master.yaml` a repository rule and at its top
  a workspace rule, where `project:` names the project declaring the program; `inputs:` (globs of the scope) key its
  verdict in the cache (tom_build_kit_base `doc/project_tools.md`, *Programs as checks*).

## Model Command

`:model` prints a summary of the workspace model; with `--json` the model as one JSON document whose schema is
  `buildkit_model.schema.json` (written by `:config-schemas`): the Tom root, workspace folders, repositories, projects
  with their effective navigation and rule settings (each as value, origin and file), every `buildkit_master.yaml` and
  `buildkit.yaml` with its content, the rules of `:check`, the quests, and the discovery and configuration problems.
  stdout holds only the JSON; discovery's messages go to stderr. The keys: tom_aibuild_base `doc/model_json.md`.

```bash
agentkit :model --json                                               # the model as JSON
```

## Markdown Links Commands

`:md-links` lists the inline links to local files of Markdown files and folders, each with the verdict
`links.dead` and `links.anchor` of `:check` give it (`noFile`, `noAnchor`; `notCloned` for a repository this host has
not cloned); `--dead` lists only those that open nothing and exits 1 when there are, `--json` prints them as JSON.

`:md-relink` rewrites the links of Markdown files and folders to moved or copied documents by `--map` mappings —
`<name>=<location>` (every link to that file name) or `<old-location>/<name>=<location>` (only the links resolving to
that file), locations read from the working directory; each link is written relative to its file, its anchor, `%20`
spelling and trailing `/` kept, fenced code untouched; `--dry-run` reports and writes nothing.

## Diskcare Command

**`diskcare`** keeps a machine's disk from filling up; it is meant to run once a day (on mbp a timed prompt of the
extension starts it). It walks the Tom root above the current folder.

- **Measures** every `ztmp`, the `build`, `.dart_tool` and Rust `target` folders, the Go build cache, Docker (images,
  build cache, volumes, `Docker.raw`), the `.git` of every `tom_binaries`, `~/Backups/bigbeast` and the free space.
  Each day is kept in `~/.tom/diskcare/history.json` (90 days) and compared with the day before.
- **Deletes**, only what no process holds (one `lsof` snapshot, taken again just before deleting) and git does not
  track:

  | Rule | What goes |
  | --- | --- |
  | `publish-scratch` | `ztmp/dependents_check/*` and `published_tests_<date>` copies in the root's ztmp, untouched for a day |
  | `ztmp` | the top-level entries of every ztmp by the ztmp rule: tracked, held, naming an open todo, named by a tracked file or an open todo: kept; tool-named and untouched for 24 hours, or named by the rule (`<quest>_<yymmdd>_...`, `<yymmdd>_...`, a closed todo) and older than 3 days: deleted; anything else: listed for you |
  | `rust-target` | a Rust `target/` (beside a `Cargo.toml`, or a `.cargo/config.toml` `target-dir`) above 10 GB, when no `cargo` or `rustc` runs |
  | `go-cache` | the Go build cache above 10 GB, with `go clean -cache`, when no go command runs |
  | `project-build` | `build/` and `.dart_tool/` of a Dart project whose sources (any file outside its build output) did not change for 2 days |
  | `docker-image` | images no container (running or stopped) used for 7 days, by name and tag, an untagged build leftover by id; never `docker image prune`, never `-f`, never an image pulled by digest. The command records the images containers use each day |
  | `docker-build-cache` | build cache older than 7 days (`docker builder prune --filter until=168h`) |

- **Reports** the free space, what grew most since the day before, what it deleted and what needs you (growth the
  measured places do not explain, Docker volumes or backups growing, ztmp entries it cannot judge), as text or with
  `--json`. Below 100 GB free it posts one Needs-attention warning a day.

It never deletes source code, uncommitted or unpushed work, backups, Docker volumes or containers, the Trash,
`/Library`, `~/.omlx`, or anything not on its list. `--dry-run` deletes nothing and records nothing. Exit 1 when a
deletion failed.

```bash
agentkit :diskcare --dry-run   # what it would delete
agentkit :diskcare --json      # the run, reported for the extension
```

## Setting Up a New Host: `:ws-install`

A new host is set up with two steps typed by hand; nothing before them needs a script, Python or Dart:

```bash
git clone --depth 1 https://github.com/al-the-bear/tom_binaries.git
tom_binaries/tom/<platform>/agentkit :ws-install <url> <target> [--host <id>] [--only <path>]... [--workspace <name>]
```

`<url>` is the root's (or a workspace's) repository, `<target>` the folder the tree goes into. The platforms are
the fleet's: `darwin-arm64`, `linux-x64`, `win32-x64`.

1. **Prerequisites**, before anything is written (each a refusal with what to do, exit 2): git with a user name
   and e-mail; the URL readable (`git ls-remote`, which proves the SSH key or token); the target empty or absent,
   or this tree (a re-run); the platform's folder in the `tom_binaries` the command runs from (`--binaries`
   names another clone); free disk space (`--min-free-gb`, default 5: `repos.yaml` estimates no sizes); on
   Windows the right to create symbolic links. Node, the Dart SDK and Docker are reported when missing.
2. **The root**, on its branch; the host id in `.tom/machine_id` (`--host`, else the root's `.tom/fleet.yaml`).
3. **The workspaces**, round by round.
4. **`tom_binaries`**: where `repos.yaml` has the entry, a symbolic link at its path to the clone the command
   runs from; `~/tac` (the folder holding it) when absent.
5. **Every other entry**, by `wssetup`'s code (below): code and forks on their branch, upstreams at their pin,
   the ignore blocks. `--only` sets up only the entries named (on-demand ones and other hosts' included).
6. **The host's parts**: the `_ai` clone, the AI-state clones, the links and the repo-based quests
   (`--workspace` picks them); every clone's `core.hooksPath`; the merge drivers (`:merge-drivers --register`
   and the generated-file drivers); the skills' entry points in `~/.tom/bin` (`TOM_BIN_DIR`);
   `TOM_BINARY_PATH` and the platform folder on `PATH` at the top of `~/.zshenv` and `~/.bashrc` (on Windows
   the user environment).
7. **The report**: each entry cloned or not, each host part done or not, the tail of `:skill-repos --check`.
   Exit 0 set up, 1 a step failed (named), 2 a prerequisite failed.

Run it again on the same tree to repair it: it never pulls. What is cloned is left as it is, what is missing is
cloned, branches are reported, PATH, hooks, drivers and entry points are written again. `-n` shows the plan
after the prerequisites and writes nothing.

## Workspace Commands: `:ws-*`

Three commands keep a tree committed, pushed and in sync from the `repos.yaml` at or above the folder you
start in (or `--manifest`), wherever in the tree you start them. They are meant for a **quiet workspace**: no
session is at work. While sessions work, the fleet skills (below) are the tools: they never commit work they
did not make. `agentkit help ws` summarizes this section.

**The repository set.** The root and every entry of `repos.yaml` for this host (`code`, `fork`, `ai`), the quest
clones inside `_ai/quests/`, and `tom_binaries` (latest build wins). Skipped: `kind: upstream` (`:ws-push`),
paths under `unmanaged:`, run worktrees under `.worktrees/`, `_ai/.quest-repos/`. A clone that is no entry is
*unknown*: `:ws-push` skips it and exits 1, `:ws-repo-cleanup` reports it. An entry that is not on disk is
*missing*: `:ws-update` clones it. Every entry has its expected branch (`branch:`; the root's `root.branch`).

| Command | What it does |
| --- | --- |
| `:ws-push [-m <msg>]` | Refuses before anything changes for a busy Tom AI window (`ws-active`), a secret or a file over 50 MB that would be committed (`ws-secret`, `ws-large`), an unregistered merge driver (`ws-driver`), a repository mid-merge (`ws-in-progress`). Then per repository, `_ai` and the leaves first, the root last: back on its branch, one commit with the message (default `ws-push on <host> at <iso time>`), fetch, merge `origin/<branch>`, push. A conflict is aborted and nothing is pushed for that repository (`ws-conflict`); a rejected push is merged once more and retried once; nothing is ever forced. Exit 0 only when nothing is uncommitted and every `origin/<branch>` holds `HEAD`. |
| `:ws-update` | The root first (fetch, merge, `repos.yaml` read again); missing entries cloned (an upstream at its pin), a changed origin re-pointed, a moved entry moved when clean and pushed; then every repository on its branch, fetched and merged: forks fast-forward only (`ws-fork-diverged`), upstreams at their pin, `tom_binaries` takes the remote. Uncommitted files the merge would overwrite hold the repository (`ws-held`). Writes the ignore blocks as `wssetup` does; an unknown clone is a warning (`ws-unknown-seen`; `--include-unknown` updates it from its own origin for the run). Nothing is pushed but what an option given for a repository pushes: `--rescue-detached` and `--merge-branch` (on a conflict: your commits to `ws-push/<host>/<stamp>`, the branch put on its origin) push that branch, `--push-current` the branch a repository is on. |
| `:ws-repo-cleanup` | Reports the surplus clones (no entry, not unmanaged, never inside `_ai`) with their state; a removable one (clean, everything pushed, no stash, nothing inside) is `ws-surplus`, any other `ws-not-removable`. `--apply` moves the removable ones to `<root>/ztmp/<yymmdd>_ws_repo_cleanup/<path>`, `--delete` deletes them, `--force-remove <repos>` moves one with its work (never deletes it). |

Synchronizing a quiet workspace machine by machine:

```bash
agentkit :ws-push -m "Evening state"     # on the machine with the work
agentkit :ws-update                      # on each other machine
agentkit :ws-push --merge-branch core    # a problem: repeat with the option the report offers
```

### The Report

Every `:ws-*` and `:skill-*` command ends with one report: a header (command, root, host, the options
given), a summary line, then the refusals, the problems that need you (one block per repository) and the
warnings, what was done, and a footer with the exit code's meaning. A block says what was found, where, the
evidence, the state it was left in, every option that resolves it with an explanation, and the command line
to repeat:

```text
CONFLICT  tom_ai/core  (main)                                         [ws-conflict]
  The merge of origin/main conflicts:
    lib/src/config.dart        both changed
  Nothing was pushed for this repository; your commits are safe on this machine.
  Options (each acts only on the repositories you name):
    --merge-branch core   Push your commits to ws-push/mbp/261124-1602 and leave main as it is ...
    --ours core           Merge again; where both sides changed a line, yours wins. Then push. ...
    --skip core           Leave the repository out of this run (the run exits 1).
  Repeat with:  agentkit :ws-push --merge-branch core
```

An option given repositories acts only on those (`--skip core,basics`); a repository is named by the last
segment of its path when unique, else by its path. The code in brackets is the message's help topic
(`agentkit help ws-conflict`); `agentkit help ws-options` lists every option with the messages that offer it.
`--json` writes the same report as one JSON document (`code`, `level`, `repository`, `evidence`, `options`
with their `commandLine`); `-n` shows what would happen and changes nothing. Exit 0: nothing needs you; 1:
something needs you or a repository was left out; 2: refused before anything changed, or a usage error.

## Fleet Skill Commands: `:skill-*`

Every fleet skill as an agentkit command, named after it (`tom_pull_code` is `:skill-pull-code`), with the
skill's options, its texts on the same streams and its exit codes, so that a skill's script is one line:
`exec agentkit :skill-pull-code "$@"`. buildkit's help lists them under **Fleet skills**. Several of them run on
one command line, in order: `agentkit :skill-repos --query root-branch :skill-setup-workspace --query driver`.
The per-host commands also answer `--json` (the report plus a section of the command's own, described in
`agentkit help skill-json`) for the fleet skills that run them on each host.

A fleet run (`:skill-full-reconcile*`, `:skill-create-all-binaries`, `:skill-dirty-work --fleet`) runs each
host's own skill script over ssh, so a host whose buildkit is older still takes part. An option no command
declares is refused by buildkit's parser (exit 1); a skill's own usage errors exit 2.

**This host, one layer:**

| Command | The skill |
| --- | --- |
| `:skill-pull-code` | `tom_pull_code`: the root first, then every code, fork and upstream entry present or cloned (an entry whose `path` moved is moved, not cloned again), origin re-pointed where `repos.yaml` says otherwise (never in a test tree), each put on its branch and fast-forwarded (merged when it has diverged and holds no uncommitted tracked work; forks only fast-forward), upstreams at their pin; entries a pulled `repos.yaml` adds are walked too. |
| `:skill-push-code` | `tom_push_code`: hand-committed code pushed per repository, uncommitted work named and never staged, a secret-like path refused. |
| `:skill-local-push [--dirty=ask\|hold\|commit-all] [<message>]` | `tom_local_push`: this machine's commits pushed per repository; a detached HEAD put back on its branch; uncommitted work asked about (the decision document, exit 3), held, or committed with the message. |
| `:skill-reconcile-code [--dirty=ask\|hold] [--own-since=<file>] [--targets=<file>] [--role=driver\|peer] [--quiet]` | `tom_reconcile_code`: the test-tree guard, the merge drivers registered, the application-lock safety net; then an unknown repository stops the run (exit 1), a lone run with uncommitted work stops first (exit 3 with the decision document), the code, fork and upstream entries deepest first and the root merged and pushed (forks fast-forward only, upstreams at their pin, a repository whose files the merge would overwrite held); the report saved to `ztmp/tom_reconcile_code_<time>_<pid>.json` (`TOM_SKILL_JSON=`) and checked against the exit code. `--own-since` commits only the files written after that baseline. The rules for pull and reconcile (the root's `repo_skills.md` § 2.4): `--targets` merges the commit the driver recorded per repository (`<repository path> TAB <commit>` per line) instead of the newest `origin/<branch>`, a repository without one, or with one not on origin, merges origin and is named (`skill-untargeted`), and a push past the target waits for the next round (held); `--role peer` (or `TOM_FR_ROLE=peer`) puts every modified build artefact (the Tom root's `.tom/build_artefacts.yaml`) back to the committed file, drops local commits on no remote that change only build artefacts (a backup ref under `refs/tom/dropped/`), takes the target's side for build artefacts in a merge and runs no lock safety net; a conflict of real changes is aborted and reported per file with its ours, theirs and base commits (`conflicts`). With `--json`, the bare report for a fleet skill. |
| `:skill-pull-ai`, `:skill-push-ai`, `:skill-reconcile-ai` | `tom_pull_ai`, `tom_push_ai`, `tom_reconcile_ai`: every `_ai` clone and repo-based quest of this host (missing clones and links healed); the snapshot commits every change in `_ai`; the `_ai` merge drivers registered and checked. |
| `:skill-pull-binaries` | `tom_pull_binaries`: `tom_binaries` fast-forwarded to origin; a clone with unrelated history refused. Then only that commit is kept on disk: `fetch --depth 1`, local tags and other remotes' branches dropped, `tagOpt --no-tags`, the reflog expired, `gc --prune=now`, leftover commit-graph files removed; a full clone is converted. |
| `:skill-push-binaries` | `tom_push_binaries`: `tom_binaries` committed (`chore: refresh binaries (<platforms>) at <iso time>`), rebased onto what the other platforms pushed (a path both changed is taken from this build), pushed; never forced; then only the pushed commit is kept on disk, as `:skill-pull-binaries` does (the fetch before the rebase stays unlimited, so a depth-1 clone finds the common ancestor). A clone whose history is unrelated to origin's is refused. |
| `:skill-pull`, `:skill-push`, `:skill-reconcile` | `tom_pull`, `tom_push`, `tom_reconcile`: the layers above in the skill's order. |

**The fleet:**

| Command | The skill |
| --- | --- |
| `:skill-full-reconcile-code`, `:skill-full-reconcile-ai`, `:skill-full-reconcile` | `tom_full_reconcile_code`, `tom_full_reconcile_ai`, `tom_full_reconcile`: the plan from `.tom/fleet.yaml` (`--hosts`, `--from`, `--strict`), the VPN preflight, the staleness, skill-drift, merge-driver, test-tree and uncommitted-work preflights (`--dirty=ask\|hold`), the symmetric passes (`--rounds`, default 2), the convergence check and one report per run; the todo-corpus sweep once on the driver. The rules for pull and reconcile (the root's `repo_skills.md` § 2.4): every host runs its sub-skill with `TOM_FR_ROLE=driver` (the host the run is started on) or `TOM_FR_ROLE=peer`; before the code layer a peer where a binaries build runs or a queue run holds an active lease stops the run (the busy preflight, `--no-busy-check`); a code reconcile records the target in each round (round 1 the driver's committed revisions after its own pass, a later round what origin holds when it starts) in `ztmp/tom_fleet_targets_<time>_<mode>.tsv`, copies it to the peers and passes it as `--targets`; the conflicts of real changes every host prints (`TOM_CONFLICT`) go into one decision document after the report (exit 3, `TOM_DIRTY_DECISION_DOC=`). |
| `:skill-create-all-binaries [--build-timeout <s>]` | `tom_create_all_binaries`: the fleet reconciled, one builder elected per platform, the builds in parallel under the watchdog, the binaries pushed and the fleet converged; a platform not built is named. |
| `:skill-fleet-status [--layer ai\|code\|all] [--hosts …]` | `tom_fleet_status`: per host and repository how far behind it is, unpushed work, missing clones, off-pin upstreams. |
| `:skill-fleet-verify` | `tom_fleet_verify`: the todo guard's toolchain versions and verdict per host; an unreachable host is named. |
| `:skill-dirty-work --scan\|--fleet\|--apply <doc>\|--baseline <file>` | `tom_dirty_work`: the uncommitted work of this host or of every host, one decision document for all of them, and what you decided carried out per group (commit, stash, leave), each group checked against its fingerprint. |
| `:skill-clone <target>` | `tom_clone`: a tree cloned from its root by `repos.yaml` (`--host`, `--only`, `--workspace`). |
| `:skill-release <workspace>` | `tom_release`: a workspace's public release, its private names and secrets refused. |

**Reads and checks:**

| Command | The skill part it does |
| --- | --- |
| `:skill-status` | What `status_probe.sh` answers: per repository its state (`ok`, `missing`, `offpin`, `nobranch`), commits behind and ahead with the age of the oldest, uncommitted files, the last sync; unmerged run branches; old trees beside the root. `--rows` prints the probe's rows byte for byte. |
| `:skill-dirty-scan` | The scan behind `tom_dirty_work`: every uncommitted path of the code, fork and upstream entries, their run worktrees and the root, grouped into secret, generated, modified and new with each group's fingerprint; the unknown repositories. A generated file is one of the model's generated kinds (tom_aibuild_base `generatedKinds`), named with the step that writes it (`--json`: `kind`, `step`). `--rows` prints the scan's rows byte for byte; `--baseline <file>` writes the baseline `--own-since` reads. It also lists the local commits on no remote that change real files (`skill-unpushed`, `--json`: `unpushed`); with `--role peer` (or `TOM_FR_ROLE=peer`) a modified build artefact is left out of the groups, as the reconcile puts it back (`--json`: `artefacts`; `--rows` adds `ARTEFACT` and `UNPUSHED` rows). |
| `:skill-repos [--query <q>\|--branch-of <path>\|--check\|--apply\|--split] [--root <path>]` | The reads of `repos.py` and the skill `tom_repos`, byte for byte. `--query` prints the rows `repos_lib.sh` asks for: `entries` (`--host`, `--kind`, `--all-hosts`, `--all-workspaces`, `--with-workspace`), `links`, `unknown`, `workspaces`, `ai-rows`, `ai-plain`, `ai-url`, `binaries`, `binaries-url`, `root-branch`, `root-url`, `validate` (exit 3 for an invalid `repos.yaml`); `--branch-of` the branch an entry follows (`tom_repo_branch`). Without them it is `tom_repos`: `--check` (the default) reports every difference between `repos.yaml` and the tree for this host and exits 1 on one, `--apply` writes the parents' generated ignore blocks, `--split` moves the rows below a workspace into its own `repos.yaml` (a dry run without `--apply`). The root: `--root`, `-R`, else the Tom root above the folder you start in. |
| `:skill-workspaces [--list [--json]\|--add <ws>\|--register <path> --url <url>\|--remove <ws>\|--resolve <ws>]` | The skill `tom_workspaces`: the list (present or absent, branch, clean, ahead / behind, the repositories below present), cloning a workspace with its entries for this host (`--add`), registering a workspace entry in the parent `repos.yaml` (committed there with its ignore block, not pushed; `-n` prints the row), removing a workspace's folder when everything in it is clean and pushed and its name is typed (`--yes-delete <name>` without a terminal), the path an entry's name resolves to. Without an option it prints its usage (exit 2). |
| `:skill-setup-workspace [--show\|--this-host\|--check\|--write <json>\|--root-url <url>\|--query <q>]` | The skill `tom_setup_workspace` and the fleet setup `.tom/fleet.yaml` as every skill reads it: the setup and its findings (`--show`, the default), this machine's facts, `--check` (exit 1 while incomplete), `--write` (written after the check), `--root-url` (a `repos.yaml` with only its root row); `--query machine` (this host's id), `hosts`, `driver`, `check` (every finding; exit 3), `private-re` (what `tom_release` refuses to publish). |
| `:skill-stash-triage [--export <dir>] [--drop-upstream] [--repo <path>]` | `tom_stash_triage`: every stash on this machine exported and judged (already upstream, applies cleanly, conflicts; trail, generated, whitespace, format-only or substantive); `--drop-upstream` drops, by sha, the stashes that carry nothing. |
| `:skill-app-locks [--check\|--apply\|--enforce\|--refresh\|--upgrade-for <pkg>]` | `tom_app_locks` with its texts and walk; the lock tool itself is `:locks`. |
| `:skill-ai-quests rows <ai> [--workspace <w>] \| check <ai>` | The repo-based quests of an `_ai` as `ai_quests.py` reads them. |
| `:skill-todo-corpus-sweep` | The todo-corpus sweep the fleet verify reports. |
| `:skill-build-binaries` | The release binaries (below). |
| `:skill-build-all-binaries` | Every binary of every project (the check that everything compiles). |
| `:skill-build-core-binaries` | The core binaries only: buildkit (`bk`, findproject, wssetup), testkit, issuekit, d4rtgen, reflectiongenerator, astgen, tom_bs. |

### The Release Binaries

The release binaries are what `tom_binaries` tracks in `tom/<platform>/`. The set is the sum of two
declarations, and an entry may be in both:

```yaml
# a project's buildkit.yaml: per executable it compiles (the name it is written as)
compiler:
  executables:
    testkit: {release: true}

# buildkit_master.yaml: any project's executable, what no project compiles, short names, platforms
binaries:
  - name: buildkit
    project: tom_build_kit
    short: [bk]
    windows-hard-link: true          # bk.exe as well as bk and bk.cmd
  - name: tomspecs
    built-by: the VS Code extension's binaries-layer.cjs publish
  - name: pdfium
    bundled: true
    path: pdfium                     # a folder of tom_binaries other than tom/<platform>
  - name: tom_office_host
    project: tom_office_host
    files: [libtom_office_host_lok.dylib]
    platforms: [darwin-arm64]
```

`agentkit :skill-build-binaries --list` prints the set and where each entry is declared. A build:

1. builds the generators first (`tom_d4rt_generator`, `tom_reflection_generator`), then the projects that
   compile a release executable (`:skill-build-all-binaries`: every project), with `:versioner :pubget
   :d4rtgen :reflectiongenerator --no-cache :compiler`, as the layer is always built (`TOM_BINARY_PATH` =
   `tom_binaries/tom`, so the shared step records stay where other hosts find them). Before `:d4rtgen`
   regenerates a consumer, its `tom_d4rt_generator` lock is moved to the installed generator (`pub upgrade`
   of that package alone), so the consumer's freshness test certifies the bridges the build writes; a
   consumer whose constraint does not admit the installed generator is not regenerated and is reported
   (`NOT REGENERATED`);
2. moves every binary the run wrote into `tom/<platform>/` that is no release binary to
   `tom_binaries/all/<platform>/`, which `tom_binaries/.gitignore` ignores (the run refuses without it);
3. compiles buildkit, findproject and wssetup (tom_build_kit opts out of being compiled by buildkit) to
   `<name>.new` beside their target, renames the running file aside to `<name>.old` and gives the new one
   its name. A running executable can be renamed, also on Windows; the next run deletes the `.old` files.
   When the running buildkit is too old for this command, `bootstrap_binaries.sh` builds buildkit instead;
4. makes the short names: a symlink on macOS and Linux; on Windows a Git Bash script and a `.cmd` (and the
   hard link with `windows-hard-link`);
5. commits what it wrote into the workspace's repositories — the version stamps, the moved generator locks
   and the regenerated `*.b.dart` bridges — by path, one commit per repository. A file of those kinds that
   had changes before the run is someone else's work: it is held (`HELD` in the report), never committed, and so
   are the bridges of a project whose lock is held: a project's lock and bridges are committed together.
   A generator step that fails in a project (`d4rtgen`'s verification rejects the bridges it wrote) puts back
   every file of the project it changed — the bridges, and the generator lock moved before it — so nothing of a
   failed step is committed; the failure stands under Errors.
   `tom_binaries` itself is committed and pushed by `:skill-push-binaries`.

The binaries another tool builds and the bundled ones are named in the report and left as they are.
`build_binaries.sh` / `.ps1` run the bootstrap, then `:skill-build-all-binaries` (`--core` / `-Core`:
`:skill-build-core-binaries`; `--as-committed` / `-AsCommitted` passed to both).

**The build baseline.** `build-baseline: {dart, flutter}` in `buildkit_master.yaml` names the exact SDKs every build host builds with. All three build commands compare the host's `dart --version` and `flutter --version --machine` with it before anything runs; a host that differs, newer or older, builds nothing and regenerates nothing (`bin-baseline`, exit 2), so generated files written on one host equal those written on another. Without the key nothing is checked.

**The core binaries.** `:skill-build-core-binaries` builds what buildkit compiles itself of the VS Code
extension's bundle, plus the generators: buildkit (with `bk`, findproject and wssetup), testkit (`tk`),
issuekit (`ik`), d4rtgen, reflectiongenerator, astgen and tom_bs, with the same steps. tomspecs,
md_export and typst are built and copied by the extension's bundling; the rest of the release set is
built by the other two commands.

**As committed.** `--as-committed` (any of the three commands) builds the state the repositories have
committed and leaves every repository as it was. The fleet skill `tom_create_all_binaries` builds this
way on every builder; a build by hand without it behaves as described above.

- No `:versioner`: the committed version stamps are compiled as they are (the bootstrap skips its
  versioner too).
- `:pubget --enforce-lockfile --upgrade-untracked`: a project with a tracked `pubspec.lock` gets exactly its lock;
  one whose lock is untracked (an ignored file, a library's) gets `pub upgrade`: the newest resolution its constraints
  allow, the same on every host. What a host resolved months ago is no part of the committed state, and the freshness
  check after the build judges a library's generated files against that resolution.
- No `:d4rtgen` and no `:reflectiongenerator`: `:regenerate --check --only bridges --only reflection`
  runs instead, and a generated file that is not current is reported (`NOT CURRENT`), never rewritten.
  No generator lock is moved.
- buildkit itself is compiled without a version-stamp step, its `pub get` enforcing its lock.
- No commit: every tracked file the build changed (a Flutter plugin registrant, a lock) is checked out
  again, every file it added is removed, and a file that had changes before the run gets that content
  back, so `git status` of every repository walked is what it was. Each is named (`RESTORED`); one that
  cannot be put back is an error (`NOT RESTORED`). Because it puts back whatever changed during the
  run, it is meant for a builder no one works on while it builds.

## The Merge Drivers

The merge drivers of the fleet: the six drivers of the `_ai` state repository and the two L1 drivers of build
artefacts. Git runs them from the global git configuration, through the buildkit binary every host has; the
registration moves to agentkit with agentkit's release into `tom_binaries`, on every host in the same step (decision
DP-part-agentkit-4):

```text
"<buildkit>" :merge-driver <driver> %O %A %B %L %P
```

| Driver | Files (`_ai/.gitattributes`) | Merge |
| --- | --- | --- |
| `ai-yaml-smart` | todo files, extension configs | key by key: a collision goes to the side with the larger `updated`, else ours; `id`-lists by item `id`; every entry the merge does not touch keeps its text byte for byte |
| `ai-md-sections` | overview, deferred, open topics, references, progress, memory | by `##` section; a section both sides changed merged line by line, conflict markers inside it where both changed the same lines (exit 1) |
| `ai-trail` | live and summary trails | union by block, the longer body wins, sorted by time; a header inside fenced code is no header |
| `ai-block-history` | `compacted_history.md` | blocks by `created`, the larger `modified` wins |
| `ai-history-json`, `ai-history-md` | session histories | turns by timestamp, the longer one wins |

Exit 0 means merged (%A written with LF line endings) or ours kept; exit 1
leaves git's conflict markers.

The two L1 drivers never line-merge a build artefact: one side wins whole, and they always exit 0, so a build artefact
never blocks a merge. The skills' attributes file `tom_generated.gitattributes` (the global `core.attributesFile`)
binds them in every repository of the host.

| Driver | Files | Winner |
| --- | --- | --- |
| `generated-newer-wins` | `*.versioner.dart`, reflection and bridge output | the higher `buildNumber`, then the later build time (`buildTime`, else the `Generated by versioner at` line); else theirs |
| `pubspec-lock-last-changed` | an application's tracked `pubspec.lock` | the side whose content the newer commit (on any ref) wrote; a tie or a content no commit wrote takes theirs; the same answer in a merge and in a rebase |

On a peer of a fleet run (`TOM_FR_ROLE=peer`) theirs, the target, wins for both (the root's `repo_skills.md` § 2.4).

`agentkit :merge-drivers --register` writes the eight drivers into the global git configuration, run through this
buildkit's absolute path (`--command` names another, `-n` shows the lines; `--drivers a,b` only those); `--check`
registers them and probes each one by behaviour: a small three-way merge through the command line git runs, which must
keep both sides with LF for an `_ai` driver, the side with the higher build whole for `generated-newer-wins`, and
theirs whole for `pubspec-lock-last-changed` where no commit wrote either side. The fleet skills register the same
lines (their bash library through this command, the `:skill-*` commands directly), so a host keeps one set whichever
tool runs; a host whose buildkit predates the L1 drivers keeps the skills' Python drivers for them until its binaries
are updated.
