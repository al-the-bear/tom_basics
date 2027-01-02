# Tom Build Kit — BuildKit Orchestrator User Guide

BuildKit is the pipeline-based build orchestration tool for the Tom workspace. It provides a unified interface to run named build pipelines, invoke individual tools directly, and process multiple projects in sequence.

For the individual tool reference, see [tools_user_guide.md](tools_user_guide.md).

How the workspace uses buildkit and testkit day to day (base-first changes, publishing, locks, version bumps, pipelines,
baselines): [best_practices.md](best_practices.md). When a run fails in a way you have seen before:
[troubleshooting.md](troubleshooting.md).

## Related Documentation

This package extends the shared infrastructure from **tom_build_base**:

- [CLI Tools Navigation](../../tom_build_base/doc/cli_tools_navigation.md) — Standard CLI commands, execution modes, navigation options, and help topics
- [Build Base User Guide](../../tom_build_base/doc/build_base_user_guide.md) — V2 tool framework, configuration loading, project discovery, and workspace mode
- [Modes and Placeholders](../../tom_build_base/doc/modes_and_placeholders.md) — Mode system and all placeholder types (`@[...]`, `@{...}`, `%{...}`, `${...}`, `$VAR`)
- [Multi-Workspace Pipelines, Macros, and Defines](../../tom_build_base/doc/multiws_pipelines_macros_defines.md) — Detailed pipeline, macro, and define reference
- [Tool Inheritance and Nesting](../../tom_build_base/doc/tool_inheritance_and_nesting.md) — Tool composition and nested tool wiring

---

## Table of Contents

- [Related Documentation](#related-documentation)
- [Quick Start](#quick-start)
- [Installation](#installation)
- [Command Line Usage](#command-line-usage)
  - [Options](#options)
  - [Run time](#run-time)
  - [Skipping unchanged projects](#skipping-unchanged-projects)
  - [Build cache](#build-cache)
  - [Project Selection](#project-selection)
- [Execution Modes](#execution-modes)
  - [Project Mode](#project-mode)
  - [Workspace Mode](#workspace-mode)
  - [Sub-Workspace Handling](#sub-workspace-handling)
- [Execution Steps](#execution-steps)
  - [Pipelines](#pipelines)
  - [Direct Commands](#direct-commands)
  - [Mixed Execution](#mixed-execution)
- [Pipeline Configuration](#pipeline-configuration)
  - [Pipeline Properties](#pipeline-properties)
  - [Step Structure](#step-structure)
  - [Pipeline Phases](#pipeline-phases)
- [Built-in Commands](#built-in-commands)
  - [DCli Command](#dcli-command)
  - [Execute Command](#execute-command)
  - [Boundaries Command](#boundaries-command)
  - [Apidoc Command](#apidoc-command)
  - [Apisummary Command](#apisummary-command)
  - [Apireference Command](#apireference-command)
  - [Doccheck Command](#doccheck-command)
  - [Mdformat Command](#mdformat-command)
  - [Resource Commands (resourcekit)](#resource-commands-resourcekit)
  - [Docsite Command](#docsite-command)
  - [Projects Command](#projects-command)
  - [Status Command](#status-command)
- [Runtime Macros](#runtime-macros)
  - [Defining Runtime Macros](#defining-runtime-macros)
  - [Invoking Runtime Macros](#invoking-runtime-macros)
  - [Managing Runtime Macros](#managing-runtime-macros)
- [Persistent Defines](#persistent-defines)
  - [Adding Persistent Defines](#adding-persistent-defines)
  - [Using Persistent Defines in Configuration](#using-persistent-defines-in-configuration)
  - [Managing Persistent Defines](#managing-persistent-defines)
- [Command Prefix Matching](#command-prefix-matching)
- [Help Topics](#help-topics)
- [Nested Tool Wiring](#nested-tool-wiring)
- [Modes](#modes)
- [Setting Up a New Host: `:ws-install`](#setting-up-a-new-host-ws-install)
- [Setting Up a Tree: `wssetup`](#setting-up-a-tree-wssetup)
- [Workspace Commands: `:ws-*`](#workspace-commands-ws-)
  - [The Report](#the-report)
- [Fleet Skill Commands: `:skill-*`](#fleet-skill-commands-skill-)
  - [The Release Binaries](#the-release-binaries)
- [The Merge Drivers](#the-merge-drivers)
- [Running Other Tools](#running-other-tools)
- [Git Operations](#git-operations)
- [Shell Commands](#shell-commands)
  - [Variable Expansion](#variable-expansion)
  - [Environment Variables](#environment-variables)
  - [Multi-Line Shell Scripts](#multi-line-shell-scripts)
  - [Stdin Piping](#stdin-piping)
- [Platform Filtering](#platform-filtering)
  - [Platform Aliases](#platform-aliases)
- [Options in Multi-Command Runs](#options-in-multi-command-runs)
- [Project Scanning](#project-scanning)
  - [Scan Behavior](#scan-behavior)
  - [Exclusion Filters](#exclusion-filters)
- [Configuration Hierarchy](#configuration-hierarchy)
- [Command Security](#command-security)
- [Examples](#examples)

---

## Quick Start

```bash
# Run a single pipeline
buildkit build

# Run multiple pipelines in sequence
buildkit clean build

# Run tool commands directly
buildkit :versioner :compiler

# Mix pipelines and commands
buildkit build :cleanup --force

# Dry-run to preview what would be executed
buildkit -n build

# List the commands and pipelines
buildkit --list

# List the projects a command would run on; nothing runs
buildkit -s . -r --list :versioner

# Show help for a built-in command
buildkit help :compiler

# Show help for a topic
buildkit help defines
buildkit help macros
buildkit help pipelines
buildkit help placeholders
buildkit help wiring

# Command prefix matching (unambiguous prefixes work)
buildkit :vers :comp          # Matches :versioner :compiler

# Execute shell command in each folder
buildkit -i :execute "echo ${folder.name}"

# Use modes for environment-specific configuration
buildkit --modes=DEV :compiler
buildkit --modes=CI,RELEASE :compiler :versioner
```

---

## Installation

```bash
# Run directly with dart
dart run tom_build_kit:buildkit [options] <steps>

# Or compile to executable
dart compile exe bin/buildkit.dart -o buildkit
```

---

## Command Line Usage

```text
Usage: buildkit [options] <pipeline|:command> [args...] [<pipeline|:command> [args...]]...
       buildkit help :<command>      Show help for a built-in command
       buildkit help <topic>         Show help for a topic (defines, macros, pipelines, placeholders, wiring)
       buildkit --version            Show version information
```

### Options

| Flag | Short | Description |
| --- | --- | --- |
| `--help` | `-h` | Show help |
| `--version` | `-V` | Show version |
| `--verbose` | `-v` | Verbose output |
| `--dry-run` | `-n` | Show what would be executed without running |
| `--list` | `-l` | Run nothing and list: alone the commands and pipelines, with a command the projects it would run on, with a pipeline its steps |
| `--scan <dir>` | `-s` | Scan directory for projects |
| `--recursive` | `-r` | Also scan inside projects for nested projects (e.g. `test/` fixtures); folders without a `pubspec.yaml` are always scanned |
| `--build-order` | `-b` | Sort projects in dependency build order |
| `--project <path>` | `-p` | Project(s) to run on |
| `--root [dir]` | `-R` | Workspace root (bare: detected, path: specified workspace) |
| `--workspace-recursion` | `-w` | Also run in the sub-workspaces the scan skips (each with its own `buildkit_master.yaml`) |
| `--count-as <script id>` | | Count the run for that script in the run statistics (what a hook's or skill's wrapper passes; see *Script Command*) |
| `--inner-first-git` | `-i` | Scan git repos, process innermost (deepest) first |
| `--outer-first-git` | `-o` | Scan git repos, process outermost (shallowest) first |
| `--top-repo` | `-T` | Find topmost git repo by traversing up from current directory (requires `-i` or `-o`) |
| `--exclude <pattern>` | `-x` | Exclude patterns — path-based globs (multi-option) |
| `--exclude-projects <pattern>` | — | Exclude projects by name or path (multi-option) |
| `--modes <mode>` | — | Active modes for mode-specific defines (e.g., `DEV,CI`) |
| `--jobs <n>` | — | Projects run at once by a command whose projects are independent (`:pubget`, `:pubgetall`, `:pubupdate`, `:pubupdateall`); default the CPU count, at most 8; `1` runs them one after another |
| `--nested` | — | Run in nested mode — skip traversal, single-project execution |
| `--dump-definitions` | — | Dump complete tool definition as YAML |

> **Important:** Global options must appear **before** the pipeline or command name. Options placed after the pipeline name are silently ignored (BuildKit will print a warning if it detects this).

### Run time

Every run ends with a **Timing** section in its summary, before `Done. No errors.`:

```text
=== Timing ===
  :pubgetall  180 project(s)  2m 57.6s  (slowest: tom_forge_ui_test 2.2s, tom_webwork_webforge 2.1s, tom_webwork_forge 2.1s)
  Total 23.3s; the projects ran at once (2m 57.6s of project time)
```

Per command: the projects it ran on, their summed time and the three slowest; then the run's total and how much
of it was startup and traversal — or, when the projects ran at once (`--jobs`), how much project time the total held.
A pipeline prints `=== Pipeline <name>: timing ===` with each step's time and the pipeline's total.

`:pubget`, `:pubgetall`, `:pubupdate` and `:pubupdateall` run their projects at once, up to `--jobs` (default the
CPU count, at most 8); each project's output is printed in one piece when it is done. Every other command, and a run
mixing them with others (the `build` pipeline's `:pubget :reflectiongenerator :d4rtgen :v :comp`), keeps the build order. The
measured figures are in the build_tom quest (`buildkit_performance.build_tom.md`).

**A git dependency on a moving branch.** A library's `pubspec.lock` is not tracked, so each host keeps its own, and
`pub get` keeps a git dependency at the commit the host resolved first. When the branch has moved on and another
dependency needs what the new commit brings, `pub get` fails with `version solving failed`. `:pubget` then retries
once with `pub upgrade <every git package of the lock>` and prints `Retrying with dart pub upgrade ...` (`flutter`
for a Flutter package); the project's result says `pub get OK after pub upgrade ...`. A tracked lock (an
application's) is never upgraded this way: its failure is reported as it is.

**`--upgrade-untracked`** gives a project whose `pubspec.lock` is not tracked `pub upgrade` instead of `pub get`: the
newest resolution its constraints allow, the same on every host, where `pub get` keeps what the host resolved first.
A tracked lock is left to `pub get` (or `--enforce-lockfile`). The binaries build of the committed state uses it.

**A stale `tom_*` resolution is repaired first.** Before `pub get`, `:pubget` and `:pubgetall` judge the project's
untracked (library) lock against pub.dev, as `:locks --check` does, and give a lock with a stale `tom_*` resolution
`pub upgrade --unlock-transitive <the stale packages>`: they move, nothing else does. Each project with a stale or
held resolution prints a `locks:` line (`moved tom_x 1.0.0 -> 1.2.0`, `held ...`), and the run ends with one summary
line, `locks: <n> moved, <m> held`. A tracked lock is left alone (moving it means a commit: `:locks --upgrade`);
offline the step is skipped and the summary says `locks: not measured`. `--no-lock-repair` turns it off. The `build`
pipeline runs it through its `:pubget`; `buildupdate` runs `:pubupdate`, whose `pub upgrade` moves every
dependency anyway.

### Skipping unchanged projects

`:compiler`, `:versioner`, `:runner` (with `--command=build`, the default) and the code generators buildkit runs as
nested tools — `:d4rtgen`, `:reflectiongenerator`, `:reflector` — skip a project whose inputs did not change since
the step last succeeded there. A generator that fails in a project leaves nothing behind: the files of the project
the step changed (tracked, and untracked files that are not ignored) are put back as they were before it, and the
failure says how many:

```text
$ buildkit :compiler
  tom_build_kit: :compiler up to date (inputs unchanged; --force runs it)
```

The summary counts such a project as skipped. **The inputs** of a step in a project are:

- the project's files — the ones git lists (tracked, and untracked files that are not ignored); outside a git work
  tree, or in a folder git ignores, every file except those in `.dart_tool/`, `build/` and hidden folders;
- `pubspec.lock` and `pubspec_overrides.yaml`, also when they are gitignored (a library's lock is);
- the files of every path dependency the lock names;
- the step's configuration: its options on the command line, the workspace's `buildkit_master.yaml`, for
  `:compiler` the platform it runs on, and for a generator what its binary answers to `--version`;
- the buildkit version and the Dart SDK version (`dart --version`).

The hash of these is recorded per step in `<project>/.dart_tool/buildkit/steps.json` right after a successful run,
so the files the step wrote itself count as unchanged on the next run. A failed run removes the entry, and deleting
`.dart_tool` makes every step run again. A step that changes a file an earlier step read makes the earlier step run
once more on the next run: `buildkit :runner :versioner` writes `version.versioner.dart` after `:runner` has run, so
the second run runs `:runner` again (and `:versioner` skips), and from the third on both skip while nothing changes.
`:versioner` and the generators are the exception: they are recorded once more with the
project as the run leaves it, so a generator that rewrites files after `:versioner` does not make the next run stamp
a new build number.

A generator runs only on the projects with its nature (tom_build_base's generator natures, listed by
`buildkit :projects`): `:d4rtgen` on `d4rt` (a `d4rtgen:` section in `buildkit.yaml`), `:reflectiongenerator` on
`reflection` (a `tom_reflection_generator:` or `tom_reflector:` section, or a `build.yaml` configuring the
`tom_reflection` builder), `:reflector` on a project with its `tom_reflector:` section. In a run over many projects
the others are passed over quietly (no line, nothing in the summary); a project you name (`-p`, or the folder you run
buildkit in) is skipped with the nature it lacks. On its nature's projects a generator is tracked as above, and a
skipped generator is not started at all.

- `--force` (`-f`) runs the step in every project anyway and records the new state. It is also `:cleanup`'s flag;
  given anywhere on the command line it applies to all of them.
- `--dry-run` skips an up-to-date project too, and records nothing.
- The binaries `:compiler` writes outside the project (the outputs of its `dart compile ... -o <path>` commands,
  e.g. under `TOM_BINARY_PATH`) are kept with the step's entry, and each gets a record beside it,
  `<binary>.buildkit.json`: the project (its path from the workspace root), the buildkit version, the step's
  fingerprint, the time, and the binary's size and sha256. The record is committed with the binary (in the binaries
  layer it says which build wrote it). Under `TOM_BINARY_PATH` a binary is kept relative to it, so the entry names
  it where the binaries are on this host. A project whose inputs did not change is compiled again when one of its
  binaries is missing, has no record, is recorded by another build (another fingerprint: other inputs, another
  project, another machine), or was replaced after its record was written:

  ```text
  $ buildkit :compiler
    tom_build_kit: :compiler runs again, inputs unchanged but buildkit is missing
  ```

  A binary written inside the project is one of its inputs already and gets no record.
- Every other command runs in every project each time.

### Skipping what another host built (fingerprint records)

A workspace that takes its tools from the binaries layer names it in `buildkit_master.yaml`:

```yaml
required-environment:
  binaryPath: $TOM_BINARY_PATH
```

There every step's entry is also written to the binaries layer, one file per project:
`$TOM_BINARY_PATH/.buildkit/steps/<project>.json` for `:versioner` and the generators (what they write is code
committed with the project, the same on every platform), and
`$TOM_BINARY_PATH/<platform>/.buildkit/steps/<project>.json` for `:compiler`, which builds the host platform's
binaries (`<project>` the project's path from the workspace root, or from `-R`; `<platform>` the host's, e.g.
`darwin-arm64`). `tom_push_binaries` commits these records with the binaries.
Another host — or another clone — that pulled the code (`tom_pull_code`) and the binaries (`tom_pull_binaries`)
computes the same fingerprint for a project whose inputs are the same, finds it there and skips the step:

```text
$ ./build_binaries.sh
  tom_build_kit: :versioner up to date (fingerprint) (inputs as recorded in .../tom/.buildkit/steps; --force runs it)
  tom_build_kit: :compiler up to date (fingerprint) (inputs as recorded in .../darwin-arm64/.buildkit/steps; --force runs it)
```

So a second `build_binaries` over unchanged code compiles nothing, runs no generator and writes no new build number;
a project whose inputs changed (its files, its lock, a path dependency, the step's options, the buildkit or Dart SDK
version, a generator's version) runs as on the first host. The project's own `steps.json` is filled from the record
and stays the fast path. A record holds no path of the host that wrote it: the fingerprint hashes paths relative to the
project, and a binary is kept relative to `TOM_BINARY_PATH`; a skipped `:compiler` still checks that each binary is
there and is the one its `<binary>.buildkit.json` describes.

So a host of another platform skips `:versioner` and the generators too, and compiles its own binaries. The
fingerprint covers the project's `pubspec.lock`, which a library does not commit: a host whose lock resolved other
package versions runs the step. Without `TOM_BINARY_PATH` (or in a
workspace whose `buildkit_master.yaml` names no `binaryPath`), and for a project in a scratch folder (`.dart_tool/`,
`ztmp/`: a test's fixture), only the project's own `.dart_tool/buildkit/steps.json` is used. `--force` runs the step
anyway and records the new state in both places; a failed run removes only the project's own entry.

Where `--force` is written decides what it forces. Before the commands it is the run's, for every step
(`buildkit --force :versioner :d4rtgen :compiler`). After a command that declares `--force` it is that command's own
(`buildkit :d4rtgen :compiler --force` forces `:compiler` only). The same holds for every option a command declares
under a framework name (`--dump-config`, `--dry-run`, `--list`).

### Build cache

`:compiler` keeps the binaries it compiles in a cache outside the repositories and copies a binary from there instead
of compiling it again when the same inputs were compiled before — after switching a branch back, in a second clone,
after `--force`:

```text
$ buildkit :compiler --force
  buildkit.dart (darwin-arm64): from the build cache
```

- **The key** of a compile is the hash of the project's inputs (its files, `pubspec.lock`, path dependencies — the
  same as in [Skipping unchanged projects](#skipping-unchanged-projects)), the Dart SDK version, the target platform
  and the compile commands with their output paths left out. Another SDK, another lock or another source misses; the
  same compile into another `TOM_BINARY_PATH` hits.
- **What is cached:** one file compiled for one target whose pipeline holds only `dart compile <kind> ... -o <output>`
  and `mkdir` commands (every pipeline in this workspace). A pipeline with any other command — a copy, a signing step,
  a script — always runs, since the cache could not repeat what it does.
- **Where:** `~/.tom/cache/buildkit/` (`TOM_BUILDKIT_CACHE_DIR` to put it elsewhere), one folder per key with
  `entry.json` (project, file, target, size, when created and last used) and the outputs.
- **Size:** after each new entry, the entries used longest ago are deleted until the cache holds at most 2048 MB
  (`TOM_BUILDKIT_CACHE_MAX_MB`). Deleting the folder empties it.
- `--no-cache` compiles and stores nothing; `--dry-run` neither reads nor fills the cache.
- **Per machine.** The cache is not shared between machines, and there is no remote cache: each machine of the fleet
  builds a different platform. The fleet build (`tom_create_all_binaries` in `al_the_bear/.claude/skills/`) compiles
  each platform once per run, on one host it elects from those reachable (the `platform:` and `build:` fields of the
  `fleet_hosts:` registry), and the binaries reach every other host through `tom_binaries`.

### Project Selection

The `--project` option supports multiple specification methods:

| Method | Example |
| --- | --- |
| Single project | `--project=my_app` |
| Comma-separated | `--project='project1,project2,project3'` |
| Glob patterns | `--project='tom_*_builder'` |
| Path globs | `--project='xternal/tom_module_d4rt/*'` |
| Current dir children | `--project='./*'` |
| Recursive from current | `--project='./**/*'` |

A bare name is matched against the folder name, then the project's id, then
its name. Id and name come from the top level of the project's `buildkit.yaml`,
the one project file:

```yaml
# buildkit.yaml
project_id: BK
name: buildkit
description: >-
  Build orchestration tool.
license: BSD-3-Clause
versioner:
  # ... the tools' sections
```

`buildkit --project BK` and `buildkit --project buildkit` select that project;
the pubspec `name` matches too.

Without `--project` or `--scan`, BuildKit operates on the current directory.

### Group Selection

`--group <name>` selects the projects of a group (comma-separated or repeated
for several; with `--project`, both must hold). Groups come from the directory
walk; nothing lists them:

| Group | Named by | Example |
| --- | --- | --- |
| A git repository (or submodule checkout) | its folder name, or its path from the workspace root | `--group basics`, `--group tom_ai/basics` |
| A directory holding `buildkit_group.yaml` | the file's `name:`, else the folder name | `--group reusable_ui` |

In this workspace the groups are the repositories; no folder holds a `buildkit_group.yaml`. It is there for a
group that is no repository.

```bash
buildkit -s . -r --group basics,devops :versioner
```

A group no scanned project belongs to fails the run, like a `--project` that
matches nothing (`--allow-empty` accepts it).

---

## Execution Modes

BuildKit has two execution modes that affect default behavior and how projects are discovered.

### Project Mode

**Project Mode** is the default when running BuildKit without traversal options. It operates on the current directory with sensible defaults applied:

```bash
# These are equivalent in project mode:
buildkit :versioner :compiler
buildkit --scan . --recursive --build-order :versioner :compiler
```

Default behavior in Project Mode:

- Scans from current directory (`--scan .`)
- Scans recursively (`--recursive`)
- Processes projects in dependency order (`--build-order`)

### Workspace Mode

**Workspace Mode** is triggered when using any traversal option:

| Trigger | Description |
| --- | --- |
| `-R` (bare) | Run from detected workspace root |
| `-R <path>` | Run in specified workspace (must have `buildkit_master.yaml`) |
| `-s <path>` | Scan from specified directory (when path ≠ "`.`") |
| `-i` | Scan git repos innermost first |
| `-o` | Scan git repos outermost first |

In Workspace Mode:

- No automatic defaults are applied
- You explicitly control scanning behavior
- Sub-workspaces are skipped by default

```bash
# Workspace mode examples:
buildkit -R :compiler                     # Run from workspace root
buildkit -R xternal/mod :compiler         # Run in sub-workspace
buildkit -s devops -r :versioner          # Scan specific folder
```

### Sub-Workspace Handling

Sub-workspaces are directories containing `buildkit_master.yaml`. They represent separate workspaces that may have their own build configuration.

**Default behavior:** Sub-workspaces are skipped during recursive scans, similar to `buildkit_skip.yaml`.

**To process sub-workspaces:** Use the `-w` / `--workspace-recursion` flag to shell out to each sub-workspace the scan skipped:

```bash
# Process the workspace and every sub-workspace below it
buildkit -w :versioner :compiler
buildkit -w -l :pubget                   # list the projects of all of them

# What happens:
# 1. BuildKit runs in the current workspace (sub-workspaces skipped)
# 2. For each sub-workspace it skipped, it shells out from that folder:
#    buildkit -w :versioner :compiler (the same arguments, without -s / --scan)
# 3. Each sub-workspace uses its own buildkit_master.yaml configuration and
#    runs its own sub-workspaces in turn (-w goes along)
```

This ensures each workspace is processed with its own configuration context. Each sub-workspace runs with the same buildkit that was started (the same binary or script, nothing looked up on the PATH). A failing run in a sub-workspace fails the run. A folder holding `tom_skip.yaml` or `buildkit_skip.yaml` is left out even when it also holds a `buildkit_master.yaml`: the build tools' workspace clone carries `tom_skip.yaml`, so `-w` never walks it. An option that pins the traversal (`--root`, `--project`, `--exclude`, `--group`) keeps the sub-workspaces out, with `Skipped workspace: <name>, global traversal option specified.`

---

## Execution Steps

BuildKit supports two types of execution steps that can be freely combined.

### Pipelines

Pipelines are named sequences of commands defined in `buildkit_master.yaml`. Pipeline execution is owned by `tom_build_base`. They are invoked by name:

```bash
buildkit build          # Run the "build" pipeline
buildkit clean build    # Run "clean" then "build" in sequence
```

A project may define its own pipelines under `pipelines:` in its `buildkit.yaml`, with the same steps and options. Inside
the project (its folder or a folder below it), `buildkit <name>` or `buildkit :pipeline <name>` runs the project's
pipeline in the project folder, and the project's pipeline wins over the workspace's of the same name. `-p <project>`
with `:pipeline` runs a named project's pipeline from anywhere. A step may be a chained tool (`buildkit :<tool>`) or a
D4rt script (`d4rt <script> [args]`); every D4rt step of a run uses the process's one interpreter, created on first use
and kept for the whole run.

```yaml
# buildkit.yaml of an application
pipelines:
  release:
    core:
      - commands:
          - buildkit :versioner
          - buildkit :build --profile application
          - d4rt tool/steps/package.dart
```

#### Pipeline arguments

The words after `--` are the pipeline's arguments, with `buildkit <name>` and `buildkit :pipeline <name>` alike (also
with `-p`); a step names them as `%{args}` (all of them), `%{args.0}`, `%{args.1}`, ... (one, empty when there is none)
and `%{args.count}`. Without words after `--` the pipeline's `defaultArgs:` are used (a list, or one string of words):

```yaml
# buildkit.yaml of a project with a CI tool
pipelines:
  ci:
    defaultArgs: [':all']
    core:
      - commands:
          - shell dart run bin/tool.dart %{args}
```

```bash
buildkit :pipeline ci                         # dart run bin/tool.dart :all
buildkit :pipeline ci -- :test :licences      # dart run bin/tool.dart :test :licences
buildkit ci -- :test 'two words'              # "two words" reaches the tool as one argument
```

Each argument reaches the step as one argument, however it is written: a `shell`, `shell-scan` or `stdin` step gets it
quoted for bash (`cmd` on Windows), a `buildkit` step in its argument list as it is, a `d4rt` step as one of its
script's `c.args`. The pipelines `runBefore` / `runAfter` name see the same words after `--`, else their own
`defaultArgs:`. On Windows, `cmd` still expands `%NAME%` inside quotes. `buildkit help pipelines` and the
[pipeline placeholders](../../tom_build_base/doc/modes_and_placeholders.md) describe them.

### Direct Commands

Tool commands are invoked with a `:` prefix, bypassing pipeline configuration:

```bash
buildkit :versioner                         # Run versioner
buildkit :compiler --targets linux-x64      # Run compiler with arguments
buildkit :versioner :compiler :runner       # Run multiple tools in sequence
```

Arguments following a `:command` are passed to that command until the next step begins.

### Mixed Execution

Pipelines and direct commands can be mixed freely:

```bash
buildkit build :cleanup --force :versioner
```

This runs:

1. The `build` pipeline (all its configured steps)
2. The `cleanup` command with `--force`
3. The `versioner` command

**Output format:** Each step is clearly separated:

```text
________ Running build

[pipeline output...]

________ Running :cleanup --force

[cleanup output...]

________ Running :versioner

[versioner output...]
```

---

## Pipeline Configuration

Pipelines are defined in `buildkit_master.yaml` (workspace level) under the `buildkit:` key. Pipeline loading and execution is owned by `tom_build_base`:

```yaml
buildkit:
  pipelines:
    clean:
      executable: true
      core:
        - commands:
            - buildkit :cleanup
            - shell rm -rf build/

    build:
      executable: true
      runBefore: clean
      core:
        - commands:
            - buildkit :versioner
            - buildkit :runner
            - buildkit :compiler

    deploy:
      executable: true
      runAfter: build
      precore:
        - commands:
            - shell echo "Preparing deployment..."
      core:
        - commands:
            - shell rsync -av build/ server:/app/
```

### Pipeline Properties

| Property | Type | Default | Description |
| --- | --- | --- | --- |
| `executable` | bool | `true` | Whether the pipeline can be invoked from the command line. Non-executable pipelines can still be called as dependencies via `runBefore`/`runAfter`. |
| `runBefore` | String or List | — | Pipeline(s) to run **before** this one |
| `runAfter` | String or List | — | Pipeline(s) to run **after** this one |
| `precore` | List\<Step\> | — | Steps to run before core |
| `core` | List\<Step\> | — | Main pipeline steps |
| `postcore` | List\<Step\> | — | Steps to run after core |

### Step Structure

Each step in `precore`, `core`, or `postcore` is a map:

```yaml
core:
  - commands:
      - buildkit :versioner
      - buildkit :compiler
    platforms:
      - darwin-arm64
      - linux-x64
```

| Field | Type | Description |
| --- | --- | --- |
| `commands` | List\<String\> | Commands to execute in this step: `buildkit :<command> ...`, `shell ...`, `shell-scan ...`, `stdin ...`, `print ...` or `d4rt <script> ...` |
| `platforms` | List\<String\> | Platforms this step applies to (empty or omitted = all platforms) |

### Pipeline Phases

Pipeline execution follows this order:

```text
runBefore pipelines → precore → core → postcore → runAfter pipelines
```

**Dependency resolution:**

- `runBefore`/`runAfter` references are resolved recursively
- Circular dependencies are detected and reported as errors
- Already-executed pipelines are skipped (no duplicate execution)

---

## Built-in Commands

Built-in commands run the respective tools directly via their Dart implementation — no external process is spawned. `dcli` runs its script on the D4rt interpreter embedded in buildkit, in the buildkit process; `git` is the exception that spawns an external process.

| Command | Description |
| --- | --- |
| `build` | Build each project with its language's tool; `--profile` a build profile or the application (see [Build, Clean](#build-clean)) |
| `test` | Run each project's tests with its language's tool |
| `clean` | Remove each project's build outputs with its language's tool |
| `versioner` | Generate `version.versioner.dart` files with build metadata |
| `bumpversion` | Bump versions across projects (`pubspec.yaml`, `package.json`, `pyproject.toml`, `Cargo.toml`, `pom.xml`, `build.sbt`); `--changelog` drafts the CHANGELOG section from the commits since the last version change |
| `compiler` | Cross-platform Dart compilation |
| `runner` | `build_runner` wrapper with builder filtering, for builders that need build_runner; not for reflection (see [Reflection](#reflection)) |
| `cleanup` | Delete the globs a project's `buildkit.yaml` `cleanup:` lists (alias `cl`) |
| `dependencies` | Dependency tree visualization |
| `boundaries` | Context-boundary check: imports across a package's bounded contexts |
| `apidoc` | Generate each Dart package's dartdoc API documentation into `build/api_doc` (never `doc/`) and count its warnings (see [Apidoc Command](#apidoc-command)) |
| `apisummary` | Compare each Dart package's public API with its hand-authored `doc/api/api_summary_*.md`: API the summary misses, and names it gives that do not exist (see [Apisummary Command](#apisummary-command)) |
| `apireference` | Render each documented package's combined API reference PDF (index, module summaries, guides) with tom_md2pdf into `build/api_reference` (see [Apireference Command](#apireference-command)) |
| `doccheck` | Report the documents each package lacks: README and its required sections, attribution, CHANGELOG, example, `doc/`, a guidelines index (see [Doccheck Command](#doccheck-command)) |
| `mdformat` | Format Markdown in the workspace layout the workspace's markdownlint configuration accepts: compact tables, blank lines around blocks, fence languages, `-` list markers, no trailing spaces; `--check` lists the files that are not formatted (see [Mdformat Command](#mdformat-command)) |
| `tom-resources` | Chained to resourcekit: assemble an application's resource files (texts per language, authorization file) from the packages its `tom-resources:` section mounts; `--check` writes nothing ([Resource Commands](#resource-commands-resourcekit)) |
| `tom-resource-export` | Chained to resourcekit: a package's texts as XLIFF 2.0 files for translation tools ([Resource Commands](#resource-commands-resourcekit)) |
| `tom-resource-import` | Chained to resourcekit: translated XLIFF 2.0 files back into the package's language files ([Resource Commands](#resource-commands-resourcekit)) |
| `docsite` | Assemble the selected packages' dartdoc output into one browsable site with an index page, in `build/doc_site` (see [Docsite Command](#docsite-command)) |
| `pubget` | Run `dart pub get` on projects |
| `pubgetall` | Shortcut for `pubget --scan . --recursive` |
| `pubupdate` | Run `dart pub upgrade` on projects |
| `pubupdateall` | Shortcut for `pubupdate --scan . --recursive` |
| `run` | Run a project's `run:` profile: its command, `flutter run` with device and configuration, or `dart run` (see [Run and Bench Commands](#run-and-bench-commands)) |
| `bench` | Run the `bench:` programs and show their `[PERF]` lines; `--collect` keeps a run, `--compare` compares two (see [Run and Bench Commands](#run-and-bench-commands)) |
| `package` | Build the project's packages (`package:`): a VSIX per platform, Debian packages, an MSIX, a zipped macOS app; `--install`, `--reinstall-for-testing`, `--sign` (see [Package, Bundle and Release Commands](#package-bundle-and-release-commands)) |
| `bundle-native` | Place the native binaries of `bundle-native:` in the project's macOS app bundle, the executables signed ad hoc: an Xcode Run Script phase (see [Package, Bundle and Release Commands](#package-bundle-and-release-commands)) |
| `release` | Publish a repository's `release:` entries of a kind: a snapshot, an APT repository, VSIX assets of a GitHub release, a website (see [Package, Bundle and Release Commands](#package-bundle-and-release-commands)) |
| `pipeline` | Run a pipeline of the project (`pipelines:` of its `buildkit.yaml`) or of the workspace (see [Pipelines](#pipelines)) |
| `regenerate` | Regenerate the generated artefacts of the selected projects (the `regenerate:` entries — fixtures, schemas, OpenAPI, migrations, assets —, the D4rt bridges and reflection files) whose inputs, outputs or generator changed; `--check` says whether they are current, writing nothing (see [Regenerate Command](#regenerate-command)) |
| `locks` | The lock policy: application locks tracked and current against pub.dev; upgrades for a package, after a release and of stale locks; refresh and the commit safety net (see [Locks Command](#locks-command)) |
| `publish` | Publish the selected packages to pub.dev from a staged copy in build order (segment, stage, dry run, dependents, upload); `--scan` compares them with pub.dev, `--verify` runs their published tests (see [Publish Command](#publish-command)) |
| `doc-index` | Write the package section of the workspace folder's `_doc/README.md` from the package tree; `--check` (see [Doc-index, Licenses and Doctor Commands](#doc-index-licenses-and-doctor-commands)) |
| `licenses` | The licence overview of every repository and package of the tree: GPL anywhere, missing licences in public repositories, mismatches; `--write` |
| `doctor` | Check the pub cache and the package configs that read it for missing or damaged packages |
| `diskcare` | Measure disk use, compare it with the day before, delete by its rules only what nothing uses, and report (see [Diskcare Command](#diskcare-command)) |
| `publisher` | Show publishing status for all projects |
| `git` | Run git commands across all workspace repositories |
| `gitstatus` | Show each repository: branch, changes, ahead / behind `origin/<expected branch>`, detached, off branch, upstream off its pin (`--json`) |
| `gitcommit` | Commit `--only <paths>` or `--all` in each repository (nothing is staged without them) |
| `gitpush` | Push the checked-out branch of each repository (never forced) |
| `gitpull` | Pull latest from all repositories |
| `gitbranch` | Branch management across repositories |
| `gittag` | Tag management across repositories |
| `gitclean` | Clean untracked files from repositories |
| `gitcheckout` | Checkout branches/tags across repositories |
| `gitreset` | Reset repositories to specific state |
| `gitsync` | Sync (fetch + merge/rebase) all repositories |
| `projects` | List the projects buildkit works on; `--json` for one machine-readable document (see [Projects Command](#projects-command)) |
| `status` | Show buildkit version, binary status, and git state |
| `dcli` | Execute Dart scripts/expressions via dcli |
| `execute` | Run shell commands in each folder with placeholder substitution (aliases: `exec`, `x`) |

A pipeline step runs a built-in command as `buildkit :<command>` (the `buildkit` on `PATH`, with its arguments); the other step kinds are `shell`, `shell-scan`, `stdin`, `print` and `d4rt <script> [args...]` (a D4rt step script run in the buildkit process; see [D4rt Rules, Conditions and Steps](#d4rt-rules-conditions-and-steps)). A bare command name (`- versioner`) is refused:

```yaml
core:
  - commands:
      - buildkit :versioner --no-git
      - buildkit :compiler --dry-run
      - buildkit :runner --command build
```

Options the pipeline sets (e.g. `--project`) are passed to each `buildkit` step unless the step gives the option itself. A `buildkit :dcli ...` step runs its script in the buildkit process; a `shell dcli ...` step starts the separate `dcli` binary in the workspace directory.

**Get help for a specific command:**

```bash
buildkit help :compiler
buildkit help :versioner
buildkit help :dcli
```

### Build, Clean

`:build` and `:clean` do the same step in every selected project, each with
its language's own tool, chosen by the project's nature:

| Nature | Detected by | `:build` | `:clean` |
| --- | --- | --- | --- |
| Flutter | `pubspec.yaml` + Flutter SDK | `flutter analyze` | `flutter clean` |
| Dart | `pubspec.yaml` | `dart analyze` | delete `build/` |
| TypeScript | `tsconfig.json` | `npm run build`, else `npx tsc -p .` | `npm run clean`, else delete `dist/` |
| JavaScript | `package.json` without `tsconfig.json` | `npm run build` (if there is one) | `npm run clean` (if there is one) |
| Python | `pyproject.toml`, `setup.py`, `setup.cfg` | `python3 -m compileall` | delete `build/`, `dist/`, `*.egg-info`, `__pycache__/` |
| Java | `pom.xml` / `build.gradle(.kts)` | `mvn package -DskipTests` / `gradle build -x test` | `mvn clean` / `gradle clean` |
| Go | `go.mod` | `go build ./...` | `go clean ./...` |
| Rust | `Cargo.toml` | `cargo build` | `cargo clean` |
| Scala | `build.sbt` | `sbt -batch compile` | `sbt -batch clean` |
| C / C++ | `Makefile` / `CMakeLists.txt` / `meson.build` / `MODULE.bazel` (`WORKSPACE`) / Ceedling's `project.yml` beside C or C++ sources | `make` / `cmake --build build` / `meson compile -C build` / `bazel build //...` / `ceedling release` (when `project.yml` has `:release_build:`) | `make clean` / delete `build/` / delete `build/` / `bazel clean` / `ceedling clobber` |

TypeScript and JavaScript run `npm install` first when the project declares
dependencies and has no `node_modules/`. A project with several natures (a
Dart package with a `package.json`) takes the first in the table.

**Build profiles.** `:build --profile <name>` runs a named build of the project instead: an entry of `build-profiles:`
(its shell steps in order in the project folder with its `env:`, then each of its `outputs:` must match a file), or the
project's `application:` — `--profile application` for the host's platform, `--profile <platform>` (`macos`, `linux`,
`windows`, `web`, `android`, `ios`) for that one. A Dart entry is compiled with `dart compile exe` for the host's
platform (another platform is built on its own host) or `dart compile js` for the web, into `<output>/<platform>/`
(default `build/application/`) with the `bundle:` files beside it; a Flutter app without an entry is built with
`flutter build <platform>`. A project without that profile is passed over; `--dry-run` prints the commands.

```yaml
# buildkit.yaml
build-profiles:
  web-probe:
    steps: [flutter build web --wasm]
    env: {TOM_WEB: "1"}
    outputs: [build/web/main.dart.wasm]
application:
  name: tom_brain
  entry: bin/tom_brain.dart
  platforms: [macos, linux, windows]
  bundle: [config/*.yaml]
```

**Tests are testkit's.** buildkit has no `:test`: `testkit :test` runs every
project's tests in its language, records them in its tracking file and in the
one result format, and reads the project's `test:` entry of `buildkit.yaml`
(testkit `doc/test_tracking.md`, *Which runner*). In a pipeline, testkit is a
chained tool (`nested_tools:` of `buildkit_master.yaml`): `buildkit :testkit`
runs `testkit :test` in each project of buildkit's traversal.

A `build:` or `clean:` entry in the project's `buildkit.yaml` replaces the
default: one command, a list run in order, or `false` for nothing to do.
The commands run with `sh -c` in the project folder (`cmd /c` on Windows):

```yaml
# tom_som_java_runtime/buildkit.yaml
build: ./build_jar.sh
clean: rm -rf build target
```

`--list` and `--dry-run` print each project's command and where it comes from
(`buildkit.yaml` or the nature's default) without running it. A failing command
fails its project and names the command and exit code; exit 127 means the
toolchain is not on `PATH`.

`:bumpversion` bumps the version in each project's own version file:
`pubspec.yaml`, `package.json`, `pyproject.toml` (`[project]` /
`[tool.poetry]`), `Cargo.toml` (`[package]`), `pom.xml` (the project's own
`<version>`) or `build.sbt` (`version :=`). Go modules and C / C++ projects state no version and are
skipped. A bump does not reset the build number: it lives in the
project's `version.versioner.dart` and only grows.

**Drafting the CHANGELOG entry** — `--changelog` drafts the new version's section in each bumped project's
`CHANGELOG.md` from git:

```bash
buildkit -p tom_build_kit :bumpversion --minor tom_build_kit --changelog
buildkit -p tom_build_kit --dry-run :bumpversion --changelog     # print the draft, write nothing
```

- **Since when:** the newest commit whose version file states another version than its parent's (or adds the file) —
  the last release, or the package's first version when it was never bumped.
- **What:** the subjects of the commits after it that touched the project folder, newest first, merges left out, and
  a line when the folder has uncommitted changes (which no subject describes yet). The workspace does not use
  conventional commits, so this is raw material: rewrite it for the reader before publishing.
- **Where:** a `## <new version>` section above the newest existing section (under the top-level `#` title if there is one),
  with a comment naming where the draft was drawn from; a missing `CHANGELOG.md` is created.
- **Never overwritten:** when `CHANGELOG.md` already has a section of the new version (`## 1.2.3`, `## [1.2.3]`,
  `## 1.2.3 - <date>`), it is kept as written and no draft is added; the version is still bumped.
- `--dry-run` prints the draft under the bump line.

Other per-language steps (run, watch, publish) are pipelines in
`buildkit_master.yaml`, selected with `--project` or `--group`.

```bash
buildkit -s tom_ai/ai_build --project 'tom_som_*_runtime,tom_som_*_v0' :testkit
buildkit --group basics :build --dry-run
```

### DCli Command

The `dcli` command runs Dart scripts or expressions in each project directory, in the buildkit process on its embedded
D4rt interpreter (the same one as the rule and step scripts): no `dcli` binary is started, which stays for interactive
use. The script's `main` runs with the project folder as the working directory, and DCli's `env` has `BUILDKIT_PROJECT`
and `BUILDKIT_ROOT`. A script imports DCli (`package:tom_dcli/dcli.dart`), `package:path/path.dart` and `dart:`
libraries; another import is refused before it runs (a script needing more runs as `shell dcli <file>`).

**Syntax:**

```bash
buildkit :dcli <file|expression> [-init-source <file>] [-no-init-source]
bk :dcli <file|expression> [-init-source <file>] [-no-init-source]
```

Only `-init-source <file>` and `-no-init-source` are allowed in the buildkit context. All other dcli options are
rejected. `-init-source <file>` puts that file's declarations before the script; without it no init source is read (the
REPL's own init source is the interactive `dcli`'s), so `-no-init-source` changes nothing.

#### Path Notations

| Notation | Resolves To | Example |
| --- | --- | --- |
| `~w/path` | Workspace root | `~w/tool/setup.dart` → `<root>/tool/setup.dart` |
| `~s/path` | `_scripts/` folder | `~s/build_hook.dart` → `<root>/_scripts/build_hook.dart` |
| `::name` | `_scripts/bin/` folder | `::poll_binaries` → `<root>/_scripts/bin/poll_binaries.dart` |

If the filename has no extension, `.dart` is automatically appended.

#### Expression Mode

If the argument is wrapped in double quotes, it is treated as Dart statements and always executed (no file existence
check), in an async `main` with DCli, path, `dart:io` and `dart:convert` imported. On the command line the shell takes
the quotes off: `buildkit :dcli` takes an argument holding a parenthesis, a quote, a semicolon or white space as
statements too:

```bash
bk :dcli "print(DateTime.now())"
bk :dcli "print(Platform.operatingSystem)"
```

#### Optional Script Pattern

For file targets, the command is **only executed if the file exists**. If the file is not found, the step is silently skipped (returns success). This enables optional per-project build scripts:

```bash
# Only runs in projects that have a build_hook.dart script
bk :dcli build_hook.dart

# Run workspace-level script if it exists
bk :dcli ~s/pre_build.dart
```

#### Pipeline Usage

```yaml
buildkit:
  pipelines:
    build:
      executable: true
      precore:
        - commands:
            - shell dcli ~s/build_hook.dart -no-init-source
      core:
        - commands:
            - buildkit :versioner
            - buildkit :compiler
```

#### Compiler Usage

The dcli command can also be used in compiler `precompile` and `postcompile` sections:

```yaml
compiler:
  precompile:
    - command: dcli ~s/pre_compile.dart
  postcompile:
    - command: dcli ~s/post_compile.dart -no-init-source
```

### Execute Command

The `execute` command runs shell commands in each traversed folder with placeholder substitution. This is an internal command (no standalone executable).

**Aliases:** `exec`, `x`

**Syntax:**

```bash
buildkit -i :execute "echo ${folder.name}"
buildkit -i :execute --condition dart.exists "dart pub get"
buildkit -i :x "echo ${folder.name}"       # Using alias
```

**Options:**

| Option | Description |
| --- | --- |
| `-c, --condition` | Boolean placeholder condition to filter folders |

**Placeholders:**

| Placeholder | Description |
| --- | --- |
| `${root}` | Workspace root path |
| `${folder}` | Current folder absolute path |
| `${folder.name}` | Current folder name (last segment) |
| `${folder.relative}` | Folder path relative to root |
| `${current-os}` | Operating system |
| `${current-arch}` | Architecture |
| `${current-platform}` | Combined platform |
| `${dart.exists}` | true if folder has pubspec.yaml |
| `${flutter.exists}` | true if folder has flutter project |
| `${git.exists}` | true if folder is a git repository |
| `${dart.name}` | Package name from pubspec.yaml |
| `${dart.version}` | Version from pubspec.yaml |
| `${git.branch}` | Current branch name |
| `${git.dirty}` | Whether repo has uncommitted changes |

**Ternary expressions:**

```bash
buildkit -i :execute "echo ${dart.publishable?(Ready to publish):(Local only)}"
```

> See [tools_user_guide.md — Execute](tools_user_guide.md#execute) for the full placeholder reference.

### Boundaries Command

The `boundaries` command checks that a package built as several bounded contexts (a modular monolith) keeps them apart:
it reads the contexts from a `boundaries:` section of the package's `buildkit.yaml` and checks every `import` and
`export` of the package's own libraries against them. The check itself is tom_build_base's `checkContextBoundaries`.

**Syntax:**

```bash
bk :boundaries [--json] [--tests]
bk -s . -r :boundaries          # every package under the folder
```

**Rules** (`buildkit.yaml` of the package):

```yaml
boundaries:
  tests: false                       # also check test/ (default false; --tests turns it on)
  contexts:
    - name: billing
      libraries: [src/billing/**]    # globs under lib/ forming the context
      public: [src/billing/billing.dart]
      dependsOn: [identity]          # contexts it may import from
      tests: [billing/**]            # globs under test/ belonging to it
    - name: identity
      libraries: [src/identity/**]
      public: [src/identity/identity.dart]
```

A library no context matches is shared: anyone may import it, and it may import anything. A `part` file belongs to
its library. Relative and `package:` URIs of the package itself are followed; other packages and `dart:` are not.

**Findings** (each with the importing file and line and the imported library):

| Kind | Meaning |
| --- | --- |
| `undeclared-dependency` | A library of context A imports context B, which A does not list in `dependsOn` |
| `internal-import` | A library of context A imports a library of B that is not one of B's `public` entries |
| `rotted-glob`, `rotted-public` | A `libraries:` / `tests:` glob or a `public:` entry matches nothing |
| `unknown-dependency` | `dependsOn` names a context that does not exist |
| `overlap` | A library is matched by two contexts |
| `invalid-section`, `duplicate-context` | The section is malformed, or a context is defined twice |

A rule that matches nothing is reported, not skipped, so a rule that has rotted fails the check.

**Verdicts and exit code:**

- **clean**: no finding; exit 0.
- **violations**: any finding; the project fails and buildkit exits 1.
- **NOT MEASURED**: the package has no `boundaries:` section. Asked for by name (`-p`) or run inside the package, that
  fails (exit 1): a check that measured nothing is not a pass. Met while traversing a folder of packages, it is listed
  under *Skipped* and does not fail the run.

**Options:**

| Option | Description |
| --- | --- |
| `--json` | One JSON report per project, one per line: `project`, `verdict` (`clean` / `violations` / `not-measured`), `librariesChecked`, `importsChecked`, `violations`, `ruleErrors` |
| `--tests` | Also check `test/`, whatever the rules' `tests:` says |

Run it by hand from the repository, or from a project's own check script; it is never scheduled.

### Apidoc Command

The `apidoc` command runs `dart doc` in every Dart package the traversal selects and writes the API documentation into
a generated folder of the package, `build/api_doc` by default: the workspace's place for generated API reference
(the rule `docs.runner-output` of `buildkit :check`). `doc/` holds hand-authored documents only, so dartdoc's own default `doc/api` is
never used; `build/` is gitignored in the workspace's repositories, and when git would track the output folder the
command says so.

**Syntax:**

```bash
bk :apidoc [--output <dir>]
bk -s tom_ai/basics :apidoc              # every package in the folder
bk -s . -r :apidoc --output build/apidoc
```

**Per package** it prints dartdoc's `warning:` / `error:` lines and one result line:

```text
  tom_ai/basics/tom_basics_samples: skipped — no lib/ library to document
  tom_ai/basics/tom_crypto: ok — 2 libraries, 0 warnings, 3 of 91 public elements undocumented -> build/api_doc
  tom_ai/basics/tom_chattools: ok — 1 library, 1 warning (1 unresolved reference), 9 of 125 public elements undocumented -> build/api_doc
```

- **warnings** is dartdoc's own count (`Found N warnings and M errors`); unresolved doc references (`[Name]` that
  names nothing) are counted separately.
- **undocumented** counts the public elements in dartdoc's `index.json` without a doc comment.

**Verdicts and exit code:**

- **ok**: dartdoc ran and reported no error; the package passes, whatever its warnings.
- **failed**: dartdoc exited non-zero or reported errors (a package's `dartdoc_options.yaml` can turn warnings into
  errors, e.g. `errors: [unresolved-doc-reference]`), or documented no public library; buildkit exits 1. The other
  packages are still documented.
- **refused before dartdoc runs**: a package without `.dart_tool/package_config.json` (run `buildkit :pubget` first;
  dartdoc would otherwise document it against imports it cannot see), and an `--output` inside a `doc/` folder,
  outside the package or absolute.
- **skipped**: a package without a library in `lib/` (outside `lib/src/`), e.g. a samples folder; it does not fail
  the run.

The output folder is deleted before each run, so no page of a removed library stays. `--dry-run` prints the `dart doc`
call and writes nothing.

**Options:**

| Option | Description |
| --- | --- |
| `--output=<dir>` | Folder for the API docs, relative to each package (default `build/api_doc`; never inside `doc/`) |

**In a pipeline:**

```yaml
buildkit:
  pipelines:
    apidoc:
      executable: true
      core:
        - commands:
            - buildkit :pubget
            - buildkit :apidoc
```

Run it by hand from the repository; it is never scheduled.

### Apisummary Command

The `apisummary` command says where a package's API summaries are out of date. The summaries
(`doc/api/api_summary_*.md`, written by hand as `_agent_guidelines/dart/api_summary_creation.md` describes) drift
from the code; `doc/` is hand-authored, so the command writes nothing there. It reads the package's public API with
the analyzer's parser — what the `lib/*.dart` entry points export, `show` / `hide` applied: classes, mixins, enums,
extensions, extension types, typedefs, top-level functions and constants, and the public members of the types — and
compares it with the summaries in both directions.

**Syntax:**

```bash
bk :apisummary [--strict]
bk -s tom_ai/core -r :apisummary          # every package under the folder
bk -p tom_core_message_bus :apisummary --strict
```

**Per package** it prints one line per finding and a result line:

```text
  tom_ai/core/tom_core_message_bus: missing from the summary: TomBusHeaders.tenant (field, lib/src/bus.dart:61)
  tom_ai/core/tom_core_message_bus: missing from the summary: TomBusTrace.tenantOf (method, lib/src/trace.dart:95)
  tom_ai/core/tom_core_message_bus: out of date — 61 public symbols, 64 summary claims in 1 file(s); 2 missing, 0 not in the API
```

**Missing from the summary** — public API no summary names:

- a type, function or constant whose name appears nowhere in the summaries; its members are then not listed one by one;
- a member whose name appears nowhere in its type's section (`### Type`), in the section of a supertype the package
  declares (an interface's methods), or — for an extension — in the extended type's section; a type without a section
  of its own counts as documented wherever its members are named.

Not counted: `@override` members, operators, `toString` / `hashCode` / `noSuchMethod`, enum values, the unnamed
constructor.

**Not in the API** — a name a summary presents as API that the package does not declare:

- a `### Name` heading (a type or a top-level function), or a `#### Name` under a heading that groups declarations;
- the first cell of a member table (Property, Method, Member, Value, Constant, Operator, Constructor, Field, Factory,
  Static member, Declaration) inside a type's section, and of a Function / Constant / Typedef / Class table outside one;
- a `` `Type.member` `` code span naming one of the package's types.

A member claim is checked against everything the type declares — overrides, enum values and named constructors
included — and what it inherits from the package's own types or gains from its extensions. When the type has a
supertype from another package, a name it does not declare cannot be judged and is not reported. A plain capitalised
one-word heading (`### Codes`) is read as prose unless the package declares the name, and all-capitals first cells
(`POST`, `GET`) as a protocol's words.

**Verdicts and exit code:**

- **up to date**: no finding.
- **out of date**: findings, printed; the package passes unless `--strict`, which fails it (buildkit exits 1).
- **NOT MEASURED**: the package has no `doc/api/api_summary_*.md` (the index alone is no summary); listed under
  *Skipped*, never a pass and never a failure.

**Options:**

| Option | Description |
| --- | --- |
| `--strict` | Exit 1 when a summary misses public API or names API that does not exist |

Run it by hand from the repository, or from a pipeline step (`buildkit :apisummary --strict`); it is never scheduled.

**One implementation with `:check`.** The comparison is tom_aibuild_base's `checkApiSummary`, which the `:check` rule
`docs.api-summary` runs too (its findings `.missing` and `.stale`). The rule adds what the command has no option for:
`alsoFrom`, the packages whose API a package re-exports and documents as its own (a package split in two, whose
re-exported names the command reports as not in the API), and `modules`, the conventions of a reference organised by
module, with a repair under `--fix`. A package configured that way is checked with
`buildkit :check --rule docs.api-summary`.

### Apireference Command

The `apireference` command renders a package's combined API reference PDF from its hand-authored documents — the
summary index, the module summaries and the module guides — as `_agent_guidelines/dart/api_reference_creation.md`
describes. It assembles them into one Markdown document and renders it with tom_md2pdf (`md2pdf`, pure Dart: no
Pandoc, no TeX), both into the gitignored `build/api_reference/` of the package; nothing goes into `doc/`.

**Syntax:**

```bash
bk :apireference [--output <dir>] [--md2pdf <executable>] [--timeout <seconds>]
bk -p tom_core_message_bus :apireference
bk -s tom_ai/core -r :apireference     # every package under the folder
```

**Inputs** (per package):

| Input | Where | Required |
| --- | --- | --- |
| Summary index | `doc/api/api_summary_index.md` | yes |
| Module summaries | `doc/api/api_summary_<module>.md`, at least one | yes |
| Module guides | the file the index's Quick Navigation links beside the module's summary, else `doc/<module>.md` or `doc/<module>/<module>.md` | no |

**The document:** the title `<Package> API Reference` and the creation date, then Part I (the index), Part II (each
module summary, alphabetically, under `## <Module> Reference`, headings one level deeper) and Part III (each module's
guide under `## <Module> Guide`). Table columns holding only links are removed and links become their text. The PDF
has page numbers; tom_md2pdf makes no table of contents and no forced page breaks.

**Per package:**

```text
  tom_ai/core/tom_core_message_bus: ok — index, 1 summary, 1 guide -> build/api_reference/tom_core_message_bus_api_reference.pdf (115 KB)
```

- **ok**: `build/api_reference/<package>_api_reference.pdf` and the assembled `<package>_api_reference.md` beside it.
- **missing input**: no index, no module summary, or a summary or guide the index links to that is not there; each is
  named and the package fails (buildkit exits 1). The other packages are still rendered.
- **no guide for ...**: the modules without a guide, left out of Part III; not a failure.
- **NOT DOCUMENTED**: the package has no `doc/api/`; listed under *Skipped*.
- md2pdf failing, not found, or not finishing within `--timeout` (default 600 s; it can hang on a document it cannot
  lay out) fails the package; a stopped md2pdf leaves no PDF.

`--dry-run` names the inputs and the `md2pdf` call and writes nothing.

**Options:**

| Option | Description |
| --- | --- |
| `--output=<dir>` | Folder for the reference, relative to each package (default `build/api_reference`; never inside `doc/`) |
| `--md2pdf=<path>` | The tom_md2pdf executable (default `md2pdf` of the binaries layer, on `PATH`) |
| `--timeout=<seconds>` | How long md2pdf may take per package before it is stopped (default 600) |

Run it by hand from the repository, or as a pipeline step (`buildkit :apireference`); it is never scheduled.

### Doccheck Command

The `doccheck` command reports, per package, which of the documents the workspace guidelines ask for are missing
(`_agent_guidelines/component_module_readme_example.md`, `_agent_guidelines/documentation_guidelines.md`). It
reads the files and writes nothing.

**Syntax:**

```bash
bk :doccheck [--strict]
bk -s tom_ai/basics :doccheck            # every package in the folder
bk -p tom_build_kit :doccheck --strict
```

**The checks:**

| Check | Holds when |
| --- | --- |
| `readme` | `README.md` exists |
| `attribution` | a blockquote (`> ...`) sits between the README's title and its first `##` section |
| `readme-sections` | every required section has a heading (level 2 to 4) containing its words, in any case, spaces and hyphens aside (`Quick-start`); the default list is the one both guidelines share: Features, Installation, Quick start, Documentation (`Further documentation` counts) |
| `changelog` | `CHANGELOG.md` exists |
| `example` | `example/` holds a `.dart` file |
| `doc` | `doc/` holds a `.md` file (user documentation) |
| `guidelines-index` | the package's guidelines folder, where it has one, contains `index.md`: `_agent_guidelines/`, else the old name `_copilot_guidelines/` (still read); the gap names the folder found |

**Per package:**

```text
  tom_ai/basics/tom_llm: missing: readme-sections: README.md has no "Documentation" section
  tom_ai/basics/tom_llm: missing: example: no example/ with a .dart file
  tom_ai/basics/tom_llm: 2 gap(s) in 7 checks
  tom_ai/basics/tom_build_kit: complete — 6 checks; excluded: example
```

Gaps fail the package only with `--strict` (buildkit exits 1). A configuration error always fails it.

**Configuration** — the workspace's list in `buildkit_master.yaml`, a package's exceptions in its `buildkit.yaml`; every
opt-out carries its reason:

```yaml
# buildkit_master.yaml (both keys optional; defaults: every check, the four sections above)
doccheck:
  checks: [readme, attribution, readme-sections, changelog, example, doc, guidelines-index]
  readme-sections: [Features, Installation, Quick start, Documentation]

# buildkit.yaml of a package
doccheck:
  skip: A test fixture, never published          # leave the package out: reported as skipped, no gaps
  exclude:                                         # or drop single checks
    example: A command-line tool; its usage is the README
  readme-sections: [Overview, Usage]              # this package's own list
```

An unknown check name, or a `skip` / `exclude` entry without a reason, is a configuration error: an opt-out that does
not parse never passes silently.

**Options:**

| Option | Description |
| --- | --- |
| `--strict` | Exit 1 when a package lacks a document or README section |

Run it by hand from the repository, or as a pipeline step (`buildkit :doccheck --strict`); it is never scheduled.

### Check Command

The `check` command runs the rules of the workspace tooling (tom_aibuild_base, `doc/check_runner.md`) over the workspace
folder: one item per rule and scope; the items of one project (or repository) run as one batch on its snapshot, the
batches spread over worker isolates (`--jobs`); workspace rules run once. `config.schemas-fresh` holds the committed
JSON schemas of the build files and of the model's JSON to what `:config-schemas` writes; the shared validations every
project gets are:

| Rule | Run class | What it checks | Settings (`checks: settings: <rule>:`) |
| --- | --- | --- | --- |
| `dart.analyze` | project | every Dart package analyses without an error or a warning: one `dart analyze` per package, its findings at their file and line; a package without `dart pub get` is `dart.analyze.not-resolved` | `infos: true` reports infos too |
| `dart.format` | project | the Dart files changed against HEAD are formatted (`dart format` would not change them); never a whole package, never writing; generated kinds left out | `exclude:` globs (default `**.g.dart`, `**.b.dart`, `**.freezed.dart`, `**.mocks.dart`, `**.gr.dart`, `**.reflection.dart`, `**.versioner.dart`) |
| `markdown.lint` | workspace | the Markdown files changed against HEAD pass markdownlint with the workspace folder's `.markdownlint-cli2.yaml`: one markdownlint-cli2 call per run | `version:` (`0.25.0`), `executable:` (workspace only) |
| `generated.fresh` | project | in a `d4rt` or `reflection` package the generated files are what the generator writes now, compared by content (`d4rtgen --dry-run`, `reflectiongenerator --check`, and the package's own `generators`, each run with a scratch folder for its outputs); nothing is written | `d4rtgen:`, `reflectiongenerator:`, `flutterRoot:` (workspace); `generators:` (project: `{script` or `command, outputs, workingDirectory}`) |
| `links.dead`, `links.absolute`, `links.guideline`, `links.reference`, `links.anchor` | repository | a repository's tracked Markdown: relative links that open nothing, links starting with `/`, links from outside a guidelines folder into one, bracketed code spans with no definition, and fragments no heading or id of the target defines | `exclude:` globs (default the test fixtures) |
| `dartdoc.references` | project | a Dart package's doc comments: `package:` URIs naming no library of a package in its resolution, bracketed private names that exist nowhere in their library; `doc-ref: ok — <reason>` exempts a block | — |
| `dartdoc.vanished-names` | repository | the doc comments of a repository's Dart packages: bracketed public names and past-framed backticked names that appear nowhere in the repository's code or the packages' dependencies | `ownPrefixes:` (default `[Tom]`) |
| `locks.tracked` | project | an application package (a tracked `bin/*.dart`, or a Flutter app) tracks its `pubspec.lock`; a library keeps it ignored | — |
| `docs.config-reference` | project | R-CFG: a Tom library package's configuration reference (`doc/configuration.md`) names every environment variable and setting key its code reads, and every variable it lists is read somewhere; an application once its settings name its reference | `reference:`, `roots:`, `envPrefixes:`, `keySources:`, `ignore:` (every level) |
| `docs.api-names` | project | R-API: the `Tom*` names and members a package's documents (and configured specifications) give exist in the workspace's code — also with type arguments or arguments, and a family by its prefix; with `members:` a member belongs to its type or a supertype, and a member table's rows to the types its lead-in and heading name; with `existence:` no existence table denies a declared type; vocabulary tables match a Dart enum or a JSON list; never cached | `documents:` (files, folders, a `*` in the last segment), `code:`, `ownPrefixes:`, `calls:`, `members:`, `existence:`, `history:`, `vocabularies:` (every level) |
| `docs.api-summary` | project | R-API: a package's `doc/api/` names its public API and nothing else (`:apisummary`'s check: `.missing`, `.stale`); with `modules:` the conventions of a reference organised by module — one summary per module, the index, full `Source:` lists, every type, function, enum and member named — repaired by `--fix` | `alsoFrom:` (packages re-exported and documented as the package's own), `modules:` (`{layer, topLevel?}`) (every level) |
| `docs.api-signatures` | project | R-API: every signature a summary quotes in a ```` ```dart ```` fence agrees with the analyzer's element model of the package — the member, `const` / `factory` / `static`, return and parameter types, kinds and defaults, a class header's modifiers; needs the package resolved (`dart pub get`) | — |
| `docs.overview-types` | project | R-API: a module document's Overview table names every public type the package exports from its module, and no `Tom` type the workspace lacks | `prefixes:` (every level) |
| `docs.class-inventory` | project | R-API: a marked region `<!-- class-inventory: <package>/<dir> extends <Base> -->` lists every class of the folder extending the base, nothing of its vocabulary that does not exist, and is closed | `documents:` (every level) |
| `docs.test-inventory` | project | R-API: a registered document lists exactly its folder's test files; a counting summary mirrors its kinds and the folder's total | `inventories:`, `counts:` (every level; off without them) |
| `docs.kinds` | project | R-API: a `Kind` column names each declaration's kind as Dart declares it (`abstract interface class`, `const String`, `function`), not a role word | `documents:`, `exclude:`, `repositories:` (every level) |
| `docs.module-dependencies` | project | R-API: a module document's `Dependency \| Kind \| Imported by \| For` table is the module's imports, both ways, with each row's importing files | `modules:` (`{root, document}`; every level; off without it) |
| `docs.dependencies` | project | R-API: a package document's Dependencies section names every entry of its pubspec's `dependencies` and `dev_dependencies` | `documents:` (every level; off without it) |
| `docs.dart-blocks` | project | R-API: every ` ```dart ` fence of a package's documents analyzed in a generated scratch package — it parses, its framework names resolve; fences marked `complete`, `intended` or `quote` held to their claim; never cached | `enabled:` (default false), `exclude:` (every level) |
| `docs.dart-samples` | project | R-API: a constructor call in a document's ` ```dart ` fence matches the declared constructor — positional or named, arity, a quoted signature's kind, `const` | `documents:` (every level) |
| `docs.error-keys` | project | R-API: every error key a package raises is named by a test; Error keys sections and module guides name exactly the keys their module raises | `documents:`, `modules:`, `alsoFrom:`, `testedBy:`, `untested:` (every level) |
| `docs.attributions` | project | R-API: prose naming a source file names only types that file declares | `documents:` (every level) |
| `docs.section-refs` | repository | a `§ n` reference names a document a reader can open and a section it has; a rule heading `## [file.md § n] …` of an instruction or guideline file names a file the guideline reader finds and a section it has; never cached | `namedDocuments:`, `standards:`, `exclude:`, `headingFiles:`, `workspaceFolder:`, `documentIndex:`, `crossRepository:` and more (workspace, repository) |
| `docs.source-paths` | repository | a `**Source:**` pointer names a path that exists; a `lib/src/<dir>/` claim names a directory that exists or a removal record names; never cached | `roots:`, `removalRecords:`, `directoryClaims:`, `exclude:` |
| `docs.line-citations` | project | a Dart comment, an SVG figure or a navigating document names a thing, not a line number (`file.ext:42`, `line 42`) | `enabled:` (default false), `guides:`, `documentNames:`, `docFolders:`, `exclude:`, `vocabulary:`, `extensions:` |
| `docs.toc` | repository | a table of contents lists every section of its level, nothing stale, in the document's order | `headings:`, `exclude:` |
| `files.svg-wellformed` | repository | every SVG is well-formed XML | `files:`, `exclude:` |
| `docs.readme-status` | project | a README's `## Status` states the pubspec's version and no test count | `enabled:` (default false), `readme:`, `heading:`, `testCount:`, `required:` |
| `pubspec.boilerplate` | project | no generator placeholder description and no `flutter create` / `dart create` tutorial commentary in the pubspec | `enabled:` (default false), `requireDescription:`, `placeholders:`, `commentary:` |
| `dartdoc.build` | project | `dart doc` builds without a warning or error and every link of the rendered prose lands in a package the writer depends on; never cached | `enabled:` (default false), `links:`, `allow:` |
| `generated.analyze` | project | the generated files the analysis options exclude (`*.reflection.dart`, `*.reflection_segment.dart`) are analyzed by name, a name that no longer resolves reported | `files:`, `severities:` |
| `dart.compiles` | project | `dart analyze` of `lib` and `test` reports no error, the verdict agreeing with what was read; never cached | `enabled:` (default false), `paths:`, `dart:` |
| `dart.shipped-imports` | project | a published package's shipped files (tracked, not `.pubignore`d) import nothing outside the package | `exclude:` |
| `dart.downstream` | workspace | the configured consumers of the workspace resolve and analyze against it as it is; never cached | `consumers:`, `pubGet:`, `infos:`, `generated:` (workspace) |
| `docs.figures` | repository | R-FIG: the number after a `<!-- figure: <query> -->` marker in a tracked document is the count of the query's items (`files`, `dirs`, `matches`, `captures`, `distinct`, `todos`, `rows`, `among`, `sum`); never cached | `exclude:` |
| `docs.index` | repository | R-IDX: the region between `<!-- index: <query> -->` and `<!-- /index -->` lists the query's items, no more, no fewer (`column`, `multiset`, `words`, `contains`); never cached | `exclude:` |
| `docs.prerequisites` | repository | R-PRE: an instruction that sets a secret-named variable names one a `prerequisites.yaml` offers; configured instruction rules say what must stand around it | `instructions:`, `exclude:` |
| `docs.as-is` | project | a package's shipped text (`lib/`, `doc/`, `README.md`) names no work item (quest todo ids, ALL-CAPS and hyphenated plan ids, `Todo 9`) and narrates no history (`used to`, `as before`, `formerly`); packages of `code` and `workspace` repositories | `roots:`, `exclude:`, `knownStems:`, `knownCaps:`, `extraStems:`, `extraCaps:` (every level) |
| `docs.no-ai-citations` | project | a package's shipped text cites no `_ai` path and no quest document by name; never cached, `cannot-run` without the quest tree | `roots:`, `exclude:`, `aiFolders:`, `runtimePaths:`, `runtimeNames:` (every level) |
| `project.id` | project | the project has a `project_id` of 2 to 8 upper-case letters and digits starting with a letter, and its custom natures follow their pattern | — |
| `project.id-unique` | workspace | no `project_id` and no project name is used twice, and no `project_id` is a quest's issue key; never cached | — |
| `forks.pins` | workspace | the fork entries of `repos.yaml` (`upstream:`, `license:`, `package:`, `consumers:` — `<pubspec>@<ref>` a git pin, `<pubspec>` its package) and the tracked pubspecs agree both ways; never cached | — |
| `forks.names` | workspace | GitHub answers each fork's recorded name with itself (a rename leaves only a redirect); `cannot-run` when GitHub cannot be reached | — |
| `buildfile.schema`, `buildfile.master-schema` | project, workspace | `buildkit.yaml` / `buildkit_master.yaml` name their schema on the first line and validate against it; a project's item also judges the `buildkit.yaml` of the projects nested in its folder (an `example/`, a sub-package), which the traversal never visits | `exclude:` (master files; nested build files a fixture wrong on purpose, by default none) |
| `tests.clone-root` | project | a build-tool test takes the workspace clone, never the live tree (`live-root: ok -- <reason>` lifts a line) | `packages:`, `exclude:` |
| `retired.build-references` | repository | no tracked file names or is a build file or tool of the retired stack; never cached | `include:`, `exclude:` (every level) |
| `versions.stamp` | project | a `lib/**/version.versioner.dart` states the pubspec's version | — |
| `quests.records`, `quests.short-descriptions` | repository (`_ai`) | archived todos have their progress and documentation-update entries; every active quest has its short description with its repositories line | `quests:`, `since:` |
| `todos.model-schema` | project (`tom_todo_model`) | the todo model and the workspace todo schema agree, the published copies are the schema; never cached | `package:`, `schema:`, `publishedCopies:` |
| `todos.blocks` | repository (`_ai`) | warnings: a blocked todo whose conditions are met, a met blocker entry left, an unknown blocker, an unreadable condition, an `on_done` target gone; reads pub.dev | — |
| `docs.runner-output` | project | no runner output (run folders, `metrics.txt`, `*.result.json`, captured logs, testkit runs and baselines, generated HTML) is tracked under a package's `doc/`; never cached | — |
| `docs.docspecs` | repository | a tracked document declaring a DocSpecs schema validates against it (the SOM runtime's validator); schemas from the `.tom/docspecs-schema/` folders up the tree and `schemaFolders:`; never cached | `schemaFolders:`, `exclude:` |
| `files.json-schema` | repository | a tracked JSON or YAML file that names a JSON Schema (the yaml-language-server line, a top-level `$schema`) validates against it; a schema document against its dialect's meta-schema; schemas relative to the file or by URI from the bundled meta-schemas and `schemaFolders:`, never fetched; build files, quest records, todo files and test fixtures excluded; never cached | `schemaFolders:`, `exclude:` |
| `docs.table-paths` | workspace | every path a configured table column names exists (a tool table's source folders); never cached | `tables:` |
| `files.machine-paths` | repository | no tracked text file names an absolute path of one fleet machine (the configured home roots); never cached | `patterns:`, `exclude:` |
| `files.tracked-generated` | repository | no tracked test log (`testlog/`, `testlogs/`) and no platform file Flutter generates (the plugin registrants of `.tom/build_artefacts.yaml`, `ephemeral/`, `Generated.xcconfig`, `flutter_export_environment.sh`) in our own repositories; forks are not walked; never cached | `exclude:` |
| `code.forbidden-patterns` | project | a configured code shape is used only by its owners (the workspace's: a hand-rolled undo/redo stack outside `tom_undo`); comments and strings are not code; never cached | `patterns:` |
| `code.analyzer-excludes` | project | an analyzer exclusion that hides a file of the package's own `lib/` says what it hides (`# hides:`) | — |
| `code.generator-skew` | workspace | warnings: a bridge consumer resolving an older bridge generator than the newest any of them resolves; never cached | `mixedWriters:` |
| `locks.current` | project | no hosted `tom_*` resolution of an application's tracked lock is behind the newest pub.dev version its constraint allows (read once per run, kept for an hour, read again when a lock resolves a version the kept answer lacks); offline the item is `skip`, `cannot-run` | — |
| `locks.sdk` | project | an application's SDK minimum in `pubspec.yaml` is not below what its tracked lock needs (its `sdks:`); fixed by raising the constraint to the lock's range | — |

markdownlint-cli2 is installed once per host at the pinned version beside the binaries,
`tom_binaries/npm/markdownlint-cli2-<version>/` (the parent folder of `TOM_BINARY_PATH`; npm installs it on the first
run that lints a changed Markdown file); without `TOM_BINARY_PATH` it runs as `npx --yes markdownlint-cli2@<version>`.
A run reads the changed files once (git: modified, staged or untracked, in the repositories of the workspace folder;
unmanaged and tool-owned clones left out), and the cache key of a changed-files rule covers exactly those files.

**Syntax:**

```bash
bk :check                                  # every rule over the workspace folder
bk -p tom_core_kernel :check --rule config  # one project, one group of rules
bk :check --rule docs.as-is,project       # several rules or groups (repeated or comma-separated)
bk :check --path tom_ai/core --no-cache    # the projects of a path, every item run again
bk :check --changed                        # the same items, the report narrowed to the change
bk :check --scope _ai                      # from the Tom root: the AI state's rules only
bk :check --scope _ai --staged             # the commit being made in _ai (the pre-commit hook)
bk :check --scope _ai --rule ai.claims --rule ai.dispatch --fix   # the _ai guard's two repairs, then what is left
bk :check --json                           # the run's record as JSON
bk :check --timings                        # the parts, each batch and the slowest items
```

**What it keeps and reads:**

- Every verdict is cached, failing ones with their findings, keyed by the rule and its version, the tool and SDK
  versions, the settings and every declared input's content (`.dart_tool/buildkit/check-cache/` of the workspace
  folder). A rule that reads the network or the clock is never cached.
- Settings, severities, rules switched off and exceptions come from the `checks:` sections of `buildkit_master.yaml`
  (with its repository `scopes:`) and `buildkit.yaml`; a value set at a level the rule does not allow is a
  `checks.not-allowed` finding.
- An excepted finding is reported as such and does not fail its item. An exception matching nothing is
  `checks.stale-exception`; one past its `until` date or whose todo is completed is `checks.expired-exception`. An
  exception in a `buildkit.yaml` covers only its project.
- `--changed` runs the same items, served from the cache, and reports the findings in files changed against HEAD and
  the findings that are new against the last stored run.
- `--repo <path>` and `--path <path>` are relative to the folder buildkit runs in. `--repo` keeps one repository: its
  projects and its item of each repository rule (`--rule dartdoc.vanished-names --repo tom_ai/d4rt` runs the d4rt
  item); `--path` keeps the projects at, below or above the path and the repositories holding them. A `--repo` that is
  no repository of the workspace, a `--path` that does not exist, and a selection that matches no item of the selected
  rules are refused (exit 2): a narrowed run that checked nothing never reports a pass.
- `--scope <path>` keeps the items whose scope is at or below the path: relative to the folder buildkit runs in when it
  names a path there (its links resolved), else relative to the Tom root. `--scope _ai` from the root runs the rules of
  the AI state's repository and nothing else, the workspace rules included. A `--scope` that matches no item is refused
  (exit 2).
- A `--rule` name that is no rule and no group of the run (built-in, D4rt, `checks: tools:`) is refused before anything
  runs (exit 2), naming the nearest known rules; so is a name whose rules run only with `--staged`, or only without it.
  A name whose items are all switched off (`checks: off:`, an opt-in rule not switched on, a false condition) gets a
  note with the reasons; when no selected item ran at all, the run exits 2: a check that selected nothing, or ran
  nothing, never reports a pass.
- `--staged` judges the commit being made, as a pre-commit hook does: only the rules that judge a commit run (they
  declare it: `StagedUse.judge` or `.only`; the `_ai` commit guard and commit scope), they read the git index against
  HEAD, and nothing is served from or written to the cache. The `_ai` hook runs `buildkit :check --scope _ai --staged`.
- `--fix` applies the repairs of the selected rules that declare one (`CheckRule.fix`) before they are checked, and
  then reports what is left: `repaired: <file>` for every file a repair wrote, `left for a human: <note>` for every
  case it declined, and `fix: <n> file(s) repaired   <m> note(s) left for a human` (on stderr with `--json`). Only on
  request, never in a hook: `--fix` with `--staged` is a usage error (exit 2). The `_ai` guard's two repairs are rules'
  repairs: `ai.claims` writes each `ACTIVE SET` header's recomputable values back, `ai.dispatch` sets each abandoned
  `in-progress` mark back to `not-started`.
- Written-off links are exceptions with a reason, e.g. `checks: exceptions: [{rule: links.dead, path: _restructuring/**,
  count: 7, reason: "..."}]` in `buildkit_master.yaml`: a `count` holds the area exactly.
- Every setting example: `checks: settings: dart.analyze: {infos: true}` in `buildkit_master.yaml` (any level the rule
  allows: workspace, a repository's `scopes:` entry, a project's `buildkit.yaml`); `checks: off: {dart.format: "the
  reason"}` switches a rule off.
- The run's record (the one result format) is stored in `testlog/results/` like every buildkit run's; `:stats` reads it.
- Rules written as D4rt scripts (`checks: scripts:`) and conditions (`checks: when:`) run on the embedded interpreter; see
  [D4rt Rules, Conditions and Steps](#d4rt-rules-conditions-and-steps). `--d4rt-jobs <n>` limits how many workers run D4rt
  batches (default: every worker; compiled, an interpreter warms in a few milliseconds).
- A project's own program can be a rule: `checks: tools: {<rule id>: {tool: <name>, args: [--check], title: ...}}`
  runs the program of the project's `tools:` section compiled (as `:tool` runs it) in its project folder; exit 0 passes,
  another exit is the finding `<rule>.failed` with the program's last line and the command that repeats it. In
  `buildkit.yaml` it is a project rule, in a `scopes:` entry of `buildkit_master.yaml` a repository rule and at its top
  a workspace rule, where `project:` names the project declaring the program; `inputs:` (globs of the scope) key its
  verdict in the cache (tom_aibuild_base `doc/project_tools.md`, *Programs as checks*).

### D4rt Rules, Conditions and Steps

buildkit embeds the D4rt interpreter with the DCli bridges and the scripting facade of tom_aibuild_base
(`doc/d4rt.md` there). It starts the first time a script or a condition runs; a run without one pays nothing. Two levels:

- **Conditions** (eval callbacks): one Dart expression with `project`, `env`, `tool(name)`, `exists(path)` and
  `succeeds(command, args)` in scope. `checks: when: {<rule id>: <expression>}` at any level (the deepest wins) skips the
  rule where the expression is false.
- **Scripts:** a rule script `void check(CheckContext c)` under a project's `tool/checks/`, declared under
  `checks: scripts:` with its title and inputs (in `buildkit.yaml` a rule of the project, in a `scopes:` entry of
  `buildkit_master.yaml` of that repository); a step script `Future<void> step(StepContext c)` run by a pipeline command
  `d4rt <script> [args...]`. A script imports only `package:tom_aibuild_base/scripting.dart`, DCli, path and `dart:`
  libraries.

```yaml
# buildkit_master.yaml
scopes:
  - scope: tom_ai/core
    checks:
      scripts:
        tom-core.tooling-table:
          script: tool/checks/tooling_table.dart
          title: The README's tooling table names every tool/*.py, and every gate has prose
          inputs: [README.md, "tool/*.py"]
pipelines:
  stamp:
    core:
      - commands:
          - d4rt tool/steps/stamp.dart --fast
```

**Guards.**

- A condition has one second; one that takes longer is an error of its configuration file. One that never returns is
  ended after 10 s: buildkit exits 70 naming it.
- A rule script is read-only: calling a DCli operation that writes files or runs a process (`touch`, `copy`, `delete`,
  `run`, `'cmd'.run`, `'f'.write(...)`, `FileSync`, ...) fails with the call named, and its `dart:io` may only read; a
  step script and a `:dcli` script may write.
- A rule script still running at its item's timeout (900 s) is stopped and reported `timed-out`, like any item.
- `CheckContext.markdown(path)` gives a rule a document's headings, links and fenced code blocks, parsed once per batch.
- A script written for a newer buildkit says so in a comment line, `// requires: buildkit >= 1.70.0`: an older buildkit
  refuses it with `needs buildkit >= 1.70.0 (this is buildkit 1.69.1)`. A facade member an older buildkit lacks reads
  `needs a newer buildkit than 1.69.1: ...` instead of a missing-member error.

Measured on mbp (2026-12-22, quiet, compiled): the pilot `tom-core.tooling-table` runs in about 10 ms cold and 5.5 ms
warm (native Dart 4.4 ms, the Python script it ports 30 ms as a process). Each worker isolate keeps its interpreter for
the run and warms it at its first D4rt item in about 2 ms; three D4rt project rules over 385 projects run their batches
in about 1.2 s with 4 or 8 D4rt workers against 2.0 s with one.

### Locks Command

The `locks` command keeps the application locks to the lock policy, on the same lock library as the rules
`locks.tracked` and `locks.current` (tom_aibuild_base): application packages (a tracked `bin/*.dart`, or a Flutter app
with a tracked `lib/main.dart`) track their `pubspec.lock`, libraries keep it ignored, and a tracked lock is not behind
the newest pub.dev version of a `tom_*` package that its constraint allows. It walks the Tom root and its cloned
repositories of kind code, fork and workspace (not the forks under `tom_ai/xternal`); `--path <folder>` narrows every
mode to the packages at or below a folder (relative to the current folder, else to the Tom root).

| Mode | What it does |
| --- | --- |
| `--check` (default) | FAIL for an application whose lock is ignored or not tracked; STALE for each hosted `tom_*` resolution behind pub.dev, HELD for one whose newer versions need something the lock does not resolve, or whose newer releases its package's own constraint excludes (`needs its constraint raised`: a decision) (no failure); STALE also for a package a tracked application lock takes by path at a version its pubspec no longer declares (`(path; repair: buildkit :locks --upgrade --path <package>, or pub get there)`, judged without pub.dev), since `pub get --enforce-lockfile` refuses that lock. `--all` judges every lock below the walk. Offline: NOT MEASURED, exit 2 |
| `--apply` | write the anchored `!/pubspec.lock` re-include into each application's `.gitignore`; commits nothing |
| `--enforce`, `--refresh` | `pub get --enforce-lockfile` in each application with a tracked lock; `--refresh` runs `pub get` (never an upgrade) where it fails and names the lock it rewrote |
| `--upgrade-for <package path>` | before a todo's checks: `pub upgrade` (never `--major-versions`) in the package and every application depending on it, then `LOCK <repository> TAB <lock>` per tracked lock it changed, for the todo's commit |
| `--consumers-of <package>` | after a release: `pub upgrade --unlock-transitive <package>` in every package whose lock resolves an older hosted version (target `--target-version`, else pub.dev's latest); `upgraded`, `held` (tried twice) or `failed`; it drops the pub cache's version listing `<cache>/hosted/pub.dev/.cache/<name>-versions.json` first (not with `--dry-run`) and prints LOCK lines for the upgraded tracked locks; `--test` runs testkit in each upgraded package; a consumer held by its own constraint on the package (`^0.9.0` against 0.10.1, `^1.4.0` against 2.0.0) is raised: the constraint rewritten to `^<version>` (format kept), `pub upgrade --unlock-transitive <package>`, `dart\|flutter analyze --no-fatal-warnings`; kept when analyze reports no error (`raised`, `RAISED <repository> TAB <pubspec>`, `needs release` for a published consumer), else put back and held with the first error; `--no-raise` leaves it held; a lock that takes the package by path at a version its pubspec no longer declares gets `pub get` (`refreshed`, its LOCK line too), except in a test, example or template folder, a `zom_` fixture or a fork (a frozen fixture); `:publish` runs it after each upload |
| `--upgrade` | the repair of a stale lock: `pub upgrade --unlock-transitive <the stale tom_* packages>` in every lock with one, never a plain `pub upgrade` (no third-party package moves); then the packages reaching a moved one by `path:`, with the moved names they lock; HELD for a resolution that cannot move; LOCK lines for tracked locks; the summary `locks: <n> moved, <m> held`. A lock with a path entry its path package's pubspec no longer declares gets `pub get` and lists `<name> <old> -> <new> (path)`. `--libraries-only` moves only the ignored (library) locks and leaves the tracked ones as committed (counted); a library lock HELD by a resolution of its own lock (not by the package's own constraint) then gets a plain `pub upgrade` and is assessed again |
| `--commit-dirty` | commit each modified tracked application lock whose `pub get --enforce-lockfile` passes, by path, as `Locks: refresh (<host>)` (`--host`); LOCKCOMMIT / LOCKFAIL lines |

`--dry-run` lists what a writing mode would do and runs nothing. Exit codes: 0 nothing to report, 1 a problem, a stale
lock, a held or failed upgrade, 2 not measured or a usage error.

```bash
bk :locks                                              # tracked and current, every application
bk :locks --check --all --path tom_ai/d4rt             # every lock of a repository
bk :locks --upgrade-for tom_ai/basics/tom_build_base   # the lock step of a todo
bk :locks --consumers-of tom_build_base --dry-run      # after a release
bk :locks --upgrade --libraries-only                   # this host's library locks (the pulls run it)
```

#### After a release, on every host

A library's `pubspec.lock` is ignored by git, so every host holds its own, and a release reaches only the locks of the
host it is published from: `:publish` moves them there (`--consumers-of`, tracked and ignored alike, and the tracked
ones are committed and pushed with the release). Every other host's library locks follow in its pull:
`tom_pull_code` (on each peer of a `tom_full_pull_code`) and then `tom_full_pull_code` on its driver run
`buildkit :locks --upgrade --libraries-only` in the root once the repositories are pulled. Only the ignored locks
move; the tracked application locks are the committed ones the pull brought. A library lock the targeted upgrade
cannot move because of a resolution in its own lock — a locked `test` that keeps analyzer below what the `tom_*`
release needs, a direct dependency `--unlock-transitive` does not free — gets a plain `pub upgrade` (never
`--major-versions`): an ignored lock is never committed, and a plain upgrade gives it what a fresh clone's `pub get`
gives. The lock is assessed again and reported `upgraded … (…; plain pub upgrade)`, or HELD with what still cannot
move. A resolution held by the package's own constraint cannot move either way and stays HELD. A lock that cannot move, pub.dev out of
reach or a buildkit older than 1.116.0 is a warning of the pull, never its failure. The rule `locks.current` with
`--all` (`bk :locks --check --all`) shows what is still behind on a host.

### Publish Command

The `publish` command takes the selected Dart packages to pub.dev from a staged copy, in build order (a dependency
before its consumers, and a selected hosted dev dependency before the package whose `pub publish --dry-run`
resolves it; a cycle through a dev dependency gives way to the dependencies); the first package that fails before its upload stops the run, since its consumers would resolve the version that
did not go out. A package with `publish_to: none` is left out. Per package:

1. A package already on pub.dev at its version is passed (`--dry-run` stages and checks it all the same). pub.dev
   takes at most 12 versions of a package per rolling 24 hours: when it has 12 in the last day, the wait until the oldest is a day old is computed before anything is
   staged, and waited out (`--dry-run` only says it).
2. Its reflection segment must be current and committed (`reflectiongenerator --check --segment-only`; a published
   segment is used from the pub cache, where nothing regenerates it).
3. The stage `ztmp/publish_stage/<name>/` of the workspace folder: the package's files as committed (HEAD), path
   dependencies as `^<version>`, path and git dev dependencies left out (and `test/` with them unless every dev
   dependency is hosted), `publish_to`, `dependency_overrides`, `pubspec_overrides.yaml` and `pubspec.lock` left out, a
   CHANGELOG over pub.dev's 256 KB limit cut to its newest sections. A version bump that is not committed is refused.
4. `pub publish --dry-run` on the stage: no error, and no warning but those the package accepts on purpose in its
   `buildkit.yaml` (`publish: accepted-warnings:`, each with `contains` and `reason`; a stale acceptance is reported).
   A dependency published a moment ago that does not resolve yet is waited for (every 30 s, five minutes).
5. The dependents check: every published package depending on it (pub.dev's `dependency*:` search), the newest version
   of each of its minor lines, compiled against the stage in a probe under `ztmp/dependents_check/`. An error only the
   candidate brings (BREAKS) refuses the release; NOT ADMITTED (no constraint accepts it), NOT USED and BROKEN BEFORE
   do not. `--jobs` probes that many at once (default 4), `--newest-only` only the newest line of each dependent.
   Each probe folder is removed once its verdict is recorded; a BREAKS, BROKEN BEFORE, ERROR or NOT ADMITTED probe
   leaves only `ztmp/dependents_check/<name>/logs/<dependent>-<version>.log` (the commands and their output, never the
   compiled `probe.dill`), and a run without such a probe leaves no folder. The next run of the check removes what an
   aborted run left: the candidate's own folder, and other candidates' folders untouched for six hours.
6. The upload, waited out on pub.dev's rate limit; then until pub.dev's API lists the version, so the next package's
   dry run resolves it.
7. The consumers' locks: `:locks --consumers-of <name> --target-version <version>` over the Tom root (the folder
   holding `.tom/tom_root.yaml`): the pub cache's version listing of the package is dropped, every lock that resolves
   an older hosted version moves onto the release, and `LOCK <repository> TAB <lock>` names each tracked lock it
   changed, to commit by path once `dart analyze` passes. A consumer held by its own constraint (on 0.x every minor is
   breaking, so `^0.9.0` excludes 0.10.x; on 1.x every major) is raised to `^<version>`, `pub upgrade`d and analyzed,
   and kept when analyze reports no error: `RAISED <repository> TAB <pubspec>` names the pubspec to commit with its
   lock (`needs release` when that consumer is itself published); one whose analyze fails is put back and stays held.
   `--no-raise` leaves held consumers as they are. A lock that takes the package by path (a path dependency or a
   `pubspec_overrides.yaml`) at the version it had gets `pub get` (`refreshed`), with its LOCK line too, so
   `pub get --enforce-lockfile` keeps passing; a test, example or template folder, a `zom_` fixture and a fork are left
   as they are. A held or failed consumer fails the package (exit 1; file it in its quest), but the release is out and
   the run goes on with the next package.

`--dry-run` stops after step 5; a package already on pub.dev moves no consumers. Exit codes: 0 every package
published, passed or left out; 1 a package failed or was refused (nothing after it was published), or a consumer of a
published package was held or failed.

`--scan` only reads: NOT-ON-PUB, AHEAD (the local version is not on pub.dev), DRIFT (it is, but `lib/`, `bin/` or the
dependency names differ from its archive; generated `*.reflection.dart` and `*.g.dart` left out), SAME, INTERNAL. It
reads the working tree, so uncommitted edits count as drift. It walks the selection's navigation: a folder the
workspace's navigation excludes (in the agent container `tom_ai/ai_build` and `tom_ai/xternal`) is scanned by running
it inside that folder.

`--verify` runs each package's own tests from its archive on pub.dev, against dependencies resolved from pub.dev, in
`ztmp/published_tests/`: a test that builds its paths from the workspace, or reads fixtures git does not track, fails
there. A package that is not SAME is refused (`--allow-drift` runs it anyway); NONE is a package that ships no tests
by design (no `test/`, a `.pubignore` keeping `test/` out, or dev dependencies that are not all hosted). `--preflight`
runs each package's own tests on the local tree instead, before a publish. `--strict` fails a skipped package.
Only the newest run is kept: copies of an earlier run made beside it (`ztmp/published_tests_<yyyymmdd>_<hhmmss>`)
are removed when a run starts once they are an hour old, and `--scan` keeps one archive per package in
`ztmp/publish_scan/` (the folder of the version it reads).

```bash
bk -p tom_build_base :publish --dry-run                 # everything but the upload
bk -p tom_build_base,tom_aibuild_base :publish          # in build order, the first failure stops it
bk -s tom_ai/basics -r :publish --scan                  # which packages differ from pub.dev
bk -p tom_som_dart_runtime :publish --verify --strict   # the published tests, as a consumer runs them
```

### Doc-index, Licenses and Doctor Commands

**`doc-index`** writes the package section of the workspace folder's `_doc/README.md`, between
`<!-- package-index:start -->` and `<!-- package-index:end -->`, from the package tree: the Dart and Flutter packages
under `tom_ai/` that `buildkit :projects --all` lists, samples, fixtures, templates, examples and test packages left
out, one table per group (its folder under `tom_ai/`) with each package's README, its `doc/` folder (when git tracks a
file in it) and whether it is published. `--check` writes nothing and exits 1 when the section is stale; exit 2 when
the file has no markers.

**`licenses`** reads every repository of the tree (the root and every cloned code, fork and workspace entry of the
`repos.yaml` files): the licence files classified by their text, the packages (tracked `pubspec.yaml` and
`package.json` outside test, example and fixture folders) each covered by the nearest licence file in its folder or
above, `package.json`'s `license` field, and the repository's GitHub visibility (`gh api`, unless `--offline`). The
findings: GPL (a GPL, LGPL or AGPL licence anywhere), MISSING (a package of a public repository without a licence; a
public repository with no package and no licence), MISMATCH (a manifest field naming another licence than the file),
UNKNOWN (a text it does not know), NOT_MEASURED (no licence and an unknown visibility). Forks and code below
`xternal/`, `vendor/`, `vendored/` or `third_party/` are checked for copyleft only. `--write <file.md>` writes the
overview; `--strict` exits 1 on a finding; exit 2 when not measured.

**`doctor`** checks the pub cache (`PUB_CACHE`, else `~/.pub-cache`) for package folders that are empty or have no
`pubspec.yaml`, and every `.dart_tool/package_config.json` under the workspace folder (or `--path`) for package roots
that are gone or have no `pubspec.yaml`: damage that otherwise reads as a defect elsewhere. It reports and never
repairs (`dart pub get` in the package named, a folder without a pubspec deleted first; `dart pub cache repair`);
`--summary` counts the missing roots instead of listing them. Exit 1 on damage, 2 when there is no cache to check.

```bash
bk :doc-index --check
bk :licenses --write ztmp/licences.md
bk :doctor --summary
```

### Diskcare Command

**`diskcare`** keeps a machine's disk from filling up; it is meant to run once a day (on mbp a timed prompt of the
extension starts it). It walks the Tom root above the current folder.

- **Measures** every `ztmp`, the `build`, `.dart_tool` and Rust `target` folders, the Go build cache, Docker (images,
  build cache, volumes, `Docker.raw`), the `.git` of every `tom_binaries`, `~/Backups/bigbeast` and the free space.
  Each day is kept in `~/.tom/diskcare/history.json` (90 days) and compared with the day before.
- **Deletes**, only what no process holds (one `lsof` snapshot, taken again just before deleting) and git does not
  track:

  | Rule | What goes |
  | --- | --- |
  | `publish-scratch` | `ztmp/dependents_check/*` and `published_tests_<date>` copies in the root's ztmp, untouched for a day |
  | `ztmp` | the top-level entries of every ztmp by the ztmp rule: tracked, held, naming an open todo, named by a tracked file or an open todo: kept; tool-named and untouched for 24 hours, or named by the rule (`<quest>_<yymmdd>_...`, `<yymmdd>_...`, a closed todo) and older than 3 days: deleted; anything else: listed for you |
  | `rust-target` | a Rust `target/` (beside a `Cargo.toml`, or a `.cargo/config.toml` `target-dir`) above 10 GB, when no `cargo` or `rustc` runs |
  | `go-cache` | the Go build cache above 10 GB, with `go clean -cache`, when no go command runs |
  | `project-build` | `build/` and `.dart_tool/` of a Dart project whose sources (any file outside its build output) did not change for 2 days |
  | `docker-image` | images no container (running or stopped) used for 7 days, by name and tag, an untagged build leftover by id; never `docker image prune`, never `-f`, never an image pulled by digest. The command records the images containers use each day |
  | `docker-build-cache` | build cache older than 7 days (`docker builder prune --filter until=168h`) |

- **Reports** the free space, what grew most since the day before, what it deleted and what needs you (growth the
  measured places do not explain, Docker volumes or backups growing, ztmp entries it cannot judge), as text or with
  `--json`. Below 100 GB free it posts one Needs-attention warning a day.

It never deletes source code, uncommitted or unpushed work, backups, Docker volumes or containers, the Trash,
`/Library`, `~/.omlx`, or anything not on its list. `--dry-run` deletes nothing and records nothing. Exit 1 when a
deletion failed.

```bash
bk :diskcare --dry-run   # what it would delete
bk :diskcare --json      # the run, reported for the extension
```

### Stats Command

Every buildkit command and pipeline run writes a record in the build tools' one result format (tom_build_base
`doc/run_records.md`): the run (command, arguments, host, versions, start and end, the timed parts — startup phases,
each command, each pipeline step — and the 1-minute load at start and end where it is cheap to read) and its items (one
per project a command visited, with its status and duration). Records go into `testlog/results/` of the project, and of
the workspace folder for a run over several projects; the last 20 runs of each place are kept. `TOM_NO_RUN_RECORD=1`
turns recording off. Scripts that stay in Python or the shell write the same record with `_bin/tom_run_record.py`.

The `stats` command summarises the records of the workspace folder and every project, each run once.

**Syntax:**

```bash
bk :stats                              # the last 30 days: slowest and most frequent commands, slowest parts, trend
bk :stats --days 7 --command compiler  # one command, one week
bk :stats --json                       # the same as one JSON document
bk :stats --last -v                    # the latest run here as the run report, every item listed
bk :stats --scripts                    # the scripts of the run statistics: runs, last run, last and average duration
bk :stats --scripts --json             # the same as one JSON document
```

The trend is each command's median duration per week of the window, oldest first. `--scripts` lists the run
statistics instead (see *Script Command*): those of the workspace folder and, when it is another folder, of the Tom
root, the most recent run first.

### Script Command

buildkit counts what it runs, so it can tell how often each script runs and which never do. The counts are the run
statistics, one file per workspace folder and at the Tom root, `testlog/results/script-stats.json` (never pushed out,
`testlog/` is never tracked): per script `runs`, `lastRun`, `lastDuration`, `averageDuration`, and `code: wrapped` for
a script started through `:script` (tom_aibuild_base `doc/script_stats.md`). A run counts in the file of the workspace
folder holding the folder it runs in:

- a pipeline as `pipeline:<name>` and each of its steps as `pipeline:<name>/<step>`;
- a project program (`:tool <name>`) as `tool:<name>`, each generator `:regenerate` runs as `generator:<project>`;
- each check rule `:check` runs as `rule:<id>` (not one taken from the verdict cache), each `:dcli` script under its
  path;
- with the global `--count-as <script id>` the whole run for that script instead (what a hook's or skill's wrapper
  passes, so the call counts for it).

The counts are written with the run record; `TOM_NO_RUN_RECORD=1` turns both off (`:script` still counts).

The `script` command runs a script that is not yet Dart with the interpreter its shebang line names
(`#!/usr/bin/env python3`), else its extension (`.py`, `.sh`, `.bash`, `.dart`, `.js`, `.mjs`, `.cjs`, `.ts`, `.rb`,
`.pl`, `.ps1`), in the current folder, passing stdin, stdout, stderr and the exit code through, and counts the run
under the script's path with the code `wrapped`: it runs through buildkit but is still not integrated. Options for the
script go after `--`. Exit 2: no path, no such file, or no interpreter known for it.

**Syntax:**

```bash
bk :script _bin/tom_run_record.py                          # run it, count it
bk :script .claude/skills/_lib/dirty_work.py -- covered --scan x.tsv
bk --count-as .claude/hooks/pre-commit :check --staged     # a hook's call counts for the hook
```

### Config-schemas Command

The `config-schemas` command writes the JSON schemas of the build files, `buildkit_master.schema.json` and
`buildkit.schema.json`, and of the model's JSON (`buildkit :model --json`), `buildkit_model.schema.json`, into the Tom
root's `.tom/json-schema/buildkit/` from their Dart declarations in tom_aibuild_base. The declarations are the source
of the types: change one there, run the command and commit the files. A file already current is not written again.

**Syntax:**

```bash
bk :config-schemas                # write the schemas under the Tom root above the current folder
bk :config-schemas --check        # write nothing; exit 1 when a schema file is not current
bk :config-schemas --out <folder> # write into another folder
```

### Model and Config-edit Commands

The Buildkit Editor (the VS Code extension) reads the workspace model and edits the build files through these
commands, as it calls `:projects`. They work from the workspace folder at or above the current folder.

- `model` prints a summary of the workspace model; with `--json` the model as one JSON document whose schema is
  `buildkit_model.schema.json` (written by `:config-schemas`): the Tom root, workspace folders, repositories, projects
  with their effective navigation and rule settings (each as value, origin and file), every `buildkit_master.yaml` and
  `buildkit.yaml` with its content, the rules of `:check`, the quests, and the discovery and configuration problems.
  stdout holds only the JSON; discovery's messages go to stderr. The keys: tom_aibuild_base `doc/model_json.md`.
- `config-set <file> <pointer> <value>` sets a value, creating the mappings on the way (and a missing file).
- `config-add <file> <pointer> <value>` appends an entry to a list, in the list's own layout.
- `config-remove <file> <pointer> [<value>]` removes a key or a list item by its index; with a value, every item of
  the list equal to it.

`<file>` is a `buildkit_master.yaml` or `buildkit.yaml`, relative to the current folder or absolute. `<pointer>` is a
JSON Pointer (`/checks/off/docs.as-is`; `~1` for `/`; a list item by its index, `-` after the last). `<value>` is YAML
(`true`, `3`, `[a, b]`, JSON); `--string` takes it as a string, `--value <yaml>` gives one that starts with `-`. The
file's comments, key order and layout stay. An edit that brings in a violation of the file's schema is refused and
writes nothing (exit 2, the violations listed); `--force` writes it anyway. `--dry-run` prints the text it would write;
`--json` prints the result (`ok`, `file`, `kind`, `op`, `path`, `changed`, `written`, `refused`, `violations`).

**Syntax:**

```bash
bk :model --json                                                     # the model as JSON
bk :config-set buildkit.yaml /checks/severity/links.dead warning     # set a value
bk :config-add buildkit_master.yaml /navigation/exclude "gen/**"     # append a list entry
bk :config-remove buildkit.yaml /natures tom-server                  # remove list entries by value
bk :config-set buildkit.yaml /description "1.0" --string --json      # a string, the result as JSON
```

### Tool Command

A project declares its own Dart programs (generators, checks, test programs) in the `tools:` section of its
`buildkit.yaml`; `tool` runs one. Nothing goes into `buildkit_master.yaml` and nothing onto the PATH: the program is
compiled AOT on first use into the workspace folder's `.dart_tool/buildkit/tools/<project id>/<name>/` and compiled again
when its sources (its package's and its path dependencies' `lib/`, `bin/`, `tool/`), its `pubspec.yaml` or its
`pubspec.lock` change (tom_aibuild_base `doc/project_tools.md`).

```yaml
# buildkit.yaml
tools:
  gen-tables:
    entry: tool/gen_tables.dart
    description: Writes the lookup tables from the CSV sources.
    inputs: ["data/*.csv"]
    outputs: [lib/src/tables.g.dart]
    freshness: [--check]          # check only, exit 0 when current
```

**Syntax:**

```bash
bk :tool --list                          # the programs the projects declare
bk :tool gen-tables                      # run it (in its project folder)
bk :tool gen-tables a b -- --verbose     # arguments; options for the program after --
bk -p tom_core_kernel :tool gen-tables   # several projects declare it: name one
bk :tool gen-tables --fresh              # its freshness check
bk :tool gen-tables --rebuild            # compile it again
```

The program is found in the project of the current folder, else among the projects `-p` selects, else in the only
project declaring that name. It runs in its project folder, and its exit code is the command's (2: no such program,
several declare it, or it does not compile). testkit's custom testers (`testkit: testers:`) run such a program as a
test program.

### Regenerate Command

`regenerate` runs the generators of the selected projects (`-p`, `--path`, `--repo`; default every project of the
workspace folder): the entries of the `regenerate:` section of a project's `buildkit.yaml`, then `d4rtgen` on a
`d4rt` project and `reflectiongenerator` on a `reflection` project. An entry has a kind (`fixtures`, `schemas`,
`openapi`, `migrations`, `assets`, `sources`, `docs`), the files it reads and writes (globs relative to the project) and its generator: a
command (no shell, run in the project folder) or a program of the project's `tools:` section (run compiled, as `tool`
runs it).

```yaml
# buildkit.yaml
regenerate:
  protocol-schemas:
    kind: schemas
    inputs: ["lib/src/protocol/**.dart"]
    outputs: ["schema/*.json"]
    command: [dart, run, tool/gen_schemas.dart]
    check: [dart, run, tool/gen_schemas.dart, --check]   # optional: exit 0 when current, writes nothing
  vectors:
    kind: fixtures
    inputs: ["tool/vectors/**"]
    outputs: ["test/fixtures/*.json"]
    tool: write-vectors          # a tools: program; its freshness: arguments are its check
    args: [--seed, "7"]
```

A step runs only when the hashes of its inputs, its outputs or its generator (the entry as declared and its program's
sources, a driven generator's version) changed since its last successful run; they are kept in the project's
`.dart_tool/buildkit/regenerate.json`. Each file a generator changed is named (`generated-changed`); a generator that
fails has every file it changed put back, and exit code 1.

A glob that opens with `../` names files of another project of the same repository, for a generator that writes into
a sibling package (`outputs: ["../tom_d4rt_ast/test/runtime/fixtures/*.bundle.json"]`) or reads one (`inputs:
["../tom_d4rt/test/fixtures/**"]`): the folder it names is hashed, compared and put back with the project's own files.
A `../` glob that leaves the repository makes the step fail without running it.

`--check` writes no file of the project: a step whose hashes are unchanged is current by a lookup; otherwise its own
check runs (`d4rtgen --dry-run`, `reflectiongenerator --check`, the entry's `check:` command, a tool's `freshness:`
arguments), and an entry without one is regenerated in place, compared and put back. A file it writes outside its
`outputs` is a finding (`writes-undeclared`): declare it. A current step's hashes are kept, so the next check is a
lookup. Exit code 1 when a step is not current or fails.

**What makes a file NOT CURRENT.** The generator, run on this host's checkout, would write it differently: its sources
changed (the project's own code, a reflected declaration, the barrel files of a bridged package), the generator
changed (a newer `d4rtgen` or `reflectiongenerator` writes other code), or a dependency the generator reads resolves
to another version. The last one depends on the host when the project's `pubspec.lock` is not tracked (a library):
each host's own lock decides which version of a bridged package the bridges are compared with, so two hosts at the
same commits can disagree. A library whose bridges follow a dependency's API therefore states that version as its
lower bound (`dcli_core: ^10.4.1` in tom_aibuild_base), and the check needs the project's dependencies resolved: a
project without a `pubspec.lock` fails (`No exports found in barrel files`) instead of being judged. A generated file
regenerated and not yet committed is current on the host that wrote it and NOT CURRENT on every other. An output git
ignores (a D4rt project's `bin/d4rtrun.b.dart`, generated on each host and never committed) is no part of the
committed state: it is named (`not judged ... ignored by git`) and decides nothing.

**Syntax:**

```bash
bk :regenerate                                        # every step whose inputs changed
bk -p tom_secrets_protocol :regenerate --only schemas # one project, one kind (or a step name)
bk :regenerate --check                                # are the generated files current? writes nothing
bk :regenerate --path tom_ai/d4rt --only bridges      # the D4rt bridges below a path
bk :regenerate --force                                # every step, whatever the hashes say
bk :regenerate --dry-run                              # the steps that would run
```

`--only` takes step names (an entry's, `d4rtgen`, `reflectiongenerator`) and kinds (`bridges` and `reflection` for the
driven generators). The `generated.fresh` rule of `:check` judges the bridges and reflection files the same way.

### Run and Bench Commands

**Run.** `run --profile <name>` runs the project's `run:` profile of that name (the project of the current folder, the
one `-p` names, or the only one that has it): its `command:` with its `args:`, else `flutter run` for a Flutter app
(`-d <device>`, `--debug` / `--profile` / `--release`, `-t <target>`), else `dart run [<target>]`, in the project folder
with the profile's `env:`. `--device` and `--config` override the profile's; the exit code is the program's.

`dir:` runs the program in a folder of the project (an app nested in it), `before:` runs shell commands first, in that
folder with the profile's `env:`, in order; the run stops at the first that fails, with its exit code. The device
`ipad` or `iphone` (macOS) picks an iOS simulator of that kind — a booted one, else the first on the newest iOS runtime
—, boots it, waits until it has booted, shows the Simulator app and runs on its UDID; without one the run fails, naming
where to install a runtime. `--dry-run` prints the steps and the command and runs nothing.

```yaml
run:
  gateways:
    target: bin/tom_brain.dart
    args: [--gateways, all]
    env: {TOM_BRAIN_PORT: "8080"}
  desktop:
    device: macos
    configuration: profile
  ipad:
    dir: demo_app                               # the app nested in the project
    before: [flutter test tool/compile_samples_to_bundles.dart]
    device: ipad                                # an iPad simulator, booted and shown
```

**Bench.** `bench` runs the `bench:` programs of the selected projects (`-p`, `--path`; default the project of the
current folder, else every project declaring one) and shows the `[PERF] op=<name> ms=<n> [key=value ...]` lines they
print. `--collect` keeps each run as `testlog/bench/<bench>_<YYYYMMDD-HHMM>[-<label>].csv` (header: bench, run,
started, host, Dart version, commit, command); `--compare` compares the two newest runs of each benchmark op by op (or
two run files given), naming the ops beyond `1 ± --tolerance` (default 0.25) SLOWER or faster, with ops under
`--noise-floor` ms (default 50) in both runs counted as noise; `--fail-on-regression` exits 1 when an op got slower.
Compare runs of one machine: a comparison of two hosts carries a warning.

```yaml
bench:
  reflection:
    command: [dart, test, test/reflection/performance_test.dart]
```

```bash
bk :run --profile gateways                          # a run profile of this project
bk -p tom_webwork_app :run --profile desktop --config release
bk :bench --collect --label cache                   # run the benchmarks and keep the runs
bk :bench --compare --fail-on-regression            # the two newest runs of each benchmark
```

### Package, Bundle and Release Commands

**Package.** `package` builds what `package:` of the project's `buildkit.yaml` declares (the project of the current
folder, the one `-p` names, or the only one that declares any); `--only <kind>` takes one kind, `--platform` one target,
`--dry-run` prints every step and runs none.

- `vsix`: the `prepare:` commands, then per target platform (`platforms:`; none: one universal VSIX) the `binaries:`
  copied in (`{platform}` in `from` and `to`), `vsce package --target <p> -o <output>`, the copies removed. `--install`
  installs the host's VSIX (`code --install-extension --force`); `--reinstall-for-testing` first writes the time into
  the reinstall marker (`reinstall-marker:`, default `~/.vscode-tom-test-reinstall`), which the extension reads after
  the reload.
- `deb`: per architecture (`architectures:`, default `amd64`) a staging folder `<output>/<name>_<version>_<arch>/` with
  `DEBIAN/control` and the `files:` (`{arch}` allowed), built with `dpkg-deb --build --root-owner-group`, in the
  `container:` image when dpkg-deb is not on the PATH. The version is `version:`, else the project's pubspec, else its
  `package.json`.
- `msix`: `AppxManifest.xml` and the `files:` in `<output>/staging/`, packed with `makeappx`; `--sign` signs it with
  `signtool` and the `certificate:`, its password from `TOM_MSIX_CERT_PASSWORD` (never printed).
- `macos`: the `app:` zipped with `ditto` into `<output>` (default `build/macos`), or into the zip `--output` names
  (absolute, or relative to the project). `--sign` first signs it with the hardened runtime, inside out and without
  `--deep`: every Mach-O file of its contents but the main executable (`CFBundleExecutable`), then each nested
  `.framework`, `.bundle`, `.xpc` and `.app`, deepest first, then the app with its `entitlements:`; `codesign --verify
  --deep --strict` checks the result. The identity is `--identity`, else `identity:`, else the team's `Developer ID
  Application: ... (<team>)` in the keychain (`--team <id>`, read from `security find-identity -v -p codesigning`).
  Without one the app is signed ad hoc (`--sign -`, `--timestamp=none`) and not notarised, with a warning: it runs
  on this Mac, elsewhere only after a right-click Open. With an identity and `notarize-profile:` a zip of the signed
  app goes to `xcrun notarytool submit --wait`; a rejection prints `notarytool log` and fails the run, an accepted
  submission is stapled and assessed (`spctl --assess --type execute`). Then the app is zipped.

```yaml
package:
  vsix:
    platforms: [darwin-arm64, linux-x64, win32-x64]
    prepare: [npm run compile]
    binaries:
      - {from: "../../../tom_binaries/tom/{platform}/tom_bs", to: "bin/{platform}/tom_bs"}
  deb:
    name: tom-secrets-manager
    maintainer: Al the Bear <al@example.com>
    description: The Tom Secrets Manager.
    architectures: [amd64, arm64]
    files: [{from: "build/linux/{arch}/release/bundle", to: /opt/tom-secrets-manager}]
    container: ubuntu:24.04
```

**Bundle native binaries.** `bundle-native [--app <bundle>] [--configuration <c>] [--platform <p>]` places the files
`bundle-native:` of the project's `buildkit.yaml` declares inside its macOS application bundle: the project of the
current folder (or of `PROJECT_DIR`, or the one `-p` names). An Xcode Run Script phase calls it, and it reads the build
settings: the bundle is `TARGET_BUILD_DIR`/`WRAPPER_NAME`, the configuration `CONFIGURATION`.

- Release and Profile builds bundle; Debug skips unless the section says `debug: true`.
  `TOM_BUNDLE_NATIVE_BINARIES=YES` always bundles, `NO` never.
- The files come from the binaries layer: `TOM_BINARIES_ROOT`, else the parent of `TOM_BINARY_PATH`, else `root:`
  (relative to the project), else the workspace's repository of kind `binaries`. `{platform}` in `from` is the host's
  binaries platform (`darwin-arm64`).
- A required file that is missing fails the run before anything is copied, naming it and the two remedies;
  `optional: true` skips a missing one. `fresh: true` empties the destination folder first; a `from` ending in `/`
  copies a folder's contents.
- A file with `sign:` is copied to a new file beside its place, signed ad hoc (`codesign --force --sign - --identifier
  <sign>`) and renamed into place: overwriting a signed executable in place leaves the kernel's cached signature
  stale, and later starts of it hang. Xcode signs the app afterwards.
- Failures are written as `error:` lines, which Xcode lists. `--dry-run` prints every step and does none.

```yaml
bundle-native:
  files:
    - {from: "tom/{platform}/tom_office_host", to: Contents/MacOS, sign: tom_office_host}
    - {from: "pdfium/{platform}/libpdfium.dylib", to: Contents/Frameworks, sign: libpdfium}
    - {from: "pdfium/{platform}/pdfium.version.json", to: Contents/Resources}
    - {from: "pdfium/{platform}/LICENSE", to: Contents/Resources/licenses/pdfium, optional: true, fresh: true}
    - {from: "pdfium/{platform}/licenses/", to: Contents/Resources/licenses/pdfium, optional: true}
```

```bash
# the Run Script phase of the Runner target
cd "$PROJECT_DIR/.." && buildkit :bundle-native
```

**Release.** `release --kind <kind> [<name> ...]` publishes the `release:` entries of that kind: those named, else those
of the repository `--repo` names, else those of the repository holding the current folder, else every entry of the
kind. A `buildkit_master.yaml` holds its own repository's entries at its top level and other repositories' in their
`scopes:` entry; the paths of an entry are relative to its repository. `--dry-run` runs every check and publishes
nothing.

- `snapshot` with `url:`: the repository's committed tree (or its `source:` folder) as ONE commit on `branch:` (default
  `main`) of the public repository, its history not published. Refused with uncommitted tracked changes
  (`--allow-dirty` leaves them out), fleet-private names (from the fleet setup, else macOS home paths) or gitleaks
  findings; a line matching `allow:` is let through. Nothing is pushed when the public tree is already the same. With
  `workspace:` it runs `buildkit :skill-release <workspace>`.
- `apt`: the `debs:` included into each of the `suites:` of the APT repository `url:` with reprepro in an ubuntu:24.04
  container, signed with `key:` from the keyring `gnupg:` (default `TSM_APT_GNUPGHOME`, else `~/.tom/apt/gnupg`; copied
  in without an agent's sockets `S.*`), the public key exported as `<key-name>.gpg` and `.asc` (`key-name:`, default
  the `origin:`), the `extra-files:` copied in, pushed as one orphan commit. `--suite <suite>[,<suite>]` includes the
  packages into those suites only (each must be one of the entry's), so a release goes to `testing` first and to
  `stable` later; `conf/distributions` always lists every suite of the entry, so the others keep what they hold. Each
  suite's Origin and Label are `origin:` (default the repository's name from `url:`), its Description is
  `description:` with `{suite}` replaced by the suite (default the origin). `{version}` in `debs:` is the version of
  `version-file:` (`pubspec.yaml`, `package.json`), so the entry takes one release folder's packages.
- `vsix`: the repository committed and pushed, then the `files:` uploaded to the GitHub release `tag:` of
  `repository:` (created when missing, else `--clobber`), and to `version-tag:` with the version of `version-file:`.
- `website`: the `build:` and `test:` commands, then the built `dir:` synced into a clone of `url:` (the `clone:`
  folder, else a temporary one; `.git` and `keep:` stay), committed and pushed. Refused when the built tree holds
  secret files (`.env`, keys, certificates).

```yaml
# buildkit_master.yaml
release:
  uam-public:
    kind: snapshot
    source: tom_uam
    url: https://github.com/al-the-bear/tom_uam_public.git
scopes:
  - scope: app_secrets_manager
    release:
      apt:
        kind: apt
        url: git@github.com:al-the-bear/tom_apt_repository.git
        suites: [stable, testing]
        origin: Tom Secrets Manager
        description: 'Tom Secrets Manager ({suite}; in development)'
        key: 4D2EAD973973FB5CC5C319D12B4FC47EC92DC5ED
        key-name: tom-secrets-manager
        debs: ['tom_secrets_build/release/{version}/deb/*.deb']
        version-file: tom_secrets_app/pubspec.yaml
        extra-files: [{from: tom_secrets_build/tool/apt_repository_index.html, to: index.html}]
  - scope: tom_ai/vscode
    release:
      extension:
        kind: vsix
        repository: al-the-bear/tom_binaries
        tag: vscode-extension-latest
        files: [tom_vscode_extension/build/vsix/*.vsix]
        version-tag: vscode-extension-v{version}
        version-file: tom_vscode_extension/package.json
```

```bash
bk -p tom_vscode_extension :package --reinstall-for-testing   # build, mark and install the host's VSIX
bk :package --only deb --platform arm64 --dry-run             # the steps of one Debian package
bk :package --only macos --sign --team 76GL2352WM --output release/1.2.0/Demo.zip  # signed, notarised, zipped
bk :release --kind snapshot uam-public --dry-run              # every check, nothing pushed
bk :release --kind vsix                                       # the entries of this repository
bk :release --kind apt --suite testing --dry-run              # the APT packages into testing only
```

### Mdformat Command

The `mdformat` command writes Markdown in the one layout the workspace's markdownlint configuration
(`.markdownlint-cli2.yaml` of each workspace) accepts. Run it on every document you write or change. It changes the
layout only, never the text.

**Syntax:**

```bash
bk :mdformat doc/user_guide.md README.md     # the files named
bk :mdformat doc                              # the Markdown under a folder
bk :mdformat --check .                        # list what is not formatted, exit 1
bk :mdformat --exclude "doc/legacy/**" .
```

**What it formats:**

| Element | Written as |
| --- | --- |
| Tables | The compact style: `\| a \| b \|`, `\| --- \|` (alignment colons kept), missing cells filled with empty ones, a blank line around the table; a table that continues a list item keeps its indentation (the header row's, on every row); a pipe inside a code span of a cell written `\|` (GFM splits a cell at every unescaped pipe, code spans included) |
| Headings, fenced code blocks | A blank line around them |
| Fences | A fence without a language gets `text` |
| Lists | `-` as the bullet marker, one space after a marker, a blank line between a paragraph and the list under it |
| Whitespace | No trailing spaces (two stay where they make a hard line break), no runs of blank lines, one newline at the end |

**What it keeps as it is:**

- the contents of fenced code blocks (embedded YAML, code), YAML front matter and HTML comments: DocSpecs'
  `<!-- docspec: <id>/<version> -->` first line, heading ids `<!--[ID]-->`, markdownlint configuration comments;
- the text of every line: no line is rewrapped, so a file name and its `§` stay together, and the inline review marks
  (`{++ ++}`, `{-- --}`, `{~~ ~> ~~}`, `{== ==}{>> <<}`) are untouched;
- the review notation's blocks: a question's options stay directly under its header, comment and question blocks keep
  their quote lines;
- what a renderer reads differently once changed: `2.` under a paragraph line stays text, a line continuing a list item
  does not loosen the list, `<br>` stays in its cell.

**What it reports and leaves to you:** a line starting with `+` and a space right under a prose line, or indented under
a list item's line, is a sentence wrapped before a plus sign (`library + headers` broken after `library`), which
Markdown reads as a list item. It stays as it is and is listed with its file and line; the run fails (exit 1), with
`--check` and without. Rewrap the sentence. A `+` list after a blank line, and a `+` item right after a sibling item,
are lists and get `-`.

```text
  doc/guide.md:14: a line starting with `+ ` right under a prose line: ...
mdformat: 1 line(s) to fix by hand (left as they are)
```

**Which files:** a file named on the command line is formatted wherever it is. A folder walk leaves out hidden
folders, `build`, `node_modules`, `testlog`, `generated-doc`, `ztmp`, the nested repositories `repos.yaml` lists as
forks, upstream clones, binaries or the AI state (`_ai`; inside it also `notes`, `history`, `memory`), and files
matching `--exclude`. Generated renditions (`*.tomspecs.md`, `*.readable.md`) are never formatted, not even when
named: their generators write their layout.

**Output and exit codes:**

```text
  formatted doc/user_guide.md
mdformat: 12 file(s), 1 formatted (18 ms)
```

| Exit code | Meaning |
| --- | --- |
| 0 | Formatted (with `--check`: every file is formatted) |
| 1 | With `--check`: a file is not formatted; the files are listed. In either mode: a line to fix by hand (a `+` line under prose), listed with file and line |
| 2 | A path that does not exist |

**Options:**

| Option | Description |
| --- | --- |
| `--check` | Write nothing; list the files that are not formatted and exit 1 when there is one |
| `--exclude=<glob>` | Leave out the files matching the glob (relative to the current folder); repeatable |

The formatter takes one pass over the lines: a 20 MB, 349,000-line document formats in about a second.

### Resource Commands (resourcekit)

`tom-resources`, `tom-resource-export` and `tom-resource-import` are resourcekit's, the resource tool of Tom Core
(`tom_ai/core/tom_resource_kit`): they need Tom Core's text and authorization model, which buildkit does not depend on.
buildkit chains them (`nested_tools:` of `buildkit_master.yaml`, [Nested Tool Wiring](#nested-tool-wiring)), so they run
as before, with buildkit's project selection, options and arguments:

```bash
bk :tom-resources --check                              # resourcekit :tom-resources --check in each project
bk -p rename_demo :tom-resource-export translations/out --languages de,fr
bk -p rename_demo :tom-resource-import translations/out/rename_demo_de.xlf
```

A relative folder or file is the one under the folder buildkit was started in, as when resourcekit is started there
itself. `:build` runs `resourcekit :tom-resources` first in every project with a `tom-resources:` section in its
`buildkit.yaml`; the build stops when it fails or when resourcekit cannot be started (it is in the binaries layer,
`buildkit :compiler` in `tom_resource_kit` builds it). The commands, their configuration, the resource check, the XLIFF
files and what the import refuses: resourcekit's user guide, `tom_resource_kit/doc/resourcekit_user_guide.md`.

### Docsite Command

The `docsite` command assembles the dartdoc output `apidoc` writes per package (`build/api_doc`) into one folder with
an index page across the selected packages, to browse locally. Nothing is published and nothing is scheduled.

**Syntax:**

```bash
bk -s tom_ai/basics :apidoc :docsite      # generate the API docs, then the site
bk -s tom_ai/basics :docsite              # the site from API docs generated before
bk -s . -r :docsite --output build/site
```

**The site** (default `build/doc_site` under the workspace root, gitignored with `build/`):

```text
build/doc_site/
  index.html                 the packages: name, version, description, links
  <package>/api/...          its dartdoc output, as generated
  <package>/readme.html      its README.md, rendered
```

The index is a table of every selected package that has API docs, sorted by name: the package name (linked to its API
docs), the version and description from its `pubspec.yaml`, and a link to its rendered README. Selected packages
without API docs are named below the table, without a link; run `buildkit :apidoc` for them first. The folder is
replaced as a whole on each run, so it holds exactly the packages of that run.

**Serving it** — dartdoc's search needs a web server, not `file://`:

```bash
dart pub global activate dhttpd     # once
dart pub global run dhttpd --path build/doc_site     # then http://localhost:8080/
```

**Options:**

| Option | Description |
| --- | --- |
| `--output=<dir>` | Folder for the site, relative to the workspace root (default `build/doc_site`; never inside `doc/`) |
| `--api-doc=<dir>` | Each package's dartdoc output, relative to the package (default `build/api_doc`, where `apidoc` writes) |

`--dry-run` reads the packages and writes nothing. Run it by hand from the repository, or as a pipeline step
(`buildkit :apidoc :docsite`); it is never scheduled.

### Projects Command

`:projects` (alias `proj`) lists the projects buildkit works on: exactly the
folders a project command such as `:build` visits, with the same selection
(`buildkit_master.yaml` `navigation:` defaults, skip markers, `-p`, `-r`,
`--exclude-projects`, `--group`, `--nature`). It is how tools outside Dart, the VS Code
extension among them, learn the workspace's projects.

```bash
bk :projects                 # path, id and natures per project, then the count
bk :projects --json          # one JSON document on stdout
bk :projects --all --json    # every project of the tree, past the navigation: excludes
bk -r --group basics :projects --json
bk :projects --all --check-ids   # the identity check: run it after adding a project
bk :projects --all --natures     # every nature in use with its project count
bk --nature tom-server :projects # the projects with a (custom) nature
```

`--all` leaves out the `navigation:` excludes of `buildkit_master.yaml`
(which keep whole subtrees, e.g. `ai_build/**`, from the build commands); skip
markers and the selection options still apply. The extension lists with it.

`:projects` reads the tree and runs no tool, so the `required-environment`
check of `buildkit_master.yaml` does not stop it: it lists also from a
process without `TOM_BINARY_PATH` or dart on its PATH (as the extension's).

The JSON document is `{formatVersion, tool, root, all, count, projects}`; each
project is `{id, idFromBuildkit, name, path, absolutePath, language, type,
natures, customNatures, version?, description?}`: `id` and `name` from the
project's `buildkit.yaml` (`project_id`, `name`), else the name its project
file states, else the folder name (`idFromBuildkit` says whether `id` is a
`project_id`); `path` relative to the root with `/`; `type` the primary nature
(e.g. `flutter`, `dart_package`, `python`); `natures` every nature (e.g. `git`,
`buildkit`, a declared nature such as `d4rt`), then the custom natures of
`buildkit.yaml`'s `natures:`, which `customNatures` lists on their own; each
name once. Messages of the walk (skipped folders) go
to stderr, so stdout holds the document alone. `formatVersion` is raised only
for a change that is not backwards compatible.

**Project identity** lives at the top level of `buildkit.yaml`:

```yaml
project_id: TCS                      # 2 to 8 upper-case letters and digits, starting with a letter
name: tom_core_server                # the listed name, where the derived one is not unique or says nothing
natures: [tom-framework, tom-server] # custom natures: lower-case letters, digits and hyphens
```

**`--check-ids`** is the check to run after adding a project (with `--all`:
every project of the tree); `:check` runs the same rules as `project.id` and
`project.id-unique`. It reports each project without a `project_id`
(`missing-id`), each `project_id` that breaks the rule with the reason
(`invalid-id`), each id and each name used by more than one project with all
their paths (`duplicate-id`, `duplicate-name`), and each custom nature that
breaks its pattern or takes the name of a nature buildkit detects itself
(`invalid-nature`), and each `project_id` that is also a quest's issue key
(`quest-key`: the `key:` of a quest record `_ai/quests/<quest>/quest.yaml`, or
of a retired quest's descriptor in `_ai/quest_repos/`, which keeps the key
reserved; project ids and quest keys are one namespace, because a test id
names either). It exits 1 when it reports anything, 0 otherwise; with
`--json` the findings are a list, `{formatVersion, tool, check: "ids", root,
all, count, findings: [{kind, paths, id?, name?, nature?, reason?}]}`.
"Unique" is measured among the projects buildkit lists, the projects of one
workspace folder.

**`--natures`** prints every nature in use, detected, declared and custom, with
the number of projects that have it and who declared a declared one; with
`--json`, `{..., natures: [{name, count, custom, declaredBy?}]}`. A custom
nature selects nothing in buildkit's commands unless a selector names it:
`--nature=<name>` (a traversal option of every tool) selects the projects with
one of the named natures, detected, declared or custom.

**Declared natures.** A chained tool wired in `nested_tools:` (or the
workspace, at the top level) declares the natures it recognises in
`buildkit_master.yaml`: a name and the tests that detect it — a key of
`buildkit.yaml`, a file or glob with a pattern, a key in a YAML, JSON or TOML
file, or a dependency in the manifest of any language. buildkit then lists,
counts and selects them like detected ones, and the tool's commands may run
only on them (`works_with_natures` in its definition). The generator natures
`d4rt` and `reflection` are declared that way, by tom_build_base on behalf of
`d4rtgen` and `reflectiongenerator`. The format is tom_build_base's (its user
guide, *Declared natures*):

```yaml
nested_tools:
  ormgen:
    binary: ormgen
    natures:
      orm:
        description: An ORM is configured
        when:
          - dependency: drift          # pubspec.yaml
          - dependency: sqlalchemy     # pyproject.toml, requirements.txt
          - buildkit: ormgen           # a section of buildkit.yaml
```

### Status Command

The `status` command shows the current buildkit version, binary installation status, and git repository state. This is an internal command (no standalone executable).

**Syntax:**

```bash
bk :status [options]
```

**Options:**

| Option | Description |
| --- | --- |
| `--json` | Output in JSON format |
| `-v`, `--verbose` | Show detailed file and commit information |
| `--skip-binaries` | Skip binary version checks |
| `--skip-git` | Skip git status checks |
| `-i`, `-o` | Report every repository git mode walks (skipping `ztmp/`, `_ai`, marked folders and nested workspaces), not only the one holding the current folder |
| `--no-skip` | With `-i` / `-o`: also the repositories in folders with a skip marker and in nested workspaces |

**Output Sections:**

1. **Source Version** — Version, build number, git commit, build time, Dart SDK from `version.versioner.dart`
2. **Binary Status** — Checks each tool by running `<tool> --version`:
   - ✓ Current — Matches source version
   - ⚠ Outdated — Different version/build/commit
   - ✗ Unavailable — Not found in PATH
   - ? Non-conformant — Version format not recognized
3. **Git Status** — Pending changes and unpushed commits

**Examples:**

```bash
# Quick status check
bk :status

# Verbose with file and commit details
bk :status -v

# JSON output for scripting
bk :status --json

# Only check git status (faster)
bk :status --skip-binaries

# Scan all git repos in workspace
bk :status -i
```

**Example Output:**

```text
╔═══════════════════════════════════════════════════════════════╗
║                     BUILDKIT STATUS                           ║
╚═══════════════════════════════════════════════════════════════╝

Source Version
──────────────
  Version:      1.6.0+11
  Git Commit:   abc1234
  Build Time:   2026-02-10T14:30:00.000Z
  Dart SDK:     3.10.4

Binary Status
─────────────
  ✓ Current (18): buildkit, buildsorter, bumpversion, ...
  ✗ Unavailable (7): gitcompare, gitmerge, ...

Git Status
──────────
  Pending Changes: 1 repo(s), 5 file(s)
    (Specify --verbose to see the 5 modified files)

  Unpushed Commits: 1 repo(s), 3 commit(s)
    (Specify --verbose to see the 3 unpushed commits)
```

---

## Runtime Macros

Runtime macros are reusable command sequences. They are persisted to `buildkit_macros.yaml` in the workspace root, so macros defined in one invocation are available in all subsequent ones until explicitly removed.

> **Eligibility:** Runtime macros are only available when `buildkit_master.yaml` is present in the workspace root and BuildKit is running in multi-command mode.
>
> **Persistence file:** `{workspace_root}/buildkit_macros.yaml` — created automatically when the first macro is added, deleted automatically when the last macro is removed. You can add this file to your `.gitignore` if you do not want to share macros across team members.

### Defining Runtime Macros

Use `:macro` to define a runtime macro:

```bash
buildkit :macro cv=:versioner :compiler
buildkit :macro cvc=:cleanup :versioner :compiler
buildkit :macro run=:runner --command $$
```

> **Note:** All tokens after the `name=value` assignment — including other `:command` references — are captured as part of the macro value and will **not** be executed immediately. They are only expanded when the macro is invoked with `@name`.

Runtime macros support argument placeholders:

| Placeholder | Description |
| --- | --- |
| `$1` - `$9` | Positional arguments |
| `$$` | All remaining arguments |

Example with placeholders:

```bash
buildkit :macro run=:runner --command $$
buildkit @run build          # Expands to: :runner --command build
buildkit @run clean build    # Expands to: :runner --command clean build
```

> **Shell quoting tip:** When defining macros at an interactive shell prompt, `$` placeholders are expanded by the shell before buildkit sees them. Escape them with a backslash or use single quotes:
>
> ```bash
> # These are equivalent — both pass literal $1 and $2 to buildkit:
> buildkit :macro vc=:versioner --project \$1 :compiler \$2
> buildkit ':macro' 'vc=:versioner --project $1 :compiler $2'
> ```

### Invoking Runtime Macros

Invoke a defined macro using the `@name` syntax on the command line:

```bash
buildkit @cv                 # Expands to: :versioner :compiler
buildkit @cvc                # Expands to: :cleanup :versioner :compiler
```

Macros can be combined with regular commands:

```bash
buildkit :cleanup @cv        # Run cleanup first, then expand cv macro
buildkit @cv :compiler       # Expand macro, then run compiler again
```

### Managing Runtime Macros

**List active runtime macros:**

```bash
buildkit :macros
```

**Remove a runtime macro:**

```bash
buildkit :unmacro cv
```

**Get help for a macro command:**

```bash
buildkit help :macro
buildkit help :unmacro
buildkit help :macros
```

---

## Persistent Defines

Persistent defines are key-value pairs stored in `buildkit_master.yaml` under the `defines:` section. Unlike runtime macros, defines survive across tool invocations and are used as configuration-time substitutions inside YAML files.

> **Eligibility:** Persistent defines are only available when `buildkit_master.yaml` is present in the workspace root and BuildKit is running in multi-command mode.

### Adding Persistent Defines

Use `:define` to add or update a persisted define:

```bash
buildkit :define env=production
buildkit :define output_dir=build/release
buildkit :define flutter_channel=stable
```

Defines are written to `buildkit_master.yaml` in alphabetical key order:

```yaml
defines:
  env: production
  flutter_channel: stable
  output_dir: build/release
```

### Using Persistent Defines in Configuration

Refer to a persistent define in your YAML configuration with the `@[name]` syntax:

```yaml
buildkit:
  pipelines:
    build:
      core:
        - commands:
            - shell dart run build_runner build --output @[output_dir]
```

Defines are substituted at configuration-load time before pipeline execution begins.

### Managing Persistent Defines

**List all persisted defines:**

```bash
buildkit :defines
```

Output:

```text
env=production
flutter_channel=stable
output_dir=build/release
```

**Remove a persisted define:**

```bash
buildkit :undefine env
```

Output:

```text
Removed define: env : production
```

**Get help for a define command:**

```bash
buildkit help :define
buildkit help :undefine
buildkit help :defines
```

---

## Command Prefix Matching

Command names can be abbreviated to their shortest unambiguous prefix:

```bash
# These are equivalent:
buildkit :versioner :compiler
buildkit :vers :comp

# Prefix must be unambiguous:
buildkit :git         # Ambiguous: gitstatus, gitcommit, gitpull, ...
buildkit :gitstatus   # Exact match: OK
buildkit :gitst       # Unambiguous prefix: matches gitstatus
```

**Rules:**

- Exact matches (name or alias) always take priority over prefix matches
- If a prefix matches multiple commands, BuildKit reports the ambiguity and lists all matching commands
- Aliases are also checked for prefix matching (e.g., `:ex` matches `:execute` via the `exec` alias)

---

## Help Topics

BuildKit provides built-in help topics that explain key features. Access them with `buildkit help <topic>`:

```bash
buildkit help defines        # Persistent key=value defines
buildkit help macros         # Runtime macros with argument substitution
buildkit help pipelines      # Pipeline system (phases, prefixes, execution)
buildkit help placeholders   # Placeholder types and resolution order
buildkit help wiring         # Nested tool wiring via buildkit_master.yaml
buildkit help ws             # The :ws-* commands
buildkit help ws-conflict    # One message of a report, at length
```

| Topic | Description |
| --- | --- |
| `defines` | Persistent key=value pairs set via `:define` — substituted in YAML values via `@{key}` placeholders |
| `macros` | Runtime macros set via `:macro` — reusable command sequences with `$1`–`$9` argument substitution |
| `pipelines` | Pipeline system — precore/core/postcore phases, command type prefixes (`shell:`, `shell-scan:`, `stdin:`, `tool:`), and option precedence |
| `placeholders` | All placeholder types (`@{...}`, `@[...]`, `${...}`, `$VAR`, `%{...}`) and their resolution order |
| `wiring` | Nested tool wiring — `nested_tools:` section in `buildkit_master.yaml` for embedding tools within build steps |
| `ws` | The workspace commands `:ws-push`, `:ws-update`, `:ws-repo-cleanup`: the repository set, and synchronizing a quiet workspace machine by machine |
| `ws-options` | Every option that resolves a problem of the `:ws-*` commands, with the messages and commands that offer it (read off the message definitions) |
| `skill-json` | The JSON the `:skill-*` commands write, which the fleet skills read |
| `<message code>` | One topic per message a report can show (`ws-conflict`, `skill-held`, `bin-missing`, `git-off-branch`, ...): the finding, why it matters, every option at length. The code is shown in brackets on the message's block; `buildkit --help` lists them all |

Help topics are automatically injected from `buildkit_master.yaml` configuration. The `placeholders` topic is always available as a default built-in topic.

> For detailed documentation on these features, see:
> - [Modes and Placeholders](../../tom_build_base/doc/modes_and_placeholders.md) for placeholder types and resolution
> - [Multi-Workspace Pipelines, Macros, and Defines](../../tom_build_base/doc/multiws_pipelines_macros_defines.md) for the full pipeline, macro, and define system

---

## Nested Tool Wiring

BuildKit runs other Tom tools as its own commands: each entry of the `nested_tools:` section of
`buildkit_master.yaml` becomes a buildkit command that runs in buildkit's traversal and in pipelines.

### Configuration

```yaml
# buildkit_master.yaml
nested_tools:
  d4rtgen:
    binary: d4rtgen
    mode: standalone          # :d4rtgen runs d4rtgen in each project
  testkit:
    binary: testkit
    mode: multi_command
    commands:
      testkit: test           # :testkit runs testkit :test
      testkit-baseline: baseline  # :testkit-baseline runs testkit :baseline
```

| Field | Purpose |
| --- | --- |
| (key) | A standalone tool's command name (`:<key>`); for a multi-command tool only a label |
| `binary` | The program run: a name looked up on the PATH, or a path (default: the key) |
| `mode` | `standalone` (one command) or `multi_command` (the tool's commands, mapped by `commands:`) |
| `commands` | For `multi_command`: buildkit command name → the nested tool's command |

### How It Works

1. BuildKit wires a nested tool only when the invocation names one of its commands: it reads the tool's commands,
   options and natures with `<binary> --dump-definitions`.
2. In each project of buildkit's traversal whose natures the command works with, buildkit runs the binary in that
   project with `--nested`, the command, its options and its positional arguments. `TOM_NESTED_HOST_DIR` names the
   folder buildkit was started in: a tool on tom_build_base 2.80 or later resolves a relative path the user gave
   against it (`CliArgs.resolveInvocationPath`), not against the project folder it runs in.
3. `buildkit --help` lists the wired commands under *Nested Commands*; `buildkit :testkit --help` shows the nested
   command's options.

### Usage in Pipelines

A pipeline runs a nested command like any other buildkit command:

```yaml
pipelines:
  test:
    core:
      - commands:
          - buildkit :testkit
          - 'shell echo "Tests complete"'
```

Running `buildkit test` runs `testkit :test` in each project, then the shell echo command.

> For complete details on the design and implementation of tool wiring, see
> [Tool Inheritance and Nesting](../../tom_build_base/doc/tool_inheritance_and_nesting.md).

### Reflection

Reflection (`*.reflection.dart` seeds and the reflection segments) is generated with `:reflectiongenerator`, which
runs the shared `reflectiongenerator` binary from the binaries layer; build_runner is not used for it, and `:runner`
does not generate it. The workspace pipelines `build`, `buildupdate` and `setup` run `:reflectiongenerator` after
`:pubget` and before `:compiler`, beside `:d4rtgen`.

The command's options go to the generator:

```bash
buildkit :reflectiongenerator                           # generate; an unchanged output is not written
buildkit :reflectiongenerator --check                   # verify the committed files, fail when one is stale
buildkit :reflectiongenerator --check --segment-only    # verify only the package's segment (before publishing)
buildkit --force :reflectiongenerator                   # run although the inputs are unchanged; rewrite every output
```

Like the other generators it skips a project whose inputs did not change since its last successful run with the same
options (see [Skipping unchanged projects](#skipping-unchanged-projects)); a check with the same options that passed
before is skipped as well, and `--force` runs it. With `--check`, `--force` changes nothing in the verdict.

---

## Modes

BuildKit supports **modes** — named flags that activate mode-specific defines in your configuration. Use the `--modes` option to set active modes:

```bash
buildkit --modes=DEV build
buildkit --modes=CI,RELEASE build
```

Modes affect which persistent defines are applied. In `buildkit_master.yaml`, defines can be scoped to specific modes:

```yaml
defines:
  # Always active
  APP_NAME: my_app

  # Only active when DEV mode is set
  DEV:
    DEBUG: true
    LOG_LEVEL: verbose

  # Only active when CI mode is set
  CI:
    COVERAGE: true
```

When `--modes=DEV` is specified, both the global defines and the `DEV`-specific defines are active and available via `@{key}` placeholders. Mode names are case-sensitive.

> For complete documentation on modes and defines, see
> [Modes and Placeholders](../../tom_build_base/doc/modes_and_placeholders.md).

---

## Setting Up a New Host: `:ws-install`

A new host is set up with two steps typed by hand; nothing before them needs a script, Python or Dart:

```bash
git clone --depth 1 https://github.com/al-the-bear/tom_binaries.git
tom_binaries/tom/<platform>/buildkit :ws-install <url> <target> [--host <id>] [--only <path>]... [--workspace <name>]
```

`<url>` is the root's (or a workspace's) repository, `<target>` the folder the tree goes into. The platforms are
the fleet's: `darwin-arm64`, `linux-x64`, `win32-x64`.

1. **Prerequisites**, before anything is written (each a refusal with what to do, exit 2): git with a user name
   and e-mail; the URL readable (`git ls-remote`, which proves the SSH key or token); the target empty or absent,
   or this tree (a re-run); the platform's folder in the `tom_binaries` the command runs from (`--binaries`
   names another clone); free disk space (`--min-free-gb`, default 5: `repos.yaml` estimates no sizes); on
   Windows the right to create symbolic links. Node, the Dart SDK and Docker are reported when missing.
2. **The root**, on its branch; the host id in `.tom/machine_id` (`--host`, else the root's `.tom/fleet.yaml`).
3. **The workspaces**, round by round.
4. **`tom_binaries`**: where `repos.yaml` has the entry, a symbolic link at its path to the clone the command
   runs from; `~/tac` (the folder holding it) when absent.
5. **Every other entry**, by `wssetup`'s code (below): code and forks on their branch, upstreams at their pin,
   the ignore blocks. `--only` sets up only the entries named (on-demand ones and other hosts' included).
6. **The host's parts**: the `_ai` clone, the AI-state clones, the links and the repo-based quests
   (`--workspace` picks them); every clone's `core.hooksPath`; the merge drivers (`:merge-drivers --register`
   and the generated-file drivers); the skills' entry points in `~/.tom/bin` (`TOM_BIN_DIR`);
   `TOM_BINARY_PATH` and the platform folder on `PATH` at the top of `~/.zshenv` and `~/.bashrc` (on Windows
   the user environment).
7. **The report**: each entry cloned or not, each host part done or not, the tail of `:skill-repos --check`.
   Exit 0 set up, 1 a step failed (named), 2 a prerequisite failed.

Run it again on the same tree to repair it: it never pulls. What is cloned is left as it is, what is missing is
cloned, branches are reported, PATH, hooks, drivers and entry points are written again. `-n` shows the plan
after the prerequisites and writes nothing.

## Setting Up a Tree: `wssetup`

`wssetup` (also `buildkit :wssetup`, the same options) sets up the directory tree after a checkout from the
root's repository manifest `repos.yaml`:

- **after a checkout of the root repository**, run at the root: every repository of the tree;
- **in a workspace folder** (or with `--folder <path>`): only the repositories below that folder.

It clones only what is missing: each entry at its path, on its `branch` (an upstream at its pinned SHA; the
`binaries` entry, tom_binaries, with its newest commit only: `--depth 1`, from a `file://` URL when its origin is a
local path), when
the entry is for this host (`hosts:` absent: every host; `[]`: on demand, cloned only with `--only <path>`).
A repository that is there is compared (origin URL, branch, an upstream's pin) and reported `exists` or
`differs`; it is never pulled, pushed or changed. Then each parent's generated ignore block is written as
`tom_repos --apply` writes it (`--check`: reported, not written). `-n` lists the plan and changes nothing.

```bash
wssetup -n                      # the plan for the whole tree (at the root)
wssetup                         # clone what is missing, write the ignore blocks
wssetup --folder inhouse/second_wind/c2dart
wssetup --only inhouse/second_wind/c2dart/c_samples/libgit2   # an on-demand entry
```

| Option | Meaning |
| --- | --- |
| `--tree <dir>` | The root of the tree (default: the nearest folder above holding `repos.yaml`) |
| `--folder <path>` | The workspace folder to set up (default: the one the working directory is in) |
| `--host <id>` | This host's fleet id (default: `TOM_REPOS_HOST`, `.tom/machine_id`, the host name) |
| `--only <path>` | Only this entry (repeatable), also an on-demand one or another host's |
| `--manifest <file>` | A `repos.yaml` kept elsewhere |
| `--check` | Report the ignore blocks instead of writing them |

It needs no AI setup: no `.tom`, no `_ai`, no extension configuration, and no build environment
(`:wssetup` is not stopped by `required-environment`). The AI state (`kind: ai`) and the `links:` are left to
the fleet skill that clones a machine (`tom_clone_new`). Before the cutover, while the root still holds a
`.gitmodules`, the entries that are submodules are left to git and no ignore block is written. Exit codes: 0
done, 1 a clone failed (or with `--check` a block differs), 2 no or an invalid `repos.yaml`. buildkit's
traversal and its build commands never read `repos.yaml`; only `wssetup` does.

---

## Workspace Commands: `:ws-*`

Three commands keep a tree committed, pushed and in sync from the `repos.yaml` at or above the folder you
start in (or `--manifest`), wherever in the tree you start them. They are meant for a **quiet workspace**: no
session is at work. While sessions work, the fleet skills (below) are the tools: they never commit work they
did not make. `buildkit help ws` summarizes this section.

**The repository set.** The root and every entry of `repos.yaml` for this host (`code`, `fork`, `ai`), the quest
clones inside `_ai/quests/`, and `tom_binaries` (latest build wins). Skipped: `kind: upstream` (`:ws-push`),
paths under `unmanaged:`, run worktrees under `.worktrees/`, `_ai/.quest-repos/`. A clone that is no entry is
*unknown*: `:ws-push` skips it and exits 1, `:ws-repo-cleanup` reports it. An entry that is not on disk is
*missing*: `:ws-update` clones it. Every entry has its expected branch (`branch:`; the root's `root.branch`).

| Command | What it does |
| --- | --- |
| `:ws-push [-m <msg>]` | Refuses before anything changes for a busy Tom AI window (`ws-active`), a secret or a file over 50 MB that would be committed (`ws-secret`, `ws-large`), an unregistered merge driver (`ws-driver`), a repository mid-merge (`ws-in-progress`). Then per repository, `_ai` and the leaves first, the root last: back on its branch, one commit with the message (default `ws-push on <host> at <iso time>`), fetch, merge `origin/<branch>`, push. A conflict is aborted and nothing is pushed for that repository (`ws-conflict`); a rejected push is merged once more and retried once; nothing is ever forced. Exit 0 only when nothing is uncommitted and every `origin/<branch>` holds `HEAD`. |
| `:ws-update` | The root first (fetch, merge, `repos.yaml` read again); missing entries cloned (an upstream at its pin), a changed origin re-pointed, a moved entry moved when clean and pushed; then every repository on its branch, fetched and merged: forks fast-forward only (`ws-fork-diverged`), upstreams at their pin, `tom_binaries` takes the remote. Uncommitted files the merge would overwrite hold the repository (`ws-held`). Writes the ignore blocks as `wssetup` does; an unknown clone is a warning (`ws-unknown-seen`; `--include-unknown` updates it from its own origin for the run). Nothing is pushed but what an option given for a repository pushes: `--rescue-detached` and `--merge-branch` (on a conflict: your commits to `ws-push/<host>/<stamp>`, the branch put on its origin) push that branch, `--push-current` the branch a repository is on. |
| `:ws-repo-cleanup` | Reports the surplus clones (no entry, not unmanaged, never inside `_ai`) with their state; a removable one (clean, everything pushed, no stash, nothing inside) is `ws-surplus`, any other `ws-not-removable`. `--apply` moves the removable ones to `<root>/ztmp/<yymmdd>_ws_repo_cleanup/<path>`, `--delete` deletes them, `--force-remove <repos>` moves one with its work (never deletes it). |

Synchronizing a quiet workspace machine by machine:

```bash
buildkit :ws-push -m "Evening state"     # on the machine with the work
buildkit :ws-update                      # on each other machine
buildkit :ws-push --merge-branch core    # a problem: repeat with the option the report offers
```

### The Report

Every `:ws-*` and `:skill-*` command ends with one report: a header (command, root, host, the options
given), a summary line, then the refusals, the problems that need you (one block per repository) and the
warnings, what was done, and a footer with the exit code's meaning. A block says what was found, where, the
evidence, the state it was left in, every option that resolves it with an explanation, and the command line
to repeat:

```text
CONFLICT  tom_ai/core  (main)                                         [ws-conflict]
  The merge of origin/main conflicts:
    lib/src/config.dart        both changed
  Nothing was pushed for this repository; your commits are safe on this machine.
  Options (each acts only on the repositories you name):
    --merge-branch core   Push your commits to ws-push/mbp/261124-1602 and leave main as it is ...
    --ours core           Merge again; where both sides changed a line, yours wins. Then push. ...
    --skip core           Leave the repository out of this run (the run exits 1).
  Repeat with:  buildkit :ws-push --merge-branch core
```

An option given repositories acts only on those (`--skip core,basics`); a repository is named by the last
segment of its path when unique, else by its path. The code in brackets is the message's help topic
(`buildkit help ws-conflict`); `buildkit help ws-options` lists every option with the messages that offer it.
`--json` writes the same report as one JSON document (`code`, `level`, `repository`, `evidence`, `options`
with their `commandLine`); `-n` shows what would happen and changes nothing. Exit 0: nothing needs you; 1:
something needs you or a repository was left out; 2: refused before anything changed, or a usage error.

## Fleet Skill Commands: `:skill-*`

Every fleet skill as a buildkit command, named after it (`tom_pull_code` is `:skill-pull-code`), with the
skill's options, its texts on the same streams and its exit codes, so that a skill's script is one line:
`exec buildkit :skill-pull-code "$@"`. buildkit's help lists them under **Fleet skills**. Several of them run on
one command line, in order: `buildkit :skill-repos --query root-branch :skill-setup-workspace --query driver`.
The per-host commands also answer `--json` (the report plus a section of the command's own, described in
`buildkit help skill-json`) for the fleet skills that run them on each host.

A fleet run (`:skill-full-reconcile*`, `:skill-create-all-binaries`, `:skill-dirty-work --fleet`) runs each
host's own skill script over ssh, so a host whose buildkit is older still takes part. An option no command
declares is refused by buildkit's parser (exit 1); a skill's own usage errors exit 2.

**This host, one layer:**

| Command | The skill |
| --- | --- |
| `:skill-pull-code` | `tom_pull_code`: the root first, then every code, fork and upstream entry present or cloned (an entry whose `path` moved is moved, not cloned again), origin re-pointed where `repos.yaml` says otherwise (never in a test tree), each put on its branch and fast-forwarded (merged when it has diverged and holds no uncommitted tracked work; forks only fast-forward), upstreams at their pin; entries a pulled `repos.yaml` adds are walked too. |
| `:skill-push-code` | `tom_push_code`: hand-committed code pushed per repository, uncommitted work named and never staged, a secret-like path refused. |
| `:skill-local-push [--dirty=ask\|hold\|commit-all] [<message>]` | `tom_local_push`: this machine's commits pushed per repository; a detached HEAD put back on its branch; uncommitted work asked about (the decision document, exit 3), held, or committed with the message. |
| `:skill-reconcile-code [--dirty=ask\|hold] [--own-since=<file>] [--targets=<file>] [--role=driver\|peer] [--quiet]` | `tom_reconcile_code`: the test-tree guard, the merge drivers registered, the application-lock safety net; then an unknown repository stops the run (exit 1), a lone run with uncommitted work stops first (exit 3 with the decision document), the code, fork and upstream entries deepest first and the root merged and pushed (forks fast-forward only, upstreams at their pin, a repository whose files the merge would overwrite held); the report saved to `ztmp/tom_reconcile_code_<time>_<pid>.json` (`TOM_SKILL_JSON=`) and checked against the exit code. `--own-since` commits only the files written after that baseline. The rules for pull and reconcile (the root's `repo_skills.md` § 2.4): `--targets` merges the commit the driver recorded per repository (`<repository path> TAB <commit>` per line) instead of the newest `origin/<branch>`, a repository without one, or with one not on origin, merges origin and is named (`skill-untargeted`), and a push past the target waits for the next round (held); `--role peer` (or `TOM_FR_ROLE=peer`) puts every modified build artefact (the Tom root's `.tom/build_artefacts.yaml`) back to the committed file, drops local commits on no remote that change only build artefacts (a backup ref under `refs/tom/dropped/`), takes the target's side for build artefacts in a merge and runs no lock safety net; a conflict of real changes is aborted and reported per file with its ours, theirs and base commits (`conflicts`). With `--json`, the bare report for a fleet skill. |
| `:skill-pull-ai`, `:skill-push-ai`, `:skill-reconcile-ai` | `tom_pull_ai`, `tom_push_ai`, `tom_reconcile_ai`: every `_ai` clone and repo-based quest of this host (missing clones and links healed); the snapshot commits every change in `_ai`; the `_ai` merge drivers registered and checked. |
| `:skill-pull-binaries` | `tom_pull_binaries`: `tom_binaries` fast-forwarded to origin; a clone with unrelated history refused. Then only that commit is kept on disk: `fetch --depth 1`, local tags and other remotes' branches dropped, `tagOpt --no-tags`, the reflog expired, `gc --prune=now`, leftover commit-graph files removed; a full clone is converted. |
| `:skill-push-binaries` | `tom_push_binaries`: `tom_binaries` committed (`chore: refresh binaries (<platforms>) at <iso time>`), rebased onto what the other platforms pushed (a path both changed is taken from this build), pushed; never forced; then only the pushed commit is kept on disk, as `:skill-pull-binaries` does (the fetch before the rebase stays unlimited, so a depth-1 clone finds the common ancestor). A clone whose history is unrelated to origin's is refused. |
| `:skill-pull`, `:skill-push`, `:skill-reconcile` | `tom_pull`, `tom_push`, `tom_reconcile`: the layers above in the skill's order. |

**The fleet:**

| Command | The skill |
| --- | --- |
| `:skill-full-reconcile-code`, `:skill-full-reconcile-ai`, `:skill-full-reconcile` | `tom_full_reconcile_code`, `tom_full_reconcile_ai`, `tom_full_reconcile`: the plan from `.tom/fleet.yaml` (`--hosts`, `--from`, `--strict`), the VPN preflight, the staleness, skill-drift, merge-driver, test-tree and uncommitted-work preflights (`--dirty=ask\|hold`), the symmetric passes (`--rounds`, default 2), the convergence check and one report per run; the todo-corpus sweep once on the driver. The rules for pull and reconcile (the root's `repo_skills.md` § 2.4): every host runs its sub-skill with `TOM_FR_ROLE=driver` (the host the run is started on) or `TOM_FR_ROLE=peer`; before the code layer a peer where a binaries build runs or a queue run holds an active lease stops the run (the busy preflight, `--no-busy-check`); a code reconcile records the target in each round (round 1 the driver's committed revisions after its own pass, a later round what origin holds when it starts) in `ztmp/tom_fleet_targets_<time>_<mode>.tsv`, copies it to the peers and passes it as `--targets`; the conflicts of real changes every host prints (`TOM_CONFLICT`) go into one decision document after the report (exit 3, `TOM_DIRTY_DECISION_DOC=`). |
| `:skill-create-all-binaries [--build-timeout <s>]` | `tom_create_all_binaries`: the fleet reconciled, one builder elected per platform, the builds in parallel under the watchdog, the binaries pushed and the fleet converged; a platform not built is named. |
| `:skill-fleet-status [--layer ai\|code\|all] [--hosts …]` | `tom_fleet_status`: per host and repository how far behind it is, unpushed work, missing clones, off-pin upstreams. |
| `:skill-fleet-verify` | `tom_fleet_verify`: the todo guard's toolchain versions and verdict per host; an unreachable host is named. |
| `:skill-dirty-work --scan\|--fleet\|--apply <doc>\|--baseline <file>` | `tom_dirty_work`: the uncommitted work of this host or of every host, one decision document for all of them, and what you decided carried out per group (commit, stash, leave), each group checked against its fingerprint. |
| `:skill-clone <target>` | `tom_clone`: a tree cloned from its root by `repos.yaml` (`--host`, `--only`, `--workspace`). |
| `:skill-release <workspace>` | `tom_release`: a workspace's public release, its private names and secrets refused. |

**Reads and checks:**

| Command | The skill part it does |
| --- | --- |
| `:skill-status` | What `status_probe.sh` answers: per repository its state (`ok`, `missing`, `offpin`, `nobranch`), commits behind and ahead with the age of the oldest, uncommitted files, the last sync; unmerged run branches; old trees beside the root. `--rows` prints the probe's rows byte for byte. |
| `:skill-dirty-scan` | The scan behind `tom_dirty_work`: every uncommitted path of the code, fork and upstream entries, their run worktrees and the root, grouped into secret, generated, modified and new with each group's fingerprint; the unknown repositories. A generated file is one of the model's generated kinds (tom_aibuild_base `generatedKinds`), named with the step that writes it (`--json`: `kind`, `step`). `--rows` prints the scan's rows byte for byte; `--baseline <file>` writes the baseline `--own-since` reads. It also lists the local commits on no remote that change real files (`skill-unpushed`, `--json`: `unpushed`); with `--role peer` (or `TOM_FR_ROLE=peer`) a modified build artefact is left out of the groups, as the reconcile puts it back (`--json`: `artefacts`; `--rows` adds `ARTEFACT` and `UNPUSHED` rows). |
| `:skill-repos [--query <q>\|--branch-of <path>\|--check\|--apply\|--split] [--root <path>]` | The reads of `repos.py` and the skill `tom_repos`, byte for byte. `--query` prints the rows `repos_lib.sh` asks for: `entries` (`--host`, `--kind`, `--all-hosts`, `--all-workspaces`, `--with-workspace`), `links`, `unknown`, `workspaces`, `ai-rows`, `ai-plain`, `ai-url`, `binaries`, `binaries-url`, `root-branch`, `root-url`, `validate` (exit 3 for an invalid `repos.yaml`); `--branch-of` the branch an entry follows (`tom_repo_branch`). Without them it is `tom_repos`: `--check` (the default) reports every difference between `repos.yaml` and the tree for this host and exits 1 on one, `--apply` writes the parents' generated ignore blocks, `--split` moves the rows below a workspace into its own `repos.yaml` (a dry run without `--apply`). The root: `--root`, `-R`, else the Tom root above the folder you start in. |
| `:skill-workspaces [--list [--json]\|--add <ws>\|--register <path> --url <url>\|--remove <ws>\|--resolve <ws>]` | The skill `tom_workspaces`: the list (present or absent, branch, clean, ahead / behind, the repositories below present), cloning a workspace with its entries for this host (`--add`), registering a workspace entry in the parent `repos.yaml` (committed there with its ignore block, not pushed; `-n` prints the row), removing a workspace's folder when everything in it is clean and pushed and its name is typed (`--yes-delete <name>` without a terminal), the path an entry's name resolves to. Without an option it prints its usage (exit 2). |
| `:skill-setup-workspace [--show\|--this-host\|--check\|--write <json>\|--root-url <url>\|--query <q>]` | The skill `tom_setup_workspace` and the fleet setup `.tom/fleet.yaml` as every skill reads it: the setup and its findings (`--show`, the default), this machine's facts, `--check` (exit 1 while incomplete), `--write` (written after the check), `--root-url` (a `repos.yaml` with only its root row); `--query machine` (this host's id), `hosts`, `driver`, `check` (every finding; exit 3), `private-re` (what `tom_release` refuses to publish). |
| `:skill-stash-triage [--export <dir>] [--drop-upstream] [--repo <path>]` | `tom_stash_triage`: every stash on this machine exported and judged (already upstream, applies cleanly, conflicts; trail, generated, whitespace, format-only or substantive); `--drop-upstream` drops, by sha, the stashes that carry nothing. |
| `:skill-app-locks [--check\|--apply\|--enforce\|--refresh\|--upgrade-for <pkg>]` | `tom_app_locks` with its texts and walk; the lock tool itself is `:locks`. |
| `:skill-ai-quests rows <ai> [--workspace <w>] \| check <ai>` | The repo-based quests of an `_ai` as `ai_quests.py` reads them. |
| `:skill-todo-corpus-sweep` | The todo-corpus sweep the fleet verify reports. |
| `:skill-build-binaries` | The release binaries (below). |
| `:skill-build-all-binaries` | Every binary of every project (the check that everything compiles). |
| `:skill-build-core-binaries` | The core binaries only: buildkit (`bk`, findproject, wssetup), testkit, issuekit, d4rtgen, reflectiongenerator, astgen, tom_bs. |

### The Release Binaries

The release binaries are what `tom_binaries` tracks in `tom/<platform>/`. The set is the sum of two
declarations, and an entry may be in both:

```yaml
# a project's buildkit.yaml: per executable it compiles (the name it is written as)
compiler:
  executables:
    testkit: {release: true}

# buildkit_master.yaml: any project's executable, what no project compiles, short names, platforms
binaries:
  - name: buildkit
    project: tom_build_kit
    short: [bk]
    windows-hard-link: true          # bk.exe as well as bk and bk.cmd
  - name: tomspecs
    built-by: the VS Code extension's binaries-layer.cjs publish
  - name: pdfium
    bundled: true
    path: pdfium                     # a folder of tom_binaries other than tom/<platform>
  - name: tom_office_host
    project: tom_office_host
    files: [libtom_office_host_lok.dylib]
    platforms: [darwin-arm64]
```

`buildkit :skill-build-binaries --list` prints the set and where each entry is declared. A build:

1. builds the generators first (`tom_d4rt_generator`, `tom_reflection_generator`), then the projects that
   compile a release executable (`:skill-build-all-binaries`: every project), with `:versioner :pubget
   :d4rtgen :reflectiongenerator --no-cache :compiler`, as the layer is always built (`TOM_BINARY_PATH` =
   `tom_binaries/tom`, so the shared step records stay where other hosts find them). The full build runs
   `:pubget` only for the projects that compile something on this platform (a `compiler:` section whose compile
   sections, its own or the workspace's, hold one for the platform) and those whose bridges or reflection files
   the freshness check reads; a checked project the navigation keeps from the traversal is resolved from its own
   folder, and the plan names how many projects were left out (no compile, not checked). Before `:d4rtgen`
   regenerates a consumer, its `tom_d4rt_generator` lock is moved to the installed generator (`pub upgrade`
   of that package alone), so the consumer's freshness test certifies the bridges the build writes; a
   consumer whose constraint does not admit the installed generator is not regenerated and is reported
   (`NOT REGENERATED`);
2. moves every binary the run wrote into `tom/<platform>/` that is no release binary to
   `tom_binaries/all/<platform>/`, which `tom_binaries/.gitignore` ignores (the run refuses without it);
3. compiles buildkit, findproject and wssetup (tom_build_kit opts out of being compiled by buildkit) to
   `<name>.new` beside their target, renames the running file aside to `<name>.old` and gives the new one
   its name. A running executable can be renamed, also on Windows; the next run deletes the `.old` files.
   When the running buildkit is too old for this command, `bootstrap_binaries.sh` builds buildkit instead;
4. makes the short names: a symlink on macOS and Linux; on Windows a Git Bash script and a `.cmd` (and the
   hard link with `windows-hard-link`);
5. commits what it wrote into the workspace's repositories — the version stamps, the moved generator locks
   and the regenerated `*.b.dart` bridges — by path, one commit per repository. A file of those kinds that
   had changes before the run is someone else's work: it is held (`HELD` in the report), never committed, and so
   are the bridges of a project whose lock is held: a project's lock and bridges are committed together.
   A generator step that fails in a project (`d4rtgen`'s verification rejects the bridges it wrote) puts back
   every file of the project it changed — the bridges, and the generator lock moved before it — so nothing of a
   failed step is committed; the failure stands under Errors.
   `tom_binaries` itself is committed and pushed by `:skill-push-binaries`.

The binaries another tool builds and the bundled ones are named in the report and left as they are.
`build_binaries.sh` / `.ps1` run the bootstrap, then `:skill-build-all-binaries` (`--core` / `-Core`:
`:skill-build-core-binaries`; `--as-committed` / `-AsCommitted` passed to both).

**The build baseline.** `build-baseline: {dart, flutter}` in `buildkit_master.yaml` names the exact SDKs every build host builds with. All three build commands compare the host's `dart --version` and `flutter --version --machine` with it before anything runs; a host that differs, newer or older, builds nothing and regenerates nothing (`bin-baseline`, exit 2), so generated files written on one host equal those written on another. Without the key nothing is checked.

**The core binaries.** `:skill-build-core-binaries` builds what buildkit compiles itself of the VS Code
extension's bundle, plus the generators: buildkit (with `bk`, findproject and wssetup), testkit (`tk`),
issuekit (`ik`), d4rtgen, reflectiongenerator, astgen and tom_bs, with the same steps. tomspecs,
md_export and typst are built and copied by the extension's bundling; the rest of the release set is
built by the other two commands.

**As committed.** `--as-committed` (any of the three commands) builds the state the repositories have
committed and leaves every repository as it was. The fleet skill `tom_create_all_binaries` builds this
way on every builder; a build by hand without it behaves as described above.

- No `:versioner`: the committed version stamps are compiled as they are (the bootstrap skips its
  versioner too).
- `:pubget --enforce-lockfile --upgrade-untracked`: a project with a tracked `pubspec.lock` gets exactly its lock;
  one whose lock is untracked (an ignored file, a library's) gets `pub upgrade`: the newest resolution its constraints
  allow, the same on every host. What a host resolved months ago is no part of the committed state, and the freshness
  check after the build judges a library's generated files against that resolution.
- No `:d4rtgen` and no `:reflectiongenerator`: `:regenerate --check --only bridges --only reflection`
  runs instead, and a generated file that is not current is reported (`NOT CURRENT`), never rewritten.
  No generator lock is moved.
- buildkit itself is compiled without a version-stamp step, its `pub get` enforcing its lock.
- No commit, and only what the build wrote is put back: the state of every repository walked is
  recorded before the run and after each build step. A build artefact (a version stamp, a bridge, a
  reflection file, a lock, a Flutter plugin registrant) that a step changed and nobody touched since is
  checked out again, removed when the build added it, or given its content from before the run
  (`RESTORED`). Every other file whose state differs is left as it is and named (`LEFT`, with why): no
  step changed it, it changed again after the step that wrote it, or it is no build artefact, so the
  restore cannot tell it from a session's edit on the same checkout. One the build overwrote keeps its
  content from before the run in a saved copy under `ztmp/binaries_before_run_<yymmdd_hhmm>/`. A file
  that cannot be put back is an error (`NOT RESTORED`). So a session may go on working on the builder
  while it builds.

## The Merge Drivers

The merge drivers of the fleet, in buildkit: the six drivers of the `_ai` state repository and the two L1 drivers of
build artefacts. Git runs them from the global git configuration:

```text
"<buildkit>" :merge-driver <driver> %O %A %B %L %P
```

| Driver | Files (`_ai/.gitattributes`) | Merge |
| --- | --- | --- |
| `ai-yaml-smart` | todo files, extension configs | key by key: a collision goes to the side with the larger `updated`, else ours; `id`-lists by item `id`; every entry the merge does not touch keeps its text byte for byte |
| `ai-md-sections` | overview, deferred, open topics, references, progress, memory | by `##` section; a section both sides changed merged line by line, conflict markers inside it where both changed the same lines (exit 1) |
| `ai-trail` | live and summary trails | union by block, the longer body wins, sorted by time; a header inside fenced code is no header |
| `ai-block-history` | `compacted_history.md` | blocks by `created`, the larger `modified` wins |
| `ai-history-json`, `ai-history-md` | session histories | turns by timestamp, the longer one wins |

Exit 0 means merged (%A written with LF line endings) or ours kept; exit 1
leaves git's conflict markers.

The two L1 drivers never line-merge a build artefact: one side wins whole, and they always exit 0, so a build artefact
never blocks a merge. The skills' attributes file `tom_generated.gitattributes` (the global `core.attributesFile`)
binds them in every repository of the host.

| Driver | Files | Winner |
| --- | --- | --- |
| `generated-newer-wins` | `*.versioner.dart`, reflection and bridge output | the higher `buildNumber`, then the later build time (`buildTime`, else the `Generated by versioner at` line); else theirs |
| `pubspec-lock-last-changed` | an application's tracked `pubspec.lock` | the side whose content the newer commit (on any ref) wrote; a tie or a content no commit wrote takes theirs; the same answer in a merge and in a rebase |

On a peer of a fleet run (`TOM_FR_ROLE=peer`) theirs, the target, wins for both (the root's `repo_skills.md` § 2.4).

`buildkit :merge-drivers --register` writes the eight drivers into the global git configuration, run through this
buildkit's absolute path (`--command` names another, `-n` shows the lines; `--drivers a,b` only those); `--check`
registers them and probes each one by behaviour: a small three-way merge through the command line git runs, which must
keep both sides with LF for an `_ai` driver, the side with the higher build whole for `generated-newer-wins`, and
theirs whole for `pubspec-lock-last-changed` where no commit wrote either side. The fleet skills register the same
lines (their bash library through this command, the `:skill-*` commands directly), so a host keeps one set whichever
tool runs; a host whose buildkit predates the L1 drivers keeps the skills' Python drivers for them until its binaries
are updated.

## Running Other Tools

A pipeline step runs another tool in one of two ways:

- as a **nested tool**: listed under `nested_tools:` in `buildkit_master.yaml`
  (see [Nested Tool Wiring](#nested-tool-wiring)), so its commands run inside
  buildkit's traversal, e.g. `:d4rtgen`, `:astgen`, `:testkit`;
- as a **shell step**: `shell <command>`, run once per project with
  placeholders resolved (e.g. `shell dart compile exe %{file} -o ...`).

```yaml
core:
  - commands:
      - d4rtgen
      - shell echo "bridges generated for %{folder.name}"
```

---

## Git Operations

BuildKit provides comprehensive git repository management through both a low-level `:git` command and high-level specialized git tools.

### Git Traversal Modes

Git tools require explicit traversal order for correct operation with nested repositories:

| Flag | Short | Order |
| --- | --- | --- |
| `--inner-first-git` | `-i` | Deepest (innermost) repositories first |
| `--outer-first-git` | `-o` | Shallowest (outermost) repositories first |

**Choosing traversal mode:**

| Operation | Mode | Reasoning |
| --- | --- | --- |
| Commit/Push | Inner-first (`-i`) | Commit submodules first so parent records updated hashes |
| Pull/Sync | Outer-first (`-o`) | Pull parent first to get correct submodule refs |
| Checkout/Reset | Outer-first (`-o`) | Parent determines which submodule versions to use |

**Which repositories git mode walks:** with a `repos.yaml` at or above the start folder (or `--manifest <file>`),
the combined repository set: the root, the code, fork, ai and binaries entries of `repos.yaml` and the quest clones;
upstreams, unmanaged and tool-owned clones and unknown clones are left out, build skip markers hide nothing, and `-w`
runs each repository once (a test fixture workspace inside a repository is never run). Each repository carries the
branch it should be on (`%{repo.branch}`), which `:gitstatus` compares with. The classes and rules: tom_build_base's
`doc/cli_tools_navigation.md`, "The repository set from `repos.yaml`".

Without a `repos.yaml`: every git repository below the execution root, a submodule checkout (`.git` file) and an
independent clone (`.git` folder) alike, ordered by depth and, at the same depth, by path. It skips what project mode
skips: hidden folders, `ztmp/`, `_ai/`, `build/` and the other always-skipped folders, folders with `tom_skip.yaml` or
`buildkit_skip.yaml` (a repository holding one included) and nested workspaces (a `buildkit_master.yaml` below the
root). `--no-skip` walks into the marked folders and nested workspaces.

`--modules` / `--skip-modules` select repositories by a repository ID (the folder holding its `tom_repository.yaml`)
or by a name or path matched as whole path segments: `-m basics` selects `tom_ai/basics`, `-m tom_basics` does not
select `tom_basics_console`.

### Specialized Git Tools

These standalone tools provide purpose-built git operations:

| Tool | Default Mode | Purpose |
| --- | --- | --- |
| `gitstatus` | Either | Show each repository against its expected branch |
| `gitcommit` | Inner-first | Commit `--only <paths>` or `--all` |
| `gitpush` | Inner-first | Push the checked-out branch (never forced) |
| `gitpull` | Outer-first | Pull latest from all repositories |
| `gitbranch` | Inner-first | Branch management |
| `gittag` | Inner-first | Tag management |
| `gitclean` | Inner-first | Clean untracked files |
| `gitcheckout` | Outer-first | Checkout branches/tags |
| `gitreset` | Outer-first | Reset to specific state |
| `gitsync` | Outer-first | Fetch + merge/rebase |

**Standalone binaries auto-inject the recommended traversal flag** when not specified.

**Examples:**

```bash
# Check status of all repos
gitstatus
buildkit :gitstatus -i

# Commit every change in all repos, then push
buildkit :gitcommit -i -m "Fix bug" --all --push

# Pull all repos
gitpull
buildkit :gitpull -o

# Create feature branch everywhere
gitbranch --create feature/new-ui
```

> See [tools_user_guide.md — Git Tools](tools_user_guide.md#git-tools) for complete documentation.

### Git Scan Flag

The `--git-scan` (`-g`) flag tells BuildKit to discover all git repositories in the workspace instead of scanning for build projects. It searches:

- The workspace root directory
- Subdirectories under `xternal/` (external sub-workspaces)
- Subdirectories under `xternal_apps/` (external applications)

Both regular git repositories (`.git/` directory) and git submodules (`.git` file) are detected.

### The :git Command

Use the `:git` command with `--git-scan` to run git commands across all discovered repositories:

```bash
# Check status of all repositories
buildkit -g :git status --short

# Pull latest changes in all repositories
buildkit -g :git pull

# Show recent commits across all repos
buildkit -g :git log --oneline -3

# Fetch all remotes
buildkit -g :git fetch --all
```

Each repository's output is prefixed with its directory name for easy identification:

```text
________ Running :git status --short in (tom2)
 M _build/pubspec.yaml

________ Running :git status --short in (tom_module_basics)
 M tom_build_kit/bin/buildkit.dart

________ Running :git status --short in (tom_module_d4rt)
(clean)
```

The `--dry-run` (`-n`) and `--verbose` (`-v`) flags work with `:git`:

```bash
# Preview which repos would be affected
buildkit -g -n :git pull

# Verbose output with full git command details
buildkit -g -v :git status --short
```

**Get help:**

```bash
buildkit help :git
```

> **Note:** The `:git` command requires `--git-scan` (`-g`). Without it, BuildKit reports an error. Regular project scanning (`--scan`) is not relevant for git operations.

---

## Shell Commands

Shell commands are prefixed with `shell` and execute arbitrary shell commands:

```yaml
core:
  - commands:
      - shell rm -rf build/
      - shell echo "Build complete"
      - shell rsync -av dist/ server:/app/
```

> **Note:** The `shell` prefix is only valid in pipeline configuration. Direct `:shell` commands from the command line are not supported — use `shell` in a pipeline step instead.

### Variable Expansion

Shell commands support these variables:

| Variable | Description | Example |
| --- | --- | --- |
| `${project}` | Path to the current project directory | `/path/to/my_app` |
| `${root}` | Path to the workspace root directory | `/path/to/workspace` |
| `${current-platform-vs}` | VS Code platform format | `darwin-arm64` |
| `${current-os}` | Operating system | `macos`, `linux`, `windows` |

**Example:**

```yaml
core:
  - commands:
      - shell cp build/app ${root}/_bin/${current-platform-vs}/
```

### Environment Variables

Shell commands are executed with these environment variables set:

| Variable | Value |
| --- | --- |
| `BUILDKIT_PROJECT` | Current project path |
| `BUILDKIT_ROOT` | Workspace root path |
| `BUILDKIT_PLATFORM` | Current platform (VS Code format) |

### Multi-Line Shell Scripts

Instead of individual shell commands, you can write entire shell scripts using YAML literal block scalars (`|`). The script body follows the `shell` keyword on a new line:

```yaml
core:
  - commands:
      - |
        shell
        echo "Starting build..."
        mkdir -p build/output
        if [ -f "build/app" ]; then
          strip build/app
          echo "Binary stripped"
        fi
        echo "Build complete"
```

Multi-line shell scripts are executed as a single script via `sh -c`. All variable expansion (`${project}`, `${root}`, etc.) and environment variables (`BUILDKIT_PROJECT`, etc.) work the same as single-line shell commands.

> **Tip:** Use YAML literal block scalar `|` to preserve newlines exactly as written. The folded block scalar `>` collapses newlines into spaces and is not suitable for shell scripts.

### Stdin Piping

You can pipe multi-line content to a command's stdin using the `stdin` prefix. The first line specifies the command to run, and subsequent lines provide the stdin content:

```yaml
core:
  - commands:
      - |
        stdin dcli
        import 'dart:io';
        void main() {
          print('Hello from DartScript!');
          print('Platform: ${Platform.operatingSystem}');
        }
```

This executes `dcli` and pipes the Dart code to its standard input. Useful for:

- **DartScript execution** — pipe Dart scripts to `dcli` or `d4rt` for cross-platform scripting
- **Data processing** — pipe JSON/YAML content to processing tools
- **Code generation** — pipe template content to generators

**Important:** Variable expansion (`${project}`, etc.) is applied only to the command line (first line after `stdin`), not to the stdin content. This prevents conflicts with language-specific `$` syntax (e.g., Dart string interpolation).

```yaml
core:
  - commands:
      # Variables expanded in command, NOT in stdin body
      - |
        stdin myprocessor --output ${project}/build/result.txt
        Content that uses $dartVariable safely
        without BuildKit expanding it
```

**DCli --stdin mode:** You can also use stdin piping with `dcli --stdin` to execute inline Dart code without creating script files. DCli's `--stdin` mode auto-detects the input format (bare statements, main with no imports, or complete script):

```yaml
core:
  - commands:
      - |
        stdin dcli --stdin
        print("First line");
        print("Second line");
```

> **Note:** `stdin dcli --stdin` uses the **stdin piping mechanism** (shell command with piped input), while `:dcli` or `dcli` in pipeline commands uses the **built-in dcli command** with path resolution and file existence checking. They serve different purposes — stdin piping is for inline code, the built-in command is for script files.

---

## Platform Filtering

Steps can be filtered by platform to run only on specific operating systems or architectures:

```yaml
core:
  # Run on all platforms
  - commands:
      - buildkit :versioner

  # Run only on macOS
  - commands:
      - shell codesign --sign - build/app
    platforms:
      - macos

  # Run only on Linux x64
  - commands:
      - shell strip build/app
    platforms:
      - linux-x64

  # Run on all ARM64 platforms
  - commands:
      - shell echo "ARM64 build"
    platforms:
      - darwin-arm64
      - linux-arm64
```

### Platform Aliases

| Alias | Matches |
| --- | --- |
| `macos`, `darwin` | All macOS platforms |
| `linux` | All Linux platforms |
| `windows`, `win32` | All Windows platforms |
| `darwin-*` | Glob — all macOS architectures |
| `linux-*` | Glob — all Linux architectures |
| `*-arm64` | Glob — all ARM64 platforms |

---

## Options in Multi-Command Runs

When you chain commands, the global options (`--scan`, `--verbose`, `--dry-run`, ...) apply to every command of the run, wherever you write them, and the commands share one traversal. `buildkit -n :versioner :compiler` and `buildkit :versioner :compiler -n` are the same run. The same holds after a pipeline name: `buildkit test-simple --dry-run` is a dry run of the pipeline.

What a command can have for itself:

```bash
# --project / --exclude after a command narrow that command's projects
buildkit -s . :cleanup --project tom_* :compiler

# options the command declares itself go to that command
buildkit :versioner --version 9.9.9
```

An option cannot be taken away from one command. `-X-` (e.g. `-s-`, `-v-`, `-n-`) and `--name-` (e.g. `--scan-`) are refused before anything runs:

```text
$ buildkit -v :versioner :runner -v-
Error: -v-: per-command option suppression is not supported. The options of a run apply to all of its commands; run the command on its own without the option instead.
```

Run such a command on its own instead: `buildkit -v :versioner` and then `buildkit :runner`.

---

## Project Scanning

BuildKit can scan directories to find and process multiple projects:

```bash
# Scan current directory for projects
buildkit build --scan .

# Scan recursively (including nested projects)
buildkit build --scan . --recursive

# Short form
buildkit build -s . -r
```

### Scan Behavior

**Always skipped during scanning:**

- `.dart_tool`, `.git`, `.idea`, `.vscode`
- `build`, `node_modules`, `coverage`
- `.pub-cache`, `.pub`, `__pycache__`
- Hidden directories (starting with `.`)

**Skipped inside projects (with `--recursive`):**

- Source dirs: `bin`, `lib`, `src`
- Build dirs: `build`, `out`, `dist`
- Asset dirs: `assets`, `fonts`, `images`
- Platform dirs: `android`, `ios`, `macos`, `windows`, `linux`, `web`

### Exclusion Filters

BuildKit supports the same exclusion mechanisms as individual tools:

```bash
# Exclude by path glob
buildkit build -s . -r --exclude "zom_*"

# Exclude projects by name
buildkit build -s . -r --exclude-projects "_build"

# Exclude projects by path pattern
buildkit build -s . -r --exclude-projects "xternal/tom_module_basics/*"

# Combined
buildkit build -s . -r --exclude-projects "zom_*" --exclude-projects "core/*"
```

Projects with `buildkit_skip.yaml` are automatically skipped. Master YAML `navigation.exclude-projects` patterns are merged automatically.

---

## Configuration Hierarchy

BuildKit's pipeline execution is implemented by the shared base engine (`tom_build_base`). Pipelines are defined in the top-level `pipelines:` of the workspace's `buildkit_master.yaml` and, for one project, in the `pipelines:` of its `buildkit.yaml` (same steps and options; inside the project its pipeline wins over the workspace's of the same name). A project changes what a command does through its own `build:` / `test:` / `clean:` steps and tool sections.

**Pipeline option precedence** (command > invocation > pipeline-level):

| Priority | Source | Description |
| --- | --- | --- |
| 1 (highest) | **Step command-level options** | Options embedded inside a pipeline step's command entry; always win |
| 2 | **Invocation options** | Options passed directly on the command line (e.g. `buildkit --verbose build`) |
| 3 (lowest) | **Pipeline global-options** | Default options specified under `pipelines.<name>.global-options` |

`--verbose` and `--dry-run` always propagate to sub-workspace invocations and are never treated as disqualifying options.

**Multi-workspace traversal** is the default for an invocation of pipelines only; direct commands reach the sub-workspaces with `-w` (see [Sub-Workspace Handling](#sub-workspace-handling)). If disqualifying global options (e.g. `--root`, `--filter`, `--depth`, `--workspace`) are present at invocation time, sub-workspace traversal is skipped with a message:

```text
Skipped workspace: <directory>, global traversal option specified.
```

---

## Command Security

BuildKit enforces strict command security:

1. **Built-in commands** — Always allowed (`versioner`, `compiler`, etc.)
2. **Configured pipelines** — Pipeline names from `buildkit_master.yaml`
3. **Nested tools** — Listed under `nested_tools:` in `buildkit_master.yaml`
4. **Shell commands** — Only via `shell` prefix in pipeline configuration
5. **Everything else** — **Rejected** with an "Unknown command" error

Arbitrary shell commands cannot be executed via `:command` syntax. To run shell commands, use the `shell` prefix in a pipeline step.

---

## Examples

### Basic Build Pipeline

```yaml
buildkit:
  pipelines:
    build:
      core:
        - commands:
            - buildkit :versioner
            - buildkit :runner
            - buildkit :compiler
```

```bash
buildkit build
```

### Clean and Build with Dependencies

```yaml
buildkit:
  pipelines:
    clean:
      core:
        - commands:
            - buildkit :cleanup
            - shell rm -rf build/

    build:
      runBefore: clean
      core:
        - commands:
            - buildkit :versioner
            - buildkit :runner
            - buildkit :compiler
```

```bash
buildkit build    # Automatically runs clean first
```

### Cross-Platform Build with Code Signing

```yaml
buildkit:
  pipelines:
    build:
      core:
        - commands:
            - buildkit :versioner
            - buildkit :compiler

      postcore:
        # macOS code signing
        - commands:
            - shell codesign --sign - build/app
          platforms:
            - macos

        # Linux stripping
        - commands:
            - shell strip build/app
          platforms:
            - linux
```

### Running Multiple Tools Directly

```bash
# Generate version, run build_runner, then compile
buildkit :versioner :runner :compiler

# With arguments
buildkit :versioner --no-git :compiler --targets linux-x64
```

### Workspace-Wide Build

```bash
# Build all projects in workspace
buildkit build --scan . --recursive

# List the build pipeline's steps (nothing runs)
buildkit build --list

# List the projects :compiler would run on (nothing runs)
buildkit -s . -r --list :compiler

# Exclude test projects
buildkit build -s . -r --exclude-projects "zom_*"
```

### Pub Get Across Workspace

```bash
# Run dart pub get on all projects
buildkit :pubgetall

# Show only projects with errors
buildkit :pubgetall --errors

# Show projects with available updates
buildkit :pubgetall --updates
```

### Dry Run

```bash
# See what build would execute
buildkit -n build

# Dry-run a specific tool
buildkit -n :versioner --project _build

# Verbose dry-run of the full pipeline
buildkit -v -n build -s . -r
```

### DCli Script Execution

```bash
# Run a workspace-level script in every project (skips if file doesn't exist)
bk :dcli ~s/build_hook.dart

# Run a script from _scripts/bin/
bk :dcli ::poll_binaries

# Run per-project optional script
bk :dcli build_step.dart

# Run a Dart expression in every project
bk :dcli "print(DateTime.now())"

# Combine with other steps
bk :versioner :dcli ~s/pre_compile.dart :compiler
```

### DCli in Pipeline Configuration

```yaml
buildkit:
  pipelines:
    build:
      precore:
        - commands:
            - shell dcli ~s/build_hook.dart -no-init-source
      core:
        - commands:
            - buildkit :versioner
            - buildkit :compiler
      postcore:
        - commands:
            - shell dcli ~s/post_build.dart
```

### DCli via Stdin in Pipeline

```yaml
buildkit:
  pipelines:
    test-dcli:
      executable: true
      core:
        - commands:
            - |
              stdin dcli --stdin
              print("First line");
              print("Second line");
```

### Summary Output

After processing all projects, BuildKit prints a summary:

```text
============================================================
Build Kit Summary
============================================================
Projects processed: 12
Status: SUCCESS
```
