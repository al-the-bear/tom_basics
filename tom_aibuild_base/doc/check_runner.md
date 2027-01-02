# The Check Runner

`CheckRunner` runs the rules of the workspace tooling over a selection of the
workspace model in one pass and answers one record in the build tools' one
result format (tom_build_base `doc/run_records.md`). `buildkit :check` is its
command.

## Rules

A rule is a constant Dart object extending `CheckRule`:

| Member | What it declares |
| --- | --- |
| `id` | `<group>.<name>`, stable once released (`config.schemas-fresh`) |
| `version` | raised when what it checks changes; part of the cache key |
| `title`, `rationale` | what it checks and the guideline it enforces |
| `runClass` | `file`, `project`, `repository` or `workspace` |
| `target` | the repository kinds, project natures and file globs it applies to |
| `inputs` | the files it reads (globs relative to its scope, files relative to the Tom root, `scopeFiles` relative to the scope read whatever changed), the external tools it calls, whether it is deterministic, and `changedOnly`: it reads only those files of its globs changed against HEAD |
| `parameters` | each with its default and the levels (workspace, repository, project) allowed to set it |
| `severity`, `severityLevels` | its findings' severity and the levels allowed to change it or switch it off |
| `defaultOn` | on where it applies, or opt-in |
| `fingerprint` | what it depends on besides its files and version (the declarations it compares with) |
| `check(context)` | the findings on its scope |
| `fixes`, `fix(context)` | optional: a repair of its scope, run only on request (`CheckOptions.fix`, `buildkit :check --fix`); it answers a `RuleFixResult` with the files it wrote (relative to the Tom root) and the notes it left for a human |

Rules written as D4rt scripts are declared in the build files (`checks:
scripts:`) and listed by `scriptRulesOf(model)` ([d4rt.md](d4rt.md)). Rules
that run a program of a project's `tools:` section are declared under `checks:
tools:` and listed by `toolRulesOf(model)` ([project_tools.md](project_tools.md#programs-as-checks)).
`builtinRules` lists the native rules: `config.schemas-fresh`, which holds the
committed JSON schemas of the build files and of the model's JSON
(`buildkit :model --json`) to what their Dart declarations render (`buildkit :config-schemas` fixes a finding), the shared validations every project gets, and the link and reference rules (below).

`builtinRules` holds <!-- figure: captures /^\s+(\w+Rule)\(\),$/ in ../lib/src/check/builtin_rules.dart -->84 rules
(this count and the index below are held to the list by `docs.figures` and `docs.index`):

<!-- index: captures /^\s+(\w+Rule)\(\),$/ in ../lib/src/check/builtin_rules.dart -->

| Rule class | Id | Section |
| --- | --- | --- |
| `SchemasFreshRule` | `config.schemas-fresh` | above |
| `DartAnalyzeRule` | `dart.analyze` | [The shared validations](#the-shared-validations) |
| `DartFormatRule` | `dart.format` | [The shared validations](#the-shared-validations) |
| `DartFormatPackageRule` | `dart.format-package` | [The shared validations](#the-shared-validations) |
| `MarkdownLintRule` | `markdown.lint` | [The shared validations](#the-shared-validations) |
| `GeneratedFreshRule` | `generated.fresh` | [The shared validations](#the-shared-validations) |
| `DeadLinkRule` | `links.dead` | [The link and reference rules](#the-link-and-reference-rules) |
| `AbsoluteLinkRule` | `links.absolute` | [The link and reference rules](#the-link-and-reference-rules) |
| `GuidelineLinkRule` | `links.guideline` | [The link and reference rules](#the-link-and-reference-rules) |
| `ReferenceLinkRule` | `links.reference` | [The link and reference rules](#the-link-and-reference-rules) |
| `AnchorLinkRule` | `links.anchor` | [The link and reference rules](#the-link-and-reference-rules) |
| `DartdocReferencesRule` | `dartdoc.references` | [The link and reference rules](#the-link-and-reference-rules) |
| `VanishedNamesRule` | `dartdoc.vanished-names` | [The link and reference rules](#the-link-and-reference-rules) |
| `LocksTrackedRule` | `locks.tracked` | [The lock policy](#the-lock-policy) |
| `LocksCurrentRule` | `locks.current` | [The lock policy](#the-lock-policy) |
| `LocksPathRule` | `locks.path` | [The lock policy](#the-lock-policy) |
| `LocksSdkRule` | `locks.sdk` | [The lock policy](#the-lock-policy) |
| `ConfigReferenceRule` | `docs.config-reference` | [The document rules](#the-document-rules) |
| `ApiNamesRule` | `docs.api-names` | [The document rules](#the-document-rules) |
| `ApiSummaryRule` | `docs.api-summary` | [The document rules](#the-document-rules) |
| `ApiSignaturesRule` | `docs.api-signatures` | [The document rules](#the-document-rules) |
| `OverviewTypesRule` | `docs.overview-types` | [The document rules](#the-document-rules) |
| `ClassInventoryRule` | `docs.class-inventory` | [The document rules](#the-document-rules) |
| `TestInventoryRule` | `docs.test-inventory` | [The document rules](#the-document-rules) |
| `KindsRule` | `docs.kinds` | [The document rules](#the-document-rules) |
| `ModuleDependenciesRule` | `docs.module-dependencies` | [The document rules](#the-document-rules) |
| `DependenciesRule` | `docs.dependencies` | [The document rules](#the-document-rules) |
| `DartBlocksRule` | `docs.dart-blocks` | [The document rules](#the-document-rules) |
| `DartSamplesRule` | `docs.dart-samples` | [The document rules](#the-document-rules) |
| `ErrorKeysRule` | `docs.error-keys` | [The document rules](#the-document-rules) |
| `AttributionsRule` | `docs.attributions` | [The document rules](#the-document-rules) |
| `SectionRefsRule` | `docs.section-refs` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `SourcePathsRule` | `docs.source-paths` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `LineCitationsRule` | `docs.line-citations` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `TocRule` | `docs.toc` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `SvgWellformedRule` | `files.svg-wellformed` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `ReadmeStatusRule` | `docs.readme-status` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `PubspecBoilerplateRule` | `pubspec.boilerplate` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `DartdocBuildRule` | `dartdoc.build` | [The shared validations](#the-shared-validations) |
| `DartdocCoverageRule` | `dartdoc.coverage` | [The shared validations](#the-shared-validations) |
| `GeneratedAnalyzeRule` | `generated.analyze` | [The shared validations](#the-shared-validations) |
| `DartCompilesRule` | `dart.compiles` | [The shared validations](#the-shared-validations) |
| `ShippedImportsRule` | `dart.shipped-imports` | [The shared validations](#the-shared-validations) |
| `ShippedPathsRule` | `dart.shipped-paths` | [The shared validations](#the-shared-validations) |
| `DownstreamRule` | `dart.downstream` | [The shared validations](#the-shared-validations) |
| `ReleaseClosureRule` | `release.closure` | [The release-set rules](#the-release-set-rules) |
| `ReleaseDriftRule` | `release.drift` | [The release-set rules](#the-release-set-rules) |
| `ReleaseArchiveIgnoresRule` | `release.archive-ignores` | [The release-set rules](#the-release-set-rules) |
| `BundledCopiesRule` | `release.bundled-copies` | [Bundled copies](#bundled-copies) |
| `DocsFiguresRule` | `docs.figures` | [The marker rules](#the-marker-rules) |
| `DocsIndexRule` | `docs.index` | [The marker rules](#the-marker-rules) |
| `DocsPrerequisitesRule` | `docs.prerequisites` | [The marker rules](#the-marker-rules) |
| `DocsAsIsRule` | `docs.as-is` | [The current-state rules](#the-current-state-rules) |
| `DocsNoAiCitationsRule` | `docs.no-ai-citations` | [The current-state rules](#the-current-state-rules) |
| `ProjectIdRule` | `project.id` | [The project-id rules](#the-project-id-rules) |
| `ProjectIdUniqueRule` | `project.id-unique` | [The project-id rules](#the-project-id-rules) |
| `ForkPinsRule` | `forks.pins` | [The fork registry](#the-fork-registry) |
| `ForkNamesRule` | `forks.names` | [The fork registry](#the-fork-registry) |
| `BuildFileSchemaRule` | `buildfile.schema` | [Build files, stamps and test roots](#build-files-stamps-and-test-roots) |
| `BuildMasterSchemaRule` | `buildfile.master-schema` | [Build files, stamps and test roots](#build-files-stamps-and-test-roots) |
| `CloneRootRule` | `tests.clone-root` | [Build files, stamps and test roots](#build-files-stamps-and-test-roots) |
| `RetiredBuildReferencesRule` | `retired.build-references` | [Build files, stamps and test roots](#build-files-stamps-and-test-roots) |
| `VersionStampRule` | `versions.stamp` | [Build files, stamps and test roots](#build-files-stamps-and-test-roots) |
| `QuestRecordsRule` | `quests.records` | [Quests and todos](#quests-and-todos) |
| `QuestShortDescriptionsRule` | `quests.short-descriptions` | [Quests and todos](#quests-and-todos) |
| `TodoModelSchemaRule` | `todos.model-schema` | [Quests and todos](#quests-and-todos) |
| `TodoBlocksRule` | `todos.blocks` | [Quests and todos](#quests-and-todos) |
| `DocsRunnerOutputRule` | `docs.runner-output` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `DocSpecsRule` | `docs.docspecs` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `JsonSchemaRule` | `files.json-schema` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `TablePathsRule` | `docs.table-paths` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `MachinePathsRule` | `files.machine-paths` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `TrackedGeneratedRule` | `files.tracked-generated` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `ForbiddenPatternsRule` | `code.forbidden-patterns` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `AnalyzerExcludesRule` | `code.analyzer-excludes` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `GeneratorSkewRule` | `code.generator-skew` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `DuplicatedDocLinesRule` | `code.duplicated-doc-lines` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `CliOptionsRule` | `docs.cli-options` | [Committed files and code patterns](#committed-files-and-code-patterns) |
| `TodoCitationsRule` | `docs.todo-citations` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `RegisterIdsRule` | `docs.register-ids` | [The section, path and file rules](#the-section-path-and-file-rules) |
| `AiShapeRule` | `ai.shape` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiReferencesRule` | `ai.references` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiClaimsRule` | `ai.claims` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiQuotationsRule` | `ai.quotations` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiScopeRule` | `ai.scope` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiArtefactsRule` | `ai.artefacts` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiDispatchRule` | `ai.dispatch` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiOwnershipRule` | `ai.ownership` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiBlockingRule` | `ai.blocking` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiLayoutRule` | `ai.layout` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiQuestRecordsRule` | `ai.quest-records` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiReleasesRule` | `ai.releases` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiReleasesAdvisoryRule` | `ai.releases-advisory` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiCommitScopeRule` | `ai.commit-scope` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiCommitGuardRule` | `ai.commit-guard` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |
| `AiCommitGuardAdvisoryRule` | `ai.commit-guard-advisory` | [The `_ai` scope: the todo corpus](#the-_ai-scope-the-todo-corpus) |

<!-- /index -->

## The shared validations

| Rule | Run class | Applies to | What it checks | Parameters |
| --- | --- | --- | --- | --- |
| `dart.analyze` | `project` | Dart packages (`dart`, `dart_package`, `dart_console`, `flutter`) | `dart analyze --format=machine` once per package: every error and warning a finding at its file and line (code `dart.analyze.error` / `.warning`, the analyzer's code as evidence); a package without `.dart_tool/package_config.json` is `dart.analyze.not-resolved` | `infos` (false): report infos too |
| `dart.format` | `project` | Dart packages | only the Dart files changed against HEAD (`changedOnly`), with `dart format --output=none --set-exit-if-changed`: each one it would change is `dart.format.unformatted`; never a whole package (DP-part-inventory-7 (c): a publishing step may reformat), never writing | `exclude` (the generated kinds: `**.g.dart`, `**.b.dart`, `**.freezed.dart`, `**.mocks.dart`, `**.gr.dart`, `**.reflection.dart`, `**.versioner.dart`) |
| `dart.format-package` | `project` | any project switched on (opt-in): a package formatted once, or a project of Dart scripts without a pubspec | every Dart file of its source directories, committed or not, with the same `dart format` call: each one it would change is `dart.format-package.unformatted`; a package with a pubspec and no `.dart_tool/package_config.json` is `dart.format-package.not-resolved` (its language version is unknown); a file that does not parse is `dart.format-package.failed`; the files are listed from disk (nested projects and tool folders such as `.dart_tool` left out), never writing | `enabled` (false); `directories` (`lib`, `bin`, `tool`, `test`, `example`; an entry starting with `../` is a directory outside the project, listed from disk: scripts the package runs in a folder that is no project, its excludes matched below it); `exclude` (the generated kinds of `dart.format`); all three settable per project |
| `markdown.lint` | `workspace` | every changed Markdown file of the run's repositories | markdownlint-cli2 called once per run from the workspace folder (its `.markdownlint-cli2.yaml`) with every changed `*.md` as a literal path; each finding `markdown.lint.<md0nn>` at its file and line | `version` (0.25.0, workspace only); `executable` (empty: the pinned installation; workspace only) |
| `generated.fresh` | `project` | packages with the nature `d4rt` or `reflection` | the generated files are what their generator writes now, by content: `d4rtgen --dry-run` (each bridge it would change or create), `reflectiongenerator --check` (each reflection file stale or missing) and the package's own generators (`generators`), each run with a scratch folder standing in for its outputs and every output compared with the committed file (`.stale` with the count of differing lines, `.missing`, `.no-output`, `.failed`); nothing is written | `d4rtgen`, `reflectiongenerator`, `flutterRoot` (workspace only); `generators` (project only: `{script \| command, outputs, workingDirectory?}`) |
| `generated.analyze` | `project` | Dart packages with generated files (`files`, default `**.reflection.dart`, `**.reflection_segment.dart`) | the generated files the analysis options exclude are analyzed by name: a name that no longer resolves is `generated.analyze.error` at its line (`severities`, default error) | `files`, `severities` |
| `dart.compiles` | `project` | Dart packages, opt-in (`enabled: true`) | `dart analyze` of `paths` (default `lib`, `test`) reports no error (`.error`); the analyzer's verdict must agree with what was read (`.misread`), every path holds Dart (`.empty-path`, `.missing-path`); never cached | `enabled`, `paths`, `dart` |
| `dart.shipped-imports` | `project` | published Dart packages (not `publish_to: none`) | a shipped file (tracked, not excluded by `.pubignore` or `.gitignore`) imports, exports or includes no file outside the package (`.outside-package`); the directives are read from the parsed unit | `exclude` |
| `dart.shipped-paths` | `project` | published Dart packages switched on (opt-in) | every relative path literal beginning `../` in a Dart file of the shipped script directories (listed from disk, not excluded by `.pubignore` or `.gitignore` as `dart.shipped-imports` reads them, nor by `exclude`) lands on something that exists inside the package, from the package root (`File('x')` under `dart run`) or from the script's folder (`Platform.script.resolve('x')`); each that does neither is `dart.shipped-paths.outside-package` at its file and line. Comment lines, `import` / `export` / `part` lines and a line ending `// shipped-path: not a path` are not scanned; never cached | `enabled` (false); `directories` (`example`, `examples`, `bin`, `tool`, `test`); `exclude` (patterns as `.pubignore` lines); all settable per project |
| `dartdoc.build` | `project` | Dart packages, opt-in (`enabled: true`) | `dart doc` into `.dart_tool/buildkit/dartdoc/` builds without a warning or error (each at its element's file and line) and every link of the rendered prose lands in a package the writer depends on (`.stray-link`; `allow`); never cached | `enabled`, `links`, `allow` |
| `dartdoc.coverage` | `project` | Dart packages with a `floor` (opt-in) | the public-API documentation coverage of `lib/**.dart` (every public declaration and each public member of one, parsed; `main`, private names, `@override` members and a setter whose getter exists left out, as `public_member_api_docs` leaves them out), a whole percent rounded down and 100 only with nothing missing, is at or above `floor`, else `dartdoc.coverage.below-floor` naming the first undocumented declarations; the package enables `public_member_api_docs` in its `analysis_options.yaml`, else `dartdoc.coverage.no-lint`; a floor that is no whole percent is `dartdoc.coverage.bad-floor`. The floor is a ratchet: it rises as documentation lands and never falls | `floor` (none: not measured; settable per project) |
| `dart.downstream` | `workspace` | the configured `consumers` (packages, or folders whose subfolders are packages) | each consumer resolves (`pub get`) and analyzes against the workspace as it is: every diagnostic a finding at its file (`.error`, `.warning`, `.info`), its generated files analyzed by name (`.generated`); never cached | `consumers`, `pubGet`, `infos`, `generated` |

**One analysis per package per run.** An item is one call of its tool on
its package; the verdict cache keeps it until a declared input changes:
`dart.analyze` the package's Dart files, pubspec, lock and analysis options;
`generated.fresh` those and `buildkit.yaml` / `build.yaml`, and the
generators' versions; the tools' versions join every key.

**The changed files.** A `changedOnly` rule gets its scope's files changed
against HEAD (modified, staged or untracked) in the snapshot
(`ScopeSnapshot.changed`, `changedMatching`): a project scope's among its own
files, a workspace scope's every changed file of the run's repositories below
it (an unmanaged or tool-owned clone left out). The runner takes them once per
run, and the item's cache key covers exactly those files, so a file committed
since or reformatted runs the item again.

**markdownlint-cli2, pinned (DP-part-speed-4).** It is installed once per host
at the pinned version beside the binaries: in
`<binaries>/npm/markdownlint-cli2-<version>/` (`<binaries>` the parent folder of
`TOM_BINARY_PATH`, the tom_binaries clone, whose `.gitignore` keeps `npm/` out),
by `npm install` on first use, into a scratch folder moved into place. Without
`TOM_BINARY_PATH` it runs as `npx --yes markdownlint-cli2@<version>`, still
pinned. Node is needed on every host for Markdown.

## The link and reference rules

`buildkit :md-links` lists the links of Markdown files with the same verdicts
(`lib/src/check/markdown_links.dart`: a missing target `noFile` as `links.dead`
reports it, a fragment no heading or id defines `noAnchor` as `links.anchor`
reports it), and `buildkit :md-relink` rewrites links to moved documents by
mappings, on the same library.

| Rule | Run class | What it checks |
| --- | --- | --- |
| `links.dead` | `repository` | a relative link whose target is not on disk; a link into a repository `repos.yaml` lists but this host has not cloned is not judged |
| `links.absolute` | `repository` | a link starting with `/` (it resolves against the file-system root) |
| `links.guideline` | `repository` | a document outside a `_agent_guidelines/` folder linking into one (the documentation seam) |
| `links.reference` | `repository` | a bracketed inline code span (`` [`Name`] ``) with no target and no `[label]: target` definition; a bracket inside a code span is text |
| `links.anchor` | `repository` | a link to `file.md#section` (or `#section`) whose target defines no such fragment: a heading's anchor as GitHub writes it (a link contributes its label, HTML comments and elements render as nothing, entities decoded, punctuation dropped, a repeated heading numbered `-1`, `-2`), an HTML `id` / `name`, or a DocSpecs heading id `<!--[ID]-->` |
| `dartdoc.references` | `project` | in a Dart package's doc comments: a `package:<pkg>/<path>.dart` URI naming no library of a package in its `.dart_tool/package_config.json` (`.package`; a package outside its resolution is not judged), and a bracketed private name `[_name]` that exists nowhere in its library, the file and its parts (`.private`); the lines of a multi-line string (a program or doc sample a test carries as text) are no doc comments |
| `dartdoc.vanished-names` | `repository` | in the doc comments of the repository's Dart packages: a bracketed public name `[name]` (or `[Head.member]`, `Head` a type the repository declares or one with an own prefix, `ownPrefixes`, default `Tom`) that appears nowhere in the repository's code or its packages' dependencies (`.public`), and a capitalised name in backticks on a line framed as past (`legacy`, `formerly`, `replaced by`, `no longer`, ...) that appears nowhere (`.superseded`) |

`dartdoc.vanished-names` is a repository rule because its vocabulary is the
whole repository's code, built once per batch; which files it judges is
decided by nature: the Dart packages' (a `.dart` file below a `pubspec.yaml`).
A candidate the repository's code lacks is looked up in the `lib/` of every
package the judged package resolves (`.dart_tool/package_config.json`): a
name a dependency defines is importable and no finding. Switch it off or tune
it in a `checks:` section (`checks: off:`, `ownPrefixes`).

The link rules read a repository's tracked Markdown (`git ls-files`: what a
reader who clones it receives), skip fenced blocks and blank inline code, and
share one scan per batch; external URLs are never fetched. Their `exclude`
parameter (default `test/fixtures/**`, `**/test/fixtures/**`, relative to the
repository) leaves test fixtures out; they apply to repositories of kind
`code`, `ai` and `workspace` (not forks, upstream checkouts or the binaries).
They are repository rules because much of the workspace's Markdown lies outside
every project. A repository item's snapshot holds the repository's files, its
projects' included, and leaves its nested repositories to their own items.
`dartdoc.references` skips generated files (by name and banner) and every doc
block carrying `doc-ref: ok — <reason>`.

Written-off links are `checks:` exceptions with a reason (DP-part-inventory-6
(a)): an exception with a `count` covers exactly that many findings, so a new
fault in the area fails the item and a repaired one makes the exception stale
until its count is lowered.

## The lock policy

| Rule | Run class | What it checks |
| --- | --- | --- |
| `locks.tracked` | `project` | an application package (a tracked `bin/*.dart`, or a Flutter app with a tracked `lib/main.dart`) tracks its `pubspec.lock`: `.ignored` when git ignores it (fixed by `buildkit :locks --apply`, the anchored `!/pubspec.lock` re-include), `.untracked` when it is not added |
| `locks.current` | `project` | no hosted `tom_*` resolution of an application's tracked lock is behind the newest version on pub.dev that the package's constraint allows (`.stale`, DP-part-rules-4); its settings `everyLock`, `undeclaredPaths` and `floors` (below) widen it (`.undeclared-path`, `.floor`) |
| `locks.sdk` | `project` | an application's SDK minimum in `pubspec.yaml` (`environment:` `sdk:`, `flutter:`) is not below what its tracked lock needs (`sdks:`): `.below`, fixed by raising the constraint to the lock's range — below it, `pub get --enforce-lockfile` fails on SDKs the package claims to support |
| `locks.path` | `project` | every package an application's tracked lock takes by path (a path dependency or a `pubspec_overrides.yaml`) is recorded at the version that package's `pubspec.yaml` declares: `.stale` names the package, the recorded and the declared version and the repair — after a release of the path package `pub get --enforce-lockfile` refuses the lock. A path package without a pubspec or a version is not judged; a frozen fixture is exempt by its place (test and example folders are no applications) or by a `checks:` exception |

Which packages are applications is derived from the tracked files, so the set
follows the packages; `zom_` fixtures, templates, packages in a test or example
folder, the forks under `tom_ai/xternal` and a library with a convenience
executable (`libraryWithExecutable`, with its reason) are not judged. A library
keeps its lock ignored: its consumers resolve its dependencies.

`locks.current` reads pub.dev once per run, every package's answer kept for an
hour in `~/.tom/cache/pub_dev/`, so the verdict is the same on every host
whatever its pub cache holds. An answer that cannot be current is read again
once, within the hour too: when a lock resolves a version it lacks, or when the
pub cache (`PUB_CACHE`, else `~/.pub-cache`) holds one it lacks — a release
fetched since by another package's `pub get` — so a repair right after a
release sees the new version. A newer version that needs something the lock does
not resolve holds the resolution: `pub upgrade` cannot move it, so it is no
finding (`buildkit :locks --check` lists it as HELD with the constraint). So
does a newer release the package's own constraint excludes when it allows none
(`^0.64.0` against 0.65.2): only raising the constraint moves the lock, a
decision (HELD `needs its constraint raised, held by the package's constraint
<name> <constraint>`). It
holds when a third-party dependency's constraint excludes the locked version and
something keeps that dependency: the package's own constraint on it, or a locked
package outside what `pub upgrade --unlock-transitive <package>` frees (the
package and its locked dependencies, transitively) that excludes every version
that would do; when a `tom_*` dependency's every allowed version is held in
turn; or when another locked `tom_*` package excludes it with no published
version admitting it. A third-party dependency nothing else keeps moves with the
package, so the resolution is stale and `buildkit :locks --upgrade` moves it. The four rules read git's index and
are never cached; offline `locks.current` throws `RuleCannotRun`, and its item
is reported `skip`, `cannot-run`, with the reason, never cached and not failing
the run.

Three settings of `locks.current` widen it for a repository whose libraries,
samples and fixtures run against their locks too; all three are off by default:

- `everyLock: true` judges every lock in the project's folder and below — a
  library's ignored lock, a nested sample or fixture (the walk of
  `buildkit :locks --check --all`, skipping `tom_skip.yaml` folders and a lock
  without a pubspec) — not only an application's tracked lock;
- `undeclaredPaths: true` reports a direct `tom_*` dependency a judged lock
  resolves from a path its pubspec does not declare (`.undeclared-path`; a
  package with a `pubspec_overrides.yaml` declares there): the package tests
  against a working tree while its pubspec names a release, and `pub get`
  repairs it;
- `floors: {packages: [...], surfaces: [...]}` reports a sample or example — a
  package below a `surfaces` path (relative to the workspace folder) or in a
  folder named `example` or `examples` — that declares one of `packages` with a
  floor below its newest release on pub.dev, or with none (`.floor`, on the
  `pubspec.yaml`): a sample is what a new project copies, so its floor names the
  release it runs against.

### The repair

A stale resolution is a repair-class finding (root guideline
`checks_and_scripts.md` § 3): `repairLocks` (and `repairLocksBelow`, over every
package with a lock below a package or repository folder) runs
`dart|flutter pub upgrade --unlock-transitive <the stale tom_* packages>` in each
lock with one. That moves the stale packages and what they need, nothing else:
never a plain `pub upgrade` (it would move third-party dependencies too), never
`--major-versions`, never a deleted lock. A package that reaches a moved one by
`path:` (a fixture below its host) follows with the moved names it locks. Each
package's result is `moved`, `held` (a held resolution is reported and not
tried; a stale one pub left behind is held too) or `failed` (pub's last line);
the report's one summary line is `locks: <n> moved, <m> held`. A lock with a
path entry recorded at a version other than its path package's pubspec (what
`locks.path` reports) gets `dart|flutter pub get`, which writes the current
version and moves nothing else; a lock the hosted pass upgraded is read again
first, since `pub upgrade` refreshes path entries too. The entries that moved
are listed as `<name> <old> -> <new> (path)`. Library locks
(untracked) by default; a tracked application lock only with `includeTracked`,
since moving one means a commit. Offline nothing runs and the report says the
locks were not measured. `buildkit :locks --upgrade` and the `:pubget` pre-step
run it.

## The document rules

Two rule classes of the workspace tooling (DP-part-inventory-10 (a)), R-CFG one rule and R-API thirteen, on for every Tom library package
(a `tom_*` package without an executable); an application runs them once its `checks: settings:` name its own documents.
`docs.test-inventory`, `docs.module-dependencies` and `docs.dependencies` read only the documents their settings name;
`docs.dart-blocks` runs only with `enabled: true`.
All are project rules; their parameters may be set at every level, the project's included.

| Rule | Class | What it checks |
| --- | --- | --- |
| `docs.config-reference` | R-CFG | the configuration reference (`reference`, default `doc/configuration.md`) names every configuration name the code of the `roots` (default `lib`, `bin`) reads (`.undocumented`; without a reference every name read is one), and every environment variable it lists in a table row or a list item is mentioned by some source file of the roots or the package, its tests and build files included (`.unread`) |
| `docs.api-names` | R-API | the API a document of the package (`documents`, default `README.md` and `doc/`) names in its code spans exists: a name with an own prefix (`ownPrefixes`, default from the package name: `tom_foo` -> `Tom`), `Type.member` of such a type, every `name()` with `calls: true` (`.absent`, `.private` when the package has it only as `_name`), a span with type arguments or arguments (`TomList<E>`, `TomStore.open(path)`) by its name and a family (`TomAnimated*`) by its prefix; with `members: true` `Type.member` against the type and its supertypes and member tables against their owners (`.member`); with `existence: true` an existence table denying a declared type (`.denied`); `history` sections are not read; and each of `vocabularies` matches the code (`.vocabulary`) |
| `docs.api-summary` | R-API | the API reference (`doc/api/`) names the package's public API and nothing else — the check of `buildkit :apisummary`: a public symbol no summary names (`.missing`), a name a summary presents as API that the package does not declare (`.stale`); with `modules` the conventions of a reference organised by module (`.no-reference`, `.no-index`, `.no-summary`, `.orphan-summary`, `.index-link`, `.source`, `.index`, `.unnamed`, `.functions`, `.enums`, `.members`); its fix writes what the module checks miss |
| `docs.api-signatures` | R-API | every signature a summary quotes in a ` ```dart ` fence agrees with the analyzer's element model of the package: the member exists, `const` / `factory` / `static`, the return type, each parameter's kind, type and default, a class header's modifiers, a top-level declaration's export (`.mismatch`); a package without resolved dependencies is `.not-resolved` |
| `docs.overview-types` | R-API | a module document's `## Overview` table (a header with a `Type` or `Symbol` cell and a `Kind` cell) names every public type the package's libraries export from the module whose folder carries the document's name (`.missing`), and no type with a prefix of `prefixes` (default `Tom`) the workspace does not declare (`.phantom`) |
| `docs.class-inventory` | R-API | a region `<!-- class-inventory: <package>/<dir> extends <Base> -->` … `<!-- /class-inventory -->` of the `documents` (default the package) names every public class of the folder whose `extends` chain reaches the base (`.missing`), no name of the family's vocabulary (`Tom` and the leading words of its classes) the workspace does not declare (`.phantom`), and is closed (`.unclosed`) |
| `docs.test-inventory` | R-API | each registered document (`inventories: [{document, tests, filesColumn}]`) names, between `<!-- test-inventory:begin -->` and `<!-- test-inventory:end -->`, exactly the `*_test.dart` files of its folder (`.unlisted`, `.phantom`, `.duplicate`); a counting summary (`counts: [{document, kindColumn, countColumn, against}]`) mirrors its kinds, sizes and the folder's `**n** gating suites` total (`.wrong`, `.unknown`, `.omitted`, `.total`, `.partition`, `.miscounted`) |
| `docs.kinds` | R-API | a table whose first header cell is `Type`, `Symbol`, `Member`, `Widget` or `Declaration` and whose second is `Kind` names each symbol's kind as Dart declares it: the modifiers and keyword verbatim, `const <Type>` / `final <Type>`, `function`, `getter`, a plural for several (`.wrong`); a first cell naming no symbol is `.unnamed` |
| `docs.module-dependencies` | R-API | with `modules: {root, document}`, each module document's `## Dependencies` table `\| Dependency \| Kind \| Imported by \| For \|` against the module's imports: a row per `dart:` library, package and sibling module (`.missing`, `.extra`), its kind (`.kind`), its importing files (`.importers`, `every file`, `N of M files` above six: `.count`), a reason (`.for`), in order (`.order`) |
| `docs.dependencies` | R-API | a package document of `documents` (its opening line `` `tom_pkg/` — … `` names a folder with a pubspec) has a `Dependencies` section (`.no-section`) naming every entry of `dependencies` and `dev_dependencies` as a whole code span (`.missing`) |
| `docs.dart-blocks` | R-API | with `enabled: true`, every ` ```dart ` fence of the package's `doc/`, its `*.md` and its `lib/**.md` (`exclude`, default `doc/api`) is analyzed in a generated scratch package: it parses in one of the contexts a sample occupies (`.parse`), and every framework name it uses (`Tom*`, an argument to a `Tom*` call, a member a `Tom*` base is claimed to give) resolves (`.framework`); a fence marked `complete` analyzes clean (`.complete`), one marked `intended` names something unbuilt (`.intended`), one marked `quote` declares only members and supertypes the real type has (`.quote`) |
| `docs.dart-samples` | R-API | a constructor call in a ` ```dart ` fence of the `documents` (default the package) matches the constructor its package declares: no positional argument to a named-only constructor (`.positional`), no named argument first to a positional one (`.named`), the count of an all-required positional list (`.arity`), a quoted signature's parameter kind (`.signature`), no `const` of a class without a `const` constructor (`.const`); a marker entry naming no package is `.package` |
| `docs.error-keys` | R-API | an error key the package's `lib/` or `bin/` raises is named by one of its tests (`.untested`); with `documents` (completion documents) and `modules` (`{root, document}`) the Error keys sections and module guides name every key their module raises (`.absent`) and no key it does not (`.unknown`) |
| `docs.attributions` | R-API | prose that names a source file of the package and then, still about it, names a type names one the file declares (`.misattributed`) |

**What `docs.config-reference` counts as read.** An environment variable looked up in any language (`Platform.environment`,
`String.fromEnvironment`, `process.env`, `os.environ`, `os.Getenv`, `env::var`, `System.getenv`, `getenv`), a quoted
or expanded name with a prefix of `envPrefixes` (`TSM_`: `'TSM_X'`, `$TSM_X`, `%TSM_X%`), and every key a
`keySources` reader captures (`files`, a glob relative to a root; `patterns`, regular expressions whose group 1 is the
key; `case: screaming-snake` reads a captured lowerCamel field as the variable that sets it, `jwtAlgorithm` ->
`JWT_ALGORITHM`). Comments, tests, fixtures, examples, vectors and minified scripts are not read; the variables every OS
and toolchain sets (`HOME`, `PATH`, `TZ`, `XDG_*`, ...) are no configuration unless a prefix names them; `ignore`
lists more. A name is documented when it stands in a code span of the reference, alone or bounded inside a longer one.
The secrets manager's configuration reference check is its first configuration (`reference`, three repositories as
`roots`, `envPrefixes` `TSM_` and `XDG_`, the setting readers as `keySources`).

**What `docs.api-names` counts as existing.** A name exists when the package's code (`code`, default `lib`) or any library
code of the workspace (`lib/` of every package below the Tom root, generated files and doc comments left out, read once
per worker) mentions it: a document may name another Tom package's API; a call also when a package the package resolves
does. That input reaches beyond the package, so the rule is never cached. A vocabulary is `{document, marker |
heading, column?, enum | json + pointer, spans?}`: the first table between `<!-- <marker> -->` and
`<!-- /<marker> -->` (or under the heading holding `heading`), its column `column` (default 1), against the values of
a Dart `enum` of the code (an enhanced enum's members are no values) or of a JSON list, both ways; with `spans: true`
the values need only stand in a code span of the document. Webwork's change vocabulary (README and specification
against `WebworkChangeKind`) and the secrets protocol's error kinds (`protocol.md` against the schema's
`errorKind` enum) are its first configurations.

**What `docs.api-names` judges a member against** (`members: true`). The
library code of the workspace and the Dart SDK's `dart:` libraries are read
once per worker into a type index (`DartTypeIndex`: each class, mixin and enum
with its supertypes, its members as declared at the top level of its body,
enum values, named constructors and constructor parameters; an extension's
members on the type it extends; comment and string contents blanked first).
`Type.member` of an own type passes when the type, its supertypes, mixins,
interfaces or extensions declare the member; a member the workspace has but not
on that type is `.member`. When the walk reaches a type neither the workspace
nor the SDK declares (`StatelessWidget`), the claim is judged by usage as
without the setting. A member table is a table whose first header cell is
`Member`, `Method`, `Getter`, `Field`, `Property`, `Constructor` or `Static
method` (and plurals): its owners are the types the paragraph or code block
introducing it names (any declared type in a code span, an own name in prose)
and the types of the nearest heading naming one; a row passes when any owner
declares its first cell's name as a member, a constructor parameter or a
top-level name of its package, and a table with an owner whose walk leaves the
workspace is not judged. A document opening with `<!-- record: <why> -->` (in
its first ten lines) records a past state and is not judged for members.
`existence: true` reads tables with an `Implemented`, `Ships`, `Exists`,
`Built`, `Available` or `Wrapped` column (`Status` is a workflow, not an
existence claim): a row whose cell there opens with a denial (`No`, `Planned`,
`TODO`, `❌`, ...) while its first cell names an own type the workspace declares
is `.denied`. `history: {sections, keep}` blanks the level-2 sections whose
title starts with one of `sections` (`What changed`), except their level-3
subsections starting with one of `keep` (`What is still open`): a document's
record of what it removed names it on purpose. A `documents` entry may name
files by a `*` in its last segment (`../completion/tom_core_kernel_*.md`).
tom_core's documents are its first configuration (the agent container's
`buildkit_master.yaml`, its `scopes:` entries for `tom_ai/core`).

**`docs.api-summary`: one implementation with `buildkit :apisummary`.** The
names are the check `buildkit :apisummary` runs (`checkApiSummary`, moved here
from tom_build_kit): a public symbol is a declaration the package's entry points
(every library directly under `lib/`) export, their `export` chains followed; a
type is named when its name stands anywhere in a summary, a member when it
stands in its type's section (`### Type`). A name is presented as API by a
`### Name` heading, the first cell of a member table and a `` `Type.member` ``
code span. `alsoFrom` lists the folders (relative to the
package) of packages whose API this package re-exports and documents as its
own, a package split in two (`tom_core_kernel` documents `tom_core_kernel_base`):
their entry points and declarations count as the package's. Without settings the
rule runs for every Tom library with summaries.

**The module checks** (`modules: {layer, topLevel?}`). A module is a folder
under `lib/src/<layer>/` (`layer: ""` for `lib/src/` itself) holding a file one
of the package's libraries exports; `topLevel` names the module the files
straight under it form. A file of another package re-exported is read as its
own, and a file that only forwards (`export 'package:...';`) as its target.
Each module has `doc/api/api_summary_<module>.md`, linked from
`api_summary_index.md`; its `Source:` list (one line, wrapped, or bulleted,
full paths) names exactly the exported files; it names every exported type and
function, the index too; free functions stand in `## Global Functions and
Constants`, every enum has a heading and the `## Enums` section; each class it
gives a section names every public member (a field, getter, method or
constructor), found by the member regex of the port. A name these checks report
is not reported again as `.missing`. The repair (`buildkit :check --fix`) writes
a summary for a module without one, completes Source lists, the index and
sections, and adds a member it misses under a heading of its own
(`furtherMembersHeading`), leaving what a person wrote. tom_core's five
references (kernel `tombase`, server `tomserver`, flutter `tomclient`,
tom_flutter_ui and agentic) are its first configuration, the ports of
`check_api_reference.py` and `fill_api_reference.py`.

**`docs.api-signatures` resolves the package.** It runs the analyzer over the
package with the Dart SDK of `DART_SDK`, `FLUTTER_ROOT` or the `dart` on the
PATH, so the package needs `dart pub get` first (`.not-resolved` names the
command). A fence holding declarations is compared member by member with the
type it documents — the class its constructor names, else the nearest heading
naming an exported type; positional parameters by position, named ones by name,
types structurally (a typedef expanded, a raw generic at its bounds). A
`typedef` is held to the export under whichever heading it stands, and a type
quoted whole (`abstract class X { ... }`) to its modifiers and each member. A
quote may end with `;` or not. A fence is a usage sample, only counted, when it
has a body (`=>`, a block), holds only `import` lines, or parses as statements
of which one does something (a call, an assignment, a variable with a value);
what only a class can hold stays a quote: `this` or `super`, a bare
`const X(...)` or `X()`, a `final T name;` without a value. A fence that parses
as neither declarations nor statements is a fault. Generated `*.b.dart`
libraries are not read. A package takes about as long as the analyzer needs to
resolve it.

**The document inventory rules.** Six rules hold a region that undertakes to list
something completely to what it lists, because a reader takes the silence of a
list for an answer. They are the ports of tom_core's
`check_doc_overview_types.py`, `check_doc_class_inventories.py`,
`check_test_inventories.py`, `check_doc_kinds.py`,
`check_module_dependencies.py` and `check_doc_dependencies.py`, and read as
those did:

- `docs.overview-types` follows the package's libraries' relative `export`s
  transitively (a module may ship a sub-barrel); a module folder is a folder
  under `lib/src/<root>/`, or the root itself when it has none.
- `docs.class-inventory` and `docs.dependencies` find the package a document
  names (`tom_core_server/lib/...`) as the package itself, a package it
  resolves, or a folder of that name in the repositories beside its own; a
  forwarding library (one `export 'package:<p>/src/...';`) is read as the file
  it forwards to. A marker inside a fenced block is shown, not made.
- `docs.kinds` reads the declarations of the `lib/` folders of the packages in
  `repositories` (folders relative to the package's repository root, default
  `.`), the first sighting of a name winning; `exclude` leaves documents or
  folders of `documents` out. A row naming only symbols those folders do not
  declare (an SDK or Flutter type, a member) is not judged.
- A name looked up in the workspace (`.phantom`) is any type the `lib/` code
  below the Tom root declares: these rules are never cached.

tom_core's documents are their first configuration (the agent container's
`buildkit_master.yaml`, its `scopes:` entries for `tom_ai/core`, its packages
and the two demo apps).

**Dart in documents.** Four rules hold what a document says in Dart to the
code. They are the ports of tom_core's `check_doc_dart_blocks.py`,
`check_doc_samples.py`, `check_doc_error_keys.py` and
`check_doc_attributions.py`:

- `docs.dart-blocks` is opt-in (`enabled: true`) because it resolves the
  package: it writes the package's fences into a scratch package at
  `<package>/.dart_tool/buildkit/doc_dart_blocks/`, runs `dart pub get` and
  `dart analyze`, and leaves behind exactly the samples that failed, as the
  evidence. A sample is read against its package's barrel, the kernel's (and
  `tom_core_kernel_io.dart` outside Flutter) when the package depends on the
  kernel, and `package:material_ui/material_ui.dart` in a Flutter package; an
  application without a barrel against its `tom_*` dependencies'. `{ ... }`
  and `// ...` elisions are honoured; a fence importing another package is
  skipped. A sample's own fiction (`Person`, `settings`) is allowed; a
  framework name is a claim. The samples resolve against other packages, so
  the verdict is never cached.
- `docs.dart-samples` reads the text only: a document outside the package (the
  completion corpus) is judged against the package its name places it in, the
  longest `tom_*` package prefix, or the packages a
  `<!-- doc-samples: packages a, b/c -->` marker lists (`.package` when an
  entry is no package).
- `docs.error-keys` reads a key from the first string argument of a
  `...Exception(` or `...Error(` call and from `errorKey:`; a test names a key
  when the key is written in it (`throwsA(isA<...>())` names none). `alsoFrom`
  adds packages holding part of the package's code, `testedBy` packages whose
  tests count for it, `untested: false` switches the untested check off.
- `docs.attributions` judges a claim: one cited file and the prose still
  speaking about it; a type named with no file beside it is no claim.

**Inputs beyond the scope.** A rule lists parameters in `RuleInputs.pathParameters`: every string in their values (a
list's items, a map's values) that names a file or folder relative to the scope joins the cache key, a folder with every
file below it. A reference or a code root outside the package so invalidates the verdict like a file of its own.

## The section, path and file rules

Seven rules hold what a document points at — a section, a path, a line, its
own headings — and two files to their form. They are the ports of tom_core's
`check_section_refs.py` with `check_section_numbers.py`,
`check_doc_source_paths.py`, `check_source_citations.py`, the
table-of-contents half of `check_doc_tocs.py` (its anchor half is
`links.anchor`), `check_figure_wellformed.py`, `check_readme_status.py` and
`check_pubspec_boilerplate.py`. The repository rules read the repository's
tracked files and are on wherever they apply; the three project rules are
opt-in (`enabled: true`), since most packages outside tom_core carry a
backlog of them.

| Id | Run class | Holds |
| --- | --- | --- |
| `docs.section-refs` | `repository` | a `§ n` reference names a document a reader can open (`.bare`; a number after a work-item word, `.work-item`) and a section that document has (`.missing-section`); a Dart comment cites no document outside its repository (`.outside`, unless `crossRepository`); a rule heading `## [file.md § n] …` of an instruction or guideline file (`headingFiles`) names a file the guideline reader finds — the workspace folder's guidelines, the root's, then the root's documents — (`.guideline-file`) and a section it has, by number or title (`.guideline-section`). Standards (`standards`: RFC, ISO, …) and configured specification names (`namedDocuments`) name their own document; a cited file name is looked up in the workspace folder (`documentIndex`). A file may declare its home document (below); a declaration it does not take is `.home`. With `convention` (a name or a list; default `default`, the questions above) set to `index-md`, a documentation set whose `index.md` owns its citation convention is resolved by that convention (a bare `§N` is the citing document, five ways a document name governs a citation, the `<!-- section-cite: exhibit … -->` exemption): `indexMd` names the set, paths relative to the workspace folder — `index` (the folder holding `index.md`; its `*.md` are the set), `corpusDocuments`, `readmes`, `docFolders` (Markdown read recursively), `sources` (source trees whose comments are read), `shortNames` (a short name and the document it stands for, `SOM: som_multiplatform_spec_model.md`), `closure` (package folders whose citing README, `doc/` Markdown or source tree must be reached by a list) and `coveredFolders`; findings `.no-such-section`, `.stale-exhibit` (an exhibit id excusing no citation on its line), `.uncovered`, `.bad-setting` |
| `docs.todo-citations` | `repository` | every quest-todo id the configured documents cite (inline code of the todo-id shape, discovered rather than enumerated) names exactly one open todo of the configured quests: `.closed` (completed or cancelled, wherever filed), `.ambiguous` (a bare stem several todos carry: write the date code), `.unresolved`; the inline exemptions `<!-- todo-cite: provenance -->` (the line also cites an open todo) and `<!-- todo-cite: history -->` (a history document) excuse a closed citation, never an ambiguous one. Settings, relative to the workspace folder: `docFolders` (`*.md` directly inside), `markdownFolders` (recursive), `documents`, `questsRoot` (default `_ai/quests`), `quests` (default every quest; stems are unique only within a quest), `vocabulary` (tokens of the id shape that are no todo ids); unset, nothing is read; `.bad-setting` for a missing folder or an empty corpus; never cached |
| `docs.register-ids` | `repository` | every id of a family (`prefix`, e.g. `OE-`; `suffix`, default a number with an optional letter) cited under `roots` (folders read for `.dart`, `.md`, `.yaml`, `.yml`, `.json`, build and generated folders skipped; files) has a row of the register (`register: {file, section}`: the table in the section whose heading title is or starts with `section`, an id defined by each row's first inline-code span): `.undefined`, a row defining an id twice `.duplicate`, the heading gone `.no-register`, `.bad-setting`. One direction only: a register keeps rows nothing cites; paths relative to the workspace folder; never cached |
| `docs.source-paths` | `repository` | a `**Source:**` pointer names a path that exists in the document's own folder, the repository, the Tom root or `roots` (`.unresolved`); a backticked `lib/src/<dir>/` claim names a directory that exists or one a removal record (`removalRecords`) names (`.unrecorded`); changelogs are left out by default |
| `docs.line-citations` | `project` | a Dart comment, an SVG figure or a navigating document (`README.md`, `doc/`, `guides`) names a thing, not a line: `file.ext:42` (`.cross`) or `line 42` with no file (`.self`); the citable extensions are those of the repository's files (`vocabulary`, `extensions`) |
| `docs.toc` | `repository` | a contents heading (`headings`, default `Table of Contents`) lists every section of its level (`.missing`), no entry that resolves to no heading (`.stale`), in the document's order (`.order`) |
| `files.svg-wellformed` | `repository` | every SVG (`files`) is well-formed XML (`.malformed`, with line and column; `.unreadable`), since a figure that does not parse renders as nothing |
| `docs.readme-status` | `project` | the README's `## Status` section (`readme`, `heading`) states the pubspec's version (`.version`) and no test count (`.test-count`, `testCount`); `required` makes a missing section a finding (`.missing`) |
| `pubspec.boilerplate` | `project` | the pubspec carries no generator placeholder description (`.placeholder-description`), no missing description (`.no-description`, `requireDescription`) and none of the `flutter create` / `dart create` tutorial comments (`.commentary`) |

**The home document of a file.** A file whose `§ n` references all index one
document says so once, and its bare signs need not name it each time:

- in Dart, a comment line `// Section references: <name>` (`///` too),
  anywhere in the file;
- in Markdown, `<!-- section-refs: <name> -->`, outside fenced code and code
  spans.

The name is one document the rule accepts as named, written whole: a
`<name>.md` file (backticks allowed, looked up like any cited document), a
standard's numbering (`RFC 7636`) or a match of a configured
`namedDocuments` pattern (`D2`). In such a file a `§ n` with no document in
view is no `.bare` finding (a number after a work-item word is still
`.work-item`). A citation attributed to no document goes to the home
document when it is a `.md` file — in Markdown before the file's own
numbered headings — so its missing sections are `.missing-section`; a home
that is a standard or a configured name attributes it to nothing. A
declaration naming anything else (a phrase, two names, nothing) and any
second declaration are `.home`, and the file then has no home document: its
bare signs are reported as before. A file that cites several documents
names each reference instead.

```dart
// Section references: D2

/// The change kinds are fixed (§8.2); a new one needs a review (§8.4).
```

`docs.section-refs` and `docs.source-paths` read documents outside their
repository, so their verdicts are never cached. tom_core's configuration (the
agent container's `buildkit_master.yaml`) names its specifications
(`namedDocuments`), leaves its README's index of working documents out, and
gives `docs.source-paths` the sibling repository and the completion corpus as
removal records.

## The marker rules

Three rule classes of the workspace tooling (DP-part-inventory-10 (a)), each one rule. `docs.figures` and `docs.index`
apply wherever a document carries their marker: the document states its own check, so no setting is needed. All three
are repository rules over the repository's tracked Markdown (much of it, the quests' included, lies outside every
project) and are never cached: a query reads beyond the documents.

| Rule | Class | What it checks |
| --- | --- | --- |
| `docs.figures` | R-FIG | the number right after a `<!-- figure: <query> -->` marker (bold or not) is the count of the query's items (`.mismatch`; `.unreadable` when no number follows, `.query` when the query cannot run) |
| `docs.index` | R-IDX | the region between `<!-- index: <query> -->` and `<!-- /index -->` lists the query's items, no more, no fewer (`.missing`, `.stale`; `.unclosed` without its end) |
| `docs.prerequisites` | R-PRE | an instruction that sets a variable named like a secret (`export NAME=`, `set`, `setx`, `$env:NAME =`) names one a `prerequisites.yaml` of the workspace offers (`.undeclared`), and an instruction an `instructions` rule covers says what it must around it (`.kind`); a repository with no tracked Markdown read is `.read-nothing` |

**The markers.** `<!-- figure name=<n>: <query> -->` names a figure; `<!-- figure: sum <n> <n> ... -->` adds named
figures of the same document (a total). An index lists the cells of column `column` (an option before the colon,
default 1) of the region's table, else the first code span of each list item, else every code span of the region;
`multiset` counts each item as often as the query yields it (a ledger with one row per occurrence). Markers in fenced
blocks and code spans are text.

**The queries**, their paths relative to the document's folder (`@repo/` the repository, `@root/` the Tom root):

| Query | Items |
| --- | --- |
| `files <glob> [as name\|stem\|path]` | the files the glob matches (by name, default) |
| `dirs <glob> [as name\|path]` | the folders |
| `matches /<regex>/ in <glob>` | every match of the regular expression in the files |
| `captures /<regex>/ in <glob>` | the group 1 of every match |
| `distinct /<regex>/ in <glob>` | the distinct group-1 values |
| `todos <quest> [prefix=<p>] [status=<s>] [tag=<t>]` | the ids of the quest's live todos |
| `rows <file>[#<marker>] [column=<n>] [where <n>~/<regex>/]` | the cells of a column of another document's first table (or of its `<!-- <marker> -->` region), optionally only rows whose column `n` matches |

A glob's leading folders are walked, hidden, build and test-result folders left out.

**Instruction rules** (`instructions` of `docs.prerequisites`): `{name, mention: [...], requires: {<word>: [...]},
window}` — around each instruction for `name` (`window` lines before and after, default 6) one of `mention` stands, and
where a `requires` key stands every word it lists stands too. The `_ai` scope of the root's `buildkit_master.yaml`
holds the first one: an instruction for `GITHUB_TEST_TOKEN` says which kind of token (`classic`, `fine-grained`, or the
contract `github_live.dart`), and a classic one names `TOM_ALLOW_WIDE_TOKEN`. A variable named like a switch
(`TOM_ALLOW_WIDE_TOKEN`) is no secret; history folders and live trails are left out (`exclude`).

## The current-state rules

A package's shipped text — its `lib/`, `doc/` and `README.md` — is read as is, by someone holding the package and
nothing else: it states the current state, and history goes only into the documents meant for it, such as
`CHANGELOG.md` (`documentation_guidelines.md` § 3; DP-part-rules-6 (a)). Both rules are project rules on the packages of
the workspace's own repositories (`code`, `workspace`; a fork's text is its upstream's), errors by default.

| Rule | Run class | What it checks |
| --- | --- | --- |
| `docs.as-is` | `project` | no work-item id in prose (`.work-item-id`: a token of letters and digits, lower-case with an optional date code or ALL-CAPS, whose stem is no word of the vocabulary), no hyphenated plan id (`.plan-id`: `RC-24`, `D-RC5`), no pointer at a plan row (`.pointer`: `Todo 9`, `plan step 4`), no history narration (`.narration`: `used to return`, `before the fix`, `as before`, `formerly`, a sentence starting `Previously`) |
| `docs.no-ai-citations` | `project` | no citation of the AI-state layer, a separate repository a reader of the package does not have: a path under `_ai/` or one of its own folders written without it (`.path`), or the bare name of a document under `_ai/quests/` that the package's repository does not have (`.name`); never cached, and skipped (`cannotRun`) where the quest tree is not present |

**Prose** is what a reader reads as text: the comments of code (`//`, `///`; a doc comment's fenced or indented code is
code), the lines of Markdown outside fenced blocks (link targets, URLs and HTML comments left out), an SVG figure's
drawn text and comments, the lines of a script, SQL or YAML file. Code spans are code: a quoted shape is no finding of
`docs.as-is` (a citation in a code span still is one of `docs.no-ai-citations`). Generated Dart files and changelogs are
not read.

**The vocabulary** is a closed set of words (`knownStems`, `knownCaps`: data types, encodings, algorithms, standards,
tools), so a new quest prefix is reported without anyone adding it; a package adds its own published vocabulary with
`extraStems` / `extraCaps`. A token preceded by `.` or `#`, a lower-case one preceded by `-` (`markdownlint-cli2`) or
followed by a version (`gstreamer1.0`) is no word of prose; an id a document defines itself — the first cell of a table
row or the first word of a heading — is read as is in that document. An `_ai` path followed by a placeholder
(`_ai/quests/<quest>/`) or naming one folder (`_ai/roles/`) describes the layout; the paths and names a component
operates on wherever it runs are `runtimePaths` (default `_ai/trail/`) and `runtimeNames` (`quest.yaml`,
`live-trail.md`).

## The project-id rules

A project's identity is `project_id` in its `buildkit.yaml`: 2 to 8 upper-case letters and digits, starting with a
letter, unique in its workspace folder (DP-part-rules-7 (a)). The pattern is written once, in tom_build_base
(`projectIdPattern`); the `buildkit.yaml` schema takes it from there.

| Rule | Run class | What it checks |
| --- | --- | --- |
| `project.id` | `project` | the project has a `project_id` (`.missing-id`), it matches the pattern (`.invalid-id`), and its custom natures follow theirs (`.invalid-nature`) |
| `project.id-unique` | `workspace` | no `project_id` (`.duplicate-id`) and no project name (`.duplicate-name`) is used by two projects, and no `project_id` is a quest's issue key (`.quest-key`: project ids and quest keys are one namespace); it reads the projects the model discovered (`RuleScope.projects`), never cached |

`buildkit :projects --all --check-ids` lists the same findings (`identityFindings`) for the projects it lists.

## The fork registry

The fork registry is data: the `kind: fork` entries of a workspace's `repos.yaml` (read by the model, tom_build_base's `RepoEntry`; a workspace rule's scope carries the entries, `RuleScope.entries`), each with `upstream:` (the project it
forks), `license:`, `package:` (the Dart package it publishes, when that is not its folder's name) and `consumers:`, the
pubspecs that take it, relative to the workspace folder — `<pubspec>@<ref>` a git dependency on the fork at that ref,
`<pubspec>` a dependency on its package by version or by path (DP-part-rules-3). A fork consumed only as a git
dependency has an entry too, cloned on demand (`hosts: []`).

| Rule | Run class | What it checks |
| --- | --- | --- |
| `forks.pins` | `workspace` | every consumer an entry lists exists (`.missing-consumer`), pins the fork at the recorded ref (`.not-pinned`, `.ref-mismatch`) or takes its package (`.not-consumed`), at the branch the fork follows (`.branch-mismatch`); every tracked pubspec of the workspace's repositories that takes a fork — git, path or version — is listed (`.unrecorded`), and a git dependency on the forks' owner names a fork entry (`.unknown-fork`); never cached |
| `forks.names` | `workspace` | GitHub answers each fork's recorded `owner/name` with itself: a rename leaves a redirect behind (`.renamed`), a name answering nothing is `.missing`; a token in `GITHUB_TEST_TOKEN` or `GITHUB_TOKEN` buys rate limit; unreachable is `cannotRun`, never a pass; a `repos.yaml` listing no fork with its repository is `.read-nothing` |

## Bundled copies

`release.bundled-copies` (run class `project`) holds the copies a project
bundles of another repository's files — packed packages, copied resources, a
compiled binary — to that repository's committed HEAD, and names the command
that repacks each. Its settings, in the project's `buildkit.yaml`: `source`,
the source repository (a git checkout, relative to the project), and `copies`,
one entry per copy with `name`, `kind` and `repack`; without them the rule does
nothing.

- **`kind: commit`** — `record` (a JSON file of the project; one `*` segment
  makes one copy per match, named by the matched folder) names the source commit
  the copy was taken at (`commit`, a dotted key) and whether it held uncommitted
  changes (`dirty`). It is `.stale` when a file under `sources` (git pathspecs
  relative to the source repository, `:(glob)` and `:(exclude)` magic included)
  changed between that commit and HEAD, when the copy was dirty, or when a
  recorded value differs from a JSON file's field at HEAD (`values: [{record,
  file, field}]`); `overrides` names a `pubspec_overrides.yaml` whose path
  siblings add their `lib/**.dart` and `pubspec.yaml`. A record without a
  commit, or with one the source lacks, is `.unmeasured`; no record is
  `.missing`.
- **`kind: file`** — `files` maps each copy in the project to its source file,
  compared byte for byte with the source at HEAD (`.stale`, `.missing`,
  `.unmeasured` when the source is not at HEAD).

HEAD is the reference because a repack takes the committed state: another
session's working-tree edit is not reported as a due repack. A setting the rule
cannot read is `.bad-setting`; the rule is never cached. The VS Code extension
configures its copies of ai_build this way (the SOM TypeScript packages, the
CodeSpecs resources, the `tomspecs` binary).

## The release-set rules

A release set is a fixed set of packages released together; its
**release-set manifest** names them. The three rules run on a repository
whose settings name the manifest (`manifest`, a path relative to the
repository); without it they do nothing.

| Rule | Run class | What it checks |
| --- | --- | --- |
| `release.closure` | `repository` | the members' dependency closure: no edge — `dependencies` (recursed), `dev_dependencies` and overrides (`pubspec.yaml`, `pubspec_overrides.yaml`) of a member, `dependencies` of an approved crossing with local source — lands on a name a `forbid` pattern matches (`.forbidden`, allowlisted or not); an edge to a workspace-authored name (`workspace_prefixes`) is a member or an approved crossing (`.unapproved-workspace`); a `path:` dependency resolves to the member's directory (`.path-mismatch`); the manifest agrees with itself and the tree (`.manifest`: a member or crossing matching a forbid pattern, a missing pubspec, a `name:` other than its key, a missing `source_only` directory, a manifest that does not read). Third-party names are permitted; never cached |
| `release.drift` | `repository` | every Dart member is at the tree of the commit its version was published from: the earliest commit that set its current `version:` (`git log -S` over its `pubspec.yaml`), or the `published_from:` record for that version when the commit is in `HEAD`'s history; files changed since (`git diff <commit> HEAD` over the member, hidden paths and `.pubignore`d paths not counted) are `.unacknowledged` unless `unpublished_drift:` names the member with a reason; a version no commit set is `.no-version-commit`; an `unpublished_drift:` entry naming no member is `.unknown-acknowledgement`. Each member's history is read in the repository that holds it; never cached |
| `release.archive-ignores` | `repository` | `dart pub publish --dry-run` in every publishable Dart member names no file git tracks that a `.gitignore` drops from the archive (`.dropped` at the file); a dry run that does not list the archive is `.not-run`. A file meant to stay out belongs in the `.pubignore`, which pub reports nothing about; `dart` is the executable (default `dart`); never cached |

**The release-set manifest** (YAML; the members' directories relative to the
workspace root):

```yaml
release_set:                 # the Dart members: name -> directory
  tom_specs_core: tom_ai/ai_build/tom_specs_core
source_only:                 # non-Dart members, held to existence
  - tom_ai/ai_build/tom_som_c_runtime
allow:                       # approved crossings: published to pub.dev
  tom_build_base:
    path: tom_ai/basics/tom_build_base   # local source: walked through
    reason: The CLI base; published, consumed hosted.
forbid:                      # never reachable, exact or prefix*
  - tom_brain_*
workspace_prefixes:          # names that are workspace-authored
  - tom_
unpublished_drift:           # member -> why it is behind pub.dev
  tom_doc_specs: >-
    A buildkit.yaml change only; published with the next release.
published_from:              # member -> the commit a version was published from
  tom_code_specs: {version: '0.20.1', commit: 'becaec52'}
```

`release_set`, `source_only`, `allow`, `forbid` and `workspace_prefixes` are
required (an empty list says "none"); every `allow` entry needs its `reason`.
The rules came from tom_specs_clitool's gates (`tom_specs` checksplit5); its
`tool/release_set.yaml` is the first manifest, named for `tom_ai/ai_build` in
the workspace's `buildkit_master.yaml`.

## Build files, stamps and test roots

| Rule | Run class | What it checks |
| --- | --- | --- |
| `buildfile.schema` | `project` | the project's `buildkit.yaml`, and those of the projects nested in its folder (an `example/`, a sub-package: the project traversal visits no project inside another, so this item is the only one that sees them), name their schema on the first line (`# yaml-language-server: $schema=<relative path>`, `.schema-line`) and validate against the Dart declaration the schema is written from (`.invalid`, `.parse`); test fixtures and `zom_` projects are judged too (they must still be correct); `exclude` (default none) leaves out a fixture that is wrong on purpose |
| `buildfile.master-schema` | `workspace` | the same for every `buildkit_master.yaml` of the workspace listing (`exclude` globs) |
| `tests.clone-root` | `project` | a test of the build-tool packages (`packages`) takes the workspace clone (tom_test_support `TomWorkspaceClone`), never the live tree: no test-local walk to a live root (`.walker`), no root finder from the current directory (`.finder`), no climb out of the package (`.climb`), no `ToolContext.load()` without a workspace path (`.context`), no live root without the clone (`.live`); comments, the text of a string (a program or fixture the test carries, on one line or many) and fixture projects below `test/` are left out, `live-root: ok -- <reason>` on the line or above lifts one, `exclude` names whole files |
| `retired.build-references` | `repository` | no tracked file names a build file or tool of the retired stack, and none is one (one code per family: `.metadata-files`, `.build-state`, `.analyzer`, `.tom-cli`, `.tom-build-package`, `.code-workspace`, `.build-folder-natures`, `.groups`); `include` and `exclude` choose the files (the root's own repository reads `.claude/` and its top-level documents, `_ai` the documents of the current state); include and exclude leaving no file is `.read-nothing`; never cached |
| `versions.stamp` | `project` | every `lib/**/version.versioner.dart` states the pubspec's version (`.stale`, noting a package without a `versioner:` section; `.unreadable`) |

## Quests and todos

| Rule | Run class | What it checks |
| --- | --- | --- |
| `quests.records` | `repository` (`ai`) | every archived todo of the quests named (`quests`, default webwork) has a progress heading covering its completion date and, from `since` on, a documentation-update section dated on or after it that names it (`.no-progress`, `.no-doc-update`, `.lag`, `.status`) |
| `quests.short-descriptions` | `repository` (`ai`) | every active quest has its `short_description.<id>.md` (`.missing`), and its `**Repositories:**` line names the repositories of its `quest.yaml` in order, by the names of the composed `repos.yaml` view (`.repositories`); never cached |
| `todos.model-schema` | `project` | the shared todo model (`tom_todo_model`) and the workspace todo schema agree: status and priority enums, the item fields, the optional fields, the id patterns, the published copies of the schema (`.status`, `.priority`, `.fields`, `.optional`, `.id`, `.copy`); never cached |
| `todos.blocks` | `repository` (`ai`) | a blocked todo whose conditions are all met (`.ready`), a met entry left in `blocked_by` / `blocked_until` (`.stale`), an unknown blocker (`.unknown-blocker`), an unreadable condition (`.unparseable`), an `on_done` target that exists nowhere or a retired action (`.on-done`); warnings, pub.dev read for `blocked_until` (unknown when unreachable, never met); suggested todos are no live todos |

A repository rule's `repositoryKinds` names the root's own repository `root`. The exceptions of a repository scope (a
`checks: exceptions:` under an entry of `scopes:`) are relative to the scope's folder, the file's own exceptions to the
file's folder.

## Committed files and code patterns

| Rule | Run class | What it checks |
| --- | --- | --- |
| `docs.runner-output` | `project` | no runner output is tracked under the package's `doc/`, which is hand-authored only (`.tracked`): a run folder (`<word>log_*/`), `metrics.txt`, `*.result.json`, `*.log.txt`, `*.console.log`, `last_testrun.json`, a testkit baseline, generated HTML; packages of every language; never cached |
| `docs.docspecs` | `repository` | every tracked Markdown document declaring a DocSpecs schema on its first line validates against it by the SOM runtime's validator (`tom_som_dart_runtime`): one code per validator rule (`.malformedHeading`, `.unknownSection`, ...), `.header-not-first` (declared below the title, where no runtime reads it), `.unknown-schema`; schemas from `.tom/docspecs-schema/` in each folder from the document up to the Tom root, then `schemaFolders` (relative to the Tom root; the SOM generator's file names its major alone and its `# Schema:` line the full version); `exclude` (test fixtures, history and trail files, quest notes); never cached |
| `files.json-schema` | `repository` | every tracked JSON or YAML file that names a JSON Schema validates against it, by the package's validator (`lib/json_schema.dart`: Draft 7 and 2020-12 with `$dynamicRef`, python-jsonschema's verdicts and wording, every reference resolved offline): the schema named by a `# yaml-language-server: $schema=` line among the leading comments or a top-level `$schema`, a path relative to the file or a URI of the registry (the bundled Draft 7 and 2020-12 meta-schemas, so every JSON Schema is held to its dialect, and the `$id`s of the `*.json` under `schemaFolders`, relative to the Tom root); YAML read as YAML 1.2; `.invalid` (one per error at its instance path, with the line in YAML), `.unresolved` (the schema is nowhere: never fetched), `.unresolved-reference`, `.unsupported-dialect`, `.parse`; `exclude` (the files other rules validate: build files, quest records, todo files; test fixtures); never cached |
| `docs.table-paths` | `workspace` | every path a configured table column names exists (`.missing`; `.no-table` for a document or table that is not there): `tables` of `{document, column, base?, heading? \| marker?, none?}`, relative to the workspace folder, `—`, `-` and an empty cell meaning "no path"; never cached |
| `files.machine-paths` | `repository` (`code`, `workspace`, `root`) | no tracked text file names an absolute path matching `patterns` (the fleet's home roots, configured by the workspace; unset, nothing is read) (`.found`, one per file with the count); binaries and `exclude` globs are not read; never cached |
| `files.tracked-generated` | `repository` (`code`, `workspace`, `root`) | no tracked test log (a file under `testlog/` or `testlogs/`) and no platform file Flutter generates (`Generated.xcconfig`, `flutter_export_environment.sh`, anything under `ephemeral/`, the plugin registrants): the rules for pull and reconcile, rules 1 and 2 (the root's `repo_skills.md` § 2.4). The registrants' patterns are the fork-only kinds of the Tom root's `.tom/build_artefacts.yaml`; a fork tracks them as its upstream does and is not walked. `exclude:` globs. |
| `code.forbidden-patterns` | `project` (`code`, `workspace`) | a configured code shape is used only by its owners (`.<name>` per pattern): `patterns` of `{name, regex (one or a list), files?, exclude?, owners?, exempt?, message}`, read on the code with comments and strings blanked (`.dart`), group 1 the name reported, `owners` the package folders that may use it, `exempt` the note on the line or above that lifts one (default `<name>: ok`); a pattern whose `files` read nothing in a package with Dart in its `lib/` is `.read-nothing`; never cached |
| `code.analyzer-excludes` | `project` (Dart) | an `analyzer: exclude:` entry of `analysis_options.yaml` that hides a `.dart` file of the package's own `lib/` carries a `hides:` note in the comment block above it or its trailing comment (`.unannotated`); measuring what an entry hides stays a manual run (lift it, analyze, count) |
| `code.generator-skew` | `workspace` (warning) | every package holding generated bridges (`*.b.dart`) resolves the newest bridge generator any of them resolves (`.behind`, from its `.dart_tool/package_config.json`); with `mixedWriters: true` also a package whose bridges carry more than one generator's stamp (`.mixed-writers`: the generator leaves unchanged files untouched, so mixed stamps are normal); never cached |
| `code.duplicated-doc-lines` | `project` | the doc-comment lines every source of `files` states alike (two or more files or folders relative to the project, a folder meaning its `.dart` files; each `///` line over 45 characters, its text without the marker and indentation) are held to the committed `baseline` (relative to the project; one line per record, blank lines and `#` comments ignored), a ratchet that may shrink and never grow: a shared line the baseline lacks is `.new` (a new fork: move what it explains to one place both cite, or add the line to the baseline by hand when the shared wording is meant), a baseline line no longer shared is `.stale-baseline`, which `--fix` drops; a source holding no doc line, fewer than two sources or no baseline file is `.bad-setting`; unset, nothing is read; never cached |
| `docs.cli-options` | `project` | a tom_build_base tool's README command table (the section of `readme`, default `README.md`, whose heading is `heading`, up to the next heading of its level or above; a row whose first cell is a command in backticks, `` `:name` `` or `` `name` ``, its last cell naming the options `` `--option` ``, a value placeholder after the name allowed, `` `--option <value>` ``) against the tool's own `--dump-definitions` (run in the project with the list `command`, e.g. `[dart, run, bin/tool.dart]`), both ways: a declared command without a row (`.missing-row`), a row naming no declared command (`.unknown-command`), a declared option its row does not name (`.undocumented-option`), a named option the command does not declare (`.unknown-option`); a tool that does not print its definitions is `.not-run`, a missing heading, README or command `.bad-setting`; unset (`heading`), nothing is read; never cached |

## The `_ai` scope: the todo corpus

The todo-corpus guard of `_ai/schemas` (its twelve passes, the commit scope and the commit guard) as rules of the AI
state's repository (`repository`, kind `ai`): from the Tom root, `buildkit :check --scope _ai` runs them and nothing
else, `--scope _ai --staged` the three that judge a commit (the `_ai` pre-commit hook). A staged run judges the
repository its process runs in — `_ai`, or a quest checkout `_ai/quests/<id>` judged as that quest's folder — and `_ai`
itself when it is started outside `_ai` (from the Tom root); the guard and its advisory share one verdict per state of
the commit. The corpus is every
`*.todo.yaml` under the Tom root (the workspace todo files included; a link is listed and read once, by its real path),
without the build and tool folders, the test fixture folders (`fixtures/`, `test/`) and the linked worktrees beside a
main clone (`<clone>@<branch>`, its `.git` a file into `.git/worktrees/`; a session folder `default@default` stays),
read once per run and shared by the rules of the batch (`lib/src/check/rules/ai/`,
`corpus.dart`): strictly UTF-8, YAML 1.1's plain booleans read as booleans, a duplicate mapping key refused. The
documents are the Markdown files under the Tom root without the trails and histories; the code roots the folders that
hold `tom_ai/core` (the build-tool tests' workspace clone left out). The rules that read beyond `_ai` (the corpus, the
documents, the code roots, git, the queue) are never cached. Advisory passes report warnings.

| Rule | Pass | Severity | What it checks |
| --- | --- | --- | --- |
| `ai.shape` | 1 | error | each todo file parses and validates against `schemas/yaml/todo.schema.json` (draft-07, `format: date` exactly `YYYY-MM-DD` and a real day): one finding per violation, its code the guard's label (`missing:<key>`, `extra:<key>`, `enum:<field>`, `pattern:<field>`, `type:<field>`, `format:<field>`), `parse-error` for a file that does not read |
| `ai.references` | 2 | error | every `dependencies` / `blocked_by` / `comprised_of` edge and every qualified `<path>/<file>.todo.yaml/<id>` reference in a document resolves in its file family; no id twice in one file (`stranded`, `duplicate-id`, `ref-*`, ...); the declared debt (`stranded-known`, `ref-illustrative`) is not reported |
| `ai.claims` | 3 | error | a file's `ACTIVE SET` header matches its todos: the open count, the series, the blocked set, a stale in-progress claim (`claim-count`, `claim-series-count`, `claim-series-set`, `claim-blocked`, `claim-stale-in-progress`, `no-checkable-claim`); its repair (`--fix`) writes every header's recomputable values back (`repairHeader`) and leaves a claim it declines to author as a note |
| `ai.quotations` | 4 | error | a code block a document attributes to a source file (a `From` line naming the file in a code span above the block, or the caption `*(from ...)*` below it) is in that file (`quotation-not-in-source`; `quotation-corpus-unread` when no attribution resolves) |
| `ai.scope` | 5 | warning | a live todo's `scope.files` names files, not a bare directory that hides files other live todos name |
| `ai.artefacts` | 6 | warning | a path a live todo scopes is on disk (`artefact-elsewhere`: its basename elsewhere in the package; `artefact-unresolved`; `artefact-absent`) |
| `ai.dispatch` | 7 | warning | an `in-progress` todo has a queue run behind it (`dispatch-abandoned`: its claiming run ended); its repair (`--fix`) sets each abandoned mark back to `not-started` (`resetStatus`, the status line only) and leaves a mark whose status line it cannot place as a note |
| `ai.ownership` | 8 | warning | a todo file outside `_ai` is a workspace root's `workspace.todo.yaml` beside its `.code-workspace` (`stray-todo-file`, `misplaced-workspace-todo`) |
| `ai.blocking` | 9 | error | `blocking` is the reverse of the live `blocked_by` entries naming the todo |
| `ai.layout` | 10 | error | every tracked path of `_ai` fits the allow-list of its top level and a quest's (`stray`), and no line of `schemas/ai_layout_exceptions.txt` is stale (`stale-exception`) |
| `ai.quest-records` | 11 | error | every quest folder has its `quest.yaml`, valid against `.tom/json-schema/ai/quest.schema.json` and naming only repositories of the `repos.yaml` files; descriptors `quest_repos/<id>.quest.yaml` exactly for the repo-based quests (`quest-record`) |
| `ai.releases` | 12 | error | the release model: pointers resolve (`refDeleted`, `refStale`, `refToRef`, `refCycle`), `phases` against `comprised_of`, one release todo per release and its release phase todos, a group in at most one release, `product` a product of the quest, one candidates group per product |
| `ai.releases-advisory` | 12 | warning | a `processes` entry against its process and flow facet (`flowDefinitionMissing`, `flowStatusUnknown`, `processPositionUnknown`), a `scope.projects` entry no listed project (`projectUnknown`) |
| `ai.commit-scope` | scope | error, `--staged` only | the staged paths carry no neighbouring session's work: one quest directory, shared `schemas/` not mixed with quest work, a quest's todo file not with its trail (`multi-quest`, `shared-mixed`, `family-mixed`; `TOM_AI_WIDE_COMMIT=1` lets a deliberate wide commit through), no staged module importing a sibling it leaves behind (`orphan-import`, no hatch) |
| `ai.commit-guard` | guard | error, `--staged` only | the commit being made, read from the git index against HEAD (never the shared working tree): the staged todo files fit the staged schema (`data`), a schema edit invalidates no valid file (`schema-edit`), the staged files' edges resolve (`reference`), no edge that resolved at HEAD is stranded (`reference-regression`), a modified file drops no id into nowhere (`erasure`), an added path fits the layout (`layout`); a repository path list that does not decode is refused (`paths-unreadable`) |
| `ai.commit-guard-advisory` | guard | warning, `--staged` only | what the commit does not carry: todo files on disk that do not validate (`disk-invalid`, never blocking: the on-disk read can catch a file mid-write), and the counts of passes 5 and 6 (`advisory`) on a commit that touches the corpus |

The engines are pure functions over an `AiCorpus` (`AiCorpus.onDisk`, or `AiCorpus.fromTexts` for blobs read from the
git index), so the commit guard runs the same passes on the index and on HEAD. Their tests are the guard's Python
suites ported (`test/check/ai/`); the parity runners there (`*_parity_test.dart`, skipped unless `TOM_AI_PARITY_OUT`
is set) write the findings of the live corpus for the parity period of the `_ai` hook, `ai_scope_parity_test.dart` the
whole scope through the runner.

The two repairs of the guard's `--fix` are these rules' repairs: `buildkit :check --scope _ai --rule ai.claims --rule
ai.dispatch --fix` from the Tom root. They run only when asked for, never in the pre-commit hook (a staged run refuses
`--fix`).

## A run

1. **Items.** One item per rule and scope: a `file` or `project` rule per
   selected project (the natures of its target permitting), a `repository`
   rule per repository of the project scope, a `workspace` rule once. Each
   item's configuration comes from the model (`ruleSettings`): parameters,
   severity, `off` with its reason, exceptions. A value set at a level the
   rule does not allow is a `checks.not-allowed` finding and is not applied.
   A rule's condition (its `applies`, or the deepest `checks: when:`) is an
   eval callback: where it is false the item is skipped with it as the
   reason.

   **Repairs.** With `CheckOptions.fix`, every item of a rule with a repair
   (`fixes`) that is not off or skipped runs its `fix` on its scope first;
   `CheckRun.fixes` lists per item the files it wrote and the notes it left
   for a human. The items are checked afterwards, so the report is the state
   after the repairs.
2. **Cache keys.** An item's key covers the rule's id, version and
   fingerprint, the tool's and the Dart SDK's versions, the scope, the
   effective parameters, severity and exceptions, the content hash of every
   declared input and the external tools' versions. Content hashes are taken
   on demand and kept by size and modification time
   (`.dart_tool/buildkit/check-hashes.json` of the workspace folder), so an
   unchanged file is not read again.
3. **Cache.** Every verdict is kept, failing ones with their findings
   (`.dart_tool/buildkit/check-cache/`, written atomically, the oldest pruned
   past 5000 entries). A rule that is not deterministic is never cached;
   `useCache: false` (`--no-cache`) runs every item.
4. **Batches.** The items not served from the cache are grouped per scope:
   one project (or repository) with all its file and project rules, run one
   after the other on the scope's snapshot — its file list (one walk of the
   folder, nested projects left to their own scopes) and each file's text and
   YAML read once for every rule of the batch. Workspace rules run as one
   batch over the selection. With `jobs` above 1 the batches run in
   long-lived worker isolates, one batch per worker at a time; a batch's
   D4rt rules run after its native ones, one after the other, and D4rt
   batches go only to the first `interpreterJobs` workers, which keep their
   interpreter warm for the run ([d4rt.md](d4rt.md)). With one job the
   native batches run in the runner's isolate and the D4rt batches in one
   worker isolate. A batch whose items all come from the cache builds no
   snapshot.

   **Timeouts.** An item may run for its rule's `timeout` (900 s unless the
   rule says otherwise; `CheckOptions.itemTimeout` sets it for a whole run).
   An item in a worker that does not answer within it is stopped: the worker
   isolate is ended, the item reported `timed-out` (`stopped after its
   timeout of 900 s`, never cached, failing the run), and the batch goes on
   from its next item on a fresh worker. A native item in the runner's own
   isolate is reported `timed-out` once it yields past its timeout.
5. **Exceptions.** A finding an exception covers (its rule, its path glob
   relative to the file's folder, its `match` against the finding's subject)
   is reported excepted and does not fail its item. An exception in a
   `buildkit.yaml` covers only its project: the findings in files below its
   folder, and every finding of the project's own items, also one in a
   document outside the folder that a rule judges for the project (a
   specification `docs.api-names` reads); its `path` then names the file with
   `..`. One with a `count` covers exactly
   that many findings or none. An exception past its `until` date or whose
   todo is completed is a `checks.expired-exception` finding and covers
   nothing; one that matches nothing is a `checks.stale-exception` finding (a
   workspace or repository exception is judged only by a run no project,
   repository or path narrows, and only when every item that could use it
   ran: the deepest item holding its path's literal prefix and every item
   below it, so a `--scope` run never judges an exception for files it did
   not read).
6. **Result.** An item fails when it has an error finding no exception
   covers; a rule that throws is an `error` item, and the run goes on. The
   record (`CheckRun.record`) holds every item with its findings, the parts
   (selection, cache keys, each batch, exceptions) and the cache's hits and
   misses; `CheckRun.batches` times each batch. Exit code 1 when an item
   failed.

## Selection

`CheckSelection`: projects (globs on id, name or path), repositories, paths
(the projects at, below or above them) and rules (an id, or a group:
`links` selects `links.*`). `changed: true` runs the full selection, served
from the cache, and reports only the findings in files changed against HEAD
(git; unmanaged and tool-owned clones left out) and the findings that are new against the last stored run of the
workspace folder.

`scopes` (`--scope`) keeps the items whose scope is at or below one of the paths: `_ai` keeps the AI state's
repository rules, and a workspace rule (its scope the workspace folder) is left out. `staged: true` (`--staged`) judges
the commit being made: a rule's `staged` (`StagedUse`) says what it does then — `skip` (the default: a staged run
leaves it out), `judge` (it runs in both kinds of run), `only` (it runs in a staged run and nowhere else); the
snapshot says `staged`, the rule reads the git index itself, and nothing is served from or written to the cache.
