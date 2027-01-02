# Tom Agent Kit

> Tom Agent Kit is part of the **Tom framework** by al-the-bear.
> Distributed under the terms in this package's license — see [LICENSE](LICENSE).

`tom_agent_kit` is the package behind **`agentkit`**, the Tom AI command line. It
has every buildkit command, and the commands that need the workspace, fleet and
project object models — which moved out of buildkit (decision BP-5 of the
agentkit and Object Models idea):

| Command | Reference |
| --- | --- |
| `:check` | The workspace checks, every rule (build files, layout, links and documents, the `_ai` guard rules). |
| `:model` | The workspace model as a summary, or with `--json` as one JSON document. |
| `:md-links`, `:md-relink` | The links of Markdown files with the verdicts of `:check`; links rewritten to moved documents. |
| `:diskcare` | The daily disk cleanup; what it cannot place goes to Needs attention. |
| `:ws-push`, `:ws-update`, `:ws-repo-cleanup`, `:ws-install` | A whole tree committed, pushed and in sync from its `repos.yaml`; a new host set up. |
| `:skill-*` | Every fleet skill, the release binaries' `:skill-build-binaries` and its siblings included. |
| `:merge-drivers`, `:merge-driver` | The `_ai` merge drivers and the L1 drivers of build artefacts. |

Each kept the name, options and output it had in buildkit, so a caller changes
only the executable; buildkit refuses them (it prints that the command moved to
agentkit and exits 2). The other commands — pipelines, `:versioner`,
`:compiler`, `:pubget`, the git commands, `:projects`, `:locks`, … — are
buildkit's, from the same library, and read as buildkit's user guide describes
them.

## Architecture

agentkit is a thin application over two libraries:

- [`tom_build_kit_base`](../tom_build_kit_base/README.md): buildkit's generic
  commands (`buildKitBaseCommands`, `createBuildKitBaseExecutors()`) and the
  workspace as they see it (the BKOM);
- [`tom_aibuild_base`](../tom_aibuild_base/README.md): the WSOM, FOM and POM, the
  check engine and D4rt; `kit_hooks.dart` fills the generic commands' hooks
  (`agentkitHooks`).

agentkit reads buildkit's configuration (its tool definition's `configName`
and `pipelineName` are `buildkit`): `buildkit_master.yaml` with its pipelines,
defines and macros, the `buildkit:` section and the projects' `buildkit.yaml`;
`agentkit <pipeline>` runs buildkit's pipelines, their `buildkit :<command>`
steps in its own process.

Its own code is the moved commands (`lib/src/`: `executors/`, `ws/`, `skill/`,
`binaries/`, `merge_drivers/`, `workspace_commands/`), their definitions
(`agentkitCommands`), the tool (`agentkitTool`), the executors
(`createAgentkitExecutors()`) and the runner (`createAgentkitRunner()`).

## Building

agentkit reaches `tom_binaries` only when the idea's branches are merged
(decision BP-6). Until then it is compiled in its worktree, by hand, into the
ignored `build/` folder:

```bash
# in tom_ai/basics@api_migration/tom_agent_kit
mkdir -p build
dart compile exe bin/agentkit.dart -o build/agentkit
```

Agents working on the branch call that binary by its path; `dart run
bin/agentkit.dart` serves the tests. Nothing on `main` and no skill calls
agentkit before the merge.

## Tests

`testkit :test` in this folder: the moved commands' tests, moved with them, and
the test that holds agentkit's commands beyond buildkit's equal to the set
buildkit refuses (`movedToAgentkitCommands`).

## Further documentation

| Document | What's there |
| --- | --- |
| [`doc/agentkit_user_guide.md`](doc/agentkit_user_guide.md) | The moved commands: `:check`, `:model`, the Markdown links, `:diskcare`, the ws commands, the fleet skills, the merge drivers. |
| [buildkit's user guide](../tom_build_kit/doc/buildkit_user_guide.md) | Pipelines and every buildkit command, which agentkit has too. |

## License

See [LICENSE](LICENSE).
