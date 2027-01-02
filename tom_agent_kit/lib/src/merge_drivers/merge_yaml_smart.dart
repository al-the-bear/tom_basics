/// `ai-yaml-smart`: the key-level merge of the `_ai` YAML files — todo files,
/// extension configs (the port of `yamlSmart.ts`, with its merge rules):
///
/// - a top-level mapping: the union of its keys; a collision goes to the side
///   whose value has the larger `updated` (or `updated_at`), else ours; a key
///   whose value is an `id`-keyed list on both sides (a todo file's `todos:`)
///   is merged by item `id`;
/// - a top-level list: merged by item `id` (the same `updated` rule); items
///   without an `id` appended from both sides, after the others;
/// - an empty side gives the other; an invalid YAML or mismatched top-level
///   shapes fail (git's conflict markers).
///
/// The text (user decision, build_tom 04_wst3 option (c)): every entry the
/// merge does not touch keeps its text byte for byte — comments, blank lines,
/// quoting, number forms. Only an entry theirs wins is replaced (by theirs'
/// text of it), an entry only theirs has is appended (its text), and an
/// `id`-list is rebuilt from its items' own texts in the merged order (an item
/// taken from theirs re-indented to ours' list). The Node bundle re-writes
/// the whole file with npm yaml's stringifier; the merged values are the
/// same. A document with aliases, or an edit inside a flow collection, is
/// merged by value and written anew ([dumpYaml]).
library;

import 'package:yaml/yaml.dart';

import 'merge_common.dart';
import 'merge_history_json.dart' show jsString;

/// The driver.
MergeOutcome mergeYamlSmart(MergeSides sides) {
  final ours = _load(sides.ours);
  final theirs = _load(sides.theirs);
  if (ours case _LoadError(:final message)) {
    return MergeFail('ai-yaml-smart: YAML parse error in ours: $message');
  }
  if (theirs case _LoadError(:final message)) {
    return MergeFail('ai-yaml-smart: YAML parse error in theirs: $message');
  }
  if (ours is _Empty && theirs is _Empty) return const MergeMerged('');
  if (ours is _Empty) return MergeMerged(sides.theirs ?? '');
  if (theirs is _Empty) return const MergeKeep();
  final o = (ours as _Loaded).node;
  final t = (theirs as _Loaded).node;
  final bothMaps = o is YamlMap && t is YamlMap;
  final bothLists = o is YamlList && t is YamlList;
  if (!bothMaps && !bothLists) {
    return MergeFail(
      'ai-yaml-smart: incompatible top-level types at ${sides.display}; '
      'ours=${_typeName(o)}, theirs=${_typeName(t)}',
    );
  }
  if (!_hasAlias(o) && !_hasAlias(t)) {
    final text = _TextMerge(sides.ours!, sides.theirs!).merge(o, t);
    if (text != null) return MergeMerged(text);
  }
  final merged = bothMaps
      ? mergeMapValues(_plain(o) as Map, _plain(t) as Map)
      : mergeIdListValues(_plain(o) as List, _plain(t) as List);
  return MergeMerged(dumpYaml(merged));
}

// ── loading ─────────────────────────────────────────────────────────────────

sealed class _Load {}

class _Empty extends _Load {}

class _LoadError extends _Load {
  _LoadError(this.message);
  final String message;
}

class _Loaded extends _Load {
  _Loaded(this.node);
  final YamlNode node;
}

_Load _load(String? text) {
  if (isBlank(text)) return _Empty();
  final YamlNode node;
  try {
    node = loadYamlNode(text!);
  } on YamlException catch (e) {
    return _LoadError(e.message);
  }
  // A document holding only null (`~`) reads as empty.
  if (node is YamlScalar && node.value == null) return _Empty();
  return _Loaded(node);
}

String _typeName(YamlNode n) {
  if (n is YamlMap) return 'dict';
  if (n is YamlList) return 'list';
  final v = (n as YamlScalar).value;
  return switch (v) {
    null => 'NoneType',
    String() => 'string',
    num() => 'number',
    bool() => 'boolean',
    _ => 'object',
  };
}

/// An alias reads as the anchored node itself: a node met twice.
bool _hasAlias(YamlNode root) {
  final seen = Set<YamlNode>.identity();
  bool walk(YamlNode n) {
    if (!seen.add(n)) return true;
    if (n is YamlMap) {
      for (final e in n.nodes.entries) {
        if (walk(e.key as YamlNode) || walk(e.value)) return true;
      }
    } else if (n is YamlList) {
      for (final c in n.nodes) {
        if (walk(c)) return true;
      }
    }
    return false;
  }

  return walk(root);
}

// ── the rules, on nodes ─────────────────────────────────────────────────────

/// JavaScript truthiness of a scalar's value.
bool _truthy(Object? v) => switch (v) {
  null => false,
  final String s => s.isNotEmpty,
  final bool b => b,
  final num n => n != 0 && !n.isNaN,
  _ => true,
};

YamlNode? _child(YamlMap m, String key) {
  for (final e in m.nodes.entries) {
    final k = e.key;
    if (k is YamlScalar && k.value == key) return e.value;
  }
  return null;
}

Object? _nodeValue(YamlNode? n) => n is YamlScalar ? n.value : n;

String _updatedOf(YamlNode n) {
  if (n is! YamlMap) return '';
  var u = _nodeValue(_child(n, 'updated'));
  if (!_truthy(u)) u = _nodeValue(_child(n, 'updated_at'));
  if (!_truthy(u)) return '';
  return u is YamlNode ? '[object Object]' : jsString(u);
}

/// Theirs only when it has an `updated` and it is larger.
bool _theirsWins(YamlNode ours, YamlNode theirs) {
  final uo = _updatedOf(ours);
  final ut = _updatedOf(theirs);
  return ut.isNotEmpty && (uo.isEmpty || pyCompare(ut, uo) > 0);
}

bool _isIdList(YamlNode n) =>
    n is YamlList &&
    n.nodes.any((i) => i is YamlMap && _child(i, 'id') != null);

/// The merged order of two id-lists: (item, from theirs) — the ids in first
/// appearance, each the newer by `updated`, then the items without an id.
List<(YamlNode, bool)> _idOrder(YamlList ours, YamlList theirs) {
  final noId = <(YamlNode, bool)>[];
  final byId = <Object, (YamlNode, bool)>{};
  final order = <Object>[];
  for (final (items, fromTheirs) in [
    (ours.nodes, false),
    (theirs.nodes, true),
  ]) {
    for (final item in items) {
      final id = item is YamlMap ? _nodeValue(_child(item, 'id')) : null;
      if (id == null) {
        noId.add((item, fromTheirs));
        continue;
      }
      final existing = byId[id];
      if (existing != null) {
        if (_theirsWins(existing.$1, item)) byId[id] = (item, fromTheirs);
      } else {
        byId[id] = (item, fromTheirs);
        order.add(id);
      }
    }
  }
  return [for (final k in order) byId[k]!, ...noId];
}

// ── the text ────────────────────────────────────────────────────────────────

class _NeedsValueMerge implements Exception {}

class _Edit {
  _Edit(this.start, this.end, this.text);
  final int start;
  final int end;
  final String text;
}

/// The merge written into ours' text; null when it must be done by value.
class _TextMerge {
  _TextMerge(this.ours, this.theirs);
  final String ours;
  final String theirs;
  final edits = <_Edit>[];

  String? merge(YamlNode o, YamlNode t) {
    try {
      if (o is YamlMap && t is YamlMap) {
        _mergeMaps(o, t);
      } else {
        _mergeLists(o as YamlList, t as YamlList);
      }
    } on _NeedsValueMerge {
      return null;
    }
    edits.sort((a, b) => b.start.compareTo(a.start));
    var out = ours;
    for (final e in edits) {
      out = out.replaceRange(e.start, e.end, e.text);
    }
    return out;
  }

  void _mergeMaps(YamlMap o, YamlMap t) {
    if (o.style == CollectionStyle.FLOW) throw _NeedsValueMerge();
    final appended = <String>[];
    final oursCol = _column(
      ours,
      o.nodes.keys.isEmpty ? 0 : _start(o.nodes.keys.first as YamlNode),
    );
    for (final e in t.nodes.entries) {
      final kt = e.key as YamlNode;
      final vt = e.value;
      final ko = _findKey(o, (kt as YamlScalar).value);
      if (ko == null) {
        final core = _pairCore(theirs, kt, vt);
        appended.add(_reindent(core, oursCol - _column(theirs, _start(kt))));
        continue;
      }
      final vo = o.nodes[ko]!;
      if (_isIdList(vo) && _isIdList(vt)) {
        _mergeLists(vo as YamlList, vt as YamlList);
        continue;
      }
      if (_theirsWins(vo, vt)) {
        final start = _lineStart(ours, _start(ko));
        final end = _lineEnd(ours, _contentEnd(vo, ko));
        final core = _pairCore(theirs, kt, vt);
        edits.add(
          _Edit(
            start,
            end,
            _reindent(core, oursCol - _column(theirs, _start(kt))),
          ),
        );
      }
    }
    if (appended.isNotEmpty) {
      final at = _lineEnd(ours, _contentEnd(o));
      edits.add(_Edit(at, at, appended.map((a) => '\n$a').join()));
    }
  }

  YamlNode? _findKey(YamlMap m, Object? value) {
    for (final k in m.nodes.keys) {
      if (k is YamlScalar && k.value == value) return k;
    }
    return null;
  }

  void _mergeLists(YamlList o, YamlList t) {
    if (o.style == CollectionStyle.FLOW ||
        t.style == CollectionStyle.FLOW ||
        o.nodes.isEmpty) {
      throw _NeedsValueMerge();
    }
    final oc = _chunks(ours, o);
    final tc = t.nodes.isEmpty ? <YamlNode, String>{} : _chunks(theirs, t);
    final delta =
        _dashColumn(ours, o.nodes.first) -
        (t.nodes.isEmpty ? 0 : _dashColumn(theirs, t.nodes.first));
    final parts = [
      for (final (item, fromTheirs) in _idOrder(o, t))
        fromTheirs ? _reindent(tc[item]!, delta) : oc[item]!,
    ];
    final start = _lineStart(ours, _dashOffset(ours, o.nodes.first));
    final end = _regionEnd(ours, o);
    var text = parts.join();
    // The region ends at its last item's last line; blank lines a moved item
    // carried after it stay out of the end.
    text = text.replaceFirst(RegExp(r'\n[ \t\n]*$'), '\n');
    if (!ours.substring(start, end).endsWith('\n')) {
      text = text.substring(0, text.length - 1);
    }
    edits.add(_Edit(start, end, text));
  }

  /// Each item's text: from its dash line to the next item's dash line (the
  /// last to the end of its content line), ending in a line break.
  Map<YamlNode, String> _chunks(String text, YamlList list) {
    final items = list.nodes;
    final out = Map<YamlNode, String>.identity();
    for (var i = 0; i < items.length; i++) {
      final start = _lineStart(text, _dashOffset(text, items[i]));
      final end = i + 1 < items.length
          ? _lineStart(text, _dashOffset(text, items[i + 1]))
          : _regionEnd(text, list);
      final chunk = text.substring(start, end);
      out[items[i]] = chunk.endsWith('\n') ? chunk : '$chunk\n';
    }
    return out;
  }

  int _regionEnd(String text, YamlList list) {
    final e = _lineEnd(text, _contentEnd(list));
    return e < text.length ? e + 1 : e;
  }
}

int _start(YamlNode n) => n.span.start.offset;

/// The end of a node's own content: its last scalar or flow collection (a
/// block collection's span runs on to the next token).
int _contentEnd(YamlNode n, [YamlNode? key]) {
  var end = key == null ? 0 : key.span.end.offset;
  void walk(YamlNode x) {
    if (x is YamlScalar ||
        (x is YamlMap && x.style == CollectionStyle.FLOW) ||
        (x is YamlList && x.style == CollectionStyle.FLOW)) {
      if (x.span.end.offset > end) end = x.span.end.offset;
      return;
    }
    if (x is YamlMap) {
      for (final e in x.nodes.entries) {
        walk(e.key as YamlNode);
        walk(e.value);
      }
    } else if (x is YamlList) {
      for (final c in x.nodes) {
        walk(c);
      }
    }
  }

  walk(n);
  return end;
}

/// A pair's text: from its key's line to the end of its value's last line.
String _pairCore(String text, YamlNode key, YamlNode value) => text.substring(
  _lineStart(text, _start(key)),
  _lineEnd(text, _contentEnd(value, key)),
);

int _lineStart(String text, int offset) =>
    offset <= 0 ? 0 : text.lastIndexOf('\n', offset - 1) + 1;

/// The offset of the line break ending the line [offset] is on (an offset
/// right after a line break counts to the line before it).
int _lineEnd(String text, int offset) {
  if (offset > 0 && text.codeUnitAt(offset - 1) == 0x0A) return offset - 1;
  final i = text.indexOf('\n', offset);
  return i < 0 ? text.length : i;
}

int _column(String text, int offset) => offset - _lineStart(text, offset);

/// The `-` of a block list item (it may stand alone on the line before).
int _dashOffset(String text, YamlNode item) {
  var i = _start(item) - 1;
  while (i >= 0 && text.codeUnitAt(i) != 0x2D) {
    i--;
  }
  return i < 0 ? _start(item) : i;
}

int _dashColumn(String text, YamlNode item) =>
    _column(text, _dashOffset(text, item));

/// Shift every non-blank line by [delta] columns (only spaces removed).
String _reindent(String chunk, int delta) {
  if (delta == 0) return chunk;
  final lines = chunk.split('\n');
  return [
    for (final l in lines)
      if (jsTrim(l).isEmpty)
        l
      else if (delta > 0)
        '${' ' * delta}$l'
      else
        l.substring(_leadingSpaces(l) < -delta ? _leadingSpaces(l) : -delta),
  ].join('\n');
}

int _leadingSpaces(String l) {
  var i = 0;
  while (i < l.length && l.codeUnitAt(i) == 0x20) {
    i++;
  }
  return i;
}

// ── by value (aliases, flow collections) ────────────────────────────────────

Object? _plain(YamlNode n) {
  if (n is YamlMap) {
    return {
      for (final e in n.nodes.entries)
        (e.key as YamlNode).value: _plain(e.value),
    };
  }
  if (n is YamlList) return [for (final c in n.nodes) _plain(c)];
  return (n as YamlScalar).value;
}

String _plainUpdated(Object? v) {
  if (v is! Map) return '';
  var u = v['updated'];
  if (!_truthy(u)) u = v['updated_at'];
  return _truthy(u) ? jsString(u) : '';
}

bool _plainTheirsWins(Object? ours, Object? theirs) {
  final uo = _plainUpdated(ours);
  final ut = _plainUpdated(theirs);
  return ut.isNotEmpty && (uo.isEmpty || pyCompare(ut, uo) > 0);
}

bool _plainIsIdList(Object? v) =>
    v is List && v.any((i) => i is Map && i.containsKey('id'));

/// The top-level list rule on values.
List<Object?> mergeIdListValues(List ours, List theirs) {
  final noId = <Object?>[];
  final byId = <Object, Object?>{};
  final order = <Object>[];
  for (final item in [...ours, ...theirs]) {
    final id = item is Map ? item['id'] : null;
    if (id == null) {
      noId.add(item);
      continue;
    }
    final key = id is Map || id is List ? Object() : id;
    if (byId.containsKey(key)) {
      if (_plainTheirsWins(byId[key], item)) byId[key] = item;
    } else {
      byId[key] = item;
      order.add(key);
    }
  }
  return [for (final k in order) byId[k], ...noId];
}

/// The top-level mapping rule on values.
Map<Object?, Object?> mergeMapValues(Map ours, Map theirs) {
  final out = <Object?, Object?>{...ours};
  for (final e in theirs.entries) {
    if (!out.containsKey(e.key)) {
      out[e.key] = e.value;
      continue;
    }
    final vo = out[e.key];
    if (_plainIsIdList(vo) && _plainIsIdList(e.value)) {
      out[e.key] = mergeIdListValues(vo as List, e.value as List);
      continue;
    }
    if (_plainTheirsWins(vo, e.value)) out[e.key] = e.value;
  }
  return out;
}

/// A value written as block YAML (lists indented under their key; a string
/// plain where it reads back the same, else double-quoted).
String dumpYaml(Object? value) {
  final b = StringBuffer();
  _dump(b, value, 0, inline: false);
  final s = '$b';
  return s.endsWith('\n') ? s : '$s\n';
}

void _dump(StringBuffer b, Object? v, int indent, {required bool inline}) {
  final pad = ' ' * indent;
  if (v is Map && v.isNotEmpty) {
    var first = true;
    for (final e in v.entries) {
      if (!(first && inline)) b.write(pad);
      first = false;
      b.write('${_scalar(e.key)}:');
      _dumpValue(b, e.value, indent);
    }
  } else if (v is List && v.isNotEmpty) {
    var first = true;
    for (final item in v) {
      if (!(first && inline)) b.write(pad);
      first = false;
      b.write('-');
      if ((item is Map || item is List) && (item as dynamic).isNotEmpty) {
        b.write(' ');
        _dump(b, item, indent + 2, inline: true);
      } else {
        b.write(' ${_scalar(item)}\n');
      }
    }
  } else {
    b.write('${_scalar(v)}\n');
  }
}

void _dumpValue(StringBuffer b, Object? v, int indent) {
  if (v is Map && v.isNotEmpty) {
    b.write('\n');
    _dump(b, v, indent + 2, inline: false);
  } else if (v is List && v.isNotEmpty) {
    b.write('\n');
    _dump(b, v, indent + 2, inline: false);
  } else {
    b.write(' ${_scalar(v)}\n');
  }
}

final _plainSafe = RegExp(r'^[A-Za-z_./][A-Za-z0-9_ ./()-]*$');
final _reserved = RegExp(
  r'^(~|null|Null|NULL|true|True|TRUE|false|False|FALSE|y|n|yes|no|on|off|Yes|No|On|Off|YES|NO|ON|OFF)$',
);

String _scalar(Object? v) => switch (v) {
  null => 'null',
  Map() => '{}',
  List() => '[]',
  final bool x => '$x',
  final num n => jsString(n),
  final String s =>
    _plainSafe.hasMatch(s) && !_reserved.hasMatch(s) && !s.endsWith(' ')
        ? s
        : jsJsonQuote(s),
  _ => jsJsonQuote('$v'),
};

/// A JSON string (a valid YAML double-quoted scalar).
String jsJsonQuote(String s) {
  final b = StringBuffer('"');
  for (final c in s.runes) {
    switch (c) {
      case 0x22:
        b.write(r'\"');
      case 0x5C:
        b.write(r'\\');
      case 0x0A:
        b.write(r'\n');
      case 0x0D:
        b.write(r'\r');
      case 0x09:
        b.write(r'\t');
      default:
        if (c < 0x20 || c == 0x7F) {
          b.write('\\u${c.toRadixString(16).padLeft(4, '0')}');
        } else {
          b.writeCharCode(c);
        }
    }
  }
  b.write('"');
  return '$b';
}
