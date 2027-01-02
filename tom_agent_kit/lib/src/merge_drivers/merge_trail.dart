/// `ai-trail`: the block-aware, timestamp-sorting merge of the trail files
/// (the port of `trail.ts`). Two formats, detected per file by the first
/// header:
///
/// - summary files: `=== PROMPT|ANSWER <id> <iso-ts> <seq> ===`,
///   deduplicated by (kind, id), sorted by the timestamp;
/// - the live trail: `## 🚀 PROMPT <yyyymmdd_hhmmss> …` after a preamble,
///   deduplicated and sorted by the compact timestamp.
///
/// Union by key, the longer body wins a collision, sorted oldest first; the
/// preamble from ours, else theirs. Unrecognised: fail (git's conflict
/// markers). An empty side gives the other. A header line inside fenced code
/// is no header.
library;

import 'merge_common.dart';

final _summaryHeader = RegExp(
  r'^=== (PROMPT|ANSWER) (\S+) (\S+) (\d+) ===\s*$',
  unicode: true,
);
final _liveTrailHeader = RegExp(
  r'^## \u{1F680} PROMPT (\d{8}_\d{6})(?![\p{L}\p{N}_])',
  unicode: true,
);
final _fenceLine = RegExp(r'^ {0,3}(`{3,}|~{3,})(.*)$');

enum _Format { summary, liveTrail }

class _Entry {
  _Entry(this.sortKey, this.dedupKey, this.header, this.body);
  final String sortKey;
  final String dedupKey;
  final String header;
  final String body;
}

/// The indices of the lines matching [re] outside fenced code.
List<int> headerLinesOutsideFences(List<String> lines, RegExp re) {
  final out = <int>[];
  String? fenceChar;
  var fenceLength = 0;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final m = _fenceLine.firstMatch(line);
    if (fenceChar != null) {
      if (m != null &&
          m[1]![0] == fenceChar &&
          m[1]!.length >= fenceLength &&
          jsTrim(m[2]!).isEmpty) {
        fenceChar = null;
      }
      continue;
    }
    if (m != null && !(m[1]![0] == '`' && m[2]!.contains('`'))) {
      fenceChar = m[1]![0];
      fenceLength = m[1]!.length;
      continue;
    }
    if (re.hasMatch(line)) out.add(i);
  }
  return out;
}

_Format? _detect(List<String> lines) {
  final summary = headerLinesOutsideFences(lines, _summaryHeader);
  final live = headerLinesOutsideFences(lines, _liveTrailHeader);
  if (summary.isEmpty && live.isEmpty) return null;
  if (live.isEmpty) return _Format.summary;
  if (summary.isEmpty) return _Format.liveTrail;
  return summary.first < live.first ? _Format.summary : _Format.liveTrail;
}

({String preamble, List<_Entry> entries}) _parse(String text, _Format fmt) {
  final re = fmt == _Format.summary ? _summaryHeader : _liveTrailHeader;
  final lines = text.split('\n');
  final idxs = headerLinesOutsideFences(lines, re);
  if (idxs.isEmpty) return (preamble: text, entries: <_Entry>[]);
  final preamble = stripNewlines(lines.sublist(0, idxs.first).join('\n'));
  final entries = <_Entry>[];
  for (var n = 0; n < idxs.length; n++) {
    final start = idxs[n];
    final end = n + 1 < idxs.length ? idxs[n + 1] : lines.length;
    final header = lines[start];
    final body = stripNewlines(lines.sublist(start + 1, end).join('\n'));
    final m = re.firstMatch(header)!;
    entries.add(
      fmt == _Format.summary
          ? _Entry(m[3]!, '${m[1]}\u0000${m[2]}', header, body)
          : _Entry(m[1]!, m[1]!, header, body),
    );
  }
  return (preamble: preamble, entries: entries);
}

String _serialise(String preamble, List<_Entry> entries) {
  final body = entries
      .map((e) => e.body.isNotEmpty ? '${e.header}\n\n${e.body}' : e.header)
      .join('\n\n');
  if (preamble.isNotEmpty) {
    return body.isNotEmpty ? '$preamble\n\n$body\n' : '$preamble\n';
  }
  return body.isNotEmpty ? '$body\n' : '';
}

/// The driver.
MergeOutcome mergeTrail(MergeSides sides) {
  final ours = sides.ours ?? '';
  final theirs = sides.theirs ?? '';
  if (isBlank(ours) && isBlank(theirs)) return const MergeMerged('');
  if (isBlank(ours)) return MergeMerged(theirs);
  if (isBlank(theirs)) return const MergeKeep();
  final fmt = _detect(ours.split('\n')) ?? _detect(theirs.split('\n'));
  if (fmt == null) {
    return MergeFail(
      'ai-trail: unrecognised trail format at ${sides.display}; falling back '
      'to conflict markers.',
    );
  }
  final o = _parse(ours, fmt);
  final t = _parse(theirs, fmt);
  final byKey = <String, _Entry>{};
  for (final e in [...o.entries, ...t.entries]) {
    final existing = byKey[e.dedupKey];
    if (existing == null || pyLen(e.body) > pyLen(existing.body)) {
      byKey[e.dedupKey] = e;
    }
  }
  final preamble = o.preamble.isNotEmpty ? o.preamble : t.preamble;
  return MergeMerged(
    _serialise(preamble, sortByKey(byKey.values.toList(), (e) => e.sortKey)),
  );
}
