/// `dartdoc.vanished-names`: a doc comment points at a name that exists
/// nowhere in its repository's code. Ported from the repository-wide half of
/// tom_core's `tool/check_dartdoc_refs.py` (its decidable private-name half
/// is `dartdoc.references`):
///
/// 1. **A bracketed public reference that names nothing anywhere.** Whether
///    `[Name]` resolves *from here* needs the import graph and is not
///    judged; whether the name exists *at all* is decidable, and a name that
///    appears in no code of the repository cannot be fixed by any import —
///    it is a renamed member left behind. An undotted `[name]` is judged
///    against every identifier of the repository's code; a dotted
///    `[Head.member]` only when `Head` is a type the repository declares
///    (its member is then the repository's), else only when `Head` carries
///    one of the repository's own prefixes (`ownPrefixes`, default `Tom`)
///    and appears nowhere — another prefix's type is reached through a
///    dependency, and judging its members needs a type index this rule does
///    not have.
/// 2. **A superseded name that exists nowhere.** A capitalised name in
///    backticks on a doc line framed as past (`legacy`, `formerly`,
///    `replaced by`, `no longer`, ...) must appear somewhere in the
///    repository's code: the framing is what makes the line a checkable
///    claim. Framing is matched per line (block scope reported six false
///    positives in eight on tom_core).
///
/// **The vocabulary is the repository's code and its packages'
/// dependencies.** A name a judged package can import from a package it
/// depends on (its `.dart_tool/package_config.json`) is no finding: only
/// a candidate the repository's code lacks is looked up in the dependencies'
/// `lib/`, each read once per isolate. A package without resolved
/// dependencies is judged against the repository's code alone.
///
/// **Run class `repository`, driven by nature.** The vocabulary is the whole
/// repository's code, so it is built once per repository batch; the files
/// judged are the Dart packages' (a `.dart` file below a `pubspec.yaml`),
/// so a repository without Dart packages has nothing to judge. Switch it off
/// or narrow it in a `checks:` section (`checks: off:`, `ownPrefixes`).
/// Generated files (by name and banner) are neither judged nor part of the
/// vocabulary; fenced blocks and inline code are not read.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../rule.dart';
import 'dartdoc_references_rule.dart'
    show generatedDartSuffixes, isGeneratedDart;

final _docLine = RegExp(r'^\s*///(.*)$');
final _docFence = RegExp(r'^\s*///\s*```');
final _inlineCode = RegExp(r'`[^`]*`');
final _capitalised = RegExp(r'\b[A-Z]\w*');
final _anyIdentifier = RegExp(r'\b[A-Za-z_]\w*');
final _dottedName = RegExp(r'^[A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*$');
final _declaration = RegExp(
  r'^\s*(?:abstract\s+|sealed\s+|final\s+|base\s+|interface\s+|mixin\s+)*'
  r'(?:class|enum|mixin|extension|typedef)\s+(\w+)',
  multiLine: true,
);
final _pastFraming = RegExp(
  r'\b(legacy|formerly|used to be|replaces?|replaced by|retires?|'
  r'supersede[sd]|no longer|deprecated in favour of|old\s+\w*\s*API)\b',
  caseSensitive: false,
);
final _reference = RegExp(r'\[([^\[\]]+)\](?![\(\[])');

/// The code lines of [text]: every line but its doc comments.
Iterable<String> _codeLines(String text) =>
    text.split('\n').where((l) => !_docLine.hasMatch(l));

/// Every identifier of [text] outside its doc comments.
Set<String> codeWords(String text) => {
  for (final line in _codeLines(text))
    for (final m in _anyIdentifier.allMatches(line)) m[0]!,
};

/// Every capitalised identifier of [text] outside its doc comments.
Set<String> codeNames(String text) => {
  for (final line in _codeLines(text))
    for (final m in _capitalised.allMatches(line)) m[0]!,
};

/// Every type [text] declares (class, enum, mixin, extension, typedef).
Set<String> declaredTypes(String text) => {
  for (final m in _declaration.allMatches(text)) m[1]!,
};

/// The doc lines of [text] outside fenced blocks, as `(line, body)`.
Iterable<(int, String)> _docBodies(String text) sync* {
  var inFence = false;
  final lines = text.split('\n');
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
    if (!inFence) yield (i + 1, doc[1]!);
  }
}

/// `(line, reference, head, leaf)` of every public bracketed reference in
/// [text]'s doc comments that is a dotted or undotted name (an operator,
/// prose or an argument list is not one; a private name is
/// `dartdoc.references`').
List<(int, String, String, String)> publicReferences(String text) => [
  for (final (line, body) in _docBodies(text))
    for (final m in _reference.allMatches(body.replaceAll(_inlineCode, '')))
      if (_publicName(m[1]!) case final name?)
        (line, name, name.split('.').first, name.split('.').last),
];

String? _publicName(String raw) {
  final name = raw
      .trim()
      .replaceFirst(RegExp(r'^(new|const)\s+'), '')
      .split('(')
      .first
      .trim();
  if (name.startsWith('_') || !_dottedName.hasMatch(name)) return null;
  return name;
}

/// `(judged, hits)`: how many of [text]'s public references are decidable,
/// and those that name nothing in [words] (see the library comment).
(int, List<(int, String)>) judgePublic(
  String text,
  Set<String> words,
  Set<String> declared, {
  List<String> ownPrefixes = const ['Tom'],
}) {
  var judged = 0;
  final hits = <(int, String)>[];
  for (final (line, name, head, leaf) in publicReferences(text)) {
    if (name.contains('.') && !declared.contains(head)) {
      if (ownPrefixes.any(head.startsWith) && !words.contains(head)) {
        judged++;
        hits.add((line, name));
      }
      continue;
    }
    judged++;
    if (!words.contains(leaf)) hits.add((line, name));
  }
  return (judged, hits);
}

/// `(line, name)` of every capitalised name in backticks on a doc line of
/// [text] framed as superseded.
List<(int, String)> pastFramedNames(String text) => [
  for (final (line, body) in _docBodies(text))
    if (_pastFraming.hasMatch(body))
      for (final span in _inlineCode.allMatches(body))
        for (final m in _capitalised.allMatches(span[0]!.replaceAll('`', '')))
          (line, m[0]!),
];

/// The names doc comments point at that exist nowhere in the repository.
class VanishedNamesRule extends CheckRule {
  const VanishedNamesRule();

  @override
  String get id => 'dartdoc.vanished-names';

  @override
  int get version => 1;

  @override
  String get title => 'Doc comments name nothing that is gone from the code';

  @override
  String get rationale =>
      'tom_core check_dartdoc_refs.py (public references, past-framed '
      'names); workspace_tooling DP-part-rules-5';

  @override
  RuleRunClass get runClass => RuleRunClass.repository;

  @override
  RuleTarget get target => const RuleTarget(
    repositoryKinds: {'code', 'workspace'},
    fileGlobs: ['**.dart'],
  );

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['**.dart', '**pubspec.yaml', '**pubspec.lock']);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'ownPrefixes',
      defaultValue: ['Tom'],
      description:
          'Type-name prefixes that mark the repository\'s own vocabulary: '
          'a dotted reference to such a type that appears nowhere is judged.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final snapshot = context.snapshot;
    final prefixes = [
      for (final x in (context.parameters['ownPrefixes'] as List?) ?? ['Tom'])
        '$x',
    ];
    final packages = {
      for (final f in snapshot.glob('**pubspec.yaml'))
        if (p.posix.basename(f) == 'pubspec.yaml') p.posix.dirname(f),
    };
    String? packageOf(String rel) {
      for (var d = p.posix.dirname(rel); ; d = p.posix.dirname(d)) {
        if (packages.contains(d)) return d;
        if (d == '.' || d == '/' || d.isEmpty || d == p.posix.dirname(d)) {
          return null;
        }
      }
    }

    // Whether [name] exists in a package [package] depends on.
    bool inDependencies(String? package, String name) {
      if (package == null) return false;
      for (final lib in dependencyLibs(snapshot.absolute(package))) {
        if (libraryWords(lib).contains(name)) return true;
      }
      return false;
    }

    final sources = <String, String>{};
    for (final rel in snapshot.glob('**.dart')) {
      if (generatedDartSuffixes.any(rel.endsWith)) continue;
      final text = snapshot.text(rel);
      if (text == null || isGeneratedDart(text)) continue;
      sources[rel] = text;
    }
    // The vocabulary is complete before a line is judged: a name that exists
    // anywhere in the repository is never reported.
    final words = <String>{};
    final names = <String>{};
    final declared = <String>{};
    for (final text in sources.values) {
      words.addAll(codeWords(text));
      names.addAll(codeNames(text));
      declared.addAll(declaredTypes(text));
    }
    final findings = <RuleFinding>[];
    for (final MapEntry(key: rel, value: text) in sources.entries) {
      final package = packageOf(rel);
      if (package == null) continue;
      final (_, hits) = judgePublic(
        text,
        words,
        declared,
        ownPrefixes: prefixes,
      );
      for (final (line, name) in hits) {
        final leaf =
            name.contains('.') && !declared.contains(name.split('.').first)
            ? name.split('.').first
            : name.split('.').last;
        if (inDependencies(package, leaf)) continue;
        findings.add(
          RuleFinding(
            'dartdoc.vanished-names.public',
            '[$name] names nothing in this repository: no import can fix '
                'it, so the name is wrong',
            file: rel,
            line: line,
            evidence: name,
          ),
        );
      }
      for (final (line, name) in pastFramedNames(text)) {
        if (names.contains(name) || inDependencies(package, name)) continue;
        findings.add(
          RuleFinding(
            'dartdoc.vanished-names.superseded',
            '`$name` is framed as superseded but appears in no code of this '
                'repository: the reader cannot look it up',
            file: rel,
            line: line,
            evidence: name,
          ),
        );
      }
    }
    return findings;
  }
}

final Map<String, List<String>> _dependencyLibs = {};
final Map<String, Set<String>> _libraryWords = {};

/// The `lib/` folders of the packages the package in [packageDir] resolves
/// (its `.dart_tool/package_config.json`), itself left out; empty without a
/// resolution. Kept per isolate while the config file is unchanged.
List<String> dependencyLibs(String packageDir) {
  final config = File(p.join(packageDir, '.dart_tool', 'package_config.json'));
  final FileStat stat;
  try {
    stat = config.statSync();
  } on FileSystemException {
    return const [];
  }
  if (stat.type == FileSystemEntityType.notFound) return const [];
  return _dependencyLibs.putIfAbsent(
    '$packageDir|${stat.modified.microsecondsSinceEpoch}',
    () {
      try {
        final json = jsonDecode(config.readAsStringSync()) as Map;
        final own = p.normalize(p.join(packageDir, 'lib'));
        return [
          for (final pkg in (json['packages'] as List? ?? const []))
            if (pkg is Map)
              if (_libOf(config.uri, pkg) case final lib? when lib != own) lib,
        ];
      } on Object {
        return const [];
      }
    },
  );
}

String? _libOf(Uri config, Map<Object?, Object?> pkg) {
  final root = '${pkg['rootUri']}';
  final base = config.resolve(root.endsWith('/') ? root : '$root/');
  final lib = base.resolve('${pkg['packageUri'] ?? 'lib/'}');
  return lib.scheme == 'file' ? p.normalize(lib.toFilePath()) : null;
}

/// Every identifier of the Dart code under [libDir] outside doc comments,
/// read once per isolate.
Set<String> libraryWords(String libDir) =>
    _libraryWords.putIfAbsent(libDir, () {
      final words = <String>{};
      final dir = Directory(libDir);
      if (!dir.existsSync()) return words;
      try {
        for (final e in dir.listSync(recursive: true, followLinks: false)) {
          if (e is File && e.path.endsWith('.dart')) {
            try {
              words.addAll(codeWords(e.readAsStringSync()));
            } on FileSystemException {
              // Unreadable: no words.
            } on FormatException {
              // Not UTF-8: no words.
            }
          }
        }
      } on FileSystemException {
        // A folder that cannot be listed: no words.
      }
      return words;
    });
