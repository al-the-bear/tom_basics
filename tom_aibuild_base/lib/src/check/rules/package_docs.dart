/// What the document rules of a package share (`docs.config-reference`,
/// `docs.api-names`): which packages they are on for, the code spans of a
/// Markdown text outside fenced blocks, and a package's files below a
/// folder.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../rule.dart';
import 'vanished_names_rule.dart' show codeWords;
import '../snapshot.dart';

/// A package of the Tom framework: its pubspec names it `tom_*`.
bool isTomPackage(RuleContext context) {
  final pubspec = context.snapshot.text('${context.scope.path}/pubspec.yaml');
  if (pubspec == null) return false;
  final name = RegExp(
    r'''^name:\s*['"]?([A-Za-z0-9_]+)''',
    multiLine: true,
  ).firstMatch(pubspec)?.group(1);
  return name != null && name.startsWith('tom_');
}

/// An application package: an executable in `bin/` or a Flutter app with
/// a `lib/main.dart` (the lock policy's derivation, read from the files).
bool isApplicationPackage(RuleContext context) {
  final s = context.snapshot;
  if (s.glob('bin/*.dart').isNotEmpty) return true;
  final pubspec = s.text('${context.scope.path}/pubspec.yaml') ?? '';
  final flutter = RegExp(
    r'^\s*flutter:\s*\n\s*sdk:\s*flutter\s*$',
    multiLine: true,
  ).hasMatch(pubspec);
  return flutter && s.glob('lib/main.dart').isNotEmpty;
}

/// Whether a document rule runs for [context]'s package: on for every Tom
/// library package; for an application only when its settings name its
/// own documents ([configured]).
bool documentRuleApplies(RuleContext context, {required bool configured}) {
  if (!isTomPackage(context)) return false;
  return configured || !isApplicationPackage(context);
}

/// Whether any of [names] of [context]'s parameters differs from its
/// [defaults].
bool parametersSet(RuleContext context, Map<String, Object?> defaults) =>
    defaults.entries.any(
      (e) => '${context.parameters[e.key] ?? e.value}' != '${e.value}',
    );

/// The code spans of a Markdown [text] outside fenced blocks, as
/// `(line, span, lineText)` (1-based lines).
Iterable<(int, String, String)> markdownSpans(String text) sync* {
  var fence = '';
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final t = line.trimLeft();
    final open = RegExp(r'^(`{3,}|~{3,})').firstMatch(t);
    if (open != null) {
      if (fence.isEmpty) {
        fence = open.group(1)!;
      } else if (t.startsWith(fence)) {
        fence = '';
      }
      continue;
    }
    if (fence.isNotEmpty) continue;
    for (final m in RegExp(r'`([^`\n]+)`').allMatches(line)) {
      yield (i + 1, m.group(1)!, line);
    }
  }
}

/// The value of a string-or-list parameter as a list of strings.
List<String> stringList(Object? value, List<String> fallback) =>
    switch (value) {
      final String s => [s],
      final List<Object?> l => [for (final e in l) '$e'],
      _ => fallback,
    };

/// [rel] (relative to the package of [context], `../` allowed) as a path
/// relative to the Tom root, with `/`.
String fromPackage(RuleContext context, String rel) {
  final s = context.snapshot;
  final abs = p.normalize(p.join(s.absolute(context.scope.path), rel));
  return p.split(p.relative(abs, from: s.tomRoot)).join('/');
}

/// The files at or below [rel] (a file, or a folder walked as a scope),
/// relative to the Tom root; nothing when it does not exist.
List<String> filesAt(RuleContext context, String rel) {
  final s = context.snapshot;
  final rootRel = fromPackage(context, rel);
  final abs = s.absolute(rootRel);
  return switch (FileSystemEntity.typeSync(abs)) {
    FileSystemEntityType.file => [rootRel],
    FileSystemEntityType.directory => listScopeFiles(s.tomRoot, abs),
    _ => const [],
  };
}

/// Generated Dart files: they repeat names declared elsewhere.
final _generatedDart = RegExp(
  r'\.(b|g|freezed|mocks|gr|reflection|versioner)\.dart$',
);

/// Folder names the workspace index never enters.
const _indexSkipped = {
  'build',
  'node_modules',
  'ztmp',
  'testlog',
  'test',
  'xternal',
};

final Map<String, Set<String>> _workspaceWords = {};

/// Every identifier of the library code (`lib/` of every package below
/// [tomRoot], generated files and doc comments left out), read once per
/// isolate: what "exists in the code" means for a name a document gives.
Set<String> workspaceCodeWords(String tomRoot) =>
    _workspaceWords.putIfAbsent(tomRoot, () {
      final words = <String>{};
      void walk(Directory dir, bool inLib) {
        final List<FileSystemEntity> entries;
        try {
          entries = dir.listSync(followLinks: false);
        } on FileSystemException {
          return;
        }
        for (final e in entries) {
          final name = p.basename(e.path);
          if (e is Directory) {
            if (name.startsWith('.') ||
                name.contains('@') ||
                _indexSkipped.contains(name)) {
              continue;
            }
            walk(e, inLib || name == 'lib');
          } else if (inLib &&
              e is File &&
              name.endsWith('.dart') &&
              !_generatedDart.hasMatch(name)) {
            try {
              words.addAll(codeWords(e.readAsStringSync()));
            } on FileSystemException {
              // Unreadable: no words.
            } on FormatException {
              // Not UTF-8: no words.
            }
          }
        }
      }

      walk(Directory(tomRoot), false);
      return words;
    });
