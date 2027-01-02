# Changelog

## 0.1.0

- What buildkit and agentkit share in their tool definitions
  (`kit_tool.dart`): the generic commands in their order
  (`buildKitBaseCommands`), the global options, the navigation features and
  the help footer; the commands that moved to agentkit
  (`movedToAgentkitCommands`, `movedToAgentkitCommandOf`,
  `movedToAgentkitMessage`). BKB-KIT-1..3.
- The fleet setup's reading and private-name pattern (`fleet_setup.dart`:
  `fleetLoad`, `fleetPrivateRe`, `fleetGlobMatches`, …) and the release's
  gitleaks check (`release_leaks.dart`: `skillReleaseLeaks`,
  `skillReleaseMatches`, `releasePrivatePattern`), moved down from buildkit's
  fleet skills: `:package` and `:release` need them in buildkit too.
- A workspace snapshot of `:release --kind snapshot` runs `agentkit
  :skill-release` (the fleet skill moved to agentkit).
- The BKOM of the Tom build tools, moved from `tom_aibuild_base` 0.49.4 with
  its tests: the discovery of the root, repositories and projects, the typed
  build-file configuration with its schema declarations and editor, the
  application locks and the tool cache. Hand-written.
- `WorkspaceModel`, the one workspace model (without the AI state, which
  `tom_aibuild_base` reads from it), and the project identity check, moved
  from `tom_aibuild_base`.
- buildkit's generic commands as of `tom_build_kit` 1.117.1 (`:locks
  --upgrade --libraries-only`, the probe clean-up of `:publish`, and
  `wssetup`'s depth-1 clone of tom_binaries with `binaries_depth.dart`
  included), moved with their unit tests (library `commands.dart`): the
  command definitions and executors
  of the build, documentation, configuration, lock, package and release,
  pub, git and workspace-setup commands, the incremental steps, the guided
  git flows and the binaries build. What they need from an application (its
  tool definition and version, the D4rt engine, the analyzer checks, the
  quests' issue keys, the fleet setup) comes through `BuildKitHooks`, which
  the application installs.
- The workspace model on the generated WSOM classes of `tom_aiom_dart`: `WorkspaceModel.tomRootRecord`
  (`TomRootFile`, from which `TomRoot.defaults` is read), `reposFiles` (`ReposFile` per `repos.yaml`), `aiWorkspaces`
  (`AiWorkspace`), `wsomProblems` (`DiscoveryProblemCode.wsomInvalid`) and `aiFolder` (the `_ai` folder resolved
  through links once); the readers `readTomRootFile`, `readReposFile`, `readAiWorkspace` (`WsomRead`).
- From `main` (tom_aibuild_base 0.53.0, tom_build_kit 1.118.0, build_tom
  pathlocks1 / pathlocks2): the path entries of a lock (`stalePathEntries`,
  `pathPackageVersion`), the path-entry pass of `repairLocks`, `:locks
  --check` reporting a stale path entry, `:locks --consumers-of` and
  `:publish` step 7 refreshing path consumers and raising a consumer held by
  its own constraint (`--no-raise`).
- From `main` (tom_build_base 2.84.0, tom_aibuild_base 0.54.0, tom_build_kit
  1.119.0): pipeline arguments — the pipeline schema knows `defaultArgs:`,
  `:pipeline <name> -- <args>...` passes them on; on tom_build_base ^2.84.0.
