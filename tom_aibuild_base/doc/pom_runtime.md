# The POM: running state and Needs attention

The files the windows, agentkit and other programs write while they run: the queue, the sessions, the chat variables and the panel state of the windows, and the machine-wide Needs-attention store. The extension `PomRuntime` on `Pom` gives each as an object, written for the POM's host; import `package:tom_aibuild_base/pom.dart`. The formats are the VS Code extension's; the AIOM conformance suite holds the POM to them (`test/pom/pom_records_conformance_test.dart`).

```dart
final pom = Pom.load(model, host: 'mbp');
pom.queue.setRunSettings('ai_runtime', 'default', {'auto-send-enabled': true});
final session = pom.sessions.read('ai_runtime', 'chat');
pom.machineState.setChatVariables('ai_runtime', {'quest': 'ai_runtime'}, source: ChatVariableSource.agent);
final attention = pom.attention(attentionFolderFrom(Platform.environment));
```

## The write discipline of the running state

Several writers may hold the same file at once — two windows, a window and agentkit, the Claude application. Every running-state write is `lockedRewrite`, the same discipline as the TypeScript API's (decision DP-part-ts-api-4):

1. the file's lock `<real file>.lock` is taken (the lock protocol of [pom_records.md](pom_records.md)); a fresh lock held longer than `lockWait` refuses the write (`locked`);
2. the file is read again under the lock;
3. the revision the caller read (`expectedRevision`, the content hash `textRevision`) is checked; a stale writer is refused (`changed`) and reads again; `createOnly` refuses a file that exists;
4. the caller's change gets the file as it is now and answers the new content (`keepRunningState`: no change; null: the file is deleted);
5. the result is checked with the generated class (`invalid`, nothing written), written atomically and read back.

Every write renders the whole file as the extension and the TypeScript API write it (`renderRunningState`), so the file is byte for byte theirs: YAML as the TypeScript API's `yaml` writes it at the writer's line width — `RunningStateFormat.yaml` at 120 (the queue entries, settings and inbox, the panel state, the timed requests), `RunningStateFormat.chatVariablesYaml` at 80 (the chat variables) — with long strings folded as npm folds them, a queue entry starting with its schema line; JSON with two spaces and a final newline. That `yaml` is the fork `al-the-bear/tom_yaml` (tag `v2.9.1-tom.1`): npm's `yaml` 2.9.1 with a fixed `stringify()`, so every text reads back as its value (npm's 2.9.1 does not for a folded block whose first line is more-indented or that holds a whitespace-only line, double quotes with a single-space line between line breaks, a whitespace-only value, or a leading space at the root), and wherever 2.9.1's text reads back, the fork's is the same.

A host reloads what others changed: `RunningStateWatch` (or `pom.queue.watch`) reports the files whose revision changed, once per burst of file events, with an optional poll; the host's own writes (`noteOwnWrite`) and touches without a change are not reported.

## The queue (`pom.queue`)

The folder `_ai/queue` of the machine's windows.

| Part | File | Writes |
| --- | --- | --- |
| Entries | `<host>_<workspace>_<yymmdd_hhmmss>[-<token>]_<quest>.<kind>.entry.queue.yaml` (`queueEntryFileName`) | `writeEntry`, `updateEntry`, `deleteEntry`; `meta.updated` stamped, `meta.created` on a new entry; a new file starts with the schema line |
| Settings | `queue-settings.yaml` | `updateSettings`, `setRunSettings(quest, run, settings)` (merged key by key; null removes the run); keys the caller does not touch stay |
| Inbox | `<host>_<workspace>_<yymmdd_hhmmss>-<token>.inbox.queue.yaml` (`queueInboxFileName`) | `writeInboxItem`: a dot file hard-linked into place, never over an existing file (`exists`) |

An inbox file is claimed by an atomic rename to `<file>.claimed-<claimant>` (`claimInboxFile`): of two windows claiming one file exactly one gets it, the other `taken`. A claim older than two minutes was left by a window that stopped (`staleInboxClaims`) and is claimed again. A claimed file that does not read is set aside as `<file>.rejected` (`rejectClaimedInboxFile`); one whose item is queued is deleted (`finishClaimedInboxFile`). `entryFiles` and `inboxFiles` list a workspace's files on a host, oldest first.

## Sessions (`pom.sessions`)

`_ai/quests/<quest>/history/<host>/<session>.session.json`, two-space JSON with a final newline. A session name is letters, digits, `_` and `-`, starting with a letter or digit; a run's session adds `@<run>`. `write` stamps `updatedAt` (and `createdAt` on a new session), `update` changes the session as it is now (`missing` without one), `delete` removes only the `.session.json`; `list` names a quest's sessions on a host.

## Chat variables and panel state (`pom.machineState`)

Machine-local, not tracked.

- **Chat variables:** `_ai/chat_variables/<workspace>.<host>.chatvariable.yaml`, a run's custom set `<workspace>.<host>.<run>.chatvariable.yaml`. `setChatVariables(workspace, changes, source:, run:)` sets the built-in variables (`quest`, `role`, `activeProjects`, `todo`, `todoFile`) in the window's file and custom ones in the run's set (the default run's in the window's file); null or `''` removes a custom variable. Each change is logged in the window's change log, the last 100 kept; a run's entries name the run.
- **Panel state** in `_ai/local/` (`LocalStateKind`): the prompt panel of a section `<workspace>.<section>.prompt-panel.yaml`, the Chat Variables panel `<workspace>.chatvars.yaml`, the timed requests `<host>_<workspace>.timed.yaml`, a window's state `<window>.window-state.json`. `readLocalState` and `updateLocalState` read and change them.

## Needs attention (`pom.attention(folder)`)

The machine-wide store of what needs the user, outside `_ai`: `items/<id>.json` (open), `closed/<id>.json`, `answers/<id>.json` (the user's click), `notified/<id>` (the one window that told the user) and `seen.json` (the read marker). The folder is a parameter; the library never reads the environment. A host passes `attentionFolderFrom(Platform.environment)`: `TOM_ATTENTION_DIR` when set, else `~/.tom/attention` (`%USERPROFILE%\.tom\attention` on Windows).

```dart
final id = attention.post(
  title: 'The CI run waits on a stale Flutter lock',
  mode: AttentionMode.wait,
  actions: [
    AttentionActions.copy('copy', 'Copy the command', command: 'rm -f /opt/flutter/bin/cache/lockfile'),
    AttentionActions.answer('keep', 'Keep waiting'),
  ],
);
final result = await attention.waitForAnswer(id, timeout: const Duration(minutes: 30));
attention.close(id);
```

The items are the generated classes (`AttentionItem`, `AttentionAction`, `AttentionAnswer`, `AttentionSeen`). `post` generates the id (`att-<yymmdd>-<hhmmss>-<4 random>`), fills in the source (host, script, current folder, process id, `quest` and `run` when given) and refuses an invalid item (`AttentionException`): what the generated class refuses, and a blank title, label, command or prompt, or an action id twice. Every file goes through a dot-named temporary file renamed over it.

| Call | Does |
| --- | --- |
| `item(id)`, `entry(id)` | the item, open or closed, with its answer |
| `list(includeClosed:)`, `waiting()` | the items newest first, with their answers; those someone waits on (open, `wait`, not answered) |
| `close(id)`, `noteTodo(id, todoId)` | moves an item to `closed/` with `closed: true`; notes a todo made from it (`todos`) |
| `answerOf(id)`, `writeAnswer(id, action, window:)`, `waitForAnswer(id, timeout:)` | the user's click; records one; polls for it until answered, closed or timed out |
| `readSeen()`, `markSeen(created)`, `AttentionStore.isNew(item, seen)` | the read marker, moved up only |
| `claimNotice(id)` | true for exactly one caller on the machine |
| `prune()` | deletes what is older than 30 days; `list` prunes first |

The command `tom_attention` in tom_build_base keeps its own copy of the store until the merge of the agentkit migration retires it.
