# Changelog

## 0.16.2

- **A bundle that sees `dart:ui` is named by the SDK summary it was linked
  against.** A package summary is linked against the SDK summary, and one
  whose closure holds `sky_engine` (Flutter and everything built on it) comes
  out differently whether that summary holds `dart:ui` or not: without it,
  Flutter's `export 'dart:ui' show ...` lines are dropped. Its fingerprint now
  ends with `dart-ui: yes` or `dart-ui: no`, so a bundle linked without
  `dart:ui` (on Windows before 0.16.1) is never read again once the SDK
  summary holds it. Bundles that do not see `dart:ui` keep their names.

## 0.16.1

- **The Flutter SDK is found on Windows.** `DependencyResolver.getFlutterSdkPath`
  fell back to `which flutter`, a command Windows does not have, so without
  `FLUTTER_ROOT` it found nothing there: the SDK summary was built without
  Flutter's embedder and cached as the summary of that Dart SDK, and every
  later run read Flutter against an SDK without `dart:ui`. tom_d4rt_generator
  then wrote Flutter bridges in which `Offset`, `Locale`, `VoidCallback` ...
  were unknown (`List<dynamic>` for `List<Offset>`). The search path is now
  read directly (`flutterSdkOnPath`: `;` and `flutter.bat` / `flutter.exe` /
  `flutter` on Windows, `:` and `flutter` elsewhere, symbolic links followed).
- **The SDK summary takes the embedder of the project's Flutter.**
  `SummaryGenerator.generateSdkSummary` uses the `sky_engine` the resolved
  project records, else the installed Flutter's, and rebuilds a cached SDK
  summary that lacks `dart:ui` when an embedder is found, so a summary left by
  a run that could not find Flutter is replaced.

## 0.16.0

- **Phase timings for the code generators.** `PhaseTimings` is the opt-in
  `--timings` collector tom_reflection_generator and tom_d4rt_generator each
  carried a copy of: phases nested through zone values with self and inclusive
  time (a re-entered phase counted once), counted lookups (calls and distinct
  keys), the phase table report (`report(title:, order:)`) and the table
  helpers a generator's own tables use. The hooks `timedPhase`,
  `timedPhaseSync` and `timedCount` call straight through when no collector is
  active. They are in the library `package:tom_analyzer_shared/phase_timings.dart`,
  not exported by `tom_analyzer_shared.dart`, so a tool declaring hooks of the
  same names still imports the main library.

## 0.15.1

- **A grouped package bundle is the same on every host.** `GroupedPackageBundleBuilder`
  sorted nothing: it summarized a package's libraries in the order the file
  system listed them (sorted on APFS, hash order on ext4 and NTFS), so the same
  packages made different bytes on Linux than on macOS, and a committed bundle
  read as stale there. The library URIs are now sorted.

## 0.15.0

- **A pub workspace member gets its summaries.** `runSummaryCacheStage` and
  `DependencyResolver.resolveVersionedDependencies` resolve a member of a Dart
  pub workspace (`resolution: workspace`) through the workspace root's
  `pubspec.lock` and package config instead of failing with "pubspec.lock not
  found"; path dependencies are relative to that root, and the stage locates
  the shared cache from the root, so member and root load the same summaries.
- `pubResolutionRoot(projectDir)`: the workspace root for a member (through
  `.dart_tool/pub/workspace_ref.json`, else the nearest package config above a
  `resolution: workspace` pubspec), the project itself otherwise.

## 0.14.0

- **Path dependencies can be cached, keyed by their content.**
  `runSummaryCacheStage(cachePathDependencies: true)` (and
  `DependencyResolver(contentKeyedPaths: true)`) gives every path dependency a
  `contentHash`: a SHA-256 of its `pubspec.yaml` and the `.dart` files under
  its `lib/`, with their paths (`DependencyResolver.pathContentHash`). Such a
  dependency is cacheable, and its summary is named and fingerprinted by
  `PackageDependency.cacheVersion`, `path+<contentHash>`: an edit gives it —
  and every package whose closure holds it — a new bundle, so a bundle of
  older sources is never read. Off by default; `tom_d4rt_generator` and other
  consumers keep analysing path dependencies from source.
- **A package without libraries no longer holds up its dependents.** `lints`
  and `cupertino_icons` have nothing under `lib/` to summarise; every package
  depending on one was refused as "the summaries of … are not in the cache"
  and analysed from source (`flutter_lints`, and with path caching the tom_core
  Flutter UI chain).
- A path dependency's root is taken from `package_config.json` when it is
  listed there (a `pubspec_overrides.yaml` can point elsewhere than the lock).
- `PackageDependency` equality includes `contentHash`; `cacheKey` is
  `name@cacheVersion`.

## 0.13.1

- **The tool cache's workspace root is the nearest `buildkit_master.yaml`**
  (tom_build_base 2.23.0's `findWorkspaceRootOrNull`, now required).
  `tom_workspace.yaml` and `.tom_metadata/tom_master.yaml` no longer mark a
  workspace; `ToolCacheLocator.workspaceRootMarkers` lists the one marker.

## 0.13.0

- **Breaking: a bundle is named by its dependency closure,
  `{package}@{version}+{closure-hash}.sum`.** Keyed by `name@version` alone,
  one package linked against different closures in two projects shared a
  file: each project's run took the other's bundle for stale and deleted it —
  while a concurrent run was linking against it (`PathNotFoundException`, then
  lost types; measured in `dart test -j 4` of tom_d4rt_generator). Each
  closure now has a bundle of its own, valid for as long as it exists, and no
  run deletes one: the invalidation pass, the dependents cascade and the
  `.sum.deps` fingerprint sidecars are gone. A version change anywhere in a
  package's closure gives it — and every package depending on it — another
  name.
  - `getCachePath`, `hasSummary`, `writeSummary`, `loadSummary` and
    `SummaryGenerator.generateSummary` take `fingerprint:` (the closure,
    `SummaryGenerator.computeDependencyFingerprints`);
    `findMissingSummaries` and `loadSummaries` take `fingerprints:`;
    `SummaryCacheManager.closureHash` is the name's closure part.
  - Removed: `getFingerprintPath`, `writeFingerprint`, `readFingerprint`,
    `isSummaryFresh`, `deleteSummary`, `cleanUnusedSummaries` and
    `SummaryGenerator.dependentsClosure`.
  - `writeSdkSummary` writes the SDK summary; `clearCache` removes every file
    of the partition.
  - `generateMissingSummaries` takes the graph and fingerprints it is given
    (`directDependencyGraph:`, `fingerprints:`) or computes them.
- **Bundles no run uses are swept by age.** A run marks every bundle it loads
  as used (`SummaryCacheManager.markUsed`, the file's modification time);
  `AnalyzerCacheGarbageCollector.sweepBundles` removes, in every partition, the
  files unused since a cutoff (bundles of closures no project resolves any
  more, temp files of an interrupted write, files of an older layout), and
  `analyzer_cache_gc clean --older-than <days>` runs it after the partition
  sweep. `SweptCacheFile` describes a removed file.
- `analyzer_cache_gc --version` reports the package version again (it was
  left at 0.7.5).
- The stage's verbose trace reads `using {package}@{version} from cache at
  <path>`.

## 0.12.0

- **A cached summary is complete, or it is not cached.** Two processes (or
  isolates) populating one empty partition at once left bundles missing types
  and libraries — measured: `yaml` 1.7 KB instead of 67 KB, `dcli_core` 13 KB
  instead of 65 KB — and a consumer lost types without a word. The causes, all
  fixed:
  - A pass did not link against bundles another process had written after it
    began: such a package was skipped as cached but left out of what its
    dependents were linked against. Every bundle on disk now counts, and a
    package is built only once every package of its dependency closure has a
    bundle (otherwise it is reported as not generated).
  - The generator wrote a `.dart_tool/package_config.json` into the package's
    pub-cache directory and deleted it afterwards, so two builds of one
    package removed it under each other. The package config and options file
    are now the generator's own, in a temporary directory; the package
    directory is only read.
  - Every writer of a bundle used the same temp file (`<bundle>.tmp`); each now
    writes its own and renames it into place.
- **`IncompleteSummaryException`.** `SummaryGenerator.generateSummary` throws
  it, writing nothing, when a library of `lib/` does not resolve or is missing
  from the bundle, or an import of the package's own or a declared
  dependency's library does not resolve. An unresolved import of a package it
  does not declare is warned about on stderr. The summary-cache stage names
  every package it could not generate and why, not only with `verbose`.
- **`SummaryGenerator.dependencyClosure`**, the transitive dependencies of a
  package in a direct-dependency graph.
- **`fingerprint-format: 4`**: bundles written before are rebuilt once.

## 0.11.0

- **Breaking: `SummaryStamp` records whether a summary holds `dart:ui`
  (`dartUi`, `dart-ui: yes|no`), not the embedder's path.** The Dart SDK
  version in the toolchain already names the Flutter release, and a path made
  a stamp committed beside a shipped summary true on one machine only (and
  every other machine rebuilt it). `SummaryStamp.current(embedderYamlPath:)`
  is unchanged.

## 0.10.0

- **The summary cache is keyed by the analyzer's data version.** The
  partition is `<analyzer-major>/<dart-sdk>+d<analyzer-data-version>`: the
  linked analyzer's `AnalysisDriver.DATA_VERSION`, which it raises whenever
  its stored format changes, joins the Dart SDK version. analyzer 14.5.0 and
  14.7.0 on one SDK write bundles the other cannot read (data versions 739
  and 752); keyed by major and SDK alone, one could read the other's. Existing
  partitions become retired ones for `analyzer_cache_gc`.
- New: `analyzerDataVersion`, `currentToolchainKey`,
  `analyzerDataVersionInPackageRoots` (the data version of the analyzer
  another package resolves, read from its source — whether summaries written
  now can be read there), and `SummaryStamp` — what wrote a summary, kept in
  `<summary>.stamp` beside it, for a tool that keeps a summary file of its own.
- **Breaking:** `AnalyzerCachePartition.dartSdkVersion` is `toolchain`, and
  `currentPartitionKey` takes `dataVersion`.

## 0.9.1

- New: `summaryLibraryUris` — the library URIs a summary holds, so a tool can
  tell whether an SDK summary was built with Flutter's `dart:ui` without the
  analyzer's internals.

## 0.9.0

- **Grouped bundles of Flutter packages resolve `dart:ui`.**
  `GroupedPackageBundleBuilder` linked `packages.sum` against the plain Dart
  SDK, so Flutter's `export 'dart:ui' show ...` lines were dropped and every
  `dart:ui` type Flutter re-exports (`TextDirection`, `Color`, `Offset` …) was
  undefined to code read against the bundle. It now links against the SDK
  with Flutter's embedder libraries: the `sky_engine` embedder among the
  packages, or `embedderYamlPath`. `GroupedPackageBundle.embedderYamlPath`
  names it, for building the matching SDK summary.
- New: `flutterEmbedderYamlInPackageRoots`, `flutterEmbedderYamlInSdk`,
  `dartSdkWithEmbedder` — the embedder lookups and the SDK with the embedder,
  shared by `SummaryGenerator` and the grouped builder.

## 0.8.1

- **A package's own analyzer excludes no longer drop files from its summary.**
  The summary generator analysed each package with its own
  `analysis_options.yaml`, so every file its `analyzer: exclude:` named had no
  analysis context: one `Failed to analyze …: Bad state: Unable to find the
  context to …` warning per file (televerse's `*.g.dart` / `*.freezed.dart`
  parts, a few hundred of them), and an excluded *library* was missing from the
  bundle (tom_d4rt_dcli's `*.b.dart` bridges). Packages are now analysed with
  an empty options file of the generator's own.
- `SummaryGenerator.fingerprintFormat` is `fingerprint-format: 3`, so bundles
  built before are rebuilt once.
- `tom_build_base` is constrained `^2.6.32` (it had no upper bound).

## 0.8.0

- **Migrated to `analyzer: ^14.1.0`** (from `^10.0.0`). analyzer 14.1 moved
  `AnalysisOptionsImpl` to `package:analyzer/src/analysis_options/`; the summary
  builder imports it from there.
- **The summary cache moves to the `14/` partition.** `analyzerMajorVersion`
  is 14, so bundles analyzer 10 wrote under `.tom/analyzer-cache/10/` are never
  read: analyzer 14 cannot decode them (it fails while reading their reference
  table). `test/summary/analyzer_version_test.dart` checks that the constant is
  the major of the resolved analyzer and of the pubspec constraint.

## 0.7.6

- **Package locations come from `.dart_tool/package_config.json` (scf32).**
  `DependencyResolver` guessed a hosted package at `$HOME/.pub-cache/…` and
  the Flutter SDK through `which flutter`. On Windows the pub cache is under
  `%LOCALAPPDATA%\Pub\Cache` and `which` is not a command, so every hosted
  package reported "no public libraries" and got no summary. The roots pub
  records in the package config are now read first (`resolveVersionedDependencies`
  loads them; `packageRootFromConfig` exposes them). The fallback guess also
  knows Windows' pub-cache location.
- **A summary is never linked against a dependency that has none.** On
  Windows the Flutter SDK packages were still found, so `flutter@3.44.6.sum`
  was built against a `vector_math` with no summary and no resolvable source:
  `Matrix4` went into it as an invalid type, and a bridge generator reading it
  lost every API that mentions `Matrix4`. `generateMissingSummaries` now skips a
  package whose cacheable dependency failed in the same pass, reporting it in
  `errors`; its source is analysed directly instead.
- **A package that is not on disk is a failure, not an empty package.**
  `generateSummary` throws when the resolved package directory does not exist,
  where it used to report "no public libraries" and return `false`.
- **Fingerprints carry a format line** (`SummaryGenerator.fingerprintFormat`).
  A bundle's fingerprint names the closure it was linked against, not whether
  every member of it had a summary, so a poisoned bundle looked fresh. Every
  bundle built before this release is therefore stale once and rebuilt.

## 0.7.5

- **Summary-cache invalidation is now closure-complete, so a poisoned cache
  self-heals in a single pass.** When a `.sum` is invalidated because its
  dependency-closure fingerprint no longer matches, deleting *only* that bundle
  left every bundle that depends on it still on disk, still linked against the
  deleted bundle's old layout. Feeding such a dependent to the analyzer (as a
  `librarySummaryPath` while generating a third package, or loading it directly)
  throws "Missing library"; the reflection/d4rt generator swallows that throw
  and falls back to a source scan — correct output, but the stale bundle was
  only deleted, never regenerated-and-relinked, so the cache took several runs
  to reach steady state. `runSummaryCacheStage` now expands the stale set to the
  full transitive-dependent closure (new pure `SummaryGenerator.dependentsClosure`)
  and deletes the whole affected subgraph up front, so every affected bundle is
  regenerated in dependency order before any consumer loads it — one run reaches
  steady state (0 invalidations, all sidecars written). The dependency graph is
  now built once per run via the new `SummaryGenerator.buildDirectDependencyGraph`
  and reused by fingerprinting, generation ordering, and the cascade (previously
  three separate pubspec reads). `computeDependencyFingerprints` gains an
  optional `directDependencyGraph` parameter to accept a pre-built graph.

## 0.7.4

- **Removed dead pre-partition scaffolding from `SummaryCacheManager`.** The
  `cleanOutdated()` no-op method and the two stale "check SDK version
  compatibility from summary metadata" TODOs are all superseded by the
  `<analyzer-major>/<dart-sdk-version>` partition key introduced in 0.7.1:
  toolchain compatibility is now guaranteed *structurally* by the cache path, so
  there is nothing to verify from per-summary metadata and nothing to sweep as
  "outdated" within a partition. `cleanOutdated()` (a documented no-op with no
  callers) is deleted rather than kept as a placeholder. Use
  `cleanUnusedSummaries()` to prune summaries that no longer match the resolved
  dependency set.

## 0.7.3

- **Opt-in garbage collector for orphaned analyzer-cache partitions.** The cache
  is partitioned by `<analyzer-major>/<dart-sdk-version>`, which makes it
  self-freshening (a toolchain change starts from an empty partition) at the
  acknowledged cost that *retired* partitions — from a Dart SDK or analyzer
  major the machine no longer uses — linger on disk forever. There is
  deliberately no automatic pruning, because the shared cache cannot safely know
  a partition is truly dead (another checkout pinned to an older SDK might still
  need it). New `AnalyzerCacheGarbageCollector` / `AnalyzerCachePartition`
  (exported from the package) enumerate partitions with their last-used time and
  size and delete those older than a caller-supplied cutoff, never touching the
  live partition unless explicitly told to. A matching `analyzer_cache_gc` CLI
  (built on the tom_build_base v2 tool framework) exposes `list` and
  `clean --older-than <days> [--dry-run] [--include-current]` so a human or CI
  can reclaim that space deliberately. Adds a `tom_build_base` dependency (CLI
  only) and a new `currentDartSdkVersion()` helper in `analyzer_version.dart`
  (reused by `SummaryCacheManager`).

## 0.7.2

- **Summary bundles invalidated when a *transitive* dependency changes
  version (dependency-closure fingerprinting).** A `.sum` bundle keyed only by
  its own `name@version` was silently stale when a package deeper in its
  dependency closure moved version — the classic case being `tom_crypto@1.0.0`
  linked against `tom_basics@1.0.0` (whose `TomBaseException` lived at
  `src/exception_base.dart`) after `tom_basics` moved to `1.0.1`
  (`src/exceptions/exception_base.dart`). Loading the stale bundle threw
  `Invalid argument(s): Missing library: package:tom_basics/src/exception_base.dart`
  when the analyzer lazily linked a subclass's supertype; code generators
  swallow that error and silently drop the affected classes (observed: the JWT
  bridge surface disappearing from `tom_core_d4rt` on regeneration).
  `SummaryCacheManager` now writes a `{package}@{version}.sum.deps` sidecar
  recording the sorted versioned closure each bundle was linked against.
  `runSummaryCacheStage` computes the expected closure fingerprint for every
  cacheable package, deletes and regenerates any bundle whose recorded
  fingerprint no longer matches (bundles with no sidecar — produced before this
  mechanism existed — are treated as stale so the cache self-heals), and never
  *loads* a bundle that is not fingerprint-fresh. `--rebuild-cache` is no longer
  needed to recover from a transitive-version-change poisoning.

## 0.7.1

- **Cache partitioned by Dart SDK version, not just analyzer major.**
  `SummaryCacheManager` now stores summaries under
  `<tool-cache>/analyzer-cache/<analyzer-major>/<dart-sdk-version>/` (previously
  the innermost segment was the analyzer major only). The analyzer's binary
  `.sum` format has **no stability guarantee within an analyzer major**, so a
  point Dart SDK upgrade can ship a format-incompatible analyzer of the same
  major. Keying only by major let a pre-upgrade bundle be read by the new
  analyzer, which crashed with `RangeError ... StringTable` (string-table
  misalignment) after the 2026-07-16 fleet SDK upgrade. The Dart SDK version is
  the AOT-safe toolchain-identity signal (the analyzer exposes no runtime
  version constant, and AOT-compiled generators cannot path-sniff their own
  `package_config`) and self-freshens on every SDK upgrade, so a toolchain
  change starts from an empty partition automatically — `--rebuild-cache` is
  never needed for *correctness*.

## 0.7.0

- **Workspace-local tool cache only — no machine-global fallback.**
  `ToolCacheLocator.resolve` now resolves the tool-cache root to the workspace's
  `.tom/` directory and **never** falls back to a machine-global location such as
  `~/.config/dart/tom_tool_cache`. Resolution order is now: `TOM_TOOL_CACHE` env
  override → the nearest ancestor **workspace root** (a directory containing
  `tom_workspace.yaml` or `.tom_metadata/tom_master.yaml`), whose `.tom`
  sub-directory is the cache root → `<start>/.tom` when no workspace-root
  ancestor exists. Analyzer summaries therefore live in
  `<workspace>/.tom/analyzer-cache/<analyzer-major>/`, matching the committed
  `.tom/analyzer-cache/` marker.
- **Keys off the workspace-root marker, not the nearest `.tom`.** Because the
  Tom tree contains nested project-level `.tom` directories (with no workspace
  marker), searching for the nearest `.tom` would fragment the cache into a
  nested project. Identifying the *workspace root* by its committed marker means
  every tool in the tree shares the single `<workspace>/.tom/analyzer-cache/`.
- **Fixes the stale-global-cache trap.** The 0.6.0 ancestor branch searched for
  `.tom/tom_tool_cache`, which never matched the committed `.tom/analyzer-cache/`
  layout, so resolution silently fell through to the machine-global Dart tool
  directory. Path-dependent workspaces now keep their cache in-tree where it
  belongs.
- **Breaking:** removed `ToolCacheLocator.defaultDartToolDirectory`, the
  `cacheDirName` constant, and the `dartToolDirectory` parameter of `resolve`
  (the machine-global fallback they served no longer exists). Added the
  `workspaceCacheDirName` constant (`'.tom'`). No workspace consumer referenced
  the removed symbols.

## 0.6.1

- **Auditable cache use.** `runSummaryCacheStage` now emits a per-summary
  trace under `--verbose` — `using {pkg}@{ver}.sum from cache at {path}` for
  every loaded package summary, plus one line for the SDK summary — so a run
  can be inspected to confirm the cache is actually being read rather than
  re-analyzed. Non-verbose output is unchanged (still the single
  `Loading N cached summaries.` line).
- `runSummaryCacheStage` gained an optional `cacheManager` argument so the
  whole stage can be exercised hermetically against a fixed cache directory
  (used by the new `summary_cache_stage_test.dart`). Defaults to the
  shared-cache manager, so existing callers are unaffected.

## 0.6.0

- **Shared tool-cache root for the summary cache.** `SummaryCacheManager` now
  resolves its cache *root* through the new `ToolCacheLocator` — the shared Tom
  tool-cache directory (`TOM_TOOL_CACHE` env override -> an ancestor
  `.tom/tom_tool_cache` -> the platform Dart tool directory) — so the same
  hosted-package summary is generated once and reused across projects and
  sibling generators, instead of a fixed `<workspace>/.tom/analyzer-cache`.
  `ToolCacheLocator.resolve()` only reads the filesystem; the directory is
  created lazily on first write.
- This composes with the analyzer-major partitioning from 0.4.1: summaries are
  stored under `<tool-cache>/analyzer-cache/<analyzer-major>/`, keeping the
  cross-analyzer-version poison guard while gaining the shared root.
- `SummaryCacheManager` gained `cacheDirectory` (bypass resolution entirely —
  used by tests and callers managing their own layout) and `environment`
  (overrides the process environment consulted by `ToolCacheLocator`)
  constructor arguments; the existing `analyzerMajor` argument is retained.
- Exports `ToolCacheLocator`. Folds in the out-of-band `0.3.0`
  (shared-tool-cache change, published on analyzer 8 and not previously in this
  checkout) on top of the analyzer-10 line (0.4.0-0.5.0).

## 0.5.0

- Added `GroupedPackageBundleBuilder` — builds one grouped `packages.sum`
  bundle from the **union** of several package dependency closures, for
  runtime SDK-free analysis in embedded Dart editors. Unlike `SummaryGenerator`
  (one versioned `.sum` per hosted/SDK package), this emits a single bundle
  covering every package reachable from one or more resolved
  `.dart_tool/package_config.json` files.
  - `buildFromDirs(packageDirs)` merges each directory's resolved config and
    summarizes the union; `buildFromPackageRoots(map)` is the lower-level
    counterpart for callers that already hold a name→root map.
  - The package URI resolver is ordered **before** `ResourceUriResolver` so
    emitted library URIs are portable `package:` URIs, never `file:///`.
  - Also exposes `readPackageRoots`, `mergePackageRootsForDirs`, and
    `SummaryConfigException` (the base-first home for this logic, previously
    duplicated in `tom_specs_clitool`).

## 0.4.1

- **Partition the summary cache by analyzer major version.**
  `SummaryCacheManager` now stores `.sum` bundles under
  `.tom/analyzer-cache/<analyzer-major>/` instead of a flat
  `.tom/analyzer-cache/`. `.sum` files use an analyzer-version-specific binary
  format, so a bundle written by analyzer N is undecodable by analyzer M (it
  crashes the reader with a `RangeError`). Because caches were keyed only by
  `package@version`, a cache populated under one analyzer major silently
  poisoned a tool that later ran under a different analyzer major. Keying the
  directory by analyzer major guarantees a tool only ever reads bundles its own
  analyzer can decode.
- Added `analyzerMajorVersion` — the compile-time analyzer-major constant this
  build targets (currently `10`). It is the AOT-safe source of truth for the
  cache partition (Tom code generators run AOT-compiled, where runtime package
  path-sniffing is unavailable). **Bump it in lockstep with the `analyzer`
  constraint in `pubspec.yaml`.**
- `SummaryCacheManager` gained an `analyzerMajor` constructor parameter
  (defaults to `analyzerMajorVersion`); intended for tests exercising the
  partitioning without rebuilding against a different analyzer.

## 0.4.0

- Migrated to `analyzer: ^10.0.0` (from `^8.4.1`). The package only depends on
  the internal summary2 / element APIs (`BundleWriter`,
  `PackageBundleFormat`, `AnalysisContextCollectionImpl`,
  `buildSdkSummary`, `LibraryElementImpl`, `library.fragments`), all of which
  are unchanged across analyzer 8.4 → 10. No source changes were required —
  this is a pure constraint bump. The SDK floor stays `^3.10.4` (analyzer 10
  only requires Dart `^3.9.0`).
- Note: version `0.3.0` was already published to pub.dev on `analyzer ^8.4.1`
  (out of band, not from this checkout), so this analyzer-10 migration ships as
  `0.4.0`.

## 0.2.0

- Added `resolveDartSdkPath()` and `looksLikeDartSdk()` — a robust runtime
  Dart SDK locator (in `src/sdk/dart_sdk_locator.dart`). The analyzer derives
  the SDK from `Platform.resolvedExecutable`, which is correct under `dart run`
  but fails for AOT-compiled tools (`dart compile exe`) where the executable is
  the tool itself, not the `dart` binary. The locator tries `DART_SDK` /
  `DART_HOME`, the resolved executable, and the `dart`/`flutter` executables on
  `PATH` (handling the Flutter `bin/cache/dart-sdk` layout), validating every
  candidate against the SDK marker file before returning it. The result is
  cached for the process lifetime.
- `SummaryGenerator` now uses `resolveDartSdkPath()` to locate the SDK summary
  directory, fixing a `PathNotFoundException` for
  `lib/_internal/allowed_experiments.json` when run from a compiled binary.

## 0.1.0

- Initial release. Extracted summary-caching infrastructure from
  `tom_reflection_generator` into a reusable library so multiple code
  generators (reflection, d4rt bridges, ...) can share the same
  `<workspace>/.tom/analyzer-cache/` directory.
- Public API:
  - `PackageDependency`, `DependencySet`
  - `DependencyResolver` (parses `pubspec.lock`, locates hosted/SDK
    package sources)
  - `SummaryCacheManager` (reads/writes `{name}@{version}.sum` files)
  - `SummaryGenerator` (generates the SDK summary and per-package
    summaries in topological order)
  - `runSummaryCacheStage()` and `SummaryCacheResult` — reusable
    orchestration helper that resolves dependencies, generates missing
    summaries, and returns the paths to pass to
    `AnalysisContextCollectionImpl`.
