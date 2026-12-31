# Changelog

## 0.10.1

- **`TomWorkspaceClone` keeps tom_binaries at its latest commit** (al_the_bear
  diskcare3): the `kind: binaries` entry is cloned and fetched at depth 1 from
  a `file://` URL (git ignores `--depth` for a local path); after each move its
  remote-tracking refs and tags are dropped (its upstream set to the
  checked-out commit), the reflog expired and old objects pruned, leftover
  commit-graph files removed. A full clone from before is converted at its next
  move. The test clone's copy was 8.8 GB of git data, its newest commit 0.5 GB.
  WC-R4.

## 0.10.0

- **The Docker check** (`docker.dart`): `tomDockerStatus` /
  `tomDockerStatusSync` tell the two reasons a Docker suite cannot run apart —
  `docker CLI not found (PATH=...; tried ...)`, naming the PATH searched and
  the usual places tried (`/usr/local/bin/docker`, `/opt/homebrew/bin/docker`,
  `~/.docker/bin/docker`), or `the docker daemon does not answer (docker
  info: ...)` with its own error. A CLI found off PATH (a Dock-launched
  editor's PATH lacks `/usr/local/bin`) is used, its folder put on PATH for
  what it starts (`environmentFor`). `tool/docker_check.sh`
  (`tom_docker_check`) is the same check for the test scripts.
- `TomGiteaServer.docker()` answers that status and the server runs the CLI
  it found; `available()` stays.

## 0.9.0

- **The workspace clone follows `repos.yaml`.** With a `repos.yaml` in the
  live workspace or a folder above it, the clone's repositories are the
  members of tom_build_base's `RepoSet` inside the live workspace that its git
  commands take (every entry but an upstream, and the quest clones;
  unmanaged, tool-owned and unknown clones are left out), each cloned as an
  independent repository at its path, as the live tree has them since it left
  submodules. Without one, the submodule walk stays. A clone made before held
  only the container repository. WC-R1..3.
- A reset's `git clean` leaves the clone's repositories inside a repository
  alone, also one its parent does not ignore.
- Depends on tom_build_base (^2.53.0).

## 0.8.2

- **The workspace clone carries `tom_skip.yaml`** in its root
  (`tomMarkWorkspaceClone`, `tomWorkspaceCloneSkipFile`), written when the
  clone is prepared and kept out of its git status (`.git/info/exclude`), so
  its reset keeps it. Every tool built on tom_build_base (2.46.0: a skip file
  wins over a workspace marker) leaves the clone out when it walks from
  above: `buildkit -w` at the workspace's parent no longer runs in it. WC-15.

## 0.8.1

- The entry below shipped first in 0.8.0, whose changelog named it 0.7.1.
- **A clone's release removes an untracked nested repository too** (`git
  clean -ffd`): the checkout a submodule leaves behind when it is removed
  upstream (tom_ai's retired `xternal/tom_kdbx`) stayed in the clone, which
  then never came back clean and failed every suite that checks it. Ignored
  files still stay. WC-14.

## 0.8.0

- `tomIsGplFamily(text)` (`licence_audit.dart`): whether a licence text is of
  the GNU family — GPL, AGPL, LGPL — and not the MPL-2.0 that names them;
  `tomClassifyLicence` uses it, now case-insensitively.

## 0.7.0

- **The workspace root is the nearest `buildkit_master.yaml`**, the one
  workspace marker of the build tools (tom_build_base 2.23.0 applies the same
  rule). `tomWorkspaceMarker` is now `buildkit_master.yaml`; `tomWorkspaceFile`
  is removed. `.tom_metadata/`, `tom_workspace.yaml` and `tom.code-workspace`
  mark nothing, below the root or alone (TSUP-ROOT-6, TSUP-ROOT-7, WC-13).
  `TomWorkspaceClone.findLiveRoot` follows, and the clone tests' workspace
  carries the new marker.

## 0.6.2

- `TomWorkspaceClone`: updating a repository fetches the live HEAD with
  `--no-recurse-submodules`. Every submodule is updated from its own live
  repository anyway; git's on-demand recursion asked each submodule's origin for
  the commit its gitlink names, and failed ('not our ref') for a commit that was
  never pushed, which failed every suite holding the clone. Test WC-14.

## 0.6.1

- `tomFindWorkspaceRoot` (and so `tomWorkspaceZtmp`) needs `tom_workspace.yaml`
  beside `.tom_metadata/`: a `.tom_metadata/` alone is a state folder a tool
  wrote into the directory it ran in (`tom_ai/`, `_scripts/` of the live tree),
  and the walk used to stop there, putting a suite's ztmp inside the tree.
  `tomWorkspaceFile` names the file. `TomWorkspaceClone.findLiveRoot` is now
  `tomFindWorkspaceRoot`. Test TSUP-ROOT-6.

## 0.6.0

- `workspace_clone.dart`: `TomWorkspaceClone`, the clone of the workspace the
  build tools' suites run on, so no test reads or writes the live tree other
  sessions work in. One per machine beside the workspace
  (`<name>_testclone`, or `TOM_TEST_WORKSPACE`), held under a lock file per
  run; created on first use, brought to the commits the live repositories
  have checked out, reset after the run (`git reset --hard` + `git clean -fd`
  in every repository, ignored resolution state kept). Submodules are laid
  out as in the live tree, `origin` carries the live URL and pushing is
  disabled. `tomRequireWorkspaceClone` for helpers that change a tree.

## 0.5.0

- `licence_audit.dart`: the licence audit of the packages an application
  resolves — `tomResolvedPackages`, `tomLinkedPackages` (the `dependencies:`
  walk), `tomClassifyLicence` and `tomAuditLicences` with the licences the
  application admits (`TomLicence.permissive`, plus `TomLicence.mpl2` where
  its notice is carried). Moved here from `tom_webwork_testkit`'s
  `editor_licence_path.dart`, so a BSD-3 application (Tom Forge) runs the
  same audit as a GPL one (Webwork).

## 0.4.0

- `process_tree.dart`: `processTreeOf` (a process and every descendant, by
  `pgrep -P`) and `aliveAmong` — so a test or a test runner reaps what it
  spawned and nothing else, never a process matched by its name. Moved here
  from `tom_webwork_app`'s test support; the live runner in
  `tom_webwork_core` uses it too.

## 0.3.0

- `TomBrowserSuite.run(defines:)`: values the VM test knows only at run time —
  the address and token of a server it started — reach the browser code as
  `--dart-define`s.
- `TomCorsProxy` (`cors_proxy.dart`): a reverse proxy that adds the CORS
  headers a web page needs and answers its preflight, for browser suites
  against servers that send none — Gitea's `[cors]` setting covers its `/api`
  routes and not git's smart-HTTP endpoints.

## 0.2.0

- The wait a live suite makes between a write and the read that depends on
  it (`settle.dart`): `tomSettleUntil` reads until a condition holds or
  `tomLiveSettleTimeout` passes, backing off between reads, and reports a
  settle slower than `tomLiveSettleSlowAfter`; `TomSettleTimeout` names what
  was waited for and the last value read. One policy for every package's live
  suites, moved here from `tom_webwork_core`'s test support.

## 0.1.0

- The repository and workspace roots, found by landmark (`roots.dart`).
- The Dart CLI a test may spawn, located rather than taken from the runner
  (`dart_cli.dart`).
- A framework-free wait for a network-backed action (`pump_until.dart`).
- The live-GitHub credential contract (`github_live.dart`).
- A disposable Gitea in Docker for live git suites (`gitea.dart`).
- The driver that runs a Flutter package's browser-only tests on Chrome from
  its ordinary suite (`browser_suite.dart`).
