/// The repair of `docs.api-summary` for a package organised in modules
/// ([ApiModuleLayout]): writes into its `doc/api/` what the module checks
/// ([checkApiReferenceModules]) find missing, from the source, and never
/// rewrites what a person wrote — it only adds:
///
/// - a **summary** for a module that has none, with a section per exported
///   type (its kind and members), an `## Enums` section and a
///   `## Global Functions and Constants` table;
/// - the **Source list**, as the full paths the libraries export (a
///   paragraph a person wrote there is kept after it);
/// - a `## Global Functions and Constants` table where a summary has none,
///   and a row for each function an existing table omits;
/// - **index rows** for exported names the index does not name;
/// - a `Properties and Methods — further members` table at the end of a
///   class section for each member the section never names.
///
/// Every description is the first sentence of the declaration's dartdoc; a
/// declaration without one gets an empty cell, the gap being the source's.
/// It reads with the checks' parsers, so writer and checker agree on what a
/// module exports and a class declares.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'api_reference_modules.dart';

/// The heading of the table the writer appends to a class section.
const furtherMembersHeading = 'Properties and Methods — further members';

final _kindDeclaration = RegExp(
  r'^((?:abstract\s+|sealed\s+|final\s+|base\s+|interface\s+|mixin\s+)*'
  r'(?:class|enum|mixin|extension\s+type|extension|typedef))\s+'
  r'([A-Za-z_][A-Za-z0-9_]*)',
);

/// One declaration: what it is, how it is declared, what its doc says.
class _Entry {
  const _Entry(this.kind, this.signature, this.doc);
  final String kind;
  final String signature;
  final String doc;
}

String _firstSentence(List<String> lines) {
  var text = lines
      .map((l) => l.trim().replaceFirst(RegExp(r'^/+'), '').trim())
      .join(' ');
  text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
  final m = RegExp(r'^(.+?[.!?])(?:\s|$)').firstMatch(text);
  return (m?[1] ?? text).replaceAll('|', r'\|');
}

/// The first sentence of the `///` block above `lines[index]`.
String _docAbove(List<String> lines, int index) {
  final block = <String>[];
  for (var i = index - 1; i >= 0; i--) {
    final s = lines[i].trim();
    if (s.startsWith('///')) {
      block.insert(0, s);
    } else if (s.startsWith('@') || s.isEmpty) {
      if (block.isNotEmpty) break;
    } else {
      break;
    }
  }
  return block.isEmpty ? '' : _firstSentence(block);
}

int _topLevel(String text, String token) {
  var depth = 0;
  for (var i = 0; i < text.length; i++) {
    final c = text[i];
    if ('([<'.contains(c)) {
      depth++;
    } else if (')]>'.contains(c) && depth > 0) {
      depth--;
    } else if (depth == 0 && text.startsWith(token, i)) {
      return i;
    }
  }
  return -1;
}

/// The declaration starting at `lines[index]`, up to its body or end.
String _signatureAt(List<String> lines, int index) {
  final parts = <String>[];
  var depth = 0;
  for (final line in lines.skip(index).take(40)) {
    final code = withoutLineComment(line).trim();
    parts.add(code);
    for (final c in code.split('')) {
      if (c == '(' || c == '[') depth++;
      if (c == ')' || c == ']') depth--;
    }
    if (depth <= 0 && RegExp(r'[{;]|=>').hasMatch(code)) break;
  }
  var text = parts.join(' ').replaceAll(RegExp(r'\s+'), ' ');
  text = text.replaceAllMapped(RegExp(r',\s*([)}\]])'), (m) => m[1]!);
  for (final stop in const [' {', '{', ' =>', ';']) {
    final cut = _topLevel(text, stop);
    if (cut >= 0) {
      text = text.substring(0, cut);
      break;
    }
  }
  return text.trim().replaceAll('|', r'\|').replaceAll('`', "'");
}

/// `(top-level entries, member entries)` of the modules.
(Map<String, _Entry>, Map<(String, String), _Entry>) _readPackage(
  ApiReferencePackage package,
) {
  final top = <String, _Entry>{};
  final members = <(String, String), _Entry>{};
  final root = Directory(package.modulesRoot);
  if (!root.existsSync()) return (top, members);
  final files = [
    for (final f in root.listSync(recursive: true, followLinks: false))
      if (f is File &&
          f.path.endsWith('.dart') &&
          !f.path.endsWith('.reflection.dart') &&
          !f.path.endsWith('.g.dart'))
        f.path,
  ]..sort();
  for (final path in files) {
    final raw = File(path).readAsStringSync();
    final lines = withoutBlockComments(
      withoutMultilineStrings(raw),
    ).split('\n');
    final original = raw.split('\n');
    String? current;
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.trimLeft().startsWith('///')) continue;
      final declared = _kindDeclaration.firstMatch(line);
      if (declared != null) {
        final kind = declared[1]!.replaceAll(RegExp(r'\s+'), ' ');
        top.putIfAbsent(
          declared[2]!,
          () => _Entry(kind, _signatureAt(lines, i), _docAbove(original, i)),
        );
        current = ownerDeclaration.firstMatch(line)?[1];
        continue;
      }
      if (line.isNotEmpty &&
          !line.startsWith(' ') &&
          !line.startsWith('}') &&
          !line.startsWith(')')) {
        current = null;
        for (final (pattern, kind) in [
          (functionDeclaration, 'function'),
          (recordFunctionDeclaration, 'function'),
          (getterDeclaration, 'getter'),
          (variableDeclaration, 'constant'),
        ]) {
          final m = pattern.matchAsPrefix(line);
          if (m != null && !m[1]!.startsWith('_')) {
            top.putIfAbsent(
              m[1]!,
              () =>
                  _Entry(kind, _signatureAt(lines, i), _docAbove(original, i)),
            );
            break;
          }
        }
        continue;
      }
      final owner = current;
      if (owner == null) continue;
      final member = memberNameOf(line);
      if (member != null && !member.startsWith('_')) {
        members.putIfAbsent(
          (owner, member),
          () =>
              _Entry('member', _signatureAt(lines, i), _docAbove(original, i)),
        );
      }
      final value = enumValue.firstMatch(line);
      if (value != null) {
        members.putIfAbsent((
          owner,
          value[1]!,
        ), () => _Entry('value', value[1]!, _docAbove(original, i)));
      }
    }
  }
  return (top, members);
}

String _titleOf(String module) => module
    .split('_')
    .map((s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}')
    .join(' ');

String _modulePath(ApiReferencePackage package, String module) {
  final layer = package.layout.layer.isEmpty ? '' : '${package.layout.layer}/';
  return 'lib/src/$layer$module/';
}

String _sourcesLine(
  ApiReferencePackage package,
  String module,
  List<String> files,
) {
  final base = _modulePath(package, module);
  return 'Sources: ${([...files]..sort()).map((f) => '`$base$f`').join(', ')}.';
}

List<String> _memberTable(List<(String, _Entry)> rows) => [
  '| Member | Declaration | Description |',
  '| ------ | ----------- | ----------- |',
  for (final (name, e) in rows) '| `$name` | `${e.signature}` | ${e.doc} |',
];

List<String> _functionsTable(List<String> names, Map<String, _Entry> top) {
  if (names.isEmpty) return const ['None — this module exports types only.'];
  return [
    '| Name | Declaration | Description |',
    '| ---- | ----------- | ----------- |',
    for (final name in names)
      () {
        final e = top[name] ?? _Entry('function', name, '');
        return '| `$name` | `${e.signature}` | ${e.doc} |';
      }(),
  ];
}

int _compareRows((String, _Entry) a, (String, _Entry) b) =>
    a.$1.compareTo(b.$1);

String _newSummary(
  ApiReferencePackage package,
  String module,
  List<String> files,
  Map<String, _Entry> top,
  Map<(String, String), _Entry> members,
) {
  final api = package.over(module, files, declaredApi).toList()..sort();
  final functions = package.over(module, files, declaredFunctions);
  final enums = package.over(module, files, declaredEnums);
  final types = [
    for (final n in api)
      if (!functions.contains(n) && !enums.contains(n)) n,
  ];
  final out = <String>[
    '# ${package.name} API Reference: ${_titleOf(module)} Module',
    '',
    'The public surface of `${_modulePath(package, module)}`, as its '
        'barrel exports it.',
    '',
    '## Overview',
    '',
    _sourcesLine(package, module, files),
    '',
    '## Classes',
    '',
  ];
  for (final name in types) {
    final e = top[name] ?? _Entry('class', name, '');
    out.addAll(['### $name', '', '**Kind:** `${e.kind}`', '']);
    if (e.doc.isNotEmpty) out.addAll([e.doc, '']);
    final rows = [
      for (final MapEntry(key: (t, m), value: v) in members.entries)
        if (t == name && m != name && !universalMembers.contains(m)) (m, v),
    ]..sort(_compareRows);
    if (rows.isNotEmpty) {
      out
        ..addAll(['#### Properties and Methods', ''])
        ..addAll(_memberTable(rows))
        ..add('');
    }
  }
  final enumNames = enums.toList()..sort();
  if (enumNames.isNotEmpty) {
    out.addAll(['## Enums', '']);
    for (final name in enumNames) {
      final e = top[name] ?? _Entry('enum', name, '');
      final values = [
        for (final MapEntry(key: (t, m), value: v) in members.entries)
          if (t == name) (m, v),
      ]..sort(_compareRows);
      out.addAll(['### $name', '']);
      if (e.doc.isNotEmpty) out.addAll([e.doc, '']);
      if (values.isNotEmpty) {
        out
          ..addAll(['#### Values', ''])
          ..addAll(_memberTable(values))
          ..add('');
      }
    }
  }
  out
    ..addAll(['## Global Functions and Constants', ''])
    ..addAll(_functionsTable(functions.toList()..sort(), top))
    ..add('');
  return out.join('\n');
}

/// The full Source list in front of the existing Source paragraph; a
/// `Source: \`lib/src/x/\`, barrelled by ...` paragraph is kept, reworded.
String _replaceSources(String summary, String line) {
  final span = sourceListSpan(summary);
  if (span == null) {
    final anchor = RegExp(
      r'^## Overview\s*\n',
      multiLine: true,
    ).firstMatch(summary);
    if (anchor != null) {
      return '${summary.substring(0, anchor.end)}\n$line\n'
          '${summary.substring(anchor.end)}';
    }
    final firstBreak = summary.indexOf('\n\n');
    if (firstBreak < 0) return '$summary\n\n$line\n';
    return '${summary.substring(0, firstBreak)}\n\n$line'
        '${summary.substring(firstBreak)}';
  }
  final prose = span.replaceFirstMapped(
    RegExp(r'^Sources?:\s*`(lib/src/[^`]*/)`,\s*barrelled\s+by'),
    (m) => 'The module `${m[1]}` is barrelled by',
  );
  if (prose == span) return summary.replaceFirst(span, line);
  return summary.replaceFirst(span, '$line\n\n$prose');
}

/// A row in an existing function table for each function it omits.
String _addFunctionRows(
  String summary,
  List<String> functions,
  Map<String, _Entry> top,
) {
  final body = section(summary, 'Global Functions and Constants');
  if (body == null) return summary;
  final listed = {
    ...?globalFunctionNames(summary),
    for (final m in RegExp(
      r'^###\s+`?([A-Za-z_]\w*)`?',
      multiLine: true,
    ).allMatches(body))
      m[1]!,
  };
  final missing = [
    for (final n in functions)
      if (!listed.contains(n)) n,
  ];
  if (missing.isEmpty) return summary;
  final start = summary.indexOf(body);
  final rows = [
    for (final l in body.split('\n'))
      if (l.startsWith('|')) l,
  ];
  String newBody;
  if (rows.isNotEmpty && rows.first.startsWith('| Name |')) {
    final last = body.lastIndexOf(rows.last) + rows.last.length;
    final added = _functionsTable(missing, top).skip(2).join('\n');
    newBody = '${body.substring(0, last)}\n$added${body.substring(last)}';
  } else {
    final table = _functionsTable(missing, top).join('\n');
    newBody = '${body.replaceFirst(RegExp(r'\n+$'), '')}\n\n$table\n\n';
  }
  return summary.substring(0, start) +
      newBody +
      summary.substring(start + body.length);
}

/// An appended `## [title]` listed at the end of the Table of Contents.
String _addToContents(String summary, String title, String anchor) {
  final start = summary.indexOf('## Table of Contents');
  if (start < 0) return summary;
  final end = summary.indexOf('\n## ', start + 5);
  if (end < 0) return summary;
  final contents = summary
      .substring(start, end)
      .replaceFirst(RegExp(r'\n+$'), '');
  return '${summary.substring(0, start)}$contents\n- [$title](#$anchor)\n'
      '${summary.substring(end)}';
}

String _addFurtherMembers(
  String summary,
  Map<String, List<String>> owed,
  Map<(String, String), _Entry> members,
) {
  final lines = summary.split('\n');
  final heading = RegExp(r'^(#{2,6})\s+(.*?)\s*$');
  for (final MapEntry(key: type, value: names) in owed.entries) {
    if (names.isEmpty) continue;
    int? start, level;
    for (var i = 0; i < lines.length; i++) {
      final m = heading.firstMatch(lines[i]);
      if (m == null) continue;
      final title = m[2]!.replaceAll(RegExp(r'&lt;.*&gt;|<[^<>]*>'), '').trim();
      if (title == type) {
        start = i;
        level = m[1]!.length;
        break;
      }
    }
    if (start == null || level == null) continue;
    var end = lines.length;
    var inFence = false;
    for (var j = start + 1; j < lines.length; j++) {
      if (lines[j].startsWith('```')) inFence = !inFence;
      if (inFence) continue;
      final m = heading.firstMatch(lines[j]);
      if (m != null && m[1]!.length <= level) {
        end = j;
        break;
      }
    }
    while (end > start + 1 && lines[end - 1].trim().isEmpty) {
      end--;
    }
    final rows = [
      for (final n in [...names]..sort())
        (n, members[(type, n)] ?? _Entry('member', n, '')),
    ];
    final depth = level + 1 > 6 ? 6 : level + 1;
    lines.insertAll(end, [
      '',
      '${'#' * depth} $furtherMembersHeading',
      '',
      ..._memberTable(rows),
    ]);
  }
  return lines.join('\n');
}

String _addIndexRows(
  String index,
  ApiReferencePackage package,
  String module,
  List<String> names,
  Map<String, _Entry> top,
) {
  final path = _modulePath(package, module);
  final rows = [
    for (final n in names)
      () {
        final e = top[n] ?? _Entry('class', n, '');
        return '| `$n` | ${e.kind} | ${e.doc} |';
      }(),
  ];
  final lines = index.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    if (line.startsWith('### ') && line.contains('`$path`')) {
      var j = i + 1;
      while (j < lines.length && !lines[j].startsWith('|')) {
        if (lines[j].startsWith('#')) break;
        j++;
      }
      if (j < lines.length && lines[j].startsWith('|')) {
        while (j < lines.length && lines[j].startsWith('|')) {
          j++;
        }
        lines.insertAll(j, rows);
        return lines.join('\n');
      }
      lines.insertAll(i + 1, [
        '',
        '| Type | Kind | Description |',
        '| ---- | ---- | ----------- |',
        ...rows,
      ]);
      return lines.join('\n');
    }
  }
  final block = [
    '',
    '### ${_titleOf(module)} (`$path`)',
    '',
    'Summary: [api_summary_$module.md](api_summary_$module.md)',
    '',
    '| Type | Kind | Description |',
    '| ---- | ---- | ----------- |',
  ];
  return '${index.replaceFirst(RegExp(r'\n+$'), '')}\n'
      '${[...block, ...rows].join('\n')}\n';
}

/// Writes what [checkApiReferenceModules] finds missing in [package]'s
/// reference; answers the files written (absolute) — none with [dryRun].
List<String> fillApiReference(
  ApiReferencePackage package, {
  bool dryRun = false,
}) {
  final reference = package.reference;
  if (!dryRun) Directory(reference).createSync(recursive: true);
  final exports = package.exports();
  final declarations = package.declarations();
  final (top, members) = _readPackage(package);
  final written = <String>[];

  final indexPath = p.join(reference, 'api_summary_index.md');
  final indexFile = File(indexPath);
  final originalIndex = indexFile.existsSync()
      ? indexFile.readAsStringSync()
      : null;
  var index = originalIndex ?? '# ${package.name} API Reference: Index\n';

  for (final module in package.modules()) {
    final files = [...?exports[module]]..sort();
    if (files.isEmpty) continue;
    final path = p.join(reference, 'api_summary_$module.md');
    final exists = File(path).existsSync();
    var summary = exists
        ? File(path).readAsStringSync()
        : _newSummary(package, module, files, top, members);
    final original = summary;
    final listed = sourceListOf(summary, package.layout.layer);
    final expected = [for (final f in files) '$module/$f'];
    if (listed == null ||
        !_sameSet(listed, expected) ||
        abbreviatedEntries(summary, package.layout.layer).isNotEmpty) {
      summary = _replaceSources(summary, _sourcesLine(package, module, files));
    }
    final functions = package.over(module, files, declaredFunctions).toList()
      ..sort();
    summary = _addFunctionRows(summary, functions, top);
    if (section(summary, 'Global Functions and Constants') == null) {
      summary =
          '${summary.replaceFirst(RegExp(r'\n+$'), '')}\n\n'
          '## Global Functions and Constants\n\n'
          '${_functionsTable(functions, top).join('\n')}\n';
      summary = _addToContents(
        summary,
        'Global Functions and Constants',
        'global-functions-and-constants',
      );
    }
    if (summary != original || !exists) {
      written.add(path);
      if (!dryRun) File(path).writeAsStringSync(summary);
    }
    if (!index.contains('api_summary_$module.md')) {
      index = _addIndexRows(index, package, module, const [], top);
    }
    final api = package.over(module, files, declaredApi).toList()..sort();
    final unindexed = [
      for (final n in api)
        if (!indexNames(index, n)) n,
    ];
    if (unindexed.isNotEmpty) {
      index = _addIndexRows(index, package, module, unindexed, top);
    }
  }
  if (index != originalIndex) {
    written.add(indexPath);
    if (!dryRun) indexFile.writeAsStringSync(index);
  }

  // Member rows last: the summaries now exist, so the checks' own reading
  // of them says which rows are still owed.
  final owed = <String, Map<String, List<String>>>{};
  for (final f in memberFaults(package, declarations)) {
    final file = p.basename(f.file!);
    final dot = f.subject!.indexOf('.');
    owed
        .putIfAbsent(file, () => {})
        .putIfAbsent(f.subject!.substring(0, dot), () => [])
        .add(f.subject!.substring(dot + 1));
  }
  for (final MapEntry(key: file, value: byType) in owed.entries) {
    final path = p.join(reference, file);
    final summary = _addFurtherMembers(
      File(path).readAsStringSync(),
      byType,
      members,
    );
    if (!written.contains(path)) written.add(path);
    if (!dryRun) File(path).writeAsStringSync(summary);
  }
  return written;
}

bool _sameSet(List<String> a, List<String> b) =>
    a.length == b.length && a.toSet().containsAll(b);
