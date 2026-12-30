# tom_aibuild_base

> Part of the **Tom framework** by al-the-bear.
> © 2024–2026 Peter Nicolai Alexis Kyaw — BSD-3-Clause, see [LICENSE](LICENSE).

The workspace model of the Tom build tools (the WSOM). It holds a Tom
workspace as typed objects — the root, the workspace folders, the
repositories, the projects and the AI state — filled by one discovery. It
extends the BKOM of [tom_build_kit_base](../tom_build_kit_base/README.md),
the workspace as buildkit sees it, which is built on the readers of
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
  It is built on the BKOM of
  [tom_build_kit_base](../tom_build_kit_base/README.md): the root, the repositories, the
  projects with their natures (`TomRoot`, `WorkspaceFolder`, `Repository`, `Project`,
  `ConfigFile`, `DiscoveryProblem`) and the typed build-file configuration come from there.
- **Lookups** — `projectById`, `projectAt`, `repositoryOf`,
  `workspaceFolderOf`, `files(glob, scope)`, `yaml(path)`.
- **Model as JSON and edits** — `modelToJson` (its schema
  `buildkit_model.schema.json`); the edits through tom_build_kit_base's
  `editConfigFile` (set, add, remove by JSON Pointer, refusing schema
  violations) and `validateSchema`; buildkit's
  `:model --json` and `:config-set`; see [doc/model_json.md](doc/model_json.md).
- **Check runner** — `CheckRunner` runs the rules (`CheckRule`, the first
  `config.schemas-fresh`) over a selection in batches per project, with a
  verdict cache, exceptions and one record in the one result format; see
  [doc/check_runner.md](doc/check_runner.md).
- **AI state**, read on first use — quests, the fleet setup, the todo corpus,
  the Markdown documents with their DocSpecs header.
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
