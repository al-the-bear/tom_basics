# Run records: the one result format

Every tool on the command-line framework can record its runs in one result
format: buildkit records each command and pipeline run, and a script that
stays in Python or the shell writes the same record through
`_bin/tom_run_record.py` (agent container). `buildkit :stats` reads them.

## The format

A record is one JSON document (`formatVersion` 1; types in
`lib/src/v2/results/result_format.dart`):

- **run:** `id` (`<yyyymmdd-HHMMSS>-<host>-<random>`, sorting by start), `tool`,
  `command` (the commands, a pipeline's name, a script's step), `arguments`,
  `toolVersion`, `dartSdk`, `host` (the fleet id), `os`, `start`, `end`,
  `durationMs`, `root`, `selection`, `repositories` (commit, dirty), `cache`
  (hits, misses), `exitCode`, `parts` (the timed parts: startup phases, each
  command, each pipeline step, each with `durationMs` and `ok: false` when it
  failed), `load` (the 1-minute load average at `start` and `end`, where it is
  cheap to read: Linux and macOS);
- **items:** `kind` (`rule`, `test`, `suite`, `build-step`,
  `regenerate-step`, `process`), `id` (rule id, test id, step or command),
  `scope` (`workspace`, `repository`, `project`, `file`, with its path), `status`
  (`pass`, `fail`, `skip`, `error`, `timed-out`), `subStatus`
  (`expected-failure`, `cannot-run`) with its `reason`, `durationMs`,
  `fromCache`, `inputsHash`, `findingCount`, `findings`, `test` (file, name,
  groups, result and expectation, the failure's first lines), `logPath`;
- **findings:** `ruleId`, `severity` (`error`, `warning`, `note`), `code`,
  `message`, `location` (file, line, column, end), `evidence`, `exception`
  (the exception that covered it: id, reason), `repeat` (the command to repeat
  or fix it).

There are no baseline statuses: an item passes or fails on its own findings.

**Text for people:** `renderRunText(run)` is the run report's text: the
summary line, the failures grouped by rule or command with their findings,
one line per passed group (`verbose: true` lists every item), the footer
explaining the exit code, and one total line; `quiet: true` gives only the
total line.

| Exit code | Meaning |
| --- | --- |
| 0 | every item passed: nothing needs you |
| 1 | an item failed: something needs you |
| 2 | refused, or a required tool is missing |
| 3 | a decision is open |

## Where records are kept

`ResultStore` writes a record into `testlog/results/<id>.json` of its place
and points `testlog/results/last.json` at it; the last 20 runs of each place
are kept. A run over one project is kept in the project's folder; a run over
several projects writes each project's part there and the whole run at the
workspace folder; a run without project items is kept at the workspace
folder. `testlog/` is ignored by git.

## Recording a tool's runs

A tool hands `ToolRunner` a `RunRecorder`:

```dart
final runner = ToolRunner(
  tool: myTool,
  executors: myExecutors,
  recorder: RunRecorder(tool: 'mytool', toolVersion: myVersion),
);
await runner.runToCompletion(args);
```

`runToCompletion` then records every command and pipeline run (not help,
version or listings): each project a command visits as an item of kind
`build-step`, a command that visits none as one `process` item, the startup
phases, each command's total and each pipeline step as parts.
`TOM_NO_RUN_RECORD=1` turns recording off for a process. A command that
builds its own record (buildkit's `:check`: rule items with their findings)
hands it to `RunRecorder.contribute(record)`; the run then writes that record,
with the startup parts, the arguments and the load added, instead of the
generic one.

## Scripts that stay

`_bin/tom_run_record.py` in the agent container writes the same record:

```bash
python3 _bin/tom_run_record.py [--tool NAME] [--place DIR] -- <command...>
```

or, inside a Python script, `with RunRecorder("name") as run:` with
`run.part("scan")` and `run.item(...)`.
