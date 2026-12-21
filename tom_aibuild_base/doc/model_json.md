# The Model as JSON and Edits of the Build Files

The Buildkit Editor (the VS Code extension) reads the workspace model as JSON
and changes the build files through buildkit's commands, keeping their
comments and layout. This package holds both halves; buildkit's `:model`,
`:config-set`, `:config-add` and `:config-remove` are their commands.

## The model as JSON

`modelToJson(model, rules: builtinRules, toolVersion: ...)` answers one JSON
document; its schema is `buildkitModelSchema`, written as
`buildkit_model.schema.json` with the build files' schemas
(`buildkitSchemaDocuments`, `buildkit :config-schemas`) into the Tom root's
`.tom/json-schema/buildkit/`. Paths are relative to the Tom root, with `/`.

| Key | What it holds |
| --- | --- |
| `formatVersion` | `1`; raised only for a change a reader of the older form cannot follow |
| `toolVersion`, `host` | the writing buildkit's version, the fleet host |
| `root` | the Tom root: absolute path, standalone, its `tom_root.yaml` and `repos.yaml`, configuration and AI folders |
| `projectScope` | the workspace folder the projects were listed in |
| `workspaceFolders` | each with its `repos.yaml` and its `buildkit_master.yaml` (`config`) |
| `repositories` | path, class, kind, url, branch, pin, parent, where it is listed, present, on disk, worktrees |
| `projects` | id, name, path, language, natures, version, repository, workspace folder, groups, manifests, its `buildkit.yaml` (`config`), the `buildkit_master.yaml` that governs it (`governedBy`), the effective `navigation` and `checks` (every rule's off, severity, parameters and exceptions), each setting as `{value, origin, file}` |
| `configFiles` | every `buildkit_master.yaml` and `buildkit.yaml`: path, kind (`master`, `project`), the schema it names, its `content` |
| `rules` | the rules of `buildkit :check` as declared: id, version, title, rationale, run class, severity and the levels that may change it, default on, parameters with default and levels |
| `quests` | id, type, key, folder, record, repositories, products |
| `problems`, `configProblems` | what discovery and the typed configuration found wrong |

An origin is `modelDefault`, `workspace`, `repository` (a `scopes:` entry of
a `buildkit_master.yaml`) or `project`; `file` is null for a model default.

## Edits

`editConfigFile(file, op, pointer, value: ..., hasValue: ..., force: ...,
dryRun: ...)` makes one edit (`ConfigEditOp.set`, `add`, `remove`) of a
`buildkit_master.yaml` or `buildkit.yaml` through `ConfigEditor`, so the
file's comments, key order and layout stay.

- **Pointer:** a JSON Pointer (`/checks/off/docs.as-is`; `~1` for `/`, `~0`
  for `~`; the leading `/` may be left out). A segment naming an item of a
  list is its index, `-` the place after its last item; every other segment
  is a mapping key, so a rule id with dots is one segment (`parsePointer`).
- **Value:** YAML read by `parseConfigValue` (`true`, `3`, `[a, b]`, JSON), or
  the text itself as a string.
- **set** creates the mappings on the way and a missing file; **add** appends
  to a list in its own layout (created when missing); **remove** removes a
  key or an item by index, or with a value every item of the list equal to it.
- **Schema:** the file is validated against its schema before and after
  (`validateSchema`, the draft-07 keywords `SchemaNode` declares); an edit
  that brings in a violation is refused and writes nothing unless forced.
  Violations already in the file do not block an edit.
- **Result:** `ConfigEditResult` says whether the text changed, whether it
  was written or refused, the violations brought in and the new text
  (`toJson()` for the command's `--json`).
