/// The marker forms and the query language of the marker rules (`docs.figures`,
/// rule class R-FIG; `docs.index`, R-IDX; DP-part-inventory-10 (a)).
///
/// A marker is an HTML comment in a Markdown document, invisible when
/// rendered:
///
/// - `<!-- figure: <query> -->N` — the number `N` right after the marker
///   (bold or not) is the count of the query's items.
///   `<!-- figure name=<n>: <query> -->` names the figure;
///   `<!-- figure: sum <n> <n> ... -->` is the sum of named figures of the
///   same document.
/// - `<!-- index: <query> -->` ... `<!-- /index -->` — the region lists the
///   query's items, no more, no fewer: the cells of column `column`
///   (default 1) of its table, else the first code span of each list item,
///   else every code span. Options before the colon: `column=<n>`,
///   `multiset` (each item as often as the query yields it), `words` (every
///   word of the region is an item: a catalogue row naming its modules in
///   prose), `contains` (only the missing direction: the region may name
///   more).
///
/// A query, its paths relative to the document's folder (`@repo/` the
/// repository, `@root/` the Tom root; a glob's leading folders are walked,
/// hidden, build and test-result folders left out):
///
/// - `files <glob> [as name|stem|path]` — the files (their name by default);
/// - `dirs <glob> [as name|path]` — the folders;
/// - `matches /<regex>/ in <glob>` — every match of the regex in the files;
/// - `captures /<regex>/ in <glob>` — the regex's group 1 of every match;
/// - `distinct /<regex>/ in <glob>` — the distinct group-1 values;
/// - `todos <quest> [prefix=<p>] [status=<s>] [tag=<t>]` — the ids of the
///   quest's live todos (`_ai/quests/<quest>/*.todo.yaml`, the archived and
///   deleted siblings left out);
/// - `rows <file>[#<marker>] [column=<n>] [where <column>~/<regex>/]` — the
///   cells of a column of the first table of another document (or of its
///   `<!-- <marker> -->` region), optionally only the rows whose cell of
///   another column matches.
///
/// `<query> among <query>` keeps the first query's items the second yields
/// (the tiles of `main.dart` whose class a folder declares).
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// A query or marker the rules cannot read: reported, never skipped.
class QueryException implements Exception {
  const QueryException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Where a query's paths are resolved.
class QueryBase {
  const QueryBase({
    required this.tomRoot,
    required this.documentDir,
    required this.repositoryDir,
  });

  final String tomRoot;
  final String documentDir;
  final String repositoryDir;

  /// [path] absolute: `@root/`, `@repo/`, else relative to the document.
  String resolve(String path) {
    if (path.startsWith('@root/')) {
      return p.normalize(p.join(tomRoot, path.substring(6)));
    }
    if (path.startsWith('@repo/')) {
      return p.normalize(p.join(repositoryDir, path.substring(6)));
    }
    return p.normalize(p.join(documentDir, path));
  }
}

/// Folder names a query's walk never enters.
const _walkSkipped = {'build', 'node_modules', 'ztmp', 'testlog', '__tests__'};

/// The folder a glob's walk starts in: its leading segments without a
/// wildcard (the file's folder for a glob without one).
String globRoot(QueryBase base, String glob) {
  final parts = p.split(base.resolve(glob));
  final firstGlob = parts.indexWhere((s) => RegExp(r'[*?\[{]').hasMatch(s));
  return firstGlob < 0
      ? p.dirname(base.resolve(glob))
      : p.joinAll(parts.take(firstGlob));
}

/// The files (or folders, [dirs]) matching [glob], absolute, sorted.
List<String> globPaths(QueryBase base, String glob, {bool dirs = false}) {
  final abs = base.resolve(glob);
  final parts = p.split(abs);
  final firstGlob = parts.indexWhere((s) => RegExp(r'[*?\[{]').hasMatch(s));
  if (firstGlob < 0) {
    final type = FileSystemEntity.typeSync(abs);
    final ok = dirs
        ? type == FileSystemEntityType.directory
        : type == FileSystemEntityType.file;
    return ok ? [abs] : const [];
  }
  final root = p.joinAll(parts.take(firstGlob));
  final pattern = Glob(
    p.posix.joinAll(parts.skip(firstGlob)),
    context: p.posix,
  );
  final out = <String>[];
  void walk(Directory dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = dir.listSync(followLinks: false);
    } on FileSystemException {
      return;
    }
    for (final e in entries) {
      final name = p.basename(e.path);
      final rel = p.split(p.relative(e.path, from: root)).join('/');
      if (e is Directory) {
        if (name.startsWith('.') || _walkSkipped.contains(name)) continue;
        if (dirs && pattern.matches(rel)) out.add(e.path);
        walk(e);
      } else if (!dirs && e is File && pattern.matches(rel)) {
        out.add(e.path);
      }
    }
  }

  walk(Directory(root));
  return out..sort();
}

String _read(String path) {
  try {
    return File(path).readAsStringSync();
  } on FileSystemException {
    throw QueryException('cannot read $path');
  }
}

final _regexArg = RegExp(r'^/((?:\\/|[^/])*)/\s+in\s+(\S+)$');

/// The items of [query], resolved against [base]. `<a> among <b>` keeps
/// the items of query `a` that query `b` yields.
List<String> runQuery(String query, QueryBase base) {
  final among = query.indexOf(' among ');
  if (among > 0) {
    final pool = runQuery(query.substring(among + 7), base).toSet();
    return [
      for (final item in runQuery(query.substring(0, among), base))
        if (pool.contains(item)) item,
    ];
  }
  final q = query.trim();
  final space = q.indexOf(' ');
  final verb = space < 0 ? q : q.substring(0, space);
  final rest = space < 0 ? '' : q.substring(space + 1).trim();
  switch (verb) {
    case 'files':
    case 'dirs':
      final m = RegExp(
        r'^(\S+)(?:\s+as\s+(name|stem|path))?$',
      ).firstMatch(rest);
      if (m == null) {
        throw QueryException('`$q`: expected `$verb <glob> [as ...]`');
      }
      final glob = m.group(1)!;
      final as = m.group(2) ?? 'name';
      final paths = globPaths(base, glob, dirs: verb == 'dirs');
      final root = globRoot(base, glob);
      return [
        for (final path in paths)
          switch (as) {
            'stem' => p.basenameWithoutExtension(path),
            'path' => p.split(p.relative(path, from: root)).join('/'),
            _ => p.basename(path),
          },
      ];
    case 'matches':
    case 'captures':
    case 'distinct':
      final m = _regexArg.firstMatch(rest);
      if (m == null) {
        throw QueryException('`$q`: expected `$verb /<regex>/ in <glob>`');
      }
      final RegExp regex;
      try {
        regex = RegExp(m.group(1)!.replaceAll(r'\/', '/'), multiLine: true);
      } on FormatException catch (e) {
        throw QueryException('`$q`: the regex does not parse: ${e.message}');
      }
      final items = <String>[];
      for (final f in globPaths(base, m.group(2)!)) {
        for (final hit in regex.allMatches(_read(f))) {
          final item = verb == 'matches'
              ? hit.group(0)!
              : (hit.groupCount >= 1 ? hit.group(1) ?? '' : hit.group(0)!);
          // A match wrapping onto the next line of a quote reads as one line.
          items.add(item.replaceAll(RegExp(r'[ \t]*\n[ \t>]*'), ' '));
        }
      }
      return verb == 'distinct' ? (items.toSet().toList()..sort()) : items;
    case 'todos':
      return _todos(rest, base, q);
    case 'rows':
      return _rows(rest, base, q);
    default:
      throw QueryException('`$q`: unknown query `$verb`');
  }
}

List<String> _todos(String rest, QueryBase base, String q) {
  final words = rest.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) throw QueryException('`$q`: expected `todos <quest> ...`');
  final filters = <String, String>{};
  for (final w in words.skip(1)) {
    final kv = w.split('=');
    if (kv.length != 2 || !{'prefix', 'status', 'tag'}.contains(kv[0])) {
      throw QueryException('`$q`: unknown filter `$w`');
    }
    filters[kv[0]] = kv[1];
  }
  final dir = Directory(p.join(base.tomRoot, '_ai', 'quests', words.first));
  if (!dir.existsSync()) throw QueryException('`$q`: no quest ${words.first}');
  final ids = <String>[];
  for (final f
      in dir.listSync().whereType<File>().toList()
        ..sort((a, b) => a.path.compareTo(b.path))) {
    final name = p.basename(f.path);
    if (!name.endsWith('.todo.yaml') ||
        name.contains('-archived') ||
        name.contains('-deleted') ||
        name.contains('-suggested')) {
      continue;
    }
    final Object? doc;
    try {
      doc = loadYaml(f.readAsStringSync());
    } on Object {
      throw QueryException('`$q`: $name does not parse');
    }
    final todos = doc is Map ? doc['todos'] : null;
    if (todos is! List) continue;
    for (final t in todos) {
      if (t is! Map || t['id'] == null) continue;
      final id = '${t['id']}';
      if (filters['prefix'] case final pre? when !id.startsWith(pre)) continue;
      if (filters['status'] case final st? when '${t['status']}' != st) {
        continue;
      }
      if (filters['tag'] case final tag?
          when !((t['tags'] as List?) ?? const []).contains(tag)) {
        continue;
      }
      ids.add(id);
    }
  }
  return ids;
}

List<String> _rows(String rest, QueryBase base, String q) {
  final m = RegExp(
    r'^(\S+?)(?:#(\S+))?(?:\s+column=(\d+))?(?:\s+where\s+(\d+)~/((?:\\/|[^/])*)/)?$',
  ).firstMatch(rest);
  if (m == null) {
    throw QueryException(
      '`$q`: expected `rows <file>[#marker] [column=n] [where n~/regex/]`',
    );
  }
  final text = _read(base.resolve(m.group(1)!));
  final table = markdownTable(text, marker: m.group(2));
  if (table == null) {
    throw QueryException(
      '`$q`: no table${m.group(2) == null ? '' : ' in <!-- ${m.group(2)} -->'}',
    );
  }
  final column = int.parse(m.group(3) ?? '1');
  final whereColumn = m.group(4) == null ? null : int.parse(m.group(4)!);
  final where = m.group(5) == null
      ? null
      : RegExp(m.group(5)!.replaceAll(r'\/', '/'));
  return [
    for (final (_, cells) in table)
      if (cells.length >= column &&
          (where == null ||
              (cells.length >= whereColumn! &&
                  where.hasMatch(cells[whereColumn - 1]))))
        cellValue(cells[column - 1]),
  ];
}

/// A table cell's value: its first code span, else its text without
/// emphasis and markers.
String cellValue(String cell) {
  final span = RegExp(r'`([^`]+)`').firstMatch(cell);
  if (span != null) return span.group(1)!;
  var v = cell.replaceAll(RegExp(r'<!--.*?-->'), '').trim();
  // Emphasis wrapping the whole cell (`**x**`, `_x_`), never a `_` inside
  // an id.
  final wrapped = RegExp(r'^(\*\*|__|\*|_)(.+)\1$').firstMatch(v);
  if (wrapped != null) v = wrapped.group(2)!.trim();
  return v;
}

final _separator = RegExp(r'^\s*:?-{3,}:?\s*$');

/// The body rows of the first table of [text] (or of its
/// `<!-- marker -->` ... `<!-- /marker -->` region), each `(line, cells)`;
/// null when there is none.
List<(int, List<String>)>? markdownTable(String text, {String? marker}) {
  final lines = text.split('\n');
  var start = 0, end = lines.length;
  if (marker != null) {
    start = lines.indexWhere((l) => l.trim() == '<!-- $marker -->');
    if (start < 0) return null;
    final close = lines.indexWhere(
      (l) => l.trim() == '<!-- /$marker -->',
      start,
    );
    if (close > 0) end = close;
  }
  return tableRows(lines, start, end);
}

/// The body rows of the first table in `lines[start..end)`.
List<(int, List<String>)>? tableRows(List<String> lines, int start, int end) {
  final out = <(int, List<String>)>[];
  var inTable = false;
  var fence = false;
  for (var i = start; i < end; i++) {
    final l = lines[i].trim();
    if (l.startsWith('```') || l.startsWith('~~~')) fence = !fence;
    if (fence) continue;
    if (!l.startsWith('|')) {
      if (inTable) break;
      continue;
    }
    final cells = splitRow(l);
    if (cells.every(_separator.hasMatch)) {
      inTable = true;
      continue;
    }
    if (!inTable) {
      // The header row, until the separator row follows.
      continue;
    }
    out.add((i + 1, cells));
  }
  return inTable ? out : null;
}

/// The cells of a table row (escaped pipes and pipes in code spans kept).
List<String> splitRow(String row) {
  var r = row.trim();
  if (r.startsWith('|')) r = r.substring(1);
  if (r.endsWith('|') && !r.endsWith(r'\|')) r = r.substring(0, r.length - 1);
  final cells = <String>[];
  final buf = StringBuffer();
  var code = false;
  for (var i = 0; i < r.length; i++) {
    final c = r[i];
    if (c == '`') code = !code;
    if (c == '\\' && i + 1 < r.length && r[i + 1] == '|') {
      buf.write('|');
      i++;
      continue;
    }
    if (c == '|' && !code) {
      cells.add(buf.toString().trim());
      buf.clear();
      continue;
    }
    buf.write(c);
  }
  cells.add(buf.toString().trim());
  return cells;
}

/// A marker of a document.
class DocMarker {
  const DocMarker({
    required this.kind,
    required this.line,
    required this.query,
    required this.options,
    required this.after,
    this.closeLine,
  });

  /// `figure` or `index`.
  final String kind;
  final int line;
  final String query;
  final Map<String, String> options;

  /// The text right after the marker on its line (a figure's number).
  final String after;

  /// An index's `<!-- /index -->` line, null when it has none.
  final int? closeLine;
}

final _marker = RegExp(
  r'<!--\s*(figure|index)((?:\s+[\w-]+(?:=[^\s:]+)?)*)\s*:\s*(.*?)\s*-->',
);

/// The markers of [text], outside fenced blocks and code spans.
List<DocMarker> docMarkers(String text) {
  final lines = text.split('\n');
  final out = <DocMarker>[];
  var fence = false;
  for (var i = 0; i < lines.length; i++) {
    final t = lines[i].trimLeft();
    if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = !fence;
      continue;
    }
    if (fence) continue;
    final line = lines[i].replaceAll(RegExp(r'`[^`\n]*`'), ' ');
    for (final m in _marker.allMatches(line)) {
      final options = <String, String>{};
      for (final o in m.group(2)!.trim().split(RegExp(r'\s+'))) {
        if (o.isEmpty) continue;
        final kv = o.split('=');
        options[kv[0]] = kv.length > 1 ? kv[1] : 'true';
      }
      int? close;
      if (m.group(1) == 'index') {
        for (var j = i; j < lines.length; j++) {
          final from = j == i ? m.end : 0;
          if (lines[j].indexOf('<!-- /index -->', from) >= 0) {
            close = j + 1;
            break;
          }
        }
      }
      out.add(
        DocMarker(
          kind: m.group(1)!,
          line: i + 1,
          query: m.group(3)!,
          options: options,
          after: line.substring(m.end),
          closeLine: close,
        ),
      );
    }
  }
  return out;
}

/// The items an index region lists: the cells of column [column] of its
/// table, else the first code span of each list item, else every code span;
/// with [words] every word of the region (`name`, `sub/name`, `file.ts`).
List<String> regionItems(
  String text,
  int fromLine,
  int toLine, {
  int column = 1,
  bool words = false,
}) {
  final lines = text.split('\n');
  if (words) {
    final region = lines
        .sublist(fromLine - 1, toLine)
        .join('\n')
        .replaceFirst(RegExp(r'^[\s\S]*?<!--\s*index[^>]*-->'), '')
        .split('<!-- /index -->')
        .first;
    return [
      for (final m in RegExp(
        r'[A-Za-z0-9_][A-Za-z0-9_./-]*[A-Za-z0-9_]',
      ).allMatches(region)) ...{
        // `sub/name` names `name` too.
        m[0]!,
        m[0]!.split('/').last,
      },
    ];
  }
  final table = tableRows(lines, fromLine - 1, toLine);
  if (table != null) {
    return [
      for (final (_, cells) in table)
        if (cells.length >= column && cellValue(cells[column - 1]).isNotEmpty)
          cellValue(cells[column - 1]),
    ];
  }
  final region = lines.sublist(fromLine - 1, toLine);
  final listed = [
    for (final l in region)
      if (RegExp(r'^\s*(?:[-*+]|\d+\.)\s').hasMatch(l))
        if (RegExp(r'`([^`]+)`').firstMatch(l) case final s?) s.group(1)!,
  ];
  if (listed.isNotEmpty) return listed;
  // A one-line region: the text between the marker and its close.
  final joined = region.join('\n');
  final inner = joined
      .replaceFirst(RegExp(r'^[\s\S]*?<!--\s*index[^>]*-->'), '')
      .split('<!-- /index -->')
      .first;
  return [for (final s in RegExp(r'`([^`]+)`').allMatches(inner)) s.group(1)!];
}
