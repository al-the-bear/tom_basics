/// The POM's todo part: the todo corpus of a Tom root's `_ai` folder, read
/// tolerantly in every todo file kind and written through `tom_todo_model`'s
/// codec (decision BP-16: no second Dart todo model).
///
/// Every write is a splice into the file's own text, written atomically (a
/// temporary file renamed over the file, a link written at its real path),
/// read back to check it holds the change (a failed check puts the old text
/// back), and followed by the `blocking` sync across every quest. A write is
/// refused when the todo changed since the caller read it.
library;

import 'dart:io';

import 'package:collection/collection.dart';
import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_todo_model/tom_todo_model.dart';

import 'blocking.dart';
import 'corpus_walk.dart';
import 'todo_edit.dart';
import 'todo_file_name.dart';
import 'todo_file_read.dart';

/// The todo [id] names when it is `<quest>/<id>` of another quest than
/// [quest] (a member of another quest's group, as a walk in [quest] runs
/// it): that quest and id; null for an id of [quest] itself.
({String quest, String id})? pomQualifiedTodoAddress(String quest, String id) {
  final slash = id.indexOf('/');
  if (slash <= 0) return null;
  final other = id.substring(0, slash);
  final bare = id.substring(slash + 1);
  return other != quest && bare.isNotEmpty && !bare.contains('/')
      ? (quest: other, id: bare)
      : null;
}

/// One todo of a corpus: the file and the entry.
class PomTodoHit {
  /// The entry [entry] of [file].
  const PomTodoHit(this.file, this.entry);

  /// The file it lies in.
  final PomTodoFile file;

  /// Its entry in the file.
  final TomTodoFileEntry entry;

  /// The quest of its file.
  String? get quest => file.quest;

  /// Its id.
  String get id => entry.id;

  /// The todo it points to (`<quest>/<id>`) when it is a reference entry,
  /// else null.
  String? get ref {
    final ref = entry.raw['ref'];
    return ref is String && ref.isNotEmpty ? ref : null;
  }

  /// The todo, when the model reads it.
  TomItem? get item => entry.item;
}

/// The todo files read together, with lookups by id.
class PomTodoCorpus {
  /// The corpus of [files].
  PomTodoCorpus(this.files);

  /// The files, as read.
  final List<PomTodoFile> files;

  /// Every problem of every file.
  List<PomProblem> get problems => [for (final f in files) ...f.problems];

  /// Every entry, file by file.
  Iterable<PomTodoHit> get hits sync* {
    for (final f in files) {
      for (final e in f.entries) {
        yield PomTodoHit(f, e);
      }
    }
  }

  /// The todos the model reads.
  List<TomItem> get todos => [for (final f in files) ...f.todos];

  static int _rank(PomTodoFile f) => switch (f.name.sibling) {
    PomTodoSibling.live => 0,
    PomTodoSibling.archived => 1,
    PomTodoSibling.deleted => 2,
  };

  /// The entry with [id] in [quest]: a live file first, then an
  /// `-archived`, then a `-deleted` sibling; null when the corpus has none.
  PomTodoHit? find(String quest, String id) {
    PomTodoHit? best;
    for (final hit in hits) {
      if (hit.quest != quest || hit.id != id) continue;
      if (best == null || _rank(hit.file) < _rank(best.file)) best = hit;
    }
    return best;
  }

  /// The entry `<quest>/<id>` names, or null.
  PomTodoHit? lookup(String ref) {
    final slash = ref.indexOf('/');
    if (slash <= 0 || slash == ref.length - 1) return null;
    return find(ref.substring(0, slash), ref.substring(slash + 1));
  }

  /// [hit] itself, or — a reference entry — the record it points to,
  /// through chains of reference entries; null when a link is missing or
  /// the chain loops.
  PomTodoHit? resolve(PomTodoHit hit) {
    var current = hit;
    final seen = <String>{};
    while (current.ref != null) {
      final ref = current.ref!;
      if (!seen.add(ref)) return null;
      final next = lookup(ref);
      if (next == null) return null;
      current = next;
    }
    return current;
  }
}

/// One file a write changed: its text before (null: it did not exist) and
/// after.
class PomFileChange {
  /// [path] went from [before] to [after].
  const PomFileChange(this.path, this.before, this.after);

  /// The file.
  final String path;

  /// Its text before, or null when it did not exist.
  final String? before;

  /// Its text after.
  final String after;
}

/// What a write did: the todo before and after (its flat form), the files
/// it changed and the `blocking` rewrites; or why it was refused.
class PomWriteResult {
  const PomWriteResult._({
    required this.ok,
    this.code,
    this.error,
    this.before,
    this.after,
    this.files = const [],
    this.blocking = const [],
  });

  /// A refused write: nothing was written.
  const PomWriteResult.refused(
    String code,
    String error, {
    Map<String, Object?>? before,
  }) : this._(ok: false, code: code, error: error, before: before);

  /// Whether it is done.
  final bool ok;

  /// Why it was refused or failed: `notFound`, `changed` (the todo changed
  /// since it was read), `idInvalid`, `idTaken`, `invalid`, `refused`,
  /// `check` (it did not read back), `blocking` (the write stands, the sync
  /// failed); null when it is done.
  final String? code;

  /// What went wrong, for a person.
  final String? error;

  /// The todo before (null for a new one).
  final Map<String, Object?>? before;

  /// The todo after (null when it left the file).
  final Map<String, Object?>? after;

  /// The files changed, the `blocking` sync's included, each once.
  final List<PomFileChange> files;

  /// The todos whose `blocking` the sync rewrote.
  final List<PomBlockingChange> blocking;
}

/// The todo part of the POM over one `_ai` folder.
class Pom {
  /// The POM over [aiFolder] (absolute; resolved through links once, so a
  /// path through a linked `_ai` names the same file). [host] names this
  /// machine (its session todos lie under `history/<host>/`); [root] is the
  /// Tom root, for `workspace.todo.yaml` paths given relative to it.
  Pom({
    required String aiFolder,
    this.host,
    String? root,
    PomBlockingCache? blockingCache,
  }) : aiFolder = _real(aiFolder),
       root = root == null ? null : _real(root),
       blockingCache = blockingCache ?? PomBlockingCache();

  /// The POM of [model]'s root: its `_ai` folder ([WorkspaceModel.aiFolder],
  /// resolved through links once by the model).
  factory Pom.load(WorkspaceModel model, {String? host}) =>
      Pom(aiFolder: model.aiFolder, host: host, root: model.paths.root);

  /// The `_ai` folder, absolute and resolved.
  final String aiFolder;

  /// This machine's host name, for its session todos; null when unknown.
  final String? host;

  /// The Tom root, absolute and resolved; null when not given.
  final String? root;

  /// The stat cache of the `blocking` sync.
  final PomBlockingCache blockingCache;

  static String _real(String path) {
    final absolute = p.normalize(p.absolute(path));
    try {
      return Directory(absolute).resolveSymbolicLinksSync();
    } on FileSystemException {
      return absolute;
    }
  }

  /// [path] (absolute, or relative to the `_ai` folder) at the real path of
  /// its folder: a path through a linked `_ai` names the same file.
  String resolvePath(String path) {
    final absolute = p.normalize(
      p.isAbsolute(path) ? path : p.join(aiFolder, path),
    );
    final dir = Directory(p.dirname(absolute));
    if (!dir.existsSync()) return absolute;
    return p.join(dir.resolveSymbolicLinksSync(), p.basename(absolute));
  }

  // --- reading -------------------------------------------------------------

  /// The folder of [quest].
  String questFolder(String quest) => p.join(aiFolder, 'quests', quest);

  /// Every quest: each folder under `quests/`, sorted.
  List<String> questIds() {
    final dir = Directory(p.join(aiFolder, 'quests'));
    if (!dir.existsSync()) return const [];
    return [
      for (final e in dir.listSync())
        if (e is Directory) p.basename(e.path),
    ]..sort();
  }

  /// The todo files lying directly in [quest]'s folder whose sibling state
  /// is one of [siblings] and (when given) whose kind is one of [kinds],
  /// sorted.
  List<String> questTodoFiles(
    String quest, {
    Set<PomTodoSibling> siblings = const {PomTodoSibling.live},
    Set<PomTodoFileKind>? kinds,
  }) {
    final dir = Directory(questFolder(quest));
    if (!dir.existsSync()) return const [];
    return [
      for (final f in dir.listSync())
        if (f is File && f.path.endsWith(kTodoFileSuffix))
          if (_wanted(PomTodoFileName.of(f.path), siblings, kinds)) f.path,
    ]..sort();
  }

  static bool _wanted(
    PomTodoFileName name,
    Set<PomTodoSibling> siblings,
    Set<PomTodoFileKind>? kinds,
  ) =>
      siblings.contains(name.sibling) &&
      (kinds == null || kinds.contains(name.kind));

  /// The todo file at [path] (absolute, or relative to the `_ai` folder).
  PomTodoFile readTodoFile(String path) {
    final file = resolvePath(path);
    final scope = pomTodoScopeOf(aiFolder, file);
    return PomTodoFile.read(file, questFolder: scope.quest);
  }

  /// The todos of [quest]: its files of [siblings] (default the live ones)
  /// and [kinds] (default every kind).
  PomTodoCorpus readQuestTodos(
    String quest, {
    Set<PomTodoSibling> siblings = const {PomTodoSibling.live},
    Set<PomTodoFileKind>? kinds,
  }) => PomTodoCorpus([
    for (final f in questTodoFiles(quest, siblings: siblings, kinds: kinds))
      PomTodoFile.read(f, questFolder: quest),
  ]);

  /// The todos of every quest (see [readQuestTodos]).
  PomTodoCorpus readAllTodos({
    Set<PomTodoSibling> siblings = const {PomTodoSibling.live},
    Set<PomTodoFileKind>? kinds,
  }) => PomTodoCorpus([
    for (final q in questIds())
      ...readQuestTodos(q, siblings: siblings, kinds: kinds).files,
  ]);

  /// [quest]'s archived todos (`todos-archived.<quest>.todo.yaml`).
  PomTodoCorpus readArchivedTodos(String quest) => readQuestTodos(
    quest,
    siblings: const {PomTodoSibling.archived},
    kinds: const {PomTodoFileKind.archived},
  );

  /// [quest]'s deleted todos (`todos-deleted.<quest>.todo.yaml`).
  PomTodoCorpus readDeletedTodos(String quest) => readQuestTodos(
    quest,
    siblings: const {PomTodoSibling.deleted},
    kinds: const {PomTodoFileKind.deleted},
  );

  /// [quest]'s suggested todos, of [siblings] (default the open ones).
  PomTodoCorpus readSuggestedTodos(
    String quest, {
    Set<PomTodoSibling> siblings = const {PomTodoSibling.live},
  }) => readQuestTodos(
    quest,
    siblings: siblings,
    kinds: const {PomTodoFileKind.suggested},
  );

  /// [quest]'s candidates (`candidates.<quest>.todo.yaml`), of [siblings].
  PomTodoCorpus readCandidates(
    String quest, {
    Set<PomTodoSibling> siblings = const {PomTodoSibling.live},
  }) => readQuestTodos(
    quest,
    siblings: siblings,
    kinds: const {PomTodoFileKind.candidates},
  );

  /// [quest]'s issue items (`issues[.<product>].<quest>.todo.yaml`), of
  /// [siblings].
  PomTodoCorpus readIssueItems(
    String quest, {
    Set<PomTodoSibling> siblings = const {PomTodoSibling.live},
  }) => readQuestTodos(
    quest,
    siblings: siblings,
    kinds: const {PomTodoFileKind.issueItems},
  );

  /// The session todos of [quest] on this machine
  /// (`history/<host>/sessions/<session>/session-todos.todo.yaml`): of one
  /// [session], or of every session of [host]. Empty without a host.
  PomTodoCorpus readSessionTodos(String quest, {String? session}) {
    if (host == null) return PomTodoCorpus([]);
    final sessions = p.join(questFolder(quest), 'history', host, 'sessions');
    final names = session != null
        ? [session]
        : [
            if (Directory(sessions).existsSync())
              for (final e in Directory(sessions).listSync())
                if (e is Directory) p.basename(e.path),
          ];
    names.sort();
    return PomTodoCorpus([
      for (final s in names)
        if (session != null ||
            File(p.join(sessions, s, 'session-todos.todo.yaml')).existsSync())
          PomTodoFile.read(
            p.join(sessions, s, 'session-todos.todo.yaml'),
            questFolder: quest,
          ),
    ]);
  }

  /// `workspace.todo.yaml` of [workspaceFolder] (absolute, or relative to
  /// the Tom root).
  PomTodoFile readWorkspaceTodos(String workspaceFolder) {
    final folder = p.isAbsolute(workspaceFolder) || root == null
        ? workspaceFolder
        : p.join(root!, workspaceFolder);
    return PomTodoFile.read(p.join(folder, 'workspace.todo.yaml'));
  }

  /// The Tom root the whole-tree corpus walk starts at: [root], else the
  /// folder holding the `_ai` folder.
  String get corpusRoot => root ?? p.dirname(aiFolder);

  /// Every `*.todo.yaml` below the Tom root ([corpusRoot]), relative to it
  /// with `/`, sorted, each once (by real path; no link followed): the
  /// corpus the `_ai` check rules judge. It leaves out the build and tool
  /// folders, test fixture folders (`fixtures/`, `test/`) and linked
  /// worktrees beside a main clone, as [findCorpusFiles] defines them; a
  /// session folder such as `sessions/default@default` stays.
  List<String> corpusFiles() => findCorpusFiles(corpusRoot);

  /// Every file of [corpusFiles], read tolerantly.
  PomTodoCorpus readCorpus() => PomTodoCorpus([
    for (final rel in corpusFiles())
      _readCorpusFile(p.joinAll([corpusRoot, ...rel.split('/')])),
  ]);

  PomTodoFile _readCorpusFile(String path) =>
      PomTodoFile.read(path, questFolder: pomTodoScopeOf(aiFolder, path).quest);

  // --- writing -------------------------------------------------------------

  /// Writes [text] to [path] atomically: a temporary file beside it renamed
  /// over it (a link is written at its real path, so the rename replaces
  /// the file, not the link).
  static void writeFileAtomic(String path, String text) {
    var real = path;
    try {
      real = File(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      // A new file: written where it is named.
    }
    final dir = Directory(p.dirname(real))..createSync(recursive: true);
    final temp = File(
      p.join(
        dir.path,
        '.${p.basename(real)}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
      ),
    );
    temp.writeAsStringSync(text);
    try {
      temp.renameSync(real);
    } on Object {
      if (temp.existsSync()) temp.deleteSync();
      rethrow;
    }
  }

  static String? _readOrNull(String path) {
    try {
      return File(path).readAsStringSync();
    } on FileSystemException {
      return null;
    }
  }

  /// Writes [after] over [file] (whose text was [before]) and reads it back:
  /// [holds] checks the re-read file. A failed check puts [before] back.
  /// Answers the error, or null.
  String? _writeChecked(
    String file,
    String? before,
    String after,
    bool Function(TomTodoFile back) holds,
  ) {
    try {
      writeFileAtomic(file, after);
    } on Object catch (e) {
      return '$file could not be written: $e';
    }
    final back = _readOrNull(file);
    var ok = back == after;
    if (ok) {
      try {
        ok = holds(TomTodoFile.parse(back!));
      } on Object {
        ok = false;
      }
    }
    if (ok) return null;
    if (before != null) {
      writeFileAtomic(file, before);
    } else {
      File(file).deleteSync();
    }
    return '$file did not read back with the change; the old text is restored';
  }

  /// Writes [after] over [file] (checked as [_writeChecked]), then keeps
  /// `blocking` in step across every quest. The write stands when the sync
  /// fails: the result says so (`blocking`).
  PomWriteResult _commit(
    String file,
    String? before,
    String after,
    bool Function(TomTodoFile back) holds, {
    required Map<String, Object?>? itemBefore,
    required Map<String, Object?>? itemAfter,
    bool syncBlocking = true,
  }) {
    final failed = _writeChecked(file, before, after, holds);
    if (failed != null) {
      return PomWriteResult.refused('check', failed, before: itemBefore);
    }
    final files = [PomFileChange(file, before, after)];
    if (!syncBlocking) {
      return PomWriteResult._(
        ok: true,
        before: itemBefore,
        after: itemAfter,
        files: files,
      );
    }
    try {
      final blocking = pomSyncBlockingAfterWrite(
        aiFolder: aiFolder,
        file: file,
        beforeText: before,
        afterText: after,
        cache: blockingCache,
        writeText: writeFileAtomic,
      );
      for (final b in blocking) {
        final known = files.indexWhere((f) => f.path == b.file);
        if (known >= 0) {
          files[known] = PomFileChange(b.file, files[known].before, b.after);
        } else {
          files.add(PomFileChange(b.file, b.before, b.after));
        }
      }
      return PomWriteResult._(
        ok: true,
        before: itemBefore,
        after: itemAfter,
        files: files,
        blocking: blocking,
      );
    } on Object catch (e) {
      return PomWriteResult._(
        ok: false,
        code: 'blocking',
        error: '$file is written; keeping blocking in step failed: $e',
        before: itemBefore,
        after: itemAfter,
        files: files,
      );
    }
  }

  static const _equality = DeepCollectionEquality();

  /// Updates todo [id] of the file [path]: each key of [changes] replaces
  /// the todo's value as a whole; a `null` removes it. With [expected] (the
  /// todo's flat form as the caller read it), the write is refused
  /// (`changed`) when the todo changed since. Only the changed keys' lines
  /// differ. [syncBlocking] false skips the `blocking` sync.
  PomWriteResult updateTodo(
    String path,
    String id,
    Map<String, Object?> changes, {
    Map<String, Object?>? expected,
    bool syncBlocking = true,
  }) => _editTodo(
    path,
    id,
    (_) => changes,
    expected: expected,
    syncBlocking: syncBlocking,
  );

  /// Todo [id] as [quest] addresses it: its own id in [quest], or
  /// `<quest>/<id>` of another quest ([pomQualifiedTodoAddress], read in that
  /// quest); a live file first, then an `-archived`, then a `-deleted`
  /// sibling (a retired todo is still found). The entry as its file holds it
  /// (a reference entry is not followed: [resolveTodo]); null when there is
  /// none.
  ({String quest, PomTodoHit hit})? findTodo(String quest, String id) {
    final address =
        pomQualifiedTodoAddress(quest, id) ?? (quest: quest, id: id);
    final hit = readQuestTodos(
      address.quest,
      siblings: PomTodoSibling.values.toSet(),
    ).find(address.quest, address.id);
    return hit == null ? null : (quest: address.quest, hit: hit);
  }

  /// The record todo [id] of [quest] stands for ([findTodo]): the todo
  /// itself, or — a reference entry — the record its `ref` names, followed
  /// through further reference entries and across quests. Null when there is
  /// no such todo, a reference names nothing, or the references loop.
  ({String quest, PomTodoHit hit})? resolveTodo(String quest, String id) {
    var current = findTodo(quest, id);
    final seen = <String>{};
    while (current != null && current.hit.ref != null) {
      final ref = current.hit.ref!;
      if (!seen.add(ref)) return null;
      final slash = ref.indexOf('/');
      current = slash < 0
          ? findTodo(current.quest, ref)
          : findTodo(ref.substring(0, slash), ref.substring(slash + 1));
    }
    return current;
  }

  /// Updates todo [id] as [quest] addresses it ([resolveTodo]): its own
  /// todo, a reference entry's record, or `<quest>/<id>` of another quest —
  /// the record is written, in the file and quest it lies in ([updateTodo]).
  /// Refused `notFound` when there is no such todo or a reference does not
  /// resolve.
  PomWriteResult updateQuestTodo(
    String quest,
    String id,
    Map<String, Object?> changes, {
    Map<String, Object?>? expected,
    bool syncBlocking = true,
  }) {
    final record = resolveTodo(quest, id);
    if (record == null) {
      return PomWriteResult.refused(
        'notFound',
        findTodo(quest, id) == null
            ? 'quest $quest has no todo $id'
            : '$quest/$id is a reference entry whose record does not resolve: nothing written',
      );
    }
    return updateTodo(
      record.hit.file.path,
      record.hit.id,
      changes,
      expected: expected,
      syncBlocking: syncBlocking,
    );
  }

  /// Appends the dated note [text] (`<date>: <text>`) to todo [id]'s notes.
  PomWriteResult addNote(
    String path,
    String id,
    String date,
    String text, {
    Map<String, Object?>? expected,
  }) => _editTodo(
    path,
    id,
    (item) => pomNoteChange(item, date, text),
    expected: expected,
  );

  /// Adds [ref] to todo [id]'s `blocked_by` (nothing when it is there).
  PomWriteResult addBlockedBy(
    String path,
    String id,
    String ref, {
    Map<String, Object?>? expected,
  }) => _editTodo(
    path,
    id,
    (item) => pomBlockedByChange(item, ref),
    expected: expected,
  );

  /// Moves todo [id]'s process [process] (of [owner]) to [position]; with
  /// [at] the move is recorded in the entry's history.
  PomWriteResult moveProcess(
    String path,
    String id,
    String process,
    Object? position, {
    String? owner,
    String? at,
    String? by,
    int historyLimit = TomTodoProcess.defaultHistoryLimit,
    Map<String, Object?>? expected,
  }) => _editTodo(
    path,
    id,
    (item) => pomProcessPositionChange(
      item,
      process,
      position,
      owner: owner,
      at: at,
      by: by,
      historyLimit: historyLimit,
    ),
    expected: expected,
  );

  PomWriteResult _editTodo(
    String path,
    String id,
    Map<String, Object?> Function(TomItem item) change, {
    Map<String, Object?>? expected,
    bool syncBlocking = true,
  }) {
    final file = resolvePath(path);
    final text = _readOrNull(file);
    if (text == null) {
      return PomWriteResult.refused('notFound', '$file cannot be read');
    }
    final TomTodoFile parsed;
    try {
      parsed = TomTodoFile.parse(text);
    } on Object catch (e) {
      return PomWriteResult.refused('invalid', '$file: $e');
    }
    final entry = parsed.entryFor(id);
    final item = entry?.item;
    if (entry == null) {
      return PomWriteResult.refused('notFound', '$file holds no todo $id');
    }
    if (item == null) {
      return PomWriteResult.refused(
        'invalid',
        '$file: todo $id cannot be read: ${entry.error}',
      );
    }
    final before = item.toMap();
    if (expected != null && !_equality.equals(before, expected)) {
      return PomWriteResult.refused(
        'changed',
        'todo $id changed since it was read; read it again',
        before: before,
      );
    }
    final Map<String, Object?> changes;
    final String after;
    try {
      changes = change(item);
      after = pomTodoTextWith(parsed, entry.index, changes);
    } on PomEditException catch (e) {
      return PomWriteResult.refused(e.code, e.message, before: before);
    }
    final edited = TomTodoFile.parse(after).entryFor(id)!.item!.toMap();
    if (after == text) {
      return PomWriteResult._(ok: true, before: before, after: edited);
    }
    return _commit(
      file,
      text,
      after,
      (back) => _equality.equals(back.entryFor(id)?.item?.toMap(), edited),
      itemBefore: before,
      itemAfter: edited,
      syncBlocking: syncBlocking,
    );
  }

  /// Sets the file key [key] of the todo file [path] to [value] (`null`
  /// removes it).
  PomWriteResult setFileKey(String path, String key, Object? value) {
    final file = resolvePath(path);
    final text = _readOrNull(file);
    if (text == null) {
      return PomWriteResult.refused('notFound', '$file cannot be read');
    }
    final String after;
    try {
      after = pomTodoFileKeyWith(TomTodoFile.parse(text), key, value);
    } on PomEditException catch (e) {
      return PomWriteResult.refused(e.code, e.message);
    } on Object catch (e) {
      return PomWriteResult.refused('invalid', '$file: $e');
    }
    if (after == text) return const PomWriteResult._(ok: true);
    return _commit(
      file,
      text,
      after,
      (back) => _equality.equals(back.header[key], value),
      itemBefore: null,
      itemAfter: null,
      syncBlocking: false,
    );
  }

  /// Creates the todo [item] (its flat form, `id` included) in the file
  /// [path] (created when missing, with [quest]), at [at] (the end by
  /// default). The id must be a todo id (an issue id for an issue item) and
  /// be used by no todo of the quest — live, archived or deleted — nor be
  /// among [committedIds] (the ids the caller found committed). [filedBy] is
  /// written as the todo's `filed_by`.
  PomWriteResult createTodo(
    String path,
    Map<String, Object?> item, {
    int? at,
    String? quest,
    Iterable<String> committedIds = const [],
    Map<String, Object?>? filedBy,
  }) {
    final file = resolvePath(path);
    final id = item['id'] is String ? item['id']! as String : '';
    final types = item['item_types'] is List
        ? item['item_types']! as List
        : const <Object?>[];
    final isIssue = types.contains('issue');
    if (!(isIssue ? tomIsIssueId(id) : tomIsTodoId(id))) {
      return PomWriteResult.refused(
        'idInvalid',
        '"$id" is no ${isIssue ? 'issue' : 'todo'} id',
      );
    }
    final text = _readOrNull(file);
    final TomTodoFile parsed;
    try {
      parsed = TomTodoFile.parse(
        text ?? '${quest == null ? '' : 'quest: $quest\n'}todos:\n',
      );
    } on Object catch (e) {
      return PomWriteResult.refused('invalid', '$file: $e');
    }
    final owner = parsed.quest ?? quest ?? pomTodoScopeOf(aiFolder, file).quest;
    final taken = {...committedIds, for (final e in parsed.entries) e.id};
    if (owner != null) {
      for (final hit in readQuestTodos(
        owner,
        siblings: PomTodoSibling.values.toSet(),
      ).hits) {
        taken.add(hit.id);
      }
    }
    if (taken.contains(id)) {
      return PomWriteResult.refused(
        'idTaken',
        'the id $id is used already (an id is never reused)',
      );
    }
    final map = {...item, 'filed_by': ?filedBy};
    final TomItem todo;
    try {
      todo = TomItem.fromMap(map);
    } on Object catch (e) {
      return PomWriteResult.refused('invalid', '$id: $e');
    }
    final after = parsed.withInserted(todo, at: at);
    return _commit(
      file,
      text,
      after,
      (back) => back.entryFor(id) != null,
      itemBefore: null,
      itemAfter: todo.toMap(),
    );
  }

  /// Archives todo [id] of [path] (a completed todo): see [_relocate].
  PomWriteResult archiveTodo(String path, String id, {DateTime? now}) =>
      _relocate(path, id, TomTodoRelocationKind.archive, now);

  /// Deletes todo [id] of [path] (a todo not completed): see [_relocate].
  PomWriteResult deleteTodo(String path, String id, {DateTime? now}) =>
      _relocate(path, id, TomTodoRelocationKind.delete, now);

  /// Moves todo [id] of [path] to its `-archived` / `-deleted` sibling,
  /// stamped with [now]'s date (default today); an archived todo with
  /// decisions is recorded in the quest's decisions journal. Written in the
  /// tooling's order: the sibling, the journal, then the source.
  PomWriteResult _relocate(
    String path,
    String id,
    TomTodoRelocationKind kind,
    DateTime? now,
  ) {
    final file = resolvePath(path);
    final text = _readOrNull(file);
    if (text == null) {
      return PomWriteResult.refused('notFound', '$file cannot be read');
    }
    final TomTodoFile parsed;
    try {
      parsed = TomTodoFile.parse(text);
    } on Object catch (e) {
      return PomWriteResult.refused('invalid', '$file: $e');
    }
    final entry = parsed.entryFor(id);
    if (entry == null) {
      return PomWriteResult.refused('notFound', '$file holds no todo $id');
    }
    final before = entry.item?.toMap();
    final fileName = p.basename(file);
    final sibling = p.join(p.dirname(file), tomTodoSiblingName(fileName, kind));
    final journalName = tomTodoRelocationJournalName(
      parsed,
      fileName,
      entry.index,
      kind,
    );
    final journal = journalName == null
        ? null
        : p.join(p.dirname(file), journalName);
    final siblingBefore = _readOrNull(sibling);
    final journalBefore = journal == null ? null : _readOrNull(journal);
    final ({String targetText, String sourceText, String? journalText}) plan;
    try {
      plan = pomPlanRelocation(
        source: parsed,
        fileName: fileName,
        index: entry.index,
        kind: kind,
        now: now ?? DateTime.now(),
        target: siblingBefore,
        journal: journalBefore,
      );
    } on PomEditException catch (e) {
      return PomWriteResult.refused(e.code, e.message, before: before);
    }
    final failed = _writeChecked(
      sibling,
      siblingBefore,
      plan.targetText,
      (back) => back.entryFor(id) != null,
    );
    if (failed != null) {
      return PomWriteResult.refused('check', failed, before: before);
    }
    final files = [PomFileChange(sibling, siblingBefore, plan.targetText)];
    if (journal != null && plan.journalText != null) {
      writeFileAtomic(journal, plan.journalText!);
      files.add(PomFileChange(journal, journalBefore, plan.journalText!));
    }
    final source = _commit(
      file,
      text,
      plan.sourceText,
      (back) => back.entryFor(id) == null,
      itemBefore: before,
      itemAfter: null,
    );
    return PomWriteResult._(
      ok: source.ok,
      code: source.code,
      error: source.error,
      before: before,
      files: [...files, ...source.files],
      blocking: source.blocking,
    );
  }
}
