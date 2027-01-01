/// The document edit of a YAML file (`@WriteDiscipline(documentEdit)`): a
/// change applied to the file's own text, so the text stays as it was
/// wherever the change does not reach — comments, key order, blank lines,
/// quoting, block scalars. The concepts written this way are the records
/// (quest record, roles, aspects) and the process definitions with their
/// flow facets.
///
/// The Dart side of the TypeScript API's `yamlEdit.ts`, written to the same
/// rules, so both write the same bytes (the conformance suite's record edit
/// cases hold them to it). A change is a list of [YamlDocumentEdit]s on the
/// record's JSON form; each is broken down into the smallest text changes
/// that bring the document to the new value, and after every edit the text
/// is read again and must hold exactly the new value.
library;

import 'dart:convert';

import 'package:yaml/yaml.dart';

/// One change: `set` a value (the maps on its way created), `remove` it, or
/// `append` an item to a list, at [path] (keys and list indices).
class YamlDocumentEdit {
  const YamlDocumentEdit(this.op, this.path, [this.value]);

  /// `set`, `remove` or `append`.
  final String op;

  /// The keys (strings) and indices (ints) from the root to the value.
  final List<Object> path;

  /// The value `set` writes or `append` adds.
  final Object? value;

  /// An edit at a JSON Pointer (RFC 6901); a segment of digits is an index.
  factory YamlDocumentEdit.at(String op, String pointer, [Object? value]) =>
      YamlDocumentEdit(op, pathOfPointer(pointer), value);
}

/// Why an edit could not be applied: `parse` (the text does not read),
/// `path` (it names nothing there), `check` (the result does not read back
/// as the edit's value).
class YamlDocumentEditException implements Exception {
  const YamlDocumentEditException(this.code, this.pointer, this.message);

  final String code;

  /// The JSON Pointer the refusal names.
  final String pointer;

  final String message;

  @override
  String toString() =>
      'YamlDocumentEditException($code at "$pointer": $message)';
}

/// [path] as a JSON Pointer.
String pointerOf(List<Object> path) => path
    .map((s) => '/${'$s'.replaceAll('~', '~0').replaceAll('/', '~1')}')
    .join();

/// The path a JSON Pointer names; a segment of digits is a list index.
List<Object> pathOfPointer(String pointer) {
  if (pointer.isEmpty) return const [];
  if (!pointer.startsWith('/')) {
    throw YamlDocumentEditException(
      'path',
      pointer,
      '$pointer is no JSON Pointer',
    );
  }
  return [
    for (final raw in pointer.substring(1).split('/'))
      () {
        final s = raw.replaceAll('~1', '/').replaceAll('~0', '~');
        return RegExp(r'^(0|[1-9][0-9]*)$').hasMatch(s) ? int.parse(s) : s;
      }(),
  ];
}

/// [text] with every edit of [edits] applied in order.
String editYamlDocument(String text, List<YamlDocumentEdit> edits) {
  var current = text;
  for (final edit in edits) {
    current = _applyEdit(current, edit);
  }
  return current;
}

/// [text] brought to [value] as a whole: only what differs is rewritten.
String mergeYamlDocument(String text, Object? value) =>
    editYamlDocument(text, [YamlDocumentEdit('set', const [], value)]);

// ── Plain values ─────────────────────────────────────────────────────────────

/// Deep equality of JSON values, key order ignored.
bool sameJsonValue(Object? a, Object? b) {
  if (identical(a, b) || a == b) return true;
  if (a is List || b is List) {
    if (a is! List || b is! List || a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameJsonValue(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !sameJsonValue(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is num && b is num) return a == b;
  return false;
}

/// [value] as plain JSON (maps with string keys, in their order).
Object? jsonOfValue(Object? value) =>
    value == null ? null : jsonDecode(jsonEncode(value));

Object? _valueAt(Object? root, List<Object> path) {
  var node = root;
  for (final seg in path) {
    if (node is List && seg is int) {
      node = seg < node.length ? node[seg] : null;
    } else if (node is Map && seg is String) {
      node = node[seg];
    } else {
      return null;
    }
  }
  return node;
}

Object? _editedJson(Object? root, YamlDocumentEdit edit) {
  final value = jsonOfValue(edit.value);
  final path = edit.path;
  Object? change(Object? node, int i) {
    if (i == path.length) {
      if (edit.op == 'set') return value;
      if (edit.op == 'append') {
        if (node != null && node is! List) {
          throw YamlDocumentEditException(
            'path',
            pointerOf(path),
            '${pointerOf(path)} is no list',
          );
        }
        return [...(node as List?) ?? const [], value];
      }
      throw YamlDocumentEditException(
        'path',
        pointerOf(path),
        'remove names the whole document',
      );
    }
    final seg = path[i];
    final last = i == path.length - 1;
    if (node is List) {
      if (seg is! int ||
          seg > node.length ||
          (seg == node.length && (!last || edit.op != 'set'))) {
        throw YamlDocumentEditException(
          'path',
          pointerOf(path.sublist(0, i + 1)),
          '${pointerOf(path)} names no item',
        );
      }
      if (last && edit.op == 'remove') {
        return [
          for (var j = 0; j < node.length; j++)
            if (j != seg) node[j],
        ];
      }
      final copy = [...node];
      if (seg == copy.length) {
        copy.add(change(null, i + 1));
      } else {
        copy[seg] = change(node[seg], i + 1);
      }
      return copy;
    }
    if (seg is int && node is! Map) {
      throw YamlDocumentEditException(
        'path',
        pointerOf(path.sublist(0, i + 1)),
        '${pointerOf(path)} names no item',
      );
    }
    final map = <String, Object?>{
      if (node is Map)
        for (final e in node.entries) '${e.key}': e.value,
    };
    final key = '$seg';
    if (last && edit.op == 'remove') {
      if (!map.containsKey(key)) {
        throw YamlDocumentEditException(
          'path',
          pointerOf(path),
          '${pointerOf(path)} is not there',
        );
      }
      map.remove(key);
      return map;
    }
    if (node is! Map && edit.op == 'remove') {
      throw YamlDocumentEditException(
        'path',
        pointerOf(path),
        '${pointerOf(path)} is not there',
      );
    }
    map[key] = change(map[key], i + 1);
    return map;
  }

  return change(root, 0);
}

// ── Text positions ───────────────────────────────────────────────────────────

int _lineStart(String text, int pos) =>
    pos <= 0 ? 0 : text.lastIndexOf('\n', pos - 1) + 1;

int _lineEndAfter(String text, int pos) {
  if (pos > 0 && text[pos - 1] == '\n') return pos;
  final nl = text.indexOf('\n', pos);
  return nl < 0 ? text.length : nl + 1;
}

int _columnOf(String text, int pos) => pos - _lineStart(text, pos);

bool _startsLine(String text, int pos) =>
    text.substring(_lineStart(text, pos), pos).trim().isEmpty;

bool _dashLine(String text, int pos) =>
    RegExp(r'^ *- +$').hasMatch(text.substring(_lineStart(text, pos), pos));

String _newlineOf(String text) =>
    RegExp(r'^[^\n]*\r\n').hasMatch(text) ? '\r\n' : '\n';

// ── Rendering new values in the file's own style ─────────────────────────────

class _Style {
  const _Style(this.indent, this.indentSeq, this.flowPadding, this.newline);

  final int indent;
  final bool indentSeq;
  final bool flowPadding;
  final String newline;
}

_Style _styleOf(String text) {
  final nested = RegExp(
    r'^( *)[^\s#-][^\n]*:[ \t]*\r?\n((?: *#[^\n]*\r?\n)*)( +)[^\s#-]',
    multiLine: true,
  ).firstMatch(text);
  final indent =
      nested != null && nested.group(3)!.length > nested.group(1)!.length
      ? nested.group(3)!.length - nested.group(1)!.length
      : 2;
  var padded = 0;
  var tight = 0;
  for (final m in RegExp(
    r'(?:^|:[ \t]|-[ \t])[\[{](.)',
    multiLine: true,
  ).allMatches(text)) {
    final c = m.group(1)!;
    if (c == ' ') {
      padded++;
    } else if (c != ']' && c != '}') {
      tight++;
    }
  }
  return _Style(
    indent.clamp(1, 8),
    !RegExp(r'^( *)[^\s#-][^\n]*:\r?\n\1- ', multiLine: true).hasMatch(text),
    padded >= tight,
    _newlineOf(text),
  );
}

/// The scalar styles a rendered string takes (the YAML library's node types).
enum _ScalarType { plain, single, double, literal, folded }

/// Whether a YAML 1.1 reader takes the plain scalar [text] for something
/// other than a string (a boolean `yes`, a number `0x1f`, null `~`).
bool yaml11ReadsAsNonString(String text) {
  if (text.isEmpty || text.contains('\n')) return false;
  return _yaml11Null.hasMatch(text) ||
      _yaml11Bool.hasMatch(text) ||
      _yaml11Int.hasMatch(text) ||
      _yaml11Float.hasMatch(text);
}

final _yaml11Null = RegExp(r'^(?:~|null|Null|NULL)$');
final _yaml11Bool = RegExp(
  r'^(?:y|Y|yes|Yes|YES|n|N|no|No|NO|true|True|TRUE|false|False|FALSE|on|On|ON|off|Off|OFF)$',
);
final _yaml11Int = RegExp(
  r'^(?:[-+]?0b[0-1_]+|[-+]?0[0-7_]+|[-+]?(?:0|[1-9][0-9_]*)|[-+]?0x[0-9a-fA-F_]+|[-+]?[1-9][0-9_]*(?::[0-5]?[0-9])+)$',
);
final _yaml11Float = RegExp(
  r'^(?:[-+]?(?:[0-9][0-9_]*)?\.[0-9.]*(?:[eE][-+][0-9]+)?|[-+]?[0-9][0-9_]*(?::[0-5]?[0-9])+\.[0-9_]*|[-+]?\.(?:inf|Inf|INF)|\.(?:nan|NaN|NAN))$',
);

/// The core schema's non-string plain scalars (what YAML 1.2 reads as null,
/// a boolean or a number).
final _coreNonString = RegExp(
  r'^(?:~|[Nn]ull|NULL|[Tt]rue|TRUE|[Ff]alse|FALSE|[-+]?[0-9]+|0o[0-7]+|0x[0-9a-fA-F]+|[-+]?(?:\.[0-9]+|[0-9]+(?:\.[0-9]*)?)(?:[eE][-+]?[0-9]+)?|[-+]?\.(?:inf|Inf|INF)|\.(?:nan|NaN|NAN))$',
);

final _notPlain = RegExp(
  r'''^[\n\t ,\[\]{}#&*!|>'"%@`]|^[?-]$|^[?-][ \t]|[\n:][ \t]|[ \t]\n|[\n\t ]#|[\n\t :]$''',
);

/// A node to render: a value with the scalar type and flow flag it takes.
class _Node {
  _Node(this.value, {this.children});

  final Object? value;
  _ScalarType? type;
  bool flow = false;

  /// A map's (entries) or list's (items) children, rendered nodes.
  final Object? children;
}

/// [value] as a node, keeping the style of [oldNode] where it can (a
/// scalar's quoting, a flow collection that held something).
_Node _nodeFor(Object? value, {bool flow = false, YamlNode? oldNode}) {
  final node = _build(value);
  if (node.value is String &&
      oldNode is YamlScalar &&
      oldNode.value is String) {
    final old = _typeOf(oldNode.style);
    final flowType =
        old == _ScalarType.plain ||
        old == _ScalarType.single ||
        old == _ScalarType.double;
    if (!(flowType && (node.value as String).contains('\n'))) node.type = old;
  }
  final keepsFlow =
      _isFlow(oldNode) &&
      _itemCount(oldNode!) > 0 &&
      ((oldNode is YamlMap && value is Map) ||
          (oldNode is YamlList && value is List));
  if ((flow || keepsFlow) && (value is Map || value is List)) node.flow = true;
  _quoteYaml11(node);
  return node;
}

_Node _build(Object? value) {
  if (value is Map) {
    return _Node(
      value,
      children: [
        for (final e in value.entries) MapEntry('${e.key}', _build(e.value)),
      ],
    );
  }
  if (value is List) {
    return _Node(value, children: [for (final v in value) _build(v)]);
  }
  return _Node(value);
}

void _quoteYaml11(_Node node) {
  final children = node.children;
  if (children is List<MapEntry<String, _Node>>) {
    for (final e in children) {
      _quoteYaml11(e.value);
    }
  } else if (children is List<_Node>) {
    children.forEach(_quoteYaml11);
  } else if (node.value is String &&
      (node.type == null || node.type == _ScalarType.plain) &&
      yaml11ReadsAsNonString(node.value as String)) {
    node.type = _ScalarType.double;
  }
}

_ScalarType _typeOf(ScalarStyle style) => switch (style) {
  ScalarStyle.SINGLE_QUOTED => _ScalarType.single,
  ScalarStyle.DOUBLE_QUOTED => _ScalarType.double,
  ScalarStyle.LITERAL => _ScalarType.literal,
  ScalarStyle.FOLDED => _ScalarType.folded,
  _ => _ScalarType.plain,
};

bool _isFlow(YamlNode? n) =>
    (n is YamlMap && n.style == CollectionStyle.FLOW) ||
    (n is YamlList && n.style == CollectionStyle.FLOW);

int _itemCount(YamlNode n) => n is YamlMap
    ? n.nodes.length
    : n is YamlList
    ? n.nodes.length
    : 0;

bool _isBlockScalar(YamlNode? n) =>
    n is YamlScalar &&
    (n.style == ScalarStyle.LITERAL || n.style == ScalarStyle.FOLDED);

/// The renderer: [node] as lines, the first without indentation, the
/// others relative to the node's column.
class _Renderer {
  _Renderer(this.style);

  final _Style style;

  String get _pad => ' ' * style.indent;

  List<String> node(_Node n, {bool implicitKey = false, bool inFlow = false}) {
    final children = n.children;
    if (children is List<MapEntry<String, _Node>>) {
      return n.flow || inFlow ? [_flowMap(children)] : _blockMap(children);
    }
    if (children is List<_Node>) {
      return n.flow || inFlow ? [_flowSeq(children)] : _blockSeq(children);
    }
    return _scalar(n, implicitKey: implicitKey, inFlow: inFlow);
  }

  List<String> _scalar(
    _Node n, {
    bool implicitKey = false,
    bool inFlow = false,
  }) {
    final v = n.value;
    if (v == null) return ['null'];
    if (v is bool || v is num) return ['$v'];
    return _string('$v', n.type, implicitKey: implicitKey, inFlow: inFlow);
  }

  List<String> _string(
    String value,
    _ScalarType? type, {
    bool implicitKey = false,
    bool inFlow = false,
  }) {
    switch (type) {
      case _ScalarType.single:
        if (!value.contains('\n')) return ["'${value.replaceAll("'", "''")}'"];
        return [_double(value)];
      case _ScalarType.double:
        return [_double(value)];
      case _ScalarType.literal:
      case _ScalarType.folded:
        if (implicitKey || inFlow) return [_quoted(value)];
        return _block(value, type!);
      case _ScalarType.plain:
      case null:
        return _plain(value, type, implicitKey: implicitKey, inFlow: inFlow);
    }
  }

  List<String> _plain(
    String value,
    _ScalarType? type, {
    bool implicitKey = false,
    bool inFlow = false,
  }) {
    if (value.isEmpty) return [_quoted(value)];
    if ((implicitKey && value.contains('\n')) ||
        (inFlow && RegExp(r'[\[\]{},]').hasMatch(value))) {
      return [_quoted(value)];
    }
    if (_notPlain.hasMatch(value)) {
      return implicitKey || inFlow || !value.contains('\n')
          ? [_quoted(value)]
          : _block(value, _ScalarType.literal);
    }
    if (!implicitKey &&
        !inFlow &&
        type != _ScalarType.plain &&
        value.contains('\n')) {
      return _block(value, _ScalarType.literal);
    }
    if (RegExp(
      r'^(?:---|\.\.\.)(?:[ \t\n]|$)',
      multiLine: true,
    ).hasMatch(value)) {
      return [_quoted(value)];
    }
    if (_coreNonString.hasMatch(value)) return [_quoted(value)];
    if (value.contains('\n')) {
      // A plain multi-line scalar: each line break written as a blank line.
      final lines = value.split('\n');
      return [
        lines.first,
        for (final l in lines.skip(1)) ...['', '$_pad$l'],
      ];
    }
    return [value];
  }

  /// Double quotes, unless only single quotes avoid escaping.
  String _quoted(String value) {
    final hasDouble = value.contains('"');
    final hasSingle = value.contains("'");
    if (hasDouble && !hasSingle && !value.contains('\n')) {
      return "'${value.replaceAll("'", "''")}'";
    }
    return _double(value);
  }

  String _double(String value) {
    final b = StringBuffer('"');
    for (final r in value.runes) {
      final c = String.fromCharCode(r);
      switch (c) {
        case '"':
          b.write(r'\"');
        case r'\':
          b.write(r'\\');
        case '\n':
          b.write(r'\n');
        case '\t':
          b.write(r'\t');
        case '\r':
          b.write(r'\r');
        default:
          if (r < 0x20) {
            b.write('\\x${r.toRadixString(16).padLeft(2, '0')}');
          } else {
            b.write(c);
          }
      }
    }
    b.write('"');
    return b.toString();
  }

  List<String> _block(String value, _ScalarType type) {
    final header = type == _ScalarType.folded ? '>' : '|';
    final chomp = value.endsWith('\n\n')
        ? '+'
        : value.endsWith('\n')
        ? ''
        : '-';
    final indicator = RegExp(r'^[ \n]').hasMatch(value)
        ? '${style.indent}'
        : '';
    var body = value;
    if (chomp == '') {
      body = body.substring(0, body.length - 1);
    } else if (chomp == '+') {
      body = body.substring(0, body.length - 1);
    }
    return [
      '$header$indicator$chomp',
      for (final l in body.split('\n')) l.isEmpty ? '' : '$_pad$l',
    ];
  }

  String _key(String key) => node(_nodeFor(key), implicitKey: true).first;

  List<String> _blockMap(List<MapEntry<String, _Node>> entries) {
    if (entries.isEmpty) return ['{}'];
    final out = <String>[];
    for (final e in entries) {
      out.addAll(_pairLines(_key(e.key), e.value));
    }
    return out;
  }

  /// `key: value`: the value on the key's line, a block collection below it.
  List<String> _pairLines(String keyText, _Node value) {
    final children = value.children;
    final isBlockColl =
        !value.flow &&
        ((children is List<MapEntry<String, _Node>> && children.isNotEmpty) ||
            (children is List<_Node> && children.isNotEmpty));
    final lines = node(value);
    if (isBlockColl) {
      final seq = children is List<_Node>;
      final indent = seq && !style.indentSeq ? '' : _pad;
      return ['$keyText:', for (final l in lines) l.isEmpty ? '' : '$indent$l'];
    }
    return ['$keyText: ${lines.first}', ...lines.skip(1)];
  }

  List<String> _blockSeq(List<_Node> items) {
    if (items.isEmpty) return ['[]'];
    final out = <String>[];
    for (final item in items) {
      final lines = node(item);
      // A block scalar's lines are indented from the dash (as npm `yaml`
      // writes them), a collection's from the item's content after `- `.
      final fromDash = item.children is! List;
      out.add('- ${lines.first}');
      for (final l in lines.skip(1)) {
        out.add(l.isEmpty || fromDash ? l : '  $l');
      }
    }
    return out;
  }

  String _flowMap(List<MapEntry<String, _Node>> entries) {
    if (entries.isEmpty) return '{}';
    final parts = [
      for (final e in entries)
        '${_key(e.key)}: ${node(e.value, inFlow: true).first}',
    ];
    return style.flowPadding
        ? '{ ${parts.join(', ')} }'
        : '{${parts.join(', ')}}';
  }

  String _flowSeq(List<_Node> items) {
    if (items.isEmpty) return '[]';
    final parts = [for (final i in items) node(i, inFlow: true).first];
    return style.flowPadding
        ? '[ ${parts.join(', ')} ]'
        : '[${parts.join(', ')}]';
  }
}

String _indentFollowing(List<String> lines, int column, _Style style) {
  final pad = ' ' * column;
  return [
    for (var i = 0; i < lines.length; i++)
      i == 0 || lines[i].isEmpty ? lines[i] : '$pad${lines[i]}',
  ].join(style.newline);
}

String _renderPair(
  String key,
  Object? value,
  int column,
  _Style style, {
  YamlNode? oldNode,
  String? keyText,
}) {
  final r = _Renderer(style);
  final lines = r._pairLines(
    keyText ?? r._key(key),
    _nodeFor(value, oldNode: oldNode),
  );
  return _indentFollowing(lines, column, style);
}

String _renderItem(
  Object? value,
  int column,
  _Style style, {
  bool flow = false,
}) {
  final r = _Renderer(style);
  final lines = r._blockSeq([_nodeFor(value, flow: flow)]);
  return _indentFollowing(lines, column, style);
}

String _renderValue(
  Object? value,
  int column,
  _Style style, {
  YamlNode? oldNode,
}) {
  final r = _Renderer(style);
  return _indentFollowing(
    r.node(_nodeFor(value, oldNode: oldNode)),
    column,
    style,
  );
}

// ── The edit, broken down into text changes ──────────────────────────────────

sealed class _Step {
  const _Step(this.path);
  final List<Object> path;
}

class _Replace extends _Step {
  const _Replace(super.path, this.value);
  final Object? value;
}

class _Remove extends _Step {
  const _Remove(super.path);
}

class _InsertKey extends _Step {
  const _InsertKey(super.path, this.key, this.after, this.value);
  final String key;
  final String? after;
  final Object? value;
}

class _InsertItem extends _Step {
  const _InsertItem(super.path, this.index, this.value);
  final int index;
  final Object? value;
}

String? _idOf(Object? v) =>
    v is Map && v['id'] is String ? v['id'] as String : null;

bool _samePath(List<Object> a, List<Object> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

List<_Step> _stepsBetween(Object? before, Object? after, List<Object> path) {
  if (sameJsonValue(before, after)) return const [];
  if (before is Map && after is Map && before.isNotEmpty) {
    final steps = <_Step>[];
    final wanted = [
      for (final k in after.keys)
        if (after[k] != null || after.containsKey(k)) '$k',
    ];
    for (final k in before.keys) {
      if (!wanted.contains('$k')) steps.add(_Remove([...path, '$k']));
    }
    for (var i = 0; i < wanted.length; i++) {
      final k = wanted[i];
      if (before.containsKey(k)) {
        steps.addAll(_stepsBetween(before[k], after[k], [...path, k]));
      } else {
        String? prev;
        for (var j = i - 1; j >= 0; j--) {
          if (before.containsKey(wanted[j]) ||
              steps.any(
                (s) =>
                    s is _InsertKey &&
                    s.key == wanted[j] &&
                    _samePath(s.path, path),
              )) {
            prev = wanted[j];
            break;
          }
        }
        steps.add(_InsertKey(path, k, prev, after[k]));
      }
    }
    return steps;
  }
  if (before is List && after is List && before.isNotEmpty) {
    return _listSteps(before, after, path);
  }
  return [_Replace(path, after)];
}

List<_Step> _listSteps(
  List<Object?> before,
  List<Object?> after,
  List<Object> path,
) {
  final byId =
      after.isNotEmpty &&
      after.every((v) => _idOf(v) != null) &&
      before.every((v) => _idOf(v) != null);
  if (!byId) {
    final steps = <_Step>[];
    final common = before.length < after.length ? before.length : after.length;
    for (var i = before.length - 1; i >= after.length; i--) {
      steps.add(_Remove([...path, i]));
    }
    for (var i = 0; i < common; i++) {
      steps.addAll(_stepsBetween(before[i], after[i], [...path, i]));
    }
    for (var i = common; i < after.length; i++) {
      steps.add(_InsertItem(path, i, after[i]));
    }
    return steps;
  }
  final afterIds = [for (final v in after) _idOf(v)!];
  final kept = [
    for (final v in before)
      if (afterIds.contains(_idOf(v))) _idOf(v)!,
  ];
  if (kept.join('\u0000') != afterIds.where(kept.contains).join('\u0000')) {
    return [_Replace(path, after)];
  }
  final steps = <_Step>[];
  for (var i = before.length - 1; i >= 0; i--) {
    if (!afterIds.contains(_idOf(before[i]))) steps.add(_Remove([...path, i]));
  }
  for (var i = 0; i < after.length; i++) {
    if (!kept.contains(_idOf(after[i]))) {
      steps.add(_InsertItem(path, i, after[i]));
    }
  }
  for (var i = 0; i < after.length; i++) {
    final id = _idOf(after[i]);
    final old = before.where((b) => _idOf(b) == id).firstOrNull;
    if (old != null) steps.addAll(_stepsBetween(old, after[i], [...path, i]));
  }
  return steps;
}

String _applyEdit(String text, YamlDocumentEdit edit) {
  final before = _readJson(text);
  final after = _editedJson(before, edit);
  var current = text;
  for (final step in _stepsBetween(before, after, const [])) {
    current = _applyStep(current, step);
  }
  final back = _readJson(current);
  if (!sameJsonValue(back, after)) {
    throw YamlDocumentEditException(
      'check',
      pointerOf(edit.path),
      'the edit at ${pointerOf(edit.path)} did not read back as written',
    );
  }
  return current;
}

Object? _readJson(String text) {
  try {
    return _plain(loadYamlNode(text));
  } on YamlException catch (e) {
    throw YamlDocumentEditException('parse', '', e.message.split('\n').first);
  }
}

Object? _plain(Object? node) => switch (node) {
  final YamlMap m => <String, Object?>{
    for (final e in m.nodes.entries)
      '${e.key is YamlScalar ? (e.key as YamlScalar).value : e.key}': _plain(
        e.value,
      ),
  },
  final YamlList l => [for (final v in l.nodes) _plain(v)],
  final YamlScalar s => s.value,
  _ => node,
};

YamlNode? _docNode(String text) => loadYamlNode(text);

class _Located {
  const _Located(this.node, {this.key, this.parent});

  final YamlNode? node;

  /// The key node of the pair holding [node] (null for a list item).
  final YamlNode? key;

  final YamlNode? parent;
}

String _keyString(YamlNode key) => key is YamlScalar ? '${key.value}' : '$key';

_Located _locate(YamlNode? root, List<Object> path) {
  var located = _Located(root);
  for (final seg in path) {
    final node = located.node;
    if (node is YamlMap) {
      MapEntry<dynamic, YamlNode>? hit;
      for (final e in node.nodes.entries) {
        if (_keyString(e.key as YamlNode) == '$seg') {
          hit = e;
          break;
        }
      }
      if (hit == null) {
        throw YamlDocumentEditException(
          'path',
          pointerOf(path),
          '${pointerOf(path)} is not there',
        );
      }
      located = _Located(hit.value, key: hit.key as YamlNode, parent: node);
    } else if (node is YamlList && seg is int && seg < node.nodes.length) {
      located = _Located(node.nodes[seg], parent: node);
    } else {
      throw YamlDocumentEditException(
        'path',
        pointerOf(path),
        '${pointerOf(path)} is not there',
      );
    }
  }
  return located;
}

/// A node's text range: its start and end offsets; null for an empty value
/// (a key without a value has a zero-length null scalar).
(int, int)? _rangeOf(YamlNode? n) {
  if (n == null) return null;
  return (n.span.start.offset, _endOf(n));
}

/// Where [n]'s value ends. A block collection's span runs on to the token
/// after it (into the next entry's line); its value ends with its last
/// entry, as the YAML library of the TypeScript side counts it.
int _endOf(YamlNode n) {
  if (n is YamlMap && n.style != CollectionStyle.FLOW && n.nodes.isNotEmpty) {
    final last = n.nodes.entries.last;
    return _isNullScalar(last.value)
        ? _endOf(last.key as YamlNode)
        : _endOf(last.value);
  }
  if (n is YamlList && n.style != CollectionStyle.FLOW && n.nodes.isNotEmpty) {
    return _endOf(n.nodes.last);
  }
  return n.span.end.offset;
}

Object? _jsonAt(String text, List<Object> path) =>
    _valueAt(_readJson(text), path);

String _applyStep(String text, _Step step) {
  final doc = _docNode(text);
  final style = _styleOf(text);
  return switch (step) {
    final _Replace s => _replaceAt(text, doc, style, s.path, s.value),
    final _Remove s => _removeAt(text, doc, style, s.path),
    final _InsertKey s => _insertKey(text, doc, style, s),
    final _InsertItem s => _insertItem(text, doc, style, s),
  };
}

String _onParent(
  String text,
  YamlNode? doc,
  _Style style,
  List<Object> path,
  Object? value,
) => _replaceAt(text, doc, style, path.sublist(0, path.length - 1), value);

bool _isNullScalar(YamlNode? n) =>
    n is YamlScalar && n.value == null && n.span.length == 0;

String _replaceAt(
  String text,
  YamlNode? doc,
  _Style style,
  List<Object> path,
  Object? value,
) {
  final located = _locate(doc, path);
  final node = located.node;
  final parent = located.parent;
  final key = located.key;
  if (path.isEmpty) {
    final range = _isNullScalar(node) ? null : _rangeOf(node);
    final start = range == null ? text.length : range.$1;
    final end = range == null ? text.length : _lineEndAfter(text, range.$2);
    final body = _renderValue(value, 0, style, oldNode: node);
    return text.substring(0, start) +
        body +
        style.newline +
        text.substring(end);
  }
  if (parent != null && _isFlow(parent)) {
    return _onParent(text, doc, style, path, _replacedIn(text, path, value));
  }
  final range = _isNullScalar(node) ? null : _rangeOf(node);
  if (range != null &&
      node is YamlScalar &&
      !_isBlockScalar(node) &&
      (value == null || (value is! Map && value is! List)) &&
      range.$2 > range.$1) {
    final rendered = _renderValue(
      value,
      _columnOf(text, range.$1),
      style,
      oldNode: node,
    );
    if (!rendered.contains('\n')) {
      return text.substring(0, range.$1) + rendered + text.substring(range.$2);
    }
  }
  if (key != null) {
    final keyRange = _rangeOf(key)!;
    if (!_startsLine(text, keyRange.$1) && !_dashLine(text, keyRange.$1)) {
      return _replaceAt(
        text,
        doc,
        style,
        path.sublist(0, path.length - 1),
        _replacedIn(text, path, value),
      );
    }
    final keyText = text.substring(keyRange.$1, keyRange.$2);
    final end = _lineEndAfter(text, range == null ? keyRange.$2 : range.$2);
    final body = _renderPair(
      '${path.last}',
      value,
      _columnOf(text, keyRange.$1),
      style,
      oldNode: node,
      keyText: keyText,
    );
    return text.substring(0, keyRange.$1) +
        body +
        style.newline +
        text.substring(end);
  }
  if (range == null) {
    return _replaceAt(
      text,
      doc,
      style,
      path.sublist(0, path.length - 1),
      _replacedIn(text, path, value),
    );
  }
  final end = _lineEndAfter(text, range.$2);
  final body = _renderValue(
    value,
    _columnOf(text, range.$1),
    style,
    oldNode: node,
  );
  return text.substring(0, range.$1) +
      body +
      style.newline +
      text.substring(end);
}

Object? _replacedIn(String text, List<Object> path, Object? value) {
  final parentValue = _jsonAt(text, path.sublist(0, path.length - 1));
  final last = path.last;
  if (parentValue is List) {
    return [
      for (var i = 0; i < parentValue.length; i++)
        i == last ? value : parentValue[i],
    ];
  }
  return {...(parentValue as Map? ?? const {}), '$last': value};
}

String _removeAt(String text, YamlNode? doc, _Style style, List<Object> path) {
  final located = _locate(doc, path);
  final node = located.node;
  final key = located.key;
  final parent = located.parent;
  final last = path.last;
  final parentValue = _jsonAt(text, path.sublist(0, path.length - 1));
  final Object without = parentValue is List
      ? [
          for (var i = 0; i < parentValue.length; i++)
            if (i != last) parentValue[i],
        ]
      : {
          for (final e in (parentValue as Map).entries)
            if (e.key != '$last') e.key: e.value,
        };
  if (parent == null || _isFlow(parent) || _itemCount(parent) == 1) {
    return _onParent(text, doc, style, path, without);
  }
  final startRange = _rangeOf(key ?? node);
  final endRange = _isNullScalar(node) ? _rangeOf(key) : _rangeOf(node);
  if (startRange == null || endRange == null) {
    return _onParent(text, doc, style, path, without);
  }
  var start = startRange.$1;
  if (key == null) {
    final dash = text.lastIndexOf('-', start - 1);
    if (dash < 0 || !_startsLine(text, dash)) {
      return _onParent(text, doc, style, path, without);
    }
    start = dash;
  }
  if (!_startsLine(text, start)) {
    return _onParent(text, doc, style, path, without);
  }
  final end = _lineEndAfter(
    text,
    endRange.$2 > startRange.$2 ? endRange.$2 : startRange.$2,
  );
  return text.substring(0, _lineStart(text, start)) + text.substring(end);
}

String _insertKey(String text, YamlNode? doc, _Style style, _InsertKey step) {
  final node = _locate(doc, step.path).node;
  final current = _jsonAt(text, step.path);
  if (node is! YamlMap || _isFlow(node) || node.nodes.isEmpty) {
    return _replaceAt(
      text,
      doc,
      style,
      step.path,
      _withKey(current as Map?, step.key, step.after, step.value),
    );
  }
  final keys = [for (final k in node.nodes.keys) k as YamlNode];
  final first = _rangeOf(keys.first)!;
  final column = _columnOf(text, first.$1);
  if (!_startsLine(text, first.$1) && !_dashLine(text, first.$1)) {
    return _replaceAt(
      text,
      doc,
      style,
      step.path,
      _withKey(current as Map, step.key, step.after, step.value),
    );
  }
  final body = _renderPair(step.key, step.value, column, style);
  if (step.after == null) {
    if (_dashLine(text, first.$1)) {
      return text.substring(0, first.$1) +
          body +
          style.newline +
          ' ' * column +
          text.substring(first.$1);
    }
    final at = _lineStart(text, first.$1);
    return text.substring(0, at) +
        ' ' * column +
        body +
        style.newline +
        text.substring(at);
  }
  final prevKey =
      keys.where((k) => _keyString(k) == step.after).firstOrNull ?? keys.last;
  final prevValue = node.nodes[prevKey];
  final prevEnd = _isNullScalar(prevValue) || prevValue == null
      ? _rangeOf(prevKey)!
      : _rangeOf(prevValue)!;
  var at = _lineEndAfter(text, prevEnd.$2);
  var prefix = '';
  if (at == text.length && !text.endsWith('\n')) prefix = style.newline;
  at = _backOverTrailing(text, prevEnd.$1, at);
  return text.substring(0, at) +
      prefix +
      ' ' * column +
      body +
      style.newline +
      text.substring(at);
}

int _backOverTrailing(String text, int start, int at) {
  var pos = at;
  while (pos > start) {
    final ls = _lineStart(text, pos - 1);
    if (text.substring(ls, pos).trim().isNotEmpty) break;
    pos = ls;
  }
  return pos;
}

Map<String, Object?> _withKey(
  Map<Object?, Object?>? current,
  String key,
  String? after,
  Object? value,
) {
  final entries = [
    for (final e in (current ?? const {}).entries)
      MapEntry('${e.key}', e.value),
  ];
  var at = 0;
  if (after != null) {
    final i = entries.indexWhere((e) => e.key == after);
    at = i < 0 ? entries.length : i + 1;
  }
  entries.insert(at, MapEntry(key, value));
  return Map.fromEntries(entries);
}

String _insertItem(String text, YamlNode? doc, _Style style, _InsertItem step) {
  final node = _locate(doc, step.path).node;
  final current = (_jsonAt(text, step.path) as List?) ?? const [];
  final inserted = [
    ...current.sublist(0, step.index),
    step.value,
    ...current.sublist(step.index),
  ];
  if (node is! YamlList || _isFlow(node) || node.nodes.isEmpty) {
    return _replaceAt(text, doc, style, step.path, inserted);
  }
  final firstRange = _rangeOf(node.nodes.first);
  final firstDash = firstRange == null
      ? -1
      : text.lastIndexOf('-', firstRange.$1 - 1);
  if (firstDash < 0 || !_startsLine(text, firstDash)) {
    return _replaceAt(text, doc, style, step.path, inserted);
  }
  final column = _columnOf(text, firstDash);
  final flowItems = node.nodes.every(
    (n) =>
        _isFlow(n) && (n is YamlMap ? step.value is Map : step.value is List),
  );
  final body = _renderItem(step.value, column, style, flow: flowItems);
  if (step.index < node.nodes.length) {
    final range = _rangeOf(node.nodes[step.index])!;
    final dash = text.lastIndexOf('-', range.$1 - 1);
    final at = _lineStart(text, dash);
    return text.substring(0, at) +
        ' ' * column +
        body +
        style.newline +
        text.substring(at);
  }
  final lastRange = _rangeOf(node.nodes.last)!;
  var at = _lineEndAfter(text, lastRange.$2);
  final prefix = at == text.length && !text.endsWith('\n') ? style.newline : '';
  at = _backOverTrailing(text, lastRange.$1, at);
  return text.substring(0, at) +
      prefix +
      ' ' * column +
      body +
      style.newline +
      text.substring(at);
}

/// [value] as a YAML document, written as the TypeScript side's `yaml`
/// library writes it (`lineWidth: 0`, multi-line strings as literal blocks):
/// [indent] spaces per level, a list under its key indented when
/// [indentSeq]; one trailing newline.
String renderYamlDocument(
  Object? value, {
  int indent = 2,
  bool indentSeq = true,
  bool flowPadding = true,
}) {
  final style = _Style(indent, indentSeq, flowPadding, '\n');
  // A plain `stringify`: no YAML 1.1 quoting, which only the document
  // edit adds (`_nodeFor`).
  return '${_Renderer(style).node(_build(jsonOfValue(value))).join('\n')}\n';
}

/// [root] with every edit of [edits] applied, as plain JSON (the writers of
/// records that are not YAML use it).
Object? editJsonValue(Object? root, List<YamlDocumentEdit> edits) {
  var value = jsonOfValue(root);
  for (final edit in edits) {
    value = _editedJson(value, edit);
  }
  return value;
}
