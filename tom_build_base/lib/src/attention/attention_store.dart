/// The Needs-attention store: items a program posts for the user, shown in
/// the Needs attention tab of the Tom AI Q&A editor (build_tom tomattn1).
///
/// The format is the extension's contract, `doc/needs_attention_store.md` of
/// tom_vscode_extension: `~/.tom/attention/` with `items/<id>.json` (posted
/// here), `answers/<id>.json` (written by a window when the user clicks) and
/// `closed/<id>.json` (a closed item). Every file is written atomically.
///
/// Kept here, unexported, only for the `tom_attention` binary until the
/// merge of the agentkit migration retires it (decision BP-6). The store of
/// record is the POM's `AttentionStore` (tom_aibuild_base `pom.dart`), where
/// its tests moved.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

/// The format version written into every item.
const int attentionFormatVersion = 1;

/// An item or action id: a file name of letters, digits, `.`, `_`, `-`, not
/// starting with a dot, at most 128 characters.
final RegExp attentionIdPattern = RegExp(
  r'^[A-Za-z0-9_-][A-Za-z0-9._-]{0,127}$',
);

final RegExp _todoRef = RegExp(r'^[^/\s]+/[^/\s]+$');

/// A refused item, action or store operation.
class AttentionException implements Exception {
  AttentionException(this.message);

  final String message;

  @override
  String toString() => 'AttentionException: $message';
}

/// `notify` (the default; the window closes the item after a click) or `wait`
/// (a program waits for the answer and closes the item itself).
enum AttentionMode { notify, wait }

/// What a click on an action does in the window.
enum AttentionActionKind { answer, run, copy, queueTodo, sendPrompt }

/// A button of an item.
class AttentionAction {
  /// An action with only the record of the click: the item's own program
  /// acts on the answer.
  const AttentionAction.answer(this.id, this.label)
    : kind = AttentionActionKind.answer,
      command = null,
      cwd = null,
      shell = null,
      todo = null,
      prompt = null,
      quest = null,
      run = null;

  /// Runs [command] in a new terminal of the clicked window, in [cwd], with
  /// [shell] as the terminal's shell when given.
  const AttentionAction.run(
    this.id,
    this.label, {
    required String this.command,
    this.cwd,
    this.shell,
  }) : kind = AttentionActionKind.run,
       todo = null,
       prompt = null,
       quest = null,
       run = null;

  /// Copies [command] to the clipboard (a command for `sudo` or another
  /// host: the user runs it where it belongs).
  const AttentionAction.copy(
    this.id,
    this.label, {
    required String this.command,
  }) : kind = AttentionActionKind.copy,
       cwd = null,
       shell = null,
       todo = null,
       prompt = null,
       quest = null,
       run = null;

  /// Queues the todo `<quest>/<todo id>` as a TODO item.
  const AttentionAction.queueTodo(
    this.id,
    this.label, {
    required String this.todo,
  }) : kind = AttentionActionKind.queueTodo,
       command = null,
       cwd = null,
       shell = null,
       prompt = null,
       quest = null,
       run = null;

  /// Queues [prompt] into [quest] and [run] (defaults: the item's source,
  /// else the window's quest and `default`).
  const AttentionAction.sendPrompt(
    this.id,
    this.label, {
    required String this.prompt,
    this.quest,
    this.run,
  }) : kind = AttentionActionKind.sendPrompt,
       command = null,
       cwd = null,
       shell = null,
       todo = null;

  const AttentionAction._({
    required this.id,
    required this.label,
    required this.kind,
    this.command,
    this.cwd,
    this.shell,
    this.todo,
    this.prompt,
    this.quest,
    this.run,
  });

  /// Reads an action; throws [AttentionException] when it is not one.
  factory AttentionAction.fromJson(Object? json) {
    if (json is! Map) {
      throw AttentionException('an action is an object {id, label, kind, ...}');
    }
    final kindName = json['kind'];
    final kind = AttentionActionKind.values
        .where((k) => k.name == kindName)
        .firstOrNull;
    if (kind == null) {
      throw AttentionException(
        'action ${json['id']}: `kind` is one of '
        '${AttentionActionKind.values.map((k) => k.name).join(', ')}',
      );
    }
    String? s(String key) => json[key] is String ? json[key] as String : null;
    final action = AttentionAction._(
      id: s('id') ?? '',
      label: s('label') ?? '',
      kind: kind,
      command: s('command'),
      cwd: s('cwd'),
      shell: s('shell'),
      todo: s('todo'),
      prompt: s('prompt'),
      quest: s('quest'),
      run: s('run'),
    );
    action.validate();
    return action;
  }

  final String id;
  final String label;
  final AttentionActionKind kind;
  final String? command;
  final String? cwd;
  final String? shell;
  final String? todo;
  final String? prompt;
  final String? quest;
  final String? run;

  /// Throws [AttentionException] when the action breaks the format's rules.
  void validate() {
    if (!attentionIdPattern.hasMatch(id) || id == 'dismiss') {
      throw AttentionException(
        'action id "$id": letters, digits, \'.\', \'_\', \'-\', not starting '
        'with a dot, not \'dismiss\'',
      );
    }
    if (label.trim().isEmpty) {
      throw AttentionException('action $id: `label` is required');
    }
    final needsCommand =
        kind == AttentionActionKind.run || kind == AttentionActionKind.copy;
    if (needsCommand && (command ?? '').trim().isEmpty) {
      throw AttentionException(
        'action $id: a ${kind.name} action needs `command`',
      );
    }
    if (kind == AttentionActionKind.queueTodo &&
        !_todoRef.hasMatch(todo ?? '')) {
      throw AttentionException(
        'action $id: a queueTodo action needs `todo` as <quest>/<todo id>',
      );
    }
    if (kind == AttentionActionKind.sendPrompt &&
        (prompt ?? '').trim().isEmpty) {
      throw AttentionException(
        'action $id: a sendPrompt action needs `prompt`',
      );
    }
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'label': label,
    'kind': kind.name,
    for (final (key, value) in [
      ('command', command),
      ('cwd', cwd),
      ('shell', shell),
      ('todo', todo),
      ('prompt', prompt),
      ('quest', quest),
      ('run', run),
    ])
      if (value != null && value.trim().isNotEmpty) key: value,
  };
}

/// Where an item comes from.
class AttentionSource {
  const AttentionSource({
    required this.host,
    this.quest,
    this.run,
    this.script,
    this.cwd,
    this.pid,
  });

  factory AttentionSource.fromJson(Object? json) {
    final m = json is Map ? json : const {};
    String? s(String key) =>
        m[key] is String && (m[key] as String).trim().isNotEmpty
        ? m[key] as String
        : null;
    return AttentionSource(
      host: s('host') ?? 'unknown',
      quest: s('quest'),
      run: s('run'),
      script: s('script'),
      cwd: s('cwd'),
      pid: m['pid'] is int ? m['pid'] as int : null,
    );
  }

  final String host;
  final String? quest;
  final String? run;
  final String? script;
  final String? cwd;
  final int? pid;

  Map<String, Object?> toJson() => {
    'host': host,
    'quest': ?quest,
    'run': ?run,
    'script': ?script,
    'cwd': ?cwd,
    'pid': ?pid,
  };
}

/// An item of the store.
class AttentionItem {
  const AttentionItem({
    required this.id,
    required this.created,
    required this.source,
    required this.title,
    this.text = '',
    this.mode = AttentionMode.notify,
    this.actions = const [],
    this.updated,
    this.closed = false,
  });

  /// Reads an item; throws [AttentionException] when it is not one. Keys it
  /// does not know are ignored, as the format asks of a reader.
  factory AttentionItem.fromJson(Object? json) {
    if (json is! Map) throw AttentionException('an item is a JSON object');
    final version = json['version'];
    if (version is! int || version < 1) {
      throw AttentionException('`version` is required (1)');
    }
    final id = json['id'];
    if (id is! String || !attentionIdPattern.hasMatch(id)) {
      throw AttentionException('`id`: letters, digits, \'.\', \'_\', \'-\'');
    }
    final created = DateTime.tryParse('${json['created']}');
    if (created == null) throw AttentionException('`created` is an ISO time');
    final title = json['title'];
    if (title is! String || title.trim().isEmpty) {
      throw AttentionException('`title` is required');
    }
    final modeName = json['mode'] ?? 'notify';
    final mode = AttentionMode.values
        .where((m) => m.name == modeName)
        .firstOrNull;
    if (mode == null) throw AttentionException('`mode` is notify or wait');
    final actions = [
      for (final a
          in json['actions'] is List ? json['actions'] as List : const [])
        AttentionAction.fromJson(a),
    ];
    final item = AttentionItem(
      id: id,
      created: created,
      source: AttentionSource.fromJson(json['source']),
      title: title,
      text: json['text'] is String ? json['text'] as String : '',
      mode: mode,
      actions: actions,
      updated: DateTime.tryParse('${json['updated']}'),
      closed: json['closed'] == true,
    );
    item.validate();
    return item;
  }

  final String id;
  final DateTime created;
  final DateTime? updated;
  final AttentionSource source;
  final String title;
  final String text;
  final AttentionMode mode;
  final List<AttentionAction> actions;
  final bool closed;

  /// Throws [AttentionException] when the item breaks the format's rules.
  void validate() {
    if (!attentionIdPattern.hasMatch(id)) {
      throw AttentionException(
        'id "$id": letters, digits, \'.\', \'_\', \'-\', not starting with a '
        'dot, at most 128 characters',
      );
    }
    if (title.trim().isEmpty) throw AttentionException('`title` is required');
    final seen = <String>{};
    for (final action in actions) {
      action.validate();
      if (!seen.add(action.id)) {
        throw AttentionException('action id ${action.id} is there twice');
      }
    }
  }

  Map<String, Object?> toJson() => {
    'version': attentionFormatVersion,
    'id': id,
    'created': _iso(created),
    if (updated != null) 'updated': _iso(updated!),
    'source': source.toJson(),
    'title': title,
    'text': text,
    'mode': mode.name,
    'actions': [for (final a in actions) a.toJson()],
    if (closed) 'closed': true,
  };
}

/// The user's click on an item, written by the window.
class AttentionAnswer {
  const AttentionAnswer({
    required this.id,
    required this.action,
    required this.at,
    this.window = '',
    this.host = '',
  });

  /// Reads an answer; throws [AttentionException] when it is not one.
  factory AttentionAnswer.fromJson(Object? json) {
    if (json is! Map || json['action'] is! String) {
      throw AttentionException('an answer is {id, action, at, by}');
    }
    final at = DateTime.tryParse('${json['at']}');
    if (at == null) {
      throw AttentionException('an answer\'s `at` is an ISO time');
    }
    final by = json['by'] is Map ? json['by'] as Map : const {};
    return AttentionAnswer(
      id: '${json['id']}',
      action: json['action'] as String,
      at: at,
      window: '${by['window'] ?? ''}',
      host: '${by['host'] ?? ''}',
    );
  }

  final String id;

  /// The action's id, or `dismiss` when the user dismissed the item.
  final String action;
  final DateTime at;
  final String window;
  final String host;
}

/// An item with its state, as [TomAttention.list] gives it.
class AttentionEntry {
  const AttentionEntry(this.item, {required this.closed, this.answer});

  final AttentionItem item;
  final bool closed;
  final AttentionAnswer? answer;
}

/// How [TomAttention.waitForAnswer] ended.
enum AttentionWaitOutcome { answered, timedOut, closed }

/// The end of a wait: the outcome and, when answered, the answer.
class AttentionWaitResult {
  const AttentionWaitResult(this.outcome, [this.answer]);

  final AttentionWaitOutcome outcome;
  final AttentionAnswer? answer;
}

/// The store folder: `TOM_ATTENTION_DIR` when set, else `~/.tom/attention`
/// (`%USERPROFILE%\.tom\attention` on Windows).
String defaultAttentionRoot({Map<String, String>? environment, bool? windows}) {
  final env = environment ?? Platform.environment;
  final override = env['TOM_ATTENTION_DIR'];
  if (override != null && override.trim().isNotEmpty) return override;
  final isWindows = windows ?? Platform.isWindows;
  final home = isWindows
      ? (env['USERPROFILE'] ?? env['HOME'])
      : (env['HOME'] ?? env['USERPROFILE']);
  if (home == null || home.isEmpty) {
    throw AttentionException(
      'no home folder (HOME / USERPROFILE) for ~/.tom/attention',
    );
  }
  return p.join(home, '.tom', 'attention');
}

/// The temporary file an atomic write of `<id>.json` goes through: a dot name
/// in the same folder, which readers skip.
String attentionTempName(String id, int processId) =>
    '.$id.json.$processId.tmp';

/// Posts, reads, waits for and closes items of the Needs-attention store.
class TomAttention {
  /// The store at [root] (default [defaultAttentionRoot]); [script] names the
  /// program in each item's source (default: the running script's name).
  TomAttention({
    String? root,
    String? script,
    String? host,
    this.pollInterval = const Duration(seconds: 1),
  }) : root = root ?? defaultAttentionRoot(),
       script = script ?? _scriptName(),
       host = host ?? Platform.localHostname.split('.').first;

  final String root;
  final String script;
  final String host;

  /// How often [waitForAnswer] looks for the answer.
  final Duration pollInterval;

  String get _items => p.join(root, 'items');
  String get _answers => p.join(root, 'answers');
  String get _closed => p.join(root, 'closed');

  /// Posts an item and answers its id. [mode] `wait` tells the window that a
  /// program waits for the answer; [quest] and [run] name where it comes
  /// from (and where a `sendPrompt` action goes by default). Throws
  /// [AttentionException] for an invalid item or an id already used.
  String post({
    required String title,
    String text = '',
    AttentionMode mode = AttentionMode.notify,
    List<AttentionAction> actions = const [],
    String? quest,
    String? run,
    String? id,
  }) {
    final now = DateTime.now();
    final itemId = id ?? _freshId(now);
    final item = AttentionItem(
      id: itemId,
      created: now.toUtc(),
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
      mode: mode,
      actions: actions,
    )..validate();
    if (_exists(itemId)) {
      throw AttentionException('there is an item $itemId already');
    }
    _writeAtomic(_items, itemId, item.toJson());
    return itemId;
  }

  /// Item [id], open or closed; null when there is none.
  AttentionItem? item(String id) {
    if (!attentionIdPattern.hasMatch(id)) return null;
    return _readItem(File(p.join(_items, '$id.json'))) ??
        _readItem(File(p.join(_closed, '$id.json')), closed: true);
  }

  /// The user's answer to item [id]; null while there is none.
  AttentionAnswer? answerOf(String id) {
    if (!attentionIdPattern.hasMatch(id)) return null;
    final file = File(p.join(_answers, '$id.json'));
    if (!file.existsSync()) return null;
    try {
      return AttentionAnswer.fromJson(jsonDecode(file.readAsStringSync()));
    } on Object {
      return null; // half-written by a writer that is not atomic: next poll
    }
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
      if (current == null || current.closed) {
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

  /// Closes item [id]: written to `closed/<id>.json` with `closed: true` and
  /// removed from `items/`. False when it is not open.
  bool close(String id) {
    if (!attentionIdPattern.hasMatch(id)) return false;
    final file = File(p.join(_items, '$id.json'));
    final open = _readItem(file);
    if (open == null || open.closed && !file.existsSync()) return false;
    final json = {
      ...open.toJson(),
      'closed': true,
      'updated': _iso(DateTime.now().toUtc()),
    };
    _writeAtomic(_closed, id, json);
    try {
      file.deleteSync();
    } on FileSystemException {
      // Another reader moved it already.
    }
    return true;
  }

  /// The items, newest first: the open ones, with [includeClosed] the closed
  /// ones too, each with its answer.
  List<AttentionEntry> list({bool includeClosed = false}) {
    final entries = <AttentionEntry>[];
    for (final (folder, inClosed) in [(_items, false), (_closed, true)]) {
      final dir = Directory(folder);
      if (!dir.existsSync()) continue;
      for (final file in dir.listSync().whereType<File>()) {
        final name = p.basename(file.path);
        if (name.startsWith('.') || !name.endsWith('.json')) continue;
        final read = _readItem(file, closed: inClosed);
        if (read == null) continue;
        if (read.closed && !includeClosed) continue;
        entries.add(
          AttentionEntry(read, closed: read.closed, answer: answerOf(read.id)),
        );
      }
    }
    entries.sort((a, b) => b.item.created.compareTo(a.item.created));
    return entries;
  }

  AttentionItem? _readItem(File file, {bool closed = false}) {
    if (!file.existsSync()) return null;
    try {
      final read = AttentionItem.fromJson(jsonDecode(file.readAsStringSync()));
      if (!closed || read.closed) return read;
      return AttentionItem(
        id: read.id,
        created: read.created,
        updated: read.updated,
        source: read.source,
        title: read.title,
        text: read.text,
        mode: read.mode,
        actions: read.actions,
        closed: true,
      );
    } on Object {
      return null; // not an item: skipped, as a reader does
    }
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

  void _writeAtomic(String folder, String id, Map<String, Object?> json) {
    Directory(folder).createSync(recursive: true);
    final temp = File(p.join(folder, attentionTempName(id, pid)));
    temp.writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(json)}\n',
    );
    temp.renameSync(p.join(folder, '$id.json'));
  }

  static String _scriptName() {
    final script = Platform.script;
    final name = script.scheme == 'file'
        ? p.basenameWithoutExtension(script.toFilePath())
        : p.basenameWithoutExtension(Platform.resolvedExecutable);
    return name.isEmpty ? 'dart' : name;
  }
}

String _iso(DateTime time) => time.toUtc().toIso8601String();
