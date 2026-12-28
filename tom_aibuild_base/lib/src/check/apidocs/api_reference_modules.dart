/// The module conventions of an API reference (`doc/api/`) whose package is
/// organised in module folders (`lib/src/<layer>/<module>/`): the checks of
/// `docs.api-summary` beyond the names ([checkApiSummary]), on when a
/// package's settings name its layer (`modules`).
///
/// Per module the package's libraries export:
///
/// - **summary**: `doc/api/api_summary_<module>.md` exists, no summary
///   documents a module that does not exist, and `api_summary_index.md`
///   links every summary;
/// - **source**: the summary's `Source:` list names every file the
///   libraries export for the module and nothing else, each as a full path
///   (a bare file name is resolved against the full path before it and
///   reported as an abbreviation);
/// - **index**: the index names every exported type and function;
/// - **unnamed**: the summary names every exported type and function, in a
///   heading or a code span outside a fence;
/// - **functions**: a `## Global Functions and Constants` section names
///   every exported free function, and nothing it names is undeclared;
/// - **enums**: every exported enum has a heading, and an `## Enums`
///   section accounts for every one and heads nothing that is not one;
/// - **members**: every class section names each public member its class
///   declares, or an ancestor's section does (the `Object` members and
///   `createState` are not demanded).
///
/// What a library exports is read from every `lib/*.dart`, and from the
/// libraries of each package of `alsoFrom` the package re-exports (a package
/// split in two documents both halves); a file that only forwards to another
/// package's file (`export 'package:x/src/a.dart';`) is read as that file.
/// The parsers are the regular expressions of the server's reference suite
/// this check was taken from: block comments opened only where Dart opens
/// one, multi-line strings emptied, wrapped class headers read whole.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// One fault of a package's API reference: its [code] (the suffix of
/// `docs.api-summary.<code>`), the [file] (relative to the package) and
/// [line] it is about when there is one, the [subject] an exception
/// matches, and the [message].
class ApiReferenceFinding {
  const ApiReferenceFinding(
    this.code,
    this.message, {
    this.file,
    this.line,
    this.subject,
  });

  final String code;
  final String message;
  final String? file;
  final int? line;
  final String? subject;

  @override
  String toString() => '$code: $message';
}

/// How a package's modules are laid out: the folder under `lib/src/` that
/// holds them ([layer], empty for `lib/src/` itself) and the module the
/// files straight under it form, when its libraries export such files
/// ([topLevelModule]).
class ApiModuleLayout {
  const ApiModuleLayout({this.layer = '', this.topLevelModule});

  final String layer;
  final String? topLevelModule;
}

/// Members no class section has to name: the `Object` members, and
/// `createState`, which a caller never calls.
const universalMembers = {
  'toString',
  'hashCode',
  'noSuchMethod',
  'runtimeType',
  'createState',
};

const _memberSectionHeadings = {
  'Properties',
  'Methods',
  'Static Methods',
  'Constructors',
  'Constructor',
  'Factory Constructors',
  'Static Properties',
  'Static Fields',
  'Fields',
  'Enum Values',
  'Values',
  'Operators',
  'Static Members',
  'Static Constants',
  'Properties and Methods',
  'Constants',
};
final _memberSectionQualifier = RegExp(r'\s(?:[—–-]\s.*|\(.*\))$');

final typeDeclaration = RegExp(
  r'^(?:abstract\s+|sealed\s+|final\s+|base\s+|interface\s+|mixin\s+)*'
  r'(?:class|enum|mixin|extension\s+type|extension|typedef)\s+'
  r'([A-Za-z_][A-Za-z0-9_]*)',
  multiLine: true,
);
final functionDeclaration = RegExp(
  r'^(?!(?:const|final|var|late)\b)'
  r'[A-Za-z_][\w<>,?\s.]*?\s+([A-Za-z_]\w*)\s*(?:<[^<>]*>)?\s*\(',
  multiLine: true,
);
final recordFunctionDeclaration = RegExp(
  r'^\([^()]*(?:\([^()]*\)[^()]*)*\)\??\s+([A-Za-z_]\w*)\s*\(',
  multiLine: true,
);
final getterDeclaration = RegExp(
  r'^[A-Za-z_][\w<>,?\s.]*?\s+get\s+([A-Za-z_]\w*)\b',
  multiLine: true,
);
final variableDeclaration = RegExp(
  r'^(?:const|final)\s+(?:[\w<>,?\s.]+\s+)?([A-Za-z_]\w*)\s*=',
  multiLine: true,
);
final _enumDeclaration = RegExp(r'^enum\s+([A-Za-z_]\w*)', multiLine: true);
final ownerDeclaration = RegExp(
  r'^(?:abstract\s+|final\s+|sealed\s+|base\s+|interface\s+|mixin\s+)*'
  r'(?:class|mixin|enum|extension type)\s+([A-Za-z_][A-Za-z0-9_]*)',
);

final _memberModifiers = RegExp(
  r'^\s*(?:@\w+(?:\s*\((?:[^()]|\([^()]*\))*\))?\s*|static\s+|final\s+'
  r'|late\s+|const\s+|external\s+|abstract\s+|covariant\s+|factory\s+)*',
);
final _continuationLine = RegExp(r'^\s*[)\]}:]');
final _parameterList = RegExp(r'(\w+)\s*(?:<[^<>]*>)?\s*\(');
final _trailingIdentifier = RegExp(r'([A-Za-z_][A-Za-z0-9_]*)\s*$');
final enumValue = RegExp(r'^  ([a-z]\w*)\s*[,;(]');
final _supertypeClause = RegExp(r'\b(?:extends|implements|with)\s+([\w\s,]+)');
final _supertypeName = RegExp(r'\b([A-Z]\w+)');
final _word = RegExp(r'[A-Za-z_]\w*');

// ---------------------------------------------------------------------------
// Source blanking
// ---------------------------------------------------------------------------

/// [source] with its triple-quoted strings emptied.
String withoutMultilineStrings(String source) => source
    .replaceAll(RegExp(r"'''[\s\S]*?'''"), "''")
    .replaceAll(RegExp(r'"""[\s\S]*?"""'), '""');

/// [source] with its block comments emptied, line breaks kept. A `/*` opens
/// a comment only where Dart opens one: not inside a `//` line and not
/// inside a string literal.
String withoutBlockComments(String source) {
  final out = StringBuffer();
  var i = 0;
  final n = source.length;
  while (i < n) {
    final c = source[i];
    final next = i + 1 < n ? source[i + 1] : '';
    if (c == '/' && next == '/') {
      var end = source.indexOf('\n', i);
      if (end < 0) end = n;
      out.write(source.substring(i, end));
      i = end;
      continue;
    }
    if (c == '/' && next == '*') {
      final close = source.indexOf('*/', i + 2);
      final end = close < 0 ? n : close + 2;
      out.write('\n' * '\n'.allMatches(source.substring(i, end)).length);
      i = end;
      continue;
    }
    if (c == "'" || c == '"') {
      final raw = i > 0 && source[i - 1] == 'r';
      final triple = source.startsWith(c * 3, i);
      final quote = triple ? c * 3 : c;
      var j = i + quote.length;
      while (j < n) {
        if (!raw && source[j] == r'\') {
          j += 2;
          continue;
        }
        if (source.startsWith(quote, j)) {
          j += quote.length;
          break;
        }
        if (!triple && source[j] == '\n') break;
        j++;
      }
      if (j > n) j = n;
      out.write(source.substring(i, j));
      i = j;
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

/// [line] without its `//` comment (a `//` inside a string is no comment).
String withoutLineComment(String line) {
  String? quote;
  var i = 0;
  while (i < line.length) {
    final c = line[i];
    if (quote != null) {
      if (c == r'\') {
        i += 2;
        continue;
      }
      if (c == quote) quote = null;
    } else if (c == "'" || c == '"') {
      quote = c;
    } else if (c == '/' && i + 1 < line.length && line[i + 1] == '/') {
      return line.substring(0, i);
    }
    i++;
  }
  return line;
}

int _declarationEnd(String line) {
  var depth = 0;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (c == '(' || c == '[') {
      depth++;
    } else if (c == ')' || c == ']') {
      depth--;
    } else if (depth == 0) {
      if (c == '{') return i;
      if (c != '=') continue;
      final previous = i > 0 ? line[i - 1] : '';
      final next = i + 1 < line.length ? line[i + 1] : '';
      // An empty `previous` counts, as the suite's parser has it: a line
      // that opens with `=` is no declaration's end.
      if ('=!<>'.contains(previous) || next == '=') {
        continue;
      }
      return i;
    }
  }
  return line.length;
}

String _withoutTypeArguments(String text) {
  String? previous;
  while (previous != text) {
    previous = text;
    text = text.replaceAll(RegExp(r'<[^<>]*>'), '');
  }
  return text;
}

// ---------------------------------------------------------------------------
// Declarations
// ---------------------------------------------------------------------------

Set<String> _names(RegExp pattern, String text) => {
  for (final m in pattern.allMatches(text))
    if (!m[1]!.startsWith('_')) m[1]!,
};

/// The public free functions and getters [source] declares.
Set<String> declaredFunctions(String source) {
  final s = withoutMultilineStrings(source);
  return {
    ..._names(functionDeclaration, s),
    ..._names(recordFunctionDeclaration, s),
    ..._names(getterDeclaration, s),
  };
}

/// The public types, functions and getters [source] declares.
Set<String> declaredApi(String source) => {
  ..._names(typeDeclaration, withoutMultilineStrings(source)),
  ...declaredFunctions(source),
};

/// [declaredApi] and the public `const` / `final` variables.
Set<String> declaredNames(String source) => {
  ...declaredApi(source),
  ..._names(variableDeclaration, withoutMultilineStrings(source)),
};

/// The public enums [source] declares.
Set<String> declaredEnums(String source) =>
    _names(_enumDeclaration, withoutMultilineStrings(source));

/// The member a class-body line declares (indented two spaces), or null.
String? memberNameOf(String rawLine) {
  if (!rawLine.startsWith('  ') || rawLine.startsWith('   ')) return null;
  final line = withoutLineComment(rawLine).trimRight();
  if (_continuationLine.hasMatch(line)) return null;
  var head = line.substring(0, _declarationEnd(line));
  final prefix = _memberModifiers.firstMatch(head);
  head = head.substring(prefix?.end ?? 0);
  for (final m in _parameterList.allMatches(head)) {
    if (m[1] != 'Function') return m[1];
  }
  var remainder = head.trimRight();
  if (remainder.endsWith(';')) {
    remainder = remainder.substring(0, remainder.length - 1).trimRight();
  }
  return _trailingIdentifier.firstMatch(remainder)?[1];
}

/// A type the modules declare, with its members and supertypes.
class ModuleDeclaration {
  ModuleDeclaration(this.name);
  final String name;
  final Set<String> members = {};
  final Set<String> supertypes = {};
}

/// Reads the source of the files of one package: a file that forwards to
/// another package's file is read as that file.
class _Sources {
  _Sources(this.packageDirs);

  /// Package name -> folder: the package itself and its `alsoFrom`.
  final Map<String, String> packageDirs;

  static final _forward = RegExp(
    r'''^export\s+'package:([A-Za-z0-9_]+)/([^']+)'\s*;\s*$''',
  );

  /// The file holding the declarations of [path].
  String moduleSource(String path) {
    final String text;
    try {
      text = File(path).readAsStringSync();
    } on FileSystemException {
      return path;
    }
    final code = [
      for (final l in text.split('\n'))
        if (l.trim().isNotEmpty && !l.trimLeft().startsWith('//')) l,
    ];
    if (code.length != 1) return path;
    final m = _forward.firstMatch(code.single.trim());
    if (m == null) return path;
    final dir = packageDirs[m[1]];
    if (dir == null) return path;
    final target = p.join(dir, 'lib', m[2]);
    return File(target).existsSync() ? target : path;
  }

  String read(String path) {
    try {
      return File(moduleSource(path)).readAsStringSync();
    } on FileSystemException {
      return '';
    } on FormatException {
      return '';
    }
  }
}

/// Every type declared under [root] with its members and supertypes.
Map<String, ModuleDeclaration> _parseDeclarations(
  String root,
  _Sources sources,
) {
  final declarations = <String, ModuleDeclaration>{};
  final dir = Directory(root);
  if (!dir.existsSync()) return declarations;
  final files = [
    for (final f in dir.listSync(recursive: true, followLinks: false))
      if (f is File &&
          f.path.endsWith('.dart') &&
          !f.path.endsWith('.reflection.dart') &&
          !f.path.endsWith('.g.dart'))
        f.path,
  ]..sort();
  for (final path in files) {
    final source = withoutBlockComments(
      withoutMultilineStrings(sources.read(path)),
    );
    ModuleDeclaration? current;
    final header = <String>[];
    for (final line in source.split('\n')) {
      if (line.trimLeft().startsWith('///')) continue;
      if (header.isNotEmpty) {
        header.add(line);
        if (!line.contains('{') && !line.contains(';')) continue;
        _readSupertypes(current, header.join(' '));
        header.clear();
        continue;
      }
      final declared = ownerDeclaration.firstMatch(line);
      if (declared != null) {
        final name = declared[1]!;
        current = declarations.putIfAbsent(name, () => ModuleDeclaration(name));
        if (line.contains('{')) {
          _readSupertypes(current, line);
        } else {
          header.add(line);
        }
        continue;
      }
      if (current == null) continue;
      if (line.isNotEmpty && !line.startsWith(' ')) {
        current = null;
        continue;
      }
      final member = memberNameOf(line);
      if (member != null) current.members.add(member);
      final value = enumValue.firstMatch(line);
      if (value != null) current.members.add(value[1]!);
    }
  }
  return declarations;
}

void _readSupertypes(ModuleDeclaration? current, String text) {
  if (current == null) return;
  final clause = _supertypeClause.firstMatch(_withoutTypeArguments(text));
  if (clause != null) {
    current.supertypes.addAll([
      for (final m in _supertypeName.allMatches(clause[1]!)) m[1]!,
    ]);
  }
}

// ---------------------------------------------------------------------------
// Summaries
// ---------------------------------------------------------------------------

/// The text of [summary]'s Source list, or null: from the `Source:` line to
/// the first blank line after it; when that paragraph names no `.dart` file,
/// the block after it (a bulleted list or a table) as well.
String? sourceListSpan(String summary) {
  final start = RegExp(r'^Sources?:', multiLine: true).firstMatch(summary);
  if (start == null) return null;
  final lines = summary.substring(start.start).split('\n');
  final blocks = <List<String>>[[]];
  for (final line in lines) {
    if (line.trim().isNotEmpty) {
      blocks.last.add(line);
    } else if (blocks.last.isNotEmpty) {
      if (blocks.length == 2) break;
      if (RegExp(
        r'`(?:lib/src/[^`]*|[^/`]+)\.dart`',
      ).hasMatch(blocks.first.join('\n'))) {
        break;
      }
      blocks.add([]);
    }
  }
  return [...blocks.first, if (blocks.length > 1) ...blocks[1]].join('\n');
}

RegExp _sourceEntry(String layer) {
  final prefix = layer.isEmpty ? 'lib/src/' : 'lib/src/$layer/';
  return RegExp(
    '`(?:${RegExp.escape(prefix)}([^/`]+)/)?((?!lib/)(?:[^/`]+/)*[^/`]+\\.dart)`',
  );
}

/// The `<module>/<file>` entries of [summary]'s Source list, or null.
List<String>? sourceListOf(String summary, String layer) {
  final span = sourceListSpan(summary);
  if (span == null) return null;
  final entries = <String>[];
  String? module;
  for (final m in _sourceEntry(layer).allMatches(span)) {
    module = m[1] ?? module;
    if (module != null) entries.add('$module/${m[2]}');
  }
  return entries;
}

/// The Source entries of the module of the files straight under the layer.
List<String>? topLevelSourceListOf(
  String summary,
  String layer,
  String module,
) {
  final span = sourceListSpan(summary);
  if (span == null) return null;
  final prefix = layer.isEmpty ? 'lib/src/' : 'lib/src/$layer/';
  return [
    for (final m in RegExp(
      '`${RegExp.escape(prefix)}([^/`]+\\.dart)`',
    ).allMatches(span))
      '$module/${m[1]}',
  ];
}

/// The Source entries written as a bare file name.
List<String> abbreviatedEntries(String summary, String layer) {
  final span = sourceListSpan(summary);
  if (span == null) return const [];
  return [
    for (final m in _sourceEntry(layer).allMatches(span))
      if (m[1] == null) m[2]!,
  ];
}

String _withoutGenerics(String title) =>
    title.replaceAll(RegExp(r'&lt;.*&gt;|<[^<>]*>'), '').trim();

/// The titles of [summary]'s headings of level 2 to 6, type arguments left
/// out.
Set<String> headingNames(String summary) => {
  for (final m in RegExp(
    r'^#{2,6}\s+(.*?)\s*$',
    multiLine: true,
  ).allMatches(summary))
    _withoutGenerics(m[1]!),
};

/// Every name [summary] gives: its headings and the identifiers of its code
/// spans outside fences.
Set<String> namesIn(String summary) {
  final prose = summary.replaceAll(
    RegExp(r'^```[\s\S]*?^```', multiLine: true),
    '',
  );
  return {
    ...headingNames(summary),
    for (final span in RegExp(r'`([^`\n]+)`').allMatches(prose))
      for (final m in _word.allMatches(span[1]!)) m[0]!,
  };
}

/// The body of [summary]'s `## <title>` section, or null.
String? section(String summary, String title) {
  final heading = RegExp(
    '^## ${RegExp.escape(title)}\$',
    multiLine: true,
  ).firstMatch(summary);
  if (heading == null) return null;
  final rest = summary.substring(heading.end);
  final next = RegExp(r'^## ', multiLine: true).firstMatch(rest);
  return next == null ? rest : rest.substring(0, next.start);
}

/// The names the first column of the Global Functions table gives, or null
/// when the section is missing.
List<String>? globalFunctionNames(String summary) {
  final body = section(summary, 'Global Functions and Constants');
  if (body == null) return null;
  final names = <String>[];
  for (final line in body.split('\n')) {
    if (!line.startsWith('|')) continue;
    final cells = line.split('|');
    if (cells.length < 2) continue;
    final cell = cells[1];
    if (cell.contains('---')) continue;
    names.addAll([
      for (final m in RegExp(r'`([A-Za-z_]\w*)').allMatches(cell)) m[1]!,
    ]);
  }
  return names;
}

/// Whether [index] names [api] in a code span.
bool indexNames(String index, String api) =>
    RegExp('`${RegExp.escape(api)}[<`]').hasMatch(index);

/// `(type, words)` for every class section of one summary.
List<(String, Set<String>)> _classSections(
  List<String> lines,
  Map<String, ModuleDeclaration> declarations,
) {
  final heading = RegExp(r'^#{2,6}\s+(.*?)\s*$');
  final sections = <(String, Set<String>)>[];
  Set<String>? current;
  for (final line in lines) {
    final title = heading.firstMatch(line);
    if (title != null) {
      final text = title[1]!;
      if (_memberSectionHeadings.contains(
        text.replaceFirst(_memberSectionQualifier, ''),
      )) {
        continue;
      }
      final typeName = _withoutGenerics(text);
      if (RegExp(r'^[A-Z]\w*$').hasMatch(typeName) &&
          declarations.containsKey(typeName)) {
        current = {};
        sections.add((typeName, current));
      } else {
        current = null;
      }
      continue;
    }
    current?.addAll([for (final m in _word.allMatches(line)) m[0]!]);
  }
  return sections;
}

// ---------------------------------------------------------------------------
// The package
// ---------------------------------------------------------------------------

/// A package's modules as its reference documents them.
class ApiReferencePackage {
  ApiReferencePackage(
    this.dir,
    this.name,
    this.layout, {
    Map<String, String> alsoFrom = const {},
  }) : _alsoFrom = alsoFrom,
       _sources = _Sources({name: dir, ...alsoFrom});

  /// The package folder, absolute.
  final String dir;
  final String name;
  final ApiModuleLayout layout;

  /// Packages whose code this one re-exports and documents: name -> folder.
  final Map<String, String> _alsoFrom;
  final _Sources _sources;

  String get modulesRoot => layout.layer.isEmpty
      ? p.join(dir, 'lib', 'src')
      : p.join(dir, 'lib', 'src', layout.layer);

  String get reference => p.join(dir, 'doc', 'api');

  String? get topLevelModule =>
      layout.layer.isEmpty ? layout.topLevelModule : null;

  String moduleDir(String module) =>
      module == topLevelModule ? modulesRoot : p.join(modulesRoot, module);

  /// The module folders, and the top-level module when there is one.
  List<String> modules() {
    final root = Directory(modulesRoot);
    final found = <String>[
      if (root.existsSync())
        for (final e in root.listSync())
          if (e is Directory) p.basename(e.path),
      ?topLevelModule,
    ]..sort();
    return found;
  }

  List<String>? _libraries;

  /// The text of every public library: each `lib/*.dart`, and those of each
  /// package of `alsoFrom` a library of this package re-exports.
  List<String> libraries() => _libraries ??= () {
    List<String> librariesOf(String folder) {
      final lib = Directory(p.join(folder, 'lib'));
      if (!lib.existsSync()) return const [];
      final files = [
        for (final f in lib.listSync())
          if (f is File && f.path.endsWith('.dart')) f.path,
      ]..sort();
      return [for (final f in files) File(f).readAsStringSync()];
    }

    final own = librariesOf(dir);
    return [
      ...own,
      for (final MapEntry(key: other, value: folder) in _alsoFrom.entries)
        if (own.any((t) => t.contains("export 'package:$other/")))
          ...librariesOf(folder),
    ];
  }();

  /// The names a library hides on an export.
  Set<String> hidden() => {
    for (final library in libraries())
      for (final m in RegExp(
        r"^export\s+'[^']+'\s+hide\s+([\w\s,]+);",
        multiLine: true,
      ).allMatches(library))
        for (final n in m[1]!.split(','))
          if (n.trim().isNotEmpty) n.trim(),
  };

  Map<String, List<String>>? _exports;

  /// The files the libraries export, by module: `<file>` relative to the
  /// module folder.
  Map<String, List<String>> exports() => _exports ??= () {
    final prefix = layout.layer.isEmpty ? 'src/' : 'src/${layout.layer}/';
    final pattern = RegExp(
      "^export '${RegExp.escape(prefix)}([^/']+)/([^']+)'",
      multiLine: true,
    );
    final top = RegExp(
      "^export '${RegExp.escape(prefix)}([^/']+\\.dart)'",
      multiLine: true,
    );
    final found = <String, List<String>>{};
    void add(String module, String file) {
      for (final reached in _reexported(module, file, {})) {
        final list = found.putIfAbsent(module, () => []);
        if (!list.contains(reached)) list.add(reached);
      }
    }

    for (final library in libraries()) {
      for (final m in pattern.allMatches(library)) {
        add(m[1]!, m[2]!);
      }
      final module = topLevelModule;
      if (module == null) continue;
      for (final m in top.allMatches(library)) {
        add(module, m[1]!);
      }
    }
    return found;
  }();

  /// [file] and every module file it re-exports or parts, transitively; a
  /// conditional export reaches every alternative.
  List<String> _reexported(String module, String file, Set<String> seen) {
    if (!seen.add(file)) return const [];
    final reached = [file];
    final path = p.join(moduleDir(module), file);
    if (!File(path).existsSync()) return reached;
    final source = withoutBlockComments(_sources.read(path));
    for (final d in RegExp(
      r'^(?:export|part(?!\s+of\b))\s+([^;]*);',
      multiLine: true,
    ).allMatches(source)) {
      for (final t in RegExp(r"'([^']+\.dart)'").allMatches(d[1]!)) {
        final target = t[1]!;
        if (target.startsWith('package:') || target.startsWith('dart:')) {
          continue;
        }
        final inside = p.posix.normalize(
          p.posix.join(p.posix.dirname(file), target),
        );
        if (inside.startsWith('../')) continue;
        reached.addAll(_reexported(module, inside, seen));
      }
    }
    return reached;
  }

  /// What [scan] finds over [files] of [module].
  Set<String> over(
    String module,
    List<String> files,
    Set<String> Function(String) scan,
  ) => {
    for (final file in files)
      if (File(p.join(moduleDir(module), file)).existsSync())
        ...scan(_sources.read(p.join(moduleDir(module), file))),
  };

  Map<String, ModuleDeclaration> declarations() =>
      _parseDeclarations(modulesRoot, _sources);
}

/// The module checks of [package]'s reference.
List<ApiReferenceFinding> checkApiReferenceModules(
  ApiReferencePackage package,
) {
  final faults = <ApiReferenceFinding>[];
  const api = 'doc/api';
  if (!Directory(package.reference).existsSync()) {
    return [
      const ApiReferenceFinding(
        'no-reference',
        "no doc/api/: the package's API is documented nowhere a reader can "
            'look it up',
      ),
    ];
  }
  final modules = package.modules();
  final exports = package.exports();
  final summaries = [
    for (final f in Directory(package.reference).listSync())
      if (f is File &&
          RegExp(r'^api_summary_.+\.md$').hasMatch(p.basename(f.path)))
        p
            .basename(f.path)
            .substring('api_summary_'.length, p.basename(f.path).length - 3),
  ]..sort();
  final indexFile = File(p.join(package.reference, 'api_summary_index.md'));
  final index = indexFile.existsSync() ? indexFile.readAsStringSync() : '';
  if (index.isEmpty) {
    faults.add(
      const ApiReferenceFinding(
        'no-index',
        'no doc/api/api_summary_index.md',
        file: '$api/api_summary_index.md',
      ),
    );
  }
  final declarations = package.declarations();

  for (final name in summaries) {
    if (name != 'index' && !modules.contains(name)) {
      faults.add(
        ApiReferenceFinding(
          'orphan-summary',
          'api_summary_$name.md documents no module',
          file: '$api/api_summary_$name.md',
          subject: name,
        ),
      );
    }
  }

  final hidden = package.hidden();
  for (final module in modules) {
    final files = [...?exports[module]]..sort();
    final file = '$api/api_summary_$module.md';
    final path = p.join(package.dir, file);
    if (!File(path).existsSync()) {
      if (files.isNotEmpty) {
        faults.add(
          ApiReferenceFinding(
            'no-summary',
            'module $module: no api_summary_$module.md',
            file: file,
            subject: module,
          ),
        );
      }
      continue;
    }
    if (index.isNotEmpty && !index.contains('api_summary_$module.md')) {
      faults.add(
        ApiReferenceFinding(
          'index-link',
          'the index does not link api_summary_$module.md',
          file: '$api/api_summary_index.md',
          subject: module,
        ),
      );
    }
    final summary = File(path).readAsStringSync();
    final layer = package.layout.layer;
    final listed = module == package.topLevelModule
        ? topLevelSourceListOf(summary, layer, module)
        : sourceListOf(summary, layer);
    if (listed == null) {
      faults.add(
        ApiReferenceFinding(
          'source',
          'module $module: no Source: line',
          file: file,
          subject: module,
        ),
      );
    } else {
      final exported = [for (final f in files) '$module/$f'];
      for (final f in exported) {
        if (!listed.contains(f)) {
          faults.add(
            ApiReferenceFinding(
              'source',
              'module $module: the Source list omits $f',
              file: file,
              subject: f,
            ),
          );
        }
      }
      for (final f in listed) {
        if (!exported.contains(f)) {
          faults.add(
            ApiReferenceFinding(
              'source',
              'module $module: the Source list names $f, which no library '
                  'exports',
              file: file,
              subject: f,
            ),
          );
        }
      }
      if (module != package.topLevelModule) {
        for (final bare in abbreviatedEntries(summary, layer)) {
          faults.add(
            ApiReferenceFinding(
              'source',
              'module $module: the Source entry `$bare` is a bare file name, '
                  'not a path',
              file: file,
              subject: bare,
            ),
          );
        }
      }
    }

    final apiNames =
        package.over(module, files, declaredApi).difference(hidden).toList()
          ..sort();
    if (index.isNotEmpty) {
      for (final name in apiNames) {
        if (!indexNames(index, name)) {
          faults.add(
            ApiReferenceFinding(
              'index',
              'module $module: the index never names `$name`',
              file: '$api/api_summary_index.md',
              subject: name,
            ),
          );
        }
      }
    }
    final named = namesIn(summary);
    for (final name in apiNames) {
      if (!named.contains(name)) {
        faults.add(
          ApiReferenceFinding(
            'unnamed',
            'module $module: the summary never names `$name`',
            file: file,
            subject: name,
          ),
        );
      }
    }

    final functions =
        package
            .over(module, files, declaredFunctions)
            .difference(hidden)
            .toList()
          ..sort();
    final listedFunctions = globalFunctionNames(summary);
    // A function may have a subsection of its own (`### name` with its
    // signature in a fence): it lists the function as surely as a row.
    final body = section(summary, 'Global Functions and Constants');
    final subsections = body == null
        ? const <String>{}
        : {
            for (final m in RegExp(
              r'^###\s+`?([A-Za-z_]\w*)`?\s*(?:\(.*\))?\s*$',
              multiLine: true,
            ).allMatches(body))
              m[1]!,
          };
    if (listedFunctions == null) {
      faults.add(
        ApiReferenceFinding(
          'functions',
          "module $module: no '## Global Functions and Constants' section",
          file: file,
          subject: module,
        ),
      );
    } else {
      for (final name in functions) {
        if (!listedFunctions.contains(name) && !subsections.contains(name)) {
          faults.add(
            ApiReferenceFinding(
              'functions',
              'module $module: Global Functions omits `$name`',
              file: file,
              subject: name,
            ),
          );
        }
      }
      final every = package.over(module, files, declaredNames);
      for (final name in listedFunctions) {
        if (!every.contains(name)) {
          faults.add(
            ApiReferenceFinding(
              'functions',
              'module $module: Global Functions names `$name`, which is not '
                  'declared',
              file: file,
              subject: name,
            ),
          );
        }
      }
    }

    final enums = package.over(module, files, declaredEnums).toList()..sort();
    final headings = headingNames(summary);
    for (final name in enums) {
      if (!headings.contains(name)) {
        faults.add(
          ApiReferenceFinding(
            'enums',
            'module $module: enum `$name` has no section',
            file: file,
            subject: name,
          ),
        );
      }
    }
    final enumSection = section(summary, 'Enums');
    if (enumSection != null) {
      final mentioned = {for (final m in _word.allMatches(enumSection)) m[0]!};
      for (final name in enums) {
        if (!mentioned.contains(name)) {
          faults.add(
            ApiReferenceFinding(
              'enums',
              'module $module: the Enums section leaves out `$name`',
              file: file,
              subject: name,
            ),
          );
        }
      }
      for (final m in RegExp(
        r'^###\s+(.*?)\s*$',
        multiLine: true,
      ).allMatches(enumSection)) {
        final name = _withoutGenerics(m[1]!);
        if (!enums.contains(name)) {
          faults.add(
            ApiReferenceFinding(
              'enums',
              'module $module: the Enums section heads `$name`, which is not '
                  'an exported enum',
              file: file,
              subject: name,
            ),
          );
        }
      }
    }
  }

  faults.addAll(memberFaults(package, declarations));
  return faults;
}

/// The members a class section never names (nor an ancestor's section), for
/// every class some summary gives a section.
List<ApiReferenceFinding> memberFaults(
  ApiReferencePackage package,
  Map<String, ModuleDeclaration> declarations,
) {
  final mentions = <String, Set<String>>{};
  final sectioned = <(String, String)>[];
  final files = [
    for (final f in Directory(package.reference).listSync())
      if (f is File &&
          RegExp(r'^api_summary_.+\.md$').hasMatch(p.basename(f.path)))
        f.path,
  ]..sort();
  for (final path in files) {
    for (final (type, words) in _classSections(
      File(path).readAsStringSync().split('\n'),
      declarations,
    )) {
      mentions.putIfAbsent(type, () => {}).addAll(words);
      sectioned.add((p.basename(path), type));
    }
  }

  bool mentioned(String type, String member, Set<String> seen) {
    if (!seen.add(type)) return false;
    if (mentions[type]?.contains(member) ?? false) return true;
    return (declarations[type]?.supertypes ?? const <String>{}).any(
      (parent) => mentioned(parent, member, seen),
    );
  }

  final faults = <ApiReferenceFinding>[];
  final reported = <String>{};
  for (final (file, type) in sectioned) {
    if (!reported.add(type)) continue;
    for (final member in declarations[type]!.members.toList()..sort()) {
      if (member.startsWith('_') ||
          member == type ||
          universalMembers.contains(member)) {
        continue;
      }
      if (!mentioned(type, member, {})) {
        faults.add(
          ApiReferenceFinding(
            'members',
            '`$type` section never names its member `$member`',
            file: 'doc/api/$file',
            subject: '$type.$member',
          ),
        );
      }
    }
  }
  return faults;
}
