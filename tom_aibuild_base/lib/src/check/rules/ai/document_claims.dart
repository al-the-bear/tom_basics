/// Pass 4 of the `_ai` guard, QUOTATIONS (ported from
/// `_ai/schemas/document_claims.py`): a code block a document attributes to
/// a file with a `From` marker (or the `*(from ...)*` caption) must
/// be in that file.
///
/// A reader who wants to know whether the framework really does what a
/// completion document shows opens the named file and looks; nothing checked
/// the block was there, and a document once presented a block as "the
/// `readme.md` quick start" when the readme's quick start was other code.
///
/// - **The marker is narrow.** Only ``From `<path>``` claims a quotation; a
///   sentence that merely names a file ("this is how `X` reaches it") claims
///   nothing. A guard firing on characterisation would make the honest repair
///   "stop naming the file", losing the reader the pointer.
/// - **One marker, one block.** A marker just after a closing fence
///   attributes the block above, one just before an opening fence the block
///   below, and trailing attribution wins: a document that closes a Dart
///   block with its marker and opens a shell block next must not hold the
///   shell line to the Dart source.
/// - **Ordered subsequence.** A block is verified when its lines appear in
///   the file in order, trailing comments removed, whitespace collapsed,
///   blanks and elision markers skipped: annotation (`// 2`) and abridgement
///   are how these blocks are written; set containment would pass a block
///   gathered from all over the file, contiguity would reject abridgement.
///   Under-reporting is the tolerable direction.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

/// The two attribution forms. `From` is capitalised at a sentence start
/// because lowercase "from" is everywhere in prose that promises nothing;
/// the caption form is the sample documents', whose blocks a `dart format`
/// of their package falsified in bulk.
final quotationMarker = RegExp(
  r'(?:^|(?<=[.\s]))From\s+`([^`]+)`'
  r'|\*\(from\s+`([^`]+)`\)\*',
);

/// A fence line; the language tag is not read (a block is a quotation
/// because of its marker, not what it is written in).
final _fence = RegExp(r'^\s*(?:```|~~~)');

/// A document's "path on disk" sentence, which makes a package-relative
/// claim resolvable. Python's `\w` is Unicode: `[\p{L}\p{N}_]` here.
final _onDisk = RegExp(
  r'`(tom_[\p{L}\p{N}_]+(?:/[\p{L}\p{N}_./-]+)*?)/?`\s+—',
  unicode: true,
);

/// A trailing line comment, removed from both sides.
final _trailingComment = RegExp(r'\s*//.*$');

/// An elision marker: skipped, it stands for text not shown.
final _elision = RegExp(r'^(?:(?://|#)\s*)?\.\.\.\s*$');

final _spaces = RegExp(r'\s+');

/// Append-only logs: a quotation in one was true when written and cannot be
/// fixed without editing a transcript.
const _quotationTrailMarkers = [
  '/history/',
  'live-trail.md',
  '.anthropic.answers.md',
  '.anthropic.prompts.md',
  '.copilot.answers.md',
  '/trail/',
];

/// Whether [path] is an append-only log (`is_trail` of the module; the
/// corpus' [isTrail] also knows the queue's sent prompts).
bool isQuotationTrail(String path) {
  final s = path.replaceAll(r'\', '/');
  return _quotationTrailMarkers.any(s.contains);
}

/// [text] with Python's universal newlines (the guard reads text mode).
String _universalNewlines(String text) =>
    text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

/// `(open, close)` line indices of each fenced block, fences excluded; an
/// unclosed fence runs to the end.
List<(int, int)> fencedSpans(List<String> lines) {
  final spans = <(int, int)>[];
  var i = 0;
  while (i < lines.length) {
    if (_fence.hasMatch(lines[i])) {
      var j = i + 1;
      while (j < lines.length && !_fence.hasMatch(lines[j])) {
        j++;
      }
      spans.add((i, j));
      i = j + 1;
    } else {
      i++;
    }
  }
  return spans;
}

/// `{(open, close): claimed path}` for every block a marker attributes; a
/// marker adjacent to no fence attributes nothing.
Map<(int, int), String> attributions(List<String> lines) {
  final spans = fencedSpans(lines);
  final found = <(int, int), String>{};
  for (var n = 0; n < lines.length; n++) {
    final hit = quotationMarker.firstMatch(lines[n]);
    if (hit == null) continue;
    final after = [
      for (final s in spans)
        if (n - s.$2 >= 0 && n - s.$2 <= 2) s,
    ];
    final before = [
      for (final s in spans)
        if (s.$1 - n >= 0 && s.$1 - n <= 3) s,
    ];
    final span = after.isNotEmpty
        ? after.last
        : (before.isNotEmpty ? before.first : null);
    if (span != null) found[span] = hit.group(1) ?? hit.group(2)!;
  }
  return found;
}

/// Directories a path claimed by a document may be relative to:
/// workspace-relative, core-relative, and package-relative through the
/// document's "path on disk" sentence. [workspace] is absolute.
List<String> searchRoots(String text, String workspace) {
  final core = p.join(workspace, 'tom_ai', 'core');
  final roots = [workspace, core];
  for (final m in _onDisk.allMatches(text)) {
    final segment = m.group(1)!;
    roots.add(p.join(core, segment));
    roots.add(p.join(core, segment.split('/').first));
  }
  return roots;
}

/// The absolute file [claim] names, or null (a claim without an extension in
/// its last segment names no file).
String? resolveClaim(String claim, List<String> roots) {
  if (!claim.split('/').last.contains('.')) return null;
  for (final root in roots) {
    final candidate = p.normalize(p.join(root, claim));
    if (File(candidate).existsSync()) return candidate;
  }
  return null;
}

/// `(as written, normalised)` for each line worth comparing.
List<(String, String)> comparable(List<String> lines) {
  final out = <(String, String)>[];
  for (final raw in lines) {
    final stripped = raw.trim();
    if (stripped.isEmpty || _elision.hasMatch(stripped)) continue;
    final norm = raw
        .replaceFirst(_trailingComment, '')
        .replaceAll(_spaces, ' ')
        .trim();
    if (norm.isNotEmpty) out.add((stripped, norm));
  }
  return out;
}

/// The first quoted line the source's order cannot accommodate, or null.
String? unplacedLine(List<String> quoted, List<String> source) {
  final haystack = [for (final (_, norm) in comparable(source)) norm];
  var at = 0;
  for (final (raw, norm) in comparable(quoted)) {
    final i = haystack.indexOf(norm, at);
    if (i < 0) return raw;
    at = i + 1;
  }
  return null;
}

String _cut(String s, int n) {
  final runes = s.runes.toList();
  return runes.length <= n ? s : String.fromCharCodes(runes.take(n));
}

/// Every attributed block of document [path] (root-relative) checked
/// against its file, found from the absolute code [workspaces]; findings
/// appended to [findings]. Answers `(attributed, compared)` so a caller can
/// tell a clean corpus from one never opened. An unresolvable claim is
/// skipped: it was not read, and whether paths resolve is pass 2's.
(int, int) checkDocument(
  String path,
  String text,
  List<String> workspaces,
  List<AiFinding> findings,
) {
  final lines = _universalNewlines(text).split('\n');
  final roots = [for (final w in workspaces) ...searchRoots(text, w)];
  var attributed = 0, compared = 0;
  final spans = attributions(lines);
  final keys = spans.keys.toList()
    ..sort((a, b) => a.$1 != b.$1 ? a.$1 - b.$1 : a.$2 - b.$2);
  for (final span in keys) {
    final claim = spans[span]!;
    final (start, end) = span;
    attributed++;
    final target = resolveClaim(claim, roots);
    if (target == null) continue;
    compared++;
    final source = _universalNewlines(
      utf8.decode(File(target).readAsBytesSync(), allowMalformed: true),
    ).split('\n');
    final missing = unplacedLine(lines.sublist(start + 1, end), source);
    if (missing == null) continue;
    findings.add(
      AiFinding(
        'quotation-not-in-source',
        path,
        field: 'line ${start + 1}',
        target: claim,
        line: start + 1,
        detail:
            'line ${start + 1} is introduced as quoted from `$claim`, but '
            'that file has no line `${_cut(missing, 70)}` where the block\'s '
            'order needs one',
      ),
    );
  }
  return (attributed, compared);
}

/// Every quotation defect of [documents] (root-relative path → text), in a
/// stable order, with the counts. Attributions that resolve to nothing at
/// all are a defect of the run (`quotation-corpus-unread`, no file): the
/// code roots handed in hold no `tom_ai/core`.
({List<AiFinding> findings, int attributed, int compared}) checkQuotations(
  Map<String, String> documents,
  List<String> workspaces,
) {
  final findings = <AiFinding>[];
  var attributed = 0, compared = 0;
  for (final path in documents.keys.toList()..sort()) {
    if (isQuotationTrail('/$path')) continue;
    final (seen, read) = checkDocument(
      path,
      documents[path]!,
      workspaces,
      findings,
    );
    attributed += seen;
    compared += read;
  }
  findings.sort((a, b) {
    final c = (a.path ?? '').compareTo(b.path ?? '');
    return c != 0 ? c : (a.field ?? '').compareTo(b.field ?? '');
  });
  if (attributed > 0 && compared == 0) {
    findings.add(
      AiFinding(
        'quotation-corpus-unread',
        null,
        field: '',
        target: '',
        detail:
            '$attributed attributed blocks were found and none could be '
            'resolved to a file, so nothing was checked. The code roots '
            'handed to this pass hold no `tom_ai/core`.',
      ),
    );
  }
  return (findings: findings, attributed: attributed, compared: compared);
}

/// The documents of [tomRoot] read as the guard reads them (UTF-8,
/// undecodable bytes replaced).
Map<String, String> _readDocuments(String tomRoot, List<String> documents) {
  final out = <String, String>{};
  for (final rel in documents) {
    try {
      out[rel] = _universalNewlines(
        utf8.decode(
          File(p.joinAll([tomRoot, ...rel.split('/')])).readAsBytesSync(),
          allowMalformed: true,
        ),
      );
    } on FileSystemException {
      continue;
    }
  }
  return out;
}

/// `ai.quotations`.
class AiQuotationsRule extends CheckRule {
  const AiQuotationsRule();

  @override
  String get id => 'ai.quotations';

  @override
  int get version => 1;

  @override
  String get title =>
      'A code block a document attributes with `From` is in the named file';

  @override
  String get rationale =>
      'a document that says it quotes a file invites the reader to check; a '
      'reformat or a mislabelled block falsifies it silently '
      '(_ai/schemas/document_claims.py, pass 4)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// It reads every document and the code workspaces of the Tom root.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.error;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final tomRoot = context.snapshot.tomRoot;
    final docs = _readDocuments(tomRoot, documentsOnDisk(tomRoot));
    final roots = [
      for (final r in codeRootsOnDisk(tomRoot))
        r.isEmpty ? tomRoot : p.joinAll([tomRoot, ...r.split('/')]),
    ];
    return [
      for (final f in checkQuotations(docs, roots).findings)
        f.toRuleFinding(id),
    ];
  }
}
