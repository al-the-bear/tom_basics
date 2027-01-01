/// What the line-based rules need to know of a Dart file's lexical
/// structure: which lines lie inside a string literal (a program or a doc
/// sample a test carries as text is no code of the file).
library;

/// For each line of [source] (split at `\n`), whether the line starts inside
/// a string literal: a `'''` / `"""` string (raw or not) that began on an
/// earlier line. Comments are read as comments (a quote in one opens
/// nothing); interpolations (`${...}`) are followed, strings inside them
/// included.
List<bool> dartLinesInsideStrings(String source) {
  final inside = <bool>[false];
  final s = source;
  var i = 0;

  // The delimiter of each open string, innermost last; a `{` of an
  // interpolation pushes `{`, a `}` pops it.
  final stack = <String>[];
  var blockDepth = 0;
  var lineComment = false;

  bool at(String t) => s.startsWith(t, i);
  String? top() => stack.isEmpty ? null : stack.last;

  while (i < s.length) {
    final c = s[i];
    if (c == '\n') {
      lineComment = false;
      // A single-line string cannot span lines: an unterminated one ends
      // here.
      while (top() != null &&
          top() != '{' &&
          top()!.replaceAll('r', '').length == 1) {
        stack.removeLast();
      }
      final t = top();
      inside.add(t != null && t != '{' && t.replaceAll('r', '').length == 3);
      i++;
      continue;
    }
    if (lineComment) {
      i++;
      continue;
    }
    if (blockDepth > 0) {
      if (at('/*')) {
        blockDepth++;
        i += 2;
      } else if (at('*/')) {
        blockDepth--;
        i += 2;
      } else {
        i++;
      }
      continue;
    }
    final t = top();
    if (t == null || t == '{') {
      // Code (or the code of an interpolation).
      if (at('//')) {
        lineComment = true;
        i += 2;
      } else if (at('/*')) {
        blockDepth = 1;
        i += 2;
      } else if (t == '{' && c == '{') {
        stack.add('{');
        i++;
      } else if (t == '{' && c == '}') {
        stack.removeLast();
        i++;
      } else {
        final raw =
            c == 'r' &&
            i + 1 < s.length &&
            (s[i + 1] == "'" || s[i + 1] == '"');
        final q = raw ? i + 1 : i;
        if (q < s.length && (s[q] == "'" || s[q] == '"')) {
          final quote = s[q];
          final triple = s.startsWith(quote * 3, q);
          final delimiter = triple ? quote * 3 : quote;
          stack.add(raw ? 'r$delimiter' : delimiter);
          i = q + delimiter.length;
        } else {
          i++;
        }
      }
      continue;
    }
    // Inside a string.
    final raw = t.startsWith('r');
    final delimiter = raw ? t.substring(1) : t;
    if (!raw && c == r'\') {
      i += 2;
    } else if (at(delimiter)) {
      stack.removeLast();
      i += delimiter.length;
    } else if (!raw && at(r'${')) {
      stack.add('{');
      i += 2;
    } else {
      i++;
    }
  }
  return inside;
}
