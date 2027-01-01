# tom_aibuild_base

> Part of the **Tom framework** by al-the-bear.
> © 2024–2026 Peter Nicolai Alexis Kyaw — BSD-3-Clause, see [LICENSE](LICENSE).

The workspace model of the Tom build tools. It holds a Tom workspace as
typed objects — the root, the workspace folders, the repositories, the
projects and the AI state — filled by one discovery on the readers of
[tom_build_base](https://pub.dev/packages/tom_build_base). buildkit and
testkit read the workspace through it; a tool that needs only the
command-line framework stays on tom_build_base and carries neither the model
nor D4rt.

## Installation

```yaml
dependencies:
  tom_aibuild_base: ^0.4.1
```

## Quick start

```dart
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

Future<void> main() async {
  final model = await WorkspaceModel.discover('.');
  print('${model.projects.length} projects under ${model.root.path}');
  final project = model.projectById('BLDBAS');
  print('${project?.path} in ${project?.repository}');
  for (final problem in model.problems) {
    print(problem);
  }
}
```

`example/workspace_model_example.dart` prints what the model holds for a
folder.

## Features

- **Discovery** — `WorkspaceModel.discover(start)` finds the root, composes
  the repositories from every `repos.yaml` of the tree and lists the projects
  of the project scope exactly as `buildkit :projects --all` does.
- **Layout** — `TomRoot`, `WorkspaceFolder`, `Repository` (with its release
  and run worktrees), `Project`, `ConfigFile`, `DiscoveryProblem`.
- **Lookups** — `projectById`, `projectAt`, `repositoryOf`,
  `workspaceFolderOf`, `files(glob, scope)`, `yaml(path)`.
- **Configuration** — `buildkit_master.yaml` and `buildkit.yaml` typed where
  the model knows a section, raw elsewhere; every setting with its origin
  (model default, workspace, repository scope, project); the `checks:`
  section and repository `scopes:`; the JSON schemas written from the Dart
  declarations; `ConfigEditor` writes keeping comments and layout.
- **Model as JSON and edits** — `modelToJson` (its schema
  `buildkit_model.schema.json`), `editConfigFile` (set, add, remove by JSON
  Pointer, refusing schema violations), `validateSchema`; buildkit's
  `:model --json` and `:config-set`; see [doc/model_json.md](doc/model_json.md).
- **Check runner** — `CheckRunner` runs the rules (`CheckRule`, the first
  `config.schemas-fresh`) over a selection in batches per project, with a
  verdict cache, exceptions and one record in the one result format; see
  [doc/check_runner.md](doc/check_runner.md).
- **Script run statistics** — `ScriptStats`: per workspace folder and at the
  Tom root, how often each script buildkit runs ran, when last and how long
  (`testlog/results/script-stats.json`); see
  [doc/script_stats.md](doc/script_stats.md).
- **AI state**, read on first use — quests, the fleet setup, the todo corpus,
  the Markdown documents with their DocSpecs header.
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
- **D4rt** — rules, conditions (eval callbacks) and pipeline steps as Dart
  scripts on the source-based interpreter with DCli and a scripting facade,
  kept warm per isolate, with its guards (a one-second limit for eval
  callbacks, read-only rule scripts, `// requires:` and version skew) and
  `runScript` for `buildkit :dcli`; a tool built on it adds its own bridges
  and imports to the one interpreter (`ScriptEngine.extend`); see
  [doc/d4rt.md](doc/d4rt.md).
- **JSON Schema** — `JsonSchemaValidator`: Draft 7 and Draft 2020-12
  (`$dynamicRef` included) with python-jsonschema's semantics — the same
  errors at the same instance paths in the same words — every reference
  resolved offline through a `JsonSchemaRegistry` of vendored schemas, the
  Draft 7 and 2020-12 meta-schemas bundled; the rule `files.json-schema`
  validates every tracked file that names a schema.
- **Three libraries** — `tom_aibuild_base.dart` (the model; no D4rt, DCli or
  analyzer import), `d4rt.dart` (the D4rt part) and `json_schema.dart` (the
  validator alone, for a package's tests); scripts import `scripting.dart`.

## Documentation

See [doc/workspace_model.md](doc/workspace_model.md).
