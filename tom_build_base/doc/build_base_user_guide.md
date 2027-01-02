# Tom Build Base User Guide

This guide explains how to use `tom_build_base` to create CLI tools that integrate with Tom workspace configuration patterns.

## Related Documentation

- [CLI Tools Navigation](cli_tools_navigation.md) — Standard navigation options, help topics, execution modes
- [Modes and Placeholders](modes_and_placeholders.md) — Mode system and all placeholder types
- [Multi-Workspace Pipelines, Macros, and Defines](multiws_pipelines_macros_defines.md) — Pipeline execution, runtime macros, persistent defines
- [Tool Inheritance and Nesting](tool_inheritance_and_nesting.md) — Tool composition and nested tool wiring

---

## Overview

`tom_build_base` provides a declarative CLI tool framework for building workspace tools.

### Tool Framework

The declarative tool framework based on `ToolDefinition`, `CommandDefinition`, `OptionDefinition`, and `ToolRunner`. Features:

- **Declarative tool definition** — Define tools, commands, and options as immutable data structures
- **Automatic help generation** — `--help`, `help <command>` (also `help :<command>`, an alias or an unambiguous prefix; the same text as `:<command> --help`), `help <topic>` with consistent formatting
- **Built-in traversal** — Project and git traversal handled by the framework
- **Pipelines, macros, defines** — Multi-command tools get pipelines, runtime macros, and persistent defines automatically
- **Nested tool wiring** — Declarative integration of external tool binaries
- **Help topics** — Built-in topics (defines, macros, pipelines, placeholders, wiring) auto-injected for multi-command tools
- **Folder natures** — Type-safe project classification (DartProject, GitRepo, FlutterProject, etc.)
- **Console markdown** — Zone-based ANSI markdown rendering for all output

### Utility Classes

Standalone utility classes used by tools for configuration loading and process execution:

- **Configuration loading** — `TomBuildConfig` for reading `buildkit.yaml` and `buildkit_master.yaml`
- **Process execution** — `ProcessRunner` for running external processes with logging
- **YAML utilities** — `yamlToMap()`, `yamlListToList()`, `toStringList()` for converting YAML nodes

## Installation

```yaml
dependencies:
  tom_build_base: ^2.6.0
```

```dart
import 'package:tom_build_base/tom_build_base.dart';

// Or for explicit V2 import (same content):
import 'package:tom_build_base/tom_build_base_v2.dart';
```

---

## Tool Framework

The tool framework lets you define tools declaratively. The framework handles argument parsing, help generation, traversal, mode/placeholder resolution, pipelines, macros, defines, and nested tool wiring.

### Core Classes

| Class | Purpose |
| --- | --- |
| `ToolDefinition` | Declares tool name, version, mode, commands, options, features |
| `CommandDefinition` | Declares a command with options, nature requirements, aliases |
| `OptionDefinition` | Declares a CLI option (flag, option, or multi-option) |
| `ToolRunner` | Parses args, handles traversal, dispatches to executors |
| `CommandExecutor` | Abstract class for command execution logic |
| `CommandContext` | Context passed to executors (path, natures, traversal info) |
| `HelpTopic` | Named help topic with summary and content |
| `ToolResult` / `ItemResult` | Execution result containers |

### Defining a Tool

```dart
import 'package:tom_build_base/tom_build_base_v2.dart';

const myTool = ToolDefinition(
  name: 'mytool',
  description: 'My custom build tool',
  version: '1.0.0',
  mode: ToolMode.multiCommand,  // or singleCommand, hybrid
  features: NavigationFeatures(
    projectTraversal: true,
    gitTraversal: false,
    recursiveScan: true,
    verbose: true,
  ),
  globalOptions: [
    OptionDefinition.flag(
      name: 'force',
      abbr: 'f',
      description: 'Force operation without confirmation',
    ),
  ],
  commands: [
    CommandDefinition(
      name: 'build',
      description: 'Build the project',
      aliases: ['b'],
      options: [
        OptionDefinition.option(
          name: 'target',
          abbr: 't',
          description: 'Build target platform',
        ),
      ],
      requiredNatures: {DartProjectFolder},
    ),
    CommandDefinition(
      name: 'clean',
      description: 'Clean build artifacts',
      aliases: ['c'],
    ),
  ],
  helpTopics: [
    HelpTopic(
      name: 'config',
      summary: 'Configuration file format',
      content: 'Detailed help content here...',
    ),
  ],
);
```

### Tool Modes

| Mode | Description | Example |
| --- | --- | --- |
| `ToolMode.multiCommand` | Tool has named sub-commands (`:build`, `:clean`) | `buildkit`, `testkit` |
| `ToolMode.singleCommand` | Tool has one implicit command | `astgen`, `d4rtgen` |
| `ToolMode.hybrid` | Multi-command with a default single-command mode | |

### Navigation Features

`NavigationFeatures` controls which traversal capabilities are enabled:

| Feature | Default | Description |
| --- | --- | --- |
| `projectTraversal` | `true` | Project scanning and discovery |
| `gitTraversal` | `false` | Git repository traversal (`-i`, `-o`, `-T`) |
| `recursiveScan` | `true` | Recursive directory scanning (`-r`) |
| `interactiveMode` | `false` | TUI/interactive mode support |
| `dryRun` | `false` | Dry-run mode (`-n`) |
| `jsonOutput` | `false` | JSON output mode |
| `verbose` | `true` | Verbose output (`-v`) |

Predefined configurations: `NavigationFeatures.all`, `NavigationFeatures.minimal`, `NavigationFeatures.projectTool`, `NavigationFeatures.gitTool`.

### Defining Options

```dart
// Flag (boolean)
OptionDefinition.flag(
  name: 'verbose',
  abbr: 'v',
  description: 'Enable verbose output',
  negatable: false,
)

// Option (single value)
OptionDefinition.option(
  name: 'config',
  abbr: 'c',
  description: 'Config file path',
  valueName: 'path',
  mandatory: false,
)

// Multi-option (repeated values)
OptionDefinition.multi(
  name: 'tags',
  description: 'Tags to include',
  valueName: 'tag',
)
```

### Commands without the colon, and `--`

A tool whose command line is not a walk over projects can let its commands
be named without the `:` prefix and pass a command line on:

```dart
const tsm = ToolDefinition(
  name: 'tsm',
  description: 'The Tom Secrets Manager on the command line',
  prefixlessCommands: true,          // `tsm get <ref>` = `tsm :get <ref>`
  features: NavigationFeatures.minimal,
  commands: [
    CommandDefinition(
      name: 'get',
      description: 'Print a value',
      requiresTraversal: false,
      options: [
        // The command's own `-n`, not the navigation `--dry-run`.
        OptionDefinition.flag(name: 'newline', abbr: 'n', description: '…'),
      ],
    ),
    CommandDefinition(name: 'run', description: '…', requiresTraversal: false),
  ],
);
```

- With `prefixlessCommands`, the first positional word that names a command
  (or an alias or an unambiguous prefix) is that command; any later word is
  a positional argument.
- Everything after a bare `--` lands in `CliArgs.passthroughArgs`, as given:
  `tsm run --map T=a/b -- env -v` passes `env -v` on.
- A short flag a command declares wins over the navigation letters (`-n`,
  `-v`, `-s`, …) while that command is being parsed.
- A command with `requiresTraversal: false` runs once through its executor's
  `executeWithoutTraversal(CliArgs)` (`CallbackExecutor.onExecuteWithoutTraversal`);
  its options are in `args.commandArgs['<command>'].options` and the
  positionals written after it in `args.commandArgs['<command>'].positionalArgs`
  (`CliArgs.positionalArgs` holds every positional of the run). Pass
  `ToolRunner(output: stderr)` when standard output carries the command's
  own data.
- `--no-x` written after a command sets that command's flag `x` to false when
  the command declares it `negatable: true`.

#### Stand-alone commands: one binary for several tools

A tool whose commands each stand alone — no traversal, each with its own
options, as several former binaries gathered into one — turns on three
switches:

```dart
const specs = ToolDefinition(
  name: 'specs',
  description: 'The specification tools',
  versionString: 'specs 1.2.3+4.abcdef0',   // from the versioner stamp
  features: NavigationFeatures.minimal,
  strictCommandOptions: true,  // each command holds to what it declares
  usageErrorExitCode: 2,       // package:args' convention for bad usage
  builtInHelpTopics: false,    // no master YAML, so no defines/macros topics
  commands: [/* requiresTraversal: false, supportsProjectTraversal: false */],
);
final runner = ToolRunner(tool: specs, executors: executors, errorOutput: stderr);
```

- **`strictCommandOptions`.** After a command:
  - an option it does not declare is an argument error. The run-wide
    `--help`, `--verbose` and `--version` and the tool's own global options
    are still accepted;
  - a flag it declares is its own, also under a global name (its `-v`,
    `--dry-run`);
  - whether a name takes a value follows the command's declaration, whatever
    other commands declare under that name.
  After parsing, each command of the run gets the declared default of every
  option it was not given. A value outside `allowedValues`, a missing
  `mandatory` option, a value option without a value and a flag given a value
  are argument errors.
- **`usageErrorExitCode`.** The exit code of a run that stops on a usage
  error (an argument error, an unknown or ambiguous command, no command)
  before any command ran. A failing command ends the run with its own
  `ItemResult.exitCode`; the commands after it do not run.
- **`ToolRunner.errorOutput`.** Where those usage errors go (default:
  `output`), so a command's standard output stays its own, e.g. a JSON report.
- **`builtInHelpTopics`.** Off leaves the master-YAML help topics (defines,
  macros, pipelines, wiring) out of the help.
- **`OptionDefinition.multi(splitCommas: true)`** splits `--x a,b` into
  `[a, b]`, as `package:args`' `addMultiOption` does; off by default, so a
  value holding a comma stays whole. A command's help lists its
  `allowedValues` ("One of: …").

### Command Executors

Implement `CommandExecutor` for each command:

```dart
class BuildExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    final target = args.extraOptions['target'] as String?;
    
    // Access project info via natures
    if (context.isDartProject) {
      final dart = context.getNature<DartProjectFolder>();
      print('Building ${dart.projectName} v${dart.version}');
    }
    
    // Do work...
    return ItemResult.success(
      path: context.path,
      name: context.name,
      message: 'Built successfully',
    );
  }
}
```

**Projects an executor has no work in.** An executor whose work depends on
the project's configuration (a generator that runs only where the project
configures it) overrides `appliesTo(context, args)`: a project it answers
false for is passed over quietly, as one without the command's natures is —
no `>>>` header, no result line, no entry in the run's summary, not listed
under `--list`. Where the user named the project (`-p`, or the folder the run
starts in) it should answer true and let `execute` return
`ItemResult.skipped` with the reason.

**Built-in executor types:**

| Executor | Description |
| --- | --- |
| `CallbackExecutor` | Wraps `Future<ItemResult> Function(CommandContext, CliArgs)` |
| `SyncExecutor` | Wraps synchronous `ItemResult Function(CommandContext, CliArgs)` |
| `ShellExecutor` | Runs a shell command string |
| `DartExecutor` | Runs a Dart function returning bool |
| `ListExecutor` | No-op executor for list-only commands |

### Running the Tool

```dart
void main(List<String> args) async {
  final runner = ToolRunner(
    tool: myTool,
    executors: {
      'build': BuildExecutor(),
      'clean': CallbackExecutor(
        onExecute: (context, args) async {
          // clean logic
          return ItemResult.success(path: context.path, name: context.name);
        },
      ),
    },
  );

  final result = await runner.run(args);
  exit(result.success ? 0 : 1);
}
```

### ToolRunner Execution Flow

`ToolRunner.run()` handles the complete lifecycle:

1. **Macro expansion** — `@macro` references expanded from `<tool>_macros.yaml`
2. **Argument parsing** — Via `CliArgParser` using the tool's option definitions
3. **`--dump-definitions`** — If requested, serialize tool definition as YAML and exit
4. **`--nested` mode** — If set, skip wiring and traversal, execute in current directory
5. **Lazy wiring** — Wire nested tools from `defaultIncludes` + YAML `nested_tools:`
6. **Help topic injection** — Auto-inject `masterYamlHelpTopics` for multi-command tools
7. **Help/version** — Handle `--help`, `--version`, `help <command>`, `help <topic>`
8. **Pipeline detection** — For multi-command tools, detect pipeline invocations
9. **Command routing** — Route to appropriate `CommandExecutor`
10. **Traversal** — Project or git traversal with nature detection
11. **Placeholder resolution** — `%{...}` and `@[...]` resolved per folder during traversal

### CommandContext

Executors receive a `CommandContext` with:

| Property | Type | Description |
| --- | --- | --- |
| `path` | `String` | Absolute path to current project/folder |
| `name` | `String` | Folder name |
| `relativePath` | `String` | Relative to execution root |
| `executionRoot` | `String` | Root of traversal |
| `natures` | `List<RunFolder>` | Detected folder natures |
| `traversal` | `BaseTraversalInfo?` | Traversal configuration |

**Nature access methods:**

```dart
context.isDartProject;                   // Quick check
context.isGitRepo;                       // Quick check
context.hasNature<FlutterProjectFolder>(); // Generic check
context.getNature<DartProjectFolder>();   // Get typed nature (throws if missing)
context.tryGetNature<GitFolder>();        // Get typed nature (null if missing)
```

### Folder Natures

Natures are auto-detected for each folder during traversal:

| Nature | Detection | Key Properties |
| --- | --- | --- |
| `DartProjectFolder` | `pubspec.yaml` exists | `projectName`, `version`, `dependencies` |
| `FlutterProjectFolder` | `pubspec.yaml` + Flutter SDK dep | `platforms`, `isPlugin` |
| `DartConsoleFolder` | `pubspec.yaml` + `bin/` entries | `executables` |
| `GitFolder` | `.git/` exists | `currentBranch`, `hasUncommittedChanges`, `remotes` |
| `VsCodeExtensionFolder` | `package.json` with VS Code engine | `extensionName`, `displayName` |
| `TypeScriptFolder` | `tsconfig.json` exists | `projectName`, `version`, `scripts`, `isNodeProject` |
| `JavaScriptFolder` | `package.json` without `tsconfig.json` | `projectName`, `version`, `scripts` |
| `PythonFolder` | `pyproject.toml`, `setup.py` or `setup.cfg` | `projectName`, `version` (from `[project]` / `[tool.poetry]`), `projectFile` |
| `JavaFolder` | `pom.xml`, `build.gradle` or `build.gradle.kts` | `buildTool` (maven / gradle), `projectName` (artifactId), `version` |
| `GoFolder` | `go.mod` | `modulePath`, `projectName` |
| `RustFolder` | `Cargo.toml` | `projectName`, `version` (from `[package]`) |
| `ScalaFolder` | `build.sbt` | `projectName`, `version` (from `name :=` / `version :=`) |
| `CFolder` | `Makefile` / `CMakeLists.txt` / `meson.build` (with `project(`) / `MODULE.bazel`, `WORKSPACE(.bazel)` / Ceedling's `project.yml` (with `:project:`) with C sources (`.c`), no C++ | `buildSystem` (make / cmake / meson / bazel / ceedling, in that order) |
| `CppFolder` | the same build files with C++ sources (`.cpp`, `.cc`, `.hpp`, ...) | `buildSystem` (make / cmake / meson / bazel / ceedling) |
| `BuildkitFolder` | `buildkit.yaml` exists | `projectId`, `projectName`, `description`, `license`, `config` |
| `BuildRunnerFolder` | `build.yaml` exists | `config` |
| `DeclaredNatureFolder` (its declared name) | a declared nature holds ([Declared natures](#declared-natures)) | `natureName`, `declaration` |
| `D4rtGeneratorFolder` (`d4rt`) | the declared nature `d4rt`: `buildkit.yaml` has a `d4rtgen:` section | — |
| `ReflectionGeneratorFolder` (`reflection`) | the declared nature `reflection`: `buildkit.yaml` has a `tom_reflection_generator:` or `tom_reflector:` section, or `build.yaml` configures the `tom_reflection` builder | — |

The two generator natures stand beside a project's language nature (a D4rt or reflection package is a Dart package too): `--nature d4rt` selects the projects that generate D4rt bridges, the project listing names them, and the Tom AI extension's package-type guidelines choose the D4rt and reflection rules by them. They are declared natures, which tom_build_base declares on behalf of `d4rtgen` and `reflectiongenerator`; the detector gives them these two types, and `D4rtGeneratorFolder.configuredIn(dir)` and `ReflectionGeneratorFolder.configuredIn(dir)` answer the same for a folder.

### Declared natures

A chained tool (a tool wired in `nested_tools:`, such as testkit, a generator or a project's own tool) or the workspace declares the natures it recognises in YAML: a name and the tests that detect it in a project folder. tom_build_base detects a declared nature like a standard one: `--nature <name>` selects by it, `natureName` and the project listing (`ListedProject.natures`, `buildkit :projects --json`) name it, and a command restricts its runs to it (`works_with_natures`, below). No code change in tom_build_base is needed for a new one.

```yaml
natures:
  orm:
    description: An ORM is configured
    when:
      - dependency: drift              # pubspec.yaml
      - dependency: sqlalchemy         # pyproject.toml, requirements.txt
      - buildkit: ormgen               # a section of buildkit.yaml
      - key: tool.orm
        in: pyproject.toml
      - file: 'schema/*.orm.yaml'
        pattern: '^entities:'
```

A nature holds when **any** entry of `when:` holds; an entry holds when **all** its tests hold. The name is a custom nature's (`^[a-z][a-z0-9-]*$`) and no standard nature's (`detectedNatureNames`). The tests:

| Test | Holds when |
| --- | --- |
| `buildkit: <key path>` | the folder's `buildkit.yaml` has the key (`a.b.c` for a nested key) |
| `file: <glob>` | a file matching the glob is in the folder; wildcards (`*`, `?`) in the last path segment only (`*.csproj`, `lib/*.g.dart`, no `**`) |
| `pattern: <regex>` | with `file:`: one of the matching files' content matches (multi-line); with `in:`: that file's content matches |
| `key: <key path>` + `in: <file>` | the file has the key: YAML (`pubspec.yaml`, `build.yaml`, `.yaml` / `.yml`), JSON (`package.json`, `.json`) or TOML (`pyproject.toml`, `Cargo.toml`, `.toml`), by its extension; a TOML table (`[tool.orm]`) and its keys count |
| `dependency: <name>` | the project declares the dependency in a manifest of its languages (`projectDependencies`): `pubspec.yaml` (`dependencies`, `dev_dependencies`), `package.json` (`dependencies`, `devDependencies`, `peerDependencies`, `optionalDependencies`), `pyproject.toml` (`[project]` and its optional dependencies, `[dependency-groups]`, Poetry's tables) and `requirements.txt` (names compared as Python normalises them), `Cargo.toml` (`[dependencies]`, `[dev-dependencies]`, `[build-dependencies]`, per target too), `go.mod` (the module path or its last segment), `pom.xml`, `build.gradle(.kts)` and `build.sbt` (the artifact, or `group:artifact`), `CMakeLists.txt` (`find_package`, `FetchContent_Declare`) |

Files without a test of their own (`go.mod`, `pom.xml`, `build.gradle`, `build.sbt`, `CMakeLists.txt`) are tested with `file:` and `pattern:`.

**Where natures are declared**, a later declaration of a name replacing an earlier one:

1. tom_build_base's built-in declarations (`builtinNatureDeclarationsYaml`): `d4rt` and `reflection`, on behalf of `d4rtgen` and `reflectiongenerator`.
2. A tool's own definition: `ToolDefinition.natureDeclarations` (`NatureDeclaration.parseAll(loadYaml(...), source: name)`), written to its `--dump-definitions` as `natures:`. They are detected in the tool's own runs, and in a host's runs once it loads the tool's wiring (a run using one of its wired commands).
3. The nearest `buildkit_master.yaml` at or above the folder: `natures:` in a `nested_tools:` entry (declared by that tool, for the workspace), then its own top-level `natures:` (declared by the workspace). These are always detected, also by `buildkit :projects` and in runs that load no wiring; the file is read again when it changes.

```yaml
nested_tools:
  ormgen:
    binary: ormgen
    natures:
      orm:
        when:
          - dependency: drift
          - dependency: sqlalchemy
natures:
  web:
    when:
      - file: index.html
```

A declaration that does not read (an unknown test, `key:` without `in:`, a standard nature's name, ...) is an error naming the file and the entry (`NatureDeclarationException`). `NatureRegistry.instance` holds the declarations (`forFolder(dir)`: those in effect for a folder; `register` for a tool's own); `hasDeclaredNature(dir, name)` tests one.

**Restricting a command to a nature by name.** `CommandDefinition.worksWithNatureNames` and `ToolDefinition.worksWithNatureNames` (in a YAML tool definition: lower-case names in `works_with_natures`, beside the type names) run the command only in folders with one of the names (`natureNamesOf`: declared, detected or `buildkit.yaml` custom natures); others are passed over quietly. With no nature types the command visits every folder and the names decide. A wired command takes them from the tool's `--dump-definitions`:

```yaml
commands:
  gen:
    description: Generate the ORM layer
    works_with_natures: [orm]
```

Every non-Dart language nature is a `LanguageProjectFolder` (`language`,
`projectName`, `version`, `projectFile`), and `CFolder` / `CppFolder` are
`NativeProjectFolder`s: naming the abstract type in `worksWithNatures` /
`requiredNatures` (or `works_with_natures` in a YAML tool definition) selects
every subtype, as `DartProjectFolder` selects every Dart project. A `Makefile`
without C or C++ sources (a docs build) is no project. `%{javascript.exists}`,
`%{python.exists}`, `%{java.exists}`, `%{go.exists}`, `%{rust.exists}`,
`%{scala.exists}`, `%{c.exists}`, `%{cpp.exists}` and `%{language}` resolve in
execute placeholders. `ProjectVersionFile.of(dir)` reads and writes the
version in `pubspec.yaml`, `package.json`, `pyproject.toml`, `Cargo.toml`,
`pom.xml` or `build.sbt` (Go and C / C++ state none).

A project folder of any of these languages, like a Dart project, is only
descended into with `--recursive`, so its own test fixtures are not projects of
their own.

### Listing the projects

`listProjects(ProjectTraversalInfo)` returns the projects a traversal
selects, in its order, as `ListedProject`s: exactly the folders
`BuildBase.traverse` visits for a command working on `DartProjectFolder` and
`LanguageProjectFolder`. `listProjectsFor(cliArgs, executionRoot: root)` builds
the traversal from parsed arguments and the `navigation:` defaults of the
workspace's `buildkit_master.yaml` (`TraversalDefaults.load`), so it selects
what a project command given the same arguments would; `navigationDefaults:
false` leaves those defaults out (their `exclude:` keeps whole subtrees from the
build commands), for every project of the tree. A relative `--scan` is
resolved against the current directory, as in `ToolRunner`.

A `ListedProject` carries `id` (`project_id` from `buildkit.yaml`, else the
name), `name` (`name` from `buildkit.yaml`, else the project file's name, else
the folder name), `path` (relative to the root, `/` separators),
`absolutePath`, `language`, `type` (the primary nature, `primaryProjectNature`:
Flutter, Dart, then TypeScript, JavaScript, Python, Java, Go, Rust, C++, C),
`natures` (every nature's `natureName`: `flutter`, `dart_console`,
`dart_package`, `dart`, the language of a language project, `git`, `buildkit`,
`build_runner`, `vscode_extension`, `workspace_root`, and every declared nature by its name, `d4rt` and `reflection` among them; each name once), `version` and
`description`; `toJson()` leaves absent fields out. `buildkit :projects --json`
prints it for callers outside Dart. `idFromBuildkit` says whether `id` is a
`project_id` (false: the name stands in for it), and `customNatures` lists the
custom natures of `buildkit.yaml`'s `natures:`, which `natures` carries too,
after the detected ones; both are always in the JSON.

**The identity rules** (`project_identity.dart`): `projectIdError(id)` (a
`project_id` is `^[A-Z][A-Z0-9]{1,7}$`: 2 to 8 upper-case letters and digits,
starting with a letter), `projectNameError(name, others)` (not empty, not the
name of another project) and `customNatureError(name)` (`^[a-z][a-z0-9-]*$`,
and none of `detectedNatureNames`) answer null when valid, else the reason.
`buildkit :projects --check-ids` reports what breaks them among the projects
of one workspace folder.

No walk enters a hidden folder or a folder with `@` in its name (a feature
worktree beside its main clone, `<main clone folder>@<branch>`;
`isSkippedFolderName`), so a worktree's projects are not listed a second time;
a walk started inside one lists its projects. The always-skipped names
(`kAlwaysSkipDirectories`: `build`, `node_modules`, `ztmp`, `_ai`, ...) come on
top; `--no-skip` lifts skip files only (`cli_tools_navigation.md`, Always-Skipped
Folders).

### Common Options

All tools automatically include these options (from `commonOptions`):

| Option | Abbr | Type | Description |
| --- | --- | --- | --- |
| `--exclude` | `-x` | multi | Exclude patterns (path-based globs); traversal tools |
| `--include-test-projects` | | flag | Include `zom_*` test projects; traversal tools |
| `--test-projects-only` | | flag | Process only `zom_*` test projects; traversal tools |
| `--root` | `-R` | option | Workspace root path (bare `-R`: the workspace root); traversal tools |
| `--list` | `-l` | flag | List what would run (the projects, a multi-command tool's commands) |
| `--modes` | | multi | Active modes for mode-specific defines; traversal tools |
| `--verbose` | `-v` | flag | Enable verbose output |
| `--dry-run` | `-n` | flag | Show what would be done; tools with `features.dryRun` |
| `--help` | `-h` | flag | Show help |
| `--version` | `-V` | flag | Show version |
| `--nested` | | flag | Run in nested mode (skip traversal), as a host's wiring calls a tool |
| `--dump-definitions` | | flag | Dump tool definition as YAML |
| `--completion` | | option | Print a shell completion script (bash, zsh, fish) |

Tools with `projectTraversal` enabled also get `projectTraversalOptions` (scan, recursive, build-order, include-dev, exclude-dev, project, jobs, workspace-recursion, etc.). `--build-order` includes `dev_dependencies` by default; use `--exclude-dev` to opt out. Tools with `gitTraversal` enabled get `gitTraversalOptions` (inner-first-git, outer-first-git, top-repo, modules, etc.).

#### A tool accepts exactly the options its help lists

An option the tool does not support stops the run before anything runs, with
the tool's `usageErrorExitCode`, naming the closest option it has:

```text
$ reflector --bogus
Error: `reflector` has no option `--bogus`. Its options: `reflector --help`.
$ reflector --barel lib/x.dart
Error: `reflector` has no option `--barel`. Did you mean `--barrel`? Its options: `reflector --help`.
```

What a tool supports is what its help lists (`OptionSupport`): its
`globalOptions`, the framework options its features give
(`ToolDefinition.allGlobalOptions`), and each command's own options, with
their abbreviations and `--no-<flag>` for a declared negatable flag.

- **After a command,** an option of neither the command nor the tool is
  refused, naming the command (`` `:build` has no option `--x` ``). One of the
  tool's own global options written after a command is the tool's
  (`testkit :test --tui`). An option the command declares is the command's,
  also under a name the framework handles (`:document --exclude x`,
  `tsm grants --dry-run`, `testkit :mutations --list`). Written before the
  commands it is the framework's (`args.force`, `args.dryRun`, ...), so an
  executor reads such a flag with `args.flagFor('<command>', 'force')`,
  which looks in both places.
- **Before the commands,** an option only commands declare must be declared
  by one of the run's commands (or the default command).
- **A framework option the parser knows but the tool does not declare is
  refused too:** `--config`, `--guide`, `--dump-config` and `--force` are
  read by tools, not by the runner, so a tool that reads one declares it
  (`OptionDefinition.option(name: 'config', ...)`); the parser still puts the
  value where it always did (`CliArgs.configPath`, `CliArgs.force`, ...).
- **The options after a command the definition does not know at parse time**
  (a wired nested tool's) are left as given: the nested tool checks them. A
  host forwards `--dry-run` and `--force` only to a nested tool whose
  definitions declare them. With `--verbose` it prints each nested
  invocation before running it (`[nested] d4rtgen --nested --verbose
  --force`) and names an option it left out (`--force not forwarded: <tool>
  does not declare it`).
- **`--help`** is shown whatever else the command line holds.
- **Arguments after a bare `--`** are passed through unchecked.
- A `CliArgParser` without a `toolDefinition` keeps every option as given
  (`CliArgs.extraOptions`): there is nothing to check it against.

### Help Topics

Help topics provide contextual documentation accessible via `<tool> help <topic>`.

**Built-in topics (auto-injected for multi-command tools):**

| Topic | Constant | Available To |
| --- | --- | --- |
| `placeholders` | `placeholdersHelpTopic` | All tools |
| `defines` | `definesHelpTopic` | Multi-command tools with `<tool>_master.yaml` |
| `macros` | `macrosHelpTopic` | Multi-command tools with `<tool>_master.yaml` |
| `pipelines` | `pipelinesHelpTopic` | Multi-command tools with `<tool>_master.yaml` |
| `wiring` | `wiringHelpTopic` | Multi-command tools with `<tool>_master.yaml` |

The `{TOOL}` placeholder in help topic content is automatically replaced with the current tool's name.

**Custom topics:**

```dart
const myTool = ToolDefinition(
  // ...
  helpTopics: [
    HelpTopic(
      name: 'config',
      summary: 'Configuration file format',
      content: '''
## {TOOL} Configuration

{TOOL} reads configuration from `{TOOL}_master.yaml` and project `{TOOL}.yaml`.
...
''',
    ),
  ],
);
```

### Reading another tool's configuration (`configName`)

Every configuration file is found by the tool's `configName`, which defaults to its `name`:
`<configName>_master.yaml` (its pipelines, defines, macros, wiring and required environment), its
`<configName>:` section, the projects' `<configName>.yaml`, `<configName>_skip.yaml` and the nested
workspaces' `<configName>_master.yaml`. A tool that is a superset of another sets it to that tool's name and
reads its configuration; with `pipelineName` the same, the other tool's pipeline steps (`buildkit :versioner`)
run in-process:

```dart
final agentkitTool = ToolDefinition(
  name: 'agentkit',            // help, usage lines, the binary run for nested workspaces
  configName: 'buildkit',      // buildkit_master.yaml, the buildkit: section, buildkit.yaml
  pipelineName: 'buildkit',    // `buildkit :<command>` steps run in-process
  description: 'buildkit\'s commands and more',
  commands: [...buildkitCommands, ...moreCommands],
);
```

`copyWith(name: ...)` keeps a `configName` that was set, and lets one that only defaulted to the name follow
the new name.

### Tool Inheritance (copyWith)

Create derived tools by copying and modifying an existing definition:

```dart
final superTool = buildkitTool.copyWith(
  name: 'supertool',
  version: '1.0.0',
  commands: buildkitTool.commands
      .without({'dcli', 'findproject'})           // remove
      .replacing('runner', myCustomRunnerCommand)  // replace
      .plus([d4rtgenCommand, astgenCommand]),       // add
);
```

See [Tool Inheritance and Nesting](tool_inheritance_and_nesting.md) for the complete reference.

### Nested Tool Wiring

Host tools can embed external tool binaries as commands via declarative wiring:

```dart
const buildkitTool = ToolDefinition(
  name: 'buildkit',
  wiringFile: ToolDefinition.kAutoWiringFile,  // → buildkit_master.yaml
  defaultIncludes: [
    ToolWiringEntry(
      binary: 'testkit',
      mode: WiringMode.multiCommand,
      commands: {'buildkittest': 'test', 'buildkitbaseline': 'baseline'},
    ),
    ToolWiringEntry(binary: 'astgen', mode: WiringMode.standalone),
  ],
  // ...
);
```

YAML overrides in `<tool>_master.yaml`:

```yaml
nested_tools:
  testkit:
    binary: testkit
    mode: multi_command
    commands:
      buildkittest: test
      buildkitbaseline: baseline
```

An entry may declare the natures the tool recognises (`natures:`, [Declared natures](#declared-natures)).

See [Tool Inheritance and Nesting](tool_inheritance_and_nesting.md) for the complete wiring reference.

### Console Markdown

All tools support console markdown for formatted output:

```dart
import 'package:tom_build_base/tom_build_base.dart';

void main(List<String> args) async {
  await runWithConsoleMarkdown(() async {
    final runner = ToolRunner(tool: myTool, executors: executors);
    final result = await runner.run(args);
    exit(result.success ? 0 : 1);
  });
}
```

This enables ANSI-colored formatting for headers (`## Title`), bold (`**text**`), inline code (`` `code` ``), and other markdown elements in all `print()` and `StringSink.writeln()` output within the zone.

The styling goes to a terminal only. Piped or redirected output (`| grep`, `> file`, a log, a test capturing stdout) and all output under `NO_COLOR` (set to any non-empty value, no-color.org) get the plain text: the markers removed, no escape code. `FORCE_COLOR` (anything but `0` / `false`) forces the styling through a pipe; `NO_COLOR` wins when both are set. `consoleStylingEnabled()` makes the decision, `renderConsoleMarkdown(text, styled:)` renders one string, and `ConsoleMarkdownSink(sink, styled:)` lets a caller choose.

**Literal text in help.** A tool's help text — its description, `helpFooter`, a command's or option's description, a help topic — is console markdown, so `**` and `*` would turn a glob such as `lib/**/*.dart` into `lib//.dart`. Write such text as a code span: `` `lib/**/*.dart` `` is printed as `lib/**/*.dart`, without the backticks and untouched by the rendering, while the markdown around it is still rendered. Every help path does the same (`HelpGenerator.helpText`): the help rendered on a terminal or piped, the plain help of `special_commands.dart`, and a nested tool's help printed by the tool that wires it (`--dump-definitions` hands the text over as written). A command's `examples` are written exactly as they are.

**Literal text in all console output.** A code span is literal in everything rendered as console markdown, not only in help: a `print` inside `runWithConsoleMarkdown` and a `ConsoleMarkdownSink` write `` `C:\a\b` `` as `C:\a\b` and `` `lib/**/*.dart` `` as `lib/**/*.dart`, dim on a terminal (console_markdown's code style) and plain when piped; the markdown around the span is still rendered. An escaped backtick (`` \` ``) opens no span. Text that is not written as a code span (a path from a variable) is protected with `consoleLiteral` / `markConsoleLiteral`.

---

## Needs Attention

A program that needs the user — a CI run waiting on a stale lock, a command only the user can run, a todo worth queuing — posts an item to the **Needs attention** tab of the Tom AI Q&A editor. The items live in a folder of the machine, `~/.tom/attention/` (`%USERPROFILE%\.tom\attention\` on Windows; `TOM_ATTENTION_DIR` overrides it, for tests). Every Tom AI window of the machine lists them. The format is the extension's contract, `doc/needs_attention_store.md` of tom_vscode_extension.

### From Dart

```dart
final attention = TomAttention(); // the store of this machine
final id = attention.post(
  title: 'The CI run waits on a stale Flutter lock',
  text: 'The lock is held by no process.',
  mode: AttentionMode.wait, // a program waits for the answer
  actions: const [
    AttentionAction.copy('copy', 'Copy the command', command: 'rm -f /opt/flutter/bin/cache/lockfile'),
    AttentionAction.answer('keep', 'Keep waiting'),
  ],
);
final result = await attention.waitForAnswer(id, timeout: const Duration(minutes: 30));
attention.close(id);
if (result.outcome == AttentionWaitOutcome.answered) {
  print(result.answer!.action); // copy, keep or dismiss
}
```

`post` generates the id (`att-<yymmdd>-<hhmmss>-<4 random>`) and fills in the source: host, script, current directory and process id, plus `quest` and `run` when given. It refuses an invalid item (`AttentionException`): a reserved or doubled action id, a `run` or `copy` without a command, a `queueTodo` whose todo is not `<quest>/<todo id>`. Each file goes through a dot-named temporary file in the same folder, renamed over the target, so a window never reads half a file. `waitForAnswer` polls `answers/<id>.json` once a second and ends answered, timed out or closed. `close` moves the item to `closed/` with `closed: true`.

### From a script: `tom_attention`

```bash
# Record something for later review (prints the id):
tom_attention post --title "Clear the stale Flutter lock" \
  --action "copy:Copy the command:copy:rm -f /opt/flutter/bin/cache/lockfile"

# Block until the user reacts; the chosen action's id is printed:
choice=$(tom_attention post --wait --timeout 30m --title "Go on?" \
  --action yes:Yes:answer --action no:No:answer)
```

| Command | Does |
| --- | --- |
| `post --title <text> [--text <markdown>] [--action id:label:kind[:value]]... [--quest q] [--run r] [--script name]` | Posts an item and prints its id. `kind` is `answer`, `run` / `copy` (value: the command), `queueTodo` (value: `<quest>/<todo id>`) or `sendPrompt` (value: the prompt); the value may hold colons. |
| `post --wait [--timeout <d>] ...` | Posts with `mode: wait`, prints the id to stderr, blocks until the user reacts, prints the chosen action's id and closes the item (also after a timeout). |
| `wait <id> [--timeout <d>]` | Waits for the answer of an item posted earlier and prints the action's id; the item stays open. |
| `close <id>` | Closes an open item. |
| `list [--all]` | The open items (with `--all` also the closed ones), newest first, tab-separated: id, mode, answer (or `-`, `closed`), title. |

A timeout is seconds or a number with `s`, `m` or `h`. Exit codes of `wait` and `post --wait`: **0** answered, **3** timed out, **4** closed without an answer, **1** an error (no such item, the store cannot be written), **2** a usage error.

Use `--wait` only where the script needs the answer to go on. An item without it is for later review: the user decides whether to act, so the script must not depend on it.

---

## Utility Classes

### Configuration — TomBuildConfig

Tom tools use a **workspace-level** master config (`buildkit_master.yaml`) and **project-level** configs (`buildkit.yaml`). Each file contains sections keyed by tool name.

```yaml
# buildkit_master.yaml (workspace root)
navigation:                     # shared defaults for all tools
  scan: .
  recursive: true
  exclude: [.git, build, node_modules]

mytool:                         # tool-specific section
  verbose: false
```

```yaml
# buildkit.yaml (inside a project)
mytool:
  verbose: true                 # overrides workspace default
```

### Loading Configuration

```dart
const toolKey = 'mytool';
final basePath = Directory.current.path;

// Load workspace-level config
final masterConfig = TomBuildConfig.loadMaster(
  dir: basePath,
  toolKey: toolKey,
);

// Load project-level config
final projectConfig = TomBuildConfig.load(
  dir: basePath,
  toolKey: toolKey,
);
```

The `navigation:` section in the master file provides shared defaults (scan, recursive, exclude, recursion-exclude) that are automatically merged as fallbacks for every tool section.

### TomBuildConfig Properties

| Property | Type | Description |
| --- | --- | --- |
| `project` | `String?` | Single project directory path |
| `projects` | `List<String>` | Glob patterns for project discovery |
| `scan` | `String?` | Root directory to scan |
| `config` | `String?` | Explicit config file path |
| `recursive` | `bool` | Descend into found projects for nested ones (containers are always scanned) |
| `exclude` | `List<String>` | Glob patterns to exclude projects |
| `excludeProjects` | `List<String>` | Exclusions matched against directory basename only |
| `recursionExclude` | `List<String>` | Directories to skip during recursive traversal |
| `verbose` | `bool` | Enable detailed output |
| `toolOptions` | `Map<String, dynamic>` | All raw options from the tool section |

### Merging Configurations

Use `TomBuildConfig.merge()` to combine master and project configs:

```dart
final config = (masterConfig != null && projectConfig != null)
    ? masterConfig.merge(projectConfig)     // project overrides master
    : projectConfig ?? masterConfig ?? const TomBuildConfig();
```

### Checking for Configuration

```dart
// Does this project have a specific tool section in buildkit.yaml?
if (hasTomBuildConfig(projectPath, 'mytool')) {
  print('Has tool config');
}

// Does the config specify any project navigation options?
if (config.hasProjectOptions) {
  print('Has project/scan/config options');
}
```

---

## Best Practices

1. **Define tools declaratively** — use `ToolDefinition` and `CommandDefinition` for consistent behavior.
2. **Use folder natures** — check `context.isDartProject` / `context.getNature<T>()` for type-safe project info.
3. **Merge configs** — load master, load project, `master.merge(project)`.
4. **Respect verbose** — honour `config.verbose` for debugging output.
5. **Use exit codes** — return `0` on success, `1` on failures.
6. **Use help topics** — add custom `HelpTopic` entries for tool-specific documentation.

---

## API Quick Reference

### Tool Framework

| Class / Function | Module | Purpose |
| --- | --- | --- |
| `ToolDefinition` | core/tool_definition | Declarative tool definition with commands and options |
| `CommandDefinition` | core/command_definition | Command definition with options and nature requirements |
| `OptionDefinition` | core/option_definition | CLI option definition (flag, option, multi) |
| `ToolRunner` | core/tool_runner | Argument parsing, traversal, command dispatch |
| `CommandExecutor` | core/command_executor | Abstract command execution interface |
| `CallbackExecutor` | core/command_executor | Async callback-based executor |
| `SyncExecutor` | core/command_executor | Synchronous callback-based executor |
| `ShellExecutor` | core/command_executor | Shell command executor |
| `CommandContext` | traversal/command_context | Per-project execution context with natures |
| `ToolResult` / `ItemResult` | core/tool_runner | Execution result containers |
| `HelpTopic` | core/help_topic | Named help topic with summary and content |
| `HelpGenerator` | core/help_generator | Static help text generation methods |
| `CliArgs` / `CliArgParser` | core/cli_arg_parser | Parsed arguments and parser |
| `ToolWiringEntry` | core/tool_wiring_entry | Nested tool wiring configuration |
| `WiringLoader` | core/wiring_loader | Resolves nested tool wiring |
| `NestedToolExecutor` | core/nested_tool_executor | Executor that delegates to external binary |
| `ToolDefinitionSerializer` | core/tool_definition_serializer | YAML serialization for `--dump-definitions` |
| `ToolPipelineExecutor` | core/pipeline_executor | Pipeline step execution with placeholder resolution |
| `ToolPipelineConfig` | core/pipeline_config | Pipeline YAML parsing |
| `expandMacros()` | core/macro_expansion | `@macro` expansion with `$1`–`$9` and `$$` |
| `CompletionGenerator` | core/completion_generator | Shell completion generation (bash, zsh, fish) |
| `NavigationFeatures` | core/tool_definition | Feature flags for traversal capabilities |
| `commonOptions` | core/option_definition | Standard global options for all tools |
| `projectTraversalOptions` | core/option_definition | Project traversal options |
| `gitTraversalOptions` | core/option_definition | Git traversal options |
| `defaultHelpTopics` | core/builtin_help_topics | Help topics for all tools (placeholders) |
| `masterYamlHelpTopics` | core/builtin_help_topics | Help topics for multi-command tools (defines, macros, pipelines, wiring) |

### Folder Natures

| Class | Module | Detection |
| --- | --- | --- |
| `FsFolder` | folder/fs_folder | Base folder wrapper |
| `RunFolder` | folder/run_folder | Abstract nature base |
| `DartProjectFolder` | folder/natures | `pubspec.yaml` |
| `FlutterProjectFolder` | folder/natures | Flutter SDK dep |
| `DartConsoleFolder` | folder/natures | `bin/` entries |
| `GitFolder` | folder/natures | `.git/` directory |
| `VsCodeExtensionFolder` | folder/natures | VS Code `package.json` |
| `TypeScriptFolder` | folder/natures | `tsconfig.json` |
| `LanguageProjectFolder` and its subtypes (`JavaScriptFolder`, `PythonFolder`, `JavaFolder`, `GoFolder`, `RustFolder`, `CFolder`, `CppFolder`) | folder/natures | the language's project file |
| `BuildkitFolder` | folder/natures | `buildkit.yaml` |
| `BuildRunnerFolder` | folder/natures | `build.yaml` |
| `DeclaredNatureFolder` | folder/natures | a declared nature (`NatureDeclaration`, `NatureRegistry`) |
| `D4rtGeneratorFolder` | folder/natures | the declared nature `d4rt` (a `d4rtgen:` section in `buildkit.yaml`) |
| `ReflectionGeneratorFolder` | folder/natures | the declared nature `reflection` (a `tom_reflection_generator:` / `tom_reflector:` section, or the `tom_reflection` builder in `build.yaml`) |

### Utility Classes

| Class / Function | Module | Purpose |
| --- | --- | --- |
| `TomBuildConfig` | build_config | Load, merge, copy-with config |
| `TomBuildConfig.load()` | build_config | Read `buildkit.yaml` |
| `TomBuildConfig.loadMaster()` | build_config | Read `buildkit_master.yaml` |
| `hasTomBuildConfig()` | build_config | Check for tool section |
| `isSkippedFolderName()` | workspace_utils | A folder no walk enters: hidden, or with `@` (a feature worktree) |
| `projectIdError()` / `projectNameError()` / `customNatureError()` | project_identity | The rules of a project's id, name and custom natures (null when valid, else why not) |
| `ProcessRunner` | tool_logging | Run processes with logging |
| `ToolLogger` | tool_logging | Structured tool logging |
| `yamlToMap()` | yaml_utils | Convert YAML to `Map<String, dynamic>` |
| `yamlListToList()` | yaml_utils | Convert YAML to `List` |
| `toStringList()` | yaml_utils | Convert YAML to `List<String>` |
