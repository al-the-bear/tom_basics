# The POM: records, configuration and journals

Beside its todos ([pom.md](pom.md)), the POM reads and writes the other files of the `_ai` folder: the extension `PomRecords` on `Pom`, exported from `package:tom_aibuild_base/pom.dart`. Each concept is read into its generated class of `tom_aiom_dart`, at the path the class's `storage` names below the `_ai` folder (the workspace aspects below the Tom root). Each is written by the write discipline the AIOM gives it:

| Discipline | Concepts | How |
| --- | --- | --- |
| Document edit | quest record and products, document headers, short description, process definition, flow facet, role type, role, aspect, aspect-guideline section, package types, workspace aspects | the file's own text changed only where an edit reaches |
| Lock protocol | quest configuration, the quest file and each host's; release-todo runs; partner placements | a document edit under the file's lock |
| Append only | Q&A journal, host trail | one writer per host, blocks appended at the end |
| Atomic file | Q&A trail | one file per entry, completed in place by the host that wrote it |
| Merged or rewritten | memory (curated files, candidates), review records | a curated section replaced where it stands; facts and candidates merged newest first; a review record written whole ([pom_runtime.md](pom_runtime.md) has the running state) |

The rules are the TypeScript API's (`tom_aiom_ts_api`) and the VS Code extension's writers; the AIOM conformance suite holds the POM to them (`test/pom/pom_records_conformance_test.dart` runs the suite's cases of these concepts through the POM).

## Reading

```dart
final pom = Pom.load(model, host: 'mbp');
final read = pom.readQuestRecord('ai_runtime');
if (read.problems.isEmpty) print(read.record!.key);
```

A read never throws. `RecordRead` holds the record (null when it does not read), its JSON form, the text, its revision and the problems: a missing file (`missing`), a file that is no YAML (`parse`), or what the generated class refuses, each with its code, JSON Pointer and line. The revision is `textRevision(text)`, the first 16 hex digits of the text's SHA-256; a write takes it as `expectedRevision`.

| Concept | Read | Edit |
| --- | --- | --- |
| Quest record | `readQuestRecord(quest)`, `questProducts(quest)` | `editQuestRecord` |
| Document header | `readDocumentHeader(quest, document)` | `editDocumentHeader` |
| Short description | `readShortDescription(quest)` | `editShortDescription` |
| Process definition | `readProcess(process)`, `processIds()` | `editProcess` |
| Flow facet | `readFlowFacet(process)` | `editFlowFacet` |
| Role type, role | `readRoleType(id)`, `readRole(id)` | `editRoleType`, `editRole` |
| Aspect, section | `readAspect(aspect)`, `readAspectSection(aspect)` | `editAspect`, `editAspectSection` |
| Package types | `readPackageTypes()` | `editPackageTypes` |
| Workspace aspects | `readWorkspaceAspects()` | `editWorkspaceAspects` |
| Quest configuration | `readQuestConfig(quest)`, `readHostConfig(quest, host)`, `readQuestConfigLayers(quest)` | `editQuestConfig`, `editHostConfig`, `setQuestConfigKey` |
| Release-todo run `config/release-todo-run.<todo>.yaml` | `readReleaseTodoRun(quest, todo)` | `writeReleaseTodoRun`, `editReleaseTodoRun`, `removeReleaseTodoRun` |
| Partner placements `config/partner-placements.<quest>.yaml` | `readPartnerPlacements(quest)` | `editPartnerPlacements` |

A todo's process positions are its `processes` entries: `processPositions(quest, id)` reads them (a reference entry's from its record); `moveProcess` writes them ([pom.md](pom.md)).

## Document edit

An edit is a list of `YamlDocumentEdit`s: `set`, `remove` or `append` at a JSON Pointer (`YamlDocumentEdit.at('set', '/key', 'AR')`). The edit:

1. is refused (`changed`) when `expectedRevision` is given and the file differs from it;
2. changes only the lines the edit reaches: comments, key order, quoting, block scalars and line endings stay as they were; a new value is written as npm `yaml` writes it;
3. is read back into the generated class and refused (`invalid`, with the pointer) when the class refuses the result; nothing is written then;
4. is written atomically (a temporary file renamed over it, a link written at its real path) and read back (`check`).

A Markdown record changes only its own lines: a document header its DocSpec line and title, a short description its title, summary paragraph, `**Repositories:**` and `**State:**` lines. `RecordWriteResult` says whether it is done (`ok`), why not (`code`, `error`, `pointer`), the JSON form before and after, the texts and the new revision.

The editors are also functions on a text: `editYamlDocument`, `editDocumentHeader`, `editShortDescription`, and `editRecordFile` for any record file with a `RecordCodec` of its class. `renderYamlDocument` renders a value as the TypeScript API's `yaml` writes it (npm's `yaml` 2.9.1 with a fixed `stringify()`, [pom_runtime.md](pom_runtime.md)); its `lineWidth` (default 0: never folded, the width of the document edits) folds long strings as npm does ([pom_runtime.md](pom_runtime.md) has the running-state writers' widths).

## The quest configuration and the lock protocol

The quest configuration is two files: `config/extension_config.<quest>.yaml`, the same on every host, and `config/extension_config.<host>.<quest>.yaml`, one per host. Every window and tool may write them at once, so each edit runs under the file's lock:

1. the file is resolved to its real path (a link is followed);
2. the lock `<real file>.lock` is created exclusively, holding the pid, host, time and a token; a lock older than five seconds is a crashed writer's and is taken over, a fresh one is waited for (at most eleven seconds by default, `lockWait`), then the edit is refused (`locked`);
3. the file is read again under the lock and only the edit is applied to what it holds then;
4. the file is written atomically and the lock removed, only while it still holds this writer's token.

A missing file is created. The quest layer's keys are the `config` sections of both files: `readQuestConfigLayers` answers the host file's merged over the quest file's (objects key by key, lists and scalars replaced). `setQuestConfigKey(quest, keyPath, value, inHostFile:)` sets one key there; a null value removes it, and removing a key that is not there is done already. The lock itself is `acquireFileLock` and `withFileLock`.

## Journals

| Journal | Read | Write |
| --- | --- | --- |
| Host trail `history/trail.<host>.md` | `readHostTrail(quest, host)` | `appendHostTrail(quest, entry)` |
| Q&A journal `qa.<host>.<quest>.md` | `readQaJournal(quest, host)` | `appendQaJournal(quest, entries)` |
| Q&A trail `question_and_answers/*.qa.yaml` | `readQuestQaTrail(quest)` | `writeQuestQaTrail(quest, record)`, `updateQuestQaTrail(file, record)` |
| Memory `memory/<file>.md`, `memory/candidates.<host>.md` | `readMemory(quest, file)`, `readMemoryCandidates(quest, host)`, `memory(quest).files()` | `memory(quest)`: `replaceSection`, `addFacts`, `addCandidates`, `removeCandidates`, `deleteFile` |
| Review record `reviews/<unit>/review-<round>.md` | `readReviewRecord(quest, unit, round)`, `reviewRecords(quest)`, `memory(quest).reviewRounds(unit)` | `memory(quest).writeReview(record)` |

The host trail and the Q&A journal are written only by their host, at the end, in the extension's block format; earlier blocks stay byte for byte. A new Q&A journal starts with its header. A read refuses a line the grammar does not allow (`PomReadException`: `parse`, or the generated class's code at `/entries/<n>/...`).

A curated memory section's body is replaced where it stands (`replaceSection`: the first heading of that text, the section ending at the next heading of the same or a higher level; a `##` line inside fenced code stays in its section); a missing section is added at the end. Facts (`addFacts`) and this host's candidates (`addCandidates`, each naming its session and curated file) are stamped, deduplicated by time and text and written newest first; only its host writes a candidates file. A review record is written whole from its JSON form, as the extension writes it, and refused (`invalid`, nothing written) when it would not read back.

A Q&A trail record is a file of its own, `<yyyymmdd_hhmmss>_<description>.qa.yaml`, created exclusively (a name taken gets `-2`, `-3`, ...). Its keys are written in a fixed order. Only the host that wrote a record rewrites it (atomically; another host is refused, `host`). Its first line is the `$schema` line of the Tom root's schema: the root is the nearest folder above the file's real folder (links resolved, as for a workspace folder's `_ai` mount) that holds `.tom/tom_root.yaml`, and the path is written relative to the real folder. A `.tom` without `tom_root.yaml`, such as `~/.tom`, is passed over; without a root there is no line.
