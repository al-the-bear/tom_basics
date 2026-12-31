/// Pass 7 of the `_ai` todo-corpus guard: an `in-progress` mark no run is
/// behind (ported from `_ai/schemas/todo_dispatch.py`).
///
/// The queue marks a todo `in-progress` when it SENDS it, not when work
/// starts; a run that does not finish leaves a status that lies, and the
/// standing rule (an in-progress todo belongs to a concurrent session and is
/// not taken) makes the lie remove a startable item from the board. No date
/// separates a stale mark from a fresh one; the queue can, because it
/// records the run and a run has an outcome.
///
/// **The rule.** A todo is claimed while any queue entry naming it is in a
/// live status and abandoned when every entry naming it has ended; only the
/// second is reported. An in-progress todo no entry names is not reported
/// (set by hand, or before the queue recorded ids): a first run that is a
/// wall of dialect findings gets skimmed. Any live claim wins, not the
/// newest: a todo re-sent after a crash is being worked on now.
///
/// **The repair** ([resetStatus]) writes `not-started` over the stale mark
/// and nothing else, line-scoped so the file is not re-emitted.
///
/// Advisory: a stale mark is somebody's crashed session, and blocking a
/// commit on another machine's interrupted run gets a guard routed around.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// Queue statuses under which a run can still be running (the enum of
/// `_ai/schemas/yaml/queue-entry.schema.json`). A status in neither set is
/// read as live: calling a working session abandoned is the failure that
/// matters.
const liveQueueStatuses = {
  'staged',
  'pending',
  'sending',
  'waiting',
  'retry',
  'decision-needed',
};

/// Queue statuses of a run that has ended.
const endedQueueStatuses = {'sent', 'error', 'interrupted'};

/// Todo statuses of a closed todo.
const closedTodoStatuses = {'completed', 'cancelled'};

/// One queue entry's claim on one todo.
class Claim {
  const Claim(this.todoId, this.status, this.when, this.entry, this.path);

  final Object todoId;
  final Object? status;

  /// The entry's `updated` (else `created`) as the guard's `str()` wrote
  /// it; compared as a string to find the last run.
  final String when;
  final String entry;
  final String path;

  bool get live => !endedQueueStatuses.contains(status);
}

/// The fleet's single queue folder, under the one `_ai` clone.
String queueDir(String tomRoot) => p.join(tomRoot, '_ai', 'queue');

/// `{todo id: [Claim]}` for every queue entry in [directory] that names a
/// todo. A file torn mid-write or unreadable is skipped, not fatal: the pass
/// is advisory.
Map<Object, List<Claim>> readClaims(String directory) {
  final claims = <Object, List<Claim>>{};
  final List<File> files;
  try {
    files = [
      for (final e in Directory(directory).listSync(followLinks: false))
        if (e.path.endsWith('.queue.yaml') &&
            !p.basename(e.path).startsWith('.') &&
            FileSystemEntity.isFileSync(e.path))
          File(e.path),
    ]..sort((a, b) => a.path.compareTo(b.path));
  } on FileSystemException {
    return claims;
  }
  for (final file in files) {
    final YamlNode node;
    try {
      final text = decodeTodoBytes(file.readAsBytesSync(), origin: file.path);
      node = loadYamlNode(text, sourceUrl: file.uri);
    } on FileSystemException {
      continue;
    } on TodoParseError {
      continue;
    } on YamlException {
      continue;
    }
    if (node is! YamlMap) continue;
    final metaNode = node.nodes['meta'];
    final meta = metaNode is YamlMap ? metaNode : null;
    final status = meta == null ? null : _plain(meta.nodes['status']);
    final when = _whenOf(meta);
    final idValue = meta == null ? null : _plain(meta.nodes['id']);
    final entry = _truthy(idValue) ? _pyStr(idValue) : p.basename(file.path);
    final queue = _plain(node.nodes['prompt-queue']);
    if (queue is! List) continue;
    for (final prompt in queue) {
      if (prompt is! Map) continue;
      final Object? todoId = prompt['repeat-todo-id'];
      if (todoId != null && _truthy(todoId)) {
        claims
            .putIfAbsent(todoId, () => [])
            .add(Claim(todoId, status, when, entry, file.path));
      }
    }
  }
  return claims;
}

Object? _plain(YamlNode? node) => node == null ? null : plainYaml(node);

/// Python truthiness of a YAML value.
bool _truthy(Object? v) =>
    v != null &&
    v != false &&
    v != 0 &&
    !(v is String && v.isEmpty) &&
    !(v is List && v.isEmpty) &&
    !(v is Map && v.isEmpty);

String _pyStr(Object? v) => switch (v) {
  true => 'True',
  false => 'False',
  null => 'None',
  _ => '$v',
};

/// `str(meta.updated or meta.created or "")` as the guard computed it: it
/// read YAML 1.1, where a plain timestamp is a `datetime` and `str()` writes
/// it `YYYY-MM-DD HH:MM:SS[.ffffff][+HH:MM]`.
String _whenOf(YamlMap? meta) {
  if (meta == null) return '';
  for (final key in ['updated', 'created']) {
    final n = meta.nodes[key];
    if (n == null) continue;
    final v = plainYaml(n);
    if (!_truthy(v)) continue;
    if (n is YamlScalar && n.style == ScalarStyle.PLAIN && v is String) {
      return yaml11Timestamp(v) ?? v;
    }
    return _pyStr(v);
  }
  return '';
}

final _ymd = RegExp(r'^(\d{4})-(\d\d)-(\d\d)$');
final _timestamp = RegExp(
  r'^(\d{4})-(\d\d?)-(\d\d?)(?:[Tt]|[ \t]+)(\d\d?):(\d\d):(\d\d)'
  r'(?:\.(\d*))?(?:[ \t]*(Z|([-+])(\d\d?)(?::(\d\d))?))?$',
);

/// A plain YAML 1.1 timestamp [s] as Python's `str()` of PyYAML's value; null
/// when [s] is no timestamp.
String? yaml11Timestamp(String s) {
  String two(String d) => d.padLeft(2, '0');
  final d = _ymd.firstMatch(s);
  if (d != null) return '${d[1]}-${d[2]}-${d[3]}';
  final m = _timestamp.firstMatch(s);
  if (m == null) return null;
  var out =
      '${m[1]}-${two(m[2]!)}-${two(m[3]!)} '
      '${two(m[4]!)}:${m[5]}:${m[6]}';
  final fraction = (m[7] ?? '');
  if (fraction.isNotEmpty) {
    final micro = (fraction.length > 6 ? fraction.substring(0, 6) : fraction)
        .padRight(6, '0');
    if (int.parse(micro) != 0) out += '.$micro';
  }
  if (m[9] != null) {
    out += '${m[9]}${two(m[10]!)}:${m[11] ?? '00'}';
  } else if (m[8] != null) {
    out += '+00:00';
  }
  return out;
}

/// An `in-progress` todo of [corpus] whose every claiming run has ended.
List<AiFinding> checkDispatchCorpus(
  AiCorpus corpus,
  Map<Object, List<Claim>> claims,
) {
  final out = <AiFinding>[];
  final paths = corpus.data.keys.toList()..sort();
  for (final path in paths) {
    final data = corpus.data[path];
    if (data is! Map) continue;
    final todos = data['todos'];
    if (todos is! List) continue;
    for (final todo in todos) {
      if (todo is! Map) continue;
      if (todo['status'] != 'in-progress') continue;
      final id = todo['id'];
      final todoClaims = id == null ? null : claims[id];
      if (todoClaims == null ||
          todoClaims.isEmpty ||
          todoClaims.any((c) => c.live)) {
        continue;
      }
      var last = todoClaims.first;
      for (final c in todoClaims.skip(1)) {
        if (c.when.compareTo(last.when) > 0) last = c;
      }
      out.add(
        AiFinding(
          'dispatch-abandoned',
          path,
          todoId: id?.toString(),
          field: 'status',
          target: 'in-progress',
          detail:
              'the run that claimed it ended without completing it '
              '(${_pyStr(last.status)}, '
              '${last.when.isEmpty ? 'no timestamp' : last.when}) -- so this '
              'is a todo that was SENT, not one being worked on, and it blocks '
              "nobody's pickup while looking like it does",
        ),
      );
    }
  }
  return out;
}

/// None of them: the pass is advisory (see the library doc).
List<AiFinding> dispatchBlocking(List<AiFinding> findings) => const [];

/// Python's `str.splitlines(keepends=True)`.
List<String> _splitLinesKeepEnds(String text) {
  const breaks = {
    0x0a, 0x0b, 0x0c, 0x0d, 0x1c, 0x1d, 0x1e, 0x85, 0x2028, 0x2029, //
  };
  final out = <String>[];
  var start = 0;
  var i = 0;
  while (i < text.length) {
    final c = text.codeUnitAt(i);
    if (breaks.contains(c)) {
      var end = i + 1;
      if (c == 0x0d && end < text.length && text.codeUnitAt(end) == 0x0a) {
        end++;
      }
      out.add(text.substring(start, end));
      start = end;
      i = end;
    } else {
      i++;
    }
  }
  if (start < text.length) out.add(text.substring(start));
  return out;
}

String _rstripCrLf(String s) {
  var end = s.length;
  while (end > 0 && (s[end - 1] == '\r' || s[end - 1] == '\n')) {
    end--;
  }
  return s.substring(0, end);
}

int _indent(String s) => s.length - s.trimLeft().length;

/// [text] with one todo's `status:` put back to [newStatus], in place; null
/// when nothing was written.
///
/// Line-scoped twice over: it finds the todo's own block, so a neighbour's
/// status cannot be hit, and in it rewrites only a line whose CONTENT is
/// the status key, so a `notes:` line quoting `status: in-progress` in prose
/// survives.
String? resetStatus(
  String text,
  String todoId, {
  String newStatus = 'not-started',
}) {
  final lines = _splitLinesKeepEnds(text);
  final pattern = RegExp(
    '^(\\s*)-\\s+id:\\s*[\'"]?${RegExp.escape(todoId)}[\'"]?\\s*\$',
  );
  int? start;
  for (var i = 0; i < lines.length; i++) {
    if (pattern.hasMatch(_rstripCrLf(lines[i]))) {
      start = i;
      break;
    }
  }
  if (start == null) return null;

  final itemIndent = _indent(lines[start]);
  final statusLine = RegExp(r'^(\s*)status:\s*(\S+)\s*$');
  for (var i = start + 1; i < lines.length; i++) {
    final body = _rstripCrLf(lines[i]);
    if (body.trim().isEmpty) continue;
    final indent = _indent(body);
    if (indent <= itemIndent && body.trimLeft().startsWith('- ')) break;
    if (indent <= itemIndent - 2 && body.trimLeft().isNotEmpty) break;
    final m = statusLine.firstMatch(body);
    if (m != null) {
      final eol = lines[i].substring(body.length);
      lines[i] = '${m[1]}status: $newStatus$eol';
      return lines.join();
    }
  }
  return null;
}

/// The whole pass on the disk under [tomRoot]: the corpus against the
/// fleet's queue.
List<AiFinding> checkDispatchOnDisk(String tomRoot) =>
    checkDispatchCorpus(corpusOnDisk(tomRoot), readClaims(queueDir(tomRoot)));

/// `ai.dispatch`: no todo stays `in-progress` after every queue run that
/// claimed it has ended.
class AiDispatchRule extends CheckRule {
  const AiDispatchRule();

  @override
  String get id => 'ai.dispatch';

  @override
  int get version => 1;

  @override
  String get title =>
      'No todo stays in-progress after every queue run that claimed it ended';

  @override
  String get rationale =>
      'quest_todos.md: an in-progress todo belongs to a concurrent session '
      'and is not taken; the queue marks a todo in-progress when it sends '
      'it, so an interrupted run leaves a mark that blocks pickup '
      '(_ai/schemas/todo_dispatch.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  @override
  CheckSeverity get severity => CheckSeverity.warning;

  /// It reads the fleet root's todo files and the queue: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async => [
    for (final f in checkDispatchOnDisk(context.snapshot.tomRoot))
      f.toRuleFinding(id),
  ];

  /// The guard's `--fix` for pass 7: each abandoned mark set back to
  /// `not-started` ([resetStatus]), one line per todo and nothing else.
  @override
  bool get fixes => true;

  @override
  Future<RuleFixResult> fix(RuleContext context) async {
    final root = context.snapshot.tomRoot;
    final corpus = corpusOnDisk(root);
    final texts = Map.of(corpus.texts);
    final written = <String>{};
    final notes = <String>[];
    for (final f in checkDispatchOnDisk(root)) {
      final path = f.path;
      final todoId = f.todoId;
      if (path == null || todoId == null) continue;
      final text = texts[path];
      final updated = text == null ? null : resetStatus(text, todoId);
      if (updated == null) {
        notes.add(
          '$path: $todoId is in-progress but its status line could not be '
          'located',
        );
        continue;
      }
      try {
        File(corpus.absolute(path)).writeAsStringSync(updated);
      } on FileSystemException catch (e) {
        notes.add('$path: could not be written: ${e.message}');
        continue;
      }
      texts[path] = updated;
      written.add(path);
    }
    if (written.isNotEmpty) forgetCorpusCaches();
    return RuleFixResult(written: written.toList()..sort(), notes: notes);
  }
}
