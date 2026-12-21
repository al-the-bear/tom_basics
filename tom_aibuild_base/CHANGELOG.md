# Changelog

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
