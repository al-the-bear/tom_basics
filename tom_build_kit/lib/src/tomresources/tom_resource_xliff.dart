/// Texts of Tom Core's text language as XLIFF 2.0 units, and back.
///
/// A translation tool knows nothing of `${name}`, `@{key}` or `%{if …}`, so
/// every marker of a text becomes an **inline code** the tool shows as a
/// protected token the translator can move but not edit:
///
/// - a parameter or context value (`${name}`, `#{x}`, functions included)
///   and an import (`@{key}`) or script (`!{ … }`) is a `<ph/>` whose `equiv`
///   names it and whose `disp` shows the marker;
/// - `%{if …}…%{endif}` and `%{for …}…%{endfor}` are a `<pc>` around what they
///   hold (`dispStart` / `dispEnd` the two markers), and `%{elseif …}` /
///   `%{else}` a `<ph/>` inside the `<pc>` of their condition.
///
/// The markers themselves travel in the unit's `<originalData>`, which the
/// codes reference (`dataRef`, `dataRefStart`, `dataRefEnd`): a translated
/// unit becomes a text again by putting each code's marker back where the
/// translator left it ([XliffInline.toText]). Plain text between the codes is
/// what the reader sees, so a doubled prefix (`$${`) is a plain `${` there and
/// is doubled again on the way back.
///
/// [XliffValidation] holds a target to its source: every code once, none
/// added, each where its pairing allows. The format is the core of XLIFF
/// 2.0 (OASIS, `urn:oasis:names:tc:xliff:document:2.0`); [readXliff] reads
/// what translation tools write back, `<sc/>` / `<ec/>` pairs and several
/// segments included.
library;

import 'package:xml/xml.dart';

/// The XLIFF 2.0 namespace.
const String xliffNamespace = 'urn:oasis:names:tc:xliff:document:2.0';

/// Something wrong with an XLIFF file or a text: the message names the unit.
class XliffException implements Exception {
  XliffException(this.message);

  /// What is wrong.
  final String message;

  @override
  String toString() => message;
}

// --- markers ---------------------------------------------------------------

/// The kind of a marker, as it becomes a code.
enum MarkerKind {
  /// `${…}`: a parameter, a member path, a function.
  parameter,

  /// `#{…}`: a value of the resource context.
  context,

  /// `@{…}`: the text at another key.
  import,

  /// `!{ … }`: a script.
  script,

  /// `%{if …}`.
  ifStart,

  /// `%{elseif …}`.
  elseIf,

  /// `%{else}`.
  orElse,

  /// `%{endif}`.
  ifEnd,

  /// `%{for …}`.
  forStart,

  /// `%{endfor}`.
  forEnd,
}

/// A piece of a text: literal text (as the reader sees it) or a marker.
sealed class TextPiece {
  const TextPiece();
}

/// Literal text, with a doubled prefix already read as the literal it means.
class LiteralPiece extends TextPiece {
  const LiteralPiece(this.text);

  final String text;
}

/// A marker, exactly as written.
class MarkerPiece extends TextPiece {
  const MarkerPiece(this.kind, this.source);

  final MarkerKind kind;

  /// The marker as written (`${name|upper}`).
  final String source;
}

const String _prefixes = r'$#@%=!';

/// [text] split into literal text and markers, by the rules of Tom Core's
/// parser: a marker is a prefix (`$ # @ % = !`) followed by `{`, closed by the
/// `}` that balances it (quoted strings and nested braces skipped); a doubled
/// prefix (`$${`) is the literal. Throws an [XliffException] for a marker that
/// is not closed or a `%{…}` that is no directive.
List<TextPiece> splitMarkers(String text) {
  final pieces = <TextPiece>[];
  final literal = StringBuffer();
  void flush() {
    if (literal.isEmpty) return;
    pieces.add(LiteralPiece(literal.toString()));
    literal.clear();
  }

  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (_prefixes.contains(c)) {
      if (i + 2 < text.length && text[i + 1] == c && text[i + 2] == '{') {
        literal
          ..write(c)
          ..write('{');
        i += 3;
        continue;
      }
      if (i + 1 < text.length && text[i + 1] == '{') {
        final end = _closing(text, i + 2, i);
        flush();
        final source = text.substring(i, end + 1);
        pieces.add(MarkerPiece(_kindOf(c, source), source));
        i = end + 1;
        continue;
      }
    }
    literal.write(c);
    i++;
  }
  flush();
  return pieces;
}

int _closing(String s, int from, int markerStart) {
  var depth = 0;
  for (var j = from; j < s.length; j++) {
    final c = s[j];
    if (c == "'" || c == '"') {
      j = _endOfQuote(s, j, markerStart);
    } else if (c == '{') {
      depth++;
    } else if (c == '}') {
      if (depth == 0) return j;
      depth--;
    }
  }
  throw XliffException(
    'the marker at offset $markerStart is not closed: '
    '${s.substring(markerStart)}',
  );
}

int _endOfQuote(String s, int open, int markerStart) {
  final quote = s[open];
  for (var j = open + 1; j < s.length; j++) {
    if (s[j] == r'\') {
      j++;
    } else if (s[j] == quote) {
      return j;
    }
  }
  throw XliffException(
    'a quoted text in the marker at offset $markerStart is not closed',
  );
}

MarkerKind _kindOf(String prefix, String source) {
  switch (prefix) {
    case r'$':
      return MarkerKind.parameter;
    case '#':
      return MarkerKind.context;
    case '@':
      return MarkerKind.import;
    case '!':
      return MarkerKind.script;
    case '=':
      throw XliffException(
        'the marker $source is reserved for the expression language',
      );
  }
  final body = source.substring(2, source.length - 1).trim();
  final word = RegExp(r'^[a-z]+').stringMatch(body) ?? '';
  return switch (word) {
    'if' => MarkerKind.ifStart,
    'elseif' => MarkerKind.elseIf,
    'else' => MarkerKind.orElse,
    'endif' => MarkerKind.ifEnd,
    'for' => MarkerKind.forStart,
    'endfor' => MarkerKind.forEnd,
    _ => throw XliffException('$source is no directive (%{if}, %{for}, …)'),
  };
}

/// [text] with every marker opening escaped (its prefix doubled), so that it
/// reads as exactly [text]: what a translator wrote between the codes.
String escapeLiteral(String text) =>
    text.replaceAllMapped(RegExp(r'[$#@%=!]\{'), (m) => '${m[0]![0]}${m[0]}');

// --- codes and inline content ----------------------------------------------

/// What a code stands for, as `subType` writes it (`tom:<name>`).
String _subTypeOf(MarkerKind kind) => switch (kind) {
  MarkerKind.parameter => 'tom:parameter',
  MarkerKind.context => 'tom:context',
  MarkerKind.import => 'tom:import',
  MarkerKind.script => 'tom:script',
  MarkerKind.ifStart || MarkerKind.ifEnd => 'tom:if',
  MarkerKind.elseIf => 'tom:elseif',
  MarkerKind.orElse => 'tom:else',
  MarkerKind.forStart || MarkerKind.forEnd => 'tom:for',
};

/// One inline code of a unit's source: a standalone code (`<ph/>`) or a
/// paired one (`<pc>`), with the markers it stands for.
class XliffCode {
  XliffCode({
    required this.id,
    required this.paired,
    required this.start,
    this.end,
    this.subType,
    this.equiv,
    this.parent,
  });

  /// The code's id, unique in its unit.
  final String id;

  /// Whether it is a `<pc>` (a block) rather than a `<ph/>`.
  final bool paired;

  /// The marker (a `<ph/>`), or the block's opening marker.
  final String start;

  /// The block's closing marker; null for a `<ph/>`.
  final String? end;

  /// `tom:parameter`, `tom:if`, … ; null when the file did not say.
  final String? subType;

  /// The text the code stands for, to a tool (a parameter's name).
  final String? equiv;

  /// The id of the `<pc>` the code sits in, or null at the top.
  final String? parent;
}

/// The inline content of a source or target: text and codes.
sealed class XliffInline {
  const XliffInline();

  /// [content] as a text of the text language: each code's marker put back
  /// from [codes], the text between them escaped. Throws an [XliffException]
  /// for a code [codes] does not hold.
  static String toText(
    List<XliffInline> content,
    Map<String, XliffCode> codes,
  ) {
    final out = StringBuffer();
    void write(List<XliffInline> nodes) {
      for (final node in nodes) {
        switch (node) {
          case XliffText(:final text):
            out.write(escapeLiteral(text));
          case XliffPh(:final id):
            final code = codes[id];
            if (code == null) throw XliffException('no code with id "$id"');
            out.write(code.start);
          case XliffPc(:final id, :final children):
            final code = codes[id];
            if (code == null || code.end == null) {
              throw XliffException('no paired code with id "$id"');
            }
            out.write(code.start);
            write(children);
            out.write(code.end);
        }
      }
    }

    write(content);
    return out.toString();
  }

  /// [content] as a translator reads it: the text, each code as its marker.
  static String toDisplay(
    List<XliffInline> content,
    Map<String, XliffCode> codes,
  ) {
    final out = StringBuffer();
    void write(List<XliffInline> nodes) {
      for (final node in nodes) {
        switch (node) {
          case XliffText(:final text):
            out.write(text);
          case XliffPh(:final id):
            out.write(codes[id]?.start ?? '[$id]');
          case XliffPc(:final id, :final children):
            out.write(codes[id]?.start ?? '[$id');
            write(children);
            out.write(codes[id]?.end ?? ']');
        }
      }
    }

    write(content);
    return out.toString();
  }
}

/// Text.
class XliffText extends XliffInline {
  const XliffText(this.text);

  final String text;
}

/// A standalone code.
class XliffPh extends XliffInline {
  const XliffPh(this.id);

  final String id;
}

/// A paired code around [children].
class XliffPc extends XliffInline {
  const XliffPc(this.id, this.children);

  final String id;
  final List<XliffInline> children;
}

/// A text of the text language as inline content and its codes.
class XliffContent {
  XliffContent(this.content, this.codes);

  /// The inline content.
  final List<XliffInline> content;

  /// The codes, by id, in the order they appear.
  final Map<String, XliffCode> codes;

  /// [text] as inline content: every marker a code, numbered from 1 in the
  /// order the markers appear. Throws an [XliffException] for a text whose
  /// markers do not nest (a block not closed, a closing marker without its
  /// opening, an `%{else}` outside a condition).
  factory XliffContent.ofText(String text) {
    final codes = <String, XliffCode>{};
    final root = <XliffInline>[];
    // Each open block: its content, its opening marker, its kind, its id.
    final stack = <({List<XliffInline> nodes, MarkerPiece open, String id})>[];
    List<XliffInline> current() => stack.isEmpty ? root : stack.last.nodes;
    String? parent() => stack.isEmpty ? null : stack.last.id;
    var next = 1;
    for (final piece in splitMarkers(text)) {
      switch (piece) {
        case LiteralPiece(:final text):
          current().add(XliffText(text));
        case MarkerPiece(:final kind, :final source):
          switch (kind) {
            case MarkerKind.ifStart || MarkerKind.forStart:
              stack.add((nodes: <XliffInline>[], open: piece, id: '${next++}'));
            case MarkerKind.ifEnd || MarkerKind.forEnd:
              final opening = kind == MarkerKind.ifEnd
                  ? MarkerKind.ifStart
                  : MarkerKind.forStart;
              if (stack.isEmpty || stack.last.open.kind != opening) {
                throw XliffException('$source closes no open block');
              }
              final block = stack.removeLast();
              codes[block.id] = XliffCode(
                id: block.id,
                paired: true,
                start: block.open.source,
                end: source,
                subType: _subTypeOf(kind),
                equiv: '',
                parent: parent(),
              );
              current().add(XliffPc(block.id, block.nodes));
            case MarkerKind.elseIf || MarkerKind.orElse:
              if (stack.isEmpty || stack.last.open.kind != MarkerKind.ifStart) {
                throw XliffException('$source stands outside a %{if}');
              }
              final id = '${next++}';
              codes[id] = _standalone(id, piece, parent());
              current().add(XliffPh(id));
            default:
              final id = '${next++}';
              codes[id] = _standalone(id, piece, parent());
              current().add(XliffPh(id));
          }
      }
    }
    if (stack.isNotEmpty) {
      throw XliffException('${stack.last.open.source} is not closed');
    }
    // The ids in the order the codes open, so a unit reads 1, 2, 3.
    final ordered = {
      for (final id
          in (codes.keys.toList()
            ..sort((a, b) => int.parse(a).compareTo(int.parse(b)))))
        id: codes[id]!,
    };
    return XliffContent(root, ordered);
  }

  static XliffCode _standalone(String id, MarkerPiece piece, String? parent) =>
      XliffCode(
        id: id,
        paired: false,
        start: piece.source,
        subType: _subTypeOf(piece.kind),
        equiv: _equivOf(piece),
        parent: parent,
      );

  /// The name a code stands for: a parameter's or context value's name (the
  /// first segment of its path), a function's, an import's first key.
  static String _equivOf(MarkerPiece piece) {
    final body = piece.source.substring(2, piece.source.length - 1).trim();
    switch (piece.kind) {
      case MarkerKind.parameter || MarkerKind.context:
        return RegExp(r'^[A-Za-z_][A-Za-z0-9_]*').stringMatch(body) ?? body;
      case MarkerKind.import:
        return body.split(',').first.trim();
      case MarkerKind.script:
        return 'script';
      default:
        return '';
    }
  }
}

/// Why a target does not fit its source: a code missing or added, a code
/// of the wrong kind, or one moved out of the block it belongs to.
class XliffValidation {
  XliffValidation._();

  /// The problems of [target] against [codes] (the source's), empty when it
  /// fits: every code exactly once, a `<ph/>` as a `<ph/>` and a `<pc>` as a
  /// `<pc>`, and each inside the same block as in the source.
  static List<String> problems(
    List<XliffInline> target,
    Map<String, XliffCode> codes,
  ) {
    final problems = <String>[];
    final seen = <String>{};
    void walk(List<XliffInline> nodes, String? parent) {
      for (final node in nodes) {
        final (
          String id,
          bool paired,
          List<XliffInline>? children,
        ) = switch (node) {
          XliffText() => ('', false, null),
          XliffPh(:final id) => (id, false, null),
          XliffPc(:final id, :final children) => (id, true, children),
        };
        if (node is XliffText) continue;
        final code = codes[id];
        if (code == null) {
          problems.add('the code $id is not in the source (added)');
        } else {
          if (!seen.add(id)) {
            problems.add('the code $id (${code.start}) is there twice');
          }
          if (code.paired != paired) {
            problems.add(
              'the code $id (${code.start}) must be a '
              '${code.paired ? 'paired code around its block' : 'standalone code'}',
            );
          }
          if (code.parent != parent) {
            final where = code.parent == null
                ? 'outside every block'
                : 'inside the block of ${codes[code.parent]?.start}';
            problems.add(
              'the code $id (${code.start}) belongs $where: the pairing is '
              'broken',
            );
          }
        }
        if (children != null) walk(children, id);
      }
    }

    walk(target, null);
    for (final code in codes.values) {
      if (!seen.contains(code.id)) {
        problems.add('the code ${code.id} (${code.start}) is missing');
      }
    }
    return problems;
  }
}

// --- the document ------------------------------------------------------------

/// A note of a unit.
class XliffNote {
  const XliffNote(this.category, this.text);

  /// `tom:suffix`, `tom:parameters`, … ; null for a note without one.
  final String? category;

  final String text;
}

/// One unit: one text to translate.
class XliffUnit {
  XliffUnit({
    required this.id,
    this.name,
    this.notes = const [],
    required this.source,
    required this.codes,
    this.target,
    this.state,
  });

  /// The unit's id (an XML name token).
  final String id;

  /// The resource key, when it is not the id.
  final String? name;

  final List<XliffNote> notes;

  /// The source's inline content.
  final List<XliffInline> source;

  /// The source's codes by id, with their markers.
  final Map<String, XliffCode> codes;

  /// The target's inline content, or null when the unit has none.
  final List<XliffInline>? target;

  /// The segment's state (`initial`, `translated`, `reviewed`, `final`).
  final String? state;

  /// The key the unit stands for.
  String get key => name ?? id;

  /// Whether the target holds anything.
  bool get hasTarget =>
      target != null &&
      target!.any((node) => node is! XliffText || node.text.isNotEmpty);
}

/// An XLIFF 2.0 document with one `<file>`.
class XliffDocument {
  XliffDocument({
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.fileId,
    this.original,
    required this.units,
  });

  /// `srcLang` (BCP 47: `en`, `pt-BR`).
  final String sourceLanguage;

  /// `trgLang`.
  final String targetLanguage;

  /// The `<file>`'s id: the package.
  final String fileId;

  /// The `<file>`'s `original`: the reference file it was made from.
  final String? original;

  final List<XliffUnit> units;
}

// --- writing -----------------------------------------------------------------

/// [document] as XLIFF 2.0.
String writeXliff(XliffDocument document) {
  final out = StringBuffer()
    ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
    ..writeln(
      '<xliff xmlns="$xliffNamespace" version="2.0" '
      'srcLang="${_attr(document.sourceLanguage)}" '
      'trgLang="${_attr(document.targetLanguage)}">',
    )
    ..write('  <file id="${_attr(document.fileId)}"');
  if (document.original != null) {
    out.write(' original="${_attr(document.original!)}"');
  }
  out.writeln('>');
  for (final unit in document.units) {
    out.write('    <unit id="${_attr(unit.id)}"');
    if (unit.name != null) out.write(' name="${_attr(unit.name!)}"');
    // One segment per text: a tool must not split a sentence the text
    // language holds together.
    out.writeln(' canResegment="no">');
    if (unit.notes.isNotEmpty) {
      out.writeln('      <notes>');
      for (final note in unit.notes) {
        out.write('        <note');
        if (note.category != null) {
          out.write(' category="${_attr(note.category!)}"');
        }
        out.writeln('>${_text(note.text)}</note>');
      }
      out.writeln('      </notes>');
    }
    if (unit.codes.isNotEmpty) {
      out.writeln('      <originalData>');
      for (final code in unit.codes.values) {
        out.writeln(
          '        <data id="${_dataStart(code)}">${_text(code.start)}</data>',
        );
        if (code.paired) {
          out.writeln(
            '        <data id="${_dataEnd(code)}">${_text(code.end!)}</data>',
          );
        }
      }
      out.writeln('      </originalData>');
    }
    out.write('      <segment');
    if (unit.state != null) out.write(' state="${_attr(unit.state!)}"');
    out.writeln('>');
    out.writeln(
      '        <source xml:space="preserve">'
      '${_inline(unit.source, unit.codes)}</source>',
    );
    if (unit.target != null) {
      out.writeln(
        '        <target xml:space="preserve">'
        '${_inline(unit.target!, unit.codes)}</target>',
      );
    }
    out
      ..writeln('      </segment>')
      ..writeln('    </unit>');
  }
  out
    ..writeln('  </file>')
    ..writeln('</xliff>');
  return out.toString();
}

String _dataStart(XliffCode code) => 'd${code.id}';

String _dataEnd(XliffCode code) => 'd${code.id}e';

String _inline(List<XliffInline> nodes, Map<String, XliffCode> codes) {
  final out = StringBuffer();
  for (final node in nodes) {
    switch (node) {
      case XliffText(:final text):
        out.write(_text(text));
      case XliffPh(:final id):
        final code = codes[id];
        if (code == null) {
          // A code the source does not have: written as found, for the
          // import to refuse.
          out.write('<ph id="${_attr(id)}"/>');
          continue;
        }
        out.write(
          '<ph id="${_attr(id)}" canCopy="no" canDelete="no" '
          'dataRef="${_dataStart(code)}" '
          'equiv="${_attr(code.equiv ?? '')}" '
          'disp="${_attr(code.start)}" '
          'type="other" subType="${_attr(code.subType ?? 'tom:parameter')}"/>',
        );
      case XliffPc(:final id, :final children):
        final code = codes[id];
        if (code == null || !code.paired) {
          out.write('<pc id="${_attr(id)}">${_inline(children, codes)}</pc>');
          continue;
        }
        out.write(
          '<pc id="${_attr(id)}" canCopy="no" canDelete="no" '
          'canOverlap="no" '
          'dataRefStart="${_dataStart(code)}" '
          'dataRefEnd="${_dataEnd(code)}" '
          'dispStart="${_attr(code.start)}" '
          'dispEnd="${_attr(code.end!)}" '
          'equivStart="" equivEnd="" '
          'type="other" subType="${_attr(code.subType ?? 'tom:if')}">'
          '${_inline(children, codes)}</pc>',
        );
    }
  }
  return out.toString();
}

String _text(String text) => text
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

String _attr(String text) => _text(text)
    .replaceAll('"', '&quot;')
    .replaceAll('\n', '&#10;')
    .replaceAll('\r', '&#13;')
    .replaceAll('\t', '&#9;');

// --- reading -----------------------------------------------------------------

/// Reads an XLIFF 2.0 document with one `<file>`. Throws an
/// [XliffException] for a document that is not XLIFF 2 or whose inline
/// content is malformed, naming the unit.
XliffDocument readXliff(String xml) {
  final XmlDocument document;
  try {
    document = XmlDocument.parse(xml);
  } on XmlException catch (e) {
    throw XliffException('not XML: ${e.message}');
  }
  final root = document.rootElement;
  if (root.localName != 'xliff') {
    throw XliffException(
      'the root element is <${root.localName}>, not <xliff>',
    );
  }
  final version = root.getAttribute('version') ?? '';
  if (!version.startsWith('2.')) {
    throw XliffException(
      'XLIFF $version: only XLIFF 2 is read (version="2.0")',
    );
  }
  final source = root.getAttribute('srcLang');
  final target = root.getAttribute('trgLang');
  if (source == null || target == null) {
    throw XliffException('<xliff> needs srcLang and trgLang');
  }
  final files = _children(root, 'file');
  if (files.length != 1) {
    throw XliffException(
      'one <file> is read, the document has ${files.length}',
    );
  }
  final file = files.single;
  final units = <XliffUnit>[];
  void collect(XmlElement parent) {
    for (final child in parent.childElements) {
      if (child.localName == 'unit') units.add(_readUnit(child));
      if (child.localName == 'group') collect(child);
    }
  }

  collect(file);
  return XliffDocument(
    sourceLanguage: source,
    targetLanguage: target,
    fileId: file.getAttribute('id') ?? '',
    original: file.getAttribute('original'),
    units: units,
  );
}

List<XmlElement> _children(XmlElement element, String name) => [
  for (final child in element.childElements)
    if (child.localName == name) child,
];

XliffUnit _readUnit(XmlElement unit) {
  final id = unit.getAttribute('id');
  if (id == null) throw XliffException('a <unit> has no id');
  final name = unit.getAttribute('name');
  final where = 'unit "${name ?? id}"';
  final notes = <XliffNote>[
    for (final holder in _children(unit, 'notes'))
      for (final note in _children(holder, 'note'))
        XliffNote(note.getAttribute('category'), note.innerText),
  ];
  final data = <String, String>{
    for (final holder in _children(unit, 'originalData'))
      for (final entry in _children(holder, 'data'))
        if (entry.getAttribute('id') != null)
          entry.getAttribute('id')!: entry.innerText,
  };
  final sources = <XliffInline>[];
  final targets = <XliffInline>[];
  var hasTarget = false;
  String? state;
  final codes = <String, XliffCode>{};
  for (final part in unit.childElements) {
    if (part.localName != 'segment' && part.localName != 'ignorable') continue;
    state ??= part.getAttribute('state');
    final sourceElement = _children(part, 'source');
    if (sourceElement.isEmpty) {
      throw XliffException('$where: a <${part.localName}> has no <source>');
    }
    sources.addAll(
      _readInline(sourceElement.single, where, data: data, codes: codes),
    );
    final targetElement = _children(part, 'target');
    if (targetElement.isNotEmpty) {
      hasTarget = true;
      targets.addAll(_readInline(targetElement.single, where));
    }
  }
  return XliffUnit(
    id: id,
    name: name,
    notes: notes,
    source: _merged(sources),
    codes: codes,
    target: hasTarget ? _merged(targets) : null,
    state: state,
  );
}

/// The inline content of [element]. With [codes], the codes found are
/// recorded there (a source), their markers read from [data] (the unit's
/// original data) or else from `disp`. An `<sc/>` / `<ec/>` pair is read as
/// the paired code it is; it must close inside the element it opens in.
List<XliffInline> _readInline(
  XmlElement element,
  String where, {
  Map<String, String>? data,
  Map<String, XliffCode>? codes,
}) {
  String marker(XmlElement code, String dataAttribute, String dispAttribute) {
    final ref = code.getAttribute(dataAttribute);
    final fromData = ref == null ? null : data?[ref];
    final marker = fromData ?? code.getAttribute(dispAttribute);
    if (marker == null) {
      throw XliffException(
        '$where: the code ${code.getAttribute('id')} carries no marker '
        '($dataAttribute or $dispAttribute)',
      );
    }
    return marker;
  }

  void record(XliffCode code) {
    if (codes == null) return;
    if (codes.containsKey(code.id)) {
      throw XliffException('$where: the source has two codes "${code.id}"');
    }
    codes[code.id] = code;
  }

  List<XliffInline> read(XmlElement parent, String? enclosing) {
    final root = <XliffInline>[];
    // The open <sc/> codes of this element: id, start, the content they
    // interrupt and the content they hold.
    final open =
        <
          ({
            String id,
            XmlElement start,
            List<XliffInline> outer,
            List<XliffInline> inner,
          })
        >[];
    List<XliffInline> current() => open.isEmpty ? root : open.last.inner;
    String? parentId() => open.isEmpty ? enclosing : open.last.id;
    for (final node in parent.children) {
      if (node is XmlText || node is XmlCDATA) {
        current().add(XliffText(node.value ?? ''));
        continue;
      }
      if (node is! XmlElement) continue;
      final id = node.getAttribute('id');
      switch (node.localName) {
        case 'ph':
          if (id == null) throw XliffException('$where: a <ph/> has no id');
          if (codes != null) {
            record(
              XliffCode(
                id: id,
                paired: false,
                start: marker(node, 'dataRef', 'disp'),
                subType: node.getAttribute('subType'),
                equiv: node.getAttribute('equiv'),
                parent: parentId(),
              ),
            );
          }
          current().add(XliffPh(id));
        case 'pc':
          if (id == null) throw XliffException('$where: a <pc> has no id');
          if (codes != null) {
            record(
              XliffCode(
                id: id,
                paired: true,
                start: marker(node, 'dataRefStart', 'dispStart'),
                end: marker(node, 'dataRefEnd', 'dispEnd'),
                subType: node.getAttribute('subType'),
                equiv: node.getAttribute('equivStart'),
                parent: parentId(),
              ),
            );
          }
          current().add(XliffPc(id, _merged(read(node, id))));
        case 'sc':
          if (id == null) throw XliffException('$where: an <sc/> has no id');
          open.add((
            id: id,
            start: node,
            outer: current(),
            inner: <XliffInline>[],
          ));
        case 'ec':
          final ref = node.getAttribute('startRef');
          if (ref == null || open.isEmpty || open.last.id != ref) {
            throw XliffException(
              '$where: an <ec/> closes '
              '${ref == null ? 'no <sc/>' : '"$ref", which is not the code open there'}'
              ': the pairing is broken',
            );
          }
          final block = open.removeLast();
          if (codes != null) {
            record(
              XliffCode(
                id: ref,
                paired: true,
                start: marker(block.start, 'dataRef', 'disp'),
                end: marker(node, 'dataRef', 'disp'),
                subType: block.start.getAttribute('subType'),
                equiv: block.start.getAttribute('equiv'),
                parent: parentId(),
              ),
            );
          }
          block.outer.add(XliffPc(ref, _merged(block.inner)));
        case 'cp':
          final hex = node.getAttribute('hex');
          final value = hex == null ? null : int.tryParse(hex, radix: 16);
          if (value == null) {
            throw XliffException('$where: a <cp/> without a valid hex');
          }
          current().add(XliffText(String.fromCharCode(value)));
        case 'mrk' || 'sm' || 'em':
          // Annotations (a term, a comment): their content is the text.
          current().addAll(read(node, parentId()));
        default:
          throw XliffException(
            '$where: <${node.localName}> is no inline element of XLIFF 2',
          );
      }
    }
    if (open.isNotEmpty) {
      throw XliffException(
        '$where: the <sc/> "${open.last.id}" is not closed in the element it '
        'opens in: the pairing is broken',
      );
    }
    return _merged(root);
  }

  return read(element, null);
}

/// [nodes] with neighbouring text joined.
List<XliffInline> _merged(List<XliffInline> nodes) {
  final out = <XliffInline>[];
  for (final node in nodes) {
    if (node is XliffText && out.isNotEmpty && out.last is XliffText) {
      out[out.length - 1] = XliffText((out.last as XliffText).text + node.text);
    } else {
      out.add(node);
    }
  }
  return out;
}
