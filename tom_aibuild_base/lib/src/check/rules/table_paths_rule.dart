/// `docs.table-paths` (workspace): every path a configured table column
/// names exists. A table is the map a reader follows to a source; the
/// agent container's tool table named `_build` (a test fixture's folder) as
/// the source of five tools, and a project removed months before, and
/// whoever followed those rows failed at the first step. Ported from the
/// agent container's `_bin/check_tool_paths.py` as configuration.
///
/// `tables`: each `{document, column, base?, heading? | marker?, none?}` —
/// the document relative to the workspace folder; the column 1-based;
/// `base` the folder the paths are relative to (relative to the workspace
/// folder, default the document's folder); the table the first under the heading holding
/// `heading`, between `<!-- marker -->` and `<!-- /marker -->`, else the
/// document's first; `none` the cells that say "no path" (default `—`,
/// `-` and empty: a tool with no source in the workspace).
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'api_names_rule.dart' show tableColumn;

/// `docs.table-paths`.
class TablePathsRule extends CheckRule {
  const TablePathsRule();

  @override
  String get id => 'docs.table-paths';

  @override
  int get version => 1;

  @override
  String get title => 'The paths a document\'s table names exist';

  @override
  String get rationale =>
      'a table that maps tools or modules to their folders is followed by '
      'readers; a row naming a folder that is not there fails at the first '
      'step (_bin/check_tool_paths.py)';

  @override
  /// A workspace rule: a setting of `buildkit_master.yaml` reaches every
  /// repository below it, while a table belongs to one document.
  @override
  RuleRunClass get runClass => RuleRunClass.workspace;

  /// It looks up paths anywhere below `base`: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'tables',
      defaultValue: <Object?>[],
      description:
          'Each `{document, column, base?, heading? | marker?, none?}`, '
          'paths relative to the workspace folder.',
      levels: {ConfigOrigin.workspace},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final repo = s.absolute(context.scope.path);
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final out = <RuleFinding>[];
    for (final t in (context.parameters['tables'] as List?) ?? const []) {
      if (t is! Map || t['document'] is! String) continue;
      final docRel = t['document'] as String;
      final doc = '$prefix$docRel';
      final text = s.text(doc);
      final column = text == null
          ? null
          : tableColumn(
              text,
              marker: t['marker'] as String?,
              heading: t['heading'] as String?,
              column: (t['column'] as int?) ?? 1,
            );
      if (column == null) {
        out.add(
          RuleFinding(
            'docs.table-paths.no-table',
            text == null
                ? 'the configured document $docRel does not exist'
                : 'the configured table of $docRel '
                      '(${t['marker'] ?? t['heading'] ?? 'its first'}) is not '
                      'there',
            file: text == null ? null : doc,
            evidence: docRel,
          ),
        );
        continue;
      }
      final base = t['base'] is String
          ? p.join(repo, t['base'] as String)
          : p.dirname(p.join(repo, docRel));
      final none = t['none'] is List
          ? {for (final n in t['none'] as List) '$n'}
          : const {'—', '-', ''};
      for (final (line, cell) in column) {
        final path = cell.trim();
        if (none.contains(path)) continue;
        final abs = p.normalize(p.join(base, path));
        if (FileSystemEntity.typeSync(abs) != FileSystemEntityType.notFound) {
          continue;
        }
        out.add(
          RuleFinding(
            'docs.table-paths.missing',
            'the row names `$path`, which does not exist under '
                '${p.relative(base, from: repo)}: fix the row, or, when the '
                'entry has no source here, write `—` and say so in the row',
            file: doc,
            line: line,
            evidence: path,
          ),
        );
      }
    }
    return out;
  }
}
