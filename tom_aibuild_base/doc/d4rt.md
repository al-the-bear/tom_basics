# D4rt Rules, Conditions and Steps

The library `package:tom_aibuild_base/d4rt.dart` embeds the source-based
D4rt interpreter (`tom_d4rt`) with the bridges of the scripting facade, DCli
and path, so a build file's project-specific logic is a short Dart script
instead of a Python or shell script. buildkit embeds it; it is initialised
the first time a script or condition runs, so a run without one pays
nothing. `tom_aibuild_base.dart` (the model) does not import it.

## The two levels

1. **Eval callbacks:** a condition in a build file, one Dart expression with
   `project` (the scope's project or null), `env` (the environment),
   `tool(name)` (on the PATH), `exists(path)` (relative to the scope) and
   `succeeds(command, args)` (the command exits 0) in scope. `checks: when:`
   gives a rule a condition at any level (the deepest wins); a script rule's
   `applies:` is its own. Where a condition is false the item is skipped
   with the condition as its reason; one that fails is an error item. A
   callback has one second (`evalTimeLimit`): one that takes longer is an
   error of its configuration file (`took 1500 ms, over the 1 s limit of an
   eval callback`). The second counts the callback's own time: an isolate's
   first condition warms the interpreter untimed, so a loaded host's cold
   start is never charged to the configuration. A callback that never returns blocks its isolate, so a
   watchdog isolate ends the process after 10 s (`evalHangLimit`) with exit
   code 70 and the callback named.

   ```yaml
   checks:
     when:
       links.external: "tool('lychee') && env['CI'] == null"
   ```

2. **Scripts:** a rule script defines `void check(CheckContext c)` (under the
   project's `tool/checks/`), a step script `Future<void> step(StepContext c)`
   (under `tool/steps/`). A script imports only
   `package:tom_aibuild_base/scripting.dart`, `package:tom_dcli/dcli.dart`,
   `package:path/path.dart` and `dart:` libraries; anything else is refused
   before it runs.

## Rule scripts

A rule script is declared under `checks: scripts:` with what it reads; the
level says what it checks: in a `buildkit.yaml` its project, in a
`scopes:` entry of `buildkit_master.yaml` that repository, at the top of a
`buildkit_master.yaml` the workspace folder.

```yaml
scopes:
  - scope: tom_ai/core
    checks:
      scripts:
        tom-core.tooling-table:
          script: tool/checks/tooling_table.dart   # relative to the scope
          title: The README's tooling table names every tool/*.py
          inputs: [README.md, "tool/*.py"]           # globs of the scope
          # version: 1, deterministic: true, severity: error,
          # applies: "<condition>", parameters: {name: default}
```

It runs as an item of `agentkit :check` like a native rule: in its scope's
batch, through the verdict cache (its key covers the script, its inputs and
its parameters), with exceptions and severities from the `checks:` sections.

```dart
import 'package:tom_aibuild_base/scripting.dart';

void check(CheckContext c) {
  final table = c.section('README.md', '## Repository tooling');
  if (table == null) {
    c.finding('x.no-section', 'README.md has no tooling section',
        file: 'README.md');
  }
}
```

`CheckContext`: `project`, `scope`, `folder`, `parameters`, `files(glob)`,
`exists`, `text`, `lines`, `yaml`, `markdown(path)`, `section(path,
heading)`, `lineOf(path, text)`, `finding(code, message, file:, line:,
evidence:)`. Paths are relative to the scope; the files are the batch's
snapshot, read once for every rule of the batch.

`markdown(path)` answers the document's outline (`MarkdownOutline`), parsed
once per batch: `headings` (`level`, `text`, `line`, `anchor`), `links`
(`text`, `target`, `line`, `image`, `isExternal`, `path`, `anchor`; inline
links and images, autolinks and reference definitions) and `codeBlocks`
(`language`, `text`, `line` of the opening fence), plus `anchors` (each
heading's GitHub anchor, a repeated one numbered) and `heading(text)`.
Nothing inside a fenced block or a code span is read as a heading or a
link.

**Rule scripts are read-only.** A rule script (and an eval callback) that
calls a DCli operation which writes files or runs a process fails with the
call named: ``a rule script is read-only: `touch` writes files or runs a
process (step scripts may call it)``. Refused are DCli's `copy`, `copyTree`,
`createDir`, `createTempDir`, `createTempFile`, `delete`, `deleteDir`,
`move`, `moveDir`, `moveTree`, `touch`, `replace`, `backupFile`,
`restoreFile`, `createSymLink`, `deleteSymlink`, `fetch`, `run`, `start`,
`startFromArgs` and the other writers (`dcliWriteFunctions`); the string
extension's `write`, `append`, `truncate` and the members that run the
string as a command (`run`, `start`, `toList`, `forEach`, `firstLine`,
`lastLine`, `toParagraph`, `parser`); and every member of `FileSync`,
`DartProject`, `DartScript`, `DartSdk`, `NamedLock`, `PackedResource`,
`PubCache`, `Remote` and `Resources`. The interpreter wraps them as the
bridges register them and refuses them while a rule script runs; reading
(`read`, `exists`, `find`, `cat`, `head`, ...) stays. The interpreter's
own `dart:io` follows the same line: a step or `:dcli` script may use
files, processes, sockets and `Platform`; during a read-only run (a rule
script, an eval callback) the interpreter grants only reading files, so a
`File.writeAsStringSync` there is refused too.

**A hanging rule script** is stopped at its item's timeout and reported
`timed-out`, like any item ([check_runner.md](check_runner.md)): D4rt
batches run in worker isolates, which the runner ends.

## Steps in pipelines

A pipeline command `d4rt <script> [args...]` (`d4rtStepHandler`, registered
by buildkit as a tom_build_base step handler) runs the script's `step` in the
buildkit process. `StepContext`: `workspace` (the projects of the model),
`folder`, `args`, `log(message)`, `write(path, text)`, `tool(name, args)` (a
workspace tool such as `buildkit` or `testkit`); files and processes beyond
that come from DCli.

## DCli scripts in the buildkit process

`ScriptEngine.runScript(source, path, args:, initSource:)` runs a script's
`main` (with its arguments when it takes `List<String>`) in the process's
interpreter, DCli's writers allowed: `buildkit :dcli <file|expression>`
uses it instead of starting the `dcli` binary, which is only for
interactive use. An init source (`-init-source <file>`) is put before the
script (`combineScriptSources`: the imports of both first, each once).
The import rule is the same as for every script.

## Requirements and version skew

The bridges are generated for the facade the tool ships. A script written
against a newer one says so in a comment line:

```dart
// requires: buildkit >= 1.70.0
import 'package:tom_aibuild_base/scripting.dart';
```

The tool registers itself as the engine's host (`ScriptEngine.host =
ScriptHost('buildkit', version)`); a script requiring a newer version of it
fails before it runs with `needs buildkit >= 1.70.0 (this is buildkit
1.69.1)`. A requirement on another tool is not checked. A script without
the line that uses a facade member the tool lacks fails with ``needs a newer
buildkit than 1.69.1: `CheckContext.markdown` is not in its scripting
facade`` instead of the interpreter's missing-member error. A rule script's
rule carries the host into the check runner's worker isolates.

## A warm interpreter

The interpreter is much faster once warm, so it is created once per isolate
(`ScriptEngine.instance`) and kept: eval callbacks and steps share the
process's engine; each worker isolate of the check runner creates its own at
its first D4rt item and keeps it for the run. Every script and eval callback
of an isolate runs in its one interpreter, never one per script: a script is
parsed once per content hash (`D4rt.parse`) and its program run again on the
same interpreter (`executeProgram`), its bridges kept warm. The
runner sends D4rt batches only to the first `interpreterJobs` workers, which
take them before native batches, so a run pays at most that many warm-ups;
it records each worker's first D4rt item and the warm ones as parts
(`d4rt first item, worker <n>`, `d4rt warm items (<count>)`).

## Bridges

The bridges are generated by `buildkit :d4rtgen` from the `d4rtgen:`
section of this package's `buildkit.yaml` (modules `scripting`, `dcli`,
`path`) into `lib/src/d4rt/bridges/`, registered by `AibuildD4rtBridges`.
After changing the facade, run `buildkit :d4rtgen` and commit the bridges.

## A host's own bridges

A tool built on this package adds what its own scripts need to the one
interpreter: `ScriptEngine.extend(ScriptEngineExtension(name, register,
imports))`. `register` receives the interpreter and registers the tool's
bridged classes and globals; `imports` are the library URIs its scripts
import them from, which `checkScriptImports` then accepts beside the facade,
DCli and path. An extension added before the interpreter exists is registered
when it is created; one added later is registered at once. An extension of
the same name is added once.

tomspecs adds its check API and the SOM runtime's bridges this way
(`tom_som_dart_scripting`), so a project's scripted checks run on this engine:
one interpreter for the whole configured set, each script parsed once and
run read-only (`call(..., readOnly: true)`).
