/// `ai-history-md`: the merge of a session's `history.md` (the port of
/// `historyMd.ts`). A file is in the new format when a turn header
/// `### [N] role — …` carries an ISO timestamp. Only one side new: that side.
/// Both old: ours. Both new: the turns' union by timestamp (the longer body
/// wins), sorted and renumbered, the `## Raw turns — N messages` count
/// updated; the compacted summary the non-empty one, both non-empty the newer
/// `_Saved at …._`'s; the header lines of the side saved last.
library;

import 'merge_common.dart';

final _savedAt = RegExp(r'^_Saved at ([^.]+)\._', unicode: true);
final _summaryHeader = RegExp(r'^## Compacted summary', unicode: true);
final _turnsHeader = RegExp(r'^## Raw turns', unicode: true);
final _turnHeader = RegExp(
  r'^### \[(\d+)\] ([\p{L}\p{N}_]+) — (.+)$',
  unicode: true,
);
final _iso = RegExp(r'\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}', unicode: true);
final _turnNumber = RegExp(r'^### \[\d+\]', unicode: true);

class _Turn {
  _Turn(this.ts, this.header);
  final String? ts;
  final String header;
  final List<String> body = [];
}

bool _isNew(String text) => pySplitlines(text).any((line) {
  final m = _turnHeader.firstMatch(line);
  return m != null && _iso.hasMatch(m[3]!);
});

String _savedAtOf(String text) {
  for (final line in pySplitlines(text)) {
    final m = _savedAt.firstMatch(line);
    if (m != null) return m[1]!;
  }
  return '';
}

({List<String> meta, List<String> summary, List<_Turn> turns}) _parse(
  String text,
) {
  final lines = pySplitlines(text);
  var i = 0;
  final meta = <String>[];
  final summary = <String>[];
  final turns = <_Turn>[];
  var inSummary = false;
  while (i < lines.length) {
    meta.add(lines[i]);
    if (_summaryHeader.hasMatch(lines[i])) {
      i++;
      inSummary = true;
      break;
    }
    i++;
  }
  if (!inSummary) return (meta: meta, summary: <String>[], turns: <_Turn>[]);
  while (i < lines.length) {
    if (_turnsHeader.hasMatch(lines[i])) {
      meta.add(lines[i]);
      i++;
      break;
    }
    summary.add(lines[i]);
    i++;
  }
  _Turn? cur;
  for (; i < lines.length; i++) {
    final m = _turnHeader.firstMatch(lines[i]);
    if (m != null) {
      if (cur != null) turns.add(cur);
      cur = _Turn(_iso.firstMatch(m[3]!)?[0], lines[i]);
    } else {
      cur?.body.add(lines[i]);
    }
  }
  if (cur != null) turns.add(cur);
  return (meta: meta, summary: summary, turns: turns);
}

String _serialise(List<String> meta, List<String> summary, List<_Turn> turns) {
  final parts = [
    for (final line in meta)
      _turnsHeader.hasMatch(line)
          ? '## Raw turns — ${turns.length} messages'
          : line,
    ...summary,
  ];
  for (var n = 0; n < turns.length; n++) {
    parts.add(turns[n].header.replaceFirst(_turnNumber, '### [${n + 1}]'));
    parts.addAll(turns[n].body);
  }
  return '${parts.join('\n')}\n';
}

int _bodyLen(List<String> body) => body.fold(0, (n, b) => n + pyLen(b));

/// The driver.
MergeOutcome mergeHistoryMd(MergeSides sides) {
  final ours = sides.ours ?? '';
  final theirs = sides.theirs ?? '';
  if (isBlank(ours) && isBlank(theirs)) return const MergeMerged('');
  if (isBlank(ours)) return MergeMerged(theirs);
  if (isBlank(theirs)) return const MergeKeep();
  final oursNew = _isNew(ours);
  final theirsNew = _isNew(theirs);
  if (!theirsNew) return const MergeKeep();
  if (!oursNew) return MergeMerged(theirs);
  final o = _parse(ours);
  final t = _parse(theirs);
  final oursSaved = _savedAtOf(ours);
  final theirsSaved = _savedAtOf(theirs);
  final byTs = <String, _Turn>{};
  for (final turn in [...o.turns, ...t.turns]) {
    final ts = turn.ts;
    if (ts == null) continue;
    final existing = byTs[ts];
    if (existing == null || _bodyLen(turn.body) > _bodyLen(existing.body)) {
      byTs[ts] = turn;
    }
  }
  final turns = sortByKey(byTs.values.toList(), (x) => x.ts!);
  final oursFirst = pyCompare(oursSaved, theirsSaved) >= 0;
  final summary = o.summary.isNotEmpty && t.summary.isNotEmpty
      ? (oursFirst ? o.summary : t.summary)
      : (o.summary.isNotEmpty ? o.summary : t.summary);
  return MergeMerged(_serialise(oursFirst ? o.meta : t.meta, summary, turns));
}
