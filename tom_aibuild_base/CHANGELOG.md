# Changelog

## Unreleased (branch basics_api_migration)

A breaking change: it is published as the next minor above `main`'s version at the merge.

### Changed (breaking)

- The BKOM moved to the new package `tom_build_kit_base`, which this package
  now depends on and no longer re-exports: the typed build-file configuration
  (`config/`: `ProjectConfig`, `WorkspaceConfig`, the schema declarations,
  `editConfigFile`, `ConfigEditor`, `validateSchema`, the `tools:`,
  `regenerate:`, profile, package, test-profile and test-family sections), the
  discovery of the root, repositories and projects (`ModelRoot`,
  `findModelRoot`, `TomRoot`, `Repository`, `Project`, `ConfigFile`,
  `DiscoveryProblem`, `ModelPaths`), the application locks and the tool cache
  (`ToolCache`). Import `package:tom_build_kit_base/tom_build_kit_base.dart`
  for them. The rules `locks.current`, `locks.sdk` and `locks.path` stay with
  the check engine (tests in `test/check/lock_rules_test.dart`); 0.53.0's
  `stalePathEntries`, `pathPackageVersion` and the path-entry pass of
  `repairLocks` are in `tom_build_kit_base` with the other locks; so is 0.54.0's
  pipeline schema (`defaultArgs:`).
- `WorkspaceModel` moved to `tom_build_kit_base` too, without its `ai`
  field: there is one workspace model, buildkit's. The AI state is read from
  a model with `AiState.of(model)`, and `model.ai` keeps working through the
  extension `WorkspaceModelAi` (one `AiState` per model). This package holds
  the AI state, the check engine, D4rt and the JSON Schema validator.
- The project identity check (`ProjectIdEntry`, `IdentityFinding`,
  `identityFindings`, `ownIdentityFindings`, `sharedIdentityFindings`), the
  `ExportedSymbol` class and `kApiSummaryDir` moved to `tom_build_kit_base`;
  the rules `project.id` and `project.id-unique`, `questKeys`,
  `exportedSymbolsOf` and `checkApiSummary` stay here. `yamlMapOf` moved with
  the model.
- The `_ai` check rules read the todo corpus through the POM, and the rules'
  own reader `lib/src/check/rules/ai/corpus.dart` is gone. `AiCorpus` (its
  `onDisk` built from the POM's walk and `PomTodoFile` loads, `fromTexts`
  through `PomTodoFile.parse`) and the strict text read (`TodoParseError`, now
  with the YAML error's `line`, `parseTodoYaml`, `plainYaml`,
  `decodeTodoBytes`, `todosOf`) are the POM's (`guard_corpus.dart`,
  `todo_text_read.dart`, exported from `pom.dart`); the findings, the
  documents, the code roots and the trails are in
  `lib/src/check/rules/ai/ai_support.dart`. A `src/` import of `corpus.dart`
  imports `ai_support.dart` (which re-exports the POM's names) or `pom.dart`.
  `todos.blocks` and `quests.records` read their todo files through the POM
  too (the raw todo mappings of its YAML document); a todo archive that does
  not read is `quests.records`' `RuleCannotRun`. The findings are unchanged:
  `buildkit :check --scope _ai --json` gives the same list as before.
- `PomTodoFile.read` decodes strictly: a file that is not UTF-8 is the
  problem `encoding` (`not UTF-8 (...)`), a file that cannot be read `read`
  with the system's message. New views of a loaded file for the rules:
  `textRead`, `plain` (YAML 1.1's booleans), `rawTodos`, `parseError` (the
  guard reader's `TodoParseError`, `<path>: <message>`, with the line).

### Added

- `package:tom_aibuild_base/kit_hooks.dart`: the `BuildKitHooks` an
  application of buildkit's commands fills from the workspace tooling
  (`kitHooks(tool:, version:)`: the D4rt engine, the `d4rt` pipeline step
  `kitPipelineStepHandlers`, the API-summary check, the exported-symbol
  reader, the quests' issue keys, the release's gitleaks check and
  private-name pattern). buildkit and agentkit each pass only their tool
  definition and version.

- The record edit (`editYamlDocument`) removes the comment lines directly
  attached above a removed list item or key (a comment separated by a blank
  line, a trailing comment of the node before and the file's leading comment
  block stay), and keeps the comments at a removed key's block head that a
  blank line separates from its content, where the block was at the key's
  column — as `tom_aiom_ts_api` and the extension (main's qrecfmt2).
- The POM addresses a todo from a quest: `pomQualifiedTodoAddress`
  (`<quest>/<id>` of another quest), `Pom.findTodo` (an own id, or
  `<quest>/<id>` read in its quest; live, then archived, then deleted files),
  `Pom.resolveTodo` (the record behind it, reference entries followed across
  quests and through chains) and `Pom.updateQuestTodo` (the record written in
  its own quest), as `tom_aiom_ts_api` does (conformance concept
  `todo_quest_tree`).
- The `blocking` sync follows reference entries (`pomRecordAddress`,
  `PomTodoRelation.ref`): a `blocked_by` naming a reference entry blocks the
  record it names, which carries the `blocking`; the reference entry keeps
  only `id` and `ref`, a stray `blocking` on it is removed when the sync
  touches it.
- The FOM, library `fom.dart` (also exported from `tom_aibuild_base.dart`),
  in `lib/src/fom/`: the fleet setup (`fleet.dart`, moved from `ai/`) and the
  build-artefact kinds (`build_artefacts.dart`, moved from `model/`) read into
  the generated FOM classes of `tom_aiom_dart` (`FleetFile`,
  `BuildArtefactsFile`; `FleetSetup.record`), and `Fom.load(model)` with the
  read side of the fleet commands: `hostId()`, `repositoriesOf(host)`,
  `lagOf(repository)` / `lagsOf(host)` (`RepoLag`), its `problems`. A fleet
  setup the generated reader refuses (a host without `hostnames` or `root`, no
  `driver`) now does not read: `AiState.fleet` is null with the problem, as for
  a file that is no YAML.
- The POM's todo part, library `pom.dart` (also exported from
  `tom_aibuild_base.dart`): `Pom` over a root's `_ai` folder (`Pom.load(model)`)
  reads the todo corpus in every todo file kind (own, topic, archived,
  deleted, suggested, session, candidates, issue items, workspace;
  `PomTodoFileName`) tolerantly — `PomTodoFile` never throws: a file comes
  back with its todos through `tom_todo_model` or with `PomProblem`s (path,
  line, code, JSON Pointer), and its YAML document for the raw-shape rules.
  `PomTodoCorpus` looks todos up by id and `<quest>/<id>` and resolves
  reference entries. The writes (`updateTodo`, `addNote`, `addBlockedBy`,
  `moveProcess`, `setFileKey`, `createTodo`, `archiveTodo`, `deleteTodo`)
  splice through the codec, write atomically, read back to check, refuse a
  todo that changed since it was read (`expected`), and keep `blocking` in
  step across every quest (`pomSyncBlockingAfterWrite`, the TypeScript
  API's rules). The edits are also pure functions on a file's text
  (`pomTodoTextWith`, `pomNoteChange`, `pomBlockedByChange`,
  `pomProcessPositionChange`, `pomPlanRelocation`).
- The corpus walk below the Tom root moved into the POM
  (`lib/src/pom/corpus_walk.dart`: `findCorpusFiles`, `corpusSkippedFolders`,
  `corpusFixtureFolders`, `isLinkedWorktree`), the one definition:
  `Pom.corpusFiles()` / `Pom.readCorpus()` and the `_ai` rules'
  `AiCorpus.onDisk` use it.
- The POM's records, configuration and journals (`PomRecords` on `Pom`,
  exported from `pom.dart`), each concept read into its generated class of
  `tom_aiom_dart` at the path its `storage` names:
  - the quest record and its products, documents' headers and the short
    description, process definitions and flow facets, role types and roles,
    aspects, aspect-guideline sections, package types and the workspace
    aspects (the Tom root's), changed by document edit (`editRecordFile`):
    only the lines an edit reaches change, comments and layout kept, the
    result checked by the class, written atomically and read back, refused
    when the file changed since `expectedRevision` (`textRevision`, the
    first 16 hex digits of its SHA-256);
  - the quest configuration layers (`extension_config.<quest>.yaml` and
    `extension_config.<host>.<quest>.yaml`) edited under the lock protocol
    of the extension and the TypeScript API (`acquireFileLock`,
    `withFileLock`: `<real file>.lock`, stale after 5 s), their overlay
    (`readQuestConfigLayers`, `mergeConfigLayers`) and `setQuestConfigKey`;
  - the Q&A journal and the host trail appended, one writer per host, in the
    extension's block format; the Q&A trail one atomic file per entry
    (`writeQaTrail`, `updateQaTrail` by the host that wrote it), its
    `$schema` line the Tom root's, found from the real folder;
  - memory (curated files, candidates) and review records read;
  - process ids and a todo's process positions (`processPositions`, through
    reference entries).

  The YAML editor (`editYamlDocument`, `YamlDocumentEdit`) and the Markdown
  header editors are the Dart side of the TypeScript API's `yamlEdit.ts` and
  `markdownHeaders.ts`; the AIOM conformance suite's record, configuration
  and journal cases pass through the POM (`test/pom/pom_records_conformance_test.dart`);
  so do those of the running state and Needs attention: every POM concept's
  case of the suite but the todo part's, which `test/pom/pom_test.dart` and
  the driver cover.
- The POM's running state (`PomRuntime` on `Pom`, exported from
  `pom.dart`): the queue (`PomQueue`: entries, settings, the inbox created by
  a hard link and claimed by an atomic rename), the sessions (`PomSessions`),
  the chat variables and panel state (`PomMachineState`, `LocalStateKind`),
  each written by `lockedRewrite` — the file's lock, the revision stamp
  checked before writing (a stale writer refused, `changed`), only the
  caller's change applied, checked with the generated class, the whole file
  written as the TypeScript API writes it (decision DP-part-ts-api-4);
  `RunningStateWatch` reports the files whose content changed.
- The YAML renderer writes as the TypeScript API's `yaml` does at any line width
  (`renderYamlDocument(..., lineWidth:)`, `editYamlDocument` /
  `mergeYamlDocument` with `lineWidth`; default 0, which never folds): the
  absolute indentation of every scalar, `foldFlowLines` (flow, block and
  quoted folding), the literal-or-folded choice of a block, the multi-line
  double quotes and the flow collections broken over lines. The running-state
  YAML files are written at their writer's width (`RunningStateFormat.yaml` at
  120: the queue files, panels and timed requests;
  `RunningStateFormat.chatVariablesYaml` at 80), so a file the POM writes is
  byte for byte the TypeScript API's. That `yaml` is the fork
  `al-the-bear/tom_yaml` (tag `v2.9.1-tom.1`), npm's `yaml` 2.9.1 with a fixed
  `stringify()`: every text reads back as its value (npm's 2.9.1 loses it for
  a folded block whose first line is more-indented or that holds a
  whitespace-only line, double quotes with a single-space line between line
  breaks, a whitespace-only value, a leading space at the root), and the text
  is npm's wherever npm's reads back.
- The Needs-attention store, moved from tom_build_base into the POM
  (`AttentionStore`, `Pom.attention(folder)`), read into the generated classes;
  its folder is a parameter (`attentionFolderFrom` derives it from an
  environment the host passes in), never read from the environment; answers,
  the read marker, the notice claim, the todo note, `waiting()` and the 30-day
  pruning as the TypeScript API has them. Its tests moved along
  (`test/pom/attention_store_test.dart`).
- The memory and review writers (`PomMemory`, `Pom.memory(quest)`): a curated
  section replaced where it stands, facts and candidates merged newest first,
  a review record written whole; the release-todo runs and partner placements
  under the lock (`readReleaseTodoRun`, `editPartnerPlacements`, ...).
- The AI state's reader (`AiState`, `Quest`, `MarkdownDocument`) moved from
  `lib/src/ai/` into `lib/src/pom/`; its exports are unchanged.

### Changed

- `todos.model-schema` also reads a generated todo schema (the Tom AI Object
  Models'): the record found through the file's `todos` entries when there
  is no `$defs/todo`, the issue and dependency change id patterns in the
  record's `allOf` rules when they have no definition of their own, and an
  optional field admitting null through an `anyOf` with a `null` branch.

## 0.63.0

### Added

- An apt `release:` entry takes `version-file:`: `{version}` in its `debs:`
  is that file's version (`ReleaseEntry.versionFile`, as a vsix entry's
  `version-tag:`). AIBBAS-PKR-3.

## 0.62.0

### Added

- An apt `release:` entry takes `key-name:` (the base name of the exported
  public key files, `<key-name>.gpg` and `.asc`; default the origin), and its
  `description:` may carry `{suite}`, replaced per suite
  (`ReleaseEntry.keyName`, `ReleaseEntry.suiteDescription`; the
  `buildkit_master.yaml` schema knows both). AIBBAS-PKR-3.

## 0.61.0

### Added

- `release.bundled-copies`: the copies a project bundles of another
  repository's files (a packed package with a commit record, copied files, a
  per-platform binary) against that repository's committed HEAD, each named
  with its repack command (`.stale`, `.unmeasured`, `.missing`), configured in
  the project's `buildkit.yaml`. From tom_specs_clitool's
  `tomspecs :gate-extension-bundles` (tom_specs checksplit11).

## 0.60.0

### Added

- `locks.current` (version 2) takes three settings, off by default:
  `everyLock` (every lock in the project's folder and below, libraries and
  nested samples and fixtures, tracked or not), `undeclaredPaths` (a direct
  `tom_*` dependency resolved from a path the pubspec does not declare,
  `.undeclared-path`) and `floors` (`{packages, surfaces}`: a sample or example
  declaring a listed package below its newest release on pub.dev, or with no
  floor, `.floor`). They carry the questions of tom_specs_clitool's frozen-lock
  guard (tom_specs checksplit10).
- `walkPackages` (every package below a folder, with or without a lock, the
  folders `walkLocks` skips skipped), `declaredPathDependencies` and
  `constraintFloor`.

## 0.59.0

### Added

- `markdown_links.dart`: the links of Markdown files listed with their
  verdicts (`readMdLinks`, `MdLink`, `markdownFiles`) — a missing target
  `noFile` exactly as `links.dead` reports it (`notCloned` for a repository
  this host has not cloned), a fragment no heading, HTML id or DocSpecs id
  defines `noAnchor` exactly as `links.anchor` reports it — and moved by
  mappings (`MdRelinkMapping`, `relinkMarkdown`, `MdRelinked`): the library
  behind `buildkit :md-links` and `:md-relink`. From tom_specs_clitool's
  `md_links_cli.dart` (tom_specs checksplit9).
- `notClonedRepositories` (the link rules' list of repositories `repos.yaml`
  lists and this host has not cloned) and `findModelRoot` are exported.

## 0.58.0

### Added

- The rules `docs.todo-citations` (a quest-todo id a document set cites names
  exactly one open todo of the configured quests: `.closed`, `.ambiguous`,
  `.unresolved`, the inline `todo-cite` exemptions, a token vocabulary) and
  `docs.register-ids` (an id of a family, `prefix`, cited under `roots` has a
  row of its register table, `register: {file, section}`: `.undefined`,
  `.duplicate`, `.no-register`), both repository rules configured per
  documentation set, paths relative to the workspace folder.
- `docs.section-refs` takes `convention` (a name or a list; `default`, the
  questions it always asked, and `index-md`): a documentation set whose
  `index.md` owns its citation convention, configured in `indexMd` (`index`,
  `corpusDocuments`, `readmes`, `docFolders`, `sources`, `shortNames`, and the
  corpus closure `closure` / `coveredFolders`): `.no-such-section`,
  `.stale-exhibit`, `.uncovered`.
- The libraries behind them (`citation_coverage.dart`, `register_ids.dart`,
  `section_citations.dart`, `todo_citations.dart`), exported. From
  tom_specs_clitool's citation gates (tom_specs checksplit8).

## 0.57.0

### Added

- The rule `docs.cli-options` (project): a tom_build_base tool's README
  command table (the section headed `heading` of `readme`) names exactly the
  commands the tool's `--dump-definitions` declares (run with `command`),
  and each row exactly its command's options (`.missing-row`,
  `.unknown-command`, `.undocumented-option`, `.unknown-option`). From
  tom_specs_clitool's `test/entrypoint_options_test.dart` (tom_specs
  checksplit7).

## 0.56.0

### Added

- The rule `code.duplicated-doc-lines` (project): the doc-comment lines two
  or more sources state alike (`files`, files or folders relative to the
  project) are held to a committed `baseline` that may shrink and never
  grow; a new shared line is `.new`, a baseline line no longer shared
  `.stale-baseline`, which `--fix` drops. From tom_specs_clitool's
  `:gate-spec-tree-duplication` (tom_specs checksplit6).

### Documentation

- `platform:` profiles with `closure: true`: the schema descriptions of
  `closure`, `mounts` and `prepare`, `PlatformTarget`'s documentation and
  `doc/test_families.md` describe the closure copied in as an archive
  (testkit 1.39.0): nothing mounted, the files git does not ignore with
  the repository and workspace markers in `/packages.tar`, unpacked at
  `/src` before the command, the run's folder and the mounts copied in,
  `/check` copied back (build_tom platfcopy1).

## 0.55.2

### Documentation

- `platform:` profiles: the schema descriptions of `build-args` and
  `prepare` and `doc/test_families.md` name `{flutter-version}`, this
  host's Flutter version (from `flutter --version --machine`), which
  testkit 1.38.0 fills beside `{dart-version}`. It is read only when the
  profile uses it; a profile using it is skipped on a host without flutter.

## 0.55.1

### Fixed

- The release-set rules read the manifest's member directories against the
  workspace folder holding the repository (its nearest
  `buildkit_master.yaml`), not the Tom root: in a workspace folder below the
  root every member was reported missing.
- `release.archive-ignores` reads the dry run of current pub, which puts an
  explanation and blank lines between the warning and the file list: it
  named the explanation's first line instead of the file.

## 0.55.0

### Added

- The release-set rules (repository, opt-in through the setting `manifest`,
  a release-set manifest relative to the repository): `release.closure` (the
  members' dependency closure: forbidden names, unapproved workspace
  crossings, path mismatches, the manifest against the tree),
  `release.drift` (every member at the tree of the commit its version was
  published from, or acknowledged under `unpublished_drift:`) and
  `release.archive-ignores` (no tracked file dropped from a member's archive
  by a `.gitignore`, asked of `dart pub publish --dry-run`). The libraries
  behind them (`ReleaseManifest`, `checkReleaseClosure`,
  `computeReleaseDrift`, `checkPubArchiveIgnores`) moved here from
  tom_specs_clitool's gates (tom_specs checksplit5). `doc/check_runner.md`
  § The release-set rules documents them and the manifest.

## 0.54.0

### Added

- The pipeline schema (`buildfile.schema`, `buildkit :config-schemas`)
  knows a pipeline's `defaultArgs:` (a list, or one string of words), the
  arguments `%{args}` names when no words follow `--` (tom_build_base
  2.84.0).

### Changed

- `d4rt <script> [args...]` splits its arguments as a shell does
  (`tomSplitCommandWords`): a quoted word, such as a pipeline argument
  `%{args}` holding a space, reaches the script as one of `c.args`.
  AIBBAS-D4R-9. Requires tom_build_base ^2.84.0.

## 0.53.1

### Fixed

- `buildfile.schema` also judges the `buildkit.yaml` of the projects nested
  in the project's folder (an `example/`, a sub-package such as a Java
  client's `serverless/`): the project traversal visits no project inside
  another, so six project ids longer than the schema's eight characters and
  a stale schema line went unreported. Nested test fixtures (`test/`,
  `fixtures/`, `zom_*`) are left out by the new parameter `exclude`.
  AIBBAS-REP-14 (build_tom projectids).

## 0.53.0

### Added

- `locks.path`: every package an application's tracked lock takes by path
  (a path dependency or a `pubspec_overrides.yaml`) is recorded at the
  version its `pubspec.yaml` declares; `.stale` names the package, both
  versions and the repair (`buildkit :locks --upgrade --path <package>`, or
  `pub get` there). After a release of the path package
  `pub get --enforce-lockfile` refuses such a lock (the fleet builds of
  2026-12-29). `stalePathEntries` and `pathPackageVersion` read it.
  AIBBAS-LCK-22.
- `repairLocks` (and so `buildkit :locks --upgrade` and the `:pubget`
  pre-step) runs `pub get` in a lock with a stale path entry, after the
  hosted pass, and lists the entries that moved as
  `<name> <old> -> <new> (path)`. AIBBAS-LRP-9 (build_tom pathlocks1).

## 0.52.2

### Changed

- `libraryWithExecutable` names tom_webwork_testkit: the Webwork test kit
  the Webwork packages depend on as a library, whose
  `bin/webwork_coverage.dart` is a convenience CLI. Its lock stays ignored
  like any library's, and the lock policy (`locks.tracked`,
  `:locks --check`) no longer reports it as an application whose lock is
  ignored. AIBBAS-LCK-9 (build_tom libexe1).

## 0.52.1

### Fixed

- The `_ai` rules' todo corpus (`findCorpusFiles`, `corpus.dart`) leaves out
  the test fixture folders (`fixtures/`, `test/`) and the linked worktrees
  beside a main clone (`<clone>@<branch>`, its `.git` a file into
  `.git/worktrees/`): their `*.todo.yaml` are a test's input or a branch's
  copy, not live todo files. A release worktree with todo fixtures made
  AIBBAS-TRF-31 report `stranded` references. A session folder
  (`sessions/default@default`) is no worktree and stays. The Python guard
  (`_ai/schemas/todo_validation.py`) walks the same way. AIBBAS-TRF-43
  (build_tom trfwt1).

## 0.52.0

### Added

- `dartdoc.coverage`: a package's public-API documentation coverage is at or
  above the floor its settings state (`dartdoc.coverage: {floor: <percent>}`,
  a ratchet that only rises), and it enables `public_member_api_docs`. A
  package without a floor is not measured. It takes over tom_specs_clitool's
  `:gate-doc-coverage` and its manifest (AIBBAS-DCV-1..9; tom_specs
  checksplit4).

## 0.51.0

### Added

- `dart.shipped-paths`: every relative path literal in a shipped script
  (`example/`, `examples/`, `bin/`, `tool/`, `test/`) of a published package
  switched on (`enabled`) resolves inside the package, from the package root
  or the script's folder; files pub leaves out are not scanned, read as
  `dart.shipped-imports` reads them. It takes over tom_specs_clitool's
  `:gate-shipped-paths` (AIBBAS-SPA-1..17; tom_specs checksplit3).

## 0.50.2

### Added

- `docs.section-refs`: a file may declare its home document — in Dart a
  comment line `// Section references: <name>`, in Markdown
  `<!-- section-refs: <name> -->` — naming one document the rule accepts (a
  `<name>.md` file, a standard's numbering, a `namedDocuments` match). Its
  bare `§ n` references are then no `.bare` finding (a work-item number still
  is), and a citation attributed to no document goes to a home `.md` file
  (to nothing for a standard or configured name). A declaration naming
  anything else, or a second one, is `docs.section-refs.home` and leaves the
  file without a home. Rule version 2. AIBBAS-SRF-15, -16 (build_tom
  secrefshome1, for webwork secrefs1).

## 0.50.1

### Added

- `dart.format-package`: a `directories` entry starting with `../` is a
  directory outside the project, listed from disk and checked with the
  project: the Dart scripts a package runs as its programs, in a folder that
  is no project of its own (a harness's `tool/`). Its excludes match the path
  below that directory, and the setting joins the cache key (AIBBAS-DFP-7;
  tom_specs checksplit2).

## 0.50.0

### Added

- `dart.format-package`: every Dart file of a project switched on
  (`enabled`) is formatted, in its source directories (`directories`, default
  `lib`, `bin`, `tool`, `test`, `example`) and with generated kinds left out
  (`exclude`), committed or not; a project of Dart scripts without a pubspec
  is checked too, an unresolved package is `not-resolved`. It takes over the
  formatting gate `tomspecs :gate-format` held for the TomSpecs packages
  (AIBBAS-DFP-1..6; tom_specs checksplit2). `dart.format` keeps checking only
  the changed files everywhere; both share `formatFindings`.

## 0.49.4

### Fixed

- `docs.section-refs`: in Markdown a configured specification name
  (`namedDocuments`, `SOM §11.9`) is attributed to nothing, as a standard's own
  numbering is, and so is the run of citations after either (`SOM §11.4,
  §11.11`, `RFC 2045 §5.1 and §5.2`). Before, such a citation was taken for the
  citing document's own section and reported as `missing-section`
  (AIBBAS-SRF-14; tom_specs secrefs1).

## 0.49.3

### Fixed

- The D4rt bridges of dcli (`lib/src/d4rt/bridges/dcli_bridges.b.dart`)
  follow `dcli_core` 10.4.1 (`RestoreFileException` with `actionError`,
  `actionStackTrace`, `restoreFailures`, `backupDirectory`), and the package
  requires it (`dcli_core: ^10.4.1`): a library's lock is not tracked, so the
  bridges were current on a host whose lock still held 10.4.0 and NOT CURRENT
  on one that had resolved 10.4.1 (`:regenerate --check` differed per host).

## 0.49.2

### Fixed

- `publishedListing` reads a package's pub.dev answer again once when the pub
  cache holds a version the kept answer lacks (a release fetched since by
  another package's `pub get`), so `locks.current`, `:locks --upgrade` and
  the lock repair right after a release see it within the cache's hour too.
  `HttpPubDevIndex` takes `pubCacheFolder` (default `defaultPubCacheFolder()`:
  `PUB_CACHE`, else `~/.pub-cache`, `%LOCALAPPDATA%\Pub\Cache` on Windows)
  and answers `pubCacheVersions`. AIBBAS-LCK-21.

## 0.49.1

### Fixed

- The buildkit.yaml schema declares `d4rtgen: stableCallbackWrappers`
  (boolean, default false), which tom_d4rt_generator 1.86.0 reads and the
  Flutter twins set; `additionalProperties: false` refused it. AIBBAS-VAL-9.

## 0.49.0

### Fixed

- `assessLock`: a third-party dependency that a newer `tom_*` version needs
  newer than the lock resolves holds the resolution only when something keeps
  it — the package's own constraint on it, or a locked package outside what
  `pub upgrade --unlock-transitive <package>` frees whose constraint excludes
  every version that would do. Otherwise the resolution is stale, so the lock
  repair moves it instead of reporting it HELD (tom_d4rt_dcli 2.12.3 needing
  pubspec_manager ^4.2.0 in the tom_brain locks). AIBBAS-LCK-19, AIBBAS-LCK-20
  (a recorded index of tom_brain_access's lock).

## 0.48.0

### Changed

- `docs.source-paths`: a `**Source:**` pointer also resolves against its
  document's own folder (a sibling document, `x.md`), before the repository,
  the Tom root and `roots`.
- `docs.source-paths`: changelogs are left out by default
  (`defaultSourcePathExcludes`: the link rules' excludes plus `CHANGELOG.md`):
  a changelog records paths of its time. AIBBAS-SRC-9, AIBBAS-SRC-10; the
  second document of AIBBAS-SRC-6 is a `doc/` note instead of a changelog.

## 0.47.0

### Changed

- The cache of pub.dev's answers (`HttpPubDevIndex`, `~/.tom/cache/pub_dev/`)
  keeps a package's answer for an hour (`pubDevCacheLifetime`) instead of the
  whole day, so a release made since is seen at the latest an hour later; an
  older answer of the same day still serves when pub.dev cannot be reached.
- `publishedListing`: a lock resolving a version the cached answer lacks has
  the package read again once (`HttpPubDevIndex.refresh`); the lock currency
  (`locks.current`, `buildkit :locks`) reads its listings through it.
  AIBBAS-LCK-18. The `locks.sdk` test is AIBBAS-LCK-17 (its id was used
  twice).

## 0.46.0

### Added

- `bundle-native:` of `buildkit.yaml` (`BundleNativeConfig`,
  `BundleNativeFile`): the native binaries `buildkit :bundle-native` places
  in a macOS application bundle — each file's source in the binaries layer
  (`{platform}` the host's), its folder in the bundle, its ad-hoc signing
  identifier, `optional` and `fresh`; `root` and `debug`. Read typed, its
  problems reported, declared in the schema. AIBBAS-BNC-1..3.

## 0.45.0

### Changed

- `docs.api-signatures` compares the quotes it took for usage samples: a line
  ending in `;` no longer makes a fence a sample, so summaries that end every
  quoted declaration with `;` are held to the code. A fence is a sample when it
  has a body, holds only `import` lines, or parses as statements of which one
  does something; `this` / `super`, a bare `const X(...)` or `X()` and a
  `final T name;` without a value stay quotes. A `typedef` under a type heading
  is held to the export, a type quoted whole to its modifiers and members, a
  `typedef X =` line continues on the next. Generated `*.b.dart` libraries are
  not read. AIBBAS-APS-9..10.

## 0.44.0

### Added

- The build and generated output rules: `dartdoc.build` (`dart doc` builds
  silently and every link lands in a dependency; opt-in), `generated.analyze`
  (the generated files the analysis options exclude are analyzed),
  `dart.compiles` (`dart analyze` of `lib` and `test` reports no error;
  opt-in), `dart.shipped-imports` (a published package ships no import of a
  file outside it) — run class `project` — and `dart.downstream` (the
  configured consumers of the workspace still analyze; run class
  `workspace`). `generated.fresh` runs a package's own registered generators
  (`generators`) and compares their outputs. The ports of tom_core's
  `check_dartdoc_build.py` with `dartdoc_links.py`,
  `check_reflection_artifacts.py`, `package_compile_guard.dart`,
  `check_shipped_imports.py`, `check_generated_resource_tables.py` and
  `check_downstream_consumers.py`. AIBBAS-DDB-1..12, AIBBAS-GAN-1..7,
  AIBBAS-DCO-1..8, AIBBAS-SHI-1..10, AIBBAS-GFT-1..8, AIBBAS-DWN-1..7.

## 0.43.0

### Added

- The section, path and file rules: `docs.section-refs` (a `§ n` reference
  names a document and a section it has; the guidelines' `[file.md § n]` rule
  headings name a file the guideline reader finds and a section it has),
  `docs.source-paths` (a `**Source:**` pointer resolves), `docs.toc` (a table
  of contents lists the document's headings, in order), `files.svg-wellformed`
  (an SVG is well-formed XML) — run class `repository` — and
  `docs.line-citations` (a comment, figure or guide names a thing, not a line
  number), `docs.readme-status` (a README's stated version is the pubspec's
  and it states no test count), `pubspec.boilerplate` (no generator
  placeholder or tutorial commentary) — run class `project`, opt-in with
  `enabled: true`. The ports of
  tom_core's `check_section_refs.py`, `check_section_numbers.py`,
  `check_doc_source_paths.py`, `check_source_citations.py`,
  `check_doc_tocs.py`, `check_figure_wellformed.py`, `check_readme_status.py`
  and `check_pubspec_boilerplate.py`. AIBBAS-SRF-1..12, AIBBAS-SRC-1..8,
  AIBBAS-LCI-1..11, AIBBAS-TOC-1..8, AIBBAS-SVG-1..6, AIBBAS-RST-1..7,
  AIBBAS-PBP-1..7.

### Fixed

- `links.anchor`: an `<a id>` or DocSpecs id written inside a fenced code
  block no longer counts as an anchor the document defines.

## 0.42.0

### Added

- A JSON Schema validator (library `json_schema.dart`): Draft 7 and Draft
  2020-12 with `$dynamicRef` / `$dynamicAnchor`, the unevaluated keywords and
  `$id` / `$anchor` resolution, with python-jsonschema's semantics (the same
  errors at the same instance paths in the same words) and a registry of
  vendored schemas resolved by `$id` offline, the Draft 7 and 2020-12
  meta-schemas bundled. Proved against jsonschema 4.26 on the OpenAPI 3.1,
  JSON Schema 2020-12 and AsyncAPI 3.0.0 meta-schemas. AIBBAS-JSV-1..14,
  AIBBAS-JSP-1..2.
- `files.json-schema` (repository): every tracked JSON or YAML file that
  names a JSON Schema (the yaml-language-server line or a top-level
  `$schema`) validates against it; every JSON Schema is held to its dialect's
  meta-schema. AIBBAS-JSR-1..5.

### Changed

- `ai.shape` and `ai.quest-records` validate with the new validator: the
  todo schema in Draft 7 with the `date` format, the quest schema in 2020-12
  without the translation of `package:json_schema`'s errors, which is now a
  dev dependency (the cross-check of the todo validator's verdicts).

## 0.41.0

### Added

- The rules of Dart in documents (R-API, run class `project`):
  `docs.dart-blocks` (every ```` ```dart ```` fence analyzed in a generated
  scratch package: it parses, its framework names resolve, and the fences
  marked `complete`, `intended` or `quote` hold to their claim; opt-in with
  `enabled: true`), `docs.dart-samples` (a constructor call matches the
  declared constructor), `docs.error-keys` (error keys raised, documented and
  tested agree) and `docs.attributions` (prose naming a source file names
  only types that file declares). The ports of tom_core's
  `check_doc_dart_blocks.py`, `check_doc_samples.py`,
  `check_doc_error_keys.py` and `check_doc_attributions.py`.
  AIBBAS-DBL-1..13, AIBBAS-DSA-1..12, AIBBAS-ERK-1..10, AIBBAS-ATT-1..9.

## 0.40.0

### Added

- The document inventory rules (R-API, run class `project`):
  `docs.overview-types` (a module document's Overview table names every type
  its module exports), `docs.class-inventory` (a marked class inventory lists
  the classes of its folder), `docs.test-inventory` (a registered document
  lists its folder's test files; a counting summary mirrors it),
  `docs.kinds` (a Kind column names what Dart declares),
  `docs.module-dependencies` (a module document's Dependencies table is the
  module's imports) and `docs.dependencies` (a package document names every
  declared dependency). The ports of tom_core's
  `check_doc_overview_types.py`, `check_doc_class_inventories.py`,
  `check_test_inventories.py`, `check_doc_kinds.py`,
  `check_module_dependencies.py` and `check_doc_dependencies.py`;
  `DeclarationKinds`, `declarationOf`, `moduleSource` and `packageNamed`
  read declarations, forwarding libraries and packages by name.
  AIBBAS-DIN-1..12.

## 0.39.0

### Added

- `docs.api-summary` (R-API): a package's `doc/api/` against its public API.
  The names are `buildkit :apisummary`'s check (`checkApiSummary`,
  `apiSummaryFilesOf`, moved here from tom_build_kit with the export reader
  `exportedSymbolsOf` / `exportedTopLevelOf`): `.missing`, `.stale`.
  `alsoFrom` counts the API of re-exported packages as the package's own.
  With `modules: {layer, topLevel?}` the conventions of a reference organised
  by module (`checkApiReferenceModules`): one summary per module, the index,
  full `Source:` lists, every type, function, enum and member named; `--fix`
  writes what they miss (`fillApiReference`). The ports of tom_core's
  `check_api_reference.py` and `fill_api_reference.py`. AIBBAS-APS-1..6.
- `docs.api-signatures` (R-API): every signature a summary quotes in a
  ```` ```dart ```` fence agrees with the analyzer's element model of the
  package (`checkApiSignatures`, `Tally`). The port of tom_core's
  `check_api_signatures.py`. AIBBAS-APS-7..8.
- `analyzer` is a direct dependency (it was resolved through tom_build_base).

## 0.38.0

### Added

- The targeted lock repair: `repairLocks` and `repairLocksBelow` run
  `dart|flutter pub upgrade --unlock-transitive <the stale tom_* packages>` in
  each lock with a stale `tom_*` resolution (against pub.dev), never a plain
  `pub upgrade`, `--major-versions` or a deleted lock; held resolutions are
  reported, not tried; a package reaching a moved one by `path:` follows.
  Results per package `moved` / `held` / `failed`, the summary
  `locks: <n> moved, <m> held`; library locks by default, tracked ones on
  request; offline nothing runs. AIBBAS-LRP-1..8.

## 0.37.0

### Added

- A custom tester (`testkit: testers:`) may run programs one by one: `each:`
  with its `build:` and `env:`, instead of `tool:` or `command:`. Exactly one
  of the three; `build:` and `env:` go with `each:`, and `report:`,
  `report-path:` and `args:` do not. The entries of `testkit: each:` and a
  tester's `each:` are one definition, `eachEntries`. AIBBAS-VAL-8.

## 0.36.0

### Added

- `testkit: each:` in buildkit.yaml's schema: testkit's per-file runner, in
  place of `runner:` and `command:`. After `build:`, each entry runs its
  `command:` once for every file its `files:` globs match, or once without
  `files:`, and records one test per run by its exit code, named by `name:`
  (default `{file}`; `{file}` and `{file-name}` in the command and the name).
  `each:` beside `runner:`, `command:`, `report:`, `report-path:`, `filter:`
  or `binaries:` is refused. AIBBAS-VAL-7.

### Fixed

- The schema validator resolves a `$ref` that steps into a definition
  (`#/definitions/runnerTemplate/properties/build`): a `testkit:` section
  with `build:`, `env:` or `binaries:` no longer stops the check with
  "unknown $ref".

## 0.35.3

### Changed

- The D4rt bridges are regenerated with tom_d4rt_generator 1.85.0; the
  generated comments above the generic constructor factories no longer carry
  the `RC-2` label. No change in behaviour.

## 0.35.2

### Added

- `docs.api-names` judges members against their type (`members: true`): a
  type index of the workspace's library code and the SDK's `dart:` libraries
  (`DartTypeIndex`, `maskLiterals`, `sdkLibraryRoot`) walks a type's
  supertypes, mixins, interfaces and extensions; `Type.member` of a type that
  lacks the member is `docs.api-names.member`, and so is a row of a member
  table (`Member`, `Method`, `Field`, ... as the first header cell) its
  owners — the types its lead-in and heading name — do not declare; a record
  document (`<!-- record: ... -->`) is not judged. `existence: true`: an
  existence table (`Implemented`, `Ships`, ... column) denying a declared
  type is `docs.api-names.denied`. `history: {sections, keep}`: history
  sections are not read. The ports of tom_core's `check_member_attributions.py`
  and `check_unimplemented_claims.py`. AIBBAS-APN-2..12.
- `docs.api-names` reads a span with type arguments or arguments by its name
  (`TomList<E>`, `TomStore.open(path)`) and a family by its prefix
  (`TomAnimated*`, `TomCupertinoForm…`): some code name must start with it
  (tom_core's `check_doc_phantom_names.py`). AIBBAS-APN-1.
- A `documents` entry may name files by a `*` in its last segment
  (`documentFiles`, `globFiles`). AIBBAS-APN-11.

## 0.35.1

### Changed

- A failing `checks: tools:` rule's message ends with the program's last line
  (the console report shows messages, not evidence); the evidence keeps its
  last twenty lines. AIBBAS-TRU-2.

## 0.35.0

### Added

- `checks: tools:` rules: a program of a project's `tools:` section run as a
  rule of `buildkit :check` with the arguments that make it check (exit 0
  passes; another exit is the finding `<rule>.failed` with its last lines and
  the repeat command), declared at the project, repository or workspace
  level like a script rule (`project:` names the program's project above the
  project level). `ToolRuleDeclaration`, `ChecksConfig.tools`,
  `WorkspaceModel.toolRules`, `ToolRule`, `toolRulesOf`; the schema's
  `toolRule`. AIBBAS-CHK-7, AIBBAS-TRU-1..3.
- `regenerate:` entries: the kinds `sources` (derived source copies) and
  `docs` (generated documents); a glob may open with `../` to name files of
  another project of the same repository (`regenerateGlobError` refuses an
  absolute glob, a `..` inside one and `../` without a folder; `siblingBase`
  answers the folder a sibling glob lies in). AIBBAS-RGN-5.

## 0.34.0

### Added

- Companion apps take `drive-report:`: the file the drive command writes its
  package:test JSON report to (`--file-reporter json:<file>`, one per driven
  file); the results are read from there and the command's output, the file's
  log, stays readable.

## 0.33.1

### Added

- `buildkit.yaml` takes `publish: accepted-warnings: [{contains, reason}]`:
  the warnings of `pub publish --dry-run` a package carries on purpose
  (`buildkit :publish`). Schema only; AIBBAS-VAL-6.

## 0.33.0

### Added

- Test profiles take `files:` (the test files a run is given, globs relative
  to the project, instead of every test of the project; not with a family)
  and `concurrency:` (how many test files run at once). AIBBAS-TPR-5.
- `companion-app:` takes `run-id:` (the run's id, `{date}` its start minute;
  default `{date}`) and `logs:` (the run's log folder with `{profile}` and
  `{id}`; default `testlog/families/companion_{profile}_{id}`);
  `defaultCompanionRunId` and `defaultCompanionLogs` name the defaults. The
  schema names `{base}`, `{out}` and `{id}` for the drive command.
  AIBBAS-TFM-8.
- Run profiles take `before:` (shell commands run first, the run stopping at
  the first that fails) and `dir:` (the folder the program runs in, relative
  to the project, for an app nested in it). AIBBAS-PRF-7.

## 0.32.0

### Added

- `ScriptEngine.extend(ScriptEngineExtension)`: a tool built on this package
  adds its own bridges to the engine's one interpreter and the library URIs
  its scripts import them from (`ScriptEngine.scriptImports`;
  `checkScriptImports` accepts them). Registered at once when the interpreter
  exists, else when it is created; one extension per name. tomspecs runs its
  scripted checks this way. AIBBAS-D4R-11.

## 0.31.0

### Added

- A rule may declare a repair: `CheckRule.fixes` and `CheckRule.fix`, which
  answers a `RuleFixResult` (the files written, the notes left for a human).
  `CheckOptions.fix` runs the repairs of the selected items before they are
  checked, so the report shows what is left; `CheckRun.fixes` lists them.
  `ai.claims` repairs the `ACTIVE SET` headers (`repairHeader`) and
  `ai.dispatch` resets abandoned `in-progress` marks (`resetStatus`): the two
  passes of the guard's `--fix`. AIBBAS-CRN-18, AIBBAS-TCL-39, AIBBAS-TDP-16.

## 0.30.1

### Added

- `buildkit_master.yaml` takes `build-baseline: {dart, flutter}`: the exact
  SDK versions every build host builds with (buildkit's binaries builds
  refuse a host that differs). Schema only; AIBBAS-VAL-5.

## 0.30.0

### Added

- The rule `files.tracked-generated` (`TrackedGeneratedRule`, in
  `builtinRules`; repository level, our own repositories only): no tracked
  test log (`testlog/`, `testlogs/`) and no platform file Flutter generates
  (`Generated.xcconfig`, `flutter_export_environment.sh`, `ephemeral/`, the
  plugin registrants). The rules for pull and reconcile, rules 1 and 2 (the
  root's `repo_skills.md` § 2.4). The registrants are the fork-only kinds of
  the shared build-artefact list (`.tom/build_artefacts.yaml`).

### Removed

- `isApplicationDirectory`: nothing used it; the lock policy's
  `applicationsOf` tells an application from a library.

## 0.29.0

### Added

- `BuildArtefacts`: the build-artefact kinds of the rules for pull and
  reconcile (the root's `repo_skills.md` § 2.4, rule 7), read from the Tom
  root's `.tom/build_artefacts.yaml` (built in when a tree has none):
  version stamps, D4rt bridges, reflection files and segment manifests, a
  library's lock, an application's lock on a peer, the Flutter plugin
  registrants in a fork. `kindOf(path, peer:, fork:, library:)` classifies a
  file; `isApplicationDirectory` tells an application package from a
  library.

## 0.28.0

### Added

- The rule `locks.sdk` (`LocksSdkRule`, in `builtinRules`): an application's
  SDK minimum in `pubspec.yaml` (`environment:` `sdk:`, `flutter:`) is not
  below what its tracked `pubspec.lock` needs (`sdks:`); below it,
  `pub get --enforce-lockfile` fails on SDKs the package claims to support.
  `sdkLockFindings` is the comparison.

## 0.27.1

### Fixed

- A `checks: exceptions:` entry of a project's `buildkit.yaml` covers every
  finding of the project's own items, also one in a document outside the
  project's folder that a rule judges for it (a specification
  `docs.api-names` reads, webwork doccheck1); before, such a finding was never
  covered and the exception reported stale. A `path` is still relative to the
  file's folder and names such a document with `..`. An exception still never
  covers another project's items.

## 0.27.0

### Added

- The test families of `buildkit.yaml` (build_tom 04_wst9), typed and
  declared in the buildkit schema: `conformance:` (`ConformanceConfig`: the
  corpus, a runner per language, the parity table with `runnersFor`),
  `golden:` (`GoldenConfig`: a writer per language, the reference writer)
  and `examples:` (`ExamplesConfig`: commands, expected output, exit codes,
  placeholders) on `ProjectConfig`; the test-profile keys `memcheck:`
  (`MemcheckTarget`), `companion-app:` (`CompanionApp` with its stages and
  their D4rt `skip:` callbacks, the idle watchdog) and `platform:`
  (`PlatformTarget`: a Linux container or Windows under Wine) on
  `TestProfile` (`runsFamily`). A profile runs one family. Tests
  AIBBAS-TFM-1..7; doc/test_families.md.

## 0.26.0

### Added

- `package:` of `buildkit.yaml`, typed on `ProjectConfig.package`
  (`PackageConfig` with `VsixPackage`, `DebPackage`, `MsixPackage`,
  `MacosPackage`) and declared in the buildkit schema (build_tom 04_wst8).
- `release:` of `buildkit_master.yaml`, at its top level
  (`WorkspaceConfig.release`) and in each `scopes:` entry
  (`RepositoryScope.release`): named `ReleaseEntry`s of the kinds
  `snapshot`, `apt`, `vsix` and `website`, each kind's keys checked by the
  reader and declared in the master schema. Tests AIBBAS-PKR-1..5.

## 0.25.0

### Added

- The build, run and bench sections of `buildkit.yaml`, typed on
  `ProjectConfig` and declared in the buildkit schema (build_tom 04_wst7):
  `build-profiles:` (`BuildProfile`: shell steps, env, outputs),
  `application:` (`ApplicationConfig`: name, Dart entry, platforms, bundled
  files, output folder), `run:` (`RunProfile`: target or command, device,
  configuration, args, env) and `bench:` (`BenchEntry`: a command whose
  output carries `[PERF]` lines). Tests AIBBAS-PRF-1..6.
- A project's `pipelines:` declared in the buildkit schema, with the
  workspace's declaration (`pipelines_schema.dart`, shared by both schemas).

### Fixed

- A pipeline step may be a D4rt script (`d4rt <script>`) in the schemas of
  both build files; the step handler ran it, but `buildfile.master-schema`
  refused it.

## 0.24.0

### Added

- The `regenerate:` section of `buildkit.yaml` (`RegenerateEntry`,
  `regenerateKey`, `regenerateKinds`), typed as `ProjectConfig.regenerate`
  and declared in the buildkit schema: a project's generated artefacts other
  than its D4rt bridges and reflection files, each with a kind (`fixtures`,
  `schemas`, `openapi`, `migrations`, `assets`), its inputs and outputs
  (globs relative to the project) and its generator (a `command:` or a
  `tools:` program with `args:`), with an optional `check:` command;
  `buildkit :regenerate` runs them (build_tom 04_wst6). Tests
  AIBBAS-RGN-1..4.

## 0.23.0

### Added

- The `_ai` scope of `:check`: the todo-corpus guard of `_ai/schemas` as rules
  of the AI state's repository (`repository`, kind `ai`), one per pass —
  `ai.shape`, `ai.references`, `ai.claims`, `ai.quotations`, `ai.scope`,
  `ai.artefacts`, `ai.dispatch`, `ai.ownership`, `ai.blocking`, `ai.layout`,
  `ai.quest-records`, `ai.releases`, `ai.releases-advisory` — and the three
  that judge a commit: `ai.commit-scope`, `ai.commit-guard`,
  `ai.commit-guard-advisory`. The engines are pure functions over an
  `AiCorpus` (on disk, or blobs of the git index), with the guard's `--fix`
  repairs as `repairHeader` and `resetStatus`. Same findings as the Python
  guard on the live corpus. The guard's suites ported: AIBBAS-TSH, TRF, TCL,
  TQU, TSC, TAR, TDP, TOW, TBK, TLY, TQR, TRL, TCS, TGD; the parity runners
  (`*_parity_test.dart`, AIBBAS-TPA-1) write the live findings for the
  parity period of the `_ai` hook.
- `CheckSelection.scopes`: only the items whose scope is at or below a path
  (`--scope _ai`); `CheckSelection.staged` and `CheckRule.staged`
  (`StagedUse.skip`, `judge`, `only`): a staged run judges the commit being
  made with the rules that judge a commit, `ScopeSnapshot.staged` tells them,
  and nothing is cached (AIBBAS-CRN-16).
- Depends on `json_schema`: `ai.quest-records` validates each `quest.yaml`
  against the quest schema with it.

## 0.22.0

### Added

- `generatedKinds`, `generatedKindOf` and `generatedKindById`: the kinds of
  tracked generated files and the steps that write them, one table in the
  model (D4rt bridges, reflection seeds and segments, version stamps,
  build_runner output, buildkit's build state, Dart, CocoaPods and npm lock
  files, Flutter plugin registrants). A kind names its freshness rule where
  one exists (`generated.fresh` for bridges and reflection files). Tests
  AIBBAS-GEN-1..3.

## 0.21.0

### Added

- The buildkit schema's `d4rtgen` section declares `omitDeprecatedBefore`, a
  version string (`major.minor.patch[-prerelease]`): tom_d4rt_generator
  1.82.0 leaves out what was deprecated before it. Test AIBBAS-SCH-6.

## 0.20.0

### Added

- Seven rules ported from the agent container's `_bin` documentation and
  code checks (doc/check_runner.md, Committed files and code patterns):
  `docs.runner-output` (project: no runner output tracked under a package's
  `doc/`), `docs.docspecs` (repository: a document declaring a DocSpecs
  schema validates against it, by `tom_som_dart_runtime`'s validator),
  `docs.table-paths` (workspace: the paths a configured table column names
  exist), `files.machine-paths` (repository: no tracked file names an
  absolute path of one fleet machine), `code.forbidden-patterns` (project:
  a configured code shape is used only by its owners), `code.analyzer-excludes`
  (project: an analyzer exclusion of the package's own `lib/` says what it
  hides) and `code.generator-skew` (workspace, warnings: a bridge consumer
  behind the newest bridge generator; mixed stamps only with
  `mixedWriters: true`). Tests AIBBAS-CAR-1..20, AIBBAS-DOC-13 (webwork's
  overview bullets as an R-API document), AIBBAS-MRK-11 (webwork's wave
  counts as R-FIG figures over the feature list's rows).
- `gitTrackedFiles` and `readTrackedText`: the tracked files of a folder and
  their text, shared by the rules that judge what a commit carries.

### Changed

- Depends on `tom_som_dart_runtime` ^1.35.0 (the DocSpecs validator); the
  SDK floor is 3.11.4.
- `tableColumn` reads the document's first table when neither a marker nor a
  heading names one.
- `retired.build-references` reads its files through `gitTrackedFiles`.

## 0.19.0

### Changed

- The fork rules read the fork registry through the model: tom_build_base
  2.76.0's `RepoEntry` carries a fork's `upstream`, `license`, `package` and
  `consumers`, a workspace rule's scope its view's entries
  (`RuleScope.entries`), and `ForkEntry.fromEntry` rebases one to its
  workspace folder (`scopeRepos`); `readRepos` is gone. The fork keys are no
  unknown-key notes any more.

### Added

- `WorkspaceModel.forks`; the model JSON gives a fork repository its `fork`
  record (upstream, licence, package, consumers; AIBBAS-MJS-4).

## 0.18.0

### Added — the repository, build-file and todo rules of the `_bin` checks

- The fork registry as data: `forks.pins` (workspace) holds the fork entries
  of `repos.yaml` (`upstream`, `license`, `package`, `consumers`) and the
  pubspecs that take them to each other, both ways; `forks.names` (workspace)
  asks GitHub that each fork's name resolves to itself. Ported from
  `check_fork_pins.py` and `check_fork_names.py`.
- `buildfile.schema` (project) and `buildfile.master-schema` (workspace):
  `buildkit.yaml` and `buildkit_master.yaml` name and validate against their
  schemas (`check_buildkit_schemas.py`).
- `tests.clone-root` (project): build-tool tests take the workspace clone
  (`check_build_tool_test_roots.py`).
- `retired.build-references` (repository): nothing names or is a file of
  the retired build stack (`check_build_cleanup_references.py`; its allowlist
  is `checks:` exceptions).
- `versions.stamp` (project): a version stamp states the pubspec's version
  (`check_version_stamps.py`).
- `quests.records` and `quests.short-descriptions` (repository, `ai`): a
  quest's progress and documentation-update records, its short description
  and its repositories line, the names read from the composed `repos.yaml`
  view (`check_quest_records.py`).
- `todos.model-schema` (project) and `todos.blocks` (repository, `ai`,
  warnings): the todo model against the todo schema, and blocked todos whose
  conditions are met (`check_todo_model.py`, `check_todo_blocks.py`;
  suggested todos are no live todos).
- A repository rule's `repositoryKinds` names the Tom root's own repository
  `root`.
- Tests AIBBAS-FRK-1..9, AIBBAS-REP-1..12, AIBBAS-QTD-1..12, AIBBAS-CRN-15.

### Fixed

- A repository scope's exceptions are relative to the scope's folder even
  when the same `buildkit_master.yaml` holds workspace-level exceptions too
  (the first level read decided the folder for both).

## 0.17.0

### Added — the current-state rules and the project-id rules

- `docs.as-is` (project): a package's shipped text (`lib/`, `doc/`,
  `README.md`) names no work item — quest todo ids, ALL-CAPS and hyphenated
  plan ids, pointers at plan rows — and narrates no history; a closed
  vocabulary (`knownStems`, `knownCaps`, `extraStems`, `extraCaps`), code
  spans and code in doc comments left out, ids a document defines itself
  read as is. Ported from tom_core's `check_comments_read_as_is.py`.
- `docs.no-ai-citations` (project): a package's shipped text cites no `_ai`
  path and no quest document by name (`aiFolders`, `runtimePaths`,
  `runtimeNames`); a layout description is no citation. Ported from tom_core's
  `check_doc_ai_citations.py`.
- `project.id` (project) and `project.id-unique` (workspace): a project's
  `project_id` matches tom_build_base's `projectIdPattern` and its custom
  natures theirs; no id or name is used twice and no id is a quest key.
  `identityFindings`, `questKeys` and `IdentityFinding` move here from
  tom_build_kit, which lists the same findings with `:projects --check-ids`.
- `RuleScope.projects`: a workspace rule's scope carries the identity of every
  project the model discovered (`ProjectIdEntry`).
- A project rule's `RuleTarget.repositoryKinds` selects the projects of those
  repositories.
- `RuleCannotRun` is exported.
- Tests AIBBAS-CUR-1..10 and AIBBAS-PID-1..6.

### Changed

- The `buildkit.yaml` schema takes the `project_id` pattern from
  tom_build_base's `projectIdPattern` (`buildkitSchema` is no longer `const`).

## 0.16.1

### Fixed

- The generated D4rt bridges (`lib/src/d4rt/bridges/*.b.dart`) are back in
  their generator's layout; 0.16.0 shipped them reformatted (the same code).

## 0.16.0

### Added — the marker rules R-FIG, R-IDX and the instruction rule R-PRE

- `docs.figures` (R-FIG, repository): the number after a
  `<!-- figure: <query> -->` marker is the count of the query's items; named
  figures and `sum` for totals.
- `docs.index` (R-IDX, repository): the region between
  `<!-- index: <query> -->` and `<!-- /index -->` lists the query's items, no
  more, no fewer; `column`, `multiset`, `words`, `contains`.
- The query language: `files`, `dirs`, `matches`, `captures`, `distinct`,
  `todos`, `rows`, and `<query> among <query>`, paths from the document,
  `@repo/`, `@root/`.
- `docs.prerequisites` (R-PRE, repository): an instruction that sets a
  variable named like a secret names one a `prerequisites.yaml` offers;
  `instructions` rules say what must stand around an instruction (the
  `GITHUB_TEST_TOKEN` instruction check, ported).
- check_credential_instructions.py's tests, tom_core's demo counts and
  webwork's amendment ledger as marker instances (AIBBAS-MRK-1..10).
- `doc/check_runner.md` indexes and counts the builtin rules with markers.

## 0.15.1

### Changed

- The document rules are in the `docs` group: `config.reference` is
  `docs.config-reference`, `api.names` is `docs.api-names` (`--rule config`
  selected the configuration reference beside `config.schemas-fresh`).

## 0.15.0

### Added — the rule classes R-CFG and R-API

- `config.reference` (R-CFG, project): a package's configuration reference
  names every configuration name its code reads, and every environment
  variable it lists is read somewhere; environment lookups of every language,
  `envPrefixes`, `keySources` (with `case: screaming-snake`), the standard
  variables left out. The secrets manager's `config_lib.mjs` made general,
  its tests ported.
- `api.names` (R-API, project): the API names a package's documents (and
  configured specifications) give exist in the workspace's code
  (`.absent`, `.private`); vocabulary tables against a Dart enum or a JSON
  list (`.vocabulary`). Never cached: the vocabulary is the workspace's.
- Both on for every Tom library package; an application runs them once its
  settings name its documents (AIBBAS-DOC-1..12).
- `RuleInputs.pathParameters`: files and folders a rule's settings name join
  its cache key.
- `doc/configuration.md`: the configuration this package reads.

## 0.14.1

### Changed

- A held resolution whose blocker is the package's own constraint says so:
  `..., held by the package's constraint <name> <constraint>` (AIBBAS-LCK-15).

## 0.14.0

### Added — the lock policy

- `locks.tracked` (project): an application package (a tracked `bin/*.dart`,
  or a Flutter app with a tracked `lib/main.dart`) tracks its `pubspec.lock`
  (`.ignored`, `.untracked`); libraries, `zom_` fixtures, templates, test and
  example packages, the `tom_ai/xternal` forks and a library with a
  convenience executable are not judged.
- `locks.current` (project): no hosted `tom_*` resolution of an application's
  tracked lock is behind the newest pub.dev version its constraint allows
  (DP-part-rules-4); a newer version that needs something the lock does not
  resolve, or that another locked `tom_*` package excludes for good, holds
  it and is no finding. pub.dev is read once per run and kept
  for the day (`~/.tom/cache/pub_dev/`); offline the rule cannot run.
- The lock library both rules and `buildkit :locks` share: `parseLock`,
  `directConstraints`, `allows`, `comparePubVersions`, `assessLock`
  (stale and held, check_frozen_locks.py's discrimination on pub.dev's
  data), `PubDevIndex` (`HttpPubDevIndex`, `MapPubDevIndex`),
  `applicationsOf`, `walkLocks` (AIBBAS-LCK-1..15).
- `RuleCannotRun`: a rule that cannot judge its scope throws it; its item is
  reported `skip`, `cannot-run`, with the reason, and never cached.

## 0.13.0

### Added — `dartdoc.vanished-names`

- The repository-wide half of tom_core's `check_dartdoc_refs.py`, run class
  `repository`: in the doc comments of the repository's Dart packages, a
  bracketed public name (or `[Head.member]` of a declared or own-prefixed
  type, `ownPrefixes`) and a past-framed backticked name that appear nowhere
  in the repository's code or the packages' dependencies (looked up in the
  resolved packages' `lib/`, only for candidates). Which files it judges is
  driven by nature (Dart packages); `checks:` switches it off or tunes it
  (AIBBAS-VAN-1..6).

## 0.12.0

### Added — the link and reference rules

- `links.dead`, `links.absolute`, `links.guideline`, `links.reference`
  (tom_core's four kinds of `check_doc_links.py`) and `links.anchor` (a
  fragment needs a heading, an HTML id or a DocSpecs heading id), run class
  `repository`: a repository's tracked Markdown, one scan per batch shared
  by the five; a link into a repository `repos.yaml` lists but this host has
  not cloned is not judged; test fixtures excluded (`exclude`).
- `dartdoc.references` (project): `package:` URIs in doc comments resolved
  through the package's package config, and bracketed private names judged
  in their library and its parts; generated files and `doc-ref: ok` blocks
  skipped (AIBBAS-LNK-1..10).

### Fixed

- The 1 s limit of an eval callback counted the interpreter's cold start:
  an isolate's first condition (`true` included) failed on a loaded host
  (1005 ms measured). The first condition now warms the interpreter untimed.

### Changed

- A repository rule's snapshot holds the repository's files, its projects'
  included, and leaves its nested repositories out (it left the projects out
  before).
- `markdownAnchor` follows GitHub on rendered text: a link contributes its
  label, HTML comments and elements render as nothing, entities are decoded,
  runs of spaces are not collapsed.

## 0.11.0

### Added — the shared validations every project gets

- `dart.analyze` (project): `dart analyze --format=machine` once per Dart
  package, every error and warning a finding at its file and line (infos
  with `infos: true`); a package without resolved dependencies is
  `dart.analyze.not-resolved`.
- `dart.format` (project): only the Dart files changed against HEAD,
  generated kinds excluded (`exclude`), checked with `dart format
  --output=none --set-exit-if-changed`; never a whole package, never
  writing.
- `markdown.lint` (workspace): markdownlint-cli2 once per run with every
  changed Markdown file, from the workspace folder (its
  `.markdownlint-cli2.yaml`); installed once per host at the pinned
  `version` (0.25.0) in `<binaries>/npm/markdownlint-cli2-<version>/`, else
  `npx --yes markdownlint-cli2@<version>`.
- `generated.fresh` (project, `d4rt` / `reflection` packages): the generated
  files compared by content with what `d4rtgen --dry-run` and
  `reflectiongenerator --check` produce now.
- The runner hands a rule the files changed against HEAD
  (`RuleInputs.changedOnly`, `ScopeSnapshot.changed`, `changedMatching`),
  taken once per run, the cache key covering exactly them; `scopeFiles`
  inputs relative to the scope (AIBBAS-SHR-1..8).

### Changed

- `--changed` and the changed files leave unmanaged and tool-owned clones
  out (a tool's own checkout is no content of the workspace).

## 0.10.0

### Added — declared natures in the workspace file's schema

- `buildkit_master.schema.json` accepts `natures:` at the top level and in a
  `nested_tools:` entry (`natureDeclarations`: a name and its `when:`
  entries of `buildkit`, `file`, `pattern`, `key`, `in`, `dependency`), the
  declared natures of tom_build_base 2.75.0, which this release takes
  (AIBBAS-SCH-5). The project listing of the workspace model names them.

## 0.9.1

### Fixed — dart:io in scripts

- The engine's interpreter granted no permissions, so every script that
  imported `dart:io` (`File`, `Process`, `Platform`) failed with "Access to
  dart:io requires ...". A step script or a `:dcli` script now has
  filesystem, process, network and `Platform` access; during a read-only run
  (a rule script, an eval callback) the interpreter grants only reading
  files, so a rule script cannot write through `dart:io` either
  (AIBBAS-GRD-9).

## 0.9.0

### Added — the D4rt guards and helpers

- **Eval time limit:** an eval callback has one second (`evalTimeLimit`);
  one that takes longer is an error of its configuration file. One that
  never returns is ended by a watchdog isolate after `evalHangLimit`
  (10 s): the process exits 70 with the callback named (AIBBAS-GRD-1..2).
- **Read-only rule scripts:** a rule script (and an eval callback) calling a
  DCli operation that writes files or runs a process fails with the call
  named; step scripts keep them. The engine's interpreter (`GuardedD4rt`)
  wraps those functions, string-extension members and classes as the
  bridges register them (`dcliWriteFunctions`, `dcliWriteExtensionMembers`,
  `dcliWriteClasses`, `ReadOnlyScriptError`) (AIBBAS-GRD-3).
- **Item timeouts in `:check`:** every rule has a `timeout` (900 s,
  `defaultRuleTimeout`; `CheckOptions.itemTimeout` for a run). A worker
  answers item by item; one whose item does not answer in time is ended,
  the item reported `timed-out` (never cached, failing the run), the batch
  continued on a fresh worker. D4rt batches run in a worker isolate also
  with one job, so a hanging script is stopped (AIBBAS-GRD-4).
- **`ScriptEngine.runScript`:** a DCli script's `main` in the process's
  interpreter, with its arguments and an init source
  (`combineScriptSources`), for `buildkit :dcli` (AIBBAS-GRD-5).
- **`markdown(path)`** on `CheckContext`: the document's outline
  (`MarkdownOutline`: headings, links, fenced code blocks, anchors), parsed
  once per batch (`ScopeSnapshot.markdown`); bridges regenerated
  (AIBBAS-GRD-6, AIBBAS-MD-1..3).
- **Version skew:** the tool registers itself (`ScriptEngine.host`,
  `ScriptHost`); a script's `// requires: buildkit >= x.y` is checked before
  it runs (`needs buildkit >= x.y (this is buildkit a.b)`), and a facade
  member the tool lacks reads `needs a newer buildkit than a.b` instead of a
  missing-member error (`checkScriptRequirements`, `skewMessage`,
  `compareVersions`). A rule script's rule carries the host into the worker
  isolates (AIBBAS-GRD-7..8).

## 0.8.2

### Changed — on tom_todo_model 8

The constraint is `tom_todo_model: ^8.0.0`. tom_todo_model 8.0.0 removed
`TomTodoScope.project`: a todo's scope names its projects in
`scope.projects` only (the `_ai` corpus was migrated with it, format
version 16).

## 0.8.1

### Changed — strict analysis back on

`strict-inference`, `strict-raw-types` and the lint `prefer_single_quotes` are
on again. The D4rt bridges `buildkit :d4rtgen` writes into
`lib/src/d4rt/bridges/` are regenerated by tom_d4rt_generator 1.81.0, whose
files silence lints and what only the strict modes report, and whose output
verification no longer reads this package's analysis options. One raw `Map`
parameter in `lib/src/config/test_profiles.dart` is written
`Map<dynamic, dynamic>`.

## 0.8.0

### Added — test profiles

- The `test-profiles:` section of `buildkit.yaml`, typed (`TestProfile`,
  `ProjectConfig.testProfiles`) and declared in the schema: services from a
  Docker image (`ImageService`: args, ports, environment) or a Docker
  Compose file (`ComposeService`), their readiness (`ServiceReadiness`: an
  HTTP URL or a D4rt eval callback, with a timeout), `env:`, `tags:`,
  `exclude-tags:`, `zones:`, `path:` (`PathSetting`), `needs-token:`,
  `all-skipped:` and a `when:` callback; `parseDuration` (AIBBAS-TPR-1..4).
  `testkit :test --profile <name>` runs them.
- Eval callbacks have `succeeds(command, args)`: whether a command exits 0
  (`EvalContext.succeeds`, bridges regenerated).

### Changed — one interpreter per process

- `ScriptEngine` runs every script and eval callback of an isolate in one
  interpreter, created on first use: a script is parsed once per content
  hash and its program run again on that interpreter (`D4rt.parse`,
  `executeProgram`), instead of one interpreter per script
  (DP-part-runner-6). `ScriptEngine.interpreters` counts them
  (AIBBAS-D4R-10).

## 0.7.1

### Changed

- The schema's `test:` entry of `buildkit.yaml` is the test command testkit
  runs (`testkit :test`); buildkit has no `:test` any more.

## 0.7.0

### Added — the projects' own programs

- The `tools:` section of `buildkit.yaml`, typed (`ProjectTool`:
  entry point, description, inputs, outputs, freshness arguments;
  `ProjectConfig.tools`) and declared in the schema, with
  `testkit: testers:` (testkit's custom testers).
- `ToolCache`: a program compiled AOT on first use into
  `.dart_tool/buildkit/tools/` of the workspace folder, compiled again when
  its sources (and its path dependencies'), its pubspec or its lock change.

## 0.6.1

### Fixed — where a `:check` record is stored

- The record names each item's scope relative to its root, the workspace
  folder (`.` for the folder itself), as the result format says; it named
  them relative to the Tom root, so the result store looked for the project
  folders below the workspace folder twice, found none, and a run of project
  items only was stored nowhere (AIBBAS-CRN-14). Finding locations stay
  relative to the Tom root.

### Added

- `benchmark/d4rt_pilot.dart`: the D4rt pilot's measurement (a D4rt rule
  cold and warm against native Dart and Python; D4rt project rules over the
  workspace, batched per project with 1 to 8 D4rt workers, against one rule
  over all projects at a time).

## 0.6.0

### Added — D4rt inside the workspace tooling

- The library `d4rt.dart`: the source-based interpreter `tom_d4rt` with the
  bridges of the scripting facade, DCli and path (generated by
  `buildkit :d4rtgen`); `ScriptEngine`, one per isolate, created on first
  use, a script parsed once per content hash.
- The facade `scripting.dart`: `CheckContext`, `StepContext`, `EvalContext`,
  `ScriptProject`, `ScriptWorkspace`.
- Rule scripts declared under `checks: scripts:` (`ScriptRuleDeclaration`,
  `WorkspaceModel.scriptRules`, `ScriptRule`, `scriptRulesOf`); conditions
  as eval callbacks (`checks: when:`, a script's `applies:`;
  `CheckOptions.conditions`, `scriptConditions`); the pipeline step
  `d4rt <script>` (`d4rtStepHandler`).
- The check runner keeps its worker isolates for the whole run and sends
  D4rt batches only to `CheckOptions.interpreterJobs` of them; a batch's D4rt
  rules run after its native ones. `CheckRun.interpreterFirst` and
  `interpreterWarm` time the cold and warm D4rt items.
- `RuleTarget.scopes`, `CheckRule.usesInterpreter`, `CheckRule.condition`,
  `RuleSettings.when`.

### Changed

- `strict-inference`, `strict-raw-types` and the lint `prefer_single_quotes`
  are off: the generated bridges do not meet them yet.

## 0.5.0

### Added — the model as JSON and edits of the build files

- `modelToJson`: the workspace model as one JSON document (the root,
  workspace folders, repositories, projects with their effective navigation
  and rule settings, every build file with its content, the rules, the
  quests, the problems), and its schema `buildkitModelSchema`, written as
  `buildkit_model.schema.json` with the build files' schemas
  (`buildkitSchemaDocuments` now lists three documents and is `final`).
- `editConfigFile`: one edit (`ConfigEditOp.set`, `add`, `remove`) of a
  `buildkit_master.yaml` or `buildkit.yaml` at a JSON Pointer, comments and
  layout kept; an edit that brings in a schema violation is refused unless
  forced. `parsePointer`, `parseConfigValue`, `ConfigEditResult`.
- `validateSchema`: a value against a `SchemaDocument` (the draft-07
  keywords `SchemaNode` declares), each violation with its JSON Pointer;
  `plainJson` for YAML as read.

## 0.4.1

### Fixed — the project scope's `buildkit_master.yaml`

- `workspaceConfigs` reads the `buildkit_master.yaml` of the project scope
  (the buildkit workspace the model was discovered in) also when no
  `repos.yaml` lists its folder as a workspace: its `checks:` (settings,
  exceptions) were left out (AIBBAS-CFG-7).

## 0.4.0

### Added — the check runner

- The rule type (`CheckRule`: id, version, run class, target, declared
  inputs, parameters with their levels, severity, determinism, fingerprint)
  and the first rule, `config.schemas-fresh` (`builtinRules`).
- `CheckRunner`: items per rule and scope, cache keys over every declared
  input (content hashes on demand, kept by size and modification time), the
  verdict cache (every verdict, failing ones with their findings), batches
  per project spread over worker isolates (`jobs`), exceptions (excepted
  findings, `checks.stale-exception`, `checks.expired-exception`, a
  `buildkit.yaml`'s only for its project), `checks.not-allowed`, the
  selection (projects, repositories, paths, rules, `changed`), one record in
  the one result format (AIBBAS-CRN-1..13). `doc/check_runner.md`.

## 0.3.0

### Added — slice 2: the typed configuration

- `WorkspaceConfig` (`buildkit_master.yaml`) and `ProjectConfig`
  (`buildkit.yaml`): the sections the model knows typed (`navigation`,
  `checks`, `scopes`; a project's identity), every other section kept raw.
- Settings with their origin (`Setting`, `ConfigOrigin`: model default,
  workspace, repository scope, project): `navigationOf(project)`,
  `ruleSettings(rule, path, defaults: ...)`.
- The `checks:` section (`ChecksConfig`: settings, severity, `off` entries
  and exceptions, each with its required reason, optional `until` date or
  todo) and repository `scopes:` of `buildkit_master.yaml`; what breaks
  their rules is a `ConfigProblem` (`model.configProblems`).
- `model.workspaceConfigs`: the root's `buildkit_master.yaml` (the AI state
  and the root's repository) and every workspace folder's;
  `workspaceConfigOf(path)`.
- The configuration's types as Dart declarations (`SchemaNode`,
  `SchemaDocument`, `buildkitSchemaDocuments`), ported from the hand-written
  JSON schemas and extended with `checks:` and `scopes:`; `writeSchemaFiles`
  writes the JSON schemas from them.
- `ConfigEditor`: set, remove and append in a build file through
  `yaml_edit`, keeping comments and layout (an item appended to a block list
  is written in place, past yaml_edit's misplaced append).

## 0.2.0

### Added — the whole `repos.yaml` view

- `WorkspaceModel.entries`: every entry of the composed view, every host's,
  a workspace not cloned here included; `WorkspaceModel.unmanaged`: the
  paths `unmanaged:` lists.

### Fixed — an unmanaged clone in a hidden folder

- An `unmanaged:` path holding a clone is classed `unmanaged` also where the
  walk of the tree does not reach (a hidden folder, such as the
  `.tom_binaries` clone a VSIX packaging makes) (AIBBAS-WSM-17).

### Tests — proven against the Python readers

- AIBBAS-PYR-1..2 compare the model with the fleet skills' `repos.py` and the
  agent container's `_bin/workspace_repos.py` on a host's live tree: the
  entries of the view, and the clones class by class. Tagged `live-tree`;
  passed on mbp, bigbeast and legiondary01.
- The fixture's `_ai` mount is a symlink with a platform-form target, so the
  fixture suites pass on Windows too.

## 0.1.0

### Added — the workspace model, slice 1: layout and AI state

- `WorkspaceModel.discover(start)` finds the root (the Tom root, or a
  standalone workspace such as the build tools' workspace clone), composes
  the repositories from the `repos.yaml` files, and lists the projects of the
  project scope with tom_build_base's traversal, keeping each folder's
  natures and `buildkit.yaml` as the walk read them.
- The layout: `TomRoot`, `WorkspaceFolder`, `Repository` (with its release
  and run worktrees), `Project`, `ConfigFile`, `DiscoveryProblem`.
- The lookups: `projectById`, `projectAt`, `repositoryOf`,
  `workspaceFolderOf`, `files(glob, scope)`, `yaml(path)` (parsed once).
- The AI state, read on first use: the quests (`quest.yaml` and the
  descriptors in `quest_repos/`), the fleet setup (`.tom/fleet.yaml`), the
  todo corpus through tom_todo_model, the Markdown documents with their
  DocSpecs header.
- The library `package:tom_aibuild_base/d4rt.dart`, the place of the D4rt
  part; it exports the model for now.
