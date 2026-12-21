/// Writing the build files' JSON schemas from their Dart declarations.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'schema_node.dart';
import 'schemas/buildkit_master_schema.dart';
import 'schemas/buildkit_schema.dart';
import 'schemas/model_schema.dart';

/// The schemas written under `<config folder>/json-schema/buildkit/`: the
/// build files' (`buildkit_master.yaml`, `buildkit.yaml`, in this order) and
/// the model's JSON (`buildkit :model --json`).
final buildkitSchemaDocuments = [
  buildkitMasterSchema,
  buildkitSchema,
  buildkitModelSchema,
];

/// The folder of the build files' schemas below a Tom root's configuration
/// folder (`.tom`).
const buildkitSchemaFolder = 'json-schema/buildkit';

/// [document] as the text of its file: JSON, two-space indented, a final
/// newline.
String renderSchema(SchemaDocument document) =>
    '${const JsonEncoder.withIndent('  ').convert(document.toJson())}\n';

/// One schema file's state: whether it is current, and (written) whether it
/// was written.
class SchemaFileResult {
  const SchemaFileResult(
    this.path, {
    required this.current,
    this.written = false,
  });

  /// The file, absolute.
  final String path;

  /// Whether the file held the generated text before the run.
  final bool current;

  /// Whether the run wrote it.
  final bool written;
}

/// Writes every schema of [documents] into [folder] (created when missing),
/// or with [check] only says which are not current. A file already holding
/// the generated text is not written again.
List<SchemaFileResult> writeSchemaFiles(
  String folder, {
  bool check = false,
  List<SchemaDocument>? documents,
}) {
  final results = <SchemaFileResult>[];
  for (final document in documents ?? buildkitSchemaDocuments) {
    final file = File(p.join(folder, document.fileName));
    final text = renderSchema(document);
    final current = file.existsSync() && file.readAsStringSync() == text;
    if (!current && !check) {
      file
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);
    }
    results.add(
      SchemaFileResult(
        file.path,
        current: current,
        written: !current && !check,
      ),
    );
  }
  return results;
}
