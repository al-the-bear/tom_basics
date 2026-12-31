/// The tolerant read of one todo file (decision DP-part-dart-models-2): the
/// file is parsed as plain YAML first (syntax only), then its todos are read
/// through `tom_todo_model`. It never throws: a file comes back with its
/// todos, or with problems (path, line, message), and the YAML document is
/// kept for the raw-shape rules that look at what the model cannot read.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_todo_model/tom_todo_model.dart';
import 'package:yaml/yaml.dart';

import 'todo_file_name.dart';
import 'todo_text_read.dart';

/// Whether a problem leaves its todo (or the file) unread.
enum PomSeverity {
  /// The todo or the file cannot be read.
  error,

  /// Reported beside what was read.
  warning,
}

/// A problem of a read file: where (the file, its 1-based line, the JSON
/// Pointer of the field) and what.
class PomProblem {
  /// A problem of [path] at [line] and [pointer].
  const PomProblem({
    required this.path,
    required this.code,
    required this.message,
    this.line,
    this.pointer = '',
    this.severity = PomSeverity.error,
  });

  /// The file (as it was named to the reader).
  final String path;

  /// The 1-based line, or null when it cannot be placed.
  final int? line;

  /// What kind of problem: `read` (the file cannot be read), `encoding`
  /// (it is not UTF-8), `parse` (no
  /// YAML), `typeMismatch` (no mapping, or a `todos` that is no list),
  /// `required` (a todo without an id), `invalid` (a todo the item model
  /// refuses at [pointer]).
  final String code;

  /// What is wrong, for a person.
  final String message;

  /// The JSON Pointer of the field in the file's JSON form (`''` the whole
  /// file, `/todos/2/status` a field of a todo).
  final String pointer;

  /// Whether it leaves its todo (or the file) unread.
  final PomSeverity severity;

  @override
  String toString() =>
      '$path${line == null ? '' : ':$line'}: $code'
      '${pointer.isEmpty ? '' : ' at $pointer'}: $message';
}

/// A todo file as read.
class PomTodoFile {
  PomTodoFile._({
    required this.path,
    required this.name,
    required this.text,
    required this.document,
    required this.file,
    required this.problems,
    required this.quest,
  });

  /// The path it was read from (as given).
  final String path;

  /// What its name says.
  final PomTodoFileName name;

  /// Its text (line endings kept); `''` when it cannot be read.
  final String text;

  /// The file as plain YAML, or null when it does not parse: what the
  /// raw-shape rules read.
  final YamlNode? document;

  /// The file through `tom_todo_model`'s codec, or null when the codec
  /// refuses it. Its entries hold the todos the model reads and, for a todo
  /// it refuses, the raw map and the error.
  final TomTodoFile? file;

  /// Every problem: the file's and its todos'.
  final List<PomProblem> problems;

  /// The quest it belongs to: its `quest:` key, else the name's, else the
  /// quest folder it lies in; or null.
  final String? quest;

  /// Whether it holds no error.
  bool get ok => problems.every((x) => x.severity != PomSeverity.error);

  /// The entries of its `todos:` list (none when the codec refused it).
  List<TomTodoFileEntry> get entries => file?.entries ?? const [];

  /// The todos the model reads, in file order.
  List<TomItem> get todos => [
    for (final e in entries)
      if (e.item != null) e.item!,
  ];

  /// Whether the text was read: no `read` or `encoding` problem.
  bool get textRead =>
      !problems.any((x) => x.code == 'read' || x.code == 'encoding');

  /// The file as plain JSON values (YAML 1.1's plain boolean words read as
  /// booleans, as the guard reads them), or null when it does not parse.
  Object? get plain => document == null ? null : plainYaml(document!);

  /// The raw todo mappings of the YAML document as `package:yaml` gives
  /// them (no YAML 1.1 words), every map entry of its `todos` list; empty
  /// when the file does not parse or is no mapping with a `todos` list.
  /// What the raw-shape rules read.
  List<Map<Object?, Object?>> get rawTodos {
    final doc = document;
    if (doc is! YamlMap) return const [];
    final todos = doc['todos'];
    return [
      if (todos is List)
        for (final t in todos)
          if (t is Map) t.cast<Object?, Object?>(),
    ];
  }

  /// Why the file is no YAML document, as the guard's strict reader says it
  /// (`<path>: <message>`): it cannot be read, is not UTF-8, or does not
  /// parse (a duplicate mapping key is [TodoParseError.duplicateKey]); null
  /// when it parses.
  TodoParseError? get parseError {
    for (final x in problems) {
      if (x.code == 'read' || x.code == 'encoding') {
        return TodoParseError('$path: ${x.message}');
      }
    }
    if (document != null) return null;
    for (final x in problems) {
      if (x.code == 'parse') {
        return TodoParseError(
          '$path: ${x.message}',
          duplicateKey: x.message.contains('Duplicate mapping key'),
          line: x.line,
        );
      }
    }
    return null;
  }

  /// The entry with [id], or null.
  TomTodoFileEntry? entryFor(String id) => file?.entryFor(id);

  /// Reads the file at [path]; [questFolder] is the quest whose folder holds
  /// it, when the caller knows (else taken from the path).
  static PomTodoFile read(String path, {String? questFolder}) {
    PomTodoFile unread(String code, String message) => PomTodoFile._(
      path: path,
      name: PomTodoFileName.of(path),
      text: '',
      document: null,
      file: null,
      problems: [PomProblem(path: path, code: code, message: message)],
      quest:
          PomTodoFileName.of(path).quest ?? questFolder ?? _questOfPath(path),
    );
    final List<int> bytes;
    try {
      bytes = File(path).readAsBytesSync();
    } on FileSystemException catch (e) {
      return unread('read', e.message);
    }
    // Strictly UTF-8: a file that is none is a problem, never a document
    // with replacement characters.
    final String text;
    try {
      text = utf8.decode(bytes);
    } on FormatException catch (e) {
      return unread('encoding', 'not UTF-8 (${e.message})');
    }
    return parse(text, path: path, questFolder: questFolder);
  }

  /// Reads [text] as the todo file at [path].
  static PomTodoFile parse(
    String text, {
    String path = '',
    String? questFolder,
  }) {
    final name = PomTodoFileName.of(path);
    final problems = <PomProblem>[];
    YamlNode? document;
    TomTodoFile? file;
    try {
      document = loadYamlNode(
        text,
        sourceUrl: path.isEmpty ? null : Uri.file(path),
      );
    } on YamlException catch (e) {
      problems.add(
        PomProblem(
          path: path,
          code: 'parse',
          message: e.message,
          line: e.span == null ? null : e.span!.start.line + 1,
        ),
      );
    }
    if (document != null) {
      final shape = _shapeProblem(document, path);
      if (shape != null) {
        problems.add(shape);
      } else {
        try {
          file = TomTodoFile.parse(text);
        } on TomTodoFileFormatException catch (e) {
          problems.add(
            PomProblem(path: path, code: 'parse', message: e.message),
          );
        }
      }
    }
    if (file != null) {
      for (final entry in file.entries) {
        if (entry.error != null) problems.add(_entryProblem(path, text, entry));
      }
    }
    final header = document is YamlMap ? document['quest'] : null;
    return PomTodoFile._(
      path: path,
      name: name,
      text: text,
      document: document,
      file: file,
      problems: problems,
      quest: header is String && header.isNotEmpty
          ? header
          : name.quest ?? questFolder ?? _questOfPath(path),
    );
  }

  /// A file that is no mapping, or whose `todos` is no list.
  static PomProblem? _shapeProblem(YamlNode document, String path) {
    if (document is! YamlMap) {
      return PomProblem(
        path: path,
        code: 'typeMismatch',
        message: 'a todo file is a mapping with a "todos" list',
        line: document.span.start.line + 1,
      );
    }
    final todos = document.nodes['todos'];
    if (todos != null && todos is! YamlList && todos.value != null) {
      return PomProblem(
        path: path,
        code: 'typeMismatch',
        message: '"todos" is not a list',
        line: todos.span.start.line + 1,
        pointer: '/todos',
      );
    }
    return null;
  }

  /// The problem of a todo the model refuses, at the field that makes it
  /// refuse: a missing id is `required`; otherwise the first key whose
  /// removal lets the model read the todo is the field (`invalid`, the
  /// model's message), else the todo itself.
  static PomProblem _entryProblem(
    String path,
    String text,
    TomTodoFileEntry entry,
  ) {
    final at = '/todos/${entry.index}';
    final line = '\n'.allMatches(text.substring(0, entry.lineStart)).length + 1;
    if (entry.raw['id'] == null) {
      return PomProblem(
        path: path,
        code: 'required',
        message: entry.error!,
        line: line,
        pointer: '$at/id',
      );
    }
    final key = refusedTodoField(entry.raw);
    return PomProblem(
      path: path,
      code: 'invalid',
      message: entry.error!,
      line: line,
      pointer: key == null ? at : '$at/$key',
    );
  }

  /// The quest of a file lying directly in `.../quests/<quest>/`, or null.
  static String? _questOfPath(String path) {
    if (path.isEmpty) return null;
    final dir = p.dirname(p.normalize(path));
    return p.basename(p.dirname(dir)) == 'quests' ? p.basename(dir) : null;
  }
}

/// The field of the todo [raw] that makes the item model refuse it: the
/// first key the model knows whose removal lets it read the todo, or null.
String? refusedTodoField(Map<String, Object?> raw) {
  final known = {
    for (final e in raw.entries)
      if (TomItem.fields.contains(e.key) && e.value != null) e.key: e.value,
  };
  for (final key in known.keys) {
    final without = Map.of(known)..remove(key);
    without.putIfAbsent('title', () => '');
    try {
      TomItem.fromMap(without);
    } on Object {
      continue;
    }
    return key;
  }
  return null;
}
