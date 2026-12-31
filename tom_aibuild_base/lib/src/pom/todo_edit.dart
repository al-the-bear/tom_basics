/// The POM's edits of a todo file's text, pure: each is a splice through
/// `tom_todo_model`'s codec, so comments, key order and unknown keys stay as
/// written and only the changed keys' lines differ. The file writes of [Pom]
/// are these edits plus reading, writing and the `blocking` sync.
library;

import 'package:tom_todo_model/tom_todo_model.dart';

/// An edit the POM refuses: [code] says why (`notFound`, `invalid`,
/// `refused`), [message] for a person.
class PomEditException implements Exception {
  /// An edit refused with [code].
  const PomEditException(this.code, this.message);

  /// `notFound` (no such todo), `invalid` (the model refuses the result),
  /// `refused` (the edit is not allowed, e.g. a relocation's rule).
  final String code;

  /// What is wrong, for a person.
  final String message;

  @override
  String toString() => '$code: $message';
}

/// [item]'s flat form (`TomItem.toMap`) with [changes] applied: each key
/// replaces the value as a whole; a `null` removes it.
Map<String, Object?> pomTodoMapWith(
  TomItem item,
  Map<String, Object?> changes,
) {
  final map = item.toMap();
  for (final e in changes.entries) {
    if (e.value == null) {
      map.remove(e.key);
    } else {
      map[e.key] = e.value;
    }
  }
  return map;
}

/// The text of [file] with todo [index] changed by [changes] (see
/// [pomTodoMapWith]). Throws [PomEditException] `invalid` when the item model
/// refuses the result, `notFound` when the todo cannot be edited (the model
/// does not read it).
String pomTodoTextWith(
  TomTodoFile file,
  int index,
  Map<String, Object?> changes,
) {
  final entry = file.entries[index];
  final item = entry.item;
  if (item == null) {
    throw PomEditException(
      'notFound',
      'todo ${entry.id} cannot be edited: ${entry.error}',
    );
  }
  final TomItem edited;
  try {
    edited = TomItem.fromMap(pomTodoMapWith(item, changes));
  } on Object catch (e) {
    throw PomEditException('invalid', 'todo ${entry.id}: $e');
  }
  return file.withItem(index, edited);
}

/// The text of [file] with its file key [key] set to [value] (`null`
/// removes it). `todos` is edited through the todos.
String pomTodoFileKeyWith(TomTodoFile file, String key, Object? value) {
  if (key == 'todos') {
    throw const PomEditException('refused', 'todos is edited through items');
  }
  return file.withFileKey(key, value);
}

/// The change that appends the dated note [text] to [item]'s notes: a
/// paragraph `<date>: <text>` after a blank line.
Map<String, Object?> pomNoteChange(TomItem item, String date, String text) {
  final note = '$date: $text';
  final notes = item.toMap()['notes'] as String? ?? '';
  return {'notes': notes.isEmpty ? note : '${notes.trimRight()}\n\n$note'};
}

/// The change that adds [ref] to [item]'s `blocked_by`, or an empty change
/// when it is there already.
Map<String, Object?> pomBlockedByChange(TomItem item, String ref) {
  final list = [...(item.toMap()['blocked_by'] as List? ?? const [])];
  if (list.contains(ref)) return const {};
  return {
    'blocked_by': [...list, ref],
  };
}

/// The `processes` entry of [item] for [process] (and [owner]: entries are
/// unique by process and owner), or null.
TomTodoProcess? pomProcessOf(TomItem item, String process, {String? owner}) {
  for (final entry in item.workflow?.processes ?? const <TomTodoProcess>[]) {
    if (entry.process == process && entry.owner == owner) return entry;
  }
  return null;
}

/// The change that moves [item]'s process [process] (of [owner]) to
/// [position], the process stack as the process engine writes it. With [at]
/// the move is recorded in the entry's history (newest last, at most
/// [historyLimit] moves). Throws [PomEditException] `notFound` when the todo
/// carries no such process.
Map<String, Object?> pomProcessPositionChange(
  TomItem item,
  String process,
  Object? position, {
  String? owner,
  String? at,
  String? by,
  int historyLimit = TomTodoProcess.defaultHistoryLimit,
}) {
  if (pomProcessOf(item, process, owner: owner) == null) {
    throw PomEditException(
      'notFound',
      'todo ${item.id} carries no process $process'
          '${owner == null ? '' : ' of $owner'}',
    );
  }
  TomTodoProcess moved(TomTodoProcess entry) {
    final copy = entry.copy()..position = position;
    if (at != null) {
      copy.addMove(
        TomTodoProcessMove(position: position, at: at, by: by),
        limit: historyLimit,
      );
    }
    return copy;
  }

  return {
    'processes': [
      for (final entry in item.workflow?.processes ?? const <TomTodoProcess>[])
        if (entry.process == process && entry.owner == owner)
          moved(entry).toMap()
        else
          entry.toMap(),
    ],
  };
}

/// The texts after todo [index] of [source] (named [fileName]) moves to its
/// `-archived` ([TomTodoRelocationKind.archive]) or `-deleted` sibling on
/// [now]: the sibling's, the source's and, for an archived todo with
/// decisions, the quest's decisions journal's. [target] and [journal] are
/// those files' current texts (null: new). Throws [PomEditException]
/// `refused` when the move is not allowed (a sibling keeps its todos, only a
/// completed todo is archived, a completed todo is not deleted).
({String targetText, String sourceText, String? journalText})
pomPlanRelocation({
  required TomTodoFile source,
  required String fileName,
  required int index,
  required TomTodoRelocationKind kind,
  required DateTime now,
  String? target,
  String? journal,
}) {
  final refusal = tomTodoRelocationRefusal(source, fileName, index, kind);
  if (refusal != null) throw PomEditException('refused', refusal);
  return tomPlanTodoRelocation(
    source: source,
    fileName: fileName,
    index: index,
    kind: kind,
    now: now,
    target: target,
    journal: journal,
  );
}
