/// Live parity of the release-model pass (`todo_release.dart`) with the
/// guard's `_ai/schemas/todo_release.py`: skipped unless
/// `TOM_AI_PARITY_OUT` names a file; then the findings of the engine on the
/// Tom root above the package (or `TOM_AI_PARITY_ROOT`) are written there as
/// JSON lines `{"kind","path","todoId","field","target"}`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_release.dart';

String? _tomRoot() {
  final given = Platform.environment['TOM_AI_PARITY_ROOT'];
  if (given != null && given.isNotEmpty) return given;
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
    'releases parity: the findings on the live corpus as JSON lines',
    () {
      final root = _tomRoot()!;
      final projects = listedProjectsOf(root);
      // The project listing itself, sorted, one per line (optional).
      final listing = Platform.environment['TOM_AI_PARITY_LISTING'];
      if (listing != null && listing.isNotEmpty) {
        File(
          listing,
        ).writeAsStringSync('${(projects.toList()..sort()).join('\n')}\n');
      }
      final found = checkReleases(
        corpusOnDisk(root),
        p.join(root, '_ai'),
        projects: projects,
      );
      File(out!).writeAsStringSync(
        found
            .map(
              (f) =>
                  '${jsonEncode({'kind': f.kind, 'path': f.path, 'todoId': f.todoId, 'field': f.field, 'target': f.target})}\n',
            )
            .join(),
      );
    },
    skip: out == null || out.isEmpty ? 'TOM_AI_PARITY_OUT not set' : false,
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
