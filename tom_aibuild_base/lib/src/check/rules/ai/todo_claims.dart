/// Self-descriptions in a todo file's header, checked against its own todos
/// (ported from `_ai/schemas/todo_claims.py`, pass 3 of the guard).
///
/// A todo file may open with an `ACTIVE SET:` block naming how many todos are
/// open, which id series they fall into and which ids are blocked. Every one
/// of those is a claim about the parsed document below it and can be
/// recomputed; a YAML comment is not part of the parsed document, so neither
/// the schema nor the reference pass ever sees it. The header is the first
/// thing a session reads to orient itself, so a stale one mis-directs work
/// before any other check runs.
///
/// Only structured claims are read: the count, the series word, the id
/// ranges of the enumeration and the blocked sentence, by anchored regexes.
/// The authored prose around them is left alone.
///
/// An `ACTIVE SET` line the regexes cannot read is a finding
/// (`no-checkable-claim`), never silence: a header edited into prose would
/// otherwise stop being checked and look exactly like a clean run.
///
/// [repairHeader] is the guard's `--fix`: it writes the recomputable values
/// back by rewriting the spans the reader matched, so the writer is the
/// reader run backwards. It is a pure function; the rule never writes.
///
/// Where Python and Dart differ, the port mirrors Python: `\s`, `strip()` and
/// `splitlines()` use Python's whitespace and line-break sets; regex group
/// offsets are computed from contiguous capture groups (Dart has no
/// `m.start(name)`); the case-insensitive patterns run in Unicode mode so
/// `ſ` / `K` fold as in Python. Known residue: Python's `\d` also matches
/// non-ASCII decimal digits (here ASCII only), and Python folds `ı` / `İ`
/// to `i` under IGNORECASE where Unicode simple folding does not.
library;

import 'dart:io';

import 'package:collection/collection.dart';

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../../rule.dart';
import 'ai_support.dart';

// --- Python string semantics ------------------------------------------------

/// Python's `str.isspace()` / regex `\s` set, as a character class body.
const _pyWs =
    r'\t\n\x0b\x0c\r\x1c-\x1f \x85\xa0  -   '
    r'  　';

final _pyWsRun = RegExp('^[$_pyWs]+');
final _pyWsTail = RegExp('[$_pyWs]+\$');

String _lstrip(String s) => s.replaceFirst(_pyWsRun, '');
String _strip(String s) => _lstrip(s).replaceFirst(_pyWsTail, '');

const _lineBreaks = {
  0x0a, 0x0b, 0x0c, 0x0d, 0x1c, 0x1d, 0x1e, 0x85, 0x2028, 0x2029, //
};

/// Python's `str.splitlines(keepends=True)`.
List<String> _splitLinesKeep(String text) {
  const breaks = _lineBreaks;
  final out = <String>[];
  var start = 0;
  var i = 0;
  while (i < text.length) {
    final c = text.codeUnitAt(i);
    if (breaks.contains(c)) {
      var end = i + 1;
      if (c == 0x0d && end < text.length && text.codeUnitAt(end) == 0x0a) {
        end++;
      }
      out.add(text.substring(start, end));
      start = end;
      i = end;
    } else {
      i++;
    }
  }
  if (start < text.length) out.add(text.substring(start));
  return out;
}

/// Python's `str.splitlines()`: every line break removed, not only the
/// three `_splitEol` knows.
List<String> _splitLines(String text) => [
  for (final l in _splitLinesKeep(text))
    l.endsWith('\r\n')
        ? l.substring(0, l.length - 2)
        : l.isNotEmpty && _lineBreaks.contains(l.codeUnitAt(l.length - 1))
        ? l.substring(0, l.length - 1)
        : l,
];

bool _truthy(Object? v) => switch (v) {
  null => false,
  bool b => b,
  num n => n != 0,
  String s => s.isNotEmpty,
  Iterable<Object?> l => l.isNotEmpty,
  Map<Object?, Object?> m => m.isNotEmpty,
  _ => true,
};

/// Python's `str()` of a scalar.
String _pyStr(Object? v) => switch (v) {
  null => 'None',
  true => 'True',
  false => 'False',
  _ => '$v',
};

bool _isUpperChar(String c) => c == c.toUpperCase() && c != c.toLowerCase();

/// Python's `str.isupper()`: at least one cased character, none lowercase.
bool _isUpper(String s) {
  var cased = false;
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    if (c.toUpperCase() == c.toLowerCase()) continue;
    if (!_isUpperChar(c)) return false;
    cased = true;
  }
  return cased;
}

bool _isDigits(String s) => s.isNotEmpty && RegExp(r'^[0-9]+$').hasMatch(s);

String _capitalize(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1).toLowerCase();

String _repr(String s) => s.contains("'") && !s.contains('"') ? '"$s"' : "'$s'";

// --- The reader ---------------------------------------------------------------

/// The block's opening line. Present while the anchor does not match is
/// `no-checkable-claim`.
const claimsMarker = 'ACTIVE SET';

/// The anchor. The count and the series word are independent claims. The noun
/// is captured (`1 todo`) because every series drains through one open todo,
/// and demanding the plural made that state unwritable.
final _anchor = RegExp(
  '(ACTIVE SET:[$_pyWs]*)(?<count>[0-9]+)([$_pyWs]+)(?<noun>todos?)'
  '([$_pyWs]+in[$_pyWs]+)(?<series>[A-Za-z0-9]+)'
  '[$_pyWs]+independent[$_pyWs]+series',
  caseSensitive: false,
  unicode: true,
);

/// An id token starts lowercase or with a two-digit phase-group prefix: a
/// wrapped prose line (`DECISION — ...`, `2026 — ...`, `1. ...`) is not an
/// entry. `gap` holds the dash column the continuations are indented to.
const _idToken = r'(?:[a-z][A-Za-z0-9]*|[0-9]{2}[a-z]?(?:_[a-z][A-Za-z0-9]*)?)';
const _idItem = '$_idToken(?:\\.\\.$_idToken)?';
final _seriesEntry = RegExp(
  '^([$_pyWs]+)(?<ids>$_idItem(?:[$_pyWs]*,[$_pyWs]*$_idItem)*)'
  '(?<gap>[$_pyWs]+)(?<dash>[—–-])[$_pyWs]',
);

/// Python's `SERIES_ENTRY.match`, exposed for the tests.
bool seriesEntryMatches(String body) => _seriesEntry.hasMatch(body);

/// The prose lane: candidates shallower than this are prose whatever their
/// shape.
const entryMinIndent = 2;

final _nothingBlocked = RegExp(
  'NOTHING IS BLOCKED',
  caseSensitive: false,
  unicode: true,
);
final _onlyBlocked = RegExp(
  '(`?)(?<id>[A-Za-z0-9_äñößü-]+)`?[$_pyWs]+is the ONLY blocked id',
  caseSensitive: false,
  unicode: true,
);

/// Written out because the block writes them out; a twenty-first reads as
/// `no-checkable-claim`. `zero` because a set drains to nothing.
const wordNumbers = {
  'zero': 0, 'one': 1, 'two': 2, 'three': 3, 'four': 4, 'five': 5, //
  'six': 6, 'seven': 7, 'eight': 8, 'nine': 9, 'ten': 10, 'eleven': 11,
  'twelve': 12, 'thirteen': 13, 'fourteen': 14, 'fifteen': 15,
  'sixteen': 16, 'seventeen': 17, 'eighteen': 18, 'nineteen': 19,
  'twenty': 20,
};

final _wordsByNumber = {for (final e in wordNumbers.entries) e.value: e.key};

/// A todo in one of these is finished; everything else is open.
const _closedStatuses = {'completed', 'cancelled'};

/// Where the id stem ends: `<baseId>_<datecode>-<description>`.
final _baseIdSplit = RegExp('[_-]');

/// What a header asserts about its file, in recomputable form.
class Claims {
  const Claims({
    this.count,
    this.seriesCount,
    this.seriesIds,
    this.blocked,
    this.readable = false,
  });

  final int? count;

  /// (the claimed series word, the entries actually enumerated).
  final (int, int)? seriesCount;

  /// The base ids the enumeration names.
  final Set<String>? seriesIds;

  /// The ids the header says are blocked; null when it does not say.
  final Set<String>? blocked;
  final bool readable;
}

/// The comment lines above the `todos:` key, with the `#` removed. Comments
/// between todos annotate the item below them, not the file.
List<String> headerLines(String text) {
  final out = <String>[];
  for (final line in _splitLines(text)) {
    if (line.startsWith('todos:')) break;
    final stripped = _lstrip(line);
    if (stripped.startsWith('#')) out.add(stripped.substring(1));
  }
  return out;
}

/// The `ACTIVE SET` paragraph, to the next blank comment: the archived
/// roll-call below it is styled like the live enumeration.
List<String>? _block(List<String> lines) {
  final start = lines.indexWhere((l) => l.contains(claimsMarker));
  if (start < 0) return null;
  var end = lines.length;
  for (var i = start + 1; i < lines.length; i++) {
    if (_strip(lines[i]).isEmpty) {
      end = i;
      break;
    }
  }
  return lines.sublist(start, end);
}

/// A series entry as [seriesEntries] reads it.
class SeriesEntry {
  SeriesEntry._(this.position, RegExpMatch m)
    : ids = m.namedGroup('ids')!,
      gap = m.namedGroup('gap')!,
      idsStart = m.group(1)!.length;

  /// Its index among the bodies it was read from.
  final int position;
  final String ids;
  final String gap;
  final int idsStart;
  int get gapEnd => idsStart + ids.length + gap.length;
}

/// The entries of a block, not its prose: the id-list-then-dash shape, the
/// lexical id rule, and the position — the candidates at the shallowest
/// indent past the prose lane (prose above is shallower, wrapped
/// continuations deeper). The one place this is decided; reader and writer
/// both call it, so a misparse cannot be written back by `--fix`.
List<SeriesEntry> seriesEntries(List<String> bodies) {
  final candidates = <(SeriesEntry, int)>[];
  for (var pos = 0; pos < bodies.length; pos++) {
    final body = bodies[pos];
    final m = _seriesEntry.firstMatch(body);
    if (m == null) continue;
    final indent = body.length - _lstrip(body).length;
    if (indent >= entryMinIndent) {
      candidates.add((SeriesEntry._(pos, m), indent));
    }
  }
  if (candidates.isEmpty) return [];
  final column = candidates.map((c) => c.$2).min;
  return [
    for (final c in candidates)
      if (c.$2 == column) c.$1,
  ];
}

/// `qrc1..qrc7` -> the seven base ids; `qr9, qr10` -> the two. A range whose
/// ends disagree on the stem stays literal, so the set comparison reports it.
List<String> expandIds(String spec) {
  final out = <String>[];
  for (var part in spec.split(',')) {
    part = _strip(part);
    final at = part.indexOf('..');
    if (at < 0) {
      out.add(part);
      continue;
    }
    final lo = part.substring(0, at);
    final hi = part.substring(at + 2);
    final (loStem, loN) = _splitNumber(lo);
    final (hiStem, hiN) = _splitNumber(hi);
    if (loStem != hiStem || loN == null || hiN == null || hiN < loN) {
      out.addAll([lo, hi]);
      continue;
    }
    for (var n = loN; n <= hiN; n++) {
      out.add('$loStem$n');
    }
  }
  return out;
}

final _numbered = RegExp(
  r'^(?<stem>(?:[0-9]{2}[a-z]?_)?[A-Za-z][A-Za-z0-9]*?)(?<n>[0-9]+)\n?$',
);

(String, int?) _splitNumber(String token) {
  final m = _numbered.firstMatch(token);
  if (m == null) return (token, null);
  return (m.namedGroup('stem')!, int.parse(m.namedGroup('n')!));
}

/// The claims a header makes, or null when it makes none; `readable: false`
/// when the marker is there but the anchor or the enumeration cannot be read.
Claims? parseHeader(String text) {
  final lines = headerLines(text);
  final block = _block(lines);
  if (block == null) return null;

  final flat = block.map(_strip).join(' ');
  final anchor = _anchor.firstMatch(flat);
  if (anchor == null) return const Claims();

  final word = anchor.namedGroup('series')!.toLowerCase();
  var seriesCount = wordNumbers[word];
  if (seriesCount == null && _isDigits(word)) seriesCount = int.parse(word);
  if (seriesCount == null) return const Claims();

  final matched = seriesEntries(block);
  final entries = matched.length;
  final ids = [for (final m in matched) ...expandIds(m.ids)];
  // An empty enumeration is a parse failure unless zero was claimed: then it
  // is exactly what the claim predicts.
  if (entries == 0 && seriesCount != 0) return const Claims();

  return Claims(
    count: int.parse(anchor.namedGroup('count')!),
    seriesCount: (seriesCount, entries),
    // A phase-group entry may list single stems of its group; the claim is
    // about the group, which is what `baseId` makes of both sides.
    seriesIds: {for (final i in ids) baseId(i)!},
    blocked: _blockedClaim(lines.map(_strip).join(' ')),
    readable: true,
  );
}

Set<String>? _blockedClaim(String flat) {
  final only = _onlyBlocked.firstMatch(flat);
  if (only != null) return {only.namedGroup('id')!};
  if (_nothingBlocked.hasMatch(flat)) return <String>{};
  return null;
}

/// The todos a header's `ACTIVE SET` is about.
List<Map<Object?, Object?>> openTodos(Object? data) {
  if (data is! Map) return const [];
  final todos = data['todos'];
  if (todos is! List) return const [];
  return [
    for (final t in todos)
      if (t is Map && !_closedStatuses.contains(t['status'])) t,
  ];
}

/// The series stem of an id: everything before the first `_` or `-`.
String? baseId(Object? todoId) {
  if (!_truthy(todoId)) return todoId is String ? todoId : null;
  final s = '$todoId';
  final at = s.indexOf(_baseIdSplit);
  return at < 0 ? s : s.substring(0, at);
}

String? _idOf(Map<Object?, Object?> t) {
  final id = t['id'];
  return id == null ? null : '$id';
}

/// Blocked by status or by a declared edge — the header claims either.
bool _isBlocked(Map<Object?, Object?> t) =>
    t['status'] == 'blocked' || _truthy(t['blocked_by']);

String _named(Iterable<String?> ids) {
  if (ids.isEmpty) return '(none)';
  final sorted = [for (final i in ids) _pyStr(i)]..sort();
  return sorted.join(', ');
}

bool _sameSet(Set<Object?> a, Set<Object?> b) =>
    a.length == b.length && a.containsAll(b);

/// The claim defects of one file.
void checkClaimsFile(
  String path,
  String text,
  Object? data,
  List<AiFinding> findings,
) {
  final claims = parseHeader(text);
  if (claims == null) return;
  if (!claims.readable) {
    findings.add(
      AiFinding(
        'no-checkable-claim',
        path,
        detail:
            'the header has an ACTIVE SET line whose count, series or '
            'enumeration cannot be read -- it claims something and nothing '
            'can check it. Restore the `ACTIVE SET: <n> todos in <word> '
            'independent series` form, or remove the line',
      ),
    );
    return;
  }

  final todos = openTodos(data);
  final (claimedWord, entries) = claims.seriesCount!;

  if (claims.count != todos.length) {
    findings.add(
      AiFinding(
        'claim-count',
        path,
        target: '${claims.count}',
        detail:
            'header claims ${claims.count} open todos; the file has '
            '${todos.length}',
      ),
    );
  }

  if (claimedWord != entries) {
    findings.add(
      AiFinding(
        'claim-series-count',
        path,
        target: '$claimedWord',
        detail:
            'header claims $claimedWord series and then enumerates $entries',
      ),
    );
  }

  final actualIds = {
    for (final t in todos)
      if (_truthy(t['id'])) baseId(t['id'])!,
  };
  final missing = actualIds.difference(claims.seriesIds!);
  final extra = claims.seriesIds!.difference(actualIds);
  if (missing.isNotEmpty || extra.isNotEmpty) {
    findings.add(
      AiFinding(
        'claim-series-set',
        path,
        detail:
            'the enumerated series do not match the open todos: '
            'open but unlisted ${_named(missing)}; '
            'listed but nothing open ${_named(extra)}',
      ),
    );
  }

  final blocked = claims.blocked;
  if (blocked != null) {
    final actualBlocked = {
      for (final t in todos)
        if (_isBlocked(t)) _idOf(t),
    };
    // The header writes the stem or the full id interchangeably.
    final stems = {for (final i in actualBlocked) baseId(i)};
    if (!_sameSet(blocked, actualBlocked) && !_sameSet(blocked, stems)) {
      findings.add(
        AiFinding(
          'claim-blocked',
          path,
          target: _named(blocked),
          detail:
              'header claims blocked ${_named(blocked)}; '
              'actually blocked ${_named(actualBlocked)}',
        ),
      );
    }
  }
}

/// An `-archived` / `-deleted` sibling: its todos are on no board.
bool _terminalFile(String path) {
  final name = path.split('/').last;
  final first = name.split('.').first;
  return first.endsWith('-archived') || first.endsWith('-deleted');
}

/// A process runs on the todo: a process with prompts whose bottom level has
/// not completed, or a state-only process's entry (`status`).
bool _heldByProcess(Map<Object?, Object?> todo) {
  final processes = todo['processes'];
  if (processes is! List) return false;
  for (final entry in processes) {
    if (entry is! Map) continue;
    final position = entry['position'];
    final levels = position is Map ? position['levels'] : null;
    if (levels is List && levels.isNotEmpty) {
      final first = levels.first;
      if (!(first is Map && first['completed'] == true)) return true;
    } else if (entry['status'] != null) {
      return true;
    }
  }
  return false;
}

/// An `in-progress` todo the file has moved on without: it belongs to a
/// concurrent session and must not be taken, so a stale one silently removes
/// a startable item from the board.
///
/// Narrow on purpose: only a todo with its own `updated` strictly older than
/// the file's. A todo with no `updated` predates the field and is not
/// reported (that would flag the dialect, not the defect). A todo in a
/// terminal sibling, or held by a process, is no claim on the board.
void checkStaleInProgress(String path, Object? data, List<AiFinding> findings) {
  if (data is! Map || _terminalFile(path)) return;
  final fileUpdated = data['updated'];
  if (!_truthy(fileUpdated)) return;
  final todos = data['todos'];
  if (todos is! List) return;
  for (final todo in todos) {
    if (todo is! Map || todo['status'] != 'in-progress') continue;
    if (_heldByProcess(todo)) continue;
    final updated = todo['updated'];
    if (_truthy(updated) &&
        _pyStr(updated).compareTo(_pyStr(fileUpdated)) < 0) {
      findings.add(
        AiFinding(
          'claim-stale-in-progress',
          path,
          todoId: _idOf(todo),
          field: 'status',
          target: 'in-progress',
          detail:
              'in-progress since ${_pyStr(updated)}, but the file was updated '
              '${_pyStr(fileUpdated)} -- either it is being worked on and '
              'should say so, or it is abandoned and blocks nobody\'s pickup '
              'while looking like it does',
        ),
      );
    }
  }
}

/// Every claim defect, in a stable order. [texts] and [data] are keyed by
/// path; a path with data but no text is not claim-checked.
List<AiFinding> checkClaimsCorpus(
  Map<String, String> texts,
  Map<String, Object?> data,
) {
  final findings = <AiFinding>[];
  for (final path in data.keys.toList()..sort()) {
    final d = data[path];
    final text = texts[path];
    if (text != null) checkClaimsFile(path, text, d, findings);
    checkStaleInProgress(path, d, findings);
  }
  mergeSort(
    findings,
    compare: (a, b) {
      final k = a.kind.compareTo(b.kind);
      if (k != 0) return k;
      final pa = a.path ?? 'None', pb = b.path ?? 'None';
      final pc = pa.compareTo(pb);
      if (pc != 0) return pc;
      return (a.todoId ?? '').compareTo(b.todoId ?? '');
    },
  );
  return findings;
}

/// [checkClaimsCorpus] over the files of [corpus] that parse.
List<AiFinding> checkClaims(AiCorpus corpus) =>
    checkClaimsCorpus(corpus.texts, corpus.data);

/// All of them: every kind is an inconsistency between a file and itself,
/// repairable in that file, so there is no tolerated tier.
List<AiFinding> claimsBlocking(List<AiFinding> findings) => List.of(findings);

/// Count per kind.
Map<String, int> summarizeClaims(List<AiFinding> findings) {
  final out = <String, int>{};
  for (final f in findings) {
    out[f.kind] = (out[f.kind] ?? 0) + 1;
  }
  return out;
}

// --- The writer -------------------------------------------------------------
//
// It rewrites the spans the reader matched (the count, the noun, the series
// word, each entry's id list, the id inside the blocked sentence), so it
// cannot come to a different conclusion about what a claim is. A value
// inside an authored sentence can be rewritten; the sentence cannot: a
// series appearing or vanishing, or the blocked sentence changing form, is
// returned as a note. Style is read from the entry being rewritten.

(String, String) _splitEol(String line) {
  for (final eol in const ['\r\n', '\n', '\r']) {
    if (line.endsWith(eol)) {
      return (line.substring(0, line.length - eol.length), eol);
    }
  }
  return (line, '');
}

String? _commentBody(String body) {
  final stripped = _lstrip(body);
  return stripped.startsWith('#') ? stripped.substring(1) : null;
}

String _splice(String text, int start, int end, String replacement) =>
    text.substring(0, start) + replacement + text.substring(end);

void _setComment(List<String> bodies, int i, String comment) {
  final body = bodies[i];
  final old = _commentBody(body)!;
  bodies[i] = body.substring(0, body.length - old.length) + comment;
}

/// Rewrites the header's recomputable values: `(text, notes)`, the notes
/// naming every wrong claim that was NOT written (what a human still has to
/// author). The original line endings are kept.
(String, List<String>) repairHeader(String text, Object? data) {
  final claims = parseHeader(text);
  if (claims == null) return (text, const []);
  if (!claims.readable) {
    return (
      text,
      [
        'the ACTIVE SET line cannot be read, so none of its '
            'values could be recomputed -- restore the '
            '`ACTIVE SET: <n> todos in <word> independent series` '
            'form by hand',
      ],
    );
  }

  final bodies = <String>[];
  final eols = <String>[];
  for (final line in _splitLinesKeep(text)) {
    final (body, eol) = _splitEol(line);
    bodies.add(body);
    eols.add(eol);
  }

  final header = <int>[];
  for (var i = 0; i < bodies.length; i++) {
    if (bodies[i].startsWith('todos:')) break;
    if (_commentBody(bodies[i]) != null) header.add(i);
  }

  final block = _rawBlock(bodies, header);
  if (block == null) return (text, const []);

  final notes = <String>[];
  final todos = openTodos(data);
  _fixSeries(bodies, block, todos, notes);
  _fixAnchor(bodies, block, todos, notes);
  _fixBlocked(bodies, header, todos, notes);

  final out = StringBuffer();
  for (var i = 0; i < bodies.length; i++) {
    out
      ..write(bodies[i])
      ..write(eols[i]);
  }
  return (out.toString(), notes);
}

List<int>? _rawBlock(List<String> bodies, List<int> header) {
  final start = header.indexWhere((i) => bodies[i].contains(claimsMarker));
  if (start < 0) return null;
  final out = [header[start]];
  for (final i in header.skip(start + 1)) {
    if (_strip(_commentBody(bodies[i])!).isEmpty) break;
    out.add(i);
  }
  return out;
}

/// [seriesEntries] over raw line indices: `(line index, entry)`.
List<(int, SeriesEntry)> _blockEntries(List<String> bodies, List<int> block) {
  final comments = [for (final i in block) _commentBody(bodies[i])!];
  return [for (final e in seriesEntries(comments)) (block[e.position], e)];
}

void _fixAnchor(
  List<String> bodies,
  List<int> block,
  List<Map<Object?, Object?>> todos,
  List<String> notes,
) {
  final hits = [
    for (final i in block)
      if (_anchor.hasMatch(bodies[i])) i,
  ];
  if (hits.length != 1) {
    notes.add(
      'the ACTIVE SET anchor is not contained in one line -- '
      'its count and series word were left alone rather than '
      'rewritten across a wrap',
    );
    return;
  }
  final i = hits.single;
  final m = _anchor.firstMatch(bodies[i])!;
  final entries = _blockEntries(bodies, block).length;
  final count = todos.length;

  final countStart = m.start + m.group(1)!.length;
  final countEnd = countStart + m.namedGroup('count')!.length;
  final nounStart = countEnd + m.group(3)!.length;
  final noun = m.namedGroup('noun')!;
  final nounEnd = nounStart + noun.length;
  final seriesStart = nounEnd + m.group(5)!.length;
  final series = m.namedGroup('series')!;
  final seriesEnd = seriesStart + series.length;

  // Later spans first, so the earlier offsets stay valid.
  var line = _splice(
    bodies[i],
    seriesStart,
    seriesEnd,
    _numberWord(entries, series, notes),
  );
  line = _splice(
    line,
    nounStart,
    nounEnd,
    _matchCase(count == 1 ? 'todo' : 'todos', noun),
  );
  bodies[i] = _splice(line, countStart, countEnd, '$count');
}

/// [word] in the casing [old] was written in.
String _matchCase(String word, String old) {
  if (_isUpper(old)) return word.toUpperCase();
  return old.isNotEmpty && _isUpper(old[0]) ? _capitalize(word) : word;
}

/// [n] in the dialect [old] was written in — digits or spelled out.
String _numberWord(int n, String old, List<String> notes) {
  if (_isDigits(old)) return '$n';
  final word = _wordsByNumber[n];
  if (word == null) {
    notes.add(
      '$n series is past the numbers this header spells out, '
      'so the word was left as ${_repr(old)}',
    );
    return old;
  }
  return old.isNotEmpty && _isUpper(old[0]) ? _capitalize(word) : word;
}

void _fixSeries(
  List<String> bodies,
  List<int> block,
  List<Map<Object?, Object?>> todos,
  List<String> notes,
) {
  final entries = _blockEntries(bodies, block);
  if (entries.isEmpty) return;

  final openByStem = <String, Set<int?>>{};
  for (final todo in todos) {
    // Python raises on an open todo without an id; such a todo is skipped.
    final base = baseId(todo['id']);
    if (base == null) continue;
    final (stem, n) = _splitNumber(base);
    openByStem.putIfAbsent(stem, () => <int?>{}).add(n);
  }

  // Which entry speaks for which stem, and for which part of it. An entry
  // listing stems inside a phase group (`05d_woneb11`) is left as written:
  // the series is the group, and recomputing would coarsen it to `05d`.
  final claimed = <String, Map<int, Set<int?>>>{};
  final owned = <int, List<String>>{};
  final finer = <int>{};
  final namedFiner = <String>{};
  for (final (i, m) in entries) {
    final tokens = expandIds(m.ids);
    if (tokens.any((t) => baseId(t) != t)) {
      finer.add(i);
      namedFiner.addAll(tokens.map((t) => _splitNumber(baseId(t)!).$1));
      continue;
    }
    for (final token in tokens) {
      final (stem, n) = _splitNumber(token);
      claimed.putIfAbsent(stem, () => {}).putIfAbsent(i, () => <int?>{}).add(n);
      final list = owned.putIfAbsent(i, () => []);
      if (!list.contains(stem)) list.add(stem);
    }
  }

  final appeared =
      openByStem.keys
          .where((s) => !claimed.containsKey(s) && !namedFiner.contains(s))
          .toList()
        ..sort();
  if (appeared.isNotEmpty) {
    notes.add(
      'series ${appeared.join(', ')} is open but no entry names '
      'it -- an entry needs a written rationale, so none was '
      'added',
    );
  }

  // One undecidable split leaves only that stem's entries alone.
  final shares = <(int, String), Set<int?>>{};
  final undecided = <String>{};
  for (final MapEntry(key: stem, value: slots) in claimed.entries) {
    final open = openByStem[stem];
    if (open == null) continue;
    if (slots.length == 1) {
      shares[(slots.keys.single, stem)] = Set.of(open);
      continue;
    }
    final part = _partitionSeries(stem, slots, open, notes);
    if (part == null) {
      undecided.add(stem);
      continue;
    }
    for (final MapEntry(key: i, value: nums) in part.entries) {
      shares[(i, stem)] = nums;
    }
  }

  for (final (i, m) in entries) {
    final stems = owned[i] ?? const <String>[];
    if (stems.any(undecided.contains)) continue;
    if (finer.contains(i)) continue;
    final gone = [
      for (final s in stems)
        if (!openByStem.containsKey(s)) s,
    ];
    if (gone.isNotEmpty) {
      notes.add(
        'series ${gone.join(', ')} is named but nothing in '
        'it is open -- removing the entry would remove its '
        'rationale, so it was left',
      );
      continue;
    }
    final drained = [
      for (final s in stems)
        if ((shares[(i, s)] ?? const {}).isEmpty) s,
    ];
    if (drained.isNotEmpty) {
      notes.add(
        'this entry\'s part of series ${drained.join(', ')} '
        'is now empty while other entries still name it -- '
        'removing the entry would remove its rationale, so '
        'it was left',
      );
      continue;
    }
    final ranged = m.ids.contains('..');
    final parts = [
      for (final s in stems) _renderIds(s, shares[(i, s)]!, ranged),
    ];
    if (parts.any((p) => p == null)) {
      notes.add(
        'series ${stems.join(', ')} mixes numbered and '
        'unnumbered ids, which has no id-list form -- the '
        'entry was left',
      );
      continue;
    }
    _rewriteEntry(bodies, i, m, parts.join(', '), notes);
  }
}

/// Splits one stem's open numbers between the entries naming it, by range
/// containment: a number outside every range joins the entry whose range
/// runs highest below it, one below them all the first. Overlapping ranges
/// and an unnumbered id decline (null, with a note): those are judgements.
Map<int, Set<int?>>? _partitionSeries(
  String stem,
  Map<int, Set<int?>> slots,
  Set<int?> openNumbers,
  List<String> notes,
) {
  final ranges = <(int, int, int)>[];
  for (final MapEntry(key: i, value: nums) in slots.entries) {
    if (nums.contains(null)) {
      notes.add(
        'series $stem is named by several entries and one '
        'of them lists an id with no number, which has no '
        'position -- those entries were left',
      );
      return null;
    }
    final ints = nums.cast<int>();
    ranges.add((ints.min, ints.max, i));
  }
  ranges.sort((a, b) {
    var c = a.$1.compareTo(b.$1);
    if (c != 0) return c;
    c = a.$2.compareTo(b.$2);
    if (c != 0) return c;
    return a.$3.compareTo(b.$3);
  });

  for (var k = 1; k < ranges.length; k++) {
    if (ranges[k].$1 <= ranges[k - 1].$2) {
      notes.add(
        'series $stem is named by entries whose ranges '
        'overlap, so the numbers in the overlap have two '
        'equally good homes -- those entries were left',
      );
      return null;
    }
  }

  final part = {for (final r in ranges) r.$3: <int?>{}};
  final sorted = openNumbers.whereType<int>().toList()..sort();
  for (final n in sorted) {
    var owner = ranges.first.$3;
    for (final (lo, _, i) in ranges) {
      if (lo <= n) owner = i;
    }
    part[owner]!.add(n);
  }
  return part;
}

/// `{1,2,3,5}` -> `qrc1..qrc3, qrc5`; null when the set has no id-list form.
/// A run collapses to a range from three up, from two only when the entry
/// already used one.
String? _renderIds(String stem, Set<int?> numbers, bool ranged) {
  final nums = numbers.whereType<int>().toList()..sort();
  if (nums.length != numbers.length) return nums.isEmpty ? stem : null;

  final runs = <List<int>>[];
  for (final n in nums) {
    if (runs.isNotEmpty && n == runs.last.last + 1) {
      runs.last.add(n);
    } else {
      runs.add([n]);
    }
  }

  final out = <String>[];
  for (final run in runs) {
    if (run.length == 1) {
      out.add('$stem${run.first}');
    } else if (run.length == 2 && !ranged) {
      out.add('$stem${run[0]}, $stem${run[1]}');
    } else {
      out.add('$stem${run.first}..$stem${run.last}');
    }
  }
  return out.join(', ');
}

/// Swaps an entry's id list, absorbing the width change into the padding so
/// the dash column the continuations are indented to holds.
void _rewriteEntry(
  List<String> bodies,
  int i,
  SeriesEntry m,
  String newIds,
  List<String> notes,
) {
  final oldIds = m.ids;
  if (newIds == oldIds) return;
  final comment = _commentBody(bodies[i])!;
  var gap = m.gap.length + oldIds.length - newIds.length;
  if (gap < 1) {
    gap = 1;
    notes.add(
      'the entry for $newIds is too long for its dash '
      'column; the wrapped lines under it need re-indenting '
      'by hand',
    );
  }
  _setComment(
    bodies,
    i,
    _splice(comment, m.idsStart, m.gapEnd, newIds + ' ' * gap),
  );
}

/// The id inside the blocked sentence — a substitution, never a rewrite.
void _fixBlocked(
  List<String> bodies,
  List<int> header,
  List<Map<Object?, Object?>> todos,
  List<String> notes,
) {
  final claimed = _blockedClaim(
    header.map((i) => _strip(_commentBody(bodies[i])!)).join(' '),
  );
  if (claimed == null) return;
  final actual = {
    for (final t in todos)
      if (_isBlocked(t)) _idOf(t),
  };
  if (_sameSet(claimed, actual) ||
      _sameSet(claimed, {for (final i in actual) baseId(i)})) {
    return;
  }

  final line = header.firstWhereOrNull(
    (i) => _onlyBlocked.hasMatch(_commentBody(bodies[i])!),
  );
  if (line == null) {
    notes.add(
      'the blocked claim changes form (now ${_named(actual)}) '
      '-- that is a different sentence, not a different value, '
      'so it was left for a human',
    );
    return;
  }
  if (actual.length != 1) {
    notes.add(
      'the blocked claim changes form (${_named(actual)} '
      'blocked, and the header names exactly one) -- it was '
      'left for a human',
    );
    return;
  }

  final comment = _commentBody(bodies[line])!;
  final m = _onlyBlocked.firstMatch(comment)!;
  final id = m.namedGroup('id')!;
  final idStart = m.start + m.group(1)!.length;
  var written = _pyStr(actual.single);
  // Written in the stem dialect: switching to the full id is a style edit.
  if (!_baseIdSplit.hasMatch(id)) written = baseId(written)!;
  _setComment(
    bodies,
    line,
    _splice(comment, idStart, idStart + id.length, written),
  );
}

// --- The rule -----------------------------------------------------------------

/// Pass 3 of the guard: the `ACTIVE SET` header of a todo file against its
/// own todos, and the stale in-progress claim.
class AiClaimsRule extends CheckRule {
  const AiClaimsRule();

  @override
  String get id => 'ai.claims';

  @override
  int get version => 1;

  @override
  String get title =>
      'A todo file\'s ACTIVE SET header and in-progress marks agree with its '
      'todos';

  @override
  String get rationale =>
      'the ACTIVE SET header is the first thing a session reads, and a YAML '
      'comment is invisible to the schema; it drifted twice in one day '
      '(_ai/schemas/todo_claims.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => aiCorpusTarget;

  /// The corpus is every todo file under the Tom root, not only `_ai`'s.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  CheckSeverity get severity => CheckSeverity.error;

  @override
  StagedUse get staged => StagedUse.skip;

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final corpus = corpusOnDisk(context.snapshot.tomRoot);
    return [
      for (final f in claimsBlocking(checkClaims(corpus))) f.toRuleFinding(id),
    ];
  }

  /// The guard's `--fix` for pass 3: every header's recomputable values
  /// written back ([repairHeader]); each claim the repair declines to author
  /// is a note.
  @override
  bool get fixes => true;

  @override
  Future<RuleFixResult> fix(RuleContext context) async {
    final root = context.snapshot.tomRoot;
    final corpus = corpusOnDisk(root);
    final written = <String>[];
    final notes = <String>[];
    for (final rel in corpus.files) {
      final text = corpus.texts[rel];
      if (text == null || !corpus.data.containsKey(rel)) continue;
      final (repaired, left) = repairHeader(text, corpus.data[rel]);
      if (repaired != text) {
        try {
          File(corpus.absolute(rel)).writeAsStringSync(repaired);
          written.add(rel);
        } on FileSystemException catch (e) {
          notes.add('$rel: could not be written: ${e.message}');
          continue;
        }
      }
      for (final note in left) {
        notes.add('$rel: $note');
      }
    }
    if (written.isNotEmpty) forgetCorpusCaches();
    return RuleFixResult(written: written, notes: notes);
  }
}
