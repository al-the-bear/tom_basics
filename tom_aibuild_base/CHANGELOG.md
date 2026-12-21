# Changelog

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
