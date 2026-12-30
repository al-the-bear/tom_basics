/// `docs.attributions` (rule class R-API): prose that names a source file
/// and then, still talking about it, names a type that file has not got.
///
/// A README saying `lib/screens/grants_screen.dart` is "a `DataTable` of
/// ..." where the screen builds a `TomDataTable` names two real types and
/// is still false: the name is not dangling but *misattributed*, and
/// misattribution is a two-place relation. The unit judged is therefore the
/// **claim**: one cited file (a backticked path with a separator, ending
/// `.dart`) and the span of prose still speaking about it.
///
/// - A Markdown block is a paragraph, except that a list item or a table
///   row is a block of its own (an independent claim); fenced blocks are
///   not read.
/// - The claim starts at the block's first cited file that resolves: a
///   name to the left of it is never judged.
/// - It spans the citation's sentence, plus the next sentence when that
///   opens anaphorically (`It`, `Its`, `They`, `Their`, `This`, `These`,
///   `Those`, `That`, `The file|class|widget|screen|service|same`); a
///   sentence naming its own subject has moved on.
/// - A name under a negation (`no`, `not`, `never`, `neither`, `nor`,
///   `without`, `rather than`, `instead of`, `raw`) between the sentence
///   start and the name is a contrast, not a claim.
/// - It is judged against every file the block cites, not just the first.
///
/// A judged name is a backticked type name (an initial capital and a
/// lowercase letter: `VARCHAR` is no type). It is contained when it occurs
/// as a word in a cited file's text — comments included — or in anything
/// that file `export`s or takes as a `part`, followed transitively; a
/// forwarding library is read as the file it forwards to. A name no cited
/// file contains is `misattributed`.
///
/// A cited path is resolved relative to the package, to its `lib/`, or as
/// `<package>/<path>` with the package found by name. A `CHANGELOG.md` (a
/// past revision) and anything under `_agent_guidelines/` (an intended
/// one) makes no as-is claim and is not read; a document of a package
/// nested in this one is that package's.
///
/// The port of tom_core's `check_doc_attributions.py`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'api_names_rule.dart' show documentFiles;
import 'doc_inventory_support.dart' show moduleSource, packageNamed;
import 'package_docs.dart';
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// A backticked path with at least one separator, ending `.dart`.
final _dartPath = RegExp(r'`([\w.]+(?:/[\w.]+)+\.dart)`');
final _codeSpan = RegExp(r'`([^`]+)`');

/// A Dart type name: an initial capital and at least one lowercase letter.
final _typeName = RegExp(r'^[A-Z][a-z]\w*$');

/// Terminal punctuation followed by something that can open a sentence.
final _sentenceBreak = RegExp(r'(?<=[.!?])[ \n]+(?=[A-Z`\[*(])');

/// A sentence continuing the previous one's subject.
final _anaphoric = RegExp(
  r'^\s*(?:It|Its|They|Their|This|These|Those|That|'
  r'The (?:file|class|widget|screen|service|same))\b',
);

/// Prose saying what is not there.
final _negation = RegExp(
  r'\b(?:no|not|never|neither|nor|without|rather than|instead of|raw)\b',
  caseSensitive: false,
);

/// A list item or table row: a block of its own.
final _blockStart = RegExp(r'^\s*(?:[-*+]\s|\d+\.\s|\|)');

final _export = RegExp(r'''^\s*export\s+['"]([^'"]+)['"]''', multiLine: true);
final _part = RegExp(r'''^\s*part\s+['"]([^'"]+)['"]\s*;''', multiLine: true);

/// The blocks of prose of a Markdown [text] as `(first line, text)`, fences
/// excluded.
List<(int, String)> attributionBlocks(String text) {
  final found = <(int, String)>[];
  var start = 0;
  var buffer = <String>[];
  var inFence = false;
  void flush() {
    if (buffer.isNotEmpty) found.add((start, buffer.join('\n')));
    buffer = [];
  }

  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trimLeft().startsWith('```')) {
      inFence = !inFence;
      flush();
      continue;
    }
    if (inFence) continue;
    if (line.trim().isEmpty || _blockStart.hasMatch(line)) {
      flush();
      if (line.trim().isEmpty) continue;
    }
    if (buffer.isEmpty) start = i + 1;
    buffer.add(line);
  }
  flush();
  return found;
}

/// The `(start, end)` offsets of each sentence of [block] (the last end
/// one past the block).
List<(int, int)> attributionSentences(String block) {
  final starts = [0, for (final m in _sentenceBreak.allMatches(block)) m.end];
  return [
    for (var i = 0; i < starts.length; i++)
      (starts[i], i + 1 < starts.length ? starts[i + 1] : block.length + 1),
  ];
}

/// `docs.attributions`.
class AttributionsRule extends CheckRule {
  const AttributionsRule();

  static const _defaults = <String, Object?>{'documents': null};

  @override
  String get id => 'docs.attributions';

  @override
  int get version => 1;

  @override
  String get title => 'A type the prose claims of a file is in that file';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: prose naming a source file and '
      'then a type the file does not contain is false although both names '
      'resolve; resolution cannot see it, attribution can (tom_core\'s '
      'check_doc_attributions.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// A cited file may lie in another package, and a forwarding library is
  /// read in the package it forwards to: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', '**.md', 'lib/**', 'bin/**', 'test/**'],
    pathParameters: ['documents'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'documents',
      defaultValue: null,
      levels: _levels,
      description:
          'The documents read (files, folders, `*` in the last segment; '
          'relative to the package, `../` allowed). Default: every Markdown '
          'file of the package. Setting it also turns the rule on for an '
          'application or a package outside the Tom names.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final configured = parametersSet(context, _defaults);
    if (!configured && !documentRuleApplies(context, configured: false)) {
      return const [];
    }
    final s = context.snapshot;
    final packageDir = p.normalize(s.absolute(context.scope.path));
    final setting = context.parameters['documents'];
    final documents =
        <String>{
              for (final rel
                  in setting == null ? const ['.'] : stringList(setting, []))
                ...documentFiles(context, rel),
            }
            .where((d) => _asIs(d) && _ownedBy(s.absolute(d), packageDir))
            .toList()
          ..sort();
    final contents = <String, String>{};
    final out = <RuleFinding>[];
    for (final doc in documents) {
      final text = s.text(doc);
      if (text == null) continue;
      for (final (line, block) in attributionBlocks(text)) {
        final cited = <String>[];
        RegExpMatch? first;
        for (final m in _dartPath.allMatches(block)) {
          final resolved = _resolve(m.group(1)!, packageDir);
          if (resolved == null) continue;
          cited.add(resolved);
          first ??= m;
        }
        if (first == null) continue;
        final spans = attributionSentences(block);
        var index = 0;
        for (var i = 0; i < spans.length; i++) {
          if (spans[i].$1 <= first.start) index = i;
        }
        final scope = [spans[index]];
        if (index + 1 < spans.length) {
          final (lo, hi) = spans[index + 1];
          if (_anaphoric.hasMatch(
            block.substring(lo, hi > block.length ? block.length : hi),
          )) {
            scope.add(spans[index + 1]);
          }
        }
        final body = [
          for (final f in cited)
            contents.putIfAbsent(f, () => _contents(f, packageDir, const {})),
        ].join('\n');
        for (final m in _codeSpan.allMatches(block)) {
          final name = m.group(1)!;
          if (!_typeName.hasMatch(name) || m.start < first.end) continue;
          final here = [
            for (final span in scope)
              if (span.$1 <= m.start && m.start < span.$2) span,
          ];
          if (here.isEmpty) continue;
          if (_negation.hasMatch(block.substring(here.first.$1, m.start))) {
            continue;
          }
          if (RegExp('\\b${RegExp.escape(name)}\\b').hasMatch(body)) continue;
          final where = {
            for (final f in cited)
              p.split(p.relative(f, from: packageDir)).join('/'),
          }.join(', ');
          out.add(
            RuleFinding(
              'docs.attributions.misattributed',
              '`$name` is claimed of $where, which does not contain it',
              file: doc,
              line: line + '\n'.allMatches(block.substring(0, m.start)).length,
              evidence: name,
            ),
          );
        }
      }
    }
    return out;
  }

  /// False for a document describing a past or intended tree.
  static bool _asIs(String doc) =>
      p.posix.basename(doc) != 'CHANGELOG.md' &&
      !doc.split('/').contains('_agent_guidelines');

  /// Whether the document [abs] belongs to [packageDir] itself and not to a
  /// package nested in it (one outside the package is read as its own).
  static bool _ownedBy(String abs, String packageDir) {
    if (!p.isWithin(packageDir, abs)) return true;
    for (var d = p.dirname(abs); d != packageDir; d = p.dirname(d)) {
      if (File(p.join(d, 'pubspec.yaml')).existsSync()) return false;
    }
    return true;
  }

  /// The file [cited] names: package-relative, lib-relative, or
  /// `<package>/<path>`; null when none exists.
  static String? _resolve(String cited, String packageDir) {
    for (final candidate in [
      p.join(packageDir, cited),
      p.join(packageDir, 'lib', cited),
    ]) {
      if (File(candidate).existsSync()) return p.normalize(candidate);
    }
    final parts = cited.split('/');
    final package = packageNamed(parts.first, packageDir);
    if (package == null) return null;
    final dir = Directory(package);
    final isPackage =
        File(p.join(package, 'pubspec.yaml')).existsSync() ||
        dir
            .listSync(followLinks: false)
            .any(
              (e) =>
                  e is Directory &&
                  File(p.join(e.path, 'pubspec.yaml')).existsSync(),
            );
    if (!isPackage) return null;
    final candidate = p.normalize(p.joinAll([package, ...parts.skip(1)]));
    return File(candidate).existsSync() ? candidate : null;
  }

  /// [path]'s text, plus everything it exports or takes as a part,
  /// transitively; a forwarding library read as the file it forwards to.
  static String _contents(String path, String packageDir, Set<String> seen) {
    if (seen.contains(path)) return '';
    final real = moduleSource(path, packageDir);
    final String text;
    try {
      text = utf8.decode(File(real).readAsBytesSync(), allowMalformed: true);
    } on FileSystemException {
      return '';
    }
    final chunks = [text];
    for (final m in [..._export.allMatches(text), ..._part.allMatches(text)]) {
      final target = m.group(1)!;
      if (target.contains(':')) continue;
      final resolved = p.normalize(p.join(p.dirname(real), target));
      if (File(resolved).existsSync()) {
        chunks.add(_contents(resolved, packageDir, {...seen, path}));
      }
    }
    return chunks.join('\n');
  }
}
