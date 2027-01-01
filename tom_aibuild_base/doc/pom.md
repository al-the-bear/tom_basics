# The POM: todos

The POM is the object model of a Tom root's `_ai` folder in Dart. Its todo part reads the todo corpus in every todo file kind and writes it through `tom_todo_model`'s codec: there is no second Dart todo model. Import `package:tom_aibuild_base/pom.dart`, or the main library, which exports it. Its records, configuration and journals are in [pom_records.md](pom_records.md).

## Loading

```dart
final model = await WorkspaceModel.discover(Directory.current.path);
final pom = Pom.load(model, host: 'mbp');
```

`Pom.load` takes the `_ai` folder from the model's root. `Pom(aiFolder: ...)` takes one directly. The folder is resolved through links once, and every path passed in later is resolved the same way (`resolvePath`), so a todo is never seen twice through a linked `_ai`. `host` names this machine: its session todos lie under `history/<host>/sessions/`.

## Todo file kinds

`PomTodoFileName.of(name)` says what a file's name means. Its kind is the definition's location name, and its sibling state is live, archived or deleted.

| Name | Kind |
| --- | --- |
| `todos.<quest>.todo.yaml` | `own` |
| `todos-archived.<quest>.todo.yaml` / `todos-deleted.<quest>.todo.yaml` | `archived` / `deleted` |
| `todos-suggested.<quest>.todo.yaml` | `suggested` |
| `candidates.<quest>.todo.yaml` | `candidates` |
| `issues.<quest>.todo.yaml`, `issues.<product>.<quest>.todo.yaml` | `issueItems` |
| `history/<host>/sessions/<session>/session-todos.todo.yaml` | `session` |
| `workspace.todo.yaml` | `workspace` |
| any other `*.todo.yaml` of a quest folder | `topic` |

The `-archived` / `-deleted` suffix sits on the first dot-segment, so every kind has siblings (`candidates-archived.<quest>.todo.yaml`).

## Reading

| Reader | Reads |
| --- | --- |
| `readTodoFile(path)` | one file |
| `readQuestTodos(quest, siblings:, kinds:)` | a quest's files lying directly in its folder (default: the live ones) |
| `readAllTodos(...)` | the same for every quest |
| `readArchivedTodos`, `readDeletedTodos`, `readSuggestedTodos`, `readCandidates`, `readIssueItems` | one kind of a quest |
| `readSessionTodos(quest, session:)` | this host's session todos |
| `readWorkspaceTodos(folder)` | a workspace folder's `workspace.todo.yaml` |

**A read never throws.** `PomTodoFile.parse` parses the text as plain YAML first, then reads its todos through the codec. The file comes back with:

- `todos` and `entries`: what the model reads, with unknown keys kept;
- `document`: the YAML document, for rules that look at what the model cannot read;
- `problems`: each a `PomProblem` with path, 1-based line, code and JSON Pointer.

| Code | Meaning |
| --- | --- |
| `read` | the file cannot be read |
| `parse` | the text is no YAML |
| `typeMismatch` | the file is no mapping (`''`), or its `todos` is no list (`/todos`) |
| `required` | a todo without an id (`/todos/<i>/id`) |
| `invalid` | a todo the item model refuses, at the field that makes it refuse (`/todos/<i>/<key>`, the model's message) |

`PomTodoCorpus` holds the files read together:

- `find(quest, id)` takes a live file before an `-archived` sibling, and that before a `-deleted` one;
- `lookup('<quest>/<id>')` finds a todo by its qualified name;
- `resolve(hit)` follows a reference entry to its record, through chains, and gives null for a loop or a missing record.

## The corpus below the Tom root

`corpusFiles()` gives every `*.todo.yaml` below the Tom root (`corpusRoot`: the root given, else the folder holding `_ai`). The paths are relative with `/`, sorted, and each file is listed once: the walk follows no link and dedupes by real path. `readCorpus()` reads them all tolerantly. This is the corpus the `_ai` check rules judge. The walk leaves out:

- the build and tool folders (`corpusSkippedFolders`: `.git`, `node_modules`, `build`, `.dart_tool`, `.venv`, `ztmp`);
- test fixture folders (`corpusFixtureFolders`: any folder named `fixtures` or `test`): a todo file below one is a test's input;
- linked worktrees beside a main clone (`isLinkedWorktree`): a `<clone>@<branch>` folder whose `.git` file points into `.git/worktrees/` is a branch's copy.

A session folder such as `sessions/default@default` has the `@` but no `.git` file, and stays. `findCorpusFiles` in `lib/src/pom/corpus_walk.dart` is the one definition of the walk: the check rules' `AiCorpus.onDisk` uses it through the POM. The TypeScript API's `findCorpusFiles` follows the same rules, and the conformance case `todo_corpus_walk` holds the two to the same file list.

## The corpus as the `_ai` check rules read it

`AiCorpus` is the corpus the `_ai` scope's rules judge. `AiCorpus.onDisk(root)` walks with `Pom.corpusFiles()` and loads every file with `PomTodoFile.read`; a file that is no YAML document but could be read is read once more, in case it was torn mid-write. `AiCorpus.fromTexts` does the same for texts read from the git index. It holds, by root-relative path:

- `texts`: the text of every file that could be read;
- `data`: the plain data of every file that parses (`PomTodoFile.plain`), YAML 1.1's plain boolean words read as booleans, as the Python guard reads them;
- `parseErrors`: why a file does not parse (`PomTodoFile.parseError`, a `TodoParseError` `<path>: <message>` with its line, a duplicate mapping key marked).

The strict text read behind it is the POM's too: `decodeTodoBytes` (UTF-8, strictly), `parseTodoYaml` and `plainYaml` (`todo_text_read.dart`). A rule that looks at what the model cannot read takes the file's YAML document (`document`) or its raw todo mappings (`rawTodos`) from the same load.

## Writing

Every write is a splice into the file's own text: comments, key order and unknown keys stay as written, and only the changed keys' lines differ. A write:

1. is refused (`changed`) when `expected` is given and the todo differs from it: the caller read it, someone else wrote it since;
2. is written atomically: a temporary file beside it is renamed over it, and a link is written at its real path;
3. is read back and checked; a failed check puts the old text back (`check`);
4. keeps `blocking` in step across every quest.

| Write | Does |
| --- | --- |
| `updateTodo(path, id, changes, expected:)` | each key replaces the value as a whole; `null` removes it |
| `addNote(path, id, date, text)` | appends `<date>: <text>` as a paragraph |
| `addBlockedBy(path, id, ref)` | adds a bare id or `<quest>/<id>` |
| `moveProcess(path, id, process, position, owner:, at:, by:)` | sets a `processes` entry's position (entries are unique by process and owner); with `at` the move goes into its history, capped at ten moves by default |
| `setFileKey(path, key, value)` | a file-level key (`updated`, `quest`, ...) |
| `createTodo(path, item, at:, quest:, committedIds:, filedBy:)` | checks the id against the todo (or issue) id pattern and every id of the quest, live, archived and deleted |
| `archiveTodo(path, id)`, `deleteTodo(path, id)` | moves the todo to its stamped `-archived` / `-deleted` sibling; an archived todo with decisions goes into `decisions.<quest>.md`. Written in the tooling's order: the sibling, the journal, then the source |

`PomWriteResult` says whether it is done (`ok`), why not (`code`, `error`), the todo before and after, and the files it changed, each once, with the `blocking` rewrites. The codes are `notFound`, `changed`, `idInvalid`, `idTaken`, `invalid`, `refused`, `check` and `blocking`. With `blocking`, the write stands and only the sync failed.

The same edits are pure functions on a file's text: `pomTodoTextWith`, `pomNoteChange`, `pomBlockedByChange`, `pomProcessPositionChange`, `pomTodoFileKeyWith` and `pomPlanRelocation`. The conformance suite's Dart driver runs the todo cases through them.

## The `blocking` sync

These are the TypeScript API's rules, so both sides write the same lists:

- A todo's scope is its quest when its file lies directly in `_ai/quests/<quest>/`, else the file itself.
- A `blocked_by` entry names a bare id in its own scope, or `<quest>/<id>` in another quest.
- A todo's `blocking` lists every live todo that names it: by bare id from its own scope, as `<quest>/<id>` from another. The list is sorted, without repeats. A todo in a file scope cannot be named from elsewhere.
- The live corpus is every quest's live files. It leaves out the siblings, the suggested todos and the session files.

After a write, only the todos it can have changed are rewritten. A stat cache (`PomBlockingCache`) keeps unchanged files from being parsed again. A new `blocking` key lands right after `blocked_by`.
