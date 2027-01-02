/// What the `_ai` merge drivers share (build_tom 04_wst3, the port of
/// al_the_bear's `.claude/skills/_lib/merge_drivers/ts/src/drivers/common.ts`):
/// the outcome of a merge, and the few Python string semantics the drivers
/// keep so that they give the bytes the Python drivers gave — a length in code
/// points, `str.splitlines()`, `str.strip('\n')`, comparison by code point.
library;

/// A driver's answer for ours (%A) and theirs (%B).
sealed class MergeOutcome {
  const MergeOutcome();
}

/// Write [text] to %A (exit 0).
final class MergeMerged extends MergeOutcome {
  const MergeMerged(this.text);
  final String text;
}

/// Write [text] (it holds the driver's own conflict markers) to %A and exit 1,
/// so git marks the file conflicted (`ai-md-sections`).
final class MergeConflicted extends MergeOutcome {
  const MergeConflicted(this.text);
  final String text;
}

/// Ours stays as it is on disk (exit 0).
final class MergeKeep extends MergeOutcome {
  const MergeKeep();
}

/// Git falls back to its own conflict markers (exit 1); [message] goes to
/// stderr.
final class MergeFail extends MergeOutcome {
  const MergeFail(this.message);
  final String message;
}

/// The three sides of a merge; a missing file is null.
class MergeSides {
  const MergeSides({this.ancestor, this.ours, this.theirs, this.display = ''});
  final String? ancestor;
  final String? ours;
  final String? theirs;

  /// %P: the path git shows (messages only).
  final String display;
}

/// Python's `len(str)`: code points, not UTF-16 units.
int pyLen(String s) => s.runes.length;

/// Python's `str.strip('\n')`.
String stripNewlines(String s) {
  var a = 0;
  var b = s.length;
  while (a < b && s.codeUnitAt(a) == 0x0A) {
    a++;
  }
  while (b > a && s.codeUnitAt(b - 1) == 0x0A) {
    b--;
  }
  return s.substring(a, b);
}

/// JavaScript's `String.prototype.trim()`: the whitespace and line
/// terminators ECMAScript names.
String jsTrim(String s) {
  var a = 0;
  var b = s.length;
  while (a < b && _isJsSpace(s.codeUnitAt(a))) {
    a++;
  }
  while (b > a && _isJsSpace(s.codeUnitAt(b - 1))) {
    b--;
  }
  return s.substring(a, b);
}

/// JavaScript's `String.prototype.trimEnd()`.
String jsTrimEnd(String s) {
  var b = s.length;
  while (b > 0 && _isJsSpace(s.codeUnitAt(b - 1))) {
    b--;
  }
  return s.substring(0, b);
}

bool _isJsSpace(int c) =>
    c == 0x09 ||
    c == 0x0A ||
    c == 0x0B ||
    c == 0x0C ||
    c == 0x0D ||
    c == 0x20 ||
    c == 0xA0 ||
    c == 0x1680 ||
    (c >= 0x2000 && c <= 0x200A) ||
    c == 0x2028 ||
    c == 0x2029 ||
    c == 0x202F ||
    c == 0x205F ||
    c == 0x3000 ||
    c == 0xFEFF;

/// Python's `str.strip()` emptiness test (the TS port uses `trim()`).
bool isBlank(String? s) => s == null || jsTrim(s).isEmpty;

final _splitLines = RegExp(
  '\\r\\n|[\\n\\r\\v\\f\\x1c\\x1d\\x1e\\x85\\u2028\\u2029]',
);

/// Python's `str.splitlines()`: no empty last element for a text ending in a
/// line break.
List<String> pySplitlines(String s) {
  if (s.isEmpty) return [];
  final parts = s.split(_splitLines);
  if (parts.isNotEmpty &&
      parts.last.isEmpty &&
      _splitLines.hasMatch(s.substring(s.length - 1))) {
    parts.removeLast();
  }
  return parts;
}

/// Python's string comparison: by code point.
int pyCompare(String a, String b) {
  final x = a.runes.toList();
  final y = b.runes.toList();
  final n = x.length < y.length ? x.length : y.length;
  for (var i = 0; i < n; i++) {
    final d = x[i] - y[i];
    if (d != 0) return d;
  }
  return x.length - y.length;
}

/// A stable sort by a string key, compared as Python does.
List<T> sortByKey<T>(List<T> items, String Function(T) key) {
  final keyed = [
    for (var i = 0; i < items.length; i++)
      (item: items[i], i: i, k: key(items[i])),
  ];
  keyed.sort((p, q) {
    final c = pyCompare(p.k, q.k);
    return c != 0 ? c : p.i - q.i;
  });
  return [for (final e in keyed) e.item];
}
