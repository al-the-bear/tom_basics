# tom_build_kit_base

> Part of the **Tom framework** by al-the-bear.
> © 2024–2026 Peter Nicolai Alexis Kyaw — BSD-3-Clause, see [LICENSE](LICENSE).

The BKOM of the Tom build tools: the workspace as buildkit sees it. It discovers the Tom root, the repositories and the
projects with their natures, types the build files (`buildkit.yaml`, `buildkit_master.yaml`) with their schema
declarations and an editor that keeps comments and layout, and holds the application locks and the tool cache — the
generic Dart and Flutter build features buildkit keeps.

It is hand-written, beside the generated object models: buildkit works on the workspace and keeps its own share of
the workspace model. The workspace model of [tom_aibuild_base](../tom_aibuild_base/README.md) (the WSOM) extends it.
It depends on [tom_build_base](https://pub.dev/packages/tom_build_base), not on the WSOM, the FOM or the POM.

## Installation

```yaml
dependencies:
  tom_build_kit_base: ^0.1.0
```

## Quick start

```dart
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

void main() {
  final root = findModelRoot('.');
  print('root: ${root.path}${root.standalone ? ' (standalone)' : ''}');
  print('project files here: ${projectFilesIn('.')}');
}
```

`example/tom_build_kit_base_example.dart` prints the same for a folder.

## Features

- **Discovery** — `findModelRoot` finds the root, `repositoriesOf` composes the repositories from every `repos.yaml`
  of the tree, `traverseProjects` lists the projects of the project scope, `manifestProblems` reports what a
  manifest gets wrong.
- **Layout** — `TomRoot`, `WorkspaceFolder`, `Repository` (with its release
  and run worktrees), `Project`, `ConfigFile`, `DiscoveryProblem`.
- **Configuration** — `buildkit_master.yaml` and `buildkit.yaml` typed where
  the model knows a section, raw elsewhere; every setting with its origin
  (model default, workspace, repository scope, project); the `checks:`
  section and repository `scopes:`; the JSON schemas written from the Dart
  declarations; `ConfigEditor` writes keeping comments and layout.
- **Projects' own programs** — the `tools:` section of a `buildkit.yaml`
  (`ProjectTool`) and the AOT compile cache `buildkit :tool` and testkit's
  custom testers share (`ToolCache`); see
  [doc/project_tools.md](doc/project_tools.md).
- **Generated artefacts** — the `regenerate:` section of a `buildkit.yaml`
  (`RegenerateEntry`): fixtures, schemas, OpenAPI documents, migrations and
  assets, each with its inputs, outputs and generator (a command or a
  `tools:` program), which `buildkit :regenerate` runs.
- **Build, run and bench profiles** — `build-profiles:`, `application:`,
  `run:` and `bench:` of a `buildkit.yaml` (`BuildProfile`,
  `ApplicationConfig`, `RunProfile`, `BenchEntry`), which `buildkit :build
  --profile`, `:run --profile` and `:bench` read; a project's `pipelines:` is
  declared with the workspace's.
- **Packages and releases** — `package:` of a `buildkit.yaml`
  (`PackageConfig`: `vsix`, `deb`, `msix`, `macos`), which `buildkit
  :package` builds, and `release:` of a `buildkit_master.yaml`, at its top
  level and per `scopes:` entry (`ReleaseEntry`: kinds `snapshot`, `apt`,
  `vsix`, `website`), which `buildkit :release` publishes.
- **Native binaries in an app bundle** — `bundle-native:` of a
  `buildkit.yaml` (`BundleNativeConfig`): the files `buildkit
  :bundle-native` copies from the binaries layer into a macOS application
  bundle, each to its folder of the bundle, the executables signed ad hoc.
- **Test profiles** — the `test-profiles:` section of a `buildkit.yaml`
  (`TestProfile`): services from a Docker image or a Compose file, their
  readiness, environment, tags, time zones, PATH, tokens, `all-skipped:` and
  a `when:` callback, run by `testkit :test --profile <name>`; see
  [doc/test_profiles.md](doc/test_profiles.md).
- **Test families** — `conformance:` (a corpus, a runner per language, the
  parity table), `golden:` (a writer per language, compared byte for byte)
  and `examples:` (programs and their expected output) of a `buildkit.yaml`,
  and the `memcheck:`, `companion-app:` and `platform:` keys of a test
  profile (`ConformanceConfig`, `GoldenConfig`, `ExamplesConfig`,
  `MemcheckTarget`, `CompanionApp`, `PlatformTarget`), which testkit runs;
  see [doc/test_families.md](doc/test_families.md).
- **Application locks** — which packages are applications, their tracked `pubspec.lock`s, stale and held
  resolutions against pub.dev (`assessLock`, `PubDevIndex`, `HttpPubDevIndex` with its day cache), and the repair
  (`repairLocks`), which `buildkit :locks` runs and the rule `locks.current` checks.

## Documentation

- [doc/configuration.md](doc/configuration.md) — what the package reads besides the build files.
- [doc/project_tools.md](doc/project_tools.md) — a project's own programs and the tool cache.
- [doc/test_profiles.md](doc/test_profiles.md), [doc/test_families.md](doc/test_families.md) — the test sections
  testkit runs.
