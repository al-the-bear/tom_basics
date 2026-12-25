/// Pass 1 of the guard, SHAPE: every todo file against
/// `_ai/schemas/yaml/todo.schema.json` (ported from
/// `_ai/schemas/todo_validation.py` and `check_shape` /
/// `shared_classification` of `validate_todo_corpus.py`).
///
/// There is one validation engine: the guard's reporting and enforcement
/// entry points both import it, because the copy nobody runs day-to-day is
/// the one that drifts. This is its Dart counterpart and has to give the
/// same verdicts, the same per-file error counts and the same labels.
///
/// **Why not `package:json_schema`'s validator.** It collapses every error
/// under `if`/`then`/`else`, `allOf`, `anyOf` and `oneOf` into one wrapper
/// error and drops the nested ones (`validator.dart`, `_ifThenElseValidation`
/// and `_validateAllOf` validate into a throw-away sub-validator). The
/// schema's `todos.items` is itself an `if`/`then`/`else`, so every
/// violation inside a todo would come out as one `else violated` error: no
/// label and no count could match. [TodoSchemaValidator] is therefore a
/// Draft-07 evaluator with python-jsonschema's semantics (errors of an
/// applicator are yielded where they occur; `$ref` hides its siblings, as
/// Draft 7 says), and the tests cross-check its verdicts against
/// `package:json_schema`.
///
/// **Dates.** The schema's `format: date` is enforced, and only it: the
/// guard passed a checker for `date` alone ([isIsoDate]), because
/// jsonschema checks no format unasked and 345 timestamps once went through
/// unchecked; `uri` stays unchecked as there.
///
/// **Labels** ([classifyShapeError]) are read from the keyword that fired,
/// not from English prose: the guard digs keys out of jsonschema's
/// messages, which have been reworded across 4.x. The messages themselves
/// are reproduced in python-jsonschema's wording ([pyRepr]) because a
/// violation no label covers is labelled by the first 60 characters of its
/// message, which is the signal that something upstream moved.
///
/// **Regexes** are Python's: `pattern` is a `re.search` with Python's `$`
/// (also before a final newline), `.`, `\d`, `\s` and `\w`
/// ([pythonRegExp]).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../../../config/checks_config.dart' show CheckSeverity;
import '../../rule.dart';
import 'corpus.dart';

// --- format: date -----------------------------------------------------------

final _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}(?=\n?$)');

/// The schema's `format: date`: exactly `YYYY-MM-DD`, and a real day.
///
/// The workspace's own check rather than a library's, because the built-in
/// ones have widened between releases (Python 3.11's `date.fromisoformat`
/// takes `20261020` and week dates). Non-strings are left to `type`, which
/// reports them on its own. Python's `$` also matches before a final
/// newline, so `2026-10-20\n` passes as it does there.
bool isIsoDate(Object? value) {
  if (value is! String) return true;
  if (!_isoDate.hasMatch(value)) return false;
  final y = int.parse(value.substring(0, 4));
  final m = int.parse(value.substring(5, 7));
  final d = int.parse(value.substring(8, 10));
  if (y < 1 || m < 1 || m > 12 || d < 1) return false;
  return d <= DateTime.utc(y, m + 1, 0).day;
}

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

// --- the evaluator ----------------------------------------------------------

/// One schema violation, as python-jsonschema reports it.
class ShapeError {
  const ShapeError(
    this.keyword,
    this.message,
    this.path, {
    this.keys = const [],
    this.againstPatterns = false,
  });

  /// The keyword that fired (`required`, `enum`, ...; `false` for a false
  /// schema).
  final String keyword;

  /// python-jsonschema's wording of it.
  final String message;

  /// The instance path (keys and indices) of the value it concerns.
  final List<Object> path;

  /// The keys it names: the missing one of `required`, the extra ones of
  /// `additionalProperties`.
  final List<String> keys;

  /// An `additionalProperties: false` beside `patternProperties`, whose
  /// message is "... do not match any of the regexes".
  final bool againstPatterns;

  /// The path as the guard writes it: segments joined with `/`.
  String get location => path.map((e) => '$e').join('/');

  /// As `check_shape` lists it: `<location>: <message>`.
  String get formatted => '$location: $message';

  @override
  String toString() => formatted;
}

bool _pyEqual(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is String || b is String) return a == b;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_pyEqual(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final e in a.entries) {
      if (!b.containsKey(e.key) || !_pyEqual(e.value, b[e.key])) return false;
    }
    return true;
  }
  if (a is bool || b is bool) return a == b;
  return a == b;
}

bool _pyTruthy(Object? v) {
  if (v == null || v == false) return false;
  if (v is num) return v != 0;
  if (v is String) return v.isNotEmpty;
  if (v is List) return v.isNotEmpty;
  if (v is Map) return v.isNotEmpty;
  return true;
}

bool _isNumber(Object? v) => v is num;

bool _isType(Object? v, Object? type) => switch (type) {
  'array' => v is List,
  'boolean' => v is bool,
  'integer' => v is int || (v is double && v.isFinite && v == v.truncate()),
  'null' => v == null,
  'number' => v is num,
  'object' => v is Map,
  'string' => v is String,
  _ => false,
};

int _pyLen(Object? v) => switch (v) {
  String() => v.runes.length,
  List() => v.length,
  Map() => v.length,
  _ => 0,
};

/// Where the evaluator puts a violation: collected, or (a validity probe of
/// `if`, `anyOf`, ...) the end of the probe.
abstract class _Sink {
  const _Sink();
  void add(ShapeError e);
}

class _Collect extends _Sink {
  final errors = <ShapeError>[];
  @override
  void add(ShapeError e) => errors.add(e);
}

class _Stop implements Exception {
  const _Stop();
}

class _FailFast extends _Sink {
  const _FailFast();
  @override
  void add(ShapeError e) => throw const _Stop();
}

/// The todo schema, evaluated as python-jsonschema's `Draft7Validator` with
/// the guard's `date` format checker evaluates it.
class TodoSchemaValidator {
  TodoSchemaValidator(this.schema);

  /// [path], a JSON schema file.
  factory TodoSchemaValidator.fromFile(String path) =>
      TodoSchemaValidator(jsonDecode(File(path).readAsStringSync()) as Object?);

  /// The root schema.
  final Object? schema;

  final _regexes = <String, RegExp>{};

  RegExp _re(String pattern) =>
      _regexes.putIfAbsent(pattern, () => pythonRegExp(pattern));

  /// Every violation of [instance], in the order python-jsonschema yields
  /// them.
  List<ShapeError> iterErrors(Object? instance) {
    final out = _Collect();
    _descend(instance, schema, const [], out);
    return out.errors;
  }

  /// Whether [instance] has no violation.
  bool isValid(Object? instance) => _valid(instance, schema);

  bool _valid(Object? instance, Object? sub) {
    try {
      _descend(instance, sub, const [], const _FailFast());
      return true;
    } on _Stop {
      return false;
    }
  }

  Object? _resolve(String ref) {
    if (!ref.startsWith('#')) {
      throw StateError('only local \$refs are read, not $ref');
    }
    Object? node = schema;
    final pointer = ref.substring(1);
    if (pointer.isEmpty) return node;
    for (final raw in pointer.split('/').skip(1)) {
      final part = Uri.decodeComponent(
        raw,
      ).replaceAll('~1', '/').replaceAll('~0', '~');
      if (node is Map && node.containsKey(part)) {
        node = node[part];
      } else if (node is List && int.tryParse(part) != null) {
        node = node[int.parse(part)];
      } else {
        throw StateError('unresolvable \$ref $ref');
      }
    }
    return node;
  }

  void _descend(Object? inst, Object? s, List<Object> path, _Sink out) {
    if (s == true) return;
    if (s == false) {
      out.add(
        ShapeError(
          'false',
          'False schema does not allow ${pyRepr(inst)}',
          path,
        ),
      );
      return;
    }
    if (s is! Map) return;
    final ref = s[r'$ref'];
    final keywords = ref != null ? {r'$ref': ref} : s;
    for (final e in keywords.entries) {
      _keyword('${e.key}', e.value, inst, s, path, out);
    }
  }

  void _err(
    _Sink out,
    String keyword,
    String message,
    List<Object> path, {
    List<String> keys = const [],
    bool againstPatterns = false,
  }) => out.add(
    ShapeError(
      keyword,
      message,
      path,
      keys: keys,
      againstPatterns: againstPatterns,
    ),
  );

  void _keyword(
    String k,
    Object? v,
    Object? inst,
    Map<Object?, Object?> s,
    List<Object> path,
    _Sink out,
  ) {
    // Lazily: the instance may be a whole file.
    late final r = pyRepr(inst);
    switch (k) {
      case r'$ref':
        _descend(inst, _resolve('$v'), path, out);
      case 'additionalItems':
        if (inst is! List || s['items'] is Map) return;
        final items = s['items'];
        final n = items is List ? items.length : 0;
        if (v is Map) {
          for (var i = n; i < inst.length; i++) {
            _descend(inst[i], v, [...path, i], out);
          }
        } else if (!_pyTruthy(v) && inst.length > n) {
          final extras = inst.sublist(n);
          final verb = extras.length == 1 ? 'was' : 'were';
          _err(
            out,
            k,
            'Additional items are not allowed '
            '(${extras.map(pyRepr).join(', ')} $verb unexpected)',
            path,
          );
        }
      case 'additionalProperties':
        if (inst is! Map) return;
        final props = s['properties'] is Map
            ? s['properties'] as Map
            : const <Object?, Object?>{};
        final pp = s['patternProperties'] is Map
            ? (s['patternProperties'] as Map).keys.join('|')
            : '';
        final extras = <String>{
          for (final key in inst.keys)
            if (!props.containsKey(key) &&
                !(pp.isNotEmpty && _re(pp).hasMatch('$key')))
              '$key',
        };
        if (v is Map) {
          for (final x in extras) {
            _descend(inst[x], v, [...path, x], out);
          }
        } else if (!_pyTruthy(v) && extras.isNotEmpty) {
          final sorted = extras.toList()..sort();
          if (s.containsKey('patternProperties')) {
            final verb = extras.length == 1 ? 'does' : 'do';
            final pats =
                ((s['patternProperties'] as Map).keys.map((e) => '$e').toList()
                      ..sort())
                    .map(pyRepr)
                    .join(', ');
            _err(
              out,
              k,
              '${sorted.map(pyRepr).join(', ')} $verb not match any of the '
              'regexes: $pats',
              path,
              keys: sorted,
              againstPatterns: true,
            );
          } else {
            final verb = extras.length == 1 ? 'was' : 'were';
            _err(
              out,
              k,
              'Additional properties are not allowed '
              '(${sorted.map(pyRepr).join(', ')} $verb unexpected)',
              path,
              keys: sorted,
            );
          }
        }
      case 'allOf':
        for (final sub in v as List) {
          _descend(inst, sub, path, out);
        }
      case 'anyOf':
        if ((v as List).any((sub) => _valid(inst, sub))) return;
        _err(out, k, '$r is not valid under any of the given schemas', path);
      case 'oneOf':
        final subs = v as List;
        var first = -1;
        for (var i = 0; i < subs.length; i++) {
          if (_valid(inst, subs[i])) {
            first = i;
            break;
          }
        }
        if (first < 0) {
          _err(out, k, '$r is not valid under any of the given schemas', path);
          return;
        }
        final more = [
          for (var i = first + 1; i < subs.length; i++)
            if (_valid(inst, subs[i])) subs[i],
        ];
        if (more.isNotEmpty) {
          more.add(subs[first]);
          _err(
            out,
            k,
            '$r is valid under each of ${more.map(pyRepr).join(', ')}',
            path,
          );
        }
      case 'const':
        if (!_pyEqual(inst, v)) _err(out, k, '${pyRepr(v)} was expected', path);
      case 'contains':
        if (inst is! List) return;
        if (!inst.any((e) => _valid(e, v))) {
          _err(out, k, 'None of $r are valid under the given schema', path);
        }
      case 'dependencies':
        if (inst is! Map || v is! Map) return;
        for (final d in v.entries) {
          if (!inst.containsKey(d.key)) continue;
          final dep = d.value;
          if (dep is List) {
            for (final each in dep) {
              if (!inst.containsKey(each)) {
                _err(
                  out,
                  k,
                  '${pyRepr(each)} is a dependency of ${pyRepr(d.key)}',
                  path,
                );
              }
            }
          } else {
            _descend(inst, dep, path, out);
          }
        }
      case 'enum':
        final enums = v as List;
        if (enums.every((each) => !_pyEqual(each, inst))) {
          _err(out, k, '$r is not one of ${pyRepr(enums)}', path);
        }
      case 'exclusiveMaximum':
        if (_isNumber(inst) && (inst as num) >= (v as num)) {
          _err(
            out,
            k,
            '$r is greater than or equal to the maximum of ${pyRepr(v)}',
            path,
          );
        }
      case 'exclusiveMinimum':
        if (_isNumber(inst) && (inst as num) <= (v as num)) {
          _err(
            out,
            k,
            '$r is less than or equal to the minimum of ${pyRepr(v)}',
            path,
          );
        }
      case 'format':
        if (v == 'date' && !isIsoDate(inst)) {
          _err(out, k, "$r is not a 'date'", path);
        }
      case 'if':
        if (_valid(inst, v)) {
          if (s.containsKey('then')) _descend(inst, s['then'], path, out);
        } else if (s.containsKey('else')) {
          _descend(inst, s['else'], path, out);
        }
      case 'items':
        if (inst is! List) return;
        if (v is List) {
          for (var i = 0; i < inst.length && i < v.length; i++) {
            _descend(inst[i], v[i], [...path, i], out);
          }
        } else {
          for (var i = 0; i < inst.length; i++) {
            _descend(inst[i], v, [...path, i], out);
          }
        }
      case 'maxItems' || 'maxLength' || 'maxProperties':
        final applies = switch (k) {
          'maxItems' => inst is List,
          'maxLength' => inst is String,
          _ => inst is Map,
        };
        if (applies && _pyLen(inst) > (v as num)) {
          final word = switch (k) {
            'maxProperties' => 'has too many properties',
            _ => 'is too long',
          };
          _err(out, k, '$r ${v == 0 ? 'is expected to be empty' : word}', path);
        }
      case 'minItems' || 'minLength' || 'minProperties':
        final applies = switch (k) {
          'minItems' => inst is List,
          'minLength' => inst is String,
          _ => inst is Map,
        };
        if (applies && _pyLen(inst) < (v as num)) {
          final word = switch (k) {
            'minProperties' => 'does not have enough properties',
            _ => 'is too short',
          };
          _err(out, k, '$r ${v == 1 ? 'should be non-empty' : word}', path);
        }
      case 'maximum':
        if (_isNumber(inst) && (inst as num) > (v as num)) {
          _err(out, k, '$r is greater than the maximum of ${pyRepr(v)}', path);
        }
      case 'minimum':
        if (_isNumber(inst) && (inst as num) < (v as num)) {
          _err(out, k, '$r is less than the minimum of ${pyRepr(v)}', path);
        }
      case 'multipleOf':
        if (!_isNumber(inst)) return;
        final n = inst as num;
        final bool failed;
        if (v is double) {
          final q = n / v;
          failed = q.isFinite && q != q.truncateToDouble();
        } else {
          failed = n % (v as num) != 0;
        }
        if (failed) _err(out, k, '$r is not a multiple of ${pyStr(v)}', path);
      case 'not':
        if (_valid(inst, v)) {
          _err(out, k, '$r should not be valid under ${pyRepr(v)}', path);
        }
      case 'pattern':
        if (inst is String && !_re('$v').hasMatch(inst)) {
          _err(out, k, '$r does not match ${pyRepr(v)}', path);
        }
      case 'patternProperties':
        if (inst is! Map || v is! Map) return;
        for (final pe in v.entries) {
          for (final ie in inst.entries) {
            if (_re('${pe.key}').hasMatch('${ie.key}')) {
              _descend(ie.value, pe.value, [...path, '${ie.key}'], out);
            }
          }
        }
      case 'properties':
        if (inst is! Map || v is! Map) return;
        for (final pe in v.entries) {
          if (inst.containsKey(pe.key)) {
            _descend(inst[pe.key], pe.value, [...path, '${pe.key}'], out);
          }
        }
      case 'propertyNames':
        if (inst is! Map) return;
        for (final key in inst.keys) {
          _descend(key, v, path, out);
        }
      case 'required':
        if (inst is! Map) return;
        for (final prop in v as List) {
          if (!inst.containsKey(prop)) {
            _err(
              out,
              k,
              '${pyRepr(prop)} is a required property',
              path,
              keys: ['$prop'],
            );
          }
        }
      case 'type':
        final types = v is String ? [v] : v as List;
        if (!types.any((t) => _isType(inst, t))) {
          _err(
            out,
            k,
            '$r is not of type ${types.map(pyRepr).join(', ')}',
            path,
          );
        }
      case 'uniqueItems':
        if (!_pyTruthy(v) || inst is! List) return;
        for (var i = 0; i < inst.length; i++) {
          for (var j = i + 1; j < inst.length; j++) {
            if (_pyEqual(inst[i], inst[j])) {
              _err(out, k, '$r has non-unique elements', path);
              return;
            }
          }
        }
    }
  }
}

// --- labels -----------------------------------------------------------------

final _quoted = RegExp("'([^']+)'");

/// Every single-quoted run in a message, in order (the guard's
/// `quoted_keys`, kept for messages that only carry prose).
List<String> quotedKeys(String message) => [
  for (final m in _quoted.allMatches(message)) m.group(1)!,
];

String _first60(String s) => String.fromCharCodes(s.runes.take(60));

/// Labels a violation by the key it concerns (`classify` of the guard), one
/// label per key: `extra:<key>` for each key `additionalProperties`
/// refuses, `missing:<key>`, and `pattern:` / `enum:` / `type:` /
/// `format:<field>` with the last segment of the instance path (`?` at the
/// root). Anything else, and a recognised keyword whose key cannot be named,
/// is labelled by the first 60 characters of its message: ugly on purpose,
/// it is the signal that something moved.
///
/// Read from the keyword, where the guard reads jsonschema's prose; the one
/// case the prose decides differently is kept: an `additionalProperties`
/// beside `patternProperties` says "does not match any of the regexes" and
/// is labelled `pattern:`.
List<String> classifyShapeError(ShapeError e) {
  final field = e.path.isEmpty ? '?' : '${e.path.last}';
  if (e.keyword == 'additionalProperties' && e.againstPatterns) {
    return ['pattern:$field'];
  }
  if (e.keyword == 'additionalProperties' && e.keys.isNotEmpty) {
    return [for (final key in e.keys) 'extra:$key'];
  }
  if (e.keyword == 'required' && e.keys.isNotEmpty) {
    return ['missing:${e.keys.first}'];
  }
  switch (e.keyword) {
    case 'pattern':
      return ['pattern:$field'];
    case 'enum':
      return ['enum:$field'];
    case 'type':
      return ['type:$field'];
    case 'format':
      return ['format:$field'];
  }
  return [_first60(e.message)];
}

/// The per-label counts of [data]'s violations (`reason_histogram`).
Map<String, int> reasonHistogram(TodoSchemaValidator validator, Object? data) {
  final c = <String, int>{};
  for (final e in validator.iterErrors(data)) {
    for (final label in classifyShapeError(e)) {
      c[label] = (c[label] ?? 0) + 1;
    }
  }
  return c;
}

/// The classifications a schema constraint produces; `parse-error` and the
/// raw-message fallback are nothing a schema edit causes.
const schemaClasses = {'missing', 'extra', 'enum', 'pattern', 'type'};

/// The one line that connects a corpus failure to a schema edit, or null.
///
/// When every finding carries the same classification, the likeliest cause
/// is one rule rather than many files (a key made required, an enum
/// narrowed). The engine reads no git, so it names the possibility and
/// leaves the connection to the reader. One finding is a file with a
/// mistake in it, not a pattern: at least two.
String? sharedClassification(Map<String, int> reasons) {
  if (reasons.length != 1) return null;
  final MapEntry(key: reason, value: n) = reasons.entries.single;
  if (n < 2 || !schemaClasses.contains(reason.split(':').first)) return null;
  return 'all $n findings are `$reason`; '
      'if you just edited the schema, that is where to look';
}

// --- the pass ---------------------------------------------------------------

/// What pass 1 found: per failing file its violations as `check_shape`
/// lists them (a parse failure as one `PARSE: ...`), the label histogram,
/// and one finding per label.
class ShapeResult {
  ShapeResult(this.perFile, this.reasons, this.findings);

  final Map<String, List<String>> perFile;
  final Map<String, int> reasons;
  final List<AiFinding> findings;

  /// [sharedClassification] of [reasons].
  String? get hint => sharedClassification(reasons);
}

/// The 1-based line of the YAML error in [text], or null.
int? _parseErrorLine(String? text) {
  if (text == null) return null;
  try {
    loadYamlNode(text);
  } on YamlException catch (e) {
    final span = e.span;
    return span == null ? null : span.start.line + 1;
  }
  return null;
}

String? _todoIdAt(Object? data, List<Object> path) {
  if (path.length < 2 || path[0] != 'todos' || path[1] is! int) return null;
  final todos = data is Map ? data['todos'] : null;
  if (todos is! List) return null;
  final todo = todos[path[1] as int];
  final id = todo is Map ? todo['id'] : null;
  return id == null ? null : pyStr(id);
}

/// Pass 1 over [corpus]: every file against [validator].
///
/// A file that does not parse is one `parse-error` finding (torn
/// mid-write, not UTF-8, not YAML, or a key written twice), with the line
/// of the YAML error. A violation is one finding per label (an
/// `additionalProperties` naming three keys is one violation, three
/// findings): kind the label, field the instance path, todo the id of the
/// todo it lies in.
ShapeResult checkShape(AiCorpus corpus, TodoSchemaValidator validator) {
  final perFile = <String, List<String>>{};
  final reasons = <String, int>{};
  final findings = <AiFinding>[];
  for (final rel in corpus.files) {
    final parse = corpus.parseErrors[rel];
    if (parse != null) {
      perFile[rel] = ['PARSE: $parse'];
      reasons['parse-error'] = (reasons['parse-error'] ?? 0) + 1;
      final line = _parseErrorLine(corpus.texts[rel]);
      findings.add(
        AiFinding(
          'parse-error',
          rel,
          detail: line == null ? '$parse' : '$parse (line $line)',
          line: line,
        ),
      );
      continue;
    }
    final data = corpus.data[rel];
    final errs = <String>[];
    for (final e in validator.iterErrors(data)) {
      errs.add(e.formatted);
      for (final label in classifyShapeError(e)) {
        reasons[label] = (reasons[label] ?? 0) + 1;
        findings.add(
          AiFinding(
            label,
            rel,
            todoId: _todoIdAt(data, e.path),
            field: e.location.isEmpty ? null : e.location,
            detail: e.message,
          ),
        );
      }
    }
    if (errs.isNotEmpty) perFile[rel] = errs;
  }
  return ShapeResult(perFile, reasons, findings);
}

/// Where the schema lives in the `_ai` repository [aiDir].
String todoSchemaPath(String aiDir) =>
    p.join(aiDir, 'schemas', 'yaml', 'todo.schema.json');

/// `ai.shape`: every todo file of the Tom root parses and fits the todo
/// schema (pass 1). Errors: the guard blocks on every one.
class AiShapeRule extends CheckRule {
  const AiShapeRule();

  @override
  String get id => 'ai.shape';

  @override
  int get version => 1;

  @override
  String get title => 'Every todo file parses and fits the todo schema';

  @override
  String get rationale =>
      'the schema is the shape every todo reader relies on; a file that '
      'fails it, or does not parse, breaks the next reader '
      '(_ai/schemas/todo_validation.py, validate_todo_corpus.py pass 1)';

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
    final tomRoot = context.snapshot.tomRoot;
    final schemaFile = todoSchemaPath(
      p.joinAll([tomRoot, ...context.scope.path.split('/')]),
    );
    if (!File(schemaFile).existsSync()) {
      throw RuleCannotRun('no todo schema at $schemaFile');
    }
    final validator = TodoSchemaValidator.fromFile(schemaFile);
    final result = checkShape(corpusOnDisk(tomRoot), validator);
    return [for (final f in result.findings) f.toRuleFinding(id)];
  }
}
