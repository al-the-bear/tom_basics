/// Parity runner for `ai.commit-scope` (not a check of its own): there is
/// no live corpus for a commit scope, so the engine runs over a set of
/// staged-path cases (`TOM_AI_PARITY_CASES`, written by the Python side's
/// script) and writes its findings as JSON lines to `TOM_AI_PARITY_OUT`.
/// Skipped unless both are set.
library;

import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/commit_scope.dart';

void main() {
  final env = Platform.environment;
  final casesFile = env['TOM_AI_PARITY_CASES'];
  final outFile = env['TOM_AI_PARITY_OUT'];
  test(
    'commit scope parity: findings over the staged-path cases',
    () {
      final cases =
          jsonDecode(File(casesFile!).readAsStringSync())
              as Map<String, Object?>;
      final lines = <String>[];
      void emit(String id, dynamic f) => lines.add(
        jsonEncode({
          'case': id,
          'kind': f.kind,
          'path': f.path,
          'todoId': f.todoId,
          'field': f.field,
          'target': f.target,
          'detail': f.detail,
        }),
      );
      for (final c in (cases['scope'] as List).cast<Map<String, Object?>>()) {
        final staged = (c['staged'] as List).cast<String>();
        final e = (c['env'] as Map?)?.cast<String, String>();
        final fs = e == null
            ? checkScope(staged, allowWide: false)
            : checkScope(staged, environment: e);
        for (final f in fs) {
          emit(c['id'] as String, f);
        }
      }
      for (final c in (cases['orphan'] as List).cast<Map<String, Object?>>()) {
        final sources = (c['sources'] as Map).cast<String, String>();
        final disk = (c['onDisk'] as List).cast<String>().toSet();
        final fs = checkUntrackedImports(
          (c['staged'] as List).cast<String>(),
          (c['known'] as List).cast<String>().toSet(),
          (q) => sources[q],
          disk.contains,
        );
        for (final f in fs) {
          emit(c['id'] as String, f);
        }
      }
      File(
        outFile!,
      ).writeAsStringSync(lines.isEmpty ? '' : '${lines.join('\n')}\n');
    },
    skip: casesFile == null || outFile == null
        ? 'TOM_AI_PARITY_CASES and TOM_AI_PARITY_OUT not set'
        : false,
  );
}
