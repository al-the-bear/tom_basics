# CLI Tools and Workspace Navigation

This document describes the standard CLI patterns and workspace navigation options used by all Tom build tools.

## Related Documentation

- [Build Base User Guide](build_base_user_guide.md) — Comprehensive guide to implementing tools with `tom_build_base`
- [Modes and Placeholders](modes_and_placeholders.md) — Mode system and placeholder resolution
- [Tool Inheritance and Nesting](tool_inheritance_and_nesting.md) — Tool composition and wiring
- [Multi-Workspace Pipelines, Macros, and Defines](multiws_pipelines_macros_defines.md) — Pipeline execution, runtime macros, persistent defines

## Overview

Tom build tools share a consistent set of command-line options for workspace traversal.

Tools use the `ToolRunner` framework which handles all navigation, help, version commands, and argument parsing automatically based on `ToolDefinition`, `CommandDefinition`, and `OptionDefinition` declarations. The framework includes all the navigation options described below plus the `--modes`, `--nested`, and `--dump-definitions` options.

## Standard Commands

All Tom build tools support these command patterns:

### Help Command

```bash
<tool> help           # Show help
<tool> --help         # Show help
<tool> -h             # Show help (short form)
```

### Help Topics

Multi-command tools that use a `<tool>_master.yaml` provide built-in help topics for key features. Topics are accessible via:

```bash
<tool> help <topic>   # Show detailed help for a topic
```

**Built-in help topics (provided by `tom_build_base`):**

| Topic | Description |
| --- | --- |
| `placeholders` | All placeholder types (`%{...}`, `@[...]`, `@{...}`, `${...}`, `$VAR`) with examples |
| `defines` | Persistent key-value pairs in `<tool>_master.yaml`, `:define`, `:defines`, `:undefine` commands |
| `macros` | Runtime command-line shortcuts stored in `<tool>_macros.yaml`, `@macro` invocation |
| `pipelines` | Named multi-step workflows with `precore`/`core`/`postcore` phases, command prefixes |
| `wiring` | Nested tool integration via `nested_tools:` in `<tool>_master.yaml` |

**The `placeholders` topic** is available to ALL tools (single-command and multi-command). The remaining four topics (`defines`, `macros`, `pipelines`, `wiring`) are **only available to multi-command tools** that have a `<tool>_master.yaml` — they are auto-injected by `ToolRunner` at startup.

**Tool-specific help topics:** Individual tools can register additional help topics beyond the built-in ones. These appear alongside the built-in topics in help output.

The help output footer lists all available topics:

```text
Help topics:          <tool> help <topic>
  defines             Persistent key-value pairs for configuration placeholders
  macros              Runtime command-line shortcuts
  pipelines           Named multi-step build workflows
  placeholders        Variable substitution in configuration and commands
  wiring              Nested tool integration via declarative configuration
```

The `{TOOL}` placeholder in help topic content is automatically replaced with the current tool's name (e.g., `buildkit`, `testkit`).

### Version Command

```bash
<tool> version        # Show version
<tool> --version      # Show version
<tool> -version       # Show version (legacy)
```

## Execution Modes

Tom tools operate in two execution modes:

### Project Mode (Default)

When run without explicit navigation options, tools operate in **project mode**:

- Works from the current directory
- Automatically applies: `--scan . --recursive --build-order`
- Processes the current project and its subprojects

```bash
# These are equivalent in project mode:
astgen
astgen --scan . --recursive --build-order
```

### Workspace Mode

When navigation options are provided, tools operate in **workspace mode**:

- Triggered by: `-R`, `-s <path>` (where path ≠ "."), `-i`, or `-o`
- Does NOT auto-apply defaults
- Processes exactly what you specify

```bash
# Workspace mode examples:
astgen -R                    # From detected workspace root
astgen -R /path/to/workspace # From specified workspace
astgen -s packages/          # Scan specific directory
astgen -i                    # Inner-first git mode
```

## Navigation Options

### Scanning and Traversal

| Option | Abbr | Description |
| --- | --- | --- |
| `--scan=<path>` | `-s` | Scan directory for projects; several roots comma-separated (`-s tom_ai/basics,tom_ai/devops`), each visited, a project once |
| `--recursive` | `-r` | Also scan inside projects for nested projects (e.g. `test/` fixtures); folders without a `pubspec.yaml` are always scanned |
| `--build-order` | `-b` | Sort projects in dependency build order (`dependencies` only by default) |
| `--include-dev` | | Also order by `dev_dependencies` |
| `--exclude-dev` | | Leave `dev_dependencies` out of build-order sorting (the default; wins over `--include-dev`) |
| `--project=<pattern>` | `-p` | Project(s) to run (comma-separated, globs supported) |
| `--group=<name>` | | Only the projects of these groups (comma-separated or repeated; see below) |
| `--nature=<name>` | | Only the projects with one of these natures, detected or custom (comma-separated or repeated; see below) |
| `--allow-empty` | | Succeed even if a `--project`, `--group` or `--nature` selector matches nothing |

#### A `--project` selector that matches nothing is an error

Every `--project` pattern — whether it names a project id, a project name, a
folder-name glob, or a path — is checked against the projects that were actually
scanned. A pattern that matches none of them fails the run with a non-zero exit
code, naming both the pattern and the root it was searched under:

```text
Error: --project selector matched no project: 'core/tom_core_d4rt' (scanned /ws)
Use --allow-empty if matching nothing is intended.
```

Nothing is executed in that case, not even the projects that *did* match: the
selection is not the one that was asked for, so a partial run would be worse
than none. Each unmatched pattern is reported individually, so a typo hidden in
an otherwise valid list is caught rather than silently dropped.

The check looks at the **scanned** projects, before `--exclude-projects` and the
other filters are applied. `--project a --exclude-projects a` is therefore an
empty selection but not an unmatched selector: `a` exists and was named
correctly, and the run succeeds having done nothing.

Pass `--allow-empty` when matching nothing is intended — typically a shared
script that uses a selector as an "if present" filter across workspaces that do
not all contain the project.

#### Groups (`--group`)

Groups are derived from the directory walk; no file lists them. A project
belongs to every group among the directories from the project itself up to the
execution root:

- **a git repository** (a `.git` directory, or the `.git` file of a submodule
  checkout) is a group named by its folder name and by its path relative to the
  execution root: `--group basics` and `--group tom_ai/basics` both select the
  projects of the `tom_ai/basics` repository;
- **a directory holding `buildkit_group.yaml`** is a group named by the file's
  `name:`, or by its folder name when the file names none:

```yaml
# app_webwork/reusable/buildkit_group.yaml
name: reusable_ui
```

`--group a,b` selects the union of the groups; together with `--project` both
must hold. A `--group` name that no scanned project belongs to fails the run
like an unmatched `--project` selector (`--allow-empty` accepts it). `--group`
is a global option and may stand before or after the command name.

#### Natures (`--nature`)

`--nature a,b` selects the projects that have one of the natures, by the names
`buildkit :projects --json` lists: the detected ones (`flutter`, `dart_package`,
`dart_console`, `dart`, `typescript`, `python`, `go`, `rust`, `c`, `cpp`, ...,
`git`, `buildkit`, `vscode_extension`) and the custom natures a project declares
in its `buildkit.yaml`:

```yaml
# tom_ai/core/tom_core_server/buildkit.yaml
natures: [tom-framework, tom-server]
```

A custom nature selects nothing unless a selector names it. Together with
`--project` or `--group` all must hold; a `--nature` no scanned project has
fails the run like an unmatched `--project` selector (`--allow-empty` accepts
it).

### Workspace Root

| Option | Abbr | Description |
| --- | --- | --- |
| `--root` | `-R` | Bare: auto-detect workspace root |
| `--root=<path>` | `-R` | Use specified path as workspace root |
| `--workspace-recursion` | `-w` | Also run in the nested workspaces (folders with their own `buildkit_master.yaml`) the traversal skips: the tool shells out to each with the run's arguments (without the scan roots); for a mixed command+pipeline invocation the pipelines delegate too (pipeline-only invocations recurse by default). A tool declares it (buildkit does). |

**Workspace detection:** the workspace root is the nearest directory at or above
the current one that holds `buildkit_master.yaml`. Nothing else marks a
workspace. Outside a workspace, a bare `-R` and the default execution root are
the current directory.

### Git Repository Traversal

| Option | Abbr | Description |
| --- | --- | --- |
| `--inner-first-git` | `-i` | Scan git repos, process innermost (deepest) first |
| `--outer-first-git` | `-o` | Scan git repos, process outermost (shallowest) first |
| `--top-repo` | `-T` | Find topmost git repo by traversing up (requires `-i` or `-o`) |
| `--modules` | `-m` | Repositories to include (see below) |
| `--skip-modules` | | Repositories to exclude (see below) |
| `--manifest <file>` | | The `repos.yaml` the repository set is built from (default: the one at or above the start folder) |

`--modules` and `--skip-modules` select repositories by path, so an independent clone (a `.git` directory) is
selected like a submodule checkout. Each value is one of:

- a **repository ID** or configured `name:` from a `tom_repository.yaml` (case-insensitive): the folder holding that
  file and everything below it (`-m BAS`, `-m WEBWK` for `app_webwork`, whose name is `webwork`);
- a **name or path**, compared with whole path segments, case-insensitive: `-m basics` selects `tom_ai/basics`,
  `-m xternal/tom_dcli` that run of segments; `-m tom_basics` does not select `tom_basics_console`.

A submodule checkout also matches by its submodule name. `%{git.isSubmodule}` says whether `.git` is a file (a
submodule checkout or a worktree); it is information only, and neither the filters nor the order depend on it.

**Use cases:**

- `-i`: For commit/push operations (leaf repos first)
- `-o`: For pull/fetch operations (parent repos first)
- `-T`: Find and operate on the parent repository containing the current directory

#### The repository set from `repos.yaml`

When a `repos.yaml` (the root's repository manifest) is at or above the start folder, or `--manifest` names one, git
mode works on the **combined repository set**: the entries of `repos.yaml` for this host and every clone found on
disk below the folder holding it, each in its class:

| Class | What | Git mode |
| --- | --- | --- |
| entry | the root (`root:`), and an entry of `repos.yaml` that is on disk | included, but `kind: upstream` is skipped |
| quest clone | a clone inside `_ai/quests/` | included |
| unmanaged | a clone at a path under `unmanaged:` | skipped |
| tool-owned | a run worktree under `.worktrees/`, a bare `_ai/.quest-repos/*.git` | skipped |
| unknown | any other clone on disk | skipped |
| missing | an entry for this host (`hosts:`) that is not on disk | – |

- `_ai` is a repository of the set (it stays out of project mode); the workspace folders' `_ai` links are not
  followed. Hidden folders (but `.worktrees/` and `_ai/.quest-repos/`), folders with `@` in their name (feature
  worktrees beside their main clone), `ztmp/`, `build/`, `node_modules/` and the other always-skipped folders are
  never looked at.
- Build skip markers (`tom_skip.yaml`, `{basename}_skip.yaml`) do not hide a repository: `repos.yaml` decides.
- The host is `TOM_REPOS_HOST`, else `.tom/machine_id` at the root, else derived from the host name (as `wssetup`).
- **Nested workspaces:** the run stops at a repository below the start folder that holds a workspace of its own
  (`{basename}_master.yaml`); `-w` runs the command there. A workspace folder inside a repository that is not a
  repository itself (a test fixture) is no boundary, so `-w` never processes a repository twice.
- **The expected branch:** each repository carries its entry: kind, branch, pin, URL and the branch it should be on
  (the entry's `branch:`, `root.branch`, for a quest clone its descriptor `_ai/quest_repos/<id>.quest.yaml`, else
  the clone's own `quest.yaml`: the `branch` of a repo quest (default `main`), `quest/<id>` of a multi-quest one). Executors read it as `CommandContext.repo`; `:execute` and pipelines
  as `%{repo.kind}`, `%{repo.class}`, `%{repo.branch}`, `%{repo.pin}`, `%{repo.url}`, `%{repo.path}` and
  `%{repo.exists?(..):(..)}`.
- A run started inside an unmanaged clone or a scratch folder below the root (the workspace clone, a test fixture
  under `.dart_tool/` or `ztmp/`) is a tree of its own: it walks the folders as without `repos.yaml`.
- An invalid `repos.yaml` stops the run, naming every problem. A key the reader does not know (a newer format's, or
  your own) is no problem: it is passed over and listed in `ReposManifest.notes`; so is a `version:` above 1.

The `:ws-*` commands take the whole tree from the folder holding `repos.yaml`: `RepoSet.discover(start)` and
`RepoSet.members` (every class), `RepoSet.scope(root, stopAtWorkspaces: false)` for the git set.

#### Without `repos.yaml`

Git mode skips what project mode skips: hidden folders, folders with `@` in their name and the
[always-skipped folders](#always-skipped-folders) (`ztmp`, `_ai`, `build`, ...), folders holding a
[skip file](#skip-files) with everything below them (a repository holding one is not listed), and nested
workspaces (a `{basename}_master.yaml` below the execution root). `--no-skip` lists the marked folders and the
nested workspaces; rooting the run in a nested workspace (`-R`) lists its repositories. With a `repos.yaml`,
`--no-skip` makes the run go on into the nested workspaces.

The `--top-repo` flag traverses upward from the current directory to find the topmost git repository. It requires a git traversal mode (`-i` or `-o`) to be specified. This is useful when running from a nested subdirectory and you want to operate on the containing repository hierarchy.

```bash
# From inside a submodule, find all repos from the top
gitstatus -T -i
gitcommit -T -i -m "Update all"
```

### Modes

| Option | Abbr | Description |
| --- | --- | --- |
| `--modes=<mode>` | | Active modes for mode-specific defines (e.g., `DEV,CI`) |

Modes activate mode-specific configuration sections. They affect define resolution, pipeline behavior, and any mode-prefixed YAML keys. See [Modes and Placeholders](modes_and_placeholders.md) for the full specification.

```bash
buildkit --modes=DEV :compiler     # Use DEV-prefixed defines/options
buildkit --modes=CI,RELEASE :build # Multiple modes, applied left-to-right
buildkit --modes= :compiler        # Explicitly disable all modes
```

### Exclusion Patterns

| Option | Abbr | Description |
| --- | --- | --- |
| `--exclude=<glob>` | `-x` | Exclude patterns (path-based globs) |
| `--exclude-projects=<pattern>` | | Exclude projects by name or path |
| `--recursion-exclude=<glob>` | | Exclude patterns during recursive scan |

**Pattern syntax:**

- `*` matches any characters except `/`
- `**` matches any characters including `/`
- Can be specified multiple times

```bash
# Examples:
astgen -R -x '**/test/**' -x '**/example/**'
astgen --exclude-projects='zom_*,test_*'
astgen --recursion-exclude='**/.git/**,**/node_modules/**'
```

### V2 Framework Options

These options are part of `commonOptions` in the V2 `ToolRunner` framework and are available to all V2 tools:

| Option | Abbr | Description |
| --- | --- | --- |
| `--verbose` | `-v` | Enable verbose output |
| `--dry-run` | `-n` | Show what would be done without executing |
| `--list` | `-l` | Run nothing: alone, list the commands and pipelines; with a command, the projects it would run on; with a pipeline name, its steps |
| `--test` | | Include test projects in traversal |
| `--test-only` | | Process only test projects |
| `--no-skip` | | Ignore skip markers (`tom_skip.yaml`, `<tool>_skip.yaml`); the [always-skipped folders](#always-skipped-folders) stay skipped |
| `--nested` | | Run in nested mode (skip traversal, single-project execution) |
| `--dump-definitions` | | Dump complete tool definition as YAML |

**`--nested`** is used by host tools when delegating to nested tools. It tells the tool to skip its own traversal and wiring, and execute directly in the current directory. End users typically don't use this flag directly.

**`--dump-definitions`** serializes the tool's complete definition — all commands, options, nature requirements, and features — as YAML. This is used by host tools for auto-discovery during [nested tool wiring](tool_inheritance_and_nesting.md).

### Projects at once (`--jobs`)

A command whose projects are independent of each other declares
`CommandDefinition(parallel: true)` (buildkit's `:pubget`, `:pubgetall`,
`:pubupdate`, `:pubupdateall`). ToolRunner then runs up to `--jobs <n>` of its
projects at once — by default the CPU count, at most 8; `--jobs 1` runs them one
after another. What a project prints is held back and printed in one piece when
the project is done, so the lines of projects running at once never interleave;
the results keep the traversal order. A run of several commands runs folders at
once only when every command in it is parallel; every other command, and
`--list`, keeps the traversal (build) order.

### Timing

`runToCompletion` ends with a **Timing** section in the run summary: per command
the projects it ran on, their summed time and the three slowest, then the
run's total and how much of it was startup and traversal. A pipeline prints its
own `=== Pipeline <name>: timing ===` block with each command's time.

### Tools that visit no projects

A single-command tool whose features have neither project nor git traversal
(`NavigationFeatures.minimal`), such as a daemon or a server, runs its
executor's `executeWithoutTraversal` once in the current directory; it gets
`--help`, `--version` and option parsing from ToolRunner all the same. An
executor that does not implement `executeWithoutTraversal` (a tool that works
on the package it is run in, such as dart-editor-bundler) has `execute` run on
the current directory as its project instead. A short
form a tool declares for its own global options (`-p` for `--port`) means that
option even where a navigation option has the same letter.

### Options and commands

The navigation and framework options of a run apply to all of its commands, wherever they stand: `buildkit -n :versioner :compiler` and `buildkit :versioner :compiler -n` are the same run, and the commands share one traversal. Only `--project` / `--exclude` written after a command narrow that one command's projects; options a command declares itself go to that command. An option written after a pipeline name counts like one before it (`buildkit test-simple --dry-run` is a dry run).

There is no way to take an option away from one command. `-X-` (one letter, e.g. `-s-`, `-v-`) and `--name-` (e.g. `--scan-`) are refused with an error before anything runs, rather than read as an option with the value `-`; run that command on its own without the option instead. A value ending in a dash is still a value: `-sdir-` scans `dir-`. `CliArgs.argumentErrors` holds the refusals for a caller that parses arguments itself.

An option that takes one value is given once. Given twice — `-s a -s b`, `-R x -R y`, `--config` twice, a command's own one-value option twice in that command — the run is refused before anything runs, with an error naming the option and both values (`` `--scan` given twice (`a`, then `b`) ``), even when both values are the same. Several scan roots are written once, comma-separated: `--scan a,b`. Options that take several values (`--project`, `--exclude`, `--exclude-projects`, `--recursion-exclude`, `--group`, `--nature`, `--modes`, a declared multi option) may be repeated, and so may flags; the same one-value option in two different commands of a run (`:a --out x :b --out y`) is one value each.

A command may be given more than once in a run, and each occurrence runs with its own arguments: `tomspecs :spec-validate a.yaml :spec-validate b.yaml --root-type RSP` validates `a.yaml`, then `b.yaml` with `--root-type RSP`. The options and positionals written after an occurrence (up to the next command) are that occurrence's alone; its one-value options count once per occurrence, so `:a --out x :a --out y` is no repetition, while `--out` twice after one `:a` is refused as above. A command that visits projects runs once per occurrence in each project, in the order given, and its end-of-run summary (`afterTraversal`) runs once. For an executor, `CliArgs.commandOccurrences` holds each occurrence's arguments in the order of `commands`, and `CliArgs.forOccurrence(i)` is the run as occurrence `i` sees it (ToolRunner hands each occurrence that view); `commandArgs` keeps one entry per command name, the last occurrence's.

## Implementation Guide

### Adding Navigation to Your Tool

There are two approaches for implementing navigation:

1. **ProjectNavigator** (recommended) — Unified navigation with configurable features
2. **Manual discovery** — Use `ProjectDiscovery` directly for custom control

### Using ProjectNavigator (Recommended)

```dart
import 'dart:io';
import 'package:args/args.dart';
import 'package:tom_build_base/tom_build_base.dart';

void main(List<String> args) async {
  // 1. Check for help/version commands first
  if (isHelpCommand(args)) {
    _printUsage();
    return;
  }
  if (isVersionCommand(args)) {
    print('MyTool $version');
    return;
  }

  // 2. Preprocess args for bare -R detection
  final (processedArgs, bareRoot) = preprocessRootFlag(args);

  // 3. Create parser with tool-specific options
  final parser = ArgParser()
    ..addOption('config', abbr: 'c', help: 'Config file path')
    ..addFlag('verbose', abbr: 'v', help: 'Verbose output')
    ..addFlag('help', abbr: 'h', negatable: false, help: 'Show help');
  
  // 4. Add standard navigation options
  addNavigationOptions(parser);

  // 5. Parse arguments
  final results = parser.parse(processedArgs);
  
  if (results['help'] as bool) {
    _printUsage();
    return;
  }

  final verbose = results['verbose'] as bool;

  // 6. Parse navigation options
  final navArgs = parseNavigationArgs(results, bareRoot: bareRoot);
  
  // 7. Resolve execution root
  final executionRoot = resolveExecutionRoot(
    navArgs,
    currentDir: Directory.current.path,
  );

  // 8. Apply defaults if needed
  final effectiveNavArgs = navArgs.withDefaults();

  // 9. Create navigator with tool-specific config
  final navigator = ProjectNavigator(
    config: NavigationConfig(
      usePathExclude: true,
      useNameExclude: true,
      useModulesFilter: true,
      useRecursionExclude: true,
      useSkipFiles: true,
      useMasterConfigDefaults: true,
      useBuildOrder: effectiveNavArgs.buildOrder,
      useGitTraversal: true,
      projectFilter: _isValidProject,  // Optional: custom filter
    ),
    verbose: verbose,
  );

  // 10. Navigate to find projects
  final result = await navigator.navigate(
    effectiveNavArgs,
    basePath: executionRoot,
  );

  if (result.hasError) {
    stderr.writeln('Error: ${result.errorMessage}');
    exit(1);
  }

  // 11. Process projects
  for (final project in result.paths) {
    await processProject(project);
  }
}

bool _isValidProject(String dirPath) {
  return File('$dirPath/pubspec.yaml').existsSync();
}

void _printUsage() {
  print('MyTool - Does something useful');
  print('');
  print('Usage:');
  print('  mytool [options]');
  print('  mytool help');
  print('  mytool version');
  print('');
  print('Tool Options:');
  print('  -c, --config=<path>  Config file path');
  print('  -v, --verbose        Verbose output');
  print('  -h, --help           Show help');
  print('');
  printNavigationOptionsHelp();
}
```

### Using ProjectDiscovery (Manual Approach)

```text

### Generating Consistent Help Output

Use the helper functions to ensure consistent help text:

```dart
void _printUsage(ArgParser parser) {
  // Print header
  for (final line in getToolHelpHeader(
    toolName: 'Astgen',
    toolDescription: 'Converts Dart source files to serialized AST YAML files',
    usagePatterns: [
      'astgen [options]',
      'astgen help',
      'astgen version',
    ],
  )) {
    print(line);
  }

  // Print tool-specific options
  print('Tool Options:');
  print(parser.usage);  // ArgParser's built-in usage
  print('');

  // Print navigation options
  printNavigationOptionsHelp();

  // Print footer with examples
  for (final line in getToolHelpFooter(toolName: 'astgen')) {
    print(line);
  }
}
```

## API Reference

### Functions

| Function | Description |
| --- | --- |
| `isHelpCommand(args)` | Check if first arg is a help command |
| `isVersionCommand(args)` | Check if first arg is a version command |
| `addNavigationOptions(parser)` | Add standard navigation options to ArgParser |
| `preprocessRootFlag(args)` | Detect bare `-R` and preprocess for parsing |
| `parseNavigationArgs(results, bareRoot)` | Parse navigation options from ArgResults |
| `resolveExecutionRoot(navArgs, currentDir)` | Resolve workspace root based on nav args |
| `findWorkspaceRootOrNull(startPath)` | The nearest directory at or above `startPath` holding `buildkit_master.yaml`, or null |
| `findWorkspaceRoot(startPath)` | Deprecated: the same, falling back to `startPath` |
| `isWorkspaceBoundary(dirPath)` | Check if directory has buildkit_master.yaml |
| `printNavigationOptionsHelp()` | Print navigation options help to stdout |
| `getNavigationOptionsHelpLines()` | Get navigation options help as list of strings |
| `getToolHelpHeader(...)` | Generate standard tool help header |
| `getToolHelpFooter(toolName)` | Generate standard tool help footer |

### Navigation Classes

| Class | Description |
| --- | --- |
| `ProjectNavigator` | Unified project navigation with configurable features |
| `NavigationConfig` | Configuration for which features to enable |
| `NavigationDefaults` | Navigation defaults loaded from master config |
| `NavigationResult` | Result container with paths and metadata |
| `WorkspaceNavigationArgs` | Parsed navigation options container |
| `ExecutionMode` | Enum: `project` or `workspace` |

### NavigationConfig Properties

| Property | Type | Default | Description |
| --- | --- | --- | --- |
| `usePathExclude` | `bool` | `true` | Apply `--exclude` patterns |
| `useNameExclude` | `bool` | `true` | Apply `--exclude-projects` patterns |
| `useModulesFilter` | `bool` | `true` | Apply `--modules` filter |
| `useRecursionExclude` | `bool` | `true` | Apply `--recursion-exclude` |
| `useSkipFiles` | `bool` | `true` | Skip dirs with `tom_skip.yaml` or `{basename}_skip.yaml` |
| `useMasterConfigDefaults` | `bool` | `true` | Load defaults from `{basename}_master.yaml` |
| `useBuildOrder` | `bool` | `true` | Sort by dependency order |
| `useGitTraversal` | `bool` | `true` | Support git-based traversal |
| `projectFilter` | `Function?` | `null` | Custom project filter callback |

### Skip Files

Skip files allow directories to be excluded from tool processing without command-line options.

| Skip File | Scope | Description |
| --- | --- | --- |
| `tom_skip.yaml` | **Global** | Skips directory for ALL tools |
| `{basename}_skip.yaml` | **Tool-specific** | Skips directory for one tool only |

**Tool-specific skip files:**

| Tool | Skip file |
| --- | --- |
| `buildkit` | `buildkit_skip.yaml` |
| `testkit` | `testkit_skip.yaml` |
| `issuekit` | `issuekit_skip.yaml` |
| `linkkit` | `linkkit_skip.yaml` |

**Resolution order:** When scanning a directory, tools check for:

1. `tom_skip.yaml` — if present, skip for ALL tools
2. `{basename}_skip.yaml` — if present, skip for this tool only

**Skip file format:** The file can be empty (presence is sufficient) or contain optional skip reasons:

```yaml
# Optional skip reason
reason: "Legacy project, not actively maintained"
```

### Always-Skipped Folders

Some folder names never hold a project to process, at any depth and for every tool:
`kAlwaysSkipDirectories` (`workspace_utils.dart`) — `.dart_tool`, `.git`, `.idea`, `.vscode`, `build`,
`node_modules`, `coverage`, `.pub-cache`, `.pub`, `__pycache__`, `.fvm`, `ztmp` (scratch copies of projects, with
stale constraints) and `_ai` (the AI state mount, symlinked or not). The traversal (`FolderScanner`) and
`scanForDartProjects` never descend into them, nor does git mode (`GitRepoFinder.findAll`), so a nested `ztmp/<copy>/pubspec.yaml` is not discovered, pub-updated
or built. No skip file is needed for them, and `--no-skip` does not reach them: it lifts skip markers only.

**Folders skipped by name.** Besides these names, two kinds of folder are left out by every walk of tom_build_base
(`isSkippedFolderName`, `workspace_utils.dart`): hidden folders (`.…`), and every folder with `@` in its name, a
feature worktree beside its main clone (`<main clone folder>@<branch>`, e.g. `vscode@fix-issue-42`), which is a
second copy of that clone's projects and links to the clones inside it. The traversal (`FolderScanner`), git mode
(`GitRepoFinder`), `scanForDartProjects`, the nested-workspace walk of pipelines, the package search
(`prefixedPackagesIn`), the repository set (`RepoSet`) and the repository id lookup all share the rule, so a walk
from the root sees each project once and a worktree needs no skip file; `--no-skip` does not enter them either. A
walk started inside such a folder (`dart analyze`, `testkit :test` or `buildkit` run in a worktree) works on it
as usual: the rule is for the folders a walk enters, not the one it starts in.

In git mode over a `repos.yaml` `_ai` is no longer skipped (it is a repository of the set). In project mode, with a
`repos.yaml` at or above the scan, every `kind: upstream` entry (a third-party project pinned to a SHA) is skipped
too, without a marker file (`upstreamPaths`).

### NavigationResult Properties

| Property | Type | Description |
| --- | --- | --- |
| `paths` | `List<String>` | Discovered project or repo paths |
| `isGitMode` | `bool` | True if git traversal was used |
| `hasError` | `bool` | True if an error occurred |
| `errorMessage` | `String?` | Error message if `hasError` is true |

### WorkspaceNavigationArgs Properties

| Property | Type | Description |
| --- | --- | --- |
| `scan` | `String?` | Scan directory path |
| `recursive` | `bool` | Descend into projects for nested ones (containers are always scanned) |
| `buildOrder` | `bool` | Sort by dependency order |
| `project` | `String?` | Project pattern(s) |
| `root` | `String?` | Explicit workspace root path |
| `bareRoot` | `bool` | True if bare `-R` was used |
| `workspaceRecursion` | `bool` | Shell out to sub-workspaces |
| `innerFirstGit` | `bool` | Inner-first git traversal |
| `outerFirstGit` | `bool` | Outer-first git traversal |
| `topRepo` | `bool` | Find topmost git repo by traversing up |
| `exclude` | `List<String>` | Exclude patterns |
| `excludeProjects` | `List<String>` | Excluded project names/paths |
| `recursionExclude` | `List<String>` | Recursion exclude patterns |
| `executionMode` | `ExecutionMode` | Computed: project or workspace |
| `isWorkspaceMode` | `bool` | True if in workspace mode |
| `isProjectMode` | `bool` | True if in project mode |

### WorkspaceNavigationArgs Methods

| Method | Description |
| --- | --- |
| `withDefaults()` | Apply default scan/recursive/build-order if no explicit nav |
| `copyWith(...)` | Create modified copy |

## Tools Using This System

All these tools share identical navigation options:

| Tool | Package | Purpose | V2 |
| --- | --- | --- | --- |
| `buildkit` | tom_build_kit | Pipeline orchestration | Yes |
| `versioner` | tom_build_kit | Version file generation | — |
| `compiler` | tom_build_kit | Cross-platform compilation | — |
| `cleanup` | tom_build_kit | Clean generated files | — |
| `runner` | tom_build_kit | Build_runner wrapper | — |
| `bumpversion` | tom_build_kit | Bump pubspec versions | — |
| `dependencies` | tom_build_kit | Dependency tree visualization | — |
| `buildsorter` | tom_build_kit | Build order sorting | — |
| `testkit` | tom_test_kit | Test result tracking | Yes |
| `issuekit` | tom_test_kit | Issue tracking | Yes |
| `linkkit` | tom_test_kit | Link validation | Yes |
| `astgen` | tom_d4rt_astgen | AST serialization | — |
| `d4rtgen` | tom_d4rt_generator | D4rt bridge generation | — |

Tools marked **V2** use the `ToolRunner` framework with `ToolDefinition`-based configuration, automatic help generation, and support for help topics, modes, macros, defines, and pipelines.
