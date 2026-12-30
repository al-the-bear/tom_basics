/// `dart.shipped-imports`: no Dart file a published package ships has a
/// relative `import`, `export` or `part` (`part of`) that resolves outside
/// the package.
///
/// **Why.** A package's archive holds the package directory and nothing
/// above it. A test importing `../../tool/package_gate.dart` loads in the
/// repository, where `tool/` is beside the package, and fails to load from
/// the archive a consumer installs, where it is not. The answer for a file
/// bound to its repository is not to ship it: the package's `.pubignore`
/// names it.
///
/// **What ships.** A package is published unless its pubspec says
/// `publish_to: none`. Its shipped files are its git-tracked files minus
/// what pub leaves out: `.pubignore` when the package has one, else
/// `.gitignore` (pub reads one or the other, never both). Patterns follow
/// gitignore: a pattern holding a slash is anchored to the package
/// directory, one without matches a name at any depth, a trailing slash
/// matches a directory, and the last pattern that matches decides — a `!`
/// pattern re-including what an earlier one left out. A pattern is matched
/// as Python's `fnmatch.fnmatchcase` matches it (`*` crosses `/`).
///
/// `package:` and `dart:` URIs (any URI with a `:`) are a dependency's
/// business and are not checked.
///
/// The port of tom_core's `tool/check_shipped_imports.py`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'rule_process.dart' show dartNatures;
import 'tracked_files.dart';

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// A Dart directive naming a URI; `\s+` crosses line breaks, so a directive
/// whose URI sits on the next line is still read.
/// The URIs the directives of [text] name — `import`, `export`, `part`,
/// `part of` and the configurations of a conditional import — each with its
/// 1-based line. Read from the parsed unit, so a directive quoted in a string
/// (a test that writes a fixture package) is none.
List<(String, int)> directiveUris(String text) {
  final unit = parseString(content: text, throwIfDiagnostics: false).unit;
  final out = <(String, int)>[];
  void add(StringLiteral? literal) {
    final uri = literal?.stringValue;
    if (literal == null || uri == null) return;
    out.add((uri, unit.lineInfo.getLocation(literal.offset).lineNumber));
  }

  for (final d in unit.directives) {
    if (d is NamespaceDirective) {
      add(d.uri);
      for (final c in d.configurations) {
        add(c.uri);
      }
    } else if (d is PartDirective) {
      add(d.uri);
    } else if (d is PartOfDirective) {
      add(d.uri);
    }
  }
  return out;
}

final _publishNone = RegExp(
  r'''^publish_to:\s*['"]?none['"]?\s*$''',
  multiLine: true,
);

/// Whether a pubspec's [text] keeps the package off pub (`publish_to:
/// none`).
bool publishesNowhere(String text) => _publishNone.hasMatch(text);

/// The patterns pub applies at the package root [packageDir]: its
/// `.pubignore`, else its `.gitignore`; blank lines and comments dropped,
/// each line trimmed.
List<String> pubIgnorePatterns(String packageDir) {
  for (final name in const ['.pubignore', '.gitignore']) {
    final file = File(p.join(packageDir, name));
    if (!file.existsSync()) continue;
    return [
      for (final raw in const LineSplitter().convert(
        utf8.decode(file.readAsBytesSync(), allowMalformed: true),
      ))
        if (raw.trim().isNotEmpty && !raw.trim().startsWith('#')) raw.trim(),
    ];
  }
  return const [];
}

/// Whether [patterns] leave [relative] (package-relative, `/`) out: the last
/// pattern that matches decides, a `!` pattern re-including it.
bool pubIgnored(String relative, List<String> patterns) {
  var leftOut = false;
  for (final line in patterns) {
    final negated = line.startsWith('!');
    if (_matches(relative, negated ? line.substring(1) : line)) {
      leftOut = !negated;
    }
  }
  return leftOut;
}

/// Whether the gitignore pattern [raw] (without its `!`) matches
/// [relative].
bool _matches(String relative, String raw) {
  final parts = relative.split('/').where((x) => x.isNotEmpty).toList();
  final directory = raw.endsWith('/');
  var pattern = raw.startsWith('/') ? _strip(raw, both: true) : _strip(raw);
  final anchored = raw.startsWith('/') || pattern.contains('/');
  while (pattern.startsWith('/')) {
    pattern = pattern.substring(1);
  }
  // A directory pattern matches any leading run of the path's parent
  // directories; a file pattern matches the path itself as well.
  final candidates = [
    for (var i = 1; i < parts.length; i++) parts.sublist(0, i),
    if (!directory) parts,
  ];
  final matcher = fnmatchRegExp(pattern);
  for (final candidate in candidates) {
    if (candidate.isEmpty) continue;
    final subject = anchored ? candidate.join('/') : candidate.last;
    if (matcher.hasMatch(subject)) return true;
  }
  return false;
}

/// [s] without its trailing `/`s (and leading ones with [both]).
String _strip(String s, {bool both = false}) {
  var start = 0;
  var end = s.length;
  if (both) {
    while (start < end && s[start] == '/') {
      start++;
    }
  }
  while (end > start && s[end - 1] == '/') {
    end--;
  }
  return s.substring(start, end);
}

/// The regular expression Python's `fnmatch.translate` makes of [pattern],
/// anchored at both ends: `*` any run (`/` included), `?` one character,
/// `[seq]` / `[!seq]` a set, an unclosed `[` a literal; case-sensitive.
RegExp fnmatchRegExp(String pattern) {
  final out = StringBuffer();
  final n = pattern.length;
  var i = 0;
  var lastStar = false;
  while (i < n) {
    final c = pattern[i];
    i++;
    if (c == '*') {
      if (!lastStar) out.write('.*');
      lastStar = true;
      continue;
    }
    lastStar = false;
    if (c == '?') {
      out.write('.');
    } else if (c == '[') {
      var j = i;
      if (j < n && pattern[j] == '!') j++;
      if (j < n && pattern[j] == ']') j++;
      while (j < n && pattern[j] != ']') {
        j++;
      }
      if (j >= n) {
        out.write(r'\[');
        continue;
      }
      var stuff = pattern.substring(i, j);
      if (!stuff.contains('-')) {
        stuff = _setEscape(stuff);
      } else {
        final chunks = <String>[];
        var start = i;
        var k = pattern[i] == '!' ? i + 2 : i + 1;
        while (true) {
          k = k < j ? pattern.indexOf('-', k) : -1;
          if (k < 0 || k >= j) break;
          chunks.add(pattern.substring(start, k));
          start = k + 1;
          k = k + 3;
        }
        final chunk = pattern.substring(start, j);
        if (chunk.isNotEmpty) {
          chunks.add(chunk);
        } else {
          chunks[chunks.length - 1] = '${chunks.last}-';
        }
        // Remove empty ranges: invalid in a regular expression.
        for (var m = chunks.length - 1; m > 0; m--) {
          final before = chunks[m - 1];
          if (before.isNotEmpty &&
              chunks[m].isNotEmpty &&
              before.codeUnitAt(before.length - 1) > chunks[m].codeUnitAt(0)) {
            chunks[m - 1] =
                before.substring(0, before.length - 1) + chunks[m].substring(1);
            chunks.removeAt(m);
          }
        }
        stuff = chunks
            .map((s) => _setEscape(s).replaceAll('-', r'\-'))
            .join('-');
      }
      i = j + 1;
      if (stuff.isEmpty) {
        out.write('(?!)');
      } else if (stuff == '!') {
        out.write('.');
      } else {
        if (stuff.startsWith('!')) {
          stuff = '^${stuff.substring(1)}';
        } else if (stuff.startsWith('^') || stuff.startsWith('[')) {
          stuff = '\\$stuff';
        }
        out.write('[$stuff]');
      }
    } else {
      out.write(RegExp.escape(c));
    }
  }
  return RegExp('^(?:$out)\$', dotAll: true);
}

/// [s] made literal inside a character class: backslashes and `]` escaped.
String _setEscape(String s) => s.replaceAll(r'\', r'\\').replaceAll(']', r'\]');

/// The relative URIs of the Dart [text] of [file] that resolve outside
/// [packageDir], symbolic links resolved as the file system has them.
List<String> escapingUris(String file, String text, String packageDir) {
  final root = _realPath(p.normalize(p.absolute(packageDir)));
  final outside = <String>[];
  for (final (uri, _) in directiveUris(text)) {
    if (uri.contains(':')) continue;
    final target = _realPath(p.join(p.dirname(p.absolute(file)), uri));
    if (target != root && !p.isWithin(root, target)) outside.add(uri);
  }
  return outside;
}

/// [path] with its symbolic links resolved component by component, as
/// Python's `Path.resolve()`: a component that does not exist is taken as
/// written, `..` steps up from what the path resolved to so far.
String _realPath(String path) {
  final parts = p.split(path);
  var current = parts.first;
  for (final part in parts.skip(1)) {
    if (part == '.' || part.isEmpty) continue;
    if (part == '..') {
      current = p.dirname(current);
      continue;
    }
    current = p.join(current, part);
    if (FileSystemEntity.isLinkSync(current)) {
      try {
        current = Link(current).resolveSymbolicLinksSync();
      } on FileSystemException {
        // A dangling link: taken as written.
      }
    }
  }
  return current;
}

/// `dart.shipped-imports`.
class ShippedImportsRule extends CheckRule {
  const ShippedImportsRule();

  @override
  String get id => 'dart.shipped-imports';

  @override
  int get version => 1;

  @override
  String get title => 'A published package ships no import from outside it';

  @override
  String get rationale =>
      'A published archive holds the package directory and nothing above '
      'it: a shipped file whose relative import leaves the package loads in '
      'the repository and fails in the archive a consumer installs '
      '(tom_core\'s tool/check_shipped_imports.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// Which files ship is what git tracks, and a symbolic link may point a
  /// URI anywhere: never cached (one `git ls-files` and a read of the
  /// package's Dart files).
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', '.pubignore', '.gitignore', '**.dart'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'exclude',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Shipped files not checked (package-relative patterns, matched as '
          'the .pubignore lines are). Prefer naming a repository-bound file '
          'in the .pubignore: then it does not ship at all.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final scope = context.scope.path;
    final dir = context.snapshot.absolute(scope);
    final pubspec = File(p.join(dir, 'pubspec.yaml'));
    if (!pubspec.existsSync()) return const [];
    if (publishesNowhere(pubspec.readAsStringSync())) return const [];
    final patterns = pubIgnorePatterns(dir);
    final setting = context.parameters['exclude'];
    final exclude = setting is List
        ? [for (final x in setting) '$x']
        : setting is String
        ? [setting]
        : const <String>[];
    final out = <RuleFinding>[];
    final tracked = gitTrackedFiles(dir, pathspecs: const ['*.dart'])..sort();
    for (final relative in tracked) {
      if (pubIgnored(relative, patterns)) continue;
      if (exclude.isNotEmpty && pubIgnored(relative, exclude)) continue;
      final file = p.join(dir, relative);
      final String text;
      try {
        text = utf8.decode(File(file).readAsBytesSync(), allowMalformed: true);
      } on FileSystemException {
        continue;
      }
      final rootRel = scope.isEmpty ? relative : '$scope/$relative';
      for (final uri in escapingUris(file, text, dir)) {
        final line = _lineOf(text, uri);
        out.add(
          RuleFinding(
            'dart.shipped-imports.outside-package',
            'ships `$uri`, which resolves outside its package and is absent '
                'from the archive: name the file in the package\'s '
                '.pubignore, or move what it imports into the package',
            file: rootRel,
            line: line,
            evidence: uri,
            repeat: 'cd $scope && dart pub publish --dry-run',
          ),
        );
      }
    }
    return out;
  }

  /// The 1-based line of the first directive naming [uri] in [text].
  static int? _lineOf(String text, String uri) {
    for (final (u, line) in directiveUris(text)) {
      if (u == uri) return line;
    }
    return null;
  }
}
