/// The marker rules (DP-part-inventory-10 (a)): `docs.figures` (rule class
/// R-FIG) — a count or total a document binds to a query matches it;
/// `docs.index` (R-IDX) — an index, ledger or catalogue a document binds to
/// a query lists every item of it and nothing else. The marker forms and the
/// query language are in `doc_queries.dart`; the document carries its own
/// check, so the rules apply wherever a marker stands.
library;

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'doc_queries.dart';
import 'link_rules.dart' show defaultLinkExcludes, trackedMarkdown;

/// The documents of a repository scope that carry a marker of [kind], with
/// their text, minus the [context]'s `exclude` globs.
Iterable<(String, String)> _markedDocuments(
  RuleContext context,
  String kind,
) sync* {
  final s = context.snapshot;
  final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
  final excludes = [
    for (final g
        in (context.parameters['exclude'] as List?) ?? defaultLinkExcludes)
      Glob('$g', context: p.posix),
  ];
  for (final doc in trackedMarkdown(s)) {
    final within = doc.substring(prefix.length);
    if (excludes.any((g) => g.matches(within))) continue;
    final text = s.text(doc);
    if (text == null || !text.contains('<!-- $kind')) continue;
    yield (doc, text);
  }
}

QueryBase _base(RuleContext context, String doc) => QueryBase(
  tomRoot: context.snapshot.tomRoot,
  documentDir: p.dirname(context.snapshot.absolute(doc)),
  repositoryDir: context.snapshot.absolute(context.scope.path),
);

const _excludeParameter = RuleParameter(
  'exclude',
  defaultValue: defaultLinkExcludes,
  description:
      'Globs (relative to the repository) of documents not judged: test '
      'fixtures.',
  levels: {
    ConfigOrigin.workspace,
    ConfigOrigin.repository,
    ConfigOrigin.project,
  },
);

/// The number a figure states: the first integer right after its marker,
/// bold or not (`1,234` read as 1234); null when none follows.
int? statedFigure(String after) {
  final m = RegExp(r'^\s*(?:\*\*|__)?\s*(\d[\d,]*)\b').firstMatch(after);
  return m == null ? null : int.parse(m.group(1)!.replaceAll(',', ''));
}

/// The base of both marker rules: repository scope, tracked Markdown, never
/// cached (a query reads beyond the documents).
abstract class _MarkerRule extends CheckRule {
  const _MarkerRule();

  @override
  int get version => 1;

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(
    repositoryKinds: {'code', 'ai', 'workspace'},
    fileGlobs: ['**.md'],
  );

  /// A query reads files the documents name, anywhere: never cached.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**.md'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [_excludeParameter];
}

/// `docs.figures`.
class DocsFiguresRule extends _MarkerRule {
  const DocsFiguresRule();

  @override
  String get id => 'docs.figures';

  @override
  String get title => 'A figure bound to a query matches it';

  @override
  String get rationale =>
      'workspace_tooling DP-part-inventory-10 (a), rule class R-FIG: a count, '
      'total or table in a document bound by a marker to a query over the '
      'code, the tests, a folder or the todos must match it';

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final out = <RuleFinding>[];
    for (final (doc, text) in _markedDocuments(context, 'figure')) {
      final markers = [
        for (final m in docMarkers(text))
          if (m.kind == 'figure') m,
      ];
      final named = <String, int>{};
      final values = <DocMarker, int>{};
      final base = _base(context, doc);
      // Queries first, then the sums of named figures.
      for (final m in [
        ...markers.where((m) => !m.query.startsWith('sum ')),
        ...markers.where((m) => m.query.startsWith('sum ')),
      ]) {
        try {
          final int value;
          if (m.query.startsWith('sum ')) {
            var sum = 0;
            for (final n in m.query.substring(4).trim().split(RegExp(r'\s+'))) {
              final v = named[n];
              if (v == null) {
                throw QueryException('`${m.query}`: no figure named `$n`');
              }
              sum += v;
            }
            value = sum;
          } else {
            value = runQuery(m.query, base).length;
          }
          values[m] = value;
          if (m.options['name'] case final n?) named[n] = value;
        } on QueryException catch (e) {
          out.add(
            RuleFinding(
              'docs.figures.query',
              'the figure\'s query cannot be run: $e',
              file: doc,
              line: m.line,
              evidence: m.query,
            ),
          );
        }
      }
      for (final m in markers) {
        final value = values[m];
        if (value == null) continue;
        final stated = statedFigure(m.after);
        if (stated == null) {
          out.add(
            RuleFinding(
              'docs.figures.unreadable',
              'no number follows the figure marker (the query counts $value)',
              file: doc,
              line: m.line,
              evidence: m.query,
            ),
          );
        } else if (stated != value) {
          out.add(
            RuleFinding(
              'docs.figures.mismatch',
              'the document says $stated, `${m.query}` counts $value',
              file: doc,
              line: m.line,
              evidence: m.query,
            ),
          );
        }
      }
    }
    return out;
  }
}

/// `docs.index`.
class DocsIndexRule extends _MarkerRule {
  const DocsIndexRule();

  @override
  String get id => 'docs.index';

  @override
  String get title =>
      'An index bound to a query lists every item and nothing else';

  @override
  String get rationale =>
      'workspace_tooling DP-part-inventory-10 (a), rule class R-IDX: an '
      'index, ledger or catalogue lists every item of a kind and nothing '
      'that no longer exists';

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final out = <RuleFinding>[];
    for (final (doc, text) in _markedDocuments(context, 'index')) {
      for (final m in docMarkers(text)) {
        if (m.kind != 'index') continue;
        if (m.closeLine == null) {
          out.add(
            RuleFinding(
              'docs.index.unclosed',
              'the index region has no `<!-- /index -->`',
              file: doc,
              line: m.line,
              evidence: m.query,
            ),
          );
          continue;
        }
        final List<String> expected;
        try {
          expected = runQuery(m.query, _base(context, doc));
        } on QueryException catch (e) {
          out.add(
            RuleFinding(
              'docs.index.query',
              'the index\'s query cannot be run: $e',
              file: doc,
              line: m.line,
              evidence: m.query,
            ),
          );
          continue;
        }
        final listed = regionItems(
          text,
          m.line,
          m.closeLine!,
          column: int.tryParse(m.options['column'] ?? '') ?? 1,
          words: m.options.containsKey('words'),
        );
        final contains = m.options.containsKey('contains');
        final multiset = m.options.containsKey('multiset');
        Map<String, int> count(List<String> items) {
          final c = <String, int>{};
          for (final i in items) {
            c[i] = multiset ? (c[i] ?? 0) + 1 : 1;
          }
          return c;
        }

        final want = count(expected), have = count(listed);
        for (final e in want.entries) {
          final missing = e.value - (have[e.key] ?? 0);
          if (missing <= 0) continue;
          out.add(
            RuleFinding(
              'docs.index.missing',
              '`${e.key}`${missing > 1 ? ' ($missing times)' : ''} is an '
                  'item of `${m.query}` the index does not list',
              file: doc,
              line: m.line,
              evidence: e.key,
            ),
          );
        }
        for (final e
            in contains ? const <MapEntry<String, int>>[] : have.entries) {
          final extra = e.value - (want[e.key] ?? 0);
          if (extra <= 0) continue;
          out.add(
            RuleFinding(
              'docs.index.stale',
              'the index lists `${e.key}`${extra > 1 ? ' ($extra more times)' : ''}, '
                  'which `${m.query}` does not yield',
              file: doc,
              line: m.line,
              evidence: e.key,
            ),
          );
        }
      }
    }
    return out;
  }
}
