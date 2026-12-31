/// `docs.section-refs`: a `§ n` reference names a document that resolves and
/// a section that document has.
///
/// The rule reads a repository's tracked files (`git ls-files`; the walked
/// files where git cannot answer) and asks three questions of them.
///
/// **1. Does a reference name its document?** In shipped code (a Dart file
/// below one of [SectionRefsRule]'s `codeFolders`) and shipped prose (a
/// Markdown file below a `documentFolders` folder or named like a README),
/// a `§ n` must say what it indexes, or a reader of the shipped artefact
/// cannot follow it:
///
/// - a sign inside an inline code span is an exhibit, not a reference;
/// - a work-item word immediately left of the sign (`bug §75`,
///   `tests §61(e)`) indexes a plan, never a document, and is a fault
///   whatever else is in view (`docs.section-refs.work-item`);
/// - a document named immediately left of the sign (`` `x.md` §5.16 ``,
///   `RFC 7636 §1`) resolves it;
/// - in Markdown, a numbered heading of the citing document resolves it, and
///   a numbered heading declares a section rather than citing one;
/// - a document named in view — the same line, or an adjacent line of the
///   same comment block (Dart) or paragraph (Markdown) — resolves it;
/// - a file that declares its home document resolves every other sign of
///   it (see below);
/// - anything else is `docs.section-refs.bare`, one report per line.
///
/// **The home document.** A file whose references index one document
/// declares it once: in Dart a comment line
/// `// Section references: <name>` (`///` too, anywhere in the file), in
/// Markdown `<!-- section-refs: <name> -->` (outside fenced code). The name is one document the rule accepts as
/// named, written whole: a `<name>.md` file (backticks allowed), a
/// standard's numbering (`RFC 7636`) or a configured `namedDocuments` match
/// (`D2`). A declaration naming anything else, or a second declaration, is
/// `docs.section-refs.home`, and the file then has no home document.
///
/// **2. Does the named document have the section?** A citation is
/// attributed to a document: the `.md` file nearest to its left; in a Dart
/// comment a bare sign inherits the document named earlier in the same
/// comment block; in Markdown a named document carries through a run of
/// citations (`§5.2/§5.12`, `§4.1 + §4.4.3`), a link's target or a document
/// named after the number (`§9.6 of x.md`) counts, a standard's own
/// numbering (`RFC 2045 §5.1`) and a configured specification name
/// (`namedDocuments`: `SOM §11.9`) are attributed to nothing, and so is the
/// run of citations after them (`SOM §11.4, §11.11`), and a bare number
/// is the citing document's own when it has numbered headings. A citation
/// attributed to no document goes to the file's home document when that is
/// a `.md` file (in Markdown before the citing document's own headings);
/// a home that is a standard or a configured name attributes it to nothing.
/// The document
/// is looked up from the citing file's folder up to the repository, then by
/// its file name in the document index (only an unambiguous name answers).
/// A located document without the section is
/// `docs.section-refs.missing-section`; a Dart comment citing a document
/// outside its repository is `docs.section-refs.outside`. A document that is
/// not located may be external, ambiguous or lost: it is not judged.
///
/// **3. Does a rule heading's bracket resolve?** In instruction and
/// guideline files (`headingFiles`), a heading `## [file.md § n] ...` names
/// a file the way `tomAi_readGlobalGuideline` reads it: a bare name is
/// looked up in the workspace folder's guidelines, then the root's (nested
/// folders included, `_agent_guidelines` before `_copilot_guidelines`, the
/// shorter path first), then the root's own `*.md` documents; a name with a
/// folder is a path in a guidelines folder (the workspace's winning) or a
/// document of the root. `§ n` is a section number (`## 5. Title`,
/// `### 3.1 Title`) or a section title (the heading text without its number,
/// case and emphasis ignored; else the one heading starting with it). A file
/// not found is `docs.section-refs.guideline-file`, a section it has not got
/// `docs.section-refs.guideline-section`.
///
/// The port of tom_core's `tool/check_section_refs.py` (question 1) and
/// `tool/check_section_numbers.py` (question 2), with the guideline-heading
/// check (question 3) added.
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../rule.dart';
import 'section_refs_index_md.dart';
import '../snapshot.dart';
import 'package_docs.dart' show stringList;

/// The folders whose Dart ships: what a reader of the package reads.
const defaultSectionCodeFolders = ['lib', 'test', 'example', 'bin', 'tool'];

/// The folders whose Markdown ships, beside the README-named documents.
const defaultSectionDocumentFolders = ['doc'];

/// The Markdown that ships outside the document folders: a README of any
/// suffix, in either case.
const defaultSectionDocumentNames = r'^(README.*\.md|readme\.md)$';

/// Folders never read for references, nor indexed: build output, tool
/// state, scratch, and development guidelines (addressed to whoever changes
/// the package, so a plan reference in them is correct writing).
const defaultSectionSkipFolders = [
  '.dart_tool',
  'build',
  '.git',
  'node_modules',
  '__pycache__',
  'ztmp',
  '.venv',
  '_agent_guidelines',
];

/// Repository-relative globs not read: changelogs (a record of past states)
/// and generated reflection code (repaired by regenerating).
const defaultSectionExcludes = ['**/CHANGELOG.md', '**.reflection.dart'];

/// Standards cited by their own numbering (`RFC 7636 §1`).
const defaultSectionStandards = ['RFC', 'ISO', 'IEC', 'ECMA', 'IEEE'];

/// Words naming a work item of a plan, as regular expressions.
const defaultSectionWorkItems = [
  'bugs?',
  'tests?',
  'gaps?',
  'phases?',
  'steps?',
  'items?',
  'plans?',
  'todos?',
];

/// The files whose rule headings are judged (repository-relative globs).
const defaultSectionHeadingFiles = [
  '**/AGENTS.md',
  '**/CLAUDE.md',
  '**/_agent_guidelines/**.md',
  '**/_copilot_guidelines/**.md',
];

/// The guideline folder names, in the order they are read.
const defaultGuidelineFolders = ['_agent_guidelines', '_copilot_guidelines'];

/// The patterns the scanners read, built from the rule's parameters.
class SectionRefsSyntax {
  SectionRefsSyntax({
    List<String> standards = defaultSectionStandards,
    List<String> namedDocuments = const [],
    List<String> workItems = defaultSectionWorkItems,
  }) {
    final std = standards.isEmpty
        ? null
        : '\\b(?:${standards.map(RegExp.escape).join('|')})[\\s-]*\\d[\\d.:-]*';
    final names = [?std, ...namedDocuments].join('|');
    final more = names.isEmpty ? '' : '|$names';
    homeDocument = RegExp(
      '^(?:`?[A-Za-z0-9_./-]*[A-Za-z0-9_-]\\.md`?$more)\$',
      caseSensitive: false,
    );
    namedSource = RegExp('(\\.md`?$more)\\s*\$', caseSensitive: false);
    _named = names.isEmpty ? null : RegExp('(?:$names)', caseSensitive: false);
    externalStandard = std == null ? null : RegExp('$std\\s*\$');
    externalName = namedDocuments.isEmpty
        ? null
        : RegExp('(?:${namedDocuments.join('|')})\\s*\$', caseSensitive: false);
    workItem = workItems.isEmpty
        ? null
        : RegExp('\\b(?:${workItems.join('|')})\\s*\$', caseSensitive: false);
  }

  /// A document named immediately left of a sign.
  late final RegExp namedSource;

  /// One whole document name a home declaration may give: a `<name>.md`
  /// file, a standard's numbering or a configured specification name.
  late final RegExp homeDocument;

  late final RegExp? _named;

  static final _nameChar = RegExp(r'[\w./-]');

  /// Whether [text] names a document anywhere: a `<name>.md`, a standard or
  /// a configured specification name. Linear in [text]: a generated line
  /// can be megabytes long.
  bool namesDocument(String text) {
    final lower = text.toLowerCase();
    for (
      var j = lower.indexOf('.md');
      j >= 0;
      j = lower.indexOf('.md', j + 1)
    ) {
      if (j > 0 && _nameChar.hasMatch(text[j - 1])) return true;
    }
    return _named?.hasMatch(text) ?? false;
  }

  /// A standard's own numbering immediately left of a sign.
  late final RegExp? externalStandard;

  /// A configured specification name immediately left of a sign
  /// (`SOM §11.9`): a document of its own, never located.
  late final RegExp? externalName;

  /// A work-item word immediately left of a sign.
  late final RegExp? workItem;
}

// ---------------------------------------------------------------------------
// Question 1: does a reference name its document (check_section_refs.py).

/// A reference: the sign and a section number, an appendix letter allowed.
final _reference = RegExp(r'§\s*([A-Za-z]?\.?[0-9]+(?:\.[0-9]+)*)');

/// A Markdown heading opening with its own section number.
final _numberedHeading = RegExp(
  r'^#{1,6}\s+([A-Za-z]?\.?[0-9]+(?:\.[0-9]+)*)(?:[.\s]|$)',
);

final _comment = RegExp(r'^\s*///?');

/// How far left of a sign a name is looked for. A document, standard or
/// work item named immediately left of a sign is short; a generated line
/// megabytes long must not be copied and scanned once per sign.
const _leftWindow = 400;

/// The text of [line] before [end], from [from] on, at most [_leftWindow]
/// characters of it.
String _leftOf(String line, int end, [int from = 0]) =>
    line.substring(end - from > _leftWindow ? end - _leftWindow : from, end);

/// The columns of [line]'s backticks.
List<int> _ticksOf(String line) => [
  for (var i = line.indexOf('`'); i >= 0; i = line.indexOf('`', i + 1)) i,
];

bool _quoted(List<int> ticks, int at) {
  for (var i = 0; i + 1 < ticks.length; i += 2) {
    if (ticks[i] < at && at < ticks[i + 1]) return true;
  }
  return false;
}

/// The section numbers a Markdown document gives its own headings.
Set<String> ownSectionNumbers(List<String> lines) => {
  for (final line in lines) ?_numberedHeading.firstMatch(line)?.group(1),
};

String _inView(List<String> lines, int index, {required bool prose}) {
  bool joins(String t) => prose ? t.trim().isNotEmpty : _comment.hasMatch(t);
  final span = [lines[index]];
  if (joins(lines[index])) {
    for (final n in [index - 1, index + 1]) {
      if (n >= 0 && n < lines.length && joins(lines[n])) span.add(lines[n]);
    }
  }
  return span.join(' ');
}

/// Whether column [at] of [line] lies inside an inline code span (the
/// backticks of the line paired left to right).
bool sectionSignQuoted(String line, int at) => _quoted(_ticksOf(line), at);

/// One reference that names no document: its line (1-based), whether a
/// work-item word introduced it, the reference and the line's text.
typedef BareSectionReference = ({
  int line,
  bool workItem,
  String reference,
  String text,
});

/// The references of [text] that name no document a reader can open, one
/// per line; [prose] for Markdown.
List<BareSectionReference> bareSectionReferences(
  String text, {
  required bool prose,
  required SectionRefsSyntax syntax,
  bool hasHome = false,
}) {
  final lines = text.split('\n');
  final sections = prose ? ownSectionNumbers(lines) : const <String>{};
  final out = <BareSectionReference>[];
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (prose && _numberedHeading.hasMatch(line)) continue;
    List<int>? ticks;
    bool? inView;
    for (final m in _reference.allMatches(line)) {
      if (_quoted(ticks ??= _ticksOf(line), m.start)) continue;
      final left = _leftOf(line, m.start);
      final marked = syntax.workItem?.hasMatch(left) ?? false;
      if (!marked) {
        if (syntax.namedSource.hasMatch(left)) continue;
        if (sections.contains(m.group(1))) continue;
        if (hasHome) continue;
        if (inView ??= syntax.namesDocument(_inView(lines, i, prose: prose))) {
          continue;
        }
      }
      out.add((
        line: i + 1,
        workItem: marked,
        reference: m.group(0)!,
        text: line.trim(),
      ));
      break;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// The home document a file declares.

final _dartHome = RegExp(r'^\s*///?\s*Section references:\s*(.*?)\s*$');
final _markdownHome = RegExp(r'<!--\s*section-refs:\s*(.*?)\s*-->');

/// A home declaration the rule does not take: its line (1-based), what it
/// names and why.
typedef SectionHomeProblem = ({int line, String value, String problem});

/// The home document [text] declares: [document] the name as written
/// (backticks dropped; null when none is declared or the declaration is not
/// taken), [isFile] whether it is a `.md` file, and the [problems] of the
/// declarations not taken.
typedef SectionHome = ({
  String? document,
  bool isFile,
  List<SectionHomeProblem> problems,
});

/// The home document of a file ([prose] for Markdown): the first
/// declaration, when it names one document [syntax] accepts; a declaration
/// naming anything else, and any further declaration, is a problem, and
/// then the file has none.
SectionHome sectionHome(
  String text, {
  required bool prose,
  required SectionRefsSyntax syntax,
}) {
  final found = <(int, String)>[];
  String? fence;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (prose) {
      final f = _fenceOpen.firstMatch(line);
      if (f != null) {
        final c = f.group(1)![0];
        if (fence == null) {
          fence = c;
        } else if (c == fence) {
          fence = null;
        }
        continue;
      }
      if (fence != null) continue;
      for (final m in _markdownHome.allMatches(line)) {
        if (!sectionSignQuoted(line, m.start)) found.add((i + 1, m.group(1)!));
      }
    } else {
      final m = _dartHome.firstMatch(line);
      if (m != null) found.add((i + 1, m.group(1)!));
    }
  }
  final problems = <SectionHomeProblem>[];
  String? document;
  for (final (index, (line, value)) in found.indexed) {
    if (index > 0) {
      problems.add((
        line: line,
        value: value,
        problem:
            'a second home declaration (the first is on line '
            '${found.first.$1}): a file has one home document',
      ));
      continue;
    }
    if (syntax.homeDocument.hasMatch(value)) {
      document = value.replaceAll('`', '');
    } else {
      problems.add((
        line: line,
        value: value,
        problem: value.isEmpty
            ? 'the home declaration names no document'
            : 'the home declaration names "$value", which is no document '
                  'the rule accepts: one `<name>.md` file, a standard\'s '
                  'numbering or a configured specification name '
                  '(namedDocuments)',
      ));
    }
  }
  if (problems.isNotEmpty) document = null;
  return (
    document: document,
    isFile: document != null && document.toLowerCase().endsWith('.md'),
    problems: problems,
  );
}

// ---------------------------------------------------------------------------
// Question 2: does the named document have the section
// (check_section_numbers.py).

const _number = r'[0-9]+(?:\.[0-9]+)*[a-z]?';
final _citation = RegExp('§\\s*($_number)');

/// The document a text ends with, as `` `?(<dir>/)?<name>.md`?\s*\(? ``
/// reads it: the run of path characters ending in `.md`. Scanned from the
/// end, so it is linear where the pattern backtracks over every start.
String? _trailingDocument(String text) {
  var end = text.length;
  while (end > 0 && text[end - 1].trim().isEmpty) {
    end--;
  }
  if (end > 0 && text[end - 1] == '(') end--;
  while (end > 0 && text[end - 1].trim().isEmpty) {
    end--;
  }
  if (end > 0 && text[end - 1] == '`') end--;
  if (end < 4 || text.substring(end - 3, end) != '.md') return null;
  var start = end;
  while (start > 0 && _pathChar.hasMatch(text[start - 1])) {
    start--;
  }
  final path = text.substring(start, end);
  final name = path.substring(path.lastIndexOf('/') + 1);
  return name.length > 3 ? path : null;
}

final _pathChar = RegExp(r'[A-Za-z0-9_./-]');
final _documentLink = RegExp(r'\]\(([A-Za-z0-9_./-]*\.md)(?:#[^)]*)?\)\s*$');
final _documentAfter = RegExp(
  r'\s+(?:of|in)\s+`?((?:[A-Za-z0-9_./-]*/)?[A-Za-z0-9_.-]+\.md)`?',
);
final _sectionHeading = RegExp('^#{1,6}\\s+($_number)\\.?\\s');
final _runJoiner = RegExp(
  r"^[\s,;/+&()\[\]*`'–—-]*(?:(?:and|or|to|through)[\s,;/+&()\[\]*`'–—-]*)?$",
);

/// The section numbers [text] defines as headings (`## 7. Title` → `7`,
/// `## 26b. Title` → `26b`).
Set<String> definedSectionNumbers(String text) => {
  for (final line in text.split('\n'))
    ?_sectionHeading.firstMatch(line)?.group(1),
};

/// One citation: its line (1-based), the document it is attributed to (null:
/// none named) and the section number.
typedef SectionCitation = ({int line, String? document, String number});

/// The citations of a Dart file: a document named left of a sign carries to
/// the continuation lines of its comment, and no further.
///
/// A citation attributed to no document goes to [home] (a `.md` file).
List<SectionCitation> dartSectionCitations(String text, {String? home}) {
  final out = <SectionCitation>[];
  String? document;
  var inBlock = false;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final continues = line.trimLeft().startsWith('//');
    if (!continues || !inBlock) document = null;
    inBlock = continues;
    for (final m in _citation.allMatches(line)) {
      final named = _trailingDocument(_leftOf(line, m.start));
      if (named != null) document = named;
      out.add((line: i + 1, document: document ?? home, number: m.group(1)!));
    }
  }
  return out;
}

String? _named(String text) {
  final t = text.trimRight();
  final link = _documentLink.firstMatch(t);
  if (link != null) return link.group(1);
  return _trailingDocument(t);
}

/// The citations of a Markdown document named [fileName]: a named document
/// carries through the run of citations written after it; a bare number
/// after intervening prose is the document's own when it [hasSections],
/// else attributed to nothing.
///
/// A declared home document comes before the document's own headings: a
/// `.md` file ([home]) takes the bare numbers, a standard or a configured
/// name ([homeExternal]) attributes them to nothing.
List<SectionCitation> markdownSectionCitations(
  String text, {
  required String fileName,
  required bool hasSections,
  required SectionRefsSyntax syntax,
  String? home,
  bool homeExternal = false,
}) {
  final own = homeExternal ? null : home ?? (hasSections ? fileName : null);
  final out = <SectionCitation>[];
  String? run;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.trim().isEmpty) {
      run = null;
      continue;
    }
    var position = 0;
    for (final m in _citation.allMatches(line)) {
      final between = _leftOf(line, m.start, position);
      final joins =
          m.start - position <= _leftWindow && _runJoiner.hasMatch(between);
      final named = _named(between);
      final after = _documentAfter.matchAsPrefix(line, m.end);
      if (after != null) {
        out.add((line: i + 1, document: after.group(1), number: m.group(1)!));
        position = m.end;
        continue;
      }
      // A standard's own numbering or a configured specification name is
      // attributed to nothing, and so is the run of citations after it.
      if ((syntax.externalStandard?.hasMatch(between) ?? false) ||
          (syntax.externalName?.hasMatch(between) ?? false)) {
        run = _external;
        position = m.end;
        continue;
      }
      if (named != null) {
        run = named;
      } else if (run == null || !joins) {
        run = own;
      } else if (identical(run, _external)) {
        position = m.end;
        continue;
      }
      out.add((line: i + 1, document: run, number: m.group(1)!));
      position = m.end;
    }
    final tail = _leftOf(line, line.length, position);
    final named = _named(tail);
    if (named != null) {
      run = named;
    } else if (line.length - position > _leftWindow ||
        !_runJoiner.hasMatch(tail)) {
      run = null;
    }
  }
  return out;
}

/// The run of a standard or a configured specification name: its citations
/// are attributed to nothing.
const _external = '\u0000external';

final Map<String, Map<String, List<String>>> _indexes = {};

/// Every Markdown file below [roots] (absolute) by file name; symlinks are
/// not followed and [skip] folders not entered. Read once per isolate.
Map<String, List<String>> _documentIndex(List<String> roots, Set<String> skip) {
  final key = [...roots, '|', ...skip].join('\n');
  return _indexes.putIfAbsent(key, () {
    final index = <String, List<String>>{};
    final stack = [...roots];
    while (stack.isNotEmpty) {
      final dir = stack.removeLast();
      final List<FileSystemEntity> entries;
      try {
        entries = Directory(dir).listSync(followLinks: false);
      } on FileSystemException {
        continue;
      }
      for (final e in entries) {
        final name = p.basename(e.path);
        if (e is Directory) {
          if (!skip.contains(name)) stack.add(e.path);
        } else if (e is File && name.endsWith('.md')) {
          index.putIfAbsent(name, () => []).add(p.normalize(e.path));
        }
      }
    }
    return index;
  });
}

// ---------------------------------------------------------------------------
// Question 3: does a rule heading's bracket resolve.

final _fenceOpen = RegExp(r'^\s{0,3}(`{3,}|~{3,})');
final _ruleHeading = RegExp(r'^#{2,6}\s+\[([^\]]+)\]');

/// The rule headings of [text] outside fenced code, as `(line, bracket)`.
List<(int, String)> ruleHeadings(String text) {
  final out = <(int, String)>[];
  String? fence;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].replaceAll('\r', '');
    final f = _fenceOpen.firstMatch(line);
    if (f != null) {
      final c = f.group(1)![0];
      if (fence == null) {
        fence = c;
      } else if (c == fence) {
        fence = null;
      }
      continue;
    }
    if (fence != null) continue;
    final h = _ruleHeading.firstMatch(line);
    if (h != null) out.add((i + 1, h.group(1)!));
  }
  return out;
}

/// A bracket split into its file name and the section after `§`.
({String name, String? section}) splitSectionReference(String bracket) {
  var s = bracket.trim();
  if (s.startsWith('[') && s.endsWith(']')) {
    s = s.substring(1, s.length - 1).trim();
  }
  final i = s.indexOf('§');
  if (i < 0) return (name: s, section: null);
  final section = s.substring(i + 1).trim();
  return (
    name: s.substring(0, i).trim(),
    section: section.isEmpty ? null : section,
  );
}

final _anyHeading = RegExp(r'^(#{1,6})\s+(.*?)\s*#*\s*$');
final _htmlComment = RegExp(r'<!--.*?-->');

List<(int, String)> _headingTexts(String content) {
  final out = <(int, String)>[];
  String? fence;
  final lines = content.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].replaceAll(RegExp(r'\r$'), '');
    final f = _fenceOpen.firstMatch(line);
    if (f != null) {
      final c = f.group(1)![0];
      if (fence == null) {
        fence = c;
      } else if (c == fence) {
        fence = null;
      }
      continue;
    }
    if (fence != null) continue;
    final h = _anyHeading.firstMatch(line);
    if (h != null) {
      out.add((
        h.group(1)!.length,
        h.group(2)!.replaceAll(_htmlComment, '').trim(),
      ));
    }
  }
  return out;
}

String _titleKey(String text) => text
    .replaceAll(RegExp(r'[`*_]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toLowerCase();

/// The heading of [content] that `§ [section]` names, null when none: by
/// number (`5`, `3.1`: the heading starting with it) or by title (case and
/// emphasis ignored, the number left off; else the one heading starting
/// with it) — as `tomAi_readGlobalGuideline` finds it.
String? findGuidelineSection(String content, String section) {
  final headings = _headingTexts(content);
  var ref = section.trim();
  if (ref.endsWith('.')) ref = ref.substring(0, ref.length - 1);
  if (RegExp(r'^\d+(\.\d+)*$').hasMatch(ref)) {
    final number = RegExp(r'^§?\s*(\d+(?:\.\d+)*)\.?(\s|$)');
    for (final (_, text) in headings) {
      if (number.firstMatch(text)?.group(1) == ref) return text;
    }
    return null;
  }
  final key = _titleKey(ref);
  final titles = [
    for (final (_, text) in headings)
      (
        text,
        _titleKey(text.replaceFirst(RegExp(r'^§?\s*\d+(\.\d+)*\.?\s+'), '')),
      ),
  ];
  for (final (text, k) in titles) {
    if (k == key) return text;
  }
  final starts = [
    for (final (text, k) in titles)
      if (k.startsWith(key)) text,
  ];
  return starts.length == 1 ? starts.single : null;
}

/// Where rule headings' files are looked up: the workspace folder's
/// guideline folders, the root's, and the root's own documents.
class GuidelineLookup {
  GuidelineLookup({
    required this.root,
    required this.workspaceFolder,
    this.folderNames = defaultGuidelineFolders,
  });

  /// The Tom root, absolute.
  final String root;

  /// The workspace folder, absolute; null (or the root) for the root alone.
  final String? workspaceFolder;

  /// The guideline folder names, in the order read.
  final List<String> folderNames;

  final Map<String, List<String>> _walked = {};

  List<String> _dirsOf(String base) => [
    for (final n in folderNames)
      if (FileSystemEntity.isDirectorySync(p.join(base, n))) p.join(base, n),
  ];

  /// The levels, highest priority first: the workspace folder's dirs, then
  /// the root's; a folder reached twice is read once.
  late final List<List<String>> levels = () {
    final seen = <String>{};
    final out = <List<String>>[];
    final ws = workspaceFolder;
    for (final base in [if (ws != null && !p.equals(ws, root)) ws, root]) {
      final dirs = [
        for (final d in _dirsOf(base))
          if (seen.add(_real(d))) d,
      ];
      if (dirs.isNotEmpty) out.add(dirs);
    }
    return out;
  }();

  static String _real(String path) {
    try {
      return Directory(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return path;
    }
  }

  /// The Markdown files below [dir], relative with `/`; dot entries skipped,
  /// symlinked folders followed.
  List<String> _markdownBelow(String dir) => _walked.putIfAbsent(dir, () {
    final out = <String>[];
    final seen = <String>{};
    void walk(String d) {
      if (!seen.add(_real(d))) return;
      final List<FileSystemEntity> entries;
      try {
        entries = Directory(d).listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      for (final e in entries) {
        final name = p.basename(e.path);
        if (name.startsWith('.')) continue;
        if (FileSystemEntity.isDirectorySync(e.path)) {
          walk(e.path);
        } else if (name.endsWith('.md')) {
          out.add(p.split(p.relative(e.path, from: dir)).join('/'));
        }
      }
    }

    walk(dir);
    return out;
  });

  /// The file [name] (a bare name or a path with a folder) names, absolute;
  /// null when it is nowhere it is looked up.
  String? resolve(String name) {
    final s = name.trim().replaceAll(r'\', '/');
    if (s.isEmpty || p.isAbsolute(s)) return null;
    if (!s.contains('/')) {
      for (final level in levels) {
        for (final dir in level) {
          final found =
              _markdownBelow(
                dir,
              ).where((r) => p.posix.basename(r) == s).toList()..sort(
                (a, b) =>
                    a.length != b.length ? a.length - b.length : a.compareTo(b),
              );
          if (found.isNotEmpty) {
            return p.joinAll([dir, ...found.first.split('/')]);
          }
        }
      }
      final doc = p.join(root, s);
      return FileSystemEntity.isFileSync(doc) ? doc : null;
    }
    final segments = s.split('/');
    if (segments.any((x) => x.isEmpty || x == '..' || x == '.')) return null;
    for (final level in levels) {
      for (final dir in level) {
        final candidate = p.joinAll([dir, ...segments]);
        if (FileSystemEntity.isFileSync(candidate)) return candidate;
      }
    }
    // A document of the root (`sysadm/machines.md`); a path through a
    // guidelines folder (a project's) also from the workspace folder.
    if (segments.any((x) => x.startsWith('.'))) return null;
    final bases = segments.any(folderNames.contains)
        ? [?workspaceFolder, root]
        : [root];
    for (final base in bases) {
      final candidate = p.joinAll([base, ...segments]);
      if (FileSystemEntity.isFileSync(candidate)) return candidate;
    }
    return null;
  }

  /// Where a file of the same base name as [name] is, for a path that does
  /// not resolve (the reader finds it by name and says so); null when none.
  String? foundByName(String name) {
    final base = p.posix.basename(name.replaceAll(r'\', '/'));
    return base == name ? null : resolve(base);
  }
}

/// The workspace folder of the repository [repositoryAbs] below [root]:
/// the nearest folder from it upward, strictly below the root, that holds a
/// `repos.yaml` (a workspace folder's own repository manifest); null when
/// none does (the root alone).
String? deriveWorkspaceFolder(String root, String repositoryAbs) {
  var dir = p.normalize(repositoryAbs);
  final top = p.normalize(root);
  while (p.isWithin(top, dir)) {
    if (FileSystemEntity.isFileSync(p.join(dir, 'repos.yaml'))) return dir;
    dir = p.dirname(dir);
  }
  return null;
}

// ---------------------------------------------------------------------------
// The rule.

/// `docs.section-refs`.
class SectionRefsRule extends CheckRule {
  const SectionRefsRule();

  @override
  String get id => 'docs.section-refs';

  @override
  int get version => 3;

  @override
  String get title =>
      'A § reference names a document that resolves and a section it has';

  @override
  String get rationale =>
      'a bare section number indexes a working document that ships with '
      'nothing, and a citation naming the right file and the wrong section '
      'sends a reader searching a real document for what is not in it; a '
      'rule heading whose bracket does not resolve points an agent at '
      'nothing (tom_core check_section_refs.py, check_section_numbers.py; '
      'the guideline-heading convention of workspace_agents.md)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(
    repositoryKinds: {'code', 'ai', 'workspace', 'root'},
    fileGlobs: ['**.md', '**.dart'],
  );

  /// A citation resolves against documents outside the repository (other
  /// repositories, the root's guidelines and documents): never cached.
  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**.md', '**.dart'], deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'convention',
      defaultValue: 'default',
      description:
          'The convention, or a list of them: `default` (the three questions '
          'over the repository\'s tracked files) and `index-md` (a '
          'documentation set whose `index.md` owns its citation convention, '
          'configured in `indexMd`).',
    ),
    RuleParameter(
      'indexMd',
      defaultValue: null,
      description:
          'The `index-md` convention\'s documentation set, paths relative to '
          'the workspace folder: `index` (the folder whose `index.md` owns '
          'the convention; its `*.md` are the set), `corpusDocuments` (set '
          'documents elsewhere), `readmes`, `docFolders` (Markdown read '
          'recursively), `sources` (source trees whose comments are read), '
          '`shortNames` (a short name -> the document it stands for, e.g. '
          '`SOM: som_multiplatform_spec_model.md`), `closure` (package '
          'folders whose citing files must be reached) and `coveredFolders` '
          '(folders counted as reached).',
    ),
    RuleParameter(
      'codeFolders',
      defaultValue: defaultSectionCodeFolders,
      description:
          'Folder names whose Dart ships: a Dart file with one of them in '
          'its repository-relative path is read for references. [] reads '
          'no code.',
    ),
    RuleParameter(
      'documentFolders',
      defaultValue: defaultSectionDocumentFolders,
      description:
          'Folder names whose Markdown ships: a Markdown file with one of '
          'them in its path is read for references.',
    ),
    RuleParameter(
      'documentNames',
      defaultValue: defaultSectionDocumentNames,
      description:
          'A regular expression: Markdown files of this name are read for '
          'references wherever they are (default the README series). Empty '
          'reads none by name.',
    ),
    RuleParameter(
      'skipFolders',
      defaultValue: defaultSectionSkipFolders,
      description:
          'Folder names never read for references nor entered by the '
          'document index (rule headings are judged in them all the same).',
    ),
    RuleParameter(
      'exclude',
      defaultValue: defaultSectionExcludes,
      description:
          'Repository-relative globs of files not read at all (default: '
          'changelogs and generated reflection code). A repository whose '
          'README indexes its working documents lists `README.md` here.',
    ),
    RuleParameter(
      'standards',
      defaultValue: defaultSectionStandards,
      description:
          'Prefixes of standards cited by their own numbering '
          '(`RFC 7636 §1`): such a citation names its document and is '
          'attributed to no Markdown file.',
    ),
    RuleParameter(
      'namedDocuments',
      defaultValue: <String>[],
      description:
          'Regular expressions naming documents that are no Markdown file '
          '(specification names, e.g. `OIDC Core`, `WebAuthn Level\\s*\\d+`): '
          'named left of or in view of a sign, they resolve it.',
    ),
    RuleParameter(
      'workItemMarkers',
      defaultValue: defaultSectionWorkItems,
      description:
          'Regular expressions for the words naming a work item of a plan '
          '(`bug §75`): a number introduced by one is a fault whatever '
          'document is in view.',
    ),
    RuleParameter(
      'crossRepository',
      defaultValue: false,
      description:
          'Whether a Dart comment may cite a document in another '
          'repository. Default false: the one document guaranteed to be '
          'beside a checkout is one of its own repository.',
    ),
    RuleParameter(
      'documentIndex',
      defaultValue: null,
      description:
          'Folders (relative to the Tom root) whose Markdown files are '
          'looked up by file name when a cited document is not found from '
          'the citing file up to the repository; only an unambiguous name '
          'answers. Default: the workspace folder (the root when none).',
    ),
    RuleParameter(
      'headingFiles',
      defaultValue: defaultSectionHeadingFiles,
      description:
          'Repository-relative globs of the instruction and guideline files '
          'whose rule headings (`## [file.md § n] ...`) are judged. [] '
          'judges none.',
    ),
    RuleParameter(
      'workspaceFolder',
      defaultValue: null,
      description:
          'The workspace folder whose guidelines a rule heading\'s file is '
          'looked up in first (relative to the Tom root; "" the root alone). '
          'Default: the nearest folder from the repository upward, below '
          'the root, holding a `repos.yaml`.',
    ),
    RuleParameter(
      'guidelineFolders',
      defaultValue: defaultGuidelineFolders,
      description:
          'The guideline folder names at each level, in the order read.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final setting = context.parameters['convention'];
    final conventions = setting is String
        ? [setting]
        : stringList(setting, const ['default']);
    final unknown = [
      for (final c in conventions)
        if (c != 'default' && c != 'index-md') c,
    ];
    if (unknown.isNotEmpty) {
      return [
        RuleFinding(
          'docs.section-refs.bad-setting',
          '`convention` names ${unknown.join(', ')}: the conventions are '
              '`default` and `index-md`',
        ),
      ];
    }
    return [
      if (conventions.contains('default')) ...await _checkDefault(context),
      if (conventions.contains('index-md'))
        ...checkIndexMdConvention(context, context.parameters['indexMd']),
    ];
  }

  /// The default convention: the three questions of the library
  /// documentation over the repository's tracked files.
  Future<List<RuleFinding>> _checkDefault(RuleContext context) async {
    final s = context.snapshot;
    final params = context.parameters;
    List<String> list(String name, List<String> fallback) =>
        stringList(params[name], fallback);

    final codeFolders = list('codeFolders', defaultSectionCodeFolders).toSet();
    final documentFolders = list(
      'documentFolders',
      defaultSectionDocumentFolders,
    ).toSet();
    final namesSetting =
        params['documentNames'] as String? ?? defaultSectionDocumentNames;
    final documentNames = namesSetting.isEmpty ? null : RegExp(namesSetting);
    final skip = list('skipFolders', defaultSectionSkipFolders).toSet();
    final excludes = [
      for (final g in list('exclude', defaultSectionExcludes))
        Glob(g, context: p.posix),
    ];
    final headingGlobs = [
      for (final g in list('headingFiles', defaultSectionHeadingFiles))
        Glob(g, context: p.posix),
    ];
    final syntax = SectionRefsSyntax(
      standards: list('standards', defaultSectionStandards),
      namedDocuments: list('namedDocuments', const []),
      workItems: list('workItemMarkers', defaultSectionWorkItems),
    );
    final crossRepository = params['crossRepository'] == true;

    final root = p.normalize(s.tomRoot);
    final repository = p.normalize(s.absolute(context.scope.path));
    final realRepository = _real(repository);
    final wsSetting = params['workspaceFolder'];
    final workspace = wsSetting is String
        ? (wsSetting.isEmpty ? null : p.normalize(p.join(root, wsSetting)))
        : deriveWorkspaceFolder(root, repository);
    final lookup = GuidelineLookup(
      root: root,
      workspaceFolder: workspace,
      folderNames: list('guidelineFolders', defaultGuidelineFolders),
    );
    final indexSetting = params['documentIndex'];
    final indexRoots = indexSetting == null
        ? [workspace ?? root]
        : [for (final r in stringList(indexSetting, [])) p.join(root, r)];

    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final located = <String, String?>{};
    final numbered = <String, Set<String>>{};

    String? locate(String cited, String source) {
      var dir = p.dirname(source);
      final key = '$cited\n$dir';
      if (located.containsKey(key)) return located[key];
      String? found;
      while (true) {
        final candidate = p.normalize(p.join(dir, cited));
        if (FileSystemEntity.isFileSync(candidate)) {
          found = candidate;
          break;
        }
        if (p.equals(dir, repository) || p.dirname(dir) == dir) break;
        dir = p.dirname(dir);
      }
      if (found == null) {
        final paths = _documentIndex(indexRoots, skip)[p.posix.basename(cited)];
        if (paths != null && paths.length == 1) found = paths.single;
      }
      return located[key] = found;
    }

    Set<String> sectionsOf(String path) => numbered.putIfAbsent(path, () {
      try {
        return definedSectionNumbers(File(path).readAsStringSync());
      } on FileSystemException {
        return const {};
      } on FormatException {
        return const {};
      }
    });

    final out = <RuleFinding>[];
    for (final rel in _repositoryFiles(s)) {
      if (!rel.startsWith(prefix)) continue;
      final inRepo = rel.substring(prefix.length);
      if (excludes.any((g) => g.matches(inRepo))) continue;
      final isDart = inRepo.endsWith('.dart');
      final isMarkdown = inRepo.endsWith('.md');
      if (!isDart && !isMarkdown) continue;
      final text = s.text(rel);
      if (text == null) continue;
      final segments = inRepo.split('/');
      final folders = segments.sublist(0, segments.length - 1);

      if (isMarkdown && headingGlobs.any((g) => g.matches(inRepo))) {
        out.addAll(_headings(rel, text, lookup));
      }

      if (folders.any(skip.contains)) continue;
      final shipped = isDart
          ? folders.any(codeFolders.contains)
          : folders.any(documentFolders.contains) ||
                (documentNames?.hasMatch(segments.last) ?? false);
      if (!shipped) continue;

      final home = sectionHome(text, prose: isMarkdown, syntax: syntax);
      for (final h in home.problems) {
        out.add(
          RuleFinding(
            'docs.section-refs.home',
            h.problem,
            file: rel,
            line: h.line,
            evidence: h.value,
          ),
        );
      }
      final homeFile = home.isFile ? home.document : null;
      final bare = bareSectionReferences(
        text,
        prose: isMarkdown,
        syntax: syntax,
        hasHome: home.document != null,
      );
      final bareLines = {for (final b in bare) b.line};
      for (final b in bare) {
        out.add(
          RuleFinding(
            b.workItem
                ? 'docs.section-refs.work-item'
                : 'docs.section-refs.bare',
            b.workItem
                ? '${b.reference} is introduced by a work item: it indexes a '
                      'plan, not a document a reader can open'
                : '${b.reference} names no document a reader can open: name '
                      'the document it indexes, or say what it means',
            file: rel,
            line: b.line,
            evidence: b.text,
          ),
        );
      }

      final source = s.absolute(rel);
      final citations = isDart
          ? dartSectionCitations(text, home: homeFile)
          : markdownSectionCitations(
              text,
              fileName: segments.last,
              hasSections: definedSectionNumbers(text).isNotEmpty,
              syntax: syntax,
              home: homeFile,
              homeExternal: home.document != null && homeFile == null,
            );
      for (final c in citations) {
        final document = c.document;
        if (document == null) continue;
        final path = locate(document, source);
        if (path == null) continue;
        if (!sectionsOf(path).contains(c.number)) {
          if (p.equals(path, source) && bareLines.contains(c.line)) continue;
          out.add(
            RuleFinding(
              'docs.section-refs.missing-section',
              '$document has no §${c.number}',
              file: rel,
              line: c.line,
              evidence: '$document §${c.number}',
            ),
          );
        } else if (isDart &&
            !crossRepository &&
            !p.isWithin(realRepository, _real(path))) {
          out.add(
            RuleFinding(
              'docs.section-refs.outside',
              '$document §${c.number} is not in this repository: a reader '
                  'of a checkout of it alone cannot follow the citation',
              file: rel,
              line: c.line,
              evidence: '$document §${c.number}',
            ),
          );
        }
      }
    }
    return out;
  }

  static String _real(String path) {
    try {
      return File(path).resolveSymbolicLinksSync();
    } on FileSystemException {
      return path;
    }
  }

  static List<RuleFinding> _headings(
    String rel,
    String text,
    GuidelineLookup lookup,
  ) {
    final out = <RuleFinding>[];
    for (final (line, bracket) in ruleHeadings(text)) {
      final ref = splitSectionReference(bracket);
      if (!ref.name.toLowerCase().endsWith('.md')) continue;
      final file = lookup.resolve(ref.name);
      if (file == null) {
        final elsewhere = lookup.foundByName(ref.name);
        out.add(
          RuleFinding(
            'docs.section-refs.guideline-file',
            elsewhere == null
                ? 'the rule heading names ${ref.name}, which is in no '
                      'guidelines folder of the workspace folder or the '
                      'root, nor among the root\'s documents'
                : 'the rule heading names ${ref.name}, which is not there; '
                      'a file of that name is at '
                      '${p.split(p.relative(elsewhere, from: lookup.root)).join('/')}',
            file: rel,
            line: line,
            evidence: bracket,
          ),
        );
        continue;
      }
      final section = ref.section;
      if (section == null) continue;
      String content;
      try {
        content = File(file).readAsStringSync();
      } on FileSystemException {
        continue;
      } on FormatException {
        continue;
      }
      if (findGuidelineSection(content, section) == null) {
        final where = p.split(p.relative(file, from: lookup.root)).join('/');
        out.add(
          RuleFinding(
            'docs.section-refs.guideline-section',
            '$where has no section § $section',
            file: rel,
            line: line,
            evidence: bracket,
          ),
        );
      }
    }
    return out;
  }
}

/// The tracked `.md` and `.dart` files of the repository of [snapshot]
/// (`git ls-files`: what a reader who clones it receives), relative to the
/// Tom root; the walked files where git cannot answer.
List<String> _repositoryFiles(ScopeSnapshot snapshot) {
  final dir = snapshot.absolute(snapshot.scopePath);
  final prefix = snapshot.scopePath.isEmpty ? '' : '${snapshot.scopePath}/';
  try {
    final r = Process.runSync('git', [
      'ls-files',
      '-z',
      '--',
      '*.md',
      '*.dart',
    ], workingDirectory: dir);
    if (r.exitCode == 0) {
      return [
        for (final name in '${r.stdout}'.split('\u0000'))
          if (name.isNotEmpty) '$prefix$name',
      ];
    }
  } on ProcessException {
    // No git: the walked files stand in.
  }
  return [
    for (final f in snapshot.files)
      if (f.endsWith('.md') || f.endsWith('.dart')) f,
  ];
}
