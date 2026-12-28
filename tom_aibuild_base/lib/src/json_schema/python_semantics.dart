/// Python's `repr()` and `re` semantics, as python-jsonschema writes its
/// messages and matches its `pattern` keywords: the workspace's ports of
/// Python validators give the same verdicts and the same wording.
library;

// --- Python repr ------------------------------------------------------------

bool _pyPrintable(int c) {
  if (c < 0x20 || c == 0x7f) return false;
  if (c < 0x7f) return true;
  if (c <= 0xa0 || c == 0xad) return false;
  if (c == 0x1680 || c == 0x3000 || c == 0xfeff) return false;
  if (c >= 0x2000 && c <= 0x200f) return false;
  if (c >= 0x2028 && c <= 0x202f) return false;
  if (c >= 0x205f && c <= 0x206f) return false;
  if (c >= 0xd800 && c <= 0xf8ff) return false;
  return true;
}

String _pyStrRepr(String s) {
  final quote = s.contains("'") && !s.contains('"') ? '"' : "'";
  final b = StringBuffer(quote);
  for (final c in s.runes) {
    if (c == quote.codeUnitAt(0) || c == 0x5c) {
      b
        ..write(r'\')
        ..writeCharCode(c);
    } else if (c == 0x09) {
      b.write(r'\t');
    } else if (c == 0x0a) {
      b.write(r'\n');
    } else if (c == 0x0d) {
      b.write(r'\r');
    } else if (_pyPrintable(c)) {
      b.writeCharCode(c);
    } else if (c < 0x100) {
      b.write('\\x${c.toRadixString(16).padLeft(2, '0')}');
    } else if (c < 0x10000) {
      b.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
    } else {
      b.write('\\U${c.toRadixString(16).padLeft(8, '0')}');
    }
  }
  b.write(quote);
  return b.toString();
}

String _pyFloatRepr(double d) {
  if (d.isNaN) return 'nan';
  if (d.isInfinite) return d > 0 ? 'inf' : '-inf';
  if (d == 0) return d.isNegative ? '-0.0' : '0.0';
  final exp = d.toStringAsExponential();
  final m = RegExp(r'^(-?)(\d)(?:\.(\d+))?e([+-]\d+)$').firstMatch(exp)!;
  final sign = m.group(1)!;
  final digits = m.group(2)! + (m.group(3) ?? '');
  final e = int.parse(m.group(4)!);
  if (e >= -5 && e < 16) {
    String body;
    if (e < 0) {
      body = '0.${'0' * (-e - 1)}$digits';
    } else if (digits.length <= e + 1) {
      body = '${digits.padRight(e + 1, '0')}.0';
    } else {
      body = '${digits.substring(0, e + 1)}.${digits.substring(e + 1)}';
    }
    // Python switches to exponent form below 1e-4.
    if (e >= -4) return '$sign$body';
  }
  final mant = digits.length == 1
      ? digits
      : '${digits[0]}.${digits.substring(1)}';
  final es = e < 0 ? '-' : '+';
  return '$sign${mant}e$es${e.abs().toString().padLeft(2, '0')}';
}

/// Python's `repr()` of a plain JSON value, as python-jsonschema puts it
/// into its messages.
String pyRepr(Object? v) {
  if (v == null) return 'None';
  if (v is bool) return v ? 'True' : 'False';
  if (v is int) return '$v';
  if (v is double) return _pyFloatRepr(v);
  if (v is String) return _pyStrRepr(v);
  if (v is List) return '[${v.map(pyRepr).join(', ')}]';
  if (v is Map) {
    return '{${v.entries.map((e) => '${pyRepr(e.key)}: ${pyRepr(e.value)}').join(', ')}}';
  }
  return '$v';
}

/// Python's `str()` of a plain JSON value.
String pyStr(Object? v) => v is String ? v : pyRepr(v);

// --- Python regexes ---------------------------------------------------------

/// Python's `\s` set (`str.isspace()`), as a character class body.
const pyWhitespaceClass =
    r'\t\n\x0B\x0C\r\x1C-\x1F \x85\xA0  -   '
    r'  　';

const _pyWordClass = r'\p{L}\p{N}_';
const _syntaxChars = r'^$\.*+?()[]{}|/';

/// [pattern], a Python `re` pattern, as a Dart [RegExp] that matches the
/// same strings: `$` also before a final newline, `.` everything but `\n`,
/// `\d` / `\s` / `\w` Unicode-wide as in Python, `\Z` / `\A`, named groups.
/// Residue: `\b`, and `\S` / `\W` inside a character class, keep Dart's
/// meaning.
RegExp pythonRegExp(String pattern) {
  final out = StringBuffer();
  var inClass = false;
  var classStart = false;
  for (var i = 0; i < pattern.length; i++) {
    final c = pattern[i];
    if (c == r'\' && i + 1 < pattern.length) {
      final n = pattern[++i];
      switch (n) {
        case 'd':
          out.write(r'\p{Nd}');
        case 'D':
          out.write(r'\P{Nd}');
        case 's':
          out.write(inClass ? pyWhitespaceClass : '[$pyWhitespaceClass]');
        case 'S':
          out.write(inClass ? r'\S' : '[^$pyWhitespaceClass]');
        case 'w':
          out.write(inClass ? _pyWordClass : '[$_pyWordClass]');
        case 'W':
          out.write(inClass ? r'\W' : '[^$_pyWordClass]');
        case 'Z':
          out.write(r'$');
        case 'A':
          out.write('^');
        default:
          final alnum = RegExp(r'[A-Za-z0-9]').hasMatch(n);
          if (alnum || _syntaxChars.contains(n) || (n == '-' && inClass)) {
            out.write('\\$n');
          } else {
            out.write(n);
          }
      }
      classStart = false;
      continue;
    }
    if (inClass) {
      if (c == ']' && !classStart) {
        inClass = false;
      } else if (c == '^' && classStart && pattern[i - 1] == '[') {
        out.write(c);
        continue;
      }
      classStart = false;
      out.write(c);
      continue;
    }
    switch (c) {
      case '[':
        inClass = true;
        classStart = true;
        out.write(c);
        if (i + 1 < pattern.length && pattern[i + 1] == '^') {
          out.write('^');
          i++;
        }
      case r'$':
        out.write(r'(?=\n?$)');
      case '.':
        out.write(r'[^\n]');
      case '(':
        if (pattern.startsWith('(?P<', i)) {
          out.write('(?<');
          i += 3;
        } else if (pattern.startsWith('(?P=', i)) {
          final end = pattern.indexOf(')', i);
          out.write('\\k<${pattern.substring(i + 4, end)}>');
          i = end;
        } else {
          out.write(c);
        }
      default:
        out.write(c);
    }
  }
  return RegExp(out.toString(), unicode: true);
}
