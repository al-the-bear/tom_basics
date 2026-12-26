/// The Markdown formatter behind `buildkit :mdformat`: one layout for the
/// workspace's Markdown that the workspace's markdownlint configuration
/// accepts.
///
/// It changes layout only, never text:
///
/// - tables in the compact style (`| a | b |`, `| --- |`), alignment colons
///   kept, missing cells filled with empty ones; a table that continues a
///   list item keeps the indentation of its header row on every row;
/// - a blank line around headings, fenced code blocks and tables, and before
///   a list that follows a paragraph;
/// - `text` as the language of a fence that names none;
/// - `-` as the unordered list marker;
/// - no trailing whitespace (two spaces stay where they make a hard line
///   break), no runs of blank lines, one newline at the end.
///
/// What it leaves as it is: the contents of fenced code blocks, front matter
/// and HTML comments (DocSpecs' `<!-- docspec: ... -->` line, heading ids
/// `<!--[ID]-->`, markdownlint configuration comments), the text of every
/// line (no rewrapping, inline review marks untouched), and the review
/// notation's blockquotes: a question's options stay directly under its
/// header. One pass over the lines; the time grows linearly with the file.
library;

/// The formatted form of [source].
String formatMarkdown(String source) => _MarkdownFormatter(source).format();

final _quotePrefix = RegExp(r'^((?:[ \t]{0,3}>[ \t]?)*)');
final _fenceOpen = RegExp(r'^([ \t]*)(`{3,}|~{3,})(.*)$');
final _atxHeading = RegExp(r'^#{1,6}(?:[ \t]|$)');
final _bulletItem = RegExp(r'^([ \t]*)([*+-])([ \t]+)(.*)$');
final _orderedItem = RegExp(r'^([ \t]*\d{1,9}[.)])([ \t]+)(.*)$');
final _thematicBreak = RegExp(r'^[ \t]{0,3}([*_-])(?:[ \t]*\1){2,}[ \t]*$');
final _delimiterCell = RegExp(r'^:?-+:?$');
final _trailingSpace = RegExp(r'[ \t]+$');

class _MarkdownFormatter {
  _MarkdownFormatter(String source)
    : _lines = source.replaceAll('\r\n', '\n').split('\n');

  final List<String> _lines;
  final List<String> _out = [];

  /// Whether a list is open: its items, their continuation lines and the
  /// blank lines between them. A list continues until a line at the margin
  /// follows a blank line.
  bool _listOpen = false;

  /// The same for a list inside a blockquote: open from a quoted item until a
  /// quoted line at the quote's margin follows a blank one, or the quote
  /// ends.
  bool _quoteListOpen = false;

  String format() {
    if (_lines.isNotEmpty && _lines.last.isEmpty) _lines.removeLast();
    var i = _frontMatter();
    while (i < _lines.length) {
      i = _block(i);
    }
    while (_out.isNotEmpty && _out.last.trim().isEmpty) {
      _out.removeLast();
    }
    return _out.isEmpty ? '' : '${_out.join('\n')}\n';
  }

  /// Copies YAML front matter (`---` on the first line) as it is.
  int _frontMatter() {
    if (_lines.isEmpty || _lines.first.trimRight() != '---') return 0;
    for (var j = 1; j < _lines.length; j++) {
      final t = _lines[j].trimRight();
      if (t == '---' || t == '...') {
        _out.addAll(_lines.sublist(0, j + 1));
        return j + 1;
      }
    }
    return 0;
  }

  /// Handles the block starting at line [i]; answers the next line.
  int _block(int i) {
    final line = _lines[i];
    final prefix = _quotePrefix.firstMatch(line)![1]!;
    final body = line.substring(prefix.length);

    if (body.trim().isEmpty) {
      _blank(prefix);
      return i + 1;
    }
    final atMargin = prefix.isEmpty && !body.startsWith(RegExp(r'[ \t]'));
    if (atMargin && _lastIsBlank) _listOpen = false;
    if (prefix.isEmpty ||
        (_lastIsBlank && !body.startsWith(RegExp(r'[ \t]')))) {
      _quoteListOpen = false;
    }
    final fence = _fenceOpen.firstMatch(body);
    if (fence != null && !(fence[2]![0] == '`' && fence[3]!.contains('`'))) {
      return _fencedBlock(i, prefix, fence);
    }
    if (body.trimLeft().startsWith('<!--')) return _comment(i);
    if (_isTableStart(i, prefix)) return _table(i, prefix);
    if (prefix.isEmpty && _atxHeading.hasMatch(body)) {
      _listOpen = false;
      if (!_afterComment) _separate(prefix);
      _out.add(line.trimRight());
      _blankAfter(i, prefix);
      return i + 1;
    }
    final bullet = _thematicBreak.hasMatch(body)
        ? null
        : _bulletItem.firstMatch(body);
    final ordered = bullet == null ? _orderedItem.firstMatch(body) : null;
    if (bullet != null || (ordered != null && _canStartList(ordered))) {
      if (atMargin && !_listOpen) _separate(prefix);
      if (prefix.isEmpty) {
        _listOpen = true;
      } else {
        _quoteListOpen = true;
      }
      final text = bullet != null
          ? '$prefix${bullet[1]}-${_markerSpace(bullet[3]!)}'
                '${_trimEnd(bullet[4]!, i)}'
          : '$prefix${ordered![1]}${_markerSpace(ordered[2]!)}'
                '${_trimEnd(ordered[3]!, i)}';
      _out.add(text);
      return i + 1;
    }
    _out.add(_trimEnd(line, i));
    return i + 1;
  }

  /// A fenced code block: its contents untouched, a language added to a bare
  /// fence, a blank line around it.
  int _fencedBlock(int i, String prefix, RegExpMatch fence) {
    _separate(prefix);
    final indent = fence[1]!;
    final marker = fence[2]!;
    final info = fence[3]!.trim();
    _out.add('$prefix$indent$marker${info.isEmpty ? 'text' : info}');
    var j = i + 1;
    for (; j < _lines.length; j++) {
      final l = _lines[j];
      final p = _quotePrefix.firstMatch(l)![1]!;
      final closing = l.substring(p.length).trim();
      if (closing.length >= marker.length &&
          closing.startsWith(marker) &&
          closing.replaceAll(marker[0], '').isEmpty) {
        _out.add(l.trimRight());
        _blankAfter(j, prefix);
        return j + 1;
      }
      _out.add(l);
    }
    return j; // Unclosed: the rest of the file is code, as CommonMark reads it.
  }

  /// An HTML comment, one line or many, copied as it is.
  int _comment(int i) {
    var j = i;
    while (j < _lines.length) {
      final l = _lines[j];
      _out.add(l.trimRight());
      if (l.contains('-->')) return j + 1;
      j++;
    }
    return j;
  }

  bool _isTableStart(int i, String prefix) {
    if (i + 1 >= _lines.length || !_lines[i].contains('|')) return false;
    final next = _lines[i + 1];
    if (!next.startsWith(prefix)) return false;
    final delimiter = next.substring(prefix.length).trim();
    if (!delimiter.contains('-') || !delimiter.contains('|')) return false;
    final cells = _cells(delimiter);
    if (cells.isEmpty || !cells.every((c) => _delimiterCell.hasMatch(c))) {
      return false;
    }
    return true;
  }

  /// A table in the compact style, with a blank line around it. A table that
  /// continues a list item keeps its header row's indentation on every row:
  /// without it, it would leave the item.
  int _table(int i, String prefix) {
    _separate(prefix);
    final headerBody = _lines[i].substring(prefix.length);
    final inList = prefix.isEmpty ? _listOpen : _quoteListOpen;
    final indent = inList ? RegExp(r'^[ \t]*').firstMatch(headerBody)![0]! : '';
    final at = '$prefix$indent';
    final header = _cells(headerBody);
    final align = _cells(_lines[i + 1].substring(prefix.length).trim());
    final width = header.length > align.length ? header.length : align.length;
    _out.add(_row(at, header, width));
    _out.add(
      _row(at, [
        for (var c = 0; c < width; c++)
          _delimiter(c < align.length ? align[c] : '---'),
      ], width),
    );
    var j = i + 2;
    for (; j < _lines.length; j++) {
      final l = _lines[j];
      if (!l.startsWith(prefix)) break;
      final body = l.substring(prefix.length);
      if (body.trim().isEmpty || !body.contains('|')) break;
      _out.add(_row(at, _cells(body), width));
      if (indent.isEmpty) _listOpen = false;
    }
    if (j < _lines.length && _lines[j].trim().isNotEmpty) _blank(prefix);
    return j;
  }

  /// Whether an ordered item is one: CommonMark lets only `1.` interrupt a
  /// paragraph, so `2.` right under a paragraph line is text of it.
  bool _canStartList(RegExpMatch ordered) =>
      _listOpen ||
      _lastIsBlank ||
      int.parse(RegExp(r'\d+').firstMatch(ordered[1]!)![0]!) == 1;

  /// One space after a list marker; five or more open an indented code
  /// block in the item and stay.
  static String _markerSpace(String space) =>
      space.length >= 5 || space.contains('\t') ? space : ' ';

  static String _delimiter(String cell) {
    final left = cell.startsWith(':');
    final right = cell.length > 1 && cell.endsWith(':');
    return '${left ? ':' : ''}---${right ? ':' : ''}';
  }

  static String _row(String prefix, List<String> cells, int width) {
    final all = [...cells, for (var c = cells.length; c < width; c++) ''];
    final b = StringBuffer(prefix);
    for (final cell in all) {
      b.write(cell.isEmpty ? '| ' : '| $cell ');
    }
    b.write('|');
    return b.toString();
  }

  /// The cells of a table row: split at every unescaped `|` (GFM splits
  /// inside code spans too), the outer pipes dropped, each cell trimmed.
  static List<String> _cells(String row) {
    var text = row.trim();
    if (text.startsWith('|')) text = text.substring(1);
    if (text.endsWith('|') && !text.endsWith(r'\|')) {
      text = text.substring(0, text.length - 1);
    }
    final cells = <String>[];
    final cell = StringBuffer();
    for (var k = 0; k < text.length; k++) {
      final ch = text[k];
      if (ch == r'\' && k + 1 < text.length) {
        cell
          ..write(ch)
          ..write(text[k + 1]);
        k++;
      } else if (ch == '|') {
        cells.add(cell.toString().trim());
        cell.clear();
      } else {
        cell.write(ch);
      }
    }
    cells.add(cell.toString().trim());
    return cells;
  }

  /// Trailing whitespace dropped; two spaces kept where they make a hard
  /// line break (the next line continues the paragraph).
  String _trimEnd(String text, int i) {
    final trimmed = text.replaceFirst(_trailingSpace, '');
    if (text.endsWith('  ') &&
        !text.endsWith('   ') &&
        !text.endsWith('\t') &&
        trimmed.trim().isNotEmpty &&
        i + 1 < _lines.length &&
        _lines[i + 1].trim().isNotEmpty) {
      return '$trimmed  ';
    }
    return trimmed;
  }

  bool get _lastIsBlank => _out.isEmpty || _isBlankOutput(_out.last);

  static bool _isBlankOutput(String line) =>
      line.replaceFirst(_quotePrefix, '').trim().isEmpty;

  /// A blank line, unless the output already ends with one (no runs).
  void _blank(String prefix) {
    if (_out.isEmpty || _isBlankOutput(_out.last)) return;
    _addBlank(prefix);
  }

  /// Adds a blank line; a hard line break before it breaks nothing and goes.
  void _addBlank(String prefix) {
    if (_out.isNotEmpty) _out.last = _out.last.trimRight();
    _out.add(prefix.trimRight());
  }

  /// A blank line before a block, unless one is there or the block opens
  /// the file.
  void _separate(String prefix) {
    if (!_lastIsBlank) _addBlank(prefix);
  }

  /// A blank line after the block that ends at line [i], when text follows.
  void _blankAfter(int i, String prefix) {
    if (i + 1 < _lines.length && _lines[i + 1].trim().isNotEmpty) {
      _addBlank(prefix);
    }
  }

  /// Whether the output ends with a whole-line HTML comment (the DocSpecs
  /// declaration a heading follows directly).
  bool get _afterComment {
    if (_out.isEmpty) return false;
    final last = _out.last.trim();
    return last.startsWith('<!--') && last.endsWith('-->');
  }
}
