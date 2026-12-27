/// What `docs.api-names` reads of a document beyond its code spans: the
/// family a span names by its prefix (`TomAnimated*`), the member tables a
/// heading or lead-in gives an owner, the existence tables that say a type
/// is not built, the history sections a document keeps, and the record
/// marker that takes a document out of the member checks.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'dart_type_index.dart';

/// A span naming a family by its prefix: `TomAnimated*`, `TomCupertinoForm…`,
/// `TomN...`. The prefix, or null.
String? familyOf(String span, List<String> ownPrefixes) {
  final m = RegExp(r'^([A-Za-z_]\w*)(?:\*|…|\.\.\.)$').firstMatch(span.trim());
  if (m == null) return null;
  final prefix = m[1]!;
  final own = ownPrefixes.any(
    (pre) => prefix.startsWith(pre) && prefix.length > pre.length,
  );
  return own ? prefix : null;
}

/// Whether a document declares itself a record of a past state: a
/// `<!-- record: <why> -->` comment within its first ten lines. A record
/// names the members of the state it replaced; its member claims are not
/// judged.
bool isRecordDocument(String text) =>
    text.split('\n').take(10).any((l) => l.contains('<!-- record:'));

/// [text] with its history sections blanked, line count kept: a level-2
/// section whose title starts with one of [sections] (any case), except
/// its level-3 subsections whose title starts with one of [keep]. The
/// section's heading stays, and so do the kept subsections'; the others
/// keep only their `#` markers, since a heading there names what was
/// removed (`### \`TomUIGroup\` is gone`).
String blankHistory(
  String text, {
  required List<String> sections,
  List<String> keep = const [],
}) {
  if (sections.isEmpty) return text;
  bool starts(String title, List<String> prefixes) =>
      prefixes.any((x) => title.toLowerCase().startsWith(x.toLowerCase()));
  var inHistory = false, inKept = false;
  final out = <String>[];
  for (final line in text.split('\n')) {
    final heading = RegExp(r'^(#{1,6})\s').firstMatch(line);
    if (line.startsWith('## ')) {
      inHistory = starts(line.substring(3).trim(), sections);
      inKept = false;
      out.add(line);
      continue;
    }
    if (inHistory && line.startsWith('### ')) {
      inKept = starts(line.substring(4).trim(), keep);
    }
    if (!inHistory || inKept) {
      out.add(line);
    } else {
      out.add(heading == null ? '' : heading[1]!);
    }
  }
  return out.join('\n');
}

/// The files a `documents` entry with a `*` in its last segment names
/// (`../completion/tom_core_kernel_*.md`): the files of that folder whose
/// name matches, sorted; nothing when the folder is not there. [folder] is
/// absolute.
List<String> globFiles(String folder, String pattern) {
  final dir = Directory(folder);
  if (!dir.existsSync()) return const [];
  final re = RegExp('^${pattern.split('*').map(RegExp.escape).join('.*')}\$');
  return [
    for (final e in dir.listSync())
      if (e is File && re.hasMatch(p.basename(e.path))) e.path,
  ]..sort();
}

/// The trimmed cells of a Markdown table row (`| a | b |`); none for a
/// row that is a lone `|`.
List<String> tableCells(String row) {
  final t = row.trim();
  if (t.length < 2) return const [];
  final inner = t.substring(1, t.endsWith('|') ? t.length - 1 : t.length);
  return [for (final c in inner.split('|')) c.trim()];
}

/// A member claim a document makes that its owner does not declare.
typedef MemberFault = ({int line, String owner, String member, String how});

/// First header cells that say a table lists members.
const memberTableHeaders = {
  'member', 'members', 'method', 'methods', 'getter', 'getters', 'field', //
  'fields', 'property', 'properties', 'constructor', 'constructors', //
  'static method', 'static methods',
};

const _cellKeywords = {
  'static', 'get', 'set', 'factory', 'const', 'final', 'late', 'abstract', //
  'external', 'covariant', 'async', 'void',
};

final _heading = RegExp(r'^(#{1,6})\s+(.*)$');

/// The types the workspace declares that a heading or lead-in [text] names:
/// any declared type written in a code span, and in prose a name with one
/// of [ownPrefixes]; an annotation (`@TomDbTable`) is no subject.
List<String> namedOwners(
  String text,
  DartTypeIndex index,
  List<String> ownPrefixes,
) {
  bool own(String n) =>
      ownPrefixes.any((pre) => n.startsWith(pre) && n.length > pre.length);
  final names = [
    for (final m in RegExp(r'(?<!@)`([A-Z]\w*)\b[^`]*`').allMatches(text))
      m[1]!,
    for (final m in RegExp(r'(?<![@\w])([A-Z]\w*)\b').allMatches(text))
      if (own(m[1]!)) m[1]!,
  ];
  final out = <String>[];
  for (final n in names) {
    if (index.declares(n) && !out.contains(n)) out.add(n);
  }
  return out;
}

/// The member a member table's first [cell] names for [owner], or null: the
/// last identifier before the parameter list, initialiser or colon, keywords
/// and type arguments left out; `Owner.named` is a named constructor;
/// a capitalised name, a named argument (`cron:`) and an operator are not
/// members.
String? cellMember(String cell, String owner) {
  final m = RegExp(r'`([^`]+)`').firstMatch(cell);
  if (m == null) return null;
  final code = m[1]!.trim();
  if (RegExp(r'^[A-Za-z_]\w*\s*:(\s|$)').hasMatch(code)) return null;
  if (code.split(RegExp(r'\s+')).first == 'operator' ||
      ' $code '.contains(' operator ')) {
    return null;
  }
  var signature = code.split(RegExp(r'[(=:]')).first;
  signature = signature.replaceAll(RegExp(r'<[^<>]*(?:<[^<>]*>[^<>]*)*>'), ' ');
  final words = [
    for (final w in signature.replaceAll('?', ' ').split(RegExp(r'\s+')))
      if (w.isNotEmpty && !_cellKeywords.contains(w)) w,
  ];
  if (words.isEmpty) return null;
  final head = RegExp(
    r'^([A-Za-z_]\w*)(?:\.([A-Za-z_]\w*))?$',
  ).firstMatch(words.last);
  if (head == null) return null;
  final first = head[1]!, second = head[2];
  if (second != null) return first == owner ? second : null;
  if (first[0].toUpperCase() == first[0] && first[0] != '_') return null;
  return first;
}

/// The member tables of [text] (lines 1-based) judged against their owners:
/// a table whose first header cell lists members (`Member`, `Method`, ...)
/// belongs to every type the paragraph (or code block) introducing it
/// names, together with the types the nearest heading naming one names. A
/// row passes when any owner declares its name — as a member, a
/// constructor parameter, or a top-level name of the owner's package — and
/// is not judged when an owner's closure leaves the workspace and the SDK.
List<MemberFault> memberTableFaults(
  String text,
  DartTypeIndex index,
  List<String> ownPrefixes,
) {
  final out = <MemberFault>[];
  final headings = <(int, List<String>)>[];
  var paragraph = <String>[], current = <String>[];
  var inFence = false, inTable = false;
  List<String>? owners;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final stripped = line.trim();
    if (stripped.startsWith('```')) {
      inFence = !inFence;
      if (inFence) current = [];
      continue;
    }
    if (inFence) {
      // A code block directly above a table is its lead-in.
      current.add(stripped);
      continue;
    }
    final h = _heading.firstMatch(line);
    if (h != null) {
      final level = h[1]!.length;
      while (headings.isNotEmpty && headings.last.$1 >= level) {
        headings.removeLast();
      }
      headings.add((level, namedOwners(h[2]!, index, ownPrefixes)));
      inTable = false;
      paragraph = [];
      current = [];
      continue;
    }
    if (!stripped.startsWith('|')) {
      if (inTable) paragraph = [];
      if (stripped.isEmpty) {
        if (current.isNotEmpty) {
          paragraph = current;
          current = [];
        }
      } else {
        current.add(stripped);
      }
      inTable = false;
      continue;
    }
    final cells = tableCells(stripped);
    if (!inTable) {
      inTable = true;
      owners = null;
      final first = cells.isEmpty
          ? ''
          : cells.first.replaceAll('*', '').trim().toLowerCase();
      if (memberTableHeaders.contains(first)) {
        final candidates = namedOwners(
          (current.isNotEmpty ? current : paragraph).join(' '),
          index,
          ownPrefixes,
        );
        for (final (_, named) in headings.reversed) {
          if (named.isEmpty) continue;
          candidates.addAll(named.where((n) => !candidates.contains(n)));
          break;
        }
        owners = candidates.isEmpty ? null : candidates;
      }
      paragraph = [];
      current = [];
      continue;
    }
    final tableOwners = owners;
    if (tableOwners == null || RegExp(r'^[|\-: ]+$').hasMatch(stripped)) {
      continue;
    }
    final judged = [
      for (final o in tableOwners) (o, cellMember(cells.first, o)),
    ];
    if (judged.every((j) => j.$2 == null)) continue;
    final visible = [for (final o in tableOwners) index.closure(o)];
    if (visible.any((v) => v == null)) continue;
    var found = false;
    for (var k = 0; k < judged.length; k++) {
      final (o, m) = judged[k];
      if (m == null) continue;
      if (visible[k]!.contains(m) ||
          index.parameters(o).contains(m) ||
          index.topLevelOfOwner(o).contains(m)) {
        found = true;
        break;
      }
    }
    if (found) continue;
    final (owner, member) = judged.firstWhere((j) => j.$2 != null);
    final others = [
      for (final o in tableOwners)
        if (o != owner) o,
    ];
    out.add((
      line: i + 1,
      owner: owner,
      member: member!,
      how: others.isEmpty
          ? 'member table'
          : 'member table; also checked ${others.join(', ')}',
    ));
  }
  return out;
}

/// Header labels whose column answers "does this exist?"; `Status` is not
/// one: a status column carries workflow states.
const existenceHeaders = {
  'implemented',
  'ships',
  'exists',
  'built',
  'available',
  'wrapped',
};

final _denial = RegExp(
  r'^(no\b|no$|none\b|not\b|never\b|planned\b|todo\b|pending\b'
  r'|unimplemented\b|missing\b|❌|:x:)',
  caseSensitive: false,
);

/// An existence claim the code denies.
typedef DeniedClaim = ({int line, String name, String verdict, String header});

/// The rows of [text]'s existence tables (a header cell among
/// [existenceHeaders]) whose cell there opens with a denial (`No`,
/// `Planned`, `❌`, emphasis and backticks stripped) while a name of
/// [ownPrefixes] in a code span of the row's first cell is a type the
/// workspace declares ([isType]).
List<DeniedClaim> deniedClaims(
  String text,
  List<String> ownPrefixes,
  bool Function(String) isType,
) {
  final out = <DeniedClaim>[];
  int? column;
  var header = '';
  String plain(String c) => c.replaceAll(RegExp(r'[*_`]'), '').trim();
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final stripped = lines[i].trim();
    if (!stripped.startsWith('|')) {
      column = null;
      continue;
    }
    if (RegExp(r'^\|[\s:|-]+\|$').hasMatch(stripped)) continue;
    final row = tableCells(stripped);
    final col = column;
    if (col == null) {
      for (var k = 0; k < row.length; k++) {
        if (existenceHeaders.contains(plain(row[k]).toLowerCase())) {
          column = k;
          header = plain(row[k]);
          break;
        }
      }
      // A header without such a column: no claims until the table ends.
      column ??= -1;
      continue;
    }
    if (col < 0 || col >= row.length || row.isEmpty) continue;
    final verdict = plain(row[col]);
    if (!_denial.hasMatch(verdict)) continue;
    for (final m in RegExp(r'`(\w+)`').allMatches(row.first)) {
      final name = m[1]!;
      final own = ownPrefixes.any(
        (pre) => name.startsWith(pre) && name.length > pre.length,
      );
      if (own && isType(name)) {
        out.add((line: i + 1, name: name, verdict: verdict, header: header));
      }
    }
  }
  return out;
}
