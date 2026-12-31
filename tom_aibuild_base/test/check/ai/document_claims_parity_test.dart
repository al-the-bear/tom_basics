/// Live parity of passes 4, 6, 10 and 11 (`ai.quotations`, `ai.artefacts`,
/// `ai.layout`, `ai.quest-records`) with the Python guard: skipped unless
/// `TOM_AI_PARITY_OUT` names a file, which then receives the findings on the
/// Tom root above this package as JSON lines
/// (`{rule, kind, path, todoId, field, target, detail}`; `detail` only for
/// the layout and quest records, whose findings carry no subject).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_layout.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/document_claims.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/quest_records.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_artefacts.dart';

String? _tomRoot() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

void main() {
  final out = Platform.environment['TOM_AI_PARITY_OUT'];
  test(
    'part D findings on the live corpus',
    () {
      final root = _tomRoot()!;
      final lines = <String>[];
      void add(String rule, AiFinding f, {bool detail = false}) {
        String? orNull(String? s) => s == null || s.isEmpty ? null : s;
        lines.add(
          jsonEncode({
            'rule': rule,
            'kind': f.kind,
            'path': f.path,
            'todoId': orNull(f.todoId),
            'field': orNull(f.field),
            'target': orNull(f.target),
            'detail': detail ? f.detail : null,
          }),
        );
      }

      final docs = <String, String>{};
      for (final rel in documentsOnDisk(root)) {
        docs[rel] = utf8.decode(
          File(p.join(root, rel)).readAsBytesSync(),
          allowMalformed: true,
        );
      }
      final roots = [
        for (final r in codeRootsOnDisk(root))
          r.isEmpty ? root : p.join(root, r),
      ];
      final q = checkQuotations(docs, roots);
      stderr.writeln(
        'quotations: ${docs.length} documents, ${q.attributed} attributed, '
        '${q.compared} compared, ${q.findings.length} findings',
      );
      for (final f in q.findings) {
        add('ai.quotations', f);
      }
      for (final f in checkArtefacts(corpusOnDisk(root).data, roots)) {
        add('ai.artefacts', f);
      }
      stderr.writeln(artefactsGround(roots).join('\n'));
      final ai = p.join(root, '_ai');
      final tracked = trackedPaths(ai);
      final exceptions = readLayoutExceptions(
        File(p.join(ai, 'schemas', layoutExceptionsFile)).readAsStringSync(),
      );
      stderr.writeln(
        'layout: ${tracked.length} tracked, ${exceptions.length} exceptions',
      );
      for (final f in layoutFindings('_ai', tracked, exceptions)) {
        add('ai.layout', f, detail: f.kind == 'stray');
      }
      for (final f in questRecordFindings(root, '_ai')) {
        add('ai.quest-records', f, detail: true);
      }
      File(out!).writeAsStringSync(lines.map((l) => '$l\n').join());
      stderr.writeln('${lines.length} findings');
    },
    skip: out == null ? 'set TOM_AI_PARITY_OUT to run' : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
