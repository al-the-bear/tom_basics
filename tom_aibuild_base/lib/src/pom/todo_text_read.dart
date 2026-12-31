/// The strict text read of a todo file (ported from
/// `_ai/schemas/todo_validation.py`, the guard's shared core): UTF-8 read
/// strictly, YAML parsed with duplicate mapping keys refused, and the data
/// as plain JSON values with YAML 1.1's plain boolean words — what the
/// guard (PyYAML) saw, so a document is judged the same on both sides.
/// The POM's tolerant load ([PomTodoFile]) and the `_ai` check rules read
/// through these.
///
/// Two properties fail silently when they are got wrong:
///
/// 1. **Dates.** YAML 1.1 (PyYAML) reads an unquoted `2026-07-17` as a date
///    and the guard turned it back into the string; `package:yaml` keeps it
///    a string. Both hand the schema `type: string`.
/// 2. **Duplicate mapping keys.** Last-wins would validate a value nobody
///    wrote; `package:yaml` refuses them, and [parseTodoYaml] reports them
///    as [TodoParseError.duplicateKey].
library;

import 'dart:convert';

import 'package:yaml/yaml.dart';

/// A todo file that does not read as a YAML document: torn mid-write, not
/// UTF-8, not YAML, or a mapping key written twice ([duplicateKey]).
class TodoParseError implements Exception {
  const TodoParseError(this.message, {this.duplicateKey = false, this.line});

  final String message;

  /// The 1-based line of the YAML error, or null when it has none (the
  /// file cannot be read, or is not UTF-8).
  final int? line;

  /// A key appears twice in one mapping: content, not timing, so it is not
  /// worth reading the file again.
  final bool duplicateKey;

  @override
  String toString() => message;
}

final _yaml11True = RegExp(r'^(?:yes|Yes|YES|true|True|TRUE|on|On|ON)$');
final _yaml11False = RegExp(r'^(?:no|No|NO|false|False|FALSE|off|Off|OFF)$');

/// [text] (a todo file) as plain JSON values: maps with string keys, lists,
/// scalars; YAML 1.1's plain booleans read as booleans.
///
/// Throws [TodoParseError] when it is no YAML document.
Object? parseTodoYaml(String text, {String origin = '<text>'}) {
  final YamlNode node;
  try {
    node = loadYamlNode(text, sourceUrl: Uri.file(origin));
  } on YamlException catch (e) {
    final dup = e.message.contains('Duplicate mapping key');
    throw TodoParseError(
      '$origin: ${e.message}',
      duplicateKey: dup,
      line: e.span == null ? null : e.span!.start.line + 1,
    );
  }
  return plainYaml(node);
}

/// [node] as plain JSON values, with YAML 1.1's boolean words.
Object? plainYaml(YamlNode node) {
  if (node is YamlMap) {
    return <String, Object?>{
      for (final e in node.nodes.entries)
        '${plainYaml(e.key as YamlNode)}': plainYaml(e.value),
    };
  }
  if (node is YamlList) return [for (final n in node.nodes) plainYaml(n)];
  final s = node as YamlScalar;
  if (s.style == ScalarStyle.PLAIN && s.value is String) {
    final v = s.value as String;
    if (_yaml11True.hasMatch(v)) return true;
    if (_yaml11False.hasMatch(v)) return false;
  }
  return s.value;
}

/// Reads [bytes] as UTF-8, strictly: a file that is no UTF-8 is a
/// [TodoParseError], never a document with replacement characters.
String decodeTodoBytes(List<int> bytes, {String origin = '<bytes>'}) {
  try {
    return utf8.decode(bytes);
  } on FormatException catch (e) {
    throw TodoParseError('$origin: not UTF-8 (${e.message})');
  }
}

/// The todo mappings of a parsed file, skipping anything malformed (the
/// schema reports those).
List<Map<String, Object?>> todosOf(Object? data) {
  if (data is! Map) return const [];
  final todos = data['todos'];
  if (todos is! List) return const [];
  return [
    for (final t in todos)
      if (t is Map<String, Object?>) t,
  ];
}
