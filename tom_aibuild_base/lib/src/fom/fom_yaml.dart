/// Reading a FOM file's YAML into a record of the generated FOM classes.
library;

import 'package:tom_aiom_dart/tom_aiom_dart.dart'
    show AiomFormatException, AiomIssue;
import 'package:yaml/yaml.dart';

/// [yaml] (a value `package:yaml` read) as plain JSON values: maps with
/// string keys (in their order), lists, strings, numbers, booleans, null.
Object? fomPlain(Object? yaml) => switch (yaml) {
  final YamlMap m => <String, Object?>{
    for (final e in m.entries) '${e.key}': fomPlain(e.value),
  },
  final YamlList l => [for (final v in l) fomPlain(v)],
  final YamlScalar s => s.value,
  _ => yaml,
};

/// [json] read with the generated [fromJson] and checked with its
/// [validate]: a refusal or a broken rule throws a [FormatException]
/// `<label>: <code> at "<pointer>": <message>`.
T readFomRecord<T>(
  Map<String, Object?> json,
  T Function(Map<String, Object?> json, [String path]) fromJson,
  List<AiomIssue> Function(T record) validate,
  String label,
) {
  final T record;
  try {
    record = fromJson(json);
  } on AiomFormatException catch (e) {
    throw FormatException(_message(label, e.code, e.path, e.message));
  }
  final issues = validate(record);
  if (issues.isNotEmpty) {
    final i = issues.first;
    throw FormatException(_message(label, i.code, i.path, i.message));
  }
  return record;
}

String _message(String label, String code, String pointer, String message) =>
    '$label: $code at "$pointer"${message.isEmpty ? '' : ': $message'}';
