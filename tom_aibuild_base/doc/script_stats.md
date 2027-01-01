# Script run statistics

buildkit counts every script it runs, so it can tell how often each one runs and which never do (Tom
Checks, part buildkit additions: Run statistics). The statistics are kept by `ScriptStats`
(`lib/src/stats/script_stats.dart`).

## The file

One file per workspace folder and at the Tom root: `testlog/results/script-stats.json`, beside the run
records of `testlog/results/`. Unlike the run records (the last 20 kept), the statistics are never pushed
out; `testlog/` is never tracked.

```json
{
  "formatVersion": 1,
  "scripts": {
    ".claude/skills/_lib/dirty_work.py": {
      "runs": 12,
      "lastRun": "2027-01-01T14:02:00.000Z",
      "lastDuration": 3100,
      "averageDuration": 2800,
      "code": "wrapped"
    }
  }
}
```

| Key | Meaning |
| --- | --- |
| `runs` | How often the script ran |
| `lastRun` | When its last run started (UTC, ISO 8601) |
| `lastDuration` | How long its last run took, in milliseconds |
| `averageDuration` | The mean duration of its runs, in milliseconds |
| `code` | `wrapped` when it was last run through `buildkit :script` (a script that is not yet Dart, still not integrated); absent for a run buildkit makes itself |

A script's id is its path relative to the folder with `/` (`scriptIdOf`), or a name buildkit gives a run of
its own (a pipeline, a command counted with `--count-as <script id>`).

## The API

- `ScriptStats.record(folder, scriptId, duration, {at, code})` counts one run: it reads the file again, updates
  the entry and writes the file through a temporary file renamed over it. Two runs that end at the same moment
  may count as one.
- `ScriptStats.load(folder)` reads the file; a missing or unreadable file is empty, an entry that is none is
  left out.
- `ScriptRuns` counts the runs of one process where they happen and writes them once, when the run ends
  (`ScriptRuns.flush(folder)`). It is off until the host tool turns it on (`ScriptRuns.enabled`, the `buildkit`
  binary does). Within one process a script counts once, its durations added: a rule run over fifty projects
  is one run of that rule. The check runner counts each rule it runs as `rule:<rule id>` (not an item taken from
  the verdict cache), the D4rt engine each script `buildkit :dcli` runs under its path.
- `scriptInterpreter(path, {head, windows})` is the interpreter `buildkit :script` starts a script with: its
  shebang line first (`#!/usr/bin/env python3`, `#!/bin/bash -e`), else its extension (`.py`, `.sh`, `.bash`,
  `.dart`, `.js`, `.mjs`, `.cjs`, `.ts`, `.rb`, `.pl`, `.ps1`).
