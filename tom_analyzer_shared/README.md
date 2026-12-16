# tom_analyzer_shared

> Part of the **Tom framework** by al-the-bear.
> © 2024–2026 Peter Nicolai Alexis Kyaw — BSD-3-Clause, see [LICENSE](LICENSE).

Shared analyzer-summary caching infrastructure reused by Tom code generators
(reflection, d4rt bridges, …).

Every tool that builds on the Dart `analyzer` package pays the same tax: before
it can look at *your* code, the analyzer must resolve and analyse *all of your
dependencies* — Flutter, `provider`, `meta`, the SDK itself. For a code
generator that runs repeatedly, re-analysing the same stable packages on every
run is pure waste. `tom_analyzer_shared` removes that waste by building analyzer
**summaries** (`.sum` files) for the dependencies whose versions cannot change
between runs, caching them in a shared workspace directory, and handing the
paths back so the analyzer loads pre-digested type information instead of
re-scanning sources.

It was extracted from `tom_reflection_generator` so that more than one
generator could share one cache, and it is consumed today by both the
reflection generator and the d4rt bridge generator.

---

## Overview

The analyzer can be told, when it constructs an analysis context, "here are some
pre-built summaries — trust them instead of reading these packages from source":

```dart
AnalysisContextCollectionImpl(
  includedPaths: [projectRoot],
  sdkSummaryPath: ...,        // a prebuilt SDK summary
  librarySummaryPaths: ...,   // prebuilt package summaries
);
```

The hard part is producing those summaries correctly: knowing *which* packages
are safe to cache, locating their sources in the pub cache and the SDK, building
each summary **after** the summaries it depends on, and storing them under a
stable name — the package, its version and the dependency closure it was linked
against — so the next run finds them. `tom_analyzer_shared`
owns that pipeline:

```text
pubspec.lock ──▶ DependencyResolver ──▶ which deps are cacheable?
                                          │  (hosted + SDK; path by content key)
                                          ▼
                 SummaryGenerator ──▶ build SDK summary, then each package
                                          │  summary in topological order
                                          ▼
                 SummaryCacheManager ──▶ <tool-cache>/analyzer-cache/
                                          │  {package}@{version}+{closure}.sum
                                          ▼
            SummaryCacheResult { summaryPaths, sdkSummaryPath } ──▶ analyzer
```

The `<tool-cache>` root is the **shared Tom tool-cache directory** resolved by
`ToolCacheLocator` (see [The shared tool cache](#the-workspace-tool-cache)), so the
same hosted-package summary is generated once and reused across every project
and tool on the machine.

The whole pipeline is wrapped by one function — `runSummaryCacheStage` — that a
CLI tool calls once and then feeds the result straight into its analysis
context. Given a member of a Dart pub workspace, it resolves through the
workspace root's `pubspec.lock`. The individual stages are public too, for
tools that need finer control.

### Why only some dependencies are cached

A summary is keyed by `{package}@{version}` and the dependency closure it was
linked against. That key is only trustworthy when the version pins the
*content* — which is true for **hosted** (pub.dev) and **SDK** packages, and
false for **path** and **git** dependencies, whose files can change without the
version changing. So `tom_analyzer_shared` caches hosted and SDK packages and
leaves git dependencies to be analysed from source every run. A **path**
dependency is cached when the caller asks for it
(`runSummaryCacheStage(cachePathDependencies: true)`): it is then keyed by its
*content* — a hash of its `pubspec.yaml` and its `lib/` sources, cache version
`path+<hash>` — so an edit gives it a new summary name, and the packages whose
closure holds it follow. This is the rule encoded in
`PackageDependency.isCacheable`.

The closure is part of the key because one `name@version` is linked against
different dependency versions in different projects: each closure has a bundle
of its own (`{package}@{version}+{closure-hash}.sum`), a version change anywhere
in a package's closure gives it — and every package depending on it — another
name, and no run ever deletes a bundle another run may be linking against.
Bundles of closures no project uses any more are reclaimed by
`analyzer_cache_gc clean`.

---

## Installation

```yaml
dependencies:
  tom_analyzer_shared: ^0.13.1
```

Or from the command line:

```sh
dart pub add tom_analyzer_shared
```

Then import the single entry point:

```dart
import 'package:tom_analyzer_shared/tom_analyzer_shared.dart';
```

Requires Dart SDK `^3.10.4`. It depends on `analyzer`, `path`, and `yaml`. It is
a `dart:io` package (it reads `pubspec.lock`, the pub cache, and the SDK), so it
runs on desktop, server, and CLI hosts.

---

## Features

| API | Kind | Purpose |
| --- | --- | --- |
| `runSummaryCacheStage` | function | The one-call orchestration entry point used by CLI tools |
| `SummaryCacheResult` | class | The returned `summaryPaths` + `sdkSummaryPath`, ready for the analyzer |
| `DependencyResolver` | class | Parses `pubspec.lock`; resolves hosted/SDK source locations |
| `pubResolutionRoot` | function | The directory whose lock resolves a project: the workspace root for a pub workspace member |
| `PackageDependency` | class | One resolved dependency: name, version, source, cacheability |
| `DependencySet` | class | Dependencies split into `cacheable` / `uncacheable` |
| `DependencyListExtensions` | extension | `hosted` / `sdk` / `paths` / `cacheable` / `findByName` |
| `SummaryGenerator` | class | Builds the SDK summary and per-package summaries in topological order |
| `SummaryGenerationResult` | class | Counts of generated / skipped / failed + per-package errors |
| `SummaryCacheManager` | class | Reads/writes `.sum` files; cache paths, stats, cleanup |
| `CacheStats` | class | Cache directory size and file count |
| `ToolCacheLocator` | class | Resolves the workspace-local tool-cache root (env → workspace-root `.tom` → `<start>/.tom`) |
| `PhaseTimings` | class | (`phase_timings.dart`) Opt-in phase timings of a generator run (`--timings`): nested phases with self and inclusive time, counted lookups, the table report |
| `timedPhase` / `timedPhaseSync` / `timedCount` | functions | The hooks: measure or count when timings are on, call straight through when off |

---

## Quick start

Most callers need exactly one function. Resolve, generate what's missing, and
get the paths to hand to the analyzer:

```dart
import 'package:analyzer/src/dart/analysis/analysis_context_collection.dart';
import 'package:tom_analyzer_shared/tom_analyzer_shared.dart';

Future<void> analyse(String projectRoot) async {
  final result = await runSummaryCacheStage(projectRoot, verbose: true);

  final collection = AnalysisContextCollectionImpl(
    includedPaths: [projectRoot],
    sdkSummaryPath: result?.sdkSummaryPath,
    librarySummaryPaths: result?.summaryPaths ?? const [],
  );
  // … use `collection` to analyse the project's own sources …
}
```

`runSummaryCacheStage` resolves dependencies from `pubspec.lock`, builds any
summaries not already in the shared tool cache's `analyzer-cache/` sub-directory
(see [The shared tool cache](#the-workspace-tool-cache)), and returns a
`SummaryCacheResult`. On the first run it generates the cache; on later runs it
finds everything present and returns immediately. It returns `null` when no
dependencies could be resolved or no summaries are available, so the
null-aware `result?.…` is the intended usage.

---

## Example projects

[`example/tom_analyzer_shared_example.dart`](example/tom_analyzer_shared_example.dart)
is a runnable program. It creates a small project in a temporary directory and
shows dependency resolution, the cache partition and file names, closure
fingerprints, a grouped bundle build and summary stamps, writing nothing
outside the temporary directory:

```sh
dart run example/tom_analyzer_shared_example.dart
```

A larger worked sample lives in the samples folder:

| Sample | Demonstrates |
| ------ | ------------ |
| [`tom_build_base_advanced_analyzer_sample`](../tom_basics_samples/tom_build_base_advanced_analyzer_sample/) | A small nestable, traversal-driven tool that exercises the cacheability rule, dependency resolution and the on-disk summary cache per project, then reports the cold→warm cache-hit payoff — end to end and offline. |

The [usage](#usage) sections below and the consumers named under
[ecosystem](#ecosystem) are the inline reference.

---

## Usage

### The one-call stage

`runSummaryCacheStage` takes the project root and a handful of optional flags
that mirror what a generator CLI exposes:

```dart
final result = await runSummaryCacheStage(
  projectRoot,
  verbose: true,                 // detail each generated/failed package
  rebuildCache: false,           // true → clear the cache first
  showCacheStatus: false,        // true → print status and return null
  cacheOnlyPackages: const [],   // non-empty → only these packages
  log: print,                    // redirect output (defaults to print)
);
```

- `rebuildCache` clears the `analyzer-cache/` sub-directory before generating —
  use it when a summary may be stale (e.g. after an SDK upgrade).
- `showCacheStatus` prints a per-package CACHED/MISSING report and returns
  `null` without doing heavy work — the implementation behind a `--cache-status`
  flag.
- `cacheOnlyPackages` narrows generation to named packages for targeted
  rebuilds.
- `log` redirects the human-readable progress lines to your own sink.

### Resolving dependencies

When you need the dependency list itself — to inspect it, filter it, or drive a
custom generation — use `DependencyResolver`. It parses `pubspec.lock` and
classifies every entry:

```dart
final resolver = DependencyResolver();
final deps = await resolver.resolveVersionedDependencies(projectRoot);

for (final dep in deps) {
  print('${dep.cacheKey}  source=${dep.source}  cacheable=${dep.isCacheable}');
}
```

A `PackageDependency` carries the `name`, exact `version`, `source` (`hosted`,
`sdk`, `path`, `git`), and the source-specific extras (`hostedUrl`, `sdkName`,
`path`). Its two derived members are the heart of the package:

- `isCacheable` — `true` for `hosted` and `sdk` sources, and for a `path`
  source keyed by content (`contentHash`, set by
  `DependencyResolver(contentKeyedPaths: true)`).
- `cacheKey` — `'{name}@{cacheVersion}'`, the cache file stem; `cacheVersion`
  is the version, or `path+<contentHash>`.

```dart
const dep = PackageDependency(name: 'provider', version: '6.1.2', source: 'hosted');
print(dep.isCacheable); // true
print(dep.cacheKey);    // provider@6.1.2
```

`DependencySet.from(deps)` splits a list into `cacheable` / `uncacheable`, and
the `DependencyListExtensions` give you focused views:

```dart
final set = DependencySet.from(deps);
print(set.cacheable.length);        // hosted + sdk (+ path by content)
print(deps.hosted.map((d) => d.name));  // hosted only
print(deps.findByName('flutter')?.cacheKey);
```

### The workspace tool cache

Summaries live in a **workspace-local Tom tool-cache directory** — the workspace's
`.tom/` folder — so the same hosted-package summary is generated once and reused
by every project and tool *in that workspace*. `ToolCacheLocator.resolve` picks
the root — the first branch that applies wins:

1. **`TOM_TOOL_CACHE` environment variable** — set it to point the cache at a
   fast disk, a shared CI cache, or a RAM-backed directory.
2. **The workspace root's `.tom` directory** — the search walks up from the
   start directory to the nearest **workspace root** (a directory holding
   `buildkit_master.yaml`, the build tools' one workspace marker) and returns that
   root's `.tom` directory as the cache root (analyzer summaries then live in
   `.tom/analyzer-cache/`). Keying off the committed workspace-root marker rather
   than the nearest `.tom` means nested project-level `.tom` directories never
   fragment the cache — every tool in the tree shares the one
   `<workspace>/.tom/analyzer-cache/`.
3. **Workspace-local fallback `<start>/.tom`** — when no workspace-root ancestor
   exists.
   The resolver **never** falls back to a machine-global directory such as
   `~/.config/dart`; the cache is always inside the workspace tree.

```dart
final root = ToolCacheLocator.resolve(startDirectory: projectRoot);
// e.g. <workspace>/.tom  (branch 2 — the committed workspace .tom)

// Override the resolution explicitly:
//   TOM_TOOL_CACHE=/fast/disk/cache  → branch 1
```

`resolve` only reads the filesystem; the directory is created lazily the first
time a summary is written. Each artefact kind uses a named sub-directory of the
root (analyzer summaries use `analyzer-cache/`) so different kinds never collide.

### The cache directory

`SummaryCacheManager` owns the `analyzer-cache/` sub-directory of that shared
tool cache and the file naming. You construct it with the workspace root (which
seeds the `ToolCacheLocator` ancestor search) and ask it for paths or status —
it never guesses a layout the analyzer can't find:

```dart
final cache = SummaryCacheManager(projectRoot);
final resolver = DependencyResolver();
final cacheable = await resolver.resolveCacheableDependencies(projectRoot);
final fingerprints = await SummaryGenerator(
  cacheManager: cache,
  dependencyResolver: resolver,
).computeDependencyFingerprints(cacheable);         // closure of each package

print(cache.cacheDirectory);                       // <tool-cache>/analyzer-cache/<major>/<sdk>+d<data>
print(cache.getCachePath('provider', '6.1.2',      // …/provider@6.1.2+<closure-hash>.sum
    fingerprint: fingerprints['provider']!));
print(cache.getSdkSummaryPath());                  // …/sdk@<dart-version>.sum

final stats = await cache.getStats();              // CacheStats
print('${stats.summaryCount} files, ${stats.totalSizeMB.toStringAsFixed(1)} MB');
```

The directory is partitioned by what wrote the bundles, because the analyzer's
summary format is readable only by the analyzer that wrote it: the analyzer
major, then the toolchain — the Dart SDK version and the linked analyzer's
`AnalysisDriver.DATA_VERSION` (`analyzerDataVersion`, e.g. `3.13.7+d752`). The
data version is the exact format key: analyzer 14.5.0 and 14.7.0 on one SDK
write bundles the other cannot read, and land in different partitions. A tool
keeping one summary file of its own (an SDK summary it ships) records the same
key in a `SummaryStamp` beside it and rebuilds when the stamp differs.

Pass `cacheDirectory:` to bypass the shared-cache resolution entirely (tests and
callers that manage their own layout), or `environment:` to override the
process environment the locator consults.

It also offers `hasSummary`, `findMissingSummaries`, `loadSummary`, `markUsed`
and `clearCache` for tools that manage the cache lifecycle directly. The
fingerprints come from `SummaryGenerator.computeDependencyFingerprints`.

Nothing deletes a bundle on its own: a run marks every bundle it loads as used,
and `analyzer_cache_gc clean --older-than <days>` removes retired partitions
and, in the partitions that stay, the files no run has used since then
(`--dry-run` shows what it would remove).

### Generating summaries directly

`SummaryGenerator` is the engine `runSummaryCacheStage` drives. Use it directly
when you want to control SDK-vs-package ordering or capture per-package errors:

```dart
final generator = SummaryGenerator(
  cacheManager: cache,
  dependencyResolver: resolver,
);

await generator.generateSdkSummary();              // dart:core / dart:ui first

final cacheable = await resolver.resolveCacheableDependencies(projectRoot);
final result = await generator.generateMissingSummaries(
  cacheable,
  onProgress: (pkg, current, total) => print('  ($current/$total) $pkg'),
);

print('generated=${result.generated} skipped=${result.skipped} '
    'failed=${result.failed} total=${result.total}');
for (final entry in result.errors.entries) {
  print('  ${entry.key}: ${entry.value}');         // why a package failed
}
```

The SDK summary is built **first** because package summaries resolve `dart:core`
(and, under Flutter, `dart:ui`) from it. Package summaries are then built in
**topological order** so each can reference its dependencies' summaries. A
single package failing to summarise is recorded in `errors` and does not abort
the rest — the analyzer simply falls back to analysing that one from source.

### One grouped bundle for an embedded editor

`GroupedPackageBundleBuilder` writes one `packages.sum` covering every package
reachable from one or more resolved package directories — what an embedded
Dart editor loads for analysis without an SDK. Read it with an SDK summary
built against the **same** SDK: for Flutter packages, the Dart SDK with
Flutter's embedder libraries (`dart:ui` …). The builder links against that SDK
itself — the embedder of the packages' own `sky_engine`, or the one given —
and names it in the result, for the SDK summary:

```dart
final bundle = await GroupedPackageBundleBuilder()
    .buildFromDirs(['path/to/app'], sdkPath: sdkPath);
final sdkSummary = await buildSdkSummary(
  resourceProvider: PhysicalResourceProvider.INSTANCE,
  sdkPath: sdkPath,
  embedderYamlPath: bundle.embedderYamlPath, // null without Flutter
);
```

A bundle linked against the plain SDK drops Flutter's `export 'dart:ui'
show ...` lines, and `TextDirection`, `Color`, `Offset` … are undefined to
code read against it. `flutterEmbedderYamlInPackageRoots`,
`flutterEmbedderYamlInSdk` and `dartSdkWithEmbedder` are the lookups and the
SDK the builder uses.

---

## Architecture

```text
package:tom_analyzer_shared/tom_analyzer_shared.dart   (single entry point)
        │
        ├── runSummaryCacheStage()  ── orchestration ──┐
        │        returns SummaryCacheResult            │
        │                                              ▼
        ├── DependencyResolver  ── pubspec.lock ──▶ List<PackageDependency>
        │        resolveVersionedDependencies / resolveCacheableDependencies
        │        getHostedPackagePath / getSdkPackagePath / getFlutterSdkPath
        │
        ├── SummaryGenerator  ── generateSdkSummary / generateMissingSummaries
        │        topological order ──▶ SummaryGenerationResult
        │
        ├── SummaryCacheManager  ── <tool-cache>/analyzer-cache/
        │        getCachePath / getSdkSummaryPath / getStats / clearCache
        │
        └── ToolCacheLocator  ── resolves <tool-cache> root
                 TOM_TOOL_CACHE → workspace-root .tom → <start>/.tom (workspace-local)
```

| Type | Role |
| --- | --- |
| `runSummaryCacheStage` | One-call stage: resolve → generate missing → return paths |
| `SummaryCacheResult` | `summaryPaths` + `sdkSummaryPath` for the analysis context |
| `DependencyResolver` | Parses `pubspec.lock`; locates hosted/SDK sources |
| `PackageDependency` | One resolved dependency (`isCacheable`, `cacheKey`) |
| `DependencySet` | Cacheable / uncacheable partition of a dependency list |
| `SummaryGenerator` | Builds SDK + package summaries, topologically ordered |
| `SummaryGenerationResult` | generated / skipped / failed counts + error map |
| `SummaryCacheManager` | The `.sum` cache directory: paths, stats, cleanup |
| `CacheStats` | Cache file count and total size |
| `ToolCacheLocator` | Resolves the shared Tom tool-cache root for all artefacts |

The cache is keyed by package name, version and dependency closure, so it is
safe to share across tools, projects and concurrent runs: two generators pointed
at the same workspace reuse each other's summaries, two projects resolving
different closures keep a bundle each, and nothing in the key depends on which
tool wrote it.

---

## Ecosystem

`tom_analyzer_shared` is the analyzer-tooling member of the
[`tom_ai/basics`](../) foundation layer. Its consumers are Tom's code
generators, which all need a resolved analysis context fast:

- **`tom_reflection_generator`** — generates reflection metadata; the package
  was originally extracted from it.
- **`tom_d4rt_generator`** — generates d4rt bridge classes for native Dart APIs.

Both declare `tom_analyzer_shared` as a dependency and call
`runSummaryCacheStage` so they share one `.tom/analyzer-cache/` directory per
workspace. Adding a third generator is a matter of the same one-call stage — the
cache it shares is already there.

Sibling foundation packages:
[`tom_basics`](../tom_basics/) ·
[`tom_basics_console`](../tom_basics_console/) ·
[`tom_basics_network`](../tom_basics_network/) ·
[`tom_build_base`](../tom_build_base/).

---

## Further documentation

- [User guide](doc/analyzer_shared.md) — concepts, the cache layout, every
  stage of the pipeline, cleanup, errors and limits.
- [Example](example/tom_analyzer_shared_example.dart) — a runnable walk
  through the API on a temporary project.
- [`../README.md`](../README.md) — the `tom_ai/basics` package map.
- The `analyzer` package's `AnalysisContextCollectionImpl` is the consumer of
  this package's output; its `sdkSummaryPath` / `librarySummaryPaths` parameters
  are what `SummaryCacheResult` is built to fill.

---

## Status

- **Version:** 0.13.1
- **Tests:** a `test/summary/` suite covering dependency resolution, the cache
  manager, summary generation, and an end-to-end integration test
  (`dart test` / `testkit :test`).
- **Analysis:** clean under `package:lints` (`dart analyze` — no issues).
- **Platforms:** any Dart runtime with `dart:io` (desktop, server, CLI).
