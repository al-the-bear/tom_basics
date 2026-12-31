/// Ids of a family cited in a corpus resolve to a row of a register table: the
/// library behind `docs.register-ids`.
///
/// ## Why this exists
///
/// A citation that cannot be looked up promises a referent that does not
/// exist, and is always a defect. Ids of a family (the TomSpecs editor's open
/// ends, `OE-3a`) are cited from **shipped source** — comments in a project's
/// `lib/` and `test/`, notes in `pubspec.yaml` and `buildkit.yaml` — as durable
/// handles on seams and drop-in points. "Fill the marked call site; that is
/// `OE-3a`" is only worth writing if `OE-3a` can be looked up in its register.
///
/// The TomSpecs register was once two quest documents. Consolidating the
/// editor specification deleted them without folding them in, and 71 citations
/// across 16 distinct ids went on pointing at nothing for as long as nobody
/// happened to try one. The rule makes the next such deletion fail a check.
///
/// ## The register
///
/// A section of a Markdown document (found by its heading title, at whatever
/// level and number) holding a table: a row defines the id in its **first
/// inline-code span**. The section ends at the next heading of its level or
/// above.
///
/// ## Direction
///
/// **One direction only: cited → defined.** A register keeps rows nothing
/// cites any more: an id is allocated once and never reused, so a retired row
/// is what reserves its number. Checking the reverse direction would turn that
/// invariant into a failure.
///
/// ## What it does *not* do
///
/// It checks that a citation **resolves**, never that the sentence around it
/// is still true. The mechanical half is the half that decays silently.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// The id suffix after the family's prefix: a number, optionally suffixed by a
/// single letter for a sub-item (`1a`, `24a`).
const String defaultRegisterIdSuffix = '[0-9]{1,3}[a-z]?';

/// Extensions scanned when a citing root is a folder.
///
/// An allow-list, not a deny-list: a build folder can hold `.dill` snapshots
/// that contain the byte sequence `OE-3` inside unrelated data, and reporting
/// those as citations would be worse than missing a citation in a file type
/// nobody writes prose in.
const registerScannedExtensions = {'.dart', '.md', '.yaml', '.yml', '.json'};

/// Folder names never descended into: generated or downloaded, never authored.
const registerSkippedDirectories = {
  'build',
  '.dart_tool',
  '.git',
  'generated-doc',
  'node_modules',
};

/// An id family: its [prefix] (`OE-`) and the [suffix] pattern after it.
class IdFamily {
  /// A family of ids `<prefix><suffix>`.
  IdFamily(this.prefix, {this.suffix = defaultRegisterIdSuffix})
    : _inText = RegExp('\\b${RegExp.escape(prefix)}($suffix)\\b'),
      _whole = RegExp('^${RegExp.escape(prefix)}(?:$suffix)\$');

  /// The prefix every id starts with, e.g. `OE-`.
  final String prefix;

  /// The pattern of the rest of the id.
  final String suffix;

  final RegExp _inText;
  final RegExp _whole;

  /// Every id of the family in [line]: matched in raw text, because source
  /// comments write the id bare (`// OE-3a: the live render drops in here`).
  Iterable<String> idsIn(String line) =>
      _inText.allMatches(line).map((m) => m.group(0)!);

  /// Whether [token] is one whole id of the family.
  bool isWholeId(String token) => _whole.hasMatch(token);
}

/// The ids a register defines, in the order its table declares them.
class IdRegister {
  const IdRegister._(this.ids, this.sourcePath, this.duplicates);

  /// The ids the register's table defines.
  final Set<String> ids;

  /// The document holding the register.
  final String sourcePath;

  /// Ids defined by more than one row: an id names one thing only.
  final List<String> duplicates;

  /// Whether the register defines [id].
  bool defines(String id) => ids.contains(id);

  /// How many ids the register defines.
  int get length => ids.length;

  /// Reads the register in the section of [markdown] titled [section] (the
  /// heading text after its number, if any, equal to [section] or starting
  /// with it at a word boundary); throws [StateError] when no such heading
  /// exists.
  static IdRegister parse(
    String markdown, {
    required String path,
    required String section,
    required IdFamily family,
  }) {
    final heading = RegExp(
      r'^(#{1,6})\s+(?:[0-9]+(?:\.[0-9]+)*\.?\s+)?(.*?)\s*$',
    );
    final lines = markdown.split('\n');
    var start = -1;
    var level = 0;
    for (var i = 0; i < lines.length; i++) {
      final m = heading.firstMatch(lines[i]);
      if (m != null && _titled(m.group(2)!, section)) {
        start = i;
        level = m.group(1)!.length;
        break;
      }
    }
    if (start < 0) {
      throw StateError(
        'no "$section" heading found in $path — the register has been '
        'renamed, moved or removed.',
      );
    }
    final ids = <String>{};
    final duplicates = <String>[];
    for (var i = start + 1; i < lines.length; i++) {
      final line = lines[i];
      final m = heading.firstMatch(line);
      if (m != null && m.group(1)!.length <= level) break;
      if (!line.trimLeft().startsWith('|')) continue;
      final id = firstInlineCodeOf(line);
      if (id == null || !family.isWholeId(id)) continue;
      if (!ids.add(id)) duplicates.add(id);
    }
    return IdRegister._(ids, path, duplicates);
  }

  /// Reads the register of the document at [path].
  static IdRegister read(
    String path, {
    required String section,
    required IdFamily family,
  }) => parse(
    File(path).readAsStringSync(),
    path: path,
    section: section,
    family: family,
  );
}

/// Whether a heading's [title] is [section]: equal to it, or starting with it
/// at a word boundary (`Open-Ends Register (\`OE-\` ids)` is titled
/// `Open-Ends Register`).
bool _titled(String title, String section) =>
    title == section ||
    (title.startsWith(section) &&
        !RegExp(r'\w').hasMatch(title[section.length]));

/// The text of the first inline-code span of [line], or null.
String? firstInlineCodeOf(String line) =>
    RegExp(r'`([^`\n]{1,80})`').firstMatch(line)?.group(1)?.trim();

/// One cited id and whether the register defines it.
class IdCitation {
  /// A citation of [id] at [file]:[line].
  const IdCitation({
    required this.id,
    required this.file,
    required this.line,
    required this.defined,
  });

  /// The id cited.
  final String id;

  /// The citing file.
  final String file;

  /// The line, 1-based.
  final int line;

  /// Whether the register defines the id.
  final bool defined;

  /// A citation the register does not define.
  bool get isViolation => !defined;
}

/// Every id of [family] cited in [text].
///
/// In the register's own document a table row does not cite the id it
/// defines (its first inline-code span); other ids on the row, and prose
/// outside the table, are citations.
List<IdCitation> findIdCitations(
  String text, {
  required String path,
  required IdRegister register,
  required IdFamily family,
  bool inRegisterDocument = false,
}) {
  final citations = <IdCitation>[];
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final skip = inRegisterDocument && line.trimLeft().startsWith('|')
        ? firstInlineCodeOf(line)
        : null;
    var suppressed = skip != null && family.isWholeId(skip);
    for (final id in family.idsIn(line)) {
      if (suppressed && id == skip) {
        // Only the first occurrence is the definition; a row that cites another
        // id in its prose ("superseded with `OE-24`") is checked normally.
        suppressed = false;
        continue;
      }
      citations.add(
        IdCitation(
          id: id,
          file: path,
          line: i + 1,
          defined: register.defines(id),
        ),
      );
    }
  }
  return citations;
}

/// What a scan of a corpus found.
class IdCitationReport {
  /// The [citations] of [fileCount] files against [register].
  const IdCitationReport({
    required this.citations,
    required this.fileCount,
    required this.register,
  });

  /// Every citation found.
  final List<IdCitation> citations;

  /// How many files were read.
  final int fileCount;

  /// The register they were checked against.
  final IdRegister register;

  /// The citations the register does not define.
  List<IdCitation> get violations => [
    for (final c in citations)
      if (c.isViolation) c,
  ];

  /// The distinct ids cited.
  Set<String> get citedIds => {for (final c in citations) c.id};

  /// No undefined citation and no duplicated register row.
  bool get isClean => violations.isEmpty && register.duplicates.isEmpty;
}

/// Checks every id of [family] cited under [roots] (folders, read for the
/// [registerScannedExtensions], or files) against [register]; throws
/// [ArgumentError] for a root that does not exist.
IdCitationReport checkIdCitations({
  required List<String> roots,
  required IdRegister register,
  required IdFamily family,
}) {
  final files = <String>[];
  for (final root in roots) {
    final dir = Directory(root);
    if (dir.existsSync()) {
      files.addAll(_scannableFilesIn(dir));
      continue;
    }
    final file = File(root);
    if (file.existsSync()) {
      files.add(file.path);
      continue;
    }
    throw ArgumentError.value(root, 'roots', 'citing root not found');
  }
  files.sort();
  final citations = <IdCitation>[];
  for (final path in files) {
    citations.addAll(
      findIdCitations(
        File(path).readAsStringSync(),
        path: path,
        register: register,
        family: family,
        inRegisterDocument: p.equals(path, register.sourcePath),
      ),
    );
  }
  return IdCitationReport(
    citations: citations,
    fileCount: files.length,
    register: register,
  );
}

List<String> _scannableFilesIn(Directory dir) {
  final found = <String>[];
  for (final entity in dir.listSync()) {
    if (entity is Directory) {
      if (registerSkippedDirectories.contains(p.basename(entity.path))) {
        continue;
      }
      found.addAll(_scannableFilesIn(entity));
    } else if (entity is File &&
        registerScannedExtensions.contains(p.extension(entity.path))) {
      found.add(entity.path);
    }
  }
  return found;
}
