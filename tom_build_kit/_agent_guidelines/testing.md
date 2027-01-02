# Tom Build Kit — Testing Guidelines

## Test Strategy: Integration Tests on the Workspace Clone

Buildkit's integration tests exercise the real CLI tools by spawning them as child processes against the workspace's project tree, then verify outcomes through file system checks and git diffs. They do NOT run in the live workspace: they run on the machine's **workspace clone** (tom_test_support `TomWorkspaceClone`; see `_agent_guidelines/dart/tests_buildtools.md` at the workspace root), so they can run while other sessions edit the tree, and nothing they install, generate or revert can reach it.

No preparation is needed: no commit, no push, no backup. `testkit :test` (or `dart test`) from the package root runs everything. The first run on a machine creates the clone (a few minutes); later runs only bring it up to date.

### The clone

`TestWorkspace.isolated()` acquires the clone for the live workspace above this package (`TomWorkspaceClone.findLiveRoot`):

- it sits beside the workspace, `<parent>/tom_agent_container_testclone` (`TOM_TEST_WORKSPACE` overrides it), gitignored by the parent repository;
- it is a **full clone with every submodule**, so a test sees the real repository structure, real sources and real nested repositories;
- before the run each repository is brought to the commit its live repository has checked out, fetched from the live repository itself (no network); its `origin` cannot push;
- one clone per machine, held under an **exclusive lock** (`<clone>.lock`): a second suite waits for the first;
- on release every repository is reset to that commit, `reset --hard` and `clean -fd` (ignored files are kept);
- a marker (`.git/tom_workspace_clone.json`); every `TestWorkspace` method that changes the tree, runs git or runs buildkit refuses a root without it.

buildkit is compiled once per suite to a kernel snapshot under this package's `.dart_tool/tom_build_kit_test/`, instead of `dart run` recompiling it for every call; `dispose()` deletes it.

### Core Mechanism

1. **Acquire** (`setUpAll`): `ws = await TestWorkspace.isolated();`
2. **Install fixture**: copy a test-specific `buildkit_master.yaml` into the clone's root, and provision the `_build` project from `test/fixtures/build_project/_build`
3. **Run tool**: execute buildkit in the clone (`runTool`, `runPipeline`; a `workingDirectory` outside the clone is refused)
4. **Verify**: exit code, stdout/stderr, generated/modified files
5. **Revert** (`tearDown`): `git checkout -- .` in the clone
6. **Dispose** (last step of `tearDownAll`): `await ws.dispose();` releases the clone (and resets it). It must come last — the tear-down still verifies and cleans the clone — and an `addTearDown` registered in `setUpAll` would run before `tearDownAll`. BK-ISO-5 fails for a suite that calls `isolated()` without disposing.

### Directory Layout

```text
tom_build_kit/
  test/
    helpers/
      test_workspace.dart      # Clone lifecycle, fixture swap, git revert, process runner
    fixtures/
      build_project/_build/    # The `_build` target project, provisioned per test
      versioner/ exclusion/ pipeline/ compile_fail/
        buildkit_master.yaml   # Minimal master configs per suite
    workspace_isolation_test.dart     # BK-ISO: the clone and its guards
    workspace_cleanliness_test.dart   # BK-CLEAN: the clean check
    frozen_lock_guard_test.dart       # Reads the live locks (marked live-root: ok)
    *_test.dart                       # Tool integration suites
```

### Fixture Design Principles

- Each fixture `buildkit_master.yaml` targets **1–2 small projects** to keep tests fast
- Fixtures define only the **minimum config** needed for the specific test
- The `navigation:` section in fixtures uses explicit `exclude:` patterns to limit scope

### Test Helper: TestWorkspace

- **Clone lifecycle**: `TestWorkspace.isolated()` (in `setUpAll`), `dispose()` (last in `tearDownAll`); `workspaceRoot` is the clone, `liveRoot` the workspace it mirrors (read only). `TestWorkspace.forRoot(path)` exists for the helper's own tests and refuses every change.
- **Protection protocol** (on the clone):
  - `requireCleanWorkspace()` — fails if the clone has uncommitted changes (call in `setUpAll`)
  - `saveHeadRefs()` / `verifyHeadRefs()` — no commit may leak during the suite
  - `uncommittedChangesIn(root)` — read from `git status --porcelain=v2`: modified or untracked content (in the root or inside a submodule) is dirty, a submodule whose pointer merely moved is not, at any depth
- **Skip files**: `placeSkipFile(relativeDir)` / `removeSkipFile(relativeDir)` — a temporary `buildkit_skip.yaml` in the clone; `isSkippedRepo(path)` checks for one
- **Fixtures**: `installFixture(name)`, `provisionBuildProject()`, `deprovisionBuildProject()`
- **Git revert**: `revertAll()` (the clone's root), `revertFiles(paths)`, `revertSubmodule(path)`
- **Tool execution**: `runTool(name, args)`, `runPipeline(name, args)` — buildkit from the snapshot, in the clone
- **File helpers**: `readWorkspaceFile()`, `workspaceFileExists()`, `relativeProjectPath()` — relative to the clone

### `--exclude-projects` Pattern Matching

The `--exclude-projects` option supports two kinds of glob patterns, auto-detected at match time:

**Basename patterns** (no `/` or `**` in the pattern):

- Matched against the project directory's basename only
- Example: `--exclude-projects 'zom_*'` excludes all projects whose folder name starts with `zom_`
- Example: `--exclude-projects 'tom_d4rt*'` excludes `tom_d4rt` and `tom_d4rt_generator`

**Path patterns** (contain `/` or `**`):

- Matched against the workspace-relative path of the project
- Example: `--exclude-projects 'basics/*'` excludes all projects under the basics sub-repo
- Example: `--exclude-projects '**/basics/*'` matches regardless of leading path segments

**Auto-detection rule:** If the pattern contains `/` or `**`, it is treated as a path pattern. Otherwise it is treated as a basename pattern. Both types can be combined in a single invocation by passing `--exclude-projects` multiple times.

This same logic applies to:

- `--exclude-projects` CLI flag on all tools (via `ToolBase._filterProjectsByName`)
- `--exclude-projects` CLI flag on buildkit (via `_filterProjectPaths`)
- `exclude-projects` list in `buildkit_master.yaml` navigation section

### buildkit_skip.yaml

A marker file `buildkit_skip.yaml` in a directory root excludes that directory from:

- **Tool processing**: ProjectDiscovery skips the directory and all subdirectories
- **buildkit scanning**: Both `--exclude-projects` and skip file checks apply
- **Test git operations**: `saveHeadRefs()` and `tearDownProtocol()` skip repos with this file

### Test Isolation Rules

- Each test gets a fresh fixture installed in `setUp` or at test start
- Each test reverts its changes in `tearDown`; untracked files a test creates are its own to delete
- Tests **must not depend on execution order**
- Test files run one at a time (`dart_test.yaml` `concurrency: 1`); they share the one clone, which its lock serialises anyway. The fleet fixture tests do not, and run in parallel with `dart test -P fleet`

## The fleet fixture tests

The Dart port of the fleet skills' fixture suite (`.claude/skills/_lib/fixtures/run_all.sh` of the Tom root; al_the_bear 05a_wst1a2 and its group todos) lives in `test/fleet_fx_<name>_test.dart`, tagged `fleet-fixture`, ids `BK-FX<group>-<n>`. It never takes the workspace clone; its helper is `test/helpers/fleet_fixture.dart`:

- **Named skips:** `fleetSkip` when no `.claude/skills` is above the package (a bare checkout), `skipWithout(<tool>)` for a missing tool; a missing input is a skip with its reason, never a pass or a false failure.
- **Scratch:** `FleetScratch.create(<name>)`, a folder under the Tom root's `ztmp/` deleted after the test (`TOM_FIXTURE_KEEP=1` keeps it).
- **Git:** `HermeticGit`, the test's own global configuration (the user's and the system's never reach a fixture; `include:` adds a hostile one on purpose). Its environment also sets `TOM_NO_RUN_RECORD=1`: a buildkit run in a fixture tree records no run, which would otherwise land in the real root's `testlog/results/` (its last 20 runs) or in the fixture root's untracked `testlog/`.
- **Shapes:** `FixtureShapes.copy(<shape>, <dest>, <build>)` builds a shape once per test file and copies it per test (an APFS clone on macOS, `cp -a --reflink=auto` on Linux, a tar on Windows); a file that uses shapes calls `FixtureShapes.dispose` in `tearDownAll`.
- **Fleets:** `FixtureFleet.create(<dest>, git, hosts: 2, shape: <name>, extend: <callback>)`, the port of `make_fixture_repos.sh`: bare origins, a Tom root per stand-in host with the entries of its `repos.yaml` cloned, `.tom/fleet.yaml` and `.tom/machine_id`; the origins are `git@fxdart:<name>.git` URLs mapped by an `insteadOf` rule of the test's `HermeticGit`, so a template fleet (with `extend` run once on it) is copied per test. `manifest` holds what the shell fixtures read from `manifest.env`; `writeFleetYaml` and `writeRootMarker` are the ports of `fixture_setup.sh`.
- **Timeouts:** every fleet fixture file sets `@Timeout(Duration(minutes: 5))`: the skills run as processes, far slower than 30 s on a loaded host. A file whose cases run a fleet run over several hosts (the convergence, git-config and worktree tests) sets 30 minutes: one such case takes more than 10 minutes at a load of 300.
- **The skills' code:** `runSkillLib(<snippet>)` runs a function of `_lib/tom_lib.sh`, `runSkillScript` a skill's script, under the bash `fixtureBash` names.
- **Skills on a host:** `runSkillIn(<root>, <skill>, <args>, env:)` runs a skill's script in a Tom root (`TOM_WS_ROOT`, the working folder, no terminal); `git.commitFile`, `git.head`, `git.subjects` are the fixture git steps the tests share. `realBinaries` and `realAiMergeDriverBundle` name the real tree's tom_binaries and its built `_ai` merge drivers.
- **Hosts behind a stand-in ssh:** `helpers/fleet_hosts.dart` — `writeStandInSsh` (an `ssh` that runs `hostN@fixture`'s command in that host's tree) and `SkillHosts` (a `FixtureFleet` whose hosts carry the skills and a registry naming each other behind it; `run`, `level`, `moveTrees` for the test roots). `helpers/fleet_convergence.dart` holds the diverged three-host fleet the convergence and git-config tests share.
- **A fleet's shell steps:** `probeFleet(<fleet>, git, <snippet>)` is `probeSkillLib` with what the shell fixtures read from `manifest.env` (`FIXTURE_REMOTES`, `FIXTURE_URLBASE`, the pins), `H1`..`H<n>`, `cf` (write, add, commit) and `fixture_url`: a case's steps on the tree keep the shell file's wording.
- **The library with stand-ins:** `probeSkillLib(<snippet>, lib: <file>)` runs a snippet under bash with a library of `_lib/` sourced (by default `fleet_run_lib.sh`), so a test can replace the library's own functions with bash stand-ins, as the shell fixtures did; the snippet reports values with `emit <key> <value>` and `emitrc <key> <command...>` (its output and exit code), and the test asserts on them (`probe['key']`, `probe.rc('key')`).
- **The skills' Python:** `skillPython` is the interpreter `tom_py_interpreter` picks (PyYAML and jsonschema), `pythonSkip` the named skip without one; `withoutPyYaml(<program>, <args>)` runs a program with `import yaml` failing, so `repos.py` takes its own reader.
- **A story over one fixture:** where the shell file told one story (each case changes the tree and puts it back, a later case builds on an earlier one), the file builds its fixture in `setUpAll` and its cases run in order; the file's comment says so.
- **Parallel:** `dart test -P fleet` (the preset of `dart_test.yaml`) runs only these files, eight at a time; `testkit :test --test-args="-P fleet"` records the run.

## Test Ids

A test name starts with its id, `BK-<AREA>-<n>: <description> [<date>]` (`BK-TOMRES-12`, `BK-WSP-3`); an area is the command or module the file tests. Every id is unique in the package, across all test files: `issuekit :validate` reports a second use as `Duplicate <id>`, and an issue linked to the id would match both tests. A new test continues after the highest number of its area (`grep -rhoE "BK-TOMRES-[0-9]+" test | sort -t- -k3 -n | tail -1`); a group that carries an id takes `BK-<AREA>-G<n>`.

## Test Coverage

See [doc/test_coverage.md](../doc/test_coverage.md) for the complete feature coverage plan with all tools and their testable features.

## Running Tests

```bash
cd tom_ai/basics/tom_build_kit
testkit :test      # or: dart test
```

Individual test files:

```bash
dart test test/versioner_test.dart
```
