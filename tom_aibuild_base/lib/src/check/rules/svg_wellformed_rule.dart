/// `files.svg-wellformed`: every SVG file of a repository is well-formed
/// XML.
///
/// SVG is an XML dialect, and a conforming parser does not render a
/// document that is not well-formed partially or best-effort: it stops, and
/// the page shows a broken image where the figure was. Nothing compiles an
/// SVG asset, no test opens it, and the fault is invisible in review — a
/// `--` inside an `<!-- -->` comment, typed as a dash, is enough.
///
/// The check is total for the fault it names: well-formedness is decidable.
/// It reads what a namespace-aware XML 1.0 parser (Python's ElementTree over
/// expat, which the script used) requires:
///
/// - every character a legal XML character, the text decodable in its
///   encoding (UTF-8 by default; a byte-order mark; UTF-16; ISO-8859-1 and
///   US-ASCII when the declaration names them);
/// - an XML declaration, if any, at the very start and well-formed;
/// - one root element, with only comments, processing instructions,
///   whitespace and one document type declaration (before the root) around
///   it;
/// - tags that nest and match, names that are XML names, attributes quoted,
///   separated by whitespace, not repeated (also after namespace
///   expansion), with no `<` in a value;
/// - every prefix of an element or attribute bound by an `xmlns:` in scope
///   (`xml` is bound);
/// - `&` only as a character reference to a legal character or an entity
///   reference to one of the five predefined entities or a general entity
///   of the internal subset (an external subset is not read, so an entity
///   only it declares is undefined, as for ElementTree);
/// - no `]]>` in character data, CDATA sections closed, comments without
///   `--` and not ending in `--->`, processing instructions closed and not
///   named `xml`.
///
/// It does not validate against the SVG schema or judge what the figure
/// draws: those need judgement.
///
/// The port of tom_core's `check_figure_wellformed.py`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../rule.dart';
import '../snapshot.dart';
import 'link_rules.dart' show defaultLinkExcludes;

/// Why an XML document is not well-formed, and where (1-based).
class XmlWellFormednessError {
  const XmlWellFormednessError(this.line, this.column, this.message);

  final int line;
  final int column;
  final String message;

  /// The fault is a `--` inside a comment (the hint worth giving).
  bool get doubleHyphenInComment => message.startsWith('`--` inside');

  @override
  String toString() => '$line:$column: $message';
}

/// The first well-formedness error of the XML document [bytes], null when it
/// is well-formed.
XmlWellFormednessError? xmlWellFormednessError(List<int> bytes) {
  final String text;
  try {
    text = _decode(bytes);
  } on _DecodeError catch (e) {
    return XmlWellFormednessError(e.line, 1, e.message);
  }
  try {
    _XmlChecker(text).run();
    return null;
  } on _XmlError catch (e) {
    return e.error;
  }
}

class _DecodeError implements Exception {
  _DecodeError(this.line, this.message);
  final int line;
  final String message;
}

int _lineOfByte(List<int> bytes, int offset) {
  var line = 1;
  for (var i = 0; i < offset && i < bytes.length; i++) {
    if (bytes[i] == 0x0A) line++;
  }
  return line;
}

final _encodingDecl = RegExp(r'''^<\?xml[^>]*?\sencoding\s*=\s*["']([^"']*)''');

String _decode(List<int> bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xEF &&
      bytes[1] == 0xBB &&
      bytes[2] == 0xBF) {
    return _utf8(bytes.sublist(3), 3);
  }
  if (bytes.length >= 2 &&
      ((bytes[0] == 0xFE && bytes[1] == 0xFF) ||
          (bytes[0] == 0xFF && bytes[1] == 0xFE))) {
    final big = bytes[0] == 0xFE;
    if (bytes.length.isOdd) {
      throw _DecodeError(1, 'not valid UTF-16: an odd number of bytes');
    }
    final units = [
      for (var i = 2; i + 1 < bytes.length; i += 2)
        big ? bytes[i] << 8 | bytes[i + 1] : bytes[i + 1] << 8 | bytes[i],
    ];
    return String.fromCharCodes(units);
  }
  final head = latin1.decode(
    bytes.length > 256 ? bytes.sublist(0, 256) : bytes,
  );
  final declared = _encodingDecl.firstMatch(head)?.group(1)?.toLowerCase();
  switch (declared) {
    case null || 'utf-8' || 'utf8':
      return _utf8(bytes, 0);
    case 'iso-8859-1' || 'latin1' || 'latin-1' || 'iso8859-1':
      return latin1.decode(bytes);
    case 'us-ascii' || 'ascii':
      final bad = bytes.indexWhere((b) => b > 0x7F);
      if (bad >= 0) {
        throw _DecodeError(
          _lineOfByte(bytes, bad),
          'not valid US-ASCII, the encoding it declares',
        );
      }
      return latin1.decode(bytes);
    case 'utf-16' || 'utf16':
      throw _DecodeError(1, 'declares UTF-16 but has no byte-order mark');
    default:
      throw _DecodeError(1, 'declares the unsupported encoding "$declared"');
  }
}

String _utf8(List<int> bytes, int shift) {
  try {
    return utf8.decode(bytes);
  } on FormatException catch (e) {
    throw _DecodeError(
      _lineOfByte(bytes, e.offset ?? 0),
      'not valid UTF-8 (byte ${(e.offset ?? 0) + shift})',
    );
  }
}

class _XmlError implements Exception {
  _XmlError(this.error);
  final XmlWellFormednessError error;
}

bool _isChar(int c) =>
    c == 0x9 ||
    c == 0xA ||
    c == 0xD ||
    (c >= 0x20 && c <= 0xD7FF) ||
    (c >= 0xE000 && c <= 0xFFFD) ||
    (c >= 0x10000 && c <= 0x10FFFF);

bool _isSpace(int c) => c == 0x20 || c == 0x9 || c == 0xA || c == 0xD;

bool _isNameStart(int c) =>
    c == 0x3A ||
    (c >= 0x41 && c <= 0x5A) ||
    c == 0x5F ||
    (c >= 0x61 && c <= 0x7A) ||
    (c >= 0xC0 && c <= 0xD6) ||
    (c >= 0xD8 && c <= 0xF6) ||
    (c >= 0xF8 && c <= 0x2FF) ||
    (c >= 0x370 && c <= 0x37D) ||
    (c >= 0x37F && c <= 0x1FFF) ||
    (c >= 0x200C && c <= 0x200D) ||
    (c >= 0x2070 && c <= 0x218F) ||
    (c >= 0x2C00 && c <= 0x2FEF) ||
    (c >= 0x3001 && c <= 0xD7FF) ||
    (c >= 0xF900 && c <= 0xFDCF) ||
    (c >= 0xFDF0 && c <= 0xFFFD) ||
    (c >= 0x10000 && c <= 0xEFFFF);

bool _isNameChar(int c) =>
    _isNameStart(c) ||
    c == 0x2D ||
    c == 0x2E ||
    (c >= 0x30 && c <= 0x39) ||
    c == 0xB7 ||
    (c >= 0x300 && c <= 0x36F) ||
    (c >= 0x203F && c <= 0x2040);

const _predefined = {'lt', 'gt', 'amp', 'apos', 'quot'};

/// A one-pass well-formedness reader over the code points of a document.
class _XmlChecker {
  _XmlChecker(String text) : _c = text.runes.toList();

  final List<int> _c;
  var _i = 0;
  final _entities = <String>{};

  /// Open elements: (name, line of its start tag, its namespace bindings).
  final _open = <(String, int, Map<String, String>)>[];

  Never _fail(String message, [int? at]) {
    final end = at ?? _i;
    var line = 1;
    var column = 1;
    for (var k = 0; k < end && k < _c.length; k++) {
      final c = _c[k];
      if (c == 0xA || (c == 0xD && (k + 1 >= _c.length || _c[k + 1] != 0xA))) {
        line++;
        column = 1;
      } else if (c != 0xD) {
        column++;
      }
    }
    throw _XmlError(XmlWellFormednessError(line, column, message));
  }

  bool _at(String s) {
    if (_i + s.length > _c.length) return false;
    for (var k = 0; k < s.length; k++) {
      if (_c[_i + k] != s.codeUnitAt(k)) return false;
    }
    return true;
  }

  int _find(String s, int from) {
    outer:
    for (var k = from; k + s.length <= _c.length; k++) {
      for (var j = 0; j < s.length; j++) {
        if (_c[k + j] != s.codeUnitAt(j)) continue outer;
      }
      return k;
    }
    return -1;
  }

  bool _skipSpace() {
    final start = _i;
    while (_i < _c.length && _isSpace(_c[_i])) {
      _i++;
    }
    return _i > start;
  }

  String _name(String what) {
    final start = _i;
    if (_i >= _c.length || !_isNameStart(_c[_i])) {
      _fail('$what expected');
    }
    while (_i < _c.length && _isNameChar(_c[_i])) {
      _i++;
    }
    return String.fromCharCodes(_c.sublist(start, _i));
  }

  String _show(String s) => s.length > 40 ? '${s.substring(0, 40)}...' : s;

  void run() {
    for (var k = 0; k < _c.length; k++) {
      if (!_isChar(_c[k])) {
        _fail(
          'the character U+${_c[k].toRadixString(16).toUpperCase()} is not '
          'allowed in XML',
          k,
        );
      }
    }
    if (_at('<?xml') && _i + 5 < _c.length && _isSpace(_c[_i + 5])) {
      _declaration();
    }
    var doctype = false;
    var root = false;
    while (true) {
      _skipSpace();
      if (_i >= _c.length) break;
      if (_at('<!--')) {
        _comment();
      } else if (_at('<?')) {
        _pi();
      } else if (_at('<!DOCTYPE')) {
        if (doctype || root) {
          _fail(
            root
                ? 'a document type declaration after the root element'
                : 'a second document type declaration',
          );
        }
        doctype = true;
        _doctype();
      } else if (_at('<') &&
          _i + 1 < _c.length &&
          _isNameStart(_c[_i + 1]) &&
          !root) {
        root = true;
        _element();
      } else {
        _fail(
          root
              ? 'content after the root element'
              : 'text or markup before the root element',
        );
      }
    }
    if (!root) _fail('no root element');
  }

  static final _decl = RegExp(
    r'''^<\?xml\s+version\s*=\s*(["'])1\.[0-9]+\1'''
    r'''(?:\s+encoding\s*=\s*(["'])[A-Za-z][A-Za-z0-9._-]*\2)?'''
    r'''(?:\s+standalone\s*=\s*(["'])(yes|no)\3)?\s*\?>''',
  );

  void _declaration() {
    final end = _find('?>', _i);
    if (end < 0) _fail('the XML declaration is not closed');
    final text = String.fromCharCodes(_c.sublist(_i, end + 2));
    final m = _decl.firstMatch(text);
    if (m == null) _fail('the XML declaration is malformed');
    _i = end + 2;
  }

  void _comment() {
    final start = _i;
    _i += 4;
    final dashes = _find('--', _i);
    if (dashes < 0) _fail('the comment is not closed', start);
    if (dashes + 2 >= _c.length || _c[dashes + 2] != 0x3E) {
      _fail(
        '`--` inside a comment: XML forbids it (write an em dash, or end the '
        'comment with `-->`)',
        dashes,
      );
    }
    _i = dashes + 3;
  }

  void _pi() {
    final start = _i;
    _i += 2;
    final target = _name('a processing instruction target');
    if (target.toLowerCase() == 'xml') {
      _fail(
        'an XML declaration (or a processing instruction named `xml`) not '
        'at the very start of the document',
        start,
      );
    }
    if (!_at('?>') && !_skipSpace()) {
      _fail('white space expected after the processing instruction target');
    }
    final end = _find('?>', _i);
    if (end < 0) _fail('the processing instruction is not closed', start);
    _i = end + 2;
  }

  /// Skips a quoted literal at the cursor.
  void _literal(String what) {
    if (_i >= _c.length || (_c[_i] != 0x22 && _c[_i] != 0x27)) {
      _fail('a quoted $what expected');
    }
    final quote = _c[_i];
    final start = _i;
    _i++;
    while (_i < _c.length && _c[_i] != quote) {
      _i++;
    }
    if (_i >= _c.length) _fail('the quoted $what is not closed', start);
    _i++;
  }

  void _doctype() {
    final start = _i;
    _i += 9;
    if (!_skipSpace()) _fail('white space expected after <!DOCTYPE');
    _name('the document type name');
    _skipSpace();
    if (_at('SYSTEM')) {
      _i += 6;
      _skipSpace();
      _literal('system identifier');
    } else if (_at('PUBLIC')) {
      _i += 6;
      _skipSpace();
      _literal('public identifier');
      _skipSpace();
      _literal('system identifier');
    }
    _skipSpace();
    if (_at('[')) {
      _i++;
      _internalSubset();
      _skipSpace();
    }
    if (!_at('>')) _fail('the document type declaration is not closed', start);
    _i++;
  }

  void _internalSubset() {
    while (true) {
      _skipSpace();
      if (_i >= _c.length) _fail('the internal subset is not closed');
      if (_at(']')) {
        _i++;
        return;
      }
      if (_at('<!--')) {
        _comment();
      } else if (_at('<?')) {
        _pi();
      } else if (_at('%')) {
        _i++;
        _name('a parameter entity name');
        if (!_at(';')) _fail('`;` expected after the parameter entity name');
        _i++;
      } else if (_at('<!')) {
        final start = _i;
        final general = _at('<!ENTITY');
        _i += 2;
        _name('a markup declaration keyword');
        if (general) {
          _skipSpace();
          if (!_at('%')) {
            _entities.add(_name('an entity name'));
          }
        }
        while (_i < _c.length && !_at('>')) {
          if (_c[_i] == 0x22 || _c[_i] == 0x27) {
            _literal('literal');
          } else {
            _i++;
          }
        }
        if (_i >= _c.length) {
          _fail('the markup declaration is not closed', start);
        }
        _i++;
      } else {
        _fail('a markup declaration expected in the internal subset');
      }
    }
  }

  /// A reference at the cursor (`&`), checked and skipped.
  void _reference() {
    final start = _i;
    _i++;
    if (_at('#')) {
      _i++;
      final hex = _at('x');
      if (hex) _i++;
      final digits = _i;
      while (_i < _c.length &&
          (hex
              ? RegExp('[0-9a-fA-F]').hasMatch(String.fromCharCode(_c[_i]))
              : _c[_i] >= 0x30 && _c[_i] <= 0x39)) {
        _i++;
      }
      if (_i == digits || !_at(';')) {
        _fail('a malformed character reference', start);
      }
      final value = int.tryParse(
        String.fromCharCodes(_c.sublist(digits, _i)),
        radix: hex ? 16 : 10,
      );
      if (value == null || !_isChar(value)) {
        _fail('a character reference to a character XML does not allow', start);
      }
      _i++;
      return;
    }
    if (_i >= _c.length || !_isNameStart(_c[_i])) {
      _fail('a bare `&`: write `&amp;`', start);
    }
    final name = _name('an entity name');
    if (!_at(';')) _fail('`;` expected after the entity reference', start);
    _i++;
    if (!_predefined.contains(name) && !_entities.contains(name)) {
      _fail('the undefined entity `&$name;`', start);
    }
  }

  /// [qname]'s prefix, checked: one colon at most, not at either end.
  String? _prefix(String qname, int at) {
    final colon = qname.indexOf(':');
    if (colon < 0) return null;
    if (colon == 0 ||
        colon == qname.length - 1 ||
        qname.indexOf(':', colon + 1) >= 0) {
      _fail('`$qname` is not a well-formed qualified name', at);
    }
    return qname.substring(0, colon);
  }

  String? _resolve(String prefix) {
    if (prefix == 'xml') return 'http://www.w3.org/XML/1998/namespace';
    for (final (_, _, bindings) in _open.reversed) {
      if (bindings.containsKey(prefix)) return bindings[prefix];
    }
    return null;
  }

  /// The start tag at the cursor; true when it is an empty-element tag.
  bool _startTag(Map<String, String> bindings) {
    final start = _i;
    _i++;
    final name = _name('an element name');
    final attributes = <(String, int)>[];
    final seen = <String>{};
    while (true) {
      final spaced = _skipSpace();
      if (_i >= _c.length) {
        _fail('the start tag of <$name> is not closed', start);
      }
      if (_at('/>') || _at('>')) break;
      if (!spaced) _fail('white space expected between attributes');
      final at = _i;
      final attribute = _name('an attribute name');
      if (!seen.add(attribute)) {
        _fail('the attribute `$attribute` is repeated', at);
      }
      _skipSpace();
      if (!_at('=')) _fail('`=` expected after the attribute `$attribute`');
      _i++;
      _skipSpace();
      if (_i >= _c.length || (_c[_i] != 0x22 && _c[_i] != 0x27)) {
        _fail('the value of `$attribute` is not quoted');
      }
      final quote = _c[_i];
      _i++;
      final valueStart = _i;
      while (_i < _c.length && _c[_i] != quote) {
        if (_c[_i] == 0x3C) _fail('`<` inside the value of `$attribute`');
        if (_c[_i] == 0x26) {
          _reference();
        } else {
          _i++;
        }
      }
      if (_i >= _c.length) {
        _fail('the value of `$attribute` is not closed', valueStart - 1);
      }
      final value = String.fromCharCodes(_c.sublist(valueStart, _i));
      _i++;
      if (attribute == 'xmlns') {
        bindings[''] = value;
      } else if (attribute.startsWith('xmlns:')) {
        final prefix = attribute.substring(6);
        if (value.isEmpty) {
          _fail('the prefix `$prefix` is bound to the empty name', at);
        }
        bindings[prefix] = value;
      } else {
        attributes.add((attribute, at));
      }
    }
    final empty = _at('/>');
    _i += empty ? 2 : 1;

    _open.add((name, start, bindings));
    try {
      final elementPrefix = _prefix(name, start + 1);
      if (elementPrefix != null && _resolve(elementPrefix) == null) {
        _fail('the prefix `$elementPrefix` of <$name> is not bound', start);
      }
      final expanded = <String>{};
      for (final (attribute, at) in attributes) {
        final prefix = _prefix(attribute, at);
        if (prefix == null) continue;
        final uri = _resolve(prefix);
        if (uri == null) {
          _fail('the prefix `$prefix` of `$attribute` is not bound', at);
        }
        if (!expanded.add('$uri}${attribute.substring(prefix.length + 1)}')) {
          _fail('the attribute `$attribute` is repeated', at);
        }
      }
    } finally {
      if (empty) _open.removeLast();
    }
    return empty;
  }

  void _element() {
    if (_startTag({})) return;
    while (_open.isNotEmpty) {
      if (_i >= _c.length) {
        final (name, at, _) = _open.last;
        _fail('<$name> is never closed', at);
      }
      if (_at('</')) {
        final start = _i;
        _i += 2;
        final name = _name('an element name');
        _skipSpace();
        if (!_at('>')) _fail('the end tag </$name> is not closed', start);
        _i++;
        final (open, _, _) = _open.last;
        if (name != open) {
          _fail('the end tag </$name> does not match <${_show(open)}>', start);
        }
        _open.removeLast();
      } else if (_at('<!--')) {
        _comment();
      } else if (_at('<![CDATA[')) {
        final start = _i;
        final end = _find(']]>', _i + 9);
        if (end < 0) _fail('the CDATA section is not closed', start);
        _i = end + 3;
      } else if (_at('<?')) {
        _pi();
      } else if (_at('<')) {
        if (_i + 1 >= _c.length || !_isNameStart(_c[_i + 1])) {
          _fail('a bare `<`: write `&lt;`');
        }
        _startTag({});
      } else if (_at('&')) {
        _reference();
      } else if (_at(']]>')) {
        _fail('`]]>` in character data');
      } else {
        _i++;
      }
    }
  }
}

/// The files git tracks in the repository of [snapshot], relative to the
/// Tom root; the walked files where git cannot answer.
List<String> _trackedFiles(ScopeSnapshot snapshot) {
  final prefix = snapshot.scopePath.isEmpty ? '' : '${snapshot.scopePath}/';
  try {
    final r = Process.runSync('git', [
      'ls-files',
      '-z',
    ], workingDirectory: snapshot.absolute(snapshot.scopePath));
    if (r.exitCode == 0) {
      return [
        for (final name in '${r.stdout}'.split('\u0000'))
          if (name.isNotEmpty) '$prefix$name',
      ];
    }
  } on ProcessException {
    // No git: the walked files stand in.
  }
  return snapshot.files.where((f) => f.startsWith(prefix)).toList();
}

/// `files.svg-wellformed`.
class SvgWellformedRule extends CheckRule {
  const SvgWellformedRule();

  @override
  String get id => 'files.svg-wellformed';

  @override
  int get version => 1;

  @override
  String get title => 'Every SVG file is well-formed XML';

  @override
  String get rationale =>
      'an SVG that is not well-formed renders as nothing, and nothing else '
      'parses an asset (tom_core\'s check_figure_wellformed.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(fileGlobs: ['**.svg']);

  @override
  RuleInputs get inputs => const RuleInputs(globs: ['**.svg']);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'files',
      defaultValue: ['**.svg'],
      description:
          'Globs (relative to the repository) of the files judged as XML: '
          'its SVG figures; add other XML formats here.',
    ),
    RuleParameter(
      'exclude',
      defaultValue: defaultLinkExcludes,
      description:
          'Globs (relative to the repository) of files not judged: test '
          'fixtures.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    List<Glob> globs(String name, List<String> fallback) => [
      for (final g in (context.parameters[name] as List?) ?? fallback)
        Glob('$g', context: p.posix),
    ];
    final include = globs('files', const ['**.svg']);
    final exclude = globs('exclude', defaultLinkExcludes);
    final out = <RuleFinding>[];
    for (final file in _trackedFiles(s)) {
      final rel = file.substring(prefix.length);
      if (!include.any((g) => g.matches(rel)) ||
          exclude.any((g) => g.matches(rel))) {
        continue;
      }
      final f = File(s.absolute(file));
      if (!f.existsSync()) continue; // tracked, deleted in the working tree
      final List<int> bytes;
      try {
        bytes = f.readAsBytesSync();
      } on FileSystemException catch (e) {
        out.add(
          RuleFinding(
            '$id.unreadable',
            'the file cannot be read: ${e.message}',
            file: file,
          ),
        );
        continue;
      }
      final error = xmlWellFormednessError(bytes);
      if (error == null) continue;
      out.add(
        RuleFinding(
          '$id.malformed',
          'not well-formed XML, so it renders as nothing: ${error.message}',
          file: file,
          line: error.line,
          column: error.column,
          evidence: error.message,
        ),
      );
    }
    return out;
  }
}
