/// Reading and writing the files written by document edit
/// (`@WriteDiscipline(documentEdit)`): the records, the process definitions
/// and the quest configuration. A reader never throws on a malformed file:
/// it answers the file's problems with path, line and message. A writer
/// takes a change (a list of [YamlDocumentEdit]s on the record's JSON form),
/// applies it to the file's own text, checks the result with the generated
/// class, writes it atomically and reads it back. A content-hash revision
/// the caller read refuses a write over a file that changed since, and a
/// write under the file's lock (`@WriteDiscipline(lockedRevision)`) re-reads
/// the file under the lock first.
///
/// The Dart side of the TypeScript API's `documentEdit.ts`, to the same
/// rules: both write the same bytes, and the same revision for the same
/// text.
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:tom_aiom_dart/tom_aiom_dart.dart'
    show AiomFormatException, AiomIssue;
import 'package:yaml/yaml.dart';

import 'file_lock.dart';
import 'markdown_headers.dart';
import 'yaml_document_edit.dart';

/// A problem of a read record file: where (the file, its 1-based line, the
/// field's JSON Pointer) and what.
class RecordProblem implements Exception {
  const RecordProblem(
    this.path,
    this.code,
    this.message, {
    this.line,
    this.pointer = '',
  });

  final String path;

  /// `missing`, `parse`, `typeMismatch`, `required`, `enumValue`,
  /// `unknownField`, `pattern`, ...
  final String code;

  final String message;

  /// The 1-based line, or null when it cannot be placed.
  final int? line;

  /// The JSON Pointer of the field in the record's JSON form (`''` the whole
  /// record).
  final String pointer;

  @override
  String toString() =>
      '$path${line == null ? '' : ':$line'}: $code at "$pointer": $message';
}

/// A record file as read: the record (null when it cannot be read), its JSON
/// form, text, revision and problems.
class RecordRead<T> {
  const RecordRead(
    this.path, {
    this.record,
    this.json,
    this.text,
    this.revision,
    this.problems = const [],
  });

  final String path;
  final T? record;
  final Object? json;

  /// The text as read; null when the file does not exist.
  final String? text;

  /// The text's revision ([textRevision]), a write's `expectedRevision`;
  /// null when the file does not exist.
  final String? revision;

  final List<RecordProblem> problems;

  bool get exists => text != null;
}

/// A generated record class, as functions: read from the JSON form
/// (throwing an [AiomFormatException]), and checked.
class RecordCodec<T> {
  const RecordCodec(this.fromJson, this.validate);

  final T Function(Map<String, Object?> json) fromJson;
  final List<AiomIssue> Function(T record) validate;
}

/// How a record's file is read into its JSON form and changed: YAML, or a
/// Markdown header.
abstract class RecordFormat {
  const RecordFormat();

  /// The file's JSON form; throws a [RecordProblem] (`parse`,
  /// `typeMismatch`) when it has none.
  Object? parse(String text);

  /// [text] with [edits] applied.
  String edit(String text, List<YamlDocumentEdit> edits);

  /// The 1-based line of the field at [pointer], or null.
  int? lineOf(String text, String pointer);

  /// The YAML format: the document edit of `yaml_document_edit.dart`.
  static const RecordFormat yaml = _YamlFormat();

  /// A quest document's header: its DocSpec line and title.
  static const RecordFormat documentHeader = _DocumentHeaderFormat();

  /// A quest's short description.
  static const RecordFormat shortDescription = _ShortDescriptionFormat();
}

class _YamlFormat extends RecordFormat {
  const _YamlFormat();

  @override
  Object? parse(String text) {
    final Object? json;
    try {
      json = _plain(loadYamlNode(text));
    } on YamlException catch (e) {
      throw RecordProblem(
        '',
        'parse',
        e.message.split('\n').first,
        line: e.span == null ? null : e.span!.start.line + 1,
      );
    }
    if (json is! Map<String, Object?>) {
      throw const RecordProblem(
        '',
        'typeMismatch',
        'expected an object',
        line: 1,
      );
    }
    return json;
  }

  @override
  String edit(String text, List<YamlDocumentEdit> edits) =>
      editYamlDocument(text, edits);

  @override
  int? lineOf(String text, String pointer) {
    final YamlNode root;
    try {
      root = loadYamlNode(text);
    } on YamlException {
      return null;
    }
    YamlNode? node = root;
    int? at;
    try {
      for (final seg in pathOfPointer(pointer)) {
        if (node is YamlMap) {
          final hit = node.nodes.entries
              .where((e) => '${(e.key as YamlNode).value}' == '$seg')
              .firstOrNull;
          if (hit == null) break;
          at = (hit.key as YamlNode).span.start.line;
          node = hit.value;
        } else if (node is YamlList && seg is int && seg < node.nodes.length) {
          node = node.nodes[seg];
          at = node.span.start.line;
        } else {
          break;
        }
      }
    } on YamlDocumentEditException {
      return null;
    }
    return (at ?? root.span.start.line) + 1;
  }
}

class _DocumentHeaderFormat extends RecordFormat {
  const _DocumentHeaderFormat();

  @override
  Object? parse(String text) => parseDocumentHeader(text);

  @override
  String edit(String text, List<YamlDocumentEdit> edits) =>
      editDocumentHeader(text, edits);

  @override
  int? lineOf(String text, String pointer) =>
      documentHeaderLineOf(text, pointer);
}

class _ShortDescriptionFormat extends RecordFormat {
  const _ShortDescriptionFormat();

  @override
  Object? parse(String text) => parseShortDescription(text);

  @override
  String edit(String text, List<YamlDocumentEdit> edits) =>
      editShortDescription(text, edits);

  @override
  int? lineOf(String text, String pointer) =>
      shortDescriptionLineOf(text, pointer);
}

Object? _plain(Object? node) => switch (node) {
  final YamlMap m => <String, Object?>{
    for (final e in m.nodes.entries)
      '${(e.key as YamlNode).value}': _plain(e.value),
  },
  final YamlList l => [for (final v in l.nodes) _plain(v)],
  final YamlScalar s => s.value,
  _ => node,
};

/// The revision of [text]: the first 16 hex digits of its SHA-256, as the
/// TypeScript API's `textRevision`.
String textRevision(String text) =>
    sha256.convert(utf8.encode(text)).toString().substring(0, 16);

String? _readText(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
    return null;
  }
}

/// The record file at [path] read with [codec] in [format]; a missing or
/// malformed file is a problem, never a throw.
RecordRead<T> readRecordFile<T>(
  String path,
  RecordCodec<T> codec, {
  RecordFormat format = RecordFormat.yaml,
}) {
  final text = _readText(path);
  if (text == null) {
    return RecordRead(
      path,
      problems: [RecordProblem(path, 'missing', '$path does not exist')],
    );
  }
  return readRecordText(path, text, codec, format: format);
}

/// [text] (of the file [path]) read with [codec] in [format].
RecordRead<T> readRecordText<T>(
  String path,
  String text,
  RecordCodec<T> codec, {
  RecordFormat format = RecordFormat.yaml,
}) {
  final revision = textRevision(text);
  final Object? json;
  try {
    json = format.parse(text);
  } on RecordProblem catch (problem) {
    return RecordRead(
      path,
      text: text,
      revision: revision,
      problems: [
        RecordProblem(path, problem.code, problem.message, line: problem.line),
      ],
    );
  }
  T? record;
  final issues = <AiomIssue>[];
  try {
    record = codec.fromJson(json as Map<String, Object?>);
    issues.addAll(codec.validate(record as T));
  } on AiomFormatException catch (e) {
    issues.add(AiomIssue(e.code, e.path, e.message));
  }
  return RecordRead(
    path,
    record: issues.isEmpty ? record : null,
    json: json,
    text: text,
    revision: revision,
    problems: [
      for (final i in issues)
        RecordProblem(
          path,
          i.code,
          i.message,
          line: format.lineOf(text, i.path),
          pointer: i.path,
        ),
    ],
  );
}

/// What a record write did: its JSON form before and after, the file's text
/// before and after; or why it was refused.
class RecordWriteResult {
  const RecordWriteResult({
    required this.ok,
    required this.path,
    this.code,
    this.error,
    this.pointer,
    this.before,
    this.after,
    this.textBefore,
    this.textAfter,
    this.revision,
  });

  final bool ok;

  /// `changed` (the file changed since the revision the caller read),
  /// `locked`, `missing`, `exists`, `parse`, `path`, `invalid`, `check`.
  final String? code;
  final String? error;

  /// The JSON Pointer a refusal names (`path`, `invalid`).
  final String? pointer;
  final String path;
  final Object? before;
  final Object? after;

  /// The file's text before (null: it did not exist) and after; null when
  /// nothing was written.
  final String? textBefore;
  final String? textAfter;

  /// The revision of the file as it is now.
  final String? revision;

  /// Whether the write changed the file.
  bool get wrote => textAfter != null;
}

RecordWriteResult _refusal(
  String path,
  String code,
  String error, {
  Object? before,
  String? revision,
  String? pointer,
}) => RecordWriteResult(
  ok: false,
  path: path,
  code: code,
  error: error,
  before: before,
  revision: revision,
  pointer: pointer,
);

/// How a missing file is taken: refused, created, or required (`only`: it
/// must be new).
enum RecordCreate { never, allowed, only }

/// Applies [edits] to the record file [path] (read with [codec] in
/// [format]): the file's own text changed only where the edits reach, the
/// result checked with [codec], written atomically and read back. Nothing is
/// written when the edits change nothing. [expectedRevision]: the revision
/// the caller read; a file that changed since is refused (`changed`). With
/// [lockHost], all of it happens under the file's lock, the file read again
/// under it (a fresh lock held past [lockWait] refuses the write: `locked`).
RecordWriteResult editRecordFile<T>(
  String path,
  RecordCodec<T> codec,
  List<YamlDocumentEdit> edits, {
  RecordFormat format = RecordFormat.yaml,
  String? expectedRevision,
  RecordCreate create = RecordCreate.never,
  String? lockHost,
  Duration? lockWait,
}) {
  if (lockHost == null) {
    return _editNow(path, codec, edits, format, expectedRevision, create);
  }
  final real = realTargetOf(path);
  final void Function() release;
  try {
    release = acquireFileLock(real, host: lockHost, maxWait: lockWait);
  } on FileLockHeldException catch (e) {
    return _refusal(path, 'locked', '$e');
  }
  try {
    return _editNow(real, codec, edits, format, expectedRevision, create);
  } finally {
    release();
  }
}

RecordWriteResult _editNow<T>(
  String path,
  RecordCodec<T> codec,
  List<YamlDocumentEdit> edits,
  RecordFormat format,
  String? expectedRevision,
  RecordCreate create,
) {
  final text = _readText(path);
  if (text == null && create == RecordCreate.never) {
    return _refusal(path, 'missing', '$path does not exist');
  }
  if (text != null && create == RecordCreate.only) {
    return _refusal(
      path,
      'exists',
      '$path exists already',
      revision: textRevision(text),
    );
  }
  final revision = text == null ? null : textRevision(text);
  if (expectedRevision != null && expectedRevision != revision) {
    return _refusal(
      path,
      'changed',
      '$path changed since it was read; read it again',
      revision: revision,
    );
  }
  Object? before;
  if (text != null) {
    try {
      before = format.parse(text);
    } on RecordProblem catch (problem) {
      return _refusal(
        path,
        problem.code,
        '$path: ${problem.message}',
        revision: revision,
      );
    }
  }
  final String after;
  try {
    after = format.edit(text ?? '', edits);
  } on YamlDocumentEditException catch (e) {
    return _refusal(
      path,
      e.code,
      '$path: ${e.message}',
      before: before,
      revision: revision,
      pointer: e.pointer,
    );
  }
  final read = readRecordText(path, after, codec, format: format);
  if (read.problems.isNotEmpty) {
    final problem = read.problems.first;
    return _refusal(
      path,
      'invalid',
      '$path: ${problem.pointer.isEmpty ? '/' : problem.pointer}: '
          '${problem.message}',
      before: before,
      revision: revision,
      pointer: problem.pointer,
    );
  }
  if (after == text) {
    return RecordWriteResult(
      ok: true,
      path: path,
      before: before,
      after: before,
      revision: revision,
    );
  }
  writeFileAtomic(path, after);
  final back = _readText(path);
  if (back != after) {
    return _refusal(
      path,
      'check',
      '$path did not read back as written',
      before: before,
      revision: back == null ? null : textRevision(back),
    );
  }
  return RecordWriteResult(
    ok: true,
    path: path,
    before: before,
    after: read.json,
    textBefore: text,
    textAfter: after,
    revision: textRevision(after),
  );
}

/// Writes [text] to [path] atomically: a temporary file beside it renamed
/// over it (a link is written at its real path, so the rename replaces the
/// file, not the link).
void writeFileAtomic(String path, String text) {
  final real = realTargetOf(path);
  Directory(p.dirname(real)).createSync(recursive: true);
  final temp = p.join(
    p.dirname(real),
    '.${p.basename(real)}.$pid.${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  File(temp).writeAsStringSync(text, flush: true);
  try {
    File(temp).renameSync(real);
  } on FileSystemException {
    final t = File(temp);
    if (t.existsSync()) t.deleteSync();
    rethrow;
  }
}
