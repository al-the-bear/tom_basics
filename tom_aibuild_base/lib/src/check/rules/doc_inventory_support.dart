/// What the document inventory rules share (`docs.overview-types`,
/// `docs.class-inventory`, `docs.test-inventory`, `docs.kinds`,
/// `docs.module-dependencies`, `docs.dependencies`): finding a package by
/// name, reading a forwarding library as the file it forwards to, the
/// workspace's top-level declarations with their kinds, comment blanking, and
/// Markdown table cells.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The packages the package in [packageDir] resolves, name -> root folder
/// (absolute), from its `.dart_tool/package_config.json`; empty without a
/// resolution. Kept per isolate while the file is unchanged.
Map<String, String> resolvedPackages(String packageDir) {
  final config = File(p.join(packageDir, '.dart_tool', 'package_config.json'));
  final FileStat stat;
  try {
    stat = config.statSync();
  } on FileSystemException {
    return const {};
  }
  if (stat.type == FileSystemEntityType.notFound) return const {};
  return _resolved.putIfAbsent(
    '$packageDir|${stat.modified.microsecondsSinceEpoch}',
    () {
      try {
        final json = jsonDecode(config.readAsStringSync()) as Map;
        final out = <String, String>{};
        for (final pkg in (json['packages'] as List? ?? const [])) {
          if (pkg is! Map) continue;
          final root = '${pkg['rootUri']}';
          final uri = config.uri.resolve(root.endsWith('/') ? root : '$root/');
          if (uri.scheme != 'file') continue;
          out['${pkg['name']}'] = p.normalize(uri.toFilePath());
        }
        return out;
      } on Object {
        return const {};
      }
    },
  );
}

final Map<String, Map<String, String>> _resolved = {};
final Map<String, String?> _found = {};

/// The folder of the package (or package folder) [name] as a document names
/// it (`tom_core_server/lib/src/...`): [packageDir] itself when its folder
/// or pubspec carries the name; else a package it resolves; else a folder of
/// that name holding a `pubspec.yaml` at most three levels below the folder
/// that holds [packageDir]'s repository (its sibling repositories, a samples
/// folder), else the first folder of that name there without one (a folder
/// of packages, `tom_core_samples`). Null when none is found.
String? packageNamed(String name, String packageDir) {
  if (p.basename(packageDir) == name || pubspecName(packageDir) == name) {
    return packageDir;
  }
  final resolved = resolvedPackages(packageDir)[name];
  if (resolved != null && Directory(resolved).existsSync()) return resolved;
  final top = p.dirname(repositoryRoot(packageDir));
  return _found.putIfAbsent('$top|$name', () {
    var level = [top];
    String? plain;
    for (var depth = 0; depth < 3; depth++) {
      final next = <String>[];
      for (final dir in level) {
        final List<FileSystemEntity> entries;
        try {
          entries = Directory(dir).listSync(followLinks: false)
            ..sort((a, b) => a.path.compareTo(b.path));
        } on FileSystemException {
          continue;
        }
        for (final e in entries) {
          if (e is! Directory) continue;
          final base = p.basename(e.path);
          if (base.startsWith('.') || base == 'ztmp' || base == 'build') {
            continue;
          }
          if (base == name) {
            if (File(p.join(e.path, 'pubspec.yaml')).existsSync()) {
              return e.path;
            }
            plain ??= e.path;
          }
          next.add(e.path);
        }
      }
      level = next;
    }
    return plain;
  });
}

/// The folder holding the git repository [dir] lies in (the nearest folder
/// with a `.git`); [dir] itself when none does.
String repositoryRoot(String dir) {
  var d = p.normalize(dir);
  while (true) {
    if (FileSystemEntity.typeSync(p.join(d, '.git')) !=
        FileSystemEntityType.notFound) {
      return d;
    }
    final parent = p.dirname(d);
    if (parent == d) return p.normalize(dir);
    d = parent;
  }
}

/// The `name:` of the pubspec in [dir], or null.
String? pubspecName(String dir) {
  final f = File(p.join(dir, 'pubspec.yaml'));
  if (!f.existsSync()) return null;
  return RegExp(
    r'''^name:\s*['"]?([A-Za-z0-9_]+)''',
    multiLine: true,
  ).firstMatch(f.readAsStringSync())?.group(1);
}

/// A library that only forwards to another package's file: one `export` of
/// a `package:<name>/src/...` URI and nothing else but comments.
final _forward = RegExp(r'''^export\s+'package:(\w+)/(src/[^']+)';\s*$''');

/// The file [path] forwards to when it is a forwarding library (a package
/// keeps a file at each path whose code moved to another package, so the
/// library keeps its URI), found from [packageDir]; else [path] itself.
String moduleSource(String path, String packageDir) {
  final String text;
  try {
    text = File(path).readAsStringSync();
  } on Object {
    return path;
  }
  final code = [
    for (final line in const LineSplitter().convert(text))
      if (line.trim().isNotEmpty && !line.trimLeft().startsWith('//')) line,
  ];
  if (code.length != 1) return path;
  final m = _forward.firstMatch(code.single);
  if (m == null) return path;
  final pkg = packageNamed(m[1]!, packageDir);
  if (pkg == null) return path;
  final target = p.join(pkg, 'lib', m[2]);
  return File(target).existsSync() ? target : path;
}

/// [source] with `//` and `/* */` comments blanked (a comment's line break
/// kept): a dartdoc sentence at column zero is no declaration.
String withoutComments(String source) {
  final out = StringBuffer();
  var i = 0;
  while (i < source.length) {
    if (source.startsWith('//', i)) {
      while (i < source.length && source[i] != '\n') {
        i++;
      }
      out.write('\n');
      if (i < source.length) i++;
      continue;
    }
    if (source.startsWith('/*', i)) {
      final end = source.indexOf('*/', i + 2);
      i = end < 0 ? source.length : end + 2;
      continue;
    }
    out.write(source[i]);
    i++;
  }
  return out.toString();
}

/// The cells of a Markdown table row, trimmed, the outer pipes dropped.
List<String> rowCells(String row) {
  final parts = [for (final c in row.split('|')) c.trim()];
  return parts.length < 2 ? const [] : parts.sublist(1, parts.length - 1);
}

/// A `| --- | :---: |` rule line.
bool isTableRule(String line) {
  final cells = rowCells(line.trim());
  return cells.isNotEmpty &&
      cells.every((c) => c.isNotEmpty && RegExp(r'^[-:]+$').hasMatch(c));
}

/// A public top-level type declaration at column zero and its modifiers, as
/// `kind` (the modifiers and keyword verbatim, in source order) and `name`.
final declarationLine = RegExp(
  r'^(?<kind>'
  r'(?:abstract\s+)?(?:base\s+|final\s+|sealed\s+|interface\s+)*'
  r'(?:mixin\s+)?class'
  r'|enum|mixin|extension\s+type|extension|typedef'
  r')\s+(?<name>\w+)',
);

const _returnType = r'[\w<>?\[\]][\w<>,\s?\[\]]*';
final _function = RegExp('^$_returnType\\s(?<name>\\w+)\\(');
final _getter = RegExp('^$_returnType\\sget\\s+(?<name>\\w+)\\s*(?:=>|\\{)');
final _constant = RegExp(
  r'^(?<modifier>const|final)\s+'
  r'(?:(?<type>[A-Za-z_]\w*(?:<[^>=]*>)?\??)\s+)?'
  r'(?<name>\w+)\s*=\s*(?<value>.+?);\s*$',
);
final _literalTypes = <(RegExp, String)>[
  (RegExp(r'''^r?\'\'\'|^r?"""|^r?'|^r?"'''), 'String'),
  (RegExp(r'^(?:true|false)$'), 'bool'),
  (
    RegExp(r'^[+-]?\d[\d_]*\.\d|^[+-]?\d[\d_]*e[+-]?\d', caseSensitive: false),
    'double',
  ),
  (RegExp(r'^[+-]?(?:0x[0-9a-f_]+|\d[\d_]*)$', caseSensitive: false), 'int'),
];

/// The kind of one line's public top-level declaration, as a kind table
/// writes it: a type's modifiers and keyword (`abstract interface class`),
/// `const String` / `final int` for a constant whose type is written or read
/// off its literal, `getter`, `function`; null for anything else.
(String, String)? declarationOf(String line) {
  final d = declarationLine.firstMatch(line);
  if (d != null) {
    return (
      d.namedGroup('name')!,
      d.namedGroup('kind')!.split(RegExp(r'\s+')).join(' '),
    );
  }
  final c = _constant.firstMatch(line);
  if (c != null) {
    final type = c.namedGroup('type');
    if (type != null) {
      return (c.namedGroup('name')!, '${c.namedGroup('modifier')} $type');
    }
    final value = c.namedGroup('value')!.trim();
    for (final (pattern, inferred) in _literalTypes) {
      if (pattern.hasMatch(value)) {
        return (c.namedGroup('name')!, '${c.namedGroup('modifier')} $inferred');
      }
    }
    return null;
  }
  final g = _getter.firstMatch(line);
  if (g != null) return (g.namedGroup('name')!, 'getter');
  final f = _function.firstMatch(line);
  if (f != null) return (f.namedGroup('name')!, 'function');
  return null;
}

/// The public top-level declarations of the Dart library code under a set
/// of `lib/` folders, each name with the kind of its first sighting.
class DeclarationKinds {
  DeclarationKinds._(this.kinds, this.typeFiles);

  /// Every public top-level name -> its kind (first sighting).
  final Map<String, String> kinds;

  /// Every public top-level *type* name -> the file declaring it first.
  final Map<String, String> typeFiles;

  /// The declarations of the library code under [libs] (folders, absolute),
  /// read in order: an earlier folder's sighting wins. Kept per isolate.
  static DeclarationKinds of(List<String> libs) =>
      _cache.putIfAbsent(libs.join('|'), () {
        final kinds = <String, String>{};
        final typeFiles = <String, String>{};
        for (final lib in libs) {
          for (final file in _dartFiles(lib)) {
            final String text;
            try {
              text = File(file).readAsStringSync();
            } on Object {
              continue;
            }
            for (final line in text.split('\n')) {
              final d = declarationOf(line);
              if (d == null || d.$1.startsWith('_')) continue;
              kinds.putIfAbsent(d.$1, () => d.$2);
              if (declarationLine.hasMatch(line)) {
                typeFiles.putIfAbsent(d.$1, () => file);
              }
            }
          }
        }
        return DeclarationKinds._(kinds, typeFiles);
      });

  static final Map<String, DeclarationKinds> _cache = {};

  static final _generated = RegExp(
    r'\.(b|g|freezed|mocks|gr|reflection|versioner)\.dart$',
  );

  static List<String> _dartFiles(String lib) {
    final dir = Directory(lib);
    if (!dir.existsSync()) return const [];
    final out = <String>[];
    try {
      for (final e in dir.listSync(recursive: true, followLinks: false)) {
        if (e is File &&
            e.path.endsWith('.dart') &&
            !_generated.hasMatch(e.path)) {
          out.add(e.path);
        }
      }
    } on FileSystemException {
      return out;
    }
    return out..sort();
  }
}

/// The `lib/` folders of the packages below [roots] (absolute folders: the
/// repositories a rule's declarations are read from), each repository's in
/// path order; dot-folders, `build`, `ztmp` and `test` are not entered.
List<String> libFoldersBelow(List<String> roots) {
  final out = <String>[];
  void walk(String dir) {
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(dir).listSync(followLinks: false)
        ..sort((a, b) => a.path.compareTo(b.path));
    } on FileSystemException {
      return;
    }
    if (File(p.join(dir, 'pubspec.yaml')).existsSync() &&
        Directory(p.join(dir, 'lib')).existsSync()) {
      out.add(p.join(dir, 'lib'));
    }
    for (final e in entries) {
      if (e is! Directory) continue;
      final base = p.basename(e.path);
      if (base.startsWith('.') ||
          const {
            'build',
            'ztmp',
            'test',
            'lib',
            'node_modules',
          }.contains(base)) {
        continue;
      }
      walk(e.path);
    }
  }

  for (final r in roots) {
    walk(r);
  }
  return out;
}
