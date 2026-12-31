/// Live parity runner for `ai.claims` (part of the port of
/// `_ai/schemas/todo_claims.py`): skipped unless `TOM_AI_PARITY_OUT` is set.
///
/// Then it reads the corpus under the Tom root (`TOM_AI_PARITY_ROOT`, else
/// the first folder above the working directory holding
/// `.tom/tom_root.yaml`), writes every finding as a JSON line
/// (`{"kind","path","todoId","field","target"}`) to `TOM_AI_PARITY_OUT`, and,
/// when `TOM_AI_PARITY_REPAIRS` is set, the repair of every parsed file as
/// one JSON object `{path: {"text", "notes"}}` there.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_claims.dart';

String _tomRoot() {
  final given = Platform.environment['TOM_AI_PARITY_ROOT'];
  if (given != null && given.isNotEmpty) return given;
  var dir = Directory.current.absolute;
  while (true) {
    if (File(p.join(dir.path, '.tom', 'tom_root.yaml')).existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('no Tom root above ${Directory.current.path}');
    }
    dir = parent;
  }
}

void main() {
  final out = Platform.environment['TOM_AI_PARITY_OUT'];
  test('ai.claims live parity output', () {
    final corpus = AiCorpus.onDisk(_tomRoot());
    final findings = checkClaims(corpus);
    final sink = StringBuffer();
    for (final f in findings) {
      sink.writeln(
        jsonEncode({
          'kind': f.kind,
          'path': f.path,
          'todoId': f.todoId,
          'field': f.field,
          'target': f.target,
        }),
      );
    }
    File(out!).writeAsStringSync(sink.toString());

    final repairsOut = Platform.environment['TOM_AI_PARITY_REPAIRS'];
    if (repairsOut != null && repairsOut.isNotEmpty) {
      final repairs = <String, Object?>{};
      for (final path in corpus.data.keys.toList()..sort()) {
        final text = corpus.texts[path];
        if (text == null) continue;
        final (fixed, notes) = repairHeader(text, corpus.data[path]);
        repairs[path] = {'text': fixed, 'notes': notes};
      }
      File(repairsOut).writeAsStringSync(jsonEncode(repairs));
    }
    final headed = corpus.data.keys
        .where((k) => corpus.texts[k]?.contains(claimsMarker) ?? false)
        .length;
    // ignore: avoid_print
    print(
      'claims: ${corpus.data.length} files read   $headed with an ACTIVE '
      'SET header   failing: ${claimsBlocking(findings).length}',
    );
    // ignore: avoid_print
    print(summarizeClaims(findings));
  }, skip: out == null || out.isEmpty ? 'TOM_AI_PARITY_OUT is not set' : false);
}
