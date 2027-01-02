/// `dartdoc.references`: the pointers in a Dart package's doc comments lead
/// somewhere. Ported from the agent container's `_bin/check_doc_references.py`
/// (a `package:<pkg>/<path>.dart` URI in a `///` comment names a library that
/// exists) and the decidable half of tom_core's `tool/check_dartdoc_refs.py`
/// (a bracketed private name `[_name]` exists in its own library: a private
/// name can only resolve there, so the answer needs no import graph).
///
/// **Which packages are judged.** A URI is resolved through the package's
/// `.dart_tool/package_config.json`: the package itself and every package it
/// depends on, workspace or hosted. A URI naming a package outside its
/// resolution is not judged — answering it would need a resolution the
/// package does not have, and reporting it would be an accusation the rule
/// cannot support.
///
/// **Generated files are skipped:** their doc comments are copies of the
/// generator's input, fixed there. **`doc-ref: ok — <reason>`** anywhere in
/// a doc block (or on the comment line above it) exempts the whole block:
/// illustrative prose (`package:x/src/foo.dart` in a sentence about how
/// imports look) is a real category, and saying so in place beats an
/// allowlist.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../dart_source.dart';
import '../rule.dart';
import 'rule_process.dart';

final _docLine = RegExp(r'^\s*///(.*)$');
final _docFence = RegExp(r'^\s*///\s*```');
final _packageUri = RegExp(r'package:([a-zA-Z0-9_]+)/([A-Za-z0-9_./-]+\.dart)');
final _suppression = RegExp(r'doc-ref:\s*ok');
final _generatedBanner = RegExp(
  r'Generated file, do not edit|GENERATED CODE - DO NOT MODIFY|'
  r'GENERATED FILE - DO NOT EDIT|^// Generated: .* by tom_d4rt_generator',
);
final _partOf = RegExp(
  r'''^\s*part\s+of\s+['"]([^'"]+)['"]\s*;''',
  multiLine: true,
);
final _part = RegExp(r'''^\s*part\s+['"]([^'"]+)['"]\s*;''', multiLine: true);
final _private = RegExp(r'\b_\w+');
final _inlineCode = RegExp(r'`[^`]*`');
final _bracketed = RegExp(r'\[([^\[\]]+)\](?![\(\[])');

/// The Dart files whose doc comments are generated copies, by name.
const generatedDartSuffixes = [
  '.g.dart',
  '.b.dart',
  '.freezed.dart',
  '.mocks.dart',
  '.reflection.dart',
  '.versioner.dart',
  '_generated.dart',
  '_bridges.dart',
];

/// Whether [text] (a Dart file) opens with a generated-file banner.
bool isGeneratedDart(String text) =>
    text.split('\n').take(5).any(_generatedBanner.hasMatch);

/// The 1-based numbers of the lines inside a `///` block that carries a
/// `doc-ref: ok` marker (anywhere in it, or on the line above it).
Set<int> suppressedDocLines(List<String> lines) {
  final out = <int>{};
  var i = 0;
  while (i < lines.length) {
    if (!_docLine.hasMatch(lines[i])) {
      i++;
      continue;
    }
    final start = i;
    while (i < lines.length && _docLine.hasMatch(lines[i])) {
      i++;
    }
    final above = start > 0 ? lines[start - 1] : '';
    if (lines.sublist(start, i).any(_suppression.hasMatch) ||
        _suppression.hasMatch(above)) {
      for (var n = start + 1; n <= i; n++) {
        out.add(n);
      }
    }
  }
  return out;
}

/// The lines of [text], a line inside a multi-line string blanked: a `///`
/// line a test carries in a string literal is no doc comment.
List<String> _linesOutsideStrings(String text) {
  final lines = text.split('\n');
  final inString = dartLinesInsideStrings(text);
  return [
    for (var i = 0; i < lines.length; i++)
      i < inString.length && inString[i] ? '' : lines[i],
  ];
}

/// `(line, uri, package, path)` of every `package:` URI in a doc comment of
/// [text] outside a suppressed block.
List<(int, String, String, String)> docPackageUris(String text) {
  final lines = _linesOutsideStrings(text);
  final suppressed = suppressedDocLines(lines);
  return [
    for (var i = 0; i < lines.length; i++)
      if (_docLine.hasMatch(lines[i]) && !suppressed.contains(i + 1))
        for (final m in _packageUri.allMatches(lines[i]))
          (i + 1, m[0]!, m[1]!, m[2]!),
  ];
}

/// `(line, name)` of every bracketed private name in a doc comment of
/// [text] (a `///` line inside a string literal is none): inline code and
/// fenced blocks are not read, markdown links
/// (`[text](url)`, `[text][ref]`) are no references.
List<(int, String)> privateDocReferences(String text) {
  final out = <(int, String)>[];
  var inFence = false;
  final lines = _linesOutsideStrings(text);
  for (var i = 0; i < lines.length; i++) {
    final doc = _docLine.firstMatch(lines[i]);
    if (doc == null) {
      inFence = false; // a fence cannot span a break in the comment
      continue;
    }
    if (_docFence.hasMatch(lines[i])) {
      inFence = !inFence;
      continue;
    }
    if (inFence) continue;
    final body = doc[1]!.replaceAll(_inlineCode, '');
    for (final m in _bracketed.allMatches(body)) {
      final name = m[1]!.trim().replaceFirst(RegExp(r'^(new|const)\s+'), '');
      final head = name.split('.').first.split('(').first.trim();
      if (RegExp(r'^_\w+$').hasMatch(head)) out.add((i + 1, head));
    }
  }
  return out;
}

/// Every private identifier of [text] outside its doc comments.
Set<String> privateCodeIdentifiers(String text) => {
  for (final line in text.split('\n'))
    if (!_docLine.hasMatch(line))
      for (final m in _private.allMatches(line)) m[0]!,
};

/// Every Dart file of a package with resolved dependencies that has a
/// dangling doc pointer.
class DartdocReferencesRule extends CheckRule {
  const DartdocReferencesRule();

  @override
  String get id => 'dartdoc.references';

  @override
  int get version => 2;

  @override
  String get title => 'Doc comments point at libraries and names that exist';

  @override
  String get rationale =>
      '_bin/check_doc_references.py and tom_core check_dartdoc_refs.py; '
      'workspace_tooling DP-part-rules-5 (the text checks for every Dart '
      'package)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target =>
      const RuleTarget(natures: dartNatures, fileGlobs: ['**.dart']);

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**.dart', 'pubspec.yaml', 'pubspec.lock']);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final snapshot = context.snapshot;
    final dir = snapshot.absolute(context.scope.path);
    final packages = _packageRoots(dir);
    final libFiles = <String, bool>{};
    bool exists(String abs) =>
        libFiles.putIfAbsent(abs, () => File(abs).existsSync());
    final libraryNames = <String, Set<String>>{};
    final findings = <RuleFinding>[];
    for (final rel in snapshot.glob('**.dart')) {
      if (generatedDartSuffixes.any(rel.endsWith)) continue;
      final text = snapshot.text(rel);
      if (text == null || isGeneratedDart(text)) continue;
      for (final (line, uri, package, path) in docPackageUris(text)) {
        final lib = packages[package];
        if (lib == null) continue; // not in its resolution: not judged
        if (!exists(p.joinAll([lib, ...path.split('/')]))) {
          findings.add(
            RuleFinding(
              'dartdoc.references.package',
              '`$uri` names no library of package $package',
              file: rel,
              line: line,
              evidence: uri,
            ),
          );
        }
      }
      final refs = privateDocReferences(text);
      if (refs.isEmpty) continue;
      final known = libraryNames.putIfAbsent(
        _libraryOf(snapshot.absolute(rel), text),
        () => _libraryIdentifiers(_libraryOf(snapshot.absolute(rel), text)),
      );
      for (final (line, name) in refs) {
        if (!known.contains(name)) {
          findings.add(
            RuleFinding(
              'dartdoc.references.private',
              '[$name] resolves to nothing in this library',
              file: rel,
              line: line,
              evidence: name,
            ),
          );
        }
      }
    }
    return findings;
  }

  /// Package name → the folder its `package:` URIs resolve in (its `lib/`),
  /// from the package config; the package itself from its pubspec when it
  /// has none.
  static Map<String, String> _packageRoots(String dir) {
    final out = <String, String>{};
    final config = File(p.join(dir, '.dart_tool', 'package_config.json'));
    if (config.existsSync()) {
      try {
        final json = jsonDecode(config.readAsStringSync()) as Map;
        for (final pkg in (json['packages'] as List? ?? const [])) {
          final m = pkg as Map;
          final base = Uri.parse(
            '${m['rootUri']}'.endsWith('/')
                ? '${m['rootUri']}'
                : '${m['rootUri']}/',
          );
          final root = config.uri.resolveUri(base);
          final lib = root.resolve('${m['packageUri'] ?? 'lib/'}');
          out['${m['name']}'] = p.normalize(lib.toFilePath());
        }
        return out;
      } on Object {
        out.clear();
      }
    }
    final pubspec = File(p.join(dir, 'pubspec.yaml'));
    if (pubspec.existsSync()) {
      final name = RegExp(
        r'^name:\s*(\S+)',
        multiLine: true,
      ).firstMatch(pubspec.readAsStringSync())?[1];
      if (name != null) out[name] = p.join(dir, 'lib');
    }
    return out;
  }

  /// The file whose library [path] belongs to: itself, unless it is a part
  /// (`part of '<uri>'`).
  static String _libraryOf(String path, String text) {
    final m = _partOf.firstMatch(text);
    if (m == null || !m[1]!.endsWith('.dart')) return path;
    final owner = p.normalize(p.join(p.dirname(path), m[1]));
    return File(owner).existsSync() ? owner : path;
  }

  /// The private identifiers of the library at [path]: the file and its
  /// parts, outside doc comments.
  static Set<String> _libraryIdentifiers(String path, [Set<String>? seen]) {
    final visited = seen ?? <String>{};
    if (!visited.add(path)) return const {};
    final String text;
    try {
      text = File(path).readAsStringSync();
    } on FileSystemException {
      return const {};
    }
    final names = privateCodeIdentifiers(text);
    for (final m in _part.allMatches(text)) {
      names.addAll(
        _libraryIdentifiers(
          p.normalize(p.join(p.dirname(path), m[1])),
          visited,
        ),
      );
    }
    return names;
  }
}
