/// Live parity of part A (passes 1 shape, 5 scope, 8 ownership, 9
/// blocking) with the Python guard: skipped unless `TOM_AI_PARITY_OUT` is
/// set; then the findings of the four engines on the Tom root
/// (`TOM_AI_PARITY_ROOT`, default the root above this package) go to that
/// file as JSON lines `{"pass","kind","path","todoId","field","target"}`
/// (shape lines add `message`), the counts to `<out>.summary.jsonl`.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_blocking.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_ownership.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_scope.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_shape.dart';

String _tomRoot() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) throw StateError('no Tom root above ${Directory.current}');
    dir = up;
  }
}

void main() {
  final outPath = Platform.environment['TOM_AI_PARITY_OUT'];
  test(
    'part A parity: findings of shape, scope, ownership, blocking',
    () {
      final root = Platform.environment['TOM_AI_PARITY_ROOT'] ?? _tomRoot();
      final corpus = AiCorpus.onDisk(root);
      final lines = <String>[];
      final summary = <String>[];
      void line(String pass, AiFinding f, [String? message]) => lines.add(
        jsonEncode({
          'pass': pass,
          'kind': f.kind,
          'path': f.path,
          'todoId': f.todoId,
          'field': f.field,
          'target': f.target,
          'message': ?message,
        }),
      );

      final validator = TodoSchemaValidator.fromFile(
        todoSchemaPath(p.join(_tomRoot(), '_ai')),
      );
      final shape = checkShape(corpus, validator);
      for (final f in shape.findings) {
        final message = f.kind == 'parse-error'
            ? null
            : '${f.field ?? ''}: ${f.detail}';
        line('shape', f, message);
      }
      summary.add(
        jsonEncode({
          'pass': 'shape',
          'summary': {
            'files': corpus.files.length,
            'failing': shape.perFile.length,
            'errors': {
              for (final e in shape.perFile.entries) e.key: e.value.length,
            },
            'reasons': shape.reasons,
          },
        }),
      );
      for (final f in checkScope(corpus)) {
        line('scope', f);
      }
      final measured = measureOwnership(corpus.files, root);
      for (final f in measured.findings) {
        line('ownership', f);
      }
      summary.add(
        jsonEncode({
          'pass': 'ownership',
          'summary': {
            'state': measured.state,
            'outside': measured.outside.length,
          },
        }),
      );
      final blocking = checkBlocking(corpus);
      for (final f in blocking.findings) {
        line('blocking', f);
      }
      summary.add(
        jsonEncode({
          'pass': 'blocking',
          'summary': {'unmigrated': blocking.unmigrated},
        }),
      );
      File(outPath!).writeAsStringSync('${lines.join('\n')}\n');
      File(
        '$outPath.summary.jsonl',
      ).writeAsStringSync('${summary.join('\n')}\n');
    },
    skip: outPath == null ? 'set TOM_AI_PARITY_OUT to run' : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
