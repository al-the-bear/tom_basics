/// `ai-history-json`: the merge of a session's `history.json` (the port of
/// `historyJson.ts`). A file is in the new format when a raw turn carries a
/// `timestamp`. Only one side new: that side. Both old: ours. Both new: the
/// turns' union by timestamp (the longer content wins), sorted; the compacted
/// summary the non-empty one, both non-empty the newer `savedAt`'s; the newer
/// `savedAt`. Written as `JSON.stringify(v, null, 2)` writes it.
library;

import 'dart:convert';

import 'merge_common.dart';

Object? _read(String? text) {
  if (text == null || text.isEmpty) return _missing;
  try {
    return jsonDecode(text);
  } on FormatException {
    return _missing;
  }
}

const _missing = Object();

typedef _Extracted = ({String savedAt, Object? summary, List<Object?> turns});

_Extracted? _extract(Object? data) {
  if (identical(data, _missing)) {
    return (savedAt: '', summary: '', turns: <Object?>[]);
  }
  if (data is! Map) return null;
  final saved = data['savedAt'] ?? '';
  final msgs = data['messages'] ?? <String, Object?>{};
  Object? summary = '';
  Object? turns = <Object?>[];
  if (msgs is Map) {
    summary = msgs['compactedSummary'] ?? '';
    turns = msgs['rawTurns'] ?? <Object?>[];
  }
  return (
    savedAt: saved is String ? saved : jsString(saved),
    summary: summary,
    turns: turns is List ? turns : <Object?>[],
  );
}

bool _isNew(List<Object?> turns) =>
    turns.any((t) => t is Map && t.containsKey('timestamp'));

int _contentLen(Object? v) => switch (v) {
  final String s => pyLen(s),
  final List l => l.length,
  final Map m => m.length,
  _ => 0,
};

bool _truthy(Object? v) => switch (v) {
  final String s => s.isNotEmpty,
  final List l => l.isNotEmpty,
  final Map m => m.isNotEmpty,
  null => false,
  final bool b => b,
  final num n => n != 0 && !n.isNaN,
  _ => true,
};

/// JavaScript's truthiness of a JSON value (`!v` false): an empty list or
/// object is truthy there.
bool _jsTruthy(Object? v) => switch (v) {
  null => false,
  final String s => s.isNotEmpty,
  final bool b => b,
  final num n => n != 0 && !n.isNaN,
  _ => true,
};

/// JavaScript's `String(v)` for a JSON value.
String jsString(Object? v) => switch (v) {
  null => 'null',
  final String s => s,
  final List l => l.map((e) => e == null ? '' : jsString(e)).join(','),
  final Map _ => '[object Object]',
  final num n => _jsNumber(n),
  _ => '$v',
};

String _jsNumber(num n) {
  if (n is int) return '$n';
  final d = n as double;
  if (d == d.truncateToDouble() && d.abs() < 1e21) return d.toInt().toString();
  return '$d';
}

/// The driver.
MergeOutcome mergeHistoryJson(MergeSides sides) {
  final o = _extract(_read(sides.ours));
  final t = _extract(_read(sides.theirs));
  if (o == null || t == null) {
    return const MergeFail('ai-history-json: a side is not a JSON object.');
  }
  final oursNew = _isNew(o.turns);
  final theirsNew = _isNew(t.turns);
  if (!theirsNew) return const MergeKeep();
  if (!oursNew) return MergeMerged(sides.theirs ?? '');
  final byTs = <String, Map>{};
  for (final turn in [...o.turns, ...t.turns]) {
    if (turn is! Map) continue;
    final ts = turn['timestamp'];
    if (!_jsTruthy(ts)) continue;
    final key = jsString(ts);
    final existing = byTs[key];
    if (existing == null ||
        _contentLen(turn['content'] ?? '') >
            _contentLen(existing['content'] ?? '')) {
      byTs[key] = turn;
    }
  }
  final turns = sortByKey(
    byTs.values.toList(),
    (x) => jsString(x['timestamp'] ?? ''),
  );
  final Object? summary = _truthy(o.summary) && _truthy(t.summary)
      ? (pyCompare(o.savedAt, t.savedAt) >= 0 ? o.summary : t.summary)
      : (_truthy(o.summary) ? o.summary : t.summary);
  final savedAt = o.savedAt.isNotEmpty && t.savedAt.isNotEmpty
      ? (pyCompare(o.savedAt, t.savedAt) >= 0 ? o.savedAt : t.savedAt)
      : (o.savedAt.isNotEmpty ? o.savedAt : t.savedAt);
  return MergeMerged(
    '${jsJsonStringify({
      'savedAt': savedAt,
      'messages': {'compactedSummary': summary, 'rawTurns': turns},
    })}\n',
  );
}

/// `JSON.stringify(v, null, 2)`: an integral double is written as an integer,
/// object keys that are array indices first in ascending order (as a
/// JavaScript object orders them), the rest in insertion order.
String jsJsonStringify(Object? v) {
  final b = StringBuffer();
  _write(b, v, '');
  return '$b';
}

final _indexKey = RegExp(r'^(0|[1-9]\d*)$');

void _write(StringBuffer b, Object? v, String indent) {
  switch (v) {
    case null:
      b.write('null');
    case final bool x:
      b.write(x ? 'true' : 'false');
    case final num n:
      b.write(n is double && (n.isNaN || n.isInfinite) ? 'null' : _jsNumber(n));
    case final String s:
      b.write(_quote(s));
    case final List l:
      if (l.isEmpty) {
        b.write('[]');
        return;
      }
      final inner = '$indent  ';
      b.write('[\n');
      for (var i = 0; i < l.length; i++) {
        b.write(inner);
        _write(b, l[i], inner);
        if (i < l.length - 1) b.write(',');
        b.write('\n');
      }
      b.write('$indent]');
    case final Map m:
      final keys = [for (final k in m.keys) '$k'];
      final idx =
          keys.where((k) => _indexKey.hasMatch(k) && k.length < 16).toList()
            ..sort((a, c) => int.parse(a).compareTo(int.parse(c)));
      final ordered = [...idx, ...keys.where((k) => !idx.contains(k))];
      if (ordered.isEmpty) {
        b.write('{}');
        return;
      }
      final inner = '$indent  ';
      b.write('{\n');
      for (var i = 0; i < ordered.length; i++) {
        b.write('$inner${_quote(ordered[i])}: ');
        _write(b, m[ordered[i]], inner);
        if (i < ordered.length - 1) b.write(',');
        b.write('\n');
      }
      b.write('$indent}');
    default:
      b.write(_quote('$v'));
  }
}

/// JSON.stringify's string quoting (well-formed: a lone surrogate escaped).
String _quote(String s) {
  final b = StringBuffer('"');
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    switch (c) {
      case 0x22:
        b.write(r'\"');
      case 0x5C:
        b.write(r'\\');
      case 0x08:
        b.write(r'\b');
      case 0x0C:
        b.write(r'\f');
      case 0x0A:
        b.write(r'\n');
      case 0x0D:
        b.write(r'\r');
      case 0x09:
        b.write(r'\t');
      default:
        if (c < 0x20) {
          b.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
        } else if (c >= 0xD800 && c <= 0xDBFF) {
          final next = i + 1 < s.length ? s.codeUnitAt(i + 1) : 0;
          if (next >= 0xDC00 && next <= 0xDFFF) {
            b.writeCharCode(c);
            b.writeCharCode(next);
            i++;
          } else {
            b.write('\\u${c.toRadixString(16)}');
          }
        } else if (c >= 0xDC00 && c <= 0xDFFF) {
          b.write('\\u${c.toRadixString(16)}');
        } else {
          b.writeCharCode(c);
        }
    }
  }
  b.write('"');
  return '$b';
}
