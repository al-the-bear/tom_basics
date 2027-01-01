/// The Needs-attention store: what needs the user, kept in one machine-wide
/// folder so a script finds it with no VS Code running, shown in the Needs
/// attention tab of the Tom AI Q&A editor. The Dart side of the TypeScript
/// API's `attention` module, read into the generated classes
/// (`AttentionItem`, `AttentionAnswer`, `AttentionSeen`).
///
/// The folder is a parameter: a host passes it in ([attentionFolderFrom]
/// reads `TOM_ATTENTION_DIR`, else `~/.tom/attention`, from an environment
/// the host hands over); this library never reads the environment itself.
///
/// The format is the extension's contract (`doc/needs_attention_store.md`):
/// - `items/<id>.json` — an open item; `closed/<id>.json` — a closed one (an
///   item in `items/` with `closed: true` counts as closed too);
/// - `answers/<id>.json` — the user's click `{id, action, at, by}`;
/// - `notified/<id>` — the marker of the one window that told the user,
///   created exclusively;
/// - `seen.json` — the windows' read marker `{seen: <ISO time>}`.
///
/// Every JSON file is written atomically (a dot-named temporary file renamed
/// over it); readers skip dot names and files that do not read. What is
/// older than [attentionMaxAge] is deleted by the next reader that lists.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart';

/// The format version of a new item.
const int attentionFormatVersion = 1;

/// What is older than this is deleted by the next reader that lists.
const attentionMaxAge = Duration(days: 30);

/// An item or action id: a file name of letters, digits, `.`, `_`, `-`, not
/// starting with a dot, at most 128 characters.
final RegExp attentionIdPattern = RegExp(
  r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,127}$',
);

/// A refused item, action or store operation.
class AttentionException implements Exception {
  AttentionException(this.message);

  final String message;

  @override
  String toString() => 'AttentionException: $message';
}

/// `notify` (the default; the window closes the item after a click) or
/// `wait` (a program waits for the answer and closes the item itself).
enum AttentionMode { notify, wait }

/// The actions of an item, made for [AttentionStore.post].
abstract final class AttentionActions {
  /// Only the record of the click: the item's own program acts on it.
  static AttentionAction answer(String id, String label) =>
      AttentionAction(id: id, label: label, kind: 'answer');

  /// Runs [command] in a new terminal of the clicked window, in [cwd], with
  /// [shell] as the terminal's shell when given.
  static AttentionAction run(
    String id,
    String label, {
    required String command,
    String? cwd,
    String? shell,
  }) => AttentionAction(
    id: id,
    label: label,
    kind: 'run',
    command: command,
    cwd: cwd,
    shell: shell,
  );

  /// Copies [command] to the clipboard (a command for `sudo` or another
  /// host: the user runs it where it belongs).
  static AttentionAction copy(
    String id,
    String label, {
    required String command,
  }) => AttentionAction(id: id, label: label, kind: 'copy', command: command);

  /// Queues the todo `<quest>/<todo id>` as a TODO item.
  static AttentionAction queueTodo(
    String id,
    String label, {
    required String todo,
  }) => AttentionAction(id: id, label: label, kind: 'queueTodo', todo: todo);

  /// Queues [prompt] into [quest] and [run] (defaults: the item's source,
  /// else the window's quest and `default`).
  static AttentionAction sendPrompt(
    String id,
    String label, {
    required String prompt,
    String? quest,
    String? run,
  }) => AttentionAction(
    id: id,
    label: label,
    kind: 'sendPrompt',
    prompt: prompt,
    quest: quest,
    run: run,
  );
}

/// An item with its state, as [AttentionStore.list] gives it.
class AttentionEntry {
  const AttentionEntry(this.item, {required this.closed, this.answer});

  final AttentionItem item;
  final bool closed;
  final AttentionAnswer? answer;
}

/// How [AttentionStore.waitForAnswer] ended.
enum AttentionWaitOutcome { answered, timedOut, closed }

/// The end of a wait: the outcome and, when answered, the answer.
class AttentionWaitResult {
  const AttentionWaitResult(this.outcome, [this.answer]);

  final AttentionWaitOutcome outcome;
  final AttentionAnswer? answer;
}

/// The store folder a host derives from [environment] (which it reads
/// itself, e.g. `Platform.environment`): `TOM_ATTENTION_DIR` when set, else
/// `~/.tom/attention` (`%USERPROFILE%\.tom\attention` on Windows).
String attentionFolderFrom(Map<String, String> environment, {bool? windows}) {
  final override = environment['TOM_ATTENTION_DIR'];
  if (override != null && override.trim().isNotEmpty) return override;
  final isWindows = windows ?? Platform.isWindows;
  final home = isWindows
      ? (environment['USERPROFILE'] ?? environment['HOME'])
      : (environment['HOME'] ?? environment['USERPROFILE']);
  if (home == null || home.isEmpty) {
    throw AttentionException(
      'no home folder (HOME / USERPROFILE) for ~/.tom/attention',
    );
  }
  return p.join(home, '.tom', 'attention');
}

/// The temporary file an atomic write of `<id>.json` goes through: a dot
/// name in the same folder, which readers skip.
String attentionTempName(String id, int processId) =>
    '.$id.json.$processId.tmp';

/// An ISO time as the format writes it: UTC, milliseconds
/// (`2026-12-15T10:15:00.000Z`).
String attentionTime(DateTime time) {
  final t = time.toUtc();
  return DateTime.utc(
    t.year,
    t.month,
    t.day,
    t.hour,
    t.minute,
    t.second,
    t.millisecond,
  ).toIso8601String();
}

/// Posts, reads, waits for and closes items of the Needs-attention store in
/// [folder].
class AttentionStore {
  /// The store in [folder]; [host] names this machine in each item's source
  /// (default the short host name), [script] the program (default the
  /// running script's name).
  AttentionStore({
    required this.folder,
    String? host,
    String? script,
    this.pollInterval = const Duration(seconds: 1),
  }) : host = host ?? Platform.localHostname.split('.').first,
       script = script ?? _scriptName();

  final String folder;
  final String host;
  final String script;

  /// How often [waitForAnswer] looks for the answer.
  final Duration pollInterval;

  String get _items => p.join(folder, 'items');
  String get _closed => p.join(folder, 'closed');
  String get _answers => p.join(folder, 'answers');
  String get _notified => p.join(folder, 'notified');
  String get _seen => p.join(folder, 'seen.json');

  // ── Items ──────────────────────────────────────────────────────────────────

  /// Posts an item and answers its id. [mode] `wait` tells the window that a
  /// program waits for the answer; [quest] and [run] name where it comes
  /// from (and where a `sendPrompt` action goes by default). Throws
  /// [AttentionException] for an invalid item or an id already used; nothing
  /// is written then.
  String post({
    required String title,
    String text = '',
    AttentionMode mode = AttentionMode.notify,
    List<AttentionAction> actions = const [],
    String? quest,
    String? run,
    String? id,
    DateTime? now,
  }) {
    final at = now ?? DateTime.now();
    final itemId = id ?? _freshId(at);
    final item = AttentionItem(
      version: attentionFormatVersion,
      id: itemId,
      created: attentionTime(at),
      source: AttentionSource(
        host: host,
        quest: quest,
        run: run,
        script: script,
        cwd: Directory.current.path,
        pid: pid,
      ),
      title: title,
      text: text,
      mode: mode.name,
      actions: actions,
    );
    checkAttentionItem(item);
    if (_exists(itemId)) {
      throw AttentionException('there is an item $itemId already');
    }
    _writeAtomic(_items, itemId, item.toJson());
    return itemId;
  }

  /// Item [id], open or closed (`closed: true` for a closed one); null when
  /// there is none.
  AttentionItem? item(String id) => entry(id)?.item;

  /// Item [id], open or closed, with its answer; null when there is none.
  AttentionEntry? entry(String id) {
    if (!attentionIdPattern.hasMatch(id)) return null;
    for (final (dir, inClosed) in [(_items, false), (_closed, true)]) {
      final read = _readItem(File(p.join(dir, '$id.json')), closed: inClosed);
      if (read == null) continue;
      return AttentionEntry(
        read,
        closed: read.closed == true,
        answer: answerOf(id),
      );
    }
    return null;
  }

  /// Closes item [id]: written to `closed/<id>.json` with `closed: true` and
  /// removed from `items/`. False when it is not open.
  bool close(String id, {DateTime? now}) {
    if (!attentionIdPattern.hasMatch(id)) return false;
    final file = File(p.join(_items, '$id.json'));
    final open = _readItem(file);
    if (open == null) return false;
    final json = {
      ...open.toJson(),
      'closed': true,
      'updated': attentionTime(now ?? DateTime.now()),
    };
    _writeAtomic(_closed, id, AttentionItem.fromJson(json).toJson());
    try {
      file.deleteSync();
    } on FileSystemException {
      // Another reader moved it already.
    }
    return true;
  }

  /// Notes on the open item [id] that the todo [todoId] (`<quest>/<id>`) was
  /// created from it (`todos`). False when it is not open.
  bool noteTodo(String id, String todoId, {DateTime? now}) {
    if (!attentionIdPattern.hasMatch(id)) return false;
    final open = _readItem(File(p.join(_items, '$id.json')));
    if (open == null) return false;
    final json = {
      ...open.toJson(),
      'todos': [...?open.todos?.where((t) => t != todoId), todoId],
      'updated': attentionTime(now ?? DateTime.now()),
    };
    _writeAtomic(_items, id, AttentionItem.fromJson(json).toJson());
    return true;
  }

  /// The items, newest first: the open ones, with [includeClosed] the closed
  /// ones too, each with its answer. What is older than [attentionMaxAge] is
  /// pruned first; a file that does not read as an item is skipped.
  List<AttentionEntry> list({bool includeClosed = false, DateTime? now}) {
    prune(now: now);
    final entries = <AttentionEntry>[];
    final seen = <String>{};
    for (final (folder, inClosed) in [(_items, false), (_closed, true)]) {
      if (inClosed && !includeClosed) continue;
      for (final file in _files(folder)) {
        if (!file.path.endsWith('.json')) continue;
        final read = _readItem(file, closed: inClosed);
        if (read == null || seen.contains(read.id)) continue;
        final closed = read.closed == true;
        if (closed && !includeClosed) continue;
        seen.add(read.id);
        entries.add(
          AttentionEntry(read, closed: closed, answer: answerOf(read.id)),
        );
      }
    }
    entries.sort((a, b) => b.item.created.compareTo(a.item.created));
    return entries;
  }

  /// The items someone waits on: open, `mode: wait`, not answered yet.
  /// Newest first.
  List<AttentionItem> waiting({DateTime? now}) => [
    for (final e in list(now: now))
      if (e.item.mode == 'wait' && e.answer == null) e.item,
  ];

  /// Deletes what is older than [attentionMaxAge] in every folder of the
  /// store (by its `created` / `at`, else the file time); answers how many.
  int prune({DateTime? now}) {
    final limit = (now ?? DateTime.now()).subtract(attentionMaxAge);
    var removed = 0;
    for (final dir in [_items, _closed, _answers, _notified]) {
      for (final file in _files(dir)) {
        try {
          if (_timeOf(file).isBefore(limit)) {
            file.deleteSync();
            removed++;
          }
        } on FileSystemException {
          // Gone meanwhile.
        }
      }
    }
    return removed;
  }

  static DateTime _timeOf(File file) {
    if (file.path.endsWith('.json')) {
      final json = _readJson(file);
      if (json is Map) {
        final t = DateTime.tryParse('${json['created'] ?? json['at'] ?? ''}');
        if (t != null) return t;
      }
    }
    return file.lastModifiedSync();
  }

  // ── Answers, the read marker, the notice claim ─────────────────────────────

  /// The user's answer to item [id]; null while there is none that reads.
  AttentionAnswer? answerOf(String id) {
    if (!attentionIdPattern.hasMatch(id)) return null;
    final json = _readJson(File(p.join(_answers, '$id.json')));
    if (json is! Map<String, Object?>) return null;
    try {
      final answer = AttentionAnswer.fromJson(json);
      return answer.validate().isEmpty ? answer : null;
    } on AiomFormatException {
      return null; // half-written by a writer that is not atomic
    }
  }

  /// Records the user's click on item [id] (an action's id, or `dismiss`),
  /// by [window] on [byHost] (default this machine).
  AttentionAnswer writeAnswer(
    String id,
    String action, {
    required String window,
    String? byHost,
    DateTime? now,
  }) {
    final answer = AttentionAnswer(
      id: id,
      action: action,
      at: attentionTime(now ?? DateTime.now()),
      by: AttentionAnswerBy(window: window, host: byHost ?? host),
    );
    final issues = answer.validate();
    if (!attentionIdPattern.hasMatch(id) || issues.isNotEmpty) {
      throw AttentionException(
        issues.isEmpty
            ? 'item id "$id"'
            : '${issues.first.path}: ${issues.first.message}',
      );
    }
    _writeAtomic(_answers, id, answer.toJson());
    return answer;
  }

  /// Waits until item [id] is answered ([AttentionWaitOutcome.answered]),
  /// closed without an answer ([AttentionWaitOutcome.closed]) or [timeout]
  /// passed ([AttentionWaitOutcome.timedOut]; null waits for ever). Throws
  /// [AttentionException] when there is no item [id].
  Future<AttentionWaitResult> waitForAnswer(
    String id, {
    Duration? timeout,
  }) async {
    if (item(id) == null) throw AttentionException('there is no item $id');
    final deadline = timeout == null ? null : DateTime.now().add(timeout);
    while (true) {
      final answer = answerOf(id);
      if (answer != null) {
        return AttentionWaitResult(AttentionWaitOutcome.answered, answer);
      }
      final current = item(id);
      if (current == null || current.closed == true) {
        return const AttentionWaitResult(AttentionWaitOutcome.closed);
      }
      if (deadline != null && !DateTime.now().isBefore(deadline)) {
        return const AttentionWaitResult(AttentionWaitOutcome.timedOut);
      }
      var pause = pollInterval;
      if (deadline != null) {
        final left = deadline.difference(DateTime.now());
        if (left < pause) pause = left.isNegative ? Duration.zero : left;
      }
      await Future<void>.delayed(pause);
    }
  }

  /// The read marker: the items created after it are new; null without one.
  String? readSeen() {
    final json = _readJson(File(_seen));
    if (json is! Map<String, Object?>) return null;
    try {
      final seen = AttentionSeen.fromJson(json);
      return seen.validate().isEmpty ? seen.seen : null;
    } on AiomFormatException {
      return null;
    }
  }

  /// Moves the read marker up to [created] (the newest item shown), never
  /// back; false when it is there already.
  bool markSeen(String created) {
    final before = readSeen();
    if (before != null && before.compareTo(created) >= 0) return false;
    Directory(folder).createSync(recursive: true);
    _writeFileAtomic(_seen, AttentionSeen(seen: created).toJson());
    return true;
  }

  /// Whether an open item is new: created after the read marker [seen].
  static bool isNew(AttentionItem item, String? seen) =>
      seen == null || item.created.compareTo(seen) > 0;

  /// Claims telling the user about item [id]: true for exactly one caller on
  /// the machine (the marker `notified/<id>` created exclusively).
  bool claimNotice(String id) {
    if (!attentionIdPattern.hasMatch(id)) return false;
    try {
      Directory(_notified).createSync(recursive: true);
      File(p.join(_notified, id)).createSync(exclusive: true);
      return true;
    } on FileSystemException {
      return false;
    }
  }

  // ── Files ──────────────────────────────────────────────────────────────────

  AttentionItem? _readItem(File file, {bool closed = false}) {
    final json = _readJson(file);
    if (json is! Map<String, Object?>) return null;
    try {
      final read = AttentionItem.fromJson(json);
      if (read.validate().isNotEmpty) return null;
      if (!closed || read.closed == true) return read;
      return AttentionItem.fromJson({...json, 'closed': true});
    } on AiomFormatException {
      return null; // not an item: skipped, as a reader does
    }
  }

  static Object? _readJson(File file) {
    try {
      return jsonDecode(file.readAsStringSync());
    } on Object {
      return null;
    }
  }

  static List<File> _files(String folder) {
    final dir = Directory(folder);
    if (!dir.existsSync()) return const [];
    return [
      for (final f in dir.listSync().whereType<File>())
        if (!p.basename(f.path).startsWith('.')) f,
    ];
  }

  bool _exists(String id) =>
      File(p.join(_items, '$id.json')).existsSync() ||
      File(p.join(_closed, '$id.json')).existsSync();

  String _freshId(DateTime now) {
    final random = Random.secure();
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${two(now.year % 100)}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    while (true) {
      final tail = List.generate(
        4,
        (_) => chars[random.nextInt(chars.length)],
      ).join();
      final id = 'att-$stamp-$tail';
      if (!_exists(id)) return id;
    }
  }

  void _writeAtomic(String dir, String id, Map<String, Object?> json) {
    Directory(dir).createSync(recursive: true);
    final temp = File(p.join(dir, attentionTempName(id, pid)));
    temp.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(json)}\n',
    );
    temp.renameSync(p.join(dir, '$id.json'));
  }

  static void _writeFileAtomic(String file, Map<String, Object?> json) {
    final temp = File(p.join(p.dirname(file), '.${p.basename(file)}.$pid.tmp'));
    temp.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(json)}\n',
    );
    temp.renameSync(file);
  }

  static String _scriptName() {
    final script = Platform.script;
    final name = script.scheme == 'file'
        ? p.basenameWithoutExtension(script.toFilePath())
        : p.basenameWithoutExtension(Platform.resolvedExecutable);
    return name.isEmpty ? 'dart' : name;
  }
}

/// Throws [AttentionException] when [item] breaks the format's rules: the
/// generated class's and the store's own — a title, labels, commands and
/// prompts that are not blank, no action id twice.
void checkAttentionItem(AttentionItem item) {
  final issues = item.validate();
  if (issues.isNotEmpty) {
    throw AttentionException(
      '${issues.first.path.isEmpty ? '/' : issues.first.path}: '
      '${issues.first.message}',
    );
  }
  if (item.title.trim().isEmpty) {
    throw AttentionException('`title` is required');
  }
  final seen = <String>{};
  for (final action in item.actions ?? const <AttentionAction>[]) {
    final id = action.id;
    if (action.label.trim().isEmpty) {
      throw AttentionException('action $id: `label` is required');
    }
    if ((action.kind == 'run' || action.kind == 'copy') &&
        (action.command ?? '').trim().isEmpty) {
      throw AttentionException(
        'action $id: a ${action.kind} action needs `command`',
      );
    }
    if (action.kind == 'sendPrompt' && (action.prompt ?? '').trim().isEmpty) {
      throw AttentionException(
        'action $id: a sendPrompt action needs `prompt`',
      );
    }
    if (!seen.add(id)) {
      throw AttentionException('action id $id is there twice');
    }
  }
}
