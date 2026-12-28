/// `docs.toc`: a document's table of contents lists its sections, each
/// entry leads to a heading, and the entries follow the document's order.
///
/// A table of contents is the block under a heading titled as one of the
/// `headings` parameter (`## Table of Contents` by default, any case), up to
/// the next heading of its level or higher. Its entries are the list items
/// linking to an anchor of the document — bullet (`- [x](#x)`) and numbered
/// (`1. [x](#1-x)`) alike; a numbered contents drops the number from the
/// label and keeps it in the anchor, so everything is judged on the link
/// target, never the label.
///
/// - `missing`: a heading of the contents heading's level the contents do
///   not list. Deeper headings may be listed but need not be: a contents
///   that indents a few subsections does not promise all of them.
/// - `stale`: an entry whose target is no heading's anchor (an explicit
///   `<a id>` does not count: a contents indexes sections).
/// - `order`: entries that all resolve, listed in an order the document
///   does not follow — a presence check passes it, only comparing the two
///   sequences catches it.
///
/// Anchors are the ones `links.anchor` resolves against: GitHub's, from the
/// rendered heading text, a repeated heading numbered `-1`, `-2` in
/// document order (over every level). Fenced blocks hold no heading and no
/// entry. A document without a contents heading, or whose contents block
/// lists no entry, is not judged; a link to a missing anchor elsewhere in a
/// document is `links.anchor`'s.
///
/// The port of the table-of-contents half of tom_core's
/// `check_doc_tocs.py` (`MISSING`, `STALE`, `ORDER`); its anchor half
/// (`DANGLING`, `CROSS`) is `links.anchor`.
library;

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../markdown.dart';
import '../rule.dart';
import 'link_rules.dart' show defaultLinkExcludes, trackedMarkdown;

final _fence = RegExp(r'^ {0,3}(?:```|~~~)');

/// A contents entry: `- [label](#target)`, `* ...`, `1. ...`, `1) ...`.
final _entry = RegExp(r'^(\s*)(?:[-*]|\d+[.)])\s+\[(.+?)\]\(#([^)]*)\)');

/// One fault of a table of contents.
class TocFault {
  const TocFault(this.kind, this.line, this.target, this.message);

  /// `missing`, `stale` or `order`.
  final String kind;

  /// 1-based: the unlisted heading's, the stale entry's, the contents
  /// heading's.
  final int line;

  /// The heading text (missing), the entry target (stale), the contents
  /// order (order).
  final String target;
  final String message;
}

String _unquote(String s) {
  try {
    return Uri.decodeComponent(s);
  } on ArgumentError {
    return s;
  }
}

/// The table-of-contents faults of the Markdown [text]; its contents heading
/// is a heading whose text equals one of [titles] (any case).
List<TocFault> tocFaults(
  String text, {
  List<String> titles = const ['Table of Contents'],
}) {
  final wanted = {for (final t in titles) t.trim().toLowerCase()};
  final headings = MarkdownOutline.parse(text).headings;
  final tocIndex = headings.indexWhere(
    (h) => wanted.contains(h.text.trim().toLowerCase()),
  );
  if (tocIndex < 0) return const [];
  final toc = headings[tocIndex];
  final endHeading = headings
      .skip(tocIndex + 1)
      .where((h) => h.level <= toc.level)
      .firstOrNull;
  final lines = text.split('\n');
  final end = endHeading == null ? lines.length : endHeading.line - 1;

  final entries = <(int, String, String)>[]; // (line, label, target)
  var inFence = false;
  for (var i = toc.line; i < end; i++) {
    final line = lines[i].replaceAll('\r', '');
    if (_fence.hasMatch(line)) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    final m = _entry.firstMatch(line);
    if (m != null) entries.add((i + 1, m[2]!, m[3]!));
  }
  if (entries.isEmpty) return const [];

  // Every heading's anchor, numbered over the whole document as GitHub
  // numbers a repeat.
  final seen = <String, int>{};
  final slugs = <String>[
    for (final h in headings)
      () {
        final base = h.anchor;
        final n = seen[base] ?? 0;
        seen[base] = n + 1;
        return n == 0 ? base : '$base-$n';
      }(),
  ];
  final anchors = slugs.toSet();
  String key(String target) => _unquote(target).toLowerCase();
  final targets = {for (final (_, _, t) in entries) key(t)};

  final faults = <TocFault>[];
  for (var i = 0; i < headings.length; i++) {
    final h = headings[i];
    if (i == tocIndex || h.level != toc.level) continue;
    if (!targets.contains(slugs[i])) {
      faults.add(
        TocFault(
          'missing',
          h.line,
          h.text,
          'the section `${h.text}` (#${slugs[i]}) is not listed in the '
              'table of contents',
        ),
      );
    }
  }
  for (final (line, label, target) in entries) {
    if (!anchors.contains(key(target))) {
      faults.add(
        TocFault(
          'stale',
          line,
          '#$target',
          'the contents entry [$label](#$target) leads to no heading',
        ),
      );
    }
  }
  final docOrder = [
    for (final slug in slugs)
      if (targets.contains(slug)) slug,
  ];
  final tocOrder = [
    for (final (_, _, t) in entries)
      if (anchors.contains(key(t))) key(t),
  ];
  if (docOrder.join(' ') != tocOrder.join(' ')) {
    faults.add(
      TocFault(
        'order',
        toc.line,
        tocOrder.join(' '),
        'the table of contents does not follow the document: document '
            '${docOrder.join(' ')}; contents ${tocOrder.join(' ')}',
      ),
    );
  }
  return faults;
}

/// `docs.toc`.
class TocRule extends CheckRule {
  const TocRule();

  @override
  String get id => 'docs.toc';

  @override
  int get version => 1;

  @override
  String get title => 'A table of contents lists the document\'s sections';

  @override
  String get rationale =>
      'a document grows a section and its contents are not touched; a '
      'reworded heading leaves an entry leading nowhere; entries out of '
      'order mislead rather than merely omit (tom_core\'s check_doc_tocs.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(
    repositoryKinds: {'code', 'ai', 'workspace', 'root'},
    fileGlobs: ['**.md'],
  );

  @override
  RuleInputs get inputs => const RuleInputs(globs: ['**.md']);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'headings',
      defaultValue: ['Table of Contents'],
      description:
          'The titles of a contents heading (any case); the first such '
          'heading of a document opens its table of contents, and headings '
          'of its level are the sections it must list.',
    ),
    RuleParameter(
      'exclude',
      defaultValue: defaultLinkExcludes,
      description:
          'Globs (relative to the repository) of documents not judged: test '
          'fixtures.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final titles = [
      for (final t
          in (context.parameters['headings'] as List?) ??
              const ['Table of Contents'])
        '$t',
    ];
    final excludes = [
      for (final g
          in (context.parameters['exclude'] as List?) ?? defaultLinkExcludes)
        Glob('$g', context: p.posix),
    ];
    return [
      for (final doc in trackedMarkdown(s))
        if (!excludes.any((g) => g.matches(doc.substring(prefix.length))))
          if (s.text(doc) case final text?)
            for (final f in tocFaults(text, titles: titles))
              RuleFinding(
                '$id.${f.kind}',
                f.message,
                file: doc,
                line: f.line,
                evidence: f.target,
              ),
    ];
  }
}
