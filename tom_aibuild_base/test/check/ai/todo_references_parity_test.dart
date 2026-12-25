/// Live parity runner for `ai.references` and `ai.dispatch` (the ports of
/// `_ai/schemas/todo_references.py` and `todo_dispatch.py`): skipped unless
/// `TOM_AI_PARITY_OUT` is set.
///
/// Then it runs the engine named by `TOM_AI_PARITY_PASS` (`references`, the
/// default, or `dispatch`) on the Tom root (`TOM_AI_PARITY_ROOT`, else the
/// first folder above the working directory holding `.tom/tom_root.yaml`)
/// and writes every finding, the tolerated ones included, as a JSON line
/// (`{"kind","path","todoId","field","target"}`) to `TOM_AI_PARITY_OUT`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_dispatch.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_references.dart';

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
  final pass = Platform.environment['TOM_AI_PARITY_PASS'] ?? 'references';
  test(
    'ai.$pass live parity output',
    () {
      final root = _tomRoot();
      final findings = pass == 'dispatch'
          ? checkDispatchOnDisk(root)
          : checkReferencesOnDisk(root);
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
    },
    skip: out == null || out.isEmpty ? 'TOM_AI_PARITY_OUT not set' : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
