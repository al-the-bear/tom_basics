/// Pass 1 of the guard, SHAPE: every todo file against
/// `_ai/schemas/yaml/todo.schema.json` (ported from
/// `_ai/schemas/todo_validation.py` and `check_shape` /
/// `shared_classification` of `validate_todo_corpus.py`).
///
/// There is one validation engine: the guard's reporting and enforcement
/// entry points both import it, because the copy nobody runs day-to-day is
/// the one that drifts. This is its Dart counterpart and has to give the
/// same verdicts, the same per-file error counts and the same labels.
///
/// **The evaluator** is the package's JSON Schema validator
/// ([JsonSchemaValidator], `lib/json_schema.dart`) in Draft 7 with
/// python-jsonschema's semantics: errors of an applicator are yielded where
/// they occur, `$ref` hides its siblings, as Draft 7 says.
/// `package:json_schema`'s validator folds every error under `if` / `then`
/// / `else`, `allOf`, `anyOf` and `oneOf` into one wrapper error; the
/// schema's `todos.items` is itself an `if` / `then` / `else`, so no label
/// and no count could match with it. The tests cross-check the verdicts
/// against `package:json_schema`.
///
/// **Dates.** The schema's `format: date` is enforced, and only it: the
/// guard passed a checker for `date` alone ([isIsoDate]), because
/// jsonschema checks no format unasked and 345 timestamps once went through
/// unchecked; `uri` stays unchecked as there.
///
/// **Labels** ([classifyShapeError]) are read from the keyword that fired,
/// not from English prose: the guard digs keys out of jsonschema's
/// messages, which have been reworded across 4.x. The messages themselves
/// are reproduced in python-jsonschema's wording ([pyRepr]) because a
/// violation no label covers is labelled by the first 60 characters of its
/// message, which is the signal that something upstream moved.
///
/// **Regexes** are Python's: `pattern` is a `re.search` with Python's `$`
/// (also before a final newline), `.`, `\d`, `\s` and `\w`
/// ([pythonRegExp]).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../../config/checks_config.dart' show CheckSeverity;
import '../../../json_schema/json_schema_validator.dart';
import '../../../json_schema/python_semantics.dart';
import '../../rule.dart';
import 'corpus.dart';

export '../../../json_schema/python_semantics.dart'
    show pyRepr, pyStr, pythonRegExp, pyWhitespaceClass;
export '../../../json_schema/json_schema_validator.dart' show JsonSchemaError;

// --- format: date -----------------------------------------------------------

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}(?=\n?$)');

/// The schema's `format: date`: exactly `YYYY-MM-DD`, and a real day.
///
/// The workspace's own check rather than a library's, because the built-in
/// ones have widened between releases (Python 3.11's `date.fromisoformat`
/// takes `20261020` and week dates). Non-strings are left to `type`, which
/// reports them on its own. Python's `$` also matches before a final
/// newline, so `2026-10-20\n` passes as it does there.
bool isIsoDate(Object? value) {
  if (value is! String) return true;
  if (!_isoDate.hasMatch(value)) return false;
  final y = int.parse(value.substring(0, 4));
  final m = int.parse(value.substring(5, 7));
  final d = int.parse(value.substring(8, 10));
  if (y < 1 || m < 1 || m > 12 || d < 1) return false;
  return d <= DateTime.utc(y, m + 1, 0).day;
}

// --- the evaluator ----------------------------------------------------------

/// The todo schema, evaluated as python-jsonschema's `Draft7Validator` with
/// the guard's `date` format checker evaluates it.
class TodoSchemaValidator {
  TodoSchemaValidator(this.schema)
    : _validator = JsonSchemaValidator(
        schema,
        dialect: JsonSchemaDialect.draft7,
        formats: const {'date': isIsoDate},
      );

  /// [path], a JSON schema file.
  factory TodoSchemaValidator.fromFile(String path) =>
      TodoSchemaValidator(jsonDecode(File(path).readAsStringSync()) as Object?);

  /// The root schema.
  final Object? schema;

  final JsonSchemaValidator _validator;

  /// Every violation of [instance], in the order python-jsonschema yields
  /// them.
  List<JsonSchemaError> iterErrors(Object? instance) =>
      _validator.errors(instance);

  /// Whether [instance] has no violation.
  bool isValid(Object? instance) => _validator.isValid(instance);
}

// --- labels -----------------------------------------------------------------

final _quoted = RegExp("'([^']+)'");

/// Every single-quoted run in a message, in order (the guard's
/// `quoted_keys`, kept for messages that only carry prose).
List<String> quotedKeys(String message) => [
  for (final m in _quoted.allMatches(message)) m.group(1)!,
];

String _first60(String s) => String.fromCharCodes(s.runes.take(60));

/// Labels a violation by the key it concerns (`classify` of the guard), one
/// label per key: `extra:<key>` for each key `additionalProperties`
/// refuses, `missing:<key>`, and `pattern:` / `enum:` / `type:` /
/// `format:<field>` with the last segment of the instance path (`?` at the
/// root). Anything else, and a recognised keyword whose key cannot be named,
/// is labelled by the first 60 characters of its message: ugly on purpose,
/// it is the signal that something moved.
///
/// Read from the keyword, where the guard reads jsonschema's prose; the one
/// case the prose decides differently is kept: an `additionalProperties`
/// beside `patternProperties` says "does not match any of the regexes" and
/// is labelled `pattern:`.
List<String> classifyShapeError(JsonSchemaError e) {
  final field = e.path.isEmpty ? '?' : '${e.path.last}';
  if (e.keyword == 'additionalProperties' && e.againstPatterns) {
    return ['pattern:$field'];
  }
  if (e.keyword == 'additionalProperties' && e.keys.isNotEmpty) {
    return [for (final key in e.keys) 'extra:$key'];
  }
  if (e.keyword == 'required' && e.keys.isNotEmpty) {
    return ['missing:${e.keys.first}'];
  }
  switch (e.keyword) {
    case 'pattern':
      return ['pattern:$field'];
    case 'enum':
      return ['enum:$field'];
    case 'type':
      return ['type:$field'];
    case 'format':
      return ['format:$field'];
  }
  return [_first60(e.message)];
}

/// The per-label counts of [data]'s violations (`reason_histogram`).
Map<String, int> reasonHistogram(TodoSchemaValidator validator, Object? data) {
  final c = <String, int>{};
  for (final e in validator.iterErrors(data)) {
    for (final label in classifyShapeError(e)) {
      c[label] = (c[label] ?? 0) + 1;
    }
  }
  return c;
}

/// The classifications a schema constraint produces; `parse-error` and the
/// raw-message fallback are nothing a schema edit causes.
const schemaClasses = {'missing', 'extra', 'enum', 'pattern', 'type'};

/// The one line that connects a corpus failure to a schema edit, or null.
///
/// When every finding carries the same classification, the likeliest cause
/// is one rule rather than many files (a key made required, an enum
/// narrowed). The engine reads no git, so it names the possibility and
/// leaves the connection to the reader. One finding is a file with a
/// mistake in it, not a pattern: at least two.
String? sharedClassification(Map<String, int> reasons) {
  if (reasons.length != 1) return null;
  final MapEntry(key: reason, value: n) = reasons.entries.single;
  if (n < 2 || !schemaClasses.contains(reason.split(':').first)) return null;
  return 'all $n findings are `$reason`; '
      'if you just edited the schema, that is where to look';
}

// --- the pass ---------------------------------------------------------------

/// What pass 1 found: per failing file its violations as `check_shape`
/// lists them (a parse failure as one `PARSE: ...`), the label histogram,
/// and one finding per label.
class ShapeResult {
  ShapeResult(this.perFile, this.reasons, this.findings);

  final Map<String, List<String>> perFile;
  final Map<String, int> reasons;
  final List<AiFinding> findings;

  /// [sharedClassification] of [reasons].
  String? get hint => sharedClassification(reasons);
}

/// The 1-based line of the YAML error in [text], or null.
int? _parseErrorLine(String? text) {
  if (text == null) return null;
  try {
    loadYamlNode(text);
  } on YamlException catch (e) {
    final span = e.span;
    return span == null ? null : span.start.line + 1;
  }
  return null;
}

String? _todoIdAt(Object? data, List<Object> path) {
  if (path.length < 2 || path[0] != 'todos' || path[1] is! int) return null;
  final todos = data is Map ? data['todos'] : null;
  if (todos is! List) return null;
  final todo = todos[path[1] as int];
  final id = todo is Map ? todo['id'] : null;
  return id == null ? null : pyStr(id);
}

/// Pass 1 over [corpus]: every file against [validator].
///
/// A file that does not parse is one `parse-error` finding (torn
/// mid-write, not UTF-8, not YAML, or a key written twice), with the line
/// of the YAML error. A violation is one finding per label (an
/// `additionalProperties` naming three keys is one violation, three
/// findings): kind the label, field the instance path, todo the id of the
/// todo it lies in.
ShapeResult checkShape(AiCorpus corpus, TodoSchemaValidator validator) {
  final perFile = <String, List<String>>{};
  final reasons = <String, int>{};
  final findings = <AiFinding>[];
  for (final rel in corpus.files) {
    final parse = corpus.parseErrors[rel];
    if (parse != null) {
      perFile[rel] = ['PARSE: $parse'];
      reasons['parse-error'] = (reasons['parse-error'] ?? 0) + 1;
      final line = _parseErrorLine(corpus.texts[rel]);
      findings.add(
        AiFinding(
          'parse-error',
          rel,
          detail: line == null ? '$parse' : '$parse (line $line)',
          line: line,
        ),
      );
      continue;
    }
    final data = corpus.data[rel];
    final errs = <String>[];
    for (final e in validator.iterErrors(data)) {
      errs.add(e.formatted);
      for (final label in classifyShapeError(e)) {
        reasons[label] = (reasons[label] ?? 0) + 1;
        findings.add(
          AiFinding(
            label,
            rel,
            todoId: _todoIdAt(data, e.path),
            field: e.location.isEmpty ? null : e.location,
            detail: e.message,
          ),
        );
      }
    }
    if (errs.isNotEmpty) perFile[rel] = errs;
  }
  return ShapeResult(perFile, reasons, findings);
}

/// Where the schema lives in the `_ai` repository [aiDir].
String todoSchemaPath(String aiDir) =>
    p.join(aiDir, 'schemas', 'yaml', 'todo.schema.json');

/// `ai.shape`: every todo file of the Tom root parses and fits the todo
/// schema (pass 1). Errors: the guard blocks on every one.
class AiShapeRule extends CheckRule {
  const AiShapeRule();

  @override
  String get id => 'ai.shape';

  @override
  int get version => 1;

  @override
  String get title => 'Every todo file parses and fits the todo schema';

  @override
  String get rationale =>
      'the schema is the shape every todo reader relies on; a file that '
      'fails it, or does not parse, breaks the next reader '
      '(_ai/schemas/todo_validation.py, validate_todo_corpus.py pass 1)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// The corpus is every todo file under the Tom root, not only `_ai`'s.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.error;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final tomRoot = context.snapshot.tomRoot;
    final schemaFile = todoSchemaPath(
      p.joinAll([tomRoot, ...context.scope.path.split('/')]),
    );
    if (!File(schemaFile).existsSync()) {
      throw RuleCannotRun('no todo schema at $schemaFile');
    }
    final validator = TodoSchemaValidator.fromFile(schemaFile);
    final result = checkShape(corpusOnDisk(tomRoot), validator);
    return [for (final f in result.findings) f.toRuleFinding(id)];
  }
}
