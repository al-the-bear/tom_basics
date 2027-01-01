/// Keeps `blocking` in step with `blocked_by` after a todo file is written,
/// across every quest — the rules of the TypeScript API's `todoBlocking.ts`
/// (and the extension's `todoBlockingSync.ts`), so both sides write the same
/// lists:
///
/// - A todo's scope is its quest when its file lies directly in
///   `_ai/quests/<quest>/`, else the file itself.
/// - A `blocked_by` entry names a bare id in its own scope, or
///   `<quest>/<id>` in another quest.
/// - A todo's `blocking` lists every live todo whose `blocked_by` names it:
///   by bare id from its own scope, as `<quest>/<id>` from another quest (a
///   todo in a file scope cannot be named from elsewhere), sorted, no
///   repeats.
/// - A reference entry (`{id, ref: <quest>/<id>}`) stands for the record it
///   names: a `blocked_by` naming it blocks the record, which carries the
///   `blocking`; the reference entry never does (a stray `blocking` on it is
///   removed when the sync touches it).
/// - The live corpus is every quest's live files: not the `-archived` /
///   `-deleted` siblings, not the suggested todos, not the session files
///   (they lie below the quest folder).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_todo_model/tom_todo_model.dart';

import 'todo_file_name.dart';

/// A todo's place: its scope (`quest:<quest>` or `file:<absolute path>`)
/// and its id.
class PomTodoAddress {
  /// The todo [id] in the scope [scopeKey].
  const PomTodoAddress(this.scopeKey, this.id);

  /// `quest:<quest>` or `file:<absolute path>`.
  final String scopeKey;

  /// The todo's id.
  final String id;

  @override
  bool operator ==(Object other) =>
      other is PomTodoAddress && other.scopeKey == scopeKey && other.id == id;

  @override
  int get hashCode => Object.hash(scopeKey, id);

  @override
  String toString() => '$scopeKey $id';
}

/// A todo as the sync sees it: its scope, its id and both ends of the
/// relation.
class PomTodoRelation {
  /// The relation of todo [id] in [scopeKey] ([quest] when a quest scope).
  const PomTodoRelation({
    required this.scopeKey,
    required this.quest,
    required this.id,
    required this.blockedBy,
    required this.blocking,
    this.ref,
  });

  /// `quest:<quest>` or `file:<absolute path>`.
  final String scopeKey;

  /// The quest of a quest scope, else null.
  final String? quest;

  /// The todo's id.
  final String id;

  /// Its `blocked_by` entries as written.
  final List<String> blockedBy;

  /// Its `blocking` entries as written.
  final List<String> blocking;

  /// A reference entry's record, `<quest>/<id>`: the relation belongs to it,
  /// never to the entry. Null for a todo of its own.
  final String? ref;

  /// Its place.
  PomTodoAddress get address => PomTodoAddress(scopeKey, id);
}

/// One todo whose `blocking` the sync rewrote.
class PomBlockingChange {
  /// [id] of [file] now blocking [blocking]; the file went from [before] to
  /// [after].
  const PomBlockingChange({
    required this.file,
    required this.id,
    required this.blocking,
    required this.before,
    required this.after,
  });

  /// The file rewritten.
  final String file;

  /// The todo.
  final String id;

  /// Its new `blocking` list (empty: the key removed).
  final List<String> blocking;

  /// The file's text before and after the rewrite.
  final String before;

  /// The file's text after the rewrite.
  final String after;
}

/// The scope of the todo file [file] (absolute, resolved) under [aiFolder]
/// (absolute, resolved): its quest when it lies directly in
/// `<aiFolder>/quests/<quest>/`.
({String scopeKey, String? quest}) pomTodoScopeOf(
  String aiFolder,
  String file,
) {
  final rel = p.relative(file, from: p.join(aiFolder, 'quests'));
  final parts = p.split(rel);
  if (!rel.startsWith('..') && !p.isAbsolute(rel) && parts.length == 2) {
    return (scopeKey: 'quest:${parts[0]}', quest: parts[0]);
  }
  return (scopeKey: 'file:$file', quest: null);
}

/// What a `blocked_by` entry [ref] written in [fromScopeKey] names, or null
/// for an entry that names nothing.
PomTodoAddress? pomResolveTodoRef(String ref, String fromScopeKey) {
  final value = ref.trim();
  if (value.isEmpty) return null;
  final slash = value.indexOf('/');
  if (slash < 0) return PomTodoAddress(fromScopeKey, value);
  final quest = value.substring(0, slash);
  final id = value.substring(slash + 1);
  if (quest.isEmpty || id.isEmpty || id.contains('/')) return null;
  return PomTodoAddress('quest:$quest', id);
}

/// [s] as a YAML scalar: plain for an id or a reference (the id rules keep
/// them plain), double-quoted otherwise.
String _scalar(String s) =>
    RegExp(r'^[\p{L}\p{N}_][\p{L}\p{N}_./-]*$', unicode: true).hasMatch(s)
    ? s
    : jsonEncode(s);

String? _refOf(Object? v) => v is String && v.trim().isNotEmpty ? v : null;

List<String> _strings(Object? v) => [
  if (v is List)
    for (final x in v)
      if (x is String && x.trim().isNotEmpty) x,
];

/// The relations of the todo file [file]'s [text] (none when it cannot be
/// read).
List<PomTodoRelation> pomRelationsOfText(
  String aiFolder,
  String file,
  String? text,
) {
  if (text == null || text.isEmpty) return const [];
  final TomTodoFile parsed;
  try {
    parsed = TomTodoFile.parse(text);
  } on Object {
    return const [];
  }
  final scope = pomTodoScopeOf(aiFolder, file);
  return [
    for (final e in parsed.entries)
      if (e.id.isNotEmpty)
        PomTodoRelation(
          scopeKey: scope.scopeKey,
          quest: scope.quest,
          id: e.id,
          blockedBy: _strings(e.raw['blocked_by']),
          blocking: _strings(e.raw['blocking']),
          ref: _refOf(e.raw['ref']),
        ),
  ];
}

/// How [blocker] is named in the `blocking` list of a todo in the scope
/// [targetScopeKey]: its bare id in the same scope, `<quest>/<id>` from
/// another; null when it lies in a file scope (no other scope can name it).
String? pomBlockingRefFor(PomTodoRelation blocker, String targetScopeKey) {
  if (blocker.scopeKey == targetScopeKey) return blocker.id;
  return blocker.quest == null ? null : '${blocker.quest}/${blocker.id}';
}

/// The address [address] stands for: the record a reference entry of
/// [records] names (its `ref`), else [address] itself. A `blocked_by`
/// naming a reference entry blocks its record.
PomTodoAddress pomRecordAddress(
  PomTodoAddress address,
  Iterable<PomTodoRelation> records,
) {
  for (final r in records) {
    if (r.ref != null && r.address == address) {
      return pomResolveTodoRef(r.ref!, r.scopeKey) ?? address;
    }
  }
  return address;
}

/// The `blocking` list [target] should carry, from every relation in
/// [records] (a `blocked_by` naming a reference entry counted for its
/// record).
List<String> pomExpectedBlocking(
  PomTodoAddress target,
  Iterable<PomTodoRelation> records,
) {
  final refs = <String>{};
  for (final r in records) {
    for (final ref in r.blockedBy) {
      final named = pomResolveTodoRef(ref, r.scopeKey);
      if (named == null || pomRecordAddress(named, records) != target) {
        continue;
      }
      final name = pomBlockingRefFor(r, target.scopeKey);
      if (name != null) refs.add(name);
    }
  }
  return refs.toList()..sort();
}

/// The todos whose `blocking` a write can have changed: those named by a
/// `blocked_by` of the written file before or after it, and (with
/// [ownTodos]: the file is no archived or deleted sibling) the file's own
/// todos.
List<PomTodoAddress> pomAffectedByWrite(
  List<PomTodoRelation> before,
  List<PomTodoRelation> after,
  bool ownTodos,
) {
  final out = <PomTodoAddress>{};
  for (final r in [...before, ...after]) {
    for (final ref in r.blockedBy) {
      final named = pomResolveTodoRef(ref, r.scopeKey);
      if (named != null) out.add(named);
    }
  }
  if (ownTodos) {
    for (final r in after) {
      out.add(r.address);
    }
  }
  return out.toList();
}

/// Whether two reference lists name the same todos, in any order and with
/// any repeats.
bool pomSameRefs(List<String> a, List<String> b) =>
    a.toSet().length == b.toSet().length && a.toSet().containsAll(b);

/// The parsed relations of the live files, kept while a file's modification
/// time and size are unchanged.
class PomBlockingCache {
  final Map<
    String,
    ({DateTime modified, int size, List<PomTodoRelation> records})
  >
  _files = {};

  /// The relations of [file], parsed again only when it changed.
  List<PomTodoRelation> recordsOf(String aiFolder, String file) {
    final FileStat stat = FileStat.statSync(file);
    if (stat.type == FileSystemEntityType.notFound) {
      _files.remove(file);
      return const [];
    }
    final hit = _files[file];
    if (hit != null && hit.modified == stat.modified && hit.size == stat.size) {
      return hit.records;
    }
    final String text;
    try {
      text = File(file).readAsStringSync();
    } on Object {
      return const [];
    }
    final records = pomRelationsOfText(aiFolder, file, text);
    _files[file] = (modified: stat.modified, size: stat.size, records: records);
    return records;
  }

  /// Forgets [file] (it was just written).
  void forget(String file) => _files.remove(file);

  /// How many files it holds (for tests).
  int get size => _files.length;
}

/// Every live todo file of every quest under [aiFolder]: not the siblings,
/// not the suggested todos, not the files below a quest folder.
List<String> pomLiveQuestTodoFiles(String aiFolder) {
  final root = Directory(p.join(aiFolder, 'quests'));
  if (!root.existsSync()) return const [];
  final files = <String>[];
  for (final quest in root.listSync()) {
    if (quest is! Directory) continue;
    for (final f in quest.listSync()) {
      if (f is! File || !f.path.endsWith(kTodoFileSuffix)) continue;
      if (PomTodoFileName.of(f.path).isLiveCorpus) files.add(f.path);
    }
  }
  return files..sort();
}

/// After [file] (absolute, resolved, under [aiFolder]) went from
/// [beforeText] (null: it did not exist) to [afterText], rewrites the
/// `blocking` of every live todo the write can have changed, through
/// [writeText] (the POM's atomic write). Answers what it rewrote.
List<PomBlockingChange> pomSyncBlockingAfterWrite({
  required String aiFolder,
  required String file,
  required String? beforeText,
  required String? afterText,
  required PomBlockingCache cache,
  required void Function(String file, String text) writeText,
}) {
  cache.forget(file);
  final terminal = PomTodoFileName.of(file).sibling != PomTodoSibling.live;
  final targets = pomAffectedByWrite(
    pomRelationsOfText(aiFolder, file, beforeText),
    pomRelationsOfText(aiFolder, file, afterText),
    !terminal,
  );
  if (targets.isEmpty) return const [];
  final files = pomLiveQuestTodoFiles(aiFolder);
  if (!terminal &&
      !files.contains(file) &&
      pomTodoScopeOf(aiFolder, file).quest == null) {
    files.add(file);
  }
  final records = <PomTodoRelation>[];
  final where = <PomTodoAddress, ({String file, PomTodoRelation record})>{};
  for (final f in files) {
    for (final r in cache.recordsOf(aiFolder, f)) {
      records.add(r);
      where[r.address] = (file: f, record: r);
    }
  }
  final byFile = <String, Map<String, List<String>>>{};
  for (final named in targets) {
    // A reference entry carries no `blocking` (a stray one goes); the
    // relation belongs to its record.
    final pointer = where[named];
    if (pointer != null &&
        pointer.record.ref != null &&
        pointer.record.blocking.isNotEmpty) {
      (byFile[pointer.file] ??= {})[named.id] = const [];
    }
    final target = pomRecordAddress(named, records);
    final found = where[target];
    if (found == null || found.record.ref != null) continue;
    final expected = pomExpectedBlocking(target, records);
    if (pomSameRefs(found.record.blocking, expected)) continue;
    (byFile[found.file] ??= {})[target.id] = expected;
  }
  final changes = <PomBlockingChange>[];
  for (final MapEntry(key: path, value: perId) in byFile.entries) {
    final before = File(path).readAsStringSync();
    var text = TomTodoFile.parse(before);
    for (final MapEntry(key: id, value: blocking) in perId.entries) {
      final entry = text.entryFor(id);
      if (entry == null) continue;
      final item = entry.item;
      if (item == null) {
        // A reference entry with a stray `blocking`: the model refuses it (a
        // reference entry has exactly `id` and `ref`), so it is written anew
        // with only those two, in its place.
        final ref = entry.raw['ref'];
        if (blocking.isNotEmpty || ref is! String) continue;
        final without = TomTodoFile.parse(text.withoutTodo(entry.index));
        text = TomTodoFile.parse(
          without.withInsertedBlock(
            '- id: ${_scalar(id)}\n  ref: ${_scalar(ref)}\n',
            at: entry.index,
          ),
        );
        continue;
      }
      // A new `blocking` lands right after `blocked_by` (the codec places a
      // new key by the item model's field order), so the two ends of the
      // relation sit together.
      final edited = item.copy()..blocking = List.of(blocking);
      text = TomTodoFile.parse(text.withItem(entry.index, edited));
    }
    writeText(path, text.text);
    cache.forget(path);
    for (final MapEntry(key: id, value: blocking) in perId.entries) {
      changes.add(
        PomBlockingChange(
          file: path,
          id: id,
          blocking: blocking,
          before: before,
          after: text.text,
        ),
      );
    }
  }
  return changes;
}
