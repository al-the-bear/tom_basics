# The Workspace Model

`WorkspaceModel` holds a Tom workspace as typed objects, filled by one
discovery. It covers the layout (the root, the workspace folders, the
repositories, the projects) and the AI state (the quests, the fleet setup,
the todo corpus, the documents), and the typed configuration of the build
files with its `checks:` section. The rule types are not part of it yet.

## Discovery

```dart
final model = await WorkspaceModel.discover(start);
```

1. **The root.** The folder of the root's `repos.yaml` at or above `start`,
   else the folder holding `.tom/tom_root.yaml`. When `start` lies where that
   tree does not reach — inside an unmanaged clone such as the build tools'
   workspace clone, or a skipped folder — the tree is **standalone**: its root
   is the topmost folder with a `repos.yaml` up to that boundary (a
   workspace's own file), else the `buildkit_master.yaml` workspace, else
   `start`. `TomRoot.standalone` says which.
2. **The repositories.** tom_build_base's `ReposManifest.read` composes the
   root's `repos.yaml` with the file of every workspace cloned on this host.
   What the composition finds wrong (an entry listed in two files, a
   workspace's file that does not read) becomes a `DiscoveryProblem`;
   discovery goes on.
3. **The projects.** tom_build_base's `listProjects` walks the project scope
   once, with the skip markers, the nested buildkit workspaces and the `zom_`
   fixtures handled as every build command handles them. The scope is
   `projectRoot` (default: the `buildkit_master.yaml` workspace holding
   `start`, else the root); the selection is `projectSelection` (default:
   every project, those the `navigation:` excludes keep from the build commands included, in build order). Each
   project keeps its folder's natures and `buildkit.yaml` as the walk read
   them. `model.projects` is what `buildkit :projects --all` lists there, in
   the same order.
4. **The clones on disk** are classed against the entries (`RepoSet`: entry,
   quest clone, unmanaged, tool-owned, unknown, missing) on first use of
   `repositories`, `repositoryOf`, `Project.repository` or `problems`: the
   class needs a walk of the whole tree, which a tool listing projects does
   not pay for.

The AI state is read on first use too, so a tool that only needs projects
pays nothing for quests or todos.

## The layout

| Type | What it holds |
| --- | --- |
| `TomRoot` | its folder, `.tom/tom_root.yaml` and its `defaults:` (`aiFolder`, `configFolder`), the `repos.yaml` read, `standalone` |
| `WorkspaceFolder` | a `kind: workspace` entry, present on this host or not, its own `repos.yaml`, its `buildkit_master.yaml` (`master`); the root of a standalone workspace is one too (path `''`) |
| `Repository` | path, url, kind, branch or pin, hosts, description, the file that lists it (`listedIn`), `present`, `onDisk`, its class, its `parent`, its `worktrees` |
| `Worktree` | a release worktree beside its main clone (`<clone>@release-<version>`) or a run worktree under `.worktrees/`; never counted as a repository |
| `Project` | id (`project_id`, else the name) and `idFromBuildkit`, name, natures (detected, then custom), primary nature and language, project files, version, description, `buildkit.yaml` (`config`), repository, workspace folder, groups; `listing` is the entry `buildkit :projects --json` prints |
| `ConfigFile` | a `buildkit_master.yaml` or `buildkit.yaml`: path, raw YAML, the schema its first lines name |
| `DiscoveryProblem` | code, path, message |

Every path is relative to the root with `/`, on every platform. Paths and ids
are compared as the platform compares them: case-folded on Windows and macOS
(`ModelPaths`, `caseSensitive` to override).

The whole `repos.yaml` view is `model.entries` (every entry, every host's,
an absent workspace included) with `model.unmanaged` (the `unmanaged:`
paths) and `model.links`. An `unmanaged:` path holding a clone is classed
`unmanaged` even in a folder the walk leaves out (a hidden one).
`model.forks` is the fork registry: the present fork entries with their
`upstream`, `license`, `package` and `consumers` (relative to the folder of
the `repos.yaml` listing them); the JSON gives each fork repository its
`fork` record.

The walk for unknown clones leaves out hidden folders, names holding `@` and
the always-skipped folders (`ztmp`, `build`, `node_modules`, `coverage`,
`__pycache__`, `.dart_tool`, ...), as tom_build_base's `RepoSet` does: a clone
in such a folder is not reported. The fleet skills' `repos.py` looks there
too; the suite's comparison with it (AIBBAS-PYR-2) counts such a clone as a
known difference.

## Lookups

| Call | Answers |
| --- | --- |
| `projectById(id)` | the project with that `project_id` (else name) |
| `projectAt(path)` | the deepest project whose folder holds `path` |
| `repositoryOf(path)` | the deepest repository on disk holding `path`; a path through a symlink (an `_ai` mount) belongs to the repository its target lies in |
| `workspaceFolderOf(path)` | the deepest present workspace folder holding `path` |
| `files(glob, scope: ...)` | the files under `scope` matching `glob` (relative to `scope`), root-relative and sorted; hidden and always-skipped folders, folders holding `tom_skip.yaml`, unmanaged clones and absent workspaces are left out; a symlinked folder is followed once |
| `yaml(path)` | the file as `package:yaml` reads it, parsed once and cached; null when missing; `WorkspaceModelException` when it does not read |

## Problems

`model.problems` lists what discovery found wrong; none of them stops
discovery.

| Code | What |
| --- | --- |
| `manifestInvalid` | a `repos.yaml` that does not read or breaks the format |
| `listedTwice` | an entry listed in two `repos.yaml` files (the first file read keeps it) |
| `listedAboveWorkspace` | an entry listed above the deepest workspace that holds its folder |
| `unknownClone` | a clone no `repos.yaml` lists, neither under `unmanaged:` nor a quest checkout |
| `missingClone` | an entry for this host that is not cloned (an absent workspace is no missing clone) |
| `invalidProjectId` | a `project_id` that breaks the pattern (2 to 8 upper-case letters and digits) |
| `recordInvalid` | a quest record, descriptor or fleet setup that does not read (`model.ai.problems`) |

Unknown keys and a newer `version:` of a `repos.yaml` are `model.notes`, not
problems.

## The AI state

`model.ai`, below the root's AI folder (`_ai`):

- `quests`: every folder under `quests/` with its record `quest.yaml`, and
  every descriptor in `quest_repos/` whose quest has no folder here; each with
  its type, key, repositories, products, url and branch;
- `quest(id).todoFiles`: the quest's `*.todo.yaml` files, parsed with
  tom_todo_model; `todoFiles` is the corpus of every quest;
- `quest(id).documents`: the quest's Markdown documents, each with the
  DocSpecs header of its first line (`<!-- docspec: <id>/<version> -->`);
- `fleet`: the fleet setup `.tom/fleet.yaml` (driver, hosts, private names),
  read into the generated `FleetFile` (`FleetSetup.parse`); the FOM
  (`Fom.load(model)`, library `fom.dart`) reads it the same way, with the
  build-artefact kinds, this host's id, the repositories a host has and how
  far a clone is from its upstream.

## The configuration

The build files are read typed where the model knows a section and kept raw
everywhere else, so no file loses anything:

| Type | File | Typed | Raw |
| --- | --- | --- | --- |
| `WorkspaceConfig` | `buildkit_master.yaml` | `navigation`, `checks`, `scopes` | every other section (`rawSections`) |
| `ProjectConfig` | `buildkit.yaml` | `project_id`, `name`, `natures`, `description`, `license`, `recursive`, `navigation`, `checks`, `tools` (`ProjectTool`), `test-profiles` (`TestProfile`) | every other section (`rawSections`) |

`model.workspaceConfigs` are the root's `buildkit_master.yaml` (read for the
AI state and the root's own repository) and every present workspace
folder's; `workspaceConfigOf(path)` is the one of the deepest folder holding
`path`. `projectConfig(project)` is a project's `buildkit.yaml`.

**Settings with their origin.** Every value comes as a `Setting` with its
`ConfigOrigin`: `modelDefault` (the declaration's `default`), `workspace`,
`repository` (a scope of `buildkit_master.yaml`) or `project`, lowest first,
and the file it is written in. `navigationOf(project)` layers the navigation
keys; `ruleSettings(rule, path, defaults: ...)` layers a rule's parameters,
severity, `off` entry and exceptions over the levels that hold `path`.

**`checks:`** — the same in both files:

```yaml
checks:
  settings:                    # parameters per rule
    links.dead: {reference: true}
  severity:                    # error, warning or note
    docs.as-is: warning
  off:                         # a rule switched off, with its reason
    docs.readme-status: "generated README"
  exceptions:                  # findings exempted, each with a reason
    - rule: links.dead
      path: _restructuring/**  # optional: a glob of the paths
      match: Name              # optional: the finding's subject
      count: 7                 # optional: the exact number of findings
      reason: "plans never written"
      until: 2027-06-30        # optional: or todo: <quest>/<id>
```

An `off` entry or an exception without a reason, a key that is no rule id
(`<group>.<name>`), a bad date or todo is a `ConfigProblem`
(`model.configProblems`) and is left out; the rest of the file is read.

**`scopes:`** — in `buildkit_master.yaml` only: settings of one repository,
named by its path relative to the file's folder, applied between the
workspace's and a project's:

```yaml
scopes:
  - scope: tom_ai/core
    checks:
      settings:
        dartdoc.build: {enabled: true}
```

A scope naming no repository of the tree is a `ConfigProblem`.

**The schemas come from Dart.** The configuration's types are declared in
Dart (`SchemaNode`, `SchemaDocument`; `buildkitSchemaDocuments`); `buildkit
:config-schemas` writes the JSON schemas under the root's
`.tom/json-schema/buildkit/` from them, and `--check` says whether the
committed files are current. Edit the declarations, never the JSON files.

**Writing.** `ConfigEditor` changes a build file in place through
`yaml_edit`: setting, removing and appending keep the file's comments, key
order and layout. `editConfigFile` makes one edit at a JSON Pointer and
refuses one that breaks the file's schema; the model as JSON
(`modelToJson`, with its own schema among `buildkitSchemaDocuments`) is
described in [model_json.md](model_json.md).

## The two libraries

- `package:tom_aibuild_base/tom_aibuild_base.dart`: the model. It imports
  neither D4rt, DCli nor the analyzer.
- `package:tom_aibuild_base/d4rt.dart`: the D4rt part (the embedded
  interpreter, the DCli bridges, the model's facade and its bridges). It
  exports the model for now; the D4rt part is not built yet.
