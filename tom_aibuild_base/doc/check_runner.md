# The Check Runner

`CheckRunner` runs the rules of the workspace tooling over a selection of the
workspace model in one pass and answers one record in the build tools' one
result format (tom_build_base `doc/run_records.md`). `buildkit :check` is its
command.

## Rules

A rule is a constant Dart object extending `CheckRule`:

| Member | What it declares |
| --- | --- |
| `id` | `<group>.<name>`, stable once released (`config.schemas-fresh`) |
| `version` | raised when what it checks changes; part of the cache key |
| `title`, `rationale` | what it checks and the guideline it enforces |
| `runClass` | `file`, `project`, `repository` or `workspace` |
| `target` | the repository kinds, project natures and file globs it applies to |
| `inputs` | the files it reads (globs relative to its scope, files relative to the Tom root), the external tools it calls, whether it is deterministic |
| `parameters` | each with its default and the levels (workspace, repository, project) allowed to set it |
| `severity`, `severityLevels` | its findings' severity and the levels allowed to change it or switch it off |
| `defaultOn` | on where it applies, or opt-in |
| `fingerprint` | what it depends on besides its files and version (the declarations it compares with) |
| `check(context)` | the findings on its scope |

Rules written as D4rt scripts are declared in the build files (`checks:
scripts:`) and listed by `scriptRulesOf(model)` ([d4rt.md](d4rt.md)).
`builtinRules` lists the native rules: today `config.schemas-fresh`, which holds the
committed JSON schemas of the build files and of the model's JSON
(`buildkit :model --json`) to what their Dart declarations render (`buildkit :config-schemas` fixes a finding).

## A run

1. **Items.** One item per rule and scope: a `file` or `project` rule per
   selected project (the natures of its target permitting), a `repository`
   rule per repository of the project scope, a `workspace` rule once. Each
   item's configuration comes from the model (`ruleSettings`): parameters,
   severity, `off` with its reason, exceptions. A value set at a level the
   rule does not allow is a `checks.not-allowed` finding and is not applied.
   A rule's condition (its `applies`, or the deepest `checks: when:`) is an
   eval callback: where it is false the item is skipped with it as the
   reason.
2. **Cache keys.** An item's key covers the rule's id, version and
   fingerprint, the tool's and the Dart SDK's versions, the scope, the
   effective parameters, severity and exceptions, the content hash of every
   declared input and the external tools' versions. Content hashes are taken
   on demand and kept by size and modification time
   (`.dart_tool/buildkit/check-hashes.json` of the workspace folder), so an
   unchanged file is not read again.
3. **Cache.** Every verdict is kept, failing ones with their findings
   (`.dart_tool/buildkit/check-cache/`, written atomically, the oldest pruned
   past 5000 entries). A rule that is not deterministic is never cached;
   `useCache: false` (`--no-cache`) runs every item.
4. **Batches.** The items not served from the cache are grouped per scope:
   one project (or repository) with all its file and project rules, run one
   after the other on the scope's snapshot — its file list (one walk of the
   folder, nested projects left to their own scopes) and each file's text and
   YAML read once for every rule of the batch. Workspace rules run as one
   batch over the selection. With `jobs` above 1 the batches run in
   long-lived worker isolates, one batch per worker at a time; a batch's
   D4rt rules run after its native ones, one after the other, and D4rt
   batches go only to the first `interpreterJobs` workers, which keep their
   interpreter warm for the run ([d4rt.md](d4rt.md)). With one job the
   native batches run in the runner's isolate and the D4rt batches in one
   worker isolate. A batch whose items all come from the cache builds no
   snapshot.

   **Timeouts.** An item may run for its rule's `timeout` (900 s unless the
   rule says otherwise; `CheckOptions.itemTimeout` sets it for a whole run).
   An item in a worker that does not answer within it is stopped: the worker
   isolate is ended, the item reported `timed-out` (`stopped after its
   timeout of 900 s`, never cached, failing the run), and the batch goes on
   from its next item on a fresh worker. A native item in the runner's own
   isolate is reported `timed-out` once it yields past its timeout.
5. **Exceptions.** A finding an exception covers (its rule, its path glob
   relative to the file's folder, its `match` against the finding's subject)
   is reported excepted and does not fail its item. An exception in a
   `buildkit.yaml` covers only its project. One with a `count` covers exactly
   that many findings or none. An exception past its `until` date or whose
   todo is completed is a `checks.expired-exception` finding and covers
   nothing; one that matches nothing is a `checks.stale-exception` finding (a
   workspace or repository exception is judged only by a run whose scopes
   were not narrowed).
6. **Result.** An item fails when it has an error finding no exception
   covers; a rule that throws is an `error` item, and the run goes on. The
   record (`CheckRun.record`) holds every item with its findings, the parts
   (selection, cache keys, each batch, exceptions) and the cache's hits and
   misses; `CheckRun.batches` times each batch. Exit code 1 when an item
   failed.

## Selection

`CheckSelection`: projects (globs on id, name or path), repositories, paths
(the projects at, below or above them) and rules (an id, or a group:
`links` selects `links.*`). `changed: true` runs the full selection, served
from the cache, and reports only the findings in files changed against HEAD
(git) and the findings that are new against the last stored run of the
workspace folder.
