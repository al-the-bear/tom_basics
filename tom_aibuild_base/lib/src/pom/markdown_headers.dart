/// The Markdown records: a quest document's header (its DocSpec line and
/// title) and a quest's short description (its title line, summary
/// paragraph, `**Repositories:**` and `**State:**` lines). Only these lines
/// are read and written; the rest of the document is its own and stays byte
/// for byte.
///
/// The Dart side of the TypeScript API's `markdownHeaders.ts`, to the same
/// rules (the conformance suite's header cases hold them to it).
library;

import 'dart:convert';

import 'yaml_document_edit.dart';

final _docspecLine = RegExp(r'^<!--\s*docspec:\s*([^/\s]+)/(\S+)\s*-->\s*$');
final _heading = RegExp(r'^#\s+(.*?)\s*$');
final _anchor = RegExp(r'^<!--\[([^\]]+)\]-->\s*');
final _fence = RegExp(r'^\s*(```|~~~)');

({List<String> lines, String nl}) _split(String text) => (
  lines: [
    for (final l in text.split('\n'))
      l.endsWith('\r') ? l.substring(0, l.length - 1) : l,
  ],
  nl: RegExp(r'^[^\n]*\r\n').hasMatch(text) ? '\r\n' : '\n',
);

int _firstHeadingAt(List<String> lines) {
  var inFence = false;
  for (var i = 0; i < lines.length; i++) {
    if (_fence.hasMatch(lines[i])) inFence = !inFence;
    if (!inFence && _heading.hasMatch(lines[i])) return i;
  }
  return -1;
}

String? _str(Object? v) => v is String ? v : null;

// ── Quest document header ────────────────────────────────────────────────────

/// The header of a quest document in the JSON form of `QuestDocumentHeader`:
/// the DocSpec line's schema id and version (when the first line is one) and
/// the first level-1 heading outside a fence, an anchor before it kept apart.
Map<String, Object?> parseDocumentHeader(String text) {
  final lines = _split(text).lines;
  final json = <String, Object?>{};
  final docspec = lines.isEmpty ? null : _docspecLine.firstMatch(lines.first);
  if (docspec != null) {
    json['docspec_id'] = docspec.group(1);
    json['docspec_version'] = docspec.group(2);
  }
  final at = _firstHeadingAt(lines);
  if (at >= 0) {
    final title = _heading.firstMatch(lines[at])!.group(1)!;
    final a = _anchor.firstMatch(title);
    if (a != null) json['title_id'] = a.group(1);
    json['title'] = a == null ? title : title.substring(a.group(0)!.length);
  }
  return json;
}

/// [text] with its header brought to the header [edits] give: only the
/// DocSpec line and the title line change.
String editDocumentHeader(String text, List<YamlDocumentEdit> edits) {
  final before = parseDocumentHeader(text);
  final after = editJsonValue(before, edits) as Map<String, Object?>;
  final split = _split(text);
  final lines = split.lines;
  final id = _str(after['docspec_id']);
  final version = _str(after['docspec_version']);
  if ((id == null) != (version == null)) {
    throw YamlDocumentEditException(
      'check',
      id == null ? '/docspec_id' : '/docspec_version',
      'a DocSpec line names both its schema id and its version',
    );
  }
  final hadDocspec = before['docspec_id'] != null;
  if (id != before['docspec_id'] || version != before['docspec_version']) {
    if (id == null) {
      lines.removeRange(0, lines.length > 1 && lines[1] == '' ? 2 : 1);
    } else if (hadDocspec) {
      lines[0] = '<!-- docspec: $id/$version -->';
    } else {
      lines.insert(0, '<!-- docspec: $id/$version -->');
    }
  }
  final title = _str(after['title']);
  final titleId = _str(after['title_id']);
  if (title != before['title'] || titleId != before['title_id']) {
    if (title == null) {
      throw const YamlDocumentEditException(
        'check',
        '/title',
        'a quest document keeps its title',
      );
    }
    final line = '# ${titleId == null ? '' : '<!--[$titleId]--> '}$title';
    final at = _firstHeadingAt(lines);
    if (at >= 0) {
      lines[at] = line;
    } else {
      final after0 = id == null ? 0 : 1;
      lines.insertAll(after0, [
        line,
        if (lines.length > after0 && lines[after0] != '') '',
      ]);
    }
  }
  return lines.join(split.nl);
}

// ── Quest short description ──────────────────────────────────────────────────

final _titleWithId = RegExp(r'^(.*?)\s+\(`([^`]+)`\)$');
final _repositoriesLine = RegExp(r'^\*\*Repositories:\*\*\s*(.*)$');
final _stateLine = RegExp(r'^\*\*State:\*\*\s*(.*)$');
final _codeSpan = RegExp(r'`([^`]+)`');

typedef _Layout = ({
  int title,
  (int, int)? summary,
  int repositories,
  int state,
});

_Layout _layoutOf(List<String> lines) {
  final title = lines.indexWhere(_heading.hasMatch);
  (int, int)? summary;
  var repositories = -1;
  var state = -1;
  for (var i = title + 1; i < lines.length; i++) {
    final line = lines[i];
    if (_repositoriesLine.hasMatch(line)) {
      if (repositories < 0) repositories = i;
    } else if (_stateLine.hasMatch(line)) {
      if (state < 0) state = i;
    } else if (line.trim().isEmpty) {
      continue;
    } else if (summary == null && repositories < 0 && state < 0) {
      var end = i;
      while (end + 1 < lines.length &&
          lines[end + 1].trim().isNotEmpty &&
          !_repositoriesLine.hasMatch(lines[end + 1]) &&
          !_stateLine.hasMatch(lines[end + 1])) {
        end++;
      }
      summary = (i, end);
      i = end;
    }
  }
  return (
    title: title,
    summary: summary,
    repositories: repositories,
    state: state,
  );
}

/// A quest's short description in the JSON form of `QuestShortDescription`:
/// the title line (a `#` heading: the name, then the quest id in backticks
/// in parentheses), the first paragraph after it, and the
/// `**Repositories:**` and `**State:**` lines.
Map<String, Object?> parseShortDescription(String text) {
  final lines = _split(text).lines;
  final json = <String, Object?>{};
  final layout = _layoutOf(lines);
  if (layout.title >= 0) {
    final title = _heading.firstMatch(lines[layout.title])!.group(1)!;
    final withId = _titleWithId.firstMatch(title);
    json['name'] = withId == null ? title : withId.group(1);
    if (withId != null) json['quest'] = withId.group(2);
  }
  final summary = layout.summary;
  if (summary != null) {
    json['summary'] = lines.sublist(summary.$1, summary.$2 + 1).join('\n');
  }
  if (layout.repositories >= 0) {
    final list = _repositoriesLine
        .firstMatch(lines[layout.repositories])!
        .group(1)!;
    json['repositories'] = [
      for (final m in _codeSpan.allMatches(list)) m.group(1)!,
    ];
  }
  if (layout.state >= 0) {
    json['state'] = _stateLine.firstMatch(lines[layout.state])!.group(1);
  }
  return json;
}

/// [text] with its short description brought to what [edits] give: only the
/// changed parts' lines differ.
String editShortDescription(String text, List<YamlDocumentEdit> edits) {
  final before = parseShortDescription(text);
  final after = editJsonValue(before, edits) as Map<String, Object?>;
  final split = _split(text);
  final lines = split.lines;
  bool same(String k) => jsonEncode(before[k]) == jsonEncode(after[k]);
  // Bottom up, so the places of the parts above stay right.
  final layout = _layoutOf(lines);
  int lastFilled() {
    var end = layout.title;
    final summary = layout.summary;
    if (summary != null && summary.$2 > end) end = summary.$2;
    if (layout.repositories > end) end = layout.repositories;
    return end;
  }

  if (!same('state')) {
    final state = _str(after['state']);
    _placeLine(
      lines,
      layout.state,
      state == null ? null : '**State:** $state',
      lastFilled(),
    );
  }
  if (!same('repositories')) {
    final repos = after['repositories'] is List
        ? [for (final r in after['repositories'] as List) '$r']
        : null;
    _placeLine(
      lines,
      layout.repositories,
      repos == null
          ? null
          : '**Repositories:** ${repos.map((r) => '`$r`').join(', ')}',
      layout.summary?.$2 ?? layout.title,
    );
  }
  if (!same('summary')) {
    final summary = _str(after['summary']);
    if (summary == null) {
      throw const YamlDocumentEditException(
        'check',
        '/summary',
        'a short description keeps its summary',
      );
    }
    final summaryLines = summary.split('\n');
    final at = layout.summary;
    if (at != null) {
      lines.replaceRange(at.$1, at.$2 + 1, summaryLines);
    } else {
      lines.insertAll(layout.title + 1, ['', ...summaryLines]);
    }
  }
  if (!same('name') || !same('quest')) {
    final name = _str(after['name']);
    if (name == null) {
      throw const YamlDocumentEditException(
        'check',
        '/name',
        'a short description keeps its name',
      );
    }
    final quest = _str(after['quest']);
    final line = '# $name${quest == null ? '' : ' (`$quest`)'}';
    if (layout.title >= 0) {
      lines[layout.title] = line;
    } else {
      lines.insertAll(0, [line, '']);
    }
  }
  return lines.join(split.nl);
}

/// The marked line at [at] replaced by [line] (null: removed with the blank
/// line before it), or inserted after the line [after] with a blank line
/// before it.
void _placeLine(List<String> lines, int at, String? line, int after) {
  if (at >= 0) {
    if (line != null) {
      lines[at] = line;
    } else {
      final withBlank = at > 0 && lines[at - 1] == '';
      lines.removeRange(withBlank ? at - 1 : at, at + 1);
    }
    return;
  }
  if (line == null) return;
  lines.insertAll(after + 1, ['', line]);
}

/// The 1-based line of the header field at [pointer] in [text], or null.
int? documentHeaderLineOf(String text, String pointer) {
  final lines = _split(text).lines;
  if (pointer.startsWith('/docspec')) {
    return lines.isNotEmpty && _docspecLine.hasMatch(lines.first) ? 1 : null;
  }
  final at = _firstHeadingAt(lines);
  return at < 0 ? null : at + 1;
}

/// The 1-based line of the short description's field at [pointer], or null.
int? shortDescriptionLineOf(String text, String pointer) {
  final layout = _layoutOf(_split(text).lines);
  final at = pointer.startsWith('/summary')
      ? layout.summary?.$1 ?? -1
      : pointer.startsWith('/repositories')
      ? layout.repositories
      : pointer.startsWith('/state')
      ? layout.state
      : layout.title;
  return at < 0 ? null : at + 1;
}
