# tom_build_kit_base

> Part of the **Tom framework** by al-the-bear.
> © 2024–2026 Peter Nicolai Alexis Kyaw — BSD-3-Clause, see [LICENSE](LICENSE).

The BKOM of the Tom build tools and the library of buildkit's commands. The BKOM is the workspace as buildkit sees it
(`tom_build_kit_base.dart`): `WorkspaceModel` discovers the Tom root, the repositories and the projects with their
natures, types the build files (`buildkit.yaml`, `buildkit_master.yaml`) with their schema declarations and an editor
that keeps comments and layout, and holds the application locks and the tool cache. The commands
(`commands.dart`) are buildkit's generic build commands — their definitions, executors and the libraries they use —
on which [tom_build_kit](../tom_build_kit/README.md) (`buildkit`) is a thin application.

It is hand-written, beside the generated object models; there is one workspace model, and
[tom_aibuild_base](../tom_aibuild_base/README.md) reads the AI state from it (`AiState.of(model)`). It depends on
[tom_build_base](https://pub.dev/packages/tom_build_base), not on tom_aibuild_base, the FOM or the POM: what the
commands need beyond that comes from the application through `BuildKitHooks`.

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

- **The workspace model** — `WorkspaceModel.discover` reads the root, the workspace folders, the repositories and the
  projects of the project scope with their configuration in one pass; `buildkit :projects --all` and `:model` list
  it. The project identity check (`identityFindings`: ids, names and custom natures) is what `:projects --check-ids`
  reports.
- **The WSOM files** — the model's readers fill the generated WSOM classes of `tom_aiom_dart`: `tomRootRecord`
  (`.tom/tom_root.yaml` as a `TomRootFile`, the source of `TomRoot.defaults`), `reposFiles` (every `repos.yaml` of
  the tree as a `ReposFile`, by its folder) and `aiWorkspaces` (`_ai/workspaces/<workspace>.yaml` as `AiWorkspace`
  records). `wsomProblems` holds what their generated readers refuse (`wsomInvalid`); the readers themselves
  (`readTomRootFile`, `readReposFile`, `readAiWorkspace`) never throw. The files are written by their own editors,
  which keep comments and key order. `aiFolder` is the `_ai` folder resolved through links once, so a root whose
  `_ai` is a symlink onto the machine's one clone names the clone's real path.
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

- **The commands** — every generic command's `CommandDefinition` (`buildkit_commands.dart`)
  and its executor (`createBuildKitBaseExecutors()`): the build tools (`:versioner`, `:compiler`, `:runner`,
  `:build`, `:run`, `:bench`, `:pipeline`, `:regenerate`, `:tool`), the documentation tools (`:apidoc`,
  `:apisummary`, `:apireference`, `:doccheck`, `:docsite`, `:mdformat`, `:doc-index`), configuration and locks
  (`:config-set`, `:config-add`, `:config-remove`, `:config-schemas`, `:locks`, `:stats`), packaging and releases
  (`:package`, `:bundle-native`, `:release`, `:publish`, `:licenses`, `:doctor`), pub and git commands, `:projects`,
  `:status`, `:unreferenced`, `:execute`, `:dcli`, `:findproject` and `:wssetup`; the incremental steps, the guided
  git flows and the binaries build. An application assembles its tool definition and executor map from them and its
  own commands.
- **Hooks** — `BuildKitHooks`: the application's tool definition and version, the D4rt engine (`:dcli`, `d4rt`
  pipeline steps), the API-summary check (`:apisummary`), the exported-API reader (`:unreferenced`), the quests' issue
  keys (`:projects --check-ids`) and the fleet's leak check (`:package`, `:release`), installed once with
  `BuildKitHooks.install` before a command runs. A hook left out makes its command say the tool cannot do it.

## Documentation

- [doc/configuration.md](doc/configuration.md) — what the package reads besides the build files.
- [doc/project_tools.md](doc/project_tools.md) — a project's own programs and the tool cache.
- [doc/test_profiles.md](doc/test_profiles.md), [doc/test_families.md](doc/test_families.md) — the test sections
  testkit runs.
