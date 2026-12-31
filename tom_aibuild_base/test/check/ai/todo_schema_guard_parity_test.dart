/// Parity runner of the commit guard (not a test of its own): skipped unless
/// `TOM_AI_PARITY_OUT` names the JSON-lines file to write and
/// `TOM_AI_PARITY_SCENARIOS` a TSV of scenarios (`name<TAB>index file`)
/// staged in a scratch clone of `_ai` at `TOM_AI_PARITY_AI`. Per scenario it
/// writes the guard's verdict and its findings, plus the commit scope's
/// (`ai.commit-scope`), which the Python guard reports in the same run.
///
/// Test IDs: AIBBAS-TGDP-1.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/commit_scope.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_schema_guard.dart';

void main() {
  final out = Platform.environment['TOM_AI_PARITY_OUT'];
  final scenarios = Platform.environment['TOM_AI_PARITY_SCENARIOS'];
  final ai = Platform.environment['TOM_AI_PARITY_AI'];
  test(
    'AIBBAS-TGDP-1: the guard on each staged scenario, as JSON lines',
    () async {
      final root = p.dirname(ai!);
      final disk = AiCorpus.onDisk(root);
      final sink = File(out!).openWrite();
      for (final line in File(scenarios!).readAsLinesSync()) {
        if (line.isEmpty) continue;
        final [name, index, ...] = line.split('\t');
        final env = {...Platform.environment, 'GIT_INDEX_FILE': index}
          ..remove('TOM_AI_WIDE_COMMIT');
        final watch = Stopwatch()..start();
        final v = await runGuard(
          aiDir: ai,
          tomRoot: root,
          cwd: ai,
          environment: env,
          disk: disk,
        );
        final ms = watch.elapsedMilliseconds;
        final staged = await readStagedPaths(ai, environment: env);
        final scope = checkScope(staged, environment: env);
        final rows = [
          for (final f in [...scope, ...v.blocking, ...v.disk])
            {
              'kind': scope.contains(f) ? 'commit-scope' : f.kind,
              'path': f.path,
              'todoId': f.todoId,
              'field': f.field,
              'target': f.target,
            },
          if (v.advisory.isNotEmpty)
            {'kind': 'advisory', 'path': null, 'lines': v.advisory},
        ];
        sink.writeln(
          jsonEncode({
            'scenario': name,
            'exit': v.refused || scope.isNotEmpty ? 1 : 0,
            'ms': ms,
            'rows': rows,
          }),
        );
      }
      await sink.close();
    },
    skip: out == null || scenarios == null || ai == null
        ? 'set TOM_AI_PARITY_OUT, TOM_AI_PARITY_SCENARIOS and TOM_AI_PARITY_AI'
        : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
