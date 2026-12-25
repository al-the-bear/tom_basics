/// `ai-md-sections`: a Markdown document merged by its `##` sections (the
/// port of `mdSections.ts`).
///
/// A section is a `## ` heading line and the lines up to the next one; the
/// text before the first heading is a section of its own (the preamble). A
/// `##` line inside fenced code is no heading. Sections are matched by their
/// heading line (the n-th repeat of a heading as its own key).
///
/// - the same on both sides, or changed on one side only: taken;
/// - changed on both sides: a line-level 3-way merge of that section, with
///   conflict markers inside it where both changed the same lines;
/// - removed on one side, unchanged on the other: removed; removed on one
///   side and changed on the other: a conflict (nothing is lost);
/// - new on either side: kept, in ours' order, a section new in theirs after
///   the section it follows there (after ours' own new sections there). In a
///   progress file (`progress.*`) the new dated sections go newest first.
///
/// A section is compared without its trailing blank lines; the merged file
/// keeps the blank lines each section had after it.
library;

import 'dart:math' as math;

import 'merge_common.dart';

class _Section {
  _Section(this.key, this.heading, this.text, this.gap);
  final String key;
  final String heading;
  final String text;
  final int gap;
  bool last = false;
}

final _heading = RegExp(r'^## ');
final _fence = RegExp(r'^\s{0,3}(```+|~~~+)');
final _date = RegExp(r'\b(\d{4}-\d{2}-\d{2})\b');

List<_Section> _splitSections(String text) {
  final lines = text.split('\n');
  final out = <_Section>[];
  var current = <String>[];
  var heading = '';
  String? fence;
  final counts = <String, int>{};
  void flush() {
    if (heading.isEmpty && current.isEmpty) return;
    final n = counts[heading] ?? 0;
    counts[heading] = n + 1;
    var gap = 0;
    while (current.isNotEmpty && jsTrim(current.last).isEmpty) {
      current.removeLast();
      gap++;
    }
    out.add(
      _Section(
        n == 0 ? heading : '$heading\u0000$n',
        heading,
        current.join('\n'),
        gap,
      ),
    );
  }

  for (final line in lines) {
    final f = _fence.firstMatch(line);
    if (f != null) {
      final mark = f[1]![0];
      if (fence == null) {
        fence = mark;
      } else if (fence == mark) {
        fence = null;
      }
    }
    if (fence == null && f == null && _heading.hasMatch(line)) {
      flush();
      heading = jsTrimEnd(line);
      current = [line];
      continue;
    }
    current.add(line);
  }
  flush();
  if (out.isNotEmpty) out.last.last = true;
  return out;
}

List<(int, int)> _lcs(List<String> a, List<String> b) {
  final n = a.length;
  final m = b.length;
  final t = List.generate(n + 1, (_) => List.filled(m + 1, 0));
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      t[i][j] = a[i] == b[j]
          ? t[i + 1][j + 1] + 1
          : math.max(t[i + 1][j], t[i][j + 1]);
    }
  }
  final pairs = <(int, int)>[];
  var i = 0;
  var j = 0;
  while (i < n && j < m) {
    if (a[i] == b[j]) {
      pairs.add((i, j));
      i++;
      j++;
    } else if (t[i + 1][j] >= t[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return pairs;
}

bool _same(List<String> x, List<String> y) {
  if (x.length != y.length) return false;
  for (var i = 0; i < x.length; i++) {
    if (x[i] != y[i]) return false;
  }
  return true;
}

/// A line-level 3-way merge (diff3): the merged lines and whether markers
/// were written.
({List<String> lines, bool conflict}) merge3(
  List<String> base,
  List<String> ours,
  List<String> theirs, {
  int marker = 7,
}) {
  final mo = {for (final (k, v) in _lcs(base, ours)) k: v};
  final mt = {for (final (k, v) in _lcs(base, theirs)) k: v};
  final out = <String>[];
  var conflict = false;
  var ib = 0;
  var io = 0;
  var it = 0;
  void chunk(int eb, int eo, int et) {
    final b = base.sublist(ib, eb);
    final o = ours.sublist(io, eo);
    final t = theirs.sublist(it, et);
    if (_same(o, b)) {
      out.addAll(t);
    } else if (_same(t, b) || _same(o, t)) {
      out.addAll(o);
    } else {
      conflict = true;
      out
        ..add('${'<' * marker} ours')
        ..addAll(o)
        ..add('=' * marker)
        ..addAll(t)
        ..add('${'>' * marker} theirs');
    }
  }

  for (var k = 0; k < base.length; k++) {
    final ko = mo[k];
    final kt = mt[k];
    if (ko == null || kt == null || ko < io || kt < it) continue;
    chunk(k, ko, kt);
    out.add(base[k]);
    ib = k + 1;
    io = ko + 1;
    it = kt + 1;
  }
  chunk(base.length, ours.length, theirs.length);
  return (lines: out, conflict: conflict);
}

({String? text, bool conflict}) _mergeSection(
  _Section? base,
  _Section? ours,
  _Section? theirs,
  int marker,
) {
  final b = base?.text;
  final o = ours?.text;
  final t = theirs?.text;
  if (o == t) return (text: o, conflict: false);
  if (o == b) return (text: t, conflict: false);
  if (t == b) return (text: o, conflict: false);
  final r = merge3(
    (b ?? '').split('\n'),
    o == null ? <String>[] : o.split('\n'),
    t == null ? <String>[] : t.split('\n'),
    marker: marker,
  );
  return (text: r.lines.join('\n'), conflict: r.conflict);
}

String? _dateOf(String heading) => _date.firstMatch(heading)?[1];

class _Part {
  _Part(this.key, this.heading, this.text, this.gap, this.last);
  final String key;
  final String heading;
  final String text;
  final int gap;
  final bool last;
}

/// Merge three Markdown texts by section.
({String text, bool conflict}) mergeMdSectionTexts(
  String ancestor,
  String ours,
  String theirs, {
  required bool progress,
  int marker = 7,
}) {
  final endsNl = ours.endsWith('\n') || (ours.isEmpty && theirs.endsWith('\n'));
  String strip(String s) => s.endsWith('\n') ? s.substring(0, s.length - 1) : s;
  final bm = {for (final s in _splitSections(strip(ancestor))) s.key: s};
  final os = _splitSections(strip(ours));
  final ts = _splitSections(strip(theirs));
  final om = {for (final s in os) s.key: s};
  final tm = {for (final s in ts) s.key: s};

  final order = [for (final s in os) s.key];
  String? after;
  for (final s in ts) {
    if (!om.containsKey(s.key) && !bm.containsKey(s.key)) {
      var at = after == null
          ? (order.isNotEmpty && order.first == '' ? 1 : 0)
          : order.indexOf(after) + 1;
      while (at < order.length &&
          om.containsKey(order[at]) &&
          !bm.containsKey(order[at]) &&
          !tm.containsKey(order[at])) {
        at++;
      }
      order.insert(math.min(at, order.length), s.key);
    }
    if (order.contains(s.key)) after = s.key;
  }
  for (var i = 0; i < ts.length; i++) {
    final s = ts[i];
    if (!order.contains(s.key)) {
      final prev = i > 0 ? ts[i - 1] : null;
      final at = prev != null && order.contains(prev.key)
          ? order.indexOf(prev.key) + 1
          : order.length;
      order.insert(at, s.key);
    }
  }

  var conflict = false;
  var parts = <_Part>[];
  for (final key in order) {
    final r = _mergeSection(bm[key], om[key], tm[key], marker);
    if (r.text == null) continue;
    if (r.conflict) conflict = true;
    final src = (om[key] ?? tm[key] ?? bm[key])!;
    parts.add(_Part(key, src.heading, r.text!, src.gap, src.last));
  }

  if (progress) {
    bool isNew(_Part p) => !bm.containsKey(p.key);
    final freshIndexed = [
      for (final p in parts.where(
        (p) => isNew(p) && _dateOf(p.heading) != null,
      ))
        p,
    ];
    final keyed =
        [
          for (var i = 0; i < freshIndexed.length; i++)
            (p: freshIndexed[i], i: i),
        ]..sort((x, y) {
          final dx = _dateOf(x.p.heading)!;
          final dy = _dateOf(y.p.heading)!;
          final c = dy.compareTo(dx);
          return c != 0 ? c : x.i - y.i;
        });
    final fresh = [for (final e in keyed) e.p];
    if (fresh.isNotEmpty) {
      final rest = parts.where((p) => !fresh.contains(p)).toList();
      var at = rest.indexWhere((p) => !isNew(p) && _dateOf(p.heading) != null);
      if (at < 0) at = rest.length;
      parts = [...rest.sublist(0, at), ...fresh, ...rest.sublist(at)];
    }
  }

  final kept = parts.where((p) => p.text != '').toList();
  final text = StringBuffer();
  for (var i = 0; i < kept.length; i++) {
    final p = kept[i];
    text.write(p.text);
    if (i < kept.length - 1) {
      text.write('\n' * ((p.last ? math.max(1, p.gap) : p.gap) + 1));
    } else if (p.last && endsNl) {
      text.write('\n' * p.gap);
    }
  }
  var out = '$text';
  if (endsNl && out.isNotEmpty) out += '\n';
  return (text: out, conflict: conflict);
}

/// The driver.
MergeOutcome mergeMdSections(MergeSides sides) {
  if (sides.ours == null && sides.theirs == null) return const MergeKeep();
  final name = sides.display.replaceAll(r'\', '/').split('/').last;
  final r = mergeMdSectionTexts(
    sides.ancestor ?? '',
    sides.ours ?? '',
    sides.theirs ?? '',
    progress: name.startsWith('progress.'),
  );
  return r.conflict ? MergeConflicted(r.text) : MergeMerged(r.text);
}
