# Build file schemas

The two files the build tools read have JSON schemas in the Tom root's `.tom/json-schema/buildkit/`:

| File | Schema | What it holds |
| --- | --- | --- |
| `buildkit_master.yaml` (the workspace root marker) | `.tom/json-schema/buildkit/buildkit_master.schema.json` | `navigation`, `pipelines`, `macros`, `buildkit:` (defines, `<MODE>-defines`), `required-environment`, `nested_tools`, the workspace defaults of `versioner`, `build_runner` and `doccheck`, issuekit's `issuekit:` section, testkit's runner templates (`testkit: runners:`), the `checks:` section and repository `scopes:` |
| `buildkit.yaml` (a project's file) | `.tom/json-schema/buildkit/buildkit.schema.json` | the identity (`project_id`, `name`, `description`, `license`), `build` / `test` / `clean`, defines, `release`, `navigation`, and one section per tool or buildkit command: `versioner`, `compiler`, `cleanup`, `build_runner`, `unreferenced`, `boundaries`, `doccheck`, `testkit`, `d4rtgen`, `astgen`, `tom_reflection_generator`, `tom_reflector`, `tom_analyzer`, `dart-editor-bundler`, Tom Deploy's `deploy:` (the units a project yields, tom_deploy `doc/model.md` § 2), and the `checks:` section |

## How they are kept

- **Written from Dart declarations**: the schemas' source is tom_aibuild_base (`tom_aibuild_base/lib/src/config/schemas/`: `buildkit_master_schema.dart`, `buildkit_schema.dart`, `checks_schema.dart`, `deploy_units_schema.dart`), the declarations its typed configuration reads with. Change a declaration there, then run `buildkit :config-schemas` from inside the root and commit the two JSON files; `buildkit :config-schemas --check` exits 1 when a committed file is not current. Never edit the JSON files.
- **Every key has a reader** in tom_build_base, tom_build_kit, tom_aibuild_base, tom_test_kit, tom_issue_kit, tom_package_scanner, a generator (d4rtgen, astgen, the reflection generator, the reflector / analyzer), the dart editor bundler or Tom Deploy (deploykit and tom_deploy read `deploy:`). A key nothing reads is not in the schema; the few kept as documentation say "Not read" in their description (`pipelines.<name>.description`, `required-environment.binaries[].name`).
- **Change a reader, change its declaration in the same work**: a new key, a renamed one, a new tool section, a new enum value; publish tom_aibuild_base and write the schemas. Both schemas set `additionalProperties: false`, so an unknown key, a typo and a section in the wrong file (`pipelines:` in a project file) are errors.
- **Every tracked build file names its schema** on its first line, so editors with the YAML language server validate while you type:

  ```yaml
  # yaml-language-server: $schema=../../../.tom/json-schema/buildkit/buildkit.schema.json
  ```

  The path is relative to the file. A new `buildkit.yaml` gets the line with the right number of `../`.
- **The check** is two rules of `buildkit :check`: `buildfile.schema` validates each project's `buildkit.yaml` and `buildfile.master-schema` every `buildkit_master.yaml` of the workspace, each against its schema and its first line; run them by hand from the container root after changing a declaration, a reader or build files:

  ```bash
  buildkit :check --rule buildfile.schema,buildfile.master-schema
  ```

  A file that tests invalid input on purpose is an exception with its reason: an `exclude` glob of `buildfile.master-schema`, or a `checks: exceptions:` entry of `buildkit_master.yaml` (there is none today).

## How the readers treat the keys

- `buildkit :define` / `:undefine` / `:macro` / `:unmacro` edit `buildkit_master.yaml` in place (yaml_edit): only the entry they change is written; comments and the schema line stay.
- A project's `recursive: false` keeps every tool's walk out of the project's subfolders, also with `-r` (FolderScanner).
- `required-environment` is checked before every run of the tool (not for help, version, `--nested`, the setup pipeline, a run of commands that declare `needsEnvironment: false` only, such as `buildkit :projects`, or with `TOM_BOOTSTRAP_ALLOW_MISSING_SETUP` set): an error stops the run and the output says how to fix it, from `setup.instructions` and `setup.setup-pipeline`; binaries are looked up in `binaryPath`, its `<os>-<arch>/` folder, then on PATH; `error` / `warning` / `version-error` get `%{version-constraint}` substituted. Version tests run in `doctor` only.
- Pipelines are read from `buildkit_master.yaml` only (its top-level `pipelines:`); a project's `buildkit.yaml` holds none.
- `defines:` and `<MODE>-defines:` inside a tool's section are ToolRunner's: a tool reads its section through `TomBuildConfig.readToolSection` / `withoutDefines` / `TomBuildConfig.toolOptions`, which leave them out, so a tool that refuses unknown keys and a section of only defines both work.
