# tom_aibuild_base

> Part of the **Tom framework** by al-the-bear.
> © 2024–2026 Peter Nicolai Alexis Kyaw — BSD-3-Clause, see [LICENSE](LICENSE).

The AI side of the Tom build tools, on the one workspace model of
[tom_build_kit_base](../tom_build_kit_base/README.md) (`WorkspaceModel`, the
workspace as buildkit sees it): the AI state read from a model
(`AiState.of(model)`, `model.ai`), the check engine with its rules, D4rt and
the JSON Schema validator. buildkit and testkit use it; a tool that needs
only the command-line framework stays on
[tom_build_base](https://pub.dev/packages/tom_build_base) and carries neither
the model nor D4rt.

## Installation

```yaml
dependencies:
  tom_aibuild_base: ^0.4.1
```

## Quick start

```dart
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

Future<void> main() async {
  final model = await WorkspaceModel.discover('.');
  print('${model.ai.quests.length} quests');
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

- **The workspace model** — `WorkspaceModel` (discovery, lookups, the typed
  build-file configuration) is tom_build_kit_base's; this package adds the
  AI state to it and reads it in its rules.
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
  the Markdown documents with their DocSpecs header: `AiState.of(model)`, or
  `model.ai` (the extension `WorkspaceModelAi`), one per model.
- **POM (todos)** — the todo corpus of the `_ai` folder in every todo file
  kind, read tolerantly (a file comes back with its todos or with problems:
  path, line, code, JSON Pointer; the YAML document kept for the raw-shape
  rules) and written through `tom_todo_model`'s codec: atomic write, re-read
  check, refused when the todo changed since it was read, the `blocking`
  sync across quests, process positions inside the todo. `Pom.load(model)`,
  library `pom.dart`; see [doc/pom.md](doc/pom.md).
- **POM (records, configuration, journals)** — `PomRecords` on `Pom`: the
  quest record and products, documents' headers, process definitions and
  flow facets, roles, aspects and package types read into their generated
  classes and changed by document edit (only the lines an edit reaches, a
  revision check, atomic write); the quest configuration layers under the
  lock protocol the extension and the TypeScript API share; the Q&A journal
  and host trail appended; the Q&A trail one atomic file per entry; memory
  and reviews merged or rewritten; see [doc/pom_records.md](doc/pom_records.md).
- **POM (running state, Needs attention)** — `PomRuntime` on `Pom`: the queue
  entries, settings and inbox, the sessions, the chat variables and panel
  state, each written under the lock with the revision stamp (a stale writer
  refused) and watched for changes (`RunningStateWatch`); the machine-wide
  Needs-attention store (`AttentionStore`, its folder a parameter); see
  [doc/pom_runtime.md](doc/pom_runtime.md).
- **FOM (fleet)** — `.tom/fleet.yaml` and `.tom/build_artefacts.yaml` read into
  the generated FOM classes of `tom_aiom_dart` (`FleetSetup.record` is the
  `FleetFile`; `BuildArtefacts` is read through `BuildArtefactsFile`, the
  built-in list without the file), and the read side the fleet commands need:
  `hostId()` (`.tom/machine_id`, else the hosts' `hostnames` globs),
  `repositoriesOf(host)` (the `repos.yaml` entries a host clones) and
  `lagOf(repository)` / `lagsOf(host)` (`RepoLag`: commits ahead of and behind
  the upstream, from the local refs). `Fom.load(model)`, one per model, its
  problems in `problems`; library `fom.dart`.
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
- **Five libraries** — `tom_aibuild_base.dart` (the AI state, the check
  engine, `pom.dart` and `fom.dart`; no D4rt or DCli import), `pom.dart` (the
  POM alone), `fom.dart` (the FOM alone), `d4rt.dart` (the D4rt part) and `json_schema.dart` (the validator
  alone, for a package's tests); scripts import `scripting.dart`.

## Documentation

See [doc/workspace_model.md](doc/workspace_model.md) and, for the POM, its
todo part [doc/pom.md](doc/pom.md), its records, configuration and journals
[doc/pom_records.md](doc/pom_records.md), and its running state
[doc/pom_runtime.md](doc/pom_runtime.md).
