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
import 'dart:math';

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

/// [text] with every edit of [edits] applied in order; new strings longer
/// than [lineWidth] are folded as npm `yaml` folds them (0: never, the
/// document edits' width).
String editYamlDocument(
  String text,
  List<YamlDocumentEdit> edits, {
  int lineWidth = 0,
}) {
  var current = text;
  for (final edit in edits) {
    current = _applyEdit(current, edit, lineWidth);
  }
  return current;
}

/// [text] brought to [value] as a whole: only what differs is rewritten.
String mergeYamlDocument(String text, Object? value, {int lineWidth = 0}) =>
    editYamlDocument(text, [
      YamlDocumentEdit('set', const [], value),
    ], lineWidth: lineWidth);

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
  const _Style(
    this.indent,
    this.indentSeq,
    this.flowPadding,
    this.newline, [
    this.lineWidth = 0,
  ]);

  final int indent;
  final bool indentSeq;
  final bool flowPadding;
  final String newline;

  /// The width long strings are folded at (npm `yaml`'s `lineWidth`); 0
  /// never folds.
  final int lineWidth;
}

_Style _styleOf(String text, {int lineWidth = 0}) {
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
    lineWidth,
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

/// The string context of a node as npm `yaml` keeps it: the absolute
/// indentation of the node's lines ([indent]), where a scalar's first line
/// starts for the folding ([indentAtStart]: npm counts a pair's key and
/// colon, not the pair's own indentation), and whether it is a key or inside
/// a flow collection.
class _Ctx {
  const _Ctx(
    this.indent, {
    this.indentAtStart,
    this.implicitKey = false,
    this.inFlow = false,
    this.forceBlockIndent = false,
  });

  final String indent;
  final int? indentAtStart;
  final bool implicitKey;
  final bool inFlow;
  final bool forceBlockIndent;

  _Ctx copyWith({
    String? indent,
    int? indentAtStart,
    bool clearIndentAtStart = false,
    bool? implicitKey,
    bool? inFlow,
    bool? forceBlockIndent,
  }) => _Ctx(
    indent ?? this.indent,
    indentAtStart: clearIndentAtStart
        ? null
        : (indentAtStart ?? this.indentAtStart),
    implicitKey: implicitKey ?? this.implicitKey,
    inFlow: inFlow ?? this.inFlow,
    forceBlockIndent: forceBlockIndent ?? this.forceBlockIndent,
  );
}

/// The renderer: a node as npm `yaml` 2.9's `stringify` writes it, with the
/// absolute indentation in every line but the first, and long strings folded
/// at [_Style.lineWidth] (0: never).
class _Renderer {
  _Renderer(this.style);

  final _Style style;

  String get _step => ' ' * style.indent;

  String node(_Node n, _Ctx ctx) {
    final children = n.children;
    if (children is List<MapEntry<String, _Node>>) {
      return n.flow || ctx.inFlow || children.isEmpty
          ? _flowCollection(
              [for (final e in children) (key: e.key, value: e.value)],
              ctx,
              itemIndent: ctx.indent,
              start: '{',
              end: '}',
            )
          : _blockMap(children, ctx);
    }
    if (children is List<_Node>) {
      return n.flow || ctx.inFlow || children.isEmpty
          ? _flowCollection(
              [for (final c in children) (key: null, value: c)],
              ctx,
              itemIndent: '${ctx.indent}  ',
              start: '[',
              end: ']',
            )
          : _blockSeq(children, ctx);
    }
    final v = n.value;
    if (v == null) return 'null';
    if (v is bool || v is num) return '$v';
    return _stringifyString('$v', n.type, ctx);
  }

  String _key(String key, _Ctx ctx) => node(
    _nodeFor(key),
    ctx.copyWith(implicitKey: true, clearIndentAtStart: true),
  );

  String _blockMap(List<MapEntry<String, _Node>> entries, _Ctx ctx) => [
    for (final e in entries) _pair(_key(e.key, _pairCtx(ctx)), e.value, ctx),
  ].join('\n${ctx.indent}');

  _Ctx _pairCtx(_Ctx ctx) => ctx.copyWith(indent: '${ctx.indent}$_step');

  /// `key: value` (npm `stringifyPair`, block or flow) of a map whose items
  /// lie at [ctx]'s indentation; [keyText] the key as written.
  String _pair(String keyText, _Node value, _Ctx ctx) {
    final str = '$keyText:';
    final children = value.children;
    final isCollection = children is List;
    var valueCtx = _pairCtx(ctx).copyWith(
      implicitKey: false,
      indentAtStart: isCollection ? null : str.length + 1,
      clearIndentAtStart: isCollection,
    );
    if (!style.indentSeq &&
        style.indent >= 2 &&
        !ctx.inFlow &&
        children is List<_Node> &&
        !value.flow) {
      valueCtx = valueCtx.copyWith(indent: valueCtx.indent.substring(2));
    }
    final valueStr = node(value, valueCtx);
    var ws = ' ';
    if (isCollection) {
      final flow = ctx.inFlow || value.flow || children.isEmpty;
      if (valueStr.contains('\n') || !flow) ws = '\n${valueCtx.indent}';
    } else if (valueStr.isEmpty || valueStr.startsWith('\n')) {
      ws = '';
    }
    return '$str$ws$valueStr';
  }

  String _blockSeq(List<_Node> items, _Ctx ctx) {
    final itemCtx = ctx.copyWith(
      indent: '${ctx.indent}  ',
      clearIndentAtStart: true,
    );
    return [
      for (final item in items) '- ${node(item, itemCtx)}',
    ].join('\n${ctx.indent}');
  }

  /// npm `stringifyFlowCollection`: on one line, padded, unless an item
  /// holds a line break or the line would pass [_Style.lineWidth].
  String _flowCollection(
    List<({String? key, _Node value})> items,
    _Ctx ctx, {
    required String itemIndent,
    required String start,
    required String end,
  }) {
    if (items.isEmpty) return '$start$end';
    final itemCtx = ctx.copyWith(indent: '$itemIndent$_step', inFlow: true);
    var reqNewline = false;
    final lines = <String>[];
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      var str = item.key == null
          ? node(item.value, itemCtx)
          : _pair(_key(item.key!, _pairCtx(itemCtx)), item.value, itemCtx);
      reqNewline = reqNewline || str.contains('\n');
      if (i < items.length - 1) str += ',';
      lines.add(str);
    }
    if (!reqNewline) {
      final len = lines.fold<int>(2, (sum, l) => sum + l.length + 2);
      reqNewline = style.lineWidth > 0 && len > style.lineWidth;
    }
    if (reqNewline) {
      final b = StringBuffer(start);
      for (final l in lines) {
        b.write(l.isEmpty ? '\n' : '\n$_step${ctx.indent}$l');
      }
      return '$b\n${ctx.indent}$end';
    }
    final pad = style.flowPadding ? ' ' : '';
    return '$start$pad${lines.join(' ')}$pad$end';
  }

  // ── Strings (npm `stringifyString`) ─────────────────────────────────────

  String _stringifyString(String value, _ScalarType? type, _Ctx ctx) {
    var t = type;
    if (t != _ScalarType.double && _forcesDouble.hasMatch(value)) {
      t = _ScalarType.double;
    }
    switch (t ?? _ScalarType.plain) {
      case _ScalarType.literal:
      case _ScalarType.folded:
        return ctx.implicitKey || ctx.inFlow
            ? _quoted(value, ctx)
            : _blockString(value, t, ctx);
      case _ScalarType.double:
        return _doubleQuoted(value, ctx);
      case _ScalarType.single:
        return _singleQuoted(value, ctx);
      case _ScalarType.plain:
        return _plainString(value, type, ctx);
    }
  }

  _Fold _foldOptions(_Ctx ctx, {required bool block}) => _Fold(
    style.lineWidth,
    indentAtStart: block ? ctx.indent.length : ctx.indentAtStart,
  );

  String _doubleQuoted(String value, _Ctx ctx) {
    final json = jsonEncode(value);
    final indent = ctx.indent.isNotEmpty
        ? ctx.indent
        : (_documentMarker.hasMatch(value) ? '  ' : '');
    final b = StringBuffer();
    var start = 0;
    for (var i = 0; i < json.length; i++) {
      var ch = json[i];
      if (ch == ' ' &&
          i + 2 < json.length &&
          json[i + 1] == r'\' &&
          json[i + 2] == 'n') {
        // A space before a line break is escaped, not to be folded away.
        b.write('${json.substring(start, i)}\\ ');
        i += 1;
        start = i;
        ch = r'\';
      }
      if (ch != r'\' || i + 1 >= json.length) continue;
      switch (json[i + 1]) {
        case 'u':
          b.write(json.substring(start, i));
          final code = json.substring(i + 2, i + 6);
          b.write(switch (code) {
            '0000' => r'\0',
            '0007' => r'\a',
            '000b' => r'\v',
            '001b' => r'\e',
            '0085' => r'\N',
            '00a0' => r'\_',
            '2028' => r'\L',
            '2029' => r'\P',
            _ when code.startsWith('00') => '\\x${code.substring(2)}',
            _ => json.substring(i, i + 6),
          });
          i += 5;
          start = i + 1;
        case 'n':
          if (ctx.implicitKey ||
              (i + 2 < json.length && json[i + 2] == '"') ||
              json.length < _doubleQuotedMinMultiLineLength) {
            i += 1;
          } else {
            // The folding eats the first line break.
            b.write('${json.substring(start, i)}\n\n');
            while (i + 4 < json.length &&
                json[i + 2] == r'\' &&
                json[i + 3] == 'n' &&
                json[i + 4] != '"') {
              b.write('\n');
              i += 2;
            }
            b.write(indent);
            // A space after a line break is escaped, not to be folded away.
            if (i + 2 < json.length && json[i + 2] == ' ') b.write(r'\');
            i += 1;
            start = i + 1;
          }
        default:
          i += 1;
      }
    }
    final str = start > 0 ? '$b${json.substring(start)}' : json;
    if (ctx.implicitKey) return str;
    final folded = _foldFlowLines(
      str,
      indent,
      _FoldMode.quoted,
      _foldOptions(ctx, block: false),
    );
    // Where npm `yaml` departs from YAML: around whitespace next to line
    // breaks its multi-line double quotes can read back as another string.
    // Such a value keeps its escaped one-line form (folded when that still
    // reads back), so no write changes it.
    if (!folded.contains('\n') || _readsBackAs(folded, value)) return folded;
    final foldedJson = _foldFlowLines(
      json,
      indent,
      _FoldMode.quoted,
      _foldOptions(ctx, block: false),
    );
    return _readsBackAs(foldedJson, value) ? foldedJson : json;
  }

  String _singleQuoted(String value, _Ctx ctx) {
    if ((ctx.implicitKey && value.contains('\n')) ||
        RegExp(r'[ \t]\n|\n[ \t]').hasMatch(value)) {
      return _doubleQuoted(value, ctx);
    }
    final indent = ctx.indent.isNotEmpty
        ? ctx.indent
        : (_documentMarker.hasMatch(value) ? '  ' : '');
    final res =
        "'${value.replaceAll("'", "''").replaceAllMapped(RegExp(r'\n+'), (m) => '${m[0]}\n$indent')}'";
    return ctx.implicitKey
        ? res
        : _foldFlowLines(
            res,
            indent,
            _FoldMode.flow,
            _foldOptions(ctx, block: false),
          );
  }

  String _quoted(String value, _Ctx ctx) {
    final hasDouble = value.contains('"');
    final hasSingle = value.contains("'");
    return hasDouble && !hasSingle
        ? _singleQuoted(value, ctx)
        : _doubleQuoted(value, ctx);
  }

  /// npm `blockString`, with one departure: where npm writes a block that
  /// reads back as another string (a folded block whose first line starts
  /// with a space, whose fold counts from column 0 instead of the block's
  /// indentation; a whitespace-only line folded), the value is written as a
  /// literal block, as npm writes a block it cannot fold, or quoted when
  /// that does not read back either. No write changes a value.
  String _blockString(String value, _ScalarType? type, _Ctx ctx) {
    if (RegExp(r'\n[\t ]+$').hasMatch(value)) return _quoted(value, ctx);
    final indent = ctx.indent.isNotEmpty
        ? ctx.indent
        : (ctx.forceBlockIndent || _documentMarker.hasMatch(value) ? '  ' : '');
    final npm = _npmBlockString(value, type, indent, ctx);
    if (_blockReadsBackAs(npm, indent, value)) return npm;
    if (npm.startsWith('>')) {
      final literal = _npmBlockString(value, _ScalarType.literal, indent, ctx);
      if (_blockReadsBackAs(literal, indent, value)) return literal;
    }
    return _quoted(value, ctx);
  }

  String _npmBlockString(
    String value,
    _ScalarType? type,
    String indent,
    _Ctx ctx,
  ) {
    final literal = type == _ScalarType.folded
        ? false
        : type == _ScalarType.literal
        ? true
        : !_lineLengthOverLimit(value, style.lineWidth, indent.length);
    if (value.isEmpty) return literal ? '|\n' : '>\n';
    // The chomping, from the whitespace at the value's end.
    var endStart = value.length;
    while (endStart > 0) {
      final ch = value[endStart - 1];
      if (ch != '\n' && ch != '\t' && ch != ' ') break;
      endStart--;
    }
    var end = value.substring(endStart);
    final endNlPos = end.indexOf('\n');
    final String chomp;
    if (endNlPos == -1) {
      chomp = '-';
    } else if (value == end || endNlPos != end.length - 1) {
      chomp = '+';
    } else {
      chomp = '';
    }
    var body = value;
    if (end.isNotEmpty) {
      body = body.substring(0, body.length - end.length);
      if (end.endsWith('\n')) end = end.substring(0, end.length - 1);
      end = end.replaceAllMapped(_blockEndNewlines, (m) => '${m[0]}$indent');
    }
    // The indentation indicator, from the whitespace at the value's start.
    var startWithSpace = false;
    var startEnd = 0;
    var startNlPos = -1;
    for (; startEnd < body.length; startEnd++) {
      final ch = body[startEnd];
      if (ch == ' ') {
        startWithSpace = true;
      } else if (ch == '\n') {
        startNlPos = startEnd;
      } else {
        break;
      }
    }
    var start = body.substring(
      0,
      startNlPos < startEnd ? startNlPos + 1 : startEnd,
    );
    if (start.isNotEmpty) {
      body = body.substring(start.length);
      start = start.replaceAllMapped(RegExp(r'\n+'), (m) => '${m[0]}$indent');
    }
    final header =
        '${startWithSpace ? (indent.isNotEmpty ? '2' : '1') : ''}$chomp';
    if (!literal) {
      final foldedValue = body
          .replaceAllMapped(RegExp(r'\n+'), (m) => '\n${m[0]}')
          .replaceAllMapped(
            RegExp(r'(?:^|\n)([\t ].*)(?:([\n\t ]*)\n(?![\n\t ]))?'),
            (m) => '${m[1]}${m[2] ?? ''}',
          )
          .replaceAllMapped(RegExp(r'\n+'), (m) => '${m[0]}$indent');
      final options = _foldOptions(ctx, block: true);
      var literalFallback = false;
      if (type != _ScalarType.folded) {
        options.onOverflow = () => literalFallback = true;
      }
      final folded = _foldFlowLines(
        '$start$foldedValue$end',
        indent,
        _FoldMode.block,
        options,
      );
      if (!literalFallback) return '>$header\n$indent$folded';
    }
    body = body.replaceAllMapped(RegExp(r'\n+'), (m) => '${m[0]}$indent');
    return '|$header\n$indent$start$body$end';
  }

  String _plainString(String value, _ScalarType? type, _Ctx ctx) {
    if ((ctx.implicitKey && value.contains('\n')) ||
        (ctx.inFlow && RegExp(r'[\[\]{},]').hasMatch(value))) {
      return _quoted(value, ctx);
    }
    if (_notPlain.hasMatch(value)) {
      return ctx.implicitKey || ctx.inFlow || !value.contains('\n')
          ? _quoted(value, ctx)
          : _blockString(value, type, ctx);
    }
    if (!ctx.implicitKey &&
        !ctx.inFlow &&
        type != _ScalarType.plain &&
        value.contains('\n')) {
      return _blockString(value, type, ctx);
    }
    if (_documentMarker.hasMatch(value)) {
      if (ctx.indent.isEmpty) {
        return _blockString(value, type, ctx.copyWith(forceBlockIndent: true));
      } else if (ctx.implicitKey && ctx.indent == _step) {
        return _quoted(value, ctx);
      }
    }
    final str = value.replaceAllMapped(
      RegExp(r'\n+'),
      (m) => '${m[0]}\n${ctx.indent}',
    );
    // A string the core schema reads as something else is quoted.
    if (str.isEmpty || _coreNonString.hasMatch(str)) return _quoted(value, ctx);
    return ctx.implicitKey
        ? str
        : _foldFlowLines(
            str,
            ctx.indent,
            _FoldMode.flow,
            _foldOptions(ctx, block: false),
          );
  }
}

const _doubleQuotedMinMultiLineLength = 40;

/// Control characters and unpaired surrogates, which only double quotes
/// write.
final _forcesDouble = RegExp(
  r'[\x00-\x08\x0b-\x1f\x7f-\x9f]|[\uD800-\uDBFF](?![\uDC00-\uDFFF])|(?<![\uD800-\uDBFF])[\uDC00-\uDFFF]',
);

/// A line a YAML 1.1 reader takes for a document marker or directive.
final _documentMarker = RegExp(r'^(%|---|\.\.\.)', multiLine: true);

/// The line breaks inside a block scalar's trailing whitespace that get the
/// indentation after them.
final _blockEndNewlines = RegExp(r'(^|(?<!\n))\n+(?!\n|$)');

/// Whether the flow scalar [text] (its continuation lines indented) reads
/// back as [value].
bool _readsBackAs(String text, String value) {
  try {
    return loadYaml(text) == value;
  } on YamlException {
    return false;
  }
}

/// Whether the block scalar [block] (its lines after the header indented by
/// [indent]) reads back as [value] as the value of a key two columns left of
/// its lines (the header's indentation indicator counts from there).
bool _blockReadsBackAs(String block, String indent, String value) {
  // A block always ends its line in the file; keep chomping counts on it.
  final doc = indent.length >= 2
      ? '${' ' * (indent.length - 2)}x: $block\n'
      : '$block\n';
  try {
    final read = loadYaml(doc);
    return (read is YamlMap ? read['x'] : read) == value;
  } on YamlException {
    return false;
  }
}

bool _lineLengthOverLimit(String str, int lineWidth, int indentLength) {
  if (lineWidth <= 0) return false;
  final limit = lineWidth - indentLength;
  final strLen = str.length;
  if (strLen <= limit) return false;
  for (var i = 0, start = 0; i < strLen; ++i) {
    if (str[i] == '\n') {
      if (i - start > limit) return true;
      start = i + 1;
      if (strLen - start <= limit) return false;
    }
  }
  return true;
}

// ── Folding (npm `foldFlowLines`) ────────────────────────────────────────────

enum _FoldMode { flow, block, quoted }

class _Fold {
  _Fold(this.lineWidth, {this.indentAtStart});

  final int lineWidth;
  final int? indentAtStart;
  int minContentWidth = 20;
  void Function()? onOverflow;
}

/// [text] kept at up to [_Fold.lineWidth] characters a line, split only at a
/// space between two non-space characters (in [_FoldMode.quoted] also inside
/// a run of spaces, escaped); every new line starts with [indent].
String _foldFlowLines(String text, String indent, _FoldMode mode, _Fold o) {
  final lineWidth = o.lineWidth;
  if (lineWidth <= 0) return text;
  var minContentWidth = o.minContentWidth;
  if (lineWidth < minContentWidth) minContentWidth = 0;
  final endStep = max(1 + minContentWidth, 1 + lineWidth - indent.length);
  if (text.length <= endStep) return text;
  final folds = <int>[];
  final escapedFolds = <int>{};
  var end = lineWidth - indent.length;
  final indentAtStart = o.indentAtStart;
  if (indentAtStart != null) {
    if (indentAtStart > lineWidth - max(2, minContentWidth)) {
      folds.add(0);
    } else {
      end = lineWidth - indentAtStart;
    }
  }
  int? split;
  String? prev;
  var overflow = false;
  var i = -1;
  var escStart = -1;
  var escEnd = -1;
  String? at(int n) => n >= 0 && n < text.length ? text[n] : null;
  if (mode == _FoldMode.block) {
    i = _consumeMoreIndentedLines(text, i, indent.length);
    if (i != -1) end = i + endStep;
  }
  for (String? ch; (ch = at(i += 1)) != null;) {
    if (mode == _FoldMode.quoted && ch == r'\') {
      escStart = i;
      switch (at(i + 1)) {
        case 'x':
          i += 3;
        case 'u':
          i += 5;
        case 'U':
          i += 9;
        default:
          i += 1;
      }
      escEnd = i;
    }
    if (ch == '\n') {
      if (mode == _FoldMode.block) {
        i = _consumeMoreIndentedLines(text, i, indent.length);
      }
      end = i + indent.length + endStep;
      split = null;
    } else {
      if (ch == ' ' &&
          prev != null &&
          prev != ' ' &&
          prev != '\n' &&
          prev != '\t') {
        // A space between non-spaces can become a line break and indent.
        final next = at(i + 1);
        if (next != null && next != ' ' && next != '\n' && next != '\t') {
          split = i;
        }
      }
      if (i >= end) {
        if (split != null && split != 0) {
          folds.add(split);
          end = split + endStep;
          split = null;
        } else if (mode == _FoldMode.quoted) {
          // Whitespace gathered at the end may stretch past the width.
          while (prev == ' ' || prev == '\t') {
            prev = ch;
            ch = at(i += 1);
            overflow = true;
          }
          // The line-break escape, but never inside an escape before it.
          final j = i > escEnd + 1 ? i - 2 : escStart - 1;
          // Width and minimum content shorter than an escape: give up.
          if (escapedFolds.contains(j)) return text;
          folds.add(j);
          escapedFolds.add(j);
          end = j + endStep;
          split = null;
        } else {
          overflow = true;
        }
      }
    }
    prev = ch;
  }
  if (overflow) o.onOverflow?.call();
  if (folds.isEmpty) return text;
  final res = StringBuffer(text.substring(0, folds[0]));
  var out = res.toString();
  for (var k = 0; k < folds.length; ++k) {
    final fold = folds[k];
    final stop = k + 1 < folds.length && folds[k + 1] != 0
        ? folds[k + 1]
        : text.length;
    if (fold == 0) {
      out = '\n$indent${text.substring(0, stop)}';
    } else {
      if (mode == _FoldMode.quoted && escapedFolds.contains(fold)) {
        out += '${text[fold]}\\';
      }
      out += '\n$indent${text.substring(fold + 1, stop)}';
    }
  }
  return out;
}

/// From `i + 1`, the start of a line: the index of the last line break of
/// the more-indented lines there.
int _consumeMoreIndentedLines(String text, int i, int indent) {
  var end = i;
  var start = i + 1;
  String? at(int n) => n >= 0 && n < text.length ? text[n] : null;
  var ch = at(start);
  while (ch == ' ' || ch == '\t') {
    if (i < start + indent) {
      ch = at(++i);
    } else {
      do {
        ch = at(++i);
      } while (ch != null && ch != '\n');
      end = i;
      start = i + 1;
      ch = at(start);
    }
  }
  return end;
}

String _withNewline(String rendered, _Style style) =>
    style.newline == '\n' ? rendered : rendered.replaceAll('\n', style.newline);

/// `key: value` of a map whose keys lie at [column].
String _renderPair(
  String key,
  Object? value,
  int column,
  _Style style, {
  YamlNode? oldNode,
  String? keyText,
}) {
  final r = _Renderer(style);
  final ctx = _Ctx(' ' * column);
  return _withNewline(
    r._pair(
      keyText ?? r._key(key, r._pairCtx(ctx)),
      _nodeFor(value, oldNode: oldNode),
      ctx,
    ),
    style,
  );
}

/// `- value` of a list whose dashes lie at [column].
String _renderItem(
  Object? value,
  int column,
  _Style style, {
  bool flow = false,
}) {
  final r = _Renderer(style);
  return _withNewline(
    r._blockSeq([_nodeFor(value, flow: flow)], _Ctx(' ' * column)),
    style,
  );
}

/// A value whose first character lies at [column] (a list item's, or the
/// document's at 0).
String _renderValue(
  Object? value,
  int column,
  _Style style, {
  YamlNode? oldNode,
}) => _withNewline(
  _Renderer(style).node(
    _nodeFor(value, oldNode: oldNode),
    _Ctx(' ' * column, indentAtStart: column == 0 ? null : column),
  ),
  style,
);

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

String _applyEdit(String text, YamlDocumentEdit edit, int lineWidth) {
  final before = _readJson(text);
  final after = _editedJson(before, edit);
  var current = text;
  for (final step in _stepsBetween(before, after, const [])) {
    current = _applyStep(current, step, lineWidth);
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

String _applyStep(String text, _Step step, int lineWidth) {
  final doc = _docNode(text);
  final style = _styleOf(text, lineWidth: lineWidth);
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
  final kept = key != null
      ? _detachedHeadComments(
          text,
          _lineEndAfter(text, startRange.$2),
          end,
          _columnOf(text, start),
        )
      : '';
  return text.substring(
        0,
        _attachedCommentsStart(text, _lineStart(text, start)),
      ) +
      kept +
      text.substring(end);
}

/// Where the comment lines directly attached above the line at [from]
/// start: comment lines without a blank line between them and the node,
/// which go with it when it is removed. A comment separated by a blank line
/// stays, and so does a trailing comment of the node before (it is on that
/// node's line). The file's leading comment block (nothing but comments
/// above, such as the `$schema` line) describes the file and stays too.
int _attachedCommentsStart(String text, int from) {
  var start = from;
  while (start > 0) {
    final prev = _lineStart(text, start - 1);
    if (!RegExp(r'^[ \t]*#').hasMatch(text.substring(prev, start))) break;
    start = prev;
  }
  return start == 0 ? from : start;
}

/// The comment lines a removed key's block holds before its first content
/// line, as far as a blank line separates them from what follows (the last
/// blank line included): they are no comment of the entry below them, so
/// they stay where the block was, at the key's [column]; '' when there are
/// none. The lines directly above the first content line go with the block.
String _detachedHeadComments(String text, int from, int end, int column) {
  final lines = <String>[];
  var at = from;
  while (at < end) {
    final next = _lineEndAfter(text, at + 1 > end ? end : at + 1);
    final line = text.substring(at, next);
    if (!RegExp(r'^[ \t]*(#.*)?\r?\n?$').hasMatch(line)) break;
    lines.add(line);
    at = next;
  }
  var lastBlank = -1;
  for (var i = 0; i < lines.length; i++) {
    if (lines[i].trim().isEmpty) lastBlank = i;
  }
  if (lastBlank < 0) return '';
  final indent = ' ' * column;
  return [
    for (final l in lines.sublist(0, lastBlank + 1))
      (l.trim().isEmpty ? '' : '$indent${l.trim()}') +
          (l.endsWith('\r\n')
              ? '\r\n'
              : l.endsWith('\n')
              ? '\n'
              : ''),
  ].join();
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
/// library (npm `yaml` 2.9) writes it: [indent] spaces per level, a list
/// under its key indented when [indentSeq]; strings longer than [lineWidth]
/// folded (npm's `lineWidth`; the default 0 never folds, the document
/// edits' width; the extension writes its queue and panel files at 120, its
/// chat variables at 80); one trailing newline.
String renderYamlDocument(
  Object? value, {
  int indent = 2,
  bool indentSeq = true,
  bool flowPadding = true,
  int lineWidth = 0,
}) {
  final style = _Style(indent, indentSeq, flowPadding, '\n', lineWidth);
  // A plain `stringify`: no YAML 1.1 quoting, which only the document
  // edit adds (`_nodeFor`).
  return '${_Renderer(style).node(_build(jsonOfValue(value)), const _Ctx(''))}\n';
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
