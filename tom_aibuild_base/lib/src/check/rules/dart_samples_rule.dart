/// `docs.dart-samples`: a Dart sample in a document calls a constructor the
/// way the constructor is declared (rule class R-API).
///
/// The ```dart fences of a package's documents are read as text, and every
/// constructor call whose shape disagrees with the constructor its package's
/// `lib/` declares is reported:
///
/// - `docs.dart-samples.positional`: a named-only constructor called with a
///   positional first argument (`TomFileAuditSink(Directory('/var/audit'))`
///   against `{required Directory directory}`).
/// - `docs.dart-samples.named`: a constructor whose first parameter is a
///   required positional, called with a named argument first.
/// - `docs.dart-samples.arity`: a call passing another number of arguments
///   than a constructor whose parameters are all required and positional
///   takes (no `[`, `{` or `=` in its list: only then is the count a single
///   number decidable from the declaration).
/// - `docs.dart-samples.signature`: a document *quoting* a constructor with
///   the wrong parameter kind (`Foo(T value, String label)` against a
///   named-only declaration). Only the kind is compared: a quoted list is
///   routinely elided or shortened.
/// - `docs.dart-samples.const`: `const Foo(...)`, `const x = Foo(...)` or
///   `const Foo x = Foo(...)` of a class with no const constructor of that
///   name. A `const Foo({` is a quoted signature and skipped; a const
///   context's implicit const (`const [Foo()]`) is not tracked.
/// - `docs.dart-samples.package`: a `<!-- doc-samples: packages a, b/c -->`
///   marker names an entry that is no package.
///
/// What is never judged, so that the rule never cries wolf: object patterns
/// (`case Foo(:final x)`, `Foo(bar: var x)`, `case Foo(var a)`), elided
/// argument lists (`Foo.production(...)`), a map or set literal passed to a
/// constructor (`Foo({'a': 1})` reads as no signature), a name its package
/// declares more than one way (across files, or across the packages of a
/// marker), a call whose count the text does not settle (a `<` or `>`
/// outside a `=>`, an unterminated list), and text in `//` comments and
/// string literals (an API construction is written as code, never as
/// comment prose).
///
/// **Which package a document is judged against.** A call is checked only
/// against a constructor declared in the `lib/` of the document's own
/// package: without an import graph a cross-package reference cannot be
/// told from a name collision. A document inside the package is judged
/// against it (one inside a nested package belongs to that package's run).
/// A document the `documents` parameter reaches outside the package (the
/// quest's completion corpus) is judged against the package holding it
/// (the nearest `pubspec.yaml` within its repository), else against the
/// package its *name* places it in: the longest `tom_*` prefix of the file
/// name, ending at a `_`, that names a package beside the package's
/// repository or in its resolution (`tom_core_server_export_new.md` →
/// `tom_core_server`; `tom_flutter_ui_test_app_changes.md` stays with
/// `tom_flutter_ui_test`). A marker under a document's title wins over both:
/// its names resolve against the union of the listed packages' indexes, so a
/// name two of them declare differently is skipped. A document nothing
/// places is not judged.
///
/// The port of tom_core's `tool/check_doc_samples.py`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import '../rule.dart';
import 'api_names_rule.dart' show documentFiles;
import 'doc_inventory_support.dart' show packageNamed, repositoryRoot;
import 'package_docs.dart';
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// `docs.dart-samples`.
class DartSamplesRule extends CheckRule {
  const DartSamplesRule();

  static const _defaults = <String, Object?>{
    'documents': ['.'],
  };

  @override
  String get id => 'docs.dart-samples';

  @override
  int get version => 1;

  @override
  String get title =>
      'A Dart sample calls a constructor the way its package declares it';

  @override
  String get rationale =>
      'workspace_tooling rule class R-API: a reader pastes the shortest '
      'snippet of a document, and the shortest snippet is the one nobody '
      're-checked after the signature changed; a quoted signature is simply '
      'believed (tom_core\'s check_doc_samples.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// Not deterministic: a document `documents` reaches outside the package
  /// is judged against the package its name or marker places it in, and a
  /// marker inside the package may name other packages too, so the `lib/`
  /// of packages beyond the scope are read. `pathParameters` keys the
  /// configured documents themselves; those other packages' code is found
  /// by name and cannot be named in the key ahead of the run.
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', 'README.md', 'doc/**', 'lib/**'],
    pathParameters: ['documents'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'documents',
      defaultValue: ['.'],
      levels: _levels,
      description:
          'The Markdown documents whose ```dart fences are read: files or '
          'folders relative to the package (`../` allowed), `*` in the last '
          'segment. The default is every document of the package. A '
          'document outside the package is placed by its marker, its '
          'package or its name (the completion corpus: '
          '`../../../_ai/quests/tom_core/completion/*.md`).',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (!documentRuleApplies(
      context,
      configured: parametersSet(context, _defaults),
    )) {
      return const [];
    }
    final s = context.snapshot;
    final pkg = p.normalize(s.absolute(context.scope.path));
    final documents = {
      for (final rel in stringList(context.parameters['documents'], ['.']))
        ...documentFiles(context, rel),
    }.toList()..sort();
    final indexes = <String, ConstructorIndex>{};
    ConstructorIndex indexOf(String dir) =>
        indexes.putIfAbsent(dir, () => ConstructorIndex.read(dir));
    final out = <RuleFinding>[];
    for (final doc in documents) {
      final abs = p.normalize(s.absolute(doc));
      final inside = p.isWithin(pkg, abs);
      final relParts = inside
          ? p.split(p.relative(abs, from: pkg))
          : p.split(doc);
      if (relParts.any(skipDirs.contains)) continue;
      final text = s.text(doc);
      if (text == null) continue;
      final blocks = fencedDart(text).toList();
      if (blocks.isEmpty) continue;
      final placed = <String>[];
      final declared = declaredPackages(text);
      if (declared != null) {
        for (final entry in declared) {
          final dir = _packageEntry(entry, pkg);
          if (dir != null && File(p.join(dir, 'pubspec.yaml')).existsSync()) {
            placed.add(dir);
          } else {
            out.add(
              RuleFinding(
                'docs.dart-samples.package',
                'PACKAGE -- the doc-samples marker names `$entry`, which is '
                    'not a package: correct the entry, or its samples go '
                    'unchecked',
                file: doc,
                line: 1,
                evidence: entry,
              ),
            );
          }
        }
      } else if (inside) {
        // A document of a nested package belongs to that package's run.
        if (_packageOf(abs, pkg) != pkg) continue;
        placed.add(pkg);
      } else {
        final dir =
            _packageOf(abs, repositoryRoot(p.dirname(abs))) ??
            documentedPackage(p.basenameWithoutExtension(abs), pkg);
        if (dir != null) placed.add(dir);
      }
      if (placed.isEmpty) continue;
      final index = ConstructorIndex.merged([
        for (final dir in placed) indexOf(p.normalize(dir)),
      ]);
      for (final fault in audit(blocks, index)) {
        out.add(
          RuleFinding(
            'docs.dart-samples.${fault.fault.toLowerCase()}',
            '${fault.fault} -- ${fault.detail}',
            file: doc,
            line: fault.line,
            evidence: fault.label,
          ),
        );
      }
    }
    return out;
  }

  /// The folder of a marker entry (`tom_core_server`,
  /// `tom_core_samples/advanced_app_server`): its first segment names a
  /// package or package folder as [packageNamed] finds it from [pkg].
  static String? _packageEntry(String entry, String pkg) {
    final parts = entry.split('/').where((e) => e.isNotEmpty).toList();
    if (parts.isEmpty) return null;
    final first = packageNamed(parts.first, pkg);
    if (first == null) return null;
    return p.normalize(p.joinAll([first, ...parts.skip(1)]));
  }

  /// The nearest folder above [path] holding a `pubspec.yaml`, not looking
  /// past [top]; null when none does.
  static String? _packageOf(String path, String top) {
    var dir = p.dirname(path);
    while (true) {
      if (File(p.join(dir, 'pubspec.yaml')).existsSync()) return dir;
      if (dir == top || !p.isWithin(top, dir)) return null;
      final parent = p.dirname(dir);
      if (parent == dir) return null;
      dir = parent;
    }
  }

  /// The package a document's file name [stem] names, by the longest
  /// `tom_*` prefix ending at a `_` boundary that [packageNamed] finds from
  /// [pkg] as a folder holding a `pubspec.yaml`; null when none does.
  static String? documentedPackage(String stem, String pkg) {
    final parts = stem.split('_');
    for (var n = parts.length; n >= 2; n--) {
      final name = parts.sublist(0, n).join('_');
      if (!name.startsWith('tom_')) continue;
      final dir = packageNamed(name, pkg);
      if (dir != null && File(p.join(dir, 'pubspec.yaml')).existsSync()) {
        return dir;
      }
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // The text scanning, a faithful port of check_doc_samples.py.
  // -------------------------------------------------------------------------

  /// Folder names neither documents nor library files are read in.
  static const skipDirs = {
    '.dart_tool',
    'build',
    '.git',
    'node_modules',
    '__pycache__',
    'ztmp',
  };

  /// Generated library files: they repeat names declared elsewhere.
  static const skipSuffixes = [
    '.reflection.dart',
    '_generated.dart',
    '_bridges.dart',
    '.g.dart',
  ];

  static final _class = RegExp(
    r'^(?:abstract\s+|final\s+|base\s+|interface\s+|sealed\s+|mixin\s+)*'
    r'class\s+(\w+)',
    multiLine: true,
  );

  /// A constructor at the start of a line: `Foo(`, `Foo.named(`,
  /// `const Foo(`, `factory Foo.x(`; the class-name guard rejects the
  /// method calls this also matches.
  static final _constructor = RegExp(
    r'(?:^|\n)[ \t]*(?<mods>(?:const\s+|factory\s+)*)(?<name>\w+)'
    r'(?:\.(?<named>\w+))?\s*\(',
  );

  /// A type argument list, tracked one level deep.
  static const _generic = r'(?:<(?:[\w,\s?]|<[\w,\s?]*>)*>)?';
  static final _call = RegExp(
    r'\b([A-Z]\w*)'
    '$_generic'
    r'(?:\.(\w+))?\s*\(',
  );
  static final _constCall = RegExp(
    r'\bconst\s+(?<cls>[A-Z]\w*)'
    '$_generic'
    r'(?:\.(?<named>\w+))?\s*\(',
  );
  static final _constAssign = RegExp(
    r'\bconst[ \t]+(?:[\w<>,?]+[ \t]+)*?\w+[ \t]*=[ \t]*(?<cls>[A-Z]\w*)'
    '$_generic'
    r'(?:\.(?<named>\w+))?[ \t]*\(',
  );
  static final _fenceOpen = RegExp(r'^\s*```dart\s*$');
  static final _fenceClose = RegExp(r'^\s*```\s*$');
  static final _lineComment = RegExp(r'//.*$', multiLine: true);
  static final _string = RegExp(
    r"'(?:[^'\\\n]|\\.)*'"
    r'|"(?:[^"\\\n]|\\.)*"',
  );
  static final _declaration = RegExp(
    r'^(required\s|covariant\s|this\.|super\.)'
    r'|^[\w<>,\s?]+\s+\w+\s*(=|$)',
  );

  /// An object pattern: `case Foo(:final text)`, `Foo(bar: var x)`.
  static final _patternArgument = RegExp(r'^:|^\w+\s*:\s*(?:final\b|var\b)');

  /// The positional object pattern, `case Foo(var a)`.
  static final _caseBefore = RegExp(r'\bcase\s+$');
  static final _namedArgument = RegExp(r'^\w+\s*:');

  /// A document eliding the argument list rather than writing one out.
  static const _elision = {'...', '…'};

  static final _marker = RegExp(
    r'<!--\s*doc-samples:\s*packages\s+(?<list>[^>]*?)\s*-->',
  );

  /// The parameter kinds.
  static const namedOnly = 'named-only';
  static const positional = 'positional';
  static const empty = 'empty';

  /// The package entries a document's `doc-samples` marker lists, or null
  /// without one.
  static List<String>? declaredPackages(String text) {
    final m = _marker.firstMatch(text);
    if (m == null) return null;
    return [
      for (final e in m.namedGroup('list')!.split(','))
        if (e.trim().isNotEmpty) e.trim(),
    ];
  }

  /// `(first line number, block source)` for every ```dart fence.
  static Iterable<(int, String)> fencedDart(String text) sync* {
    final lines = text.split('\n');
    var index = 0;
    while (index < lines.length) {
      if (_fenceOpen.hasMatch(lines[index])) {
        final start = index + 1;
        var end = start;
        while (end < lines.length && !_fenceClose.hasMatch(lines[end])) {
          end++;
        }
        yield (start + 1, lines.sublist(start, end).join('\n'));
        index = end;
      }
      index++;
    }
  }

  static bool _blank(String c) => c == ' ' || c == '\t' || c == '\n';

  /// Classifies a parameter list by its first character after `(`.
  static String parameterStyle(String text, int paren) {
    var i = paren + 1;
    while (i < text.length && _blank(text[i])) {
      i++;
    }
    if (i >= text.length) return empty;
    return switch (text[i]) {
      ')' => empty,
      '{' => namedOnly,
      '[' => empty, // optional positionals only: either way is fine
      _ => positional,
    };
  }

  /// The comma-separated parts of the bracketed list opening at [paren],
  /// split at depth one, an empty trailing part dropped; comments and
  /// string bodies stepped over. Null when the list is unterminated, a block
  /// comment never closes, or, with [generics] off, a `<` or `>` (outside a
  /// `=>`) appears: in a call it may be a comparison.
  static List<String>? topLevelSegments(
    String text,
    int paren, {
    required bool generics,
  }) {
    var depth = 0;
    var angle = 0;
    final segments = <String>[];
    var buf = StringBuffer();
    var i = paren;
    final n = text.length;
    while (i < n) {
      final char = text[i];
      final pair = text.substring(i, i + 2 > n ? n : i + 2);
      if (pair == '//') {
        while (i < n && text[i] != '\n') {
          i++;
        }
        continue;
      }
      if (pair == '/*') {
        final close = text.indexOf('*/', i + 2);
        if (close == -1) return null;
        i = close + 2;
        continue;
      }
      if (pair == '=>') {
        buf.write(pair);
        i += 2;
        continue;
      }
      if (char == "'" || char == '"') {
        var j = i + 1;
        while (j < n && text[j] != char) {
          j += text[j] == r'\' ? 2 : 1;
        }
        if (j >= n) return null;
        buf.write(text.substring(i, j + 1));
        i = j + 1;
        continue;
      }
      if ('([{'.contains(char)) {
        depth++;
        if (depth == 1) {
          i++;
          continue; // the opening bracket itself is not content
        }
      } else if (')]}'.contains(char)) {
        depth--;
        if (depth == 0) {
          segments.add(buf.toString());
          return [
            for (final s in segments)
              if (s.trim().isNotEmpty) s.trim(),
          ];
        }
      } else if (char == '<' || char == '>') {
        if (!generics) return null;
        angle += char == '<' ? 1 : -1;
        if (angle < 0) angle = 0;
      } else if (char == ',' && depth == 1 && angle == 0) {
        segments.add(buf.toString());
        buf = StringBuffer();
        i++;
        continue;
      }
      buf.write(char);
      i++;
    }
    return null;
  }

  /// How many arguments a call on the declaration at [paren] must pass;
  /// null unless that is a single number (no `[`, `{` or `=`).
  static int? parameterArity(String text, int paren) {
    final segments = topLevelSegments(text, paren, generics: true);
    if (segments == null) return null;
    if (segments.any(
      (s) => s.contains('[') || s.contains('{') || s.contains('='),
    )) {
      return null;
    }
    return segments.length;
  }

  /// How many arguments the call at [paren] passes, or null when the text
  /// does not say unambiguously.
  static int? callArity(String text, int paren) =>
      topLevelSegments(text, paren, generics: false)?.length;

  /// [block] with `//` comments and string bodies blanked, offsets kept.
  static String stripNoise(String block) => block
      .replaceAllMapped(_lineComment, (m) => ' ' * m[0]!.length)
      .replaceAllMapped(_string, (m) {
        final s = m[0]!;
        return s[0] + ' ' * (s.length - 2) + s[s.length - 1];
      });

  /// The source of the first argument of the call opening at [paren]; null
  /// when the list is unterminated.
  static String? firstArgument(String text, int paren) {
    var depth = 1;
    var i = paren + 1;
    final buf = StringBuffer();
    while (i < text.length) {
      final char = text[i];
      if ('([{'.contains(char)) {
        depth++;
      } else if (')]}'.contains(char)) {
        depth--;
        if (depth == 0) return buf.toString().trim();
      } else if (char == ',' && depth == 1) {
        return buf.toString().trim();
      }
      buf.write(char);
      i++;
    }
    return null; // the fence showed only part of the call
  }

  /// The parameter kind of the signature a sample quotes at [paren], or
  /// null for a call (or what reads as neither): the first entry, of the
  /// list or of its `{` group, must read as a declaration.
  static String? documentedStyle(String text, int paren) {
    final style = parameterStyle(text, paren);
    if (style == positional) {
      final argument = firstArgument(text, paren);
      return argument != null &&
              argument.isNotEmpty &&
              _declaration.hasMatch(argument)
          ? positional
          : null;
    }
    if (style == namedOnly) {
      final argument = firstArgument(text, text.indexOf('{', paren));
      return argument != null &&
              argument.isNotEmpty &&
              _declaration.hasMatch(argument)
          ? namedOnly
          : null;
    }
    return null;
  }

  /// `Class` or `Class.named`.
  static String _label(String cls, String named) =>
      named.isEmpty ? cls : '$cls.$named';

  /// Every miscalled constructor in the fenced [blocks] (as [fencedDart]
  /// answers them), against [index].
  static List<SampleFault> audit(
    Iterable<(int, String)> blocks,
    ConstructorIndex index,
  ) {
    final faults = <SampleFault>[];
    for (final (firstLine, block) in blocks) {
      final clean = stripNoise(block);
      int lineAt(int offset) =>
          firstLine + '\n'.allMatches(clean.substring(0, offset)).length;
      for (final m in [
        ..._constCall.allMatches(clean),
        ..._constAssign.allMatches(clean),
      ]) {
        final cls = m.namedGroup('cls')!;
        final named = m.namedGroup('named') ?? '';
        final declared = index.consts[ConstructorIndex.key(cls, named)];
        if (declared == null || declared.length != 1) continue;
        if (declared.single) continue; // genuinely const
        // `const Foo({` -- the signature, not a call.
        if (parameterStyle(clean, m.end - 1) != positional) continue;
        final label = _label(cls, named);
        faults.add(
          SampleFault(
            lineAt(m.start),
            'CONST',
            '$label has no const constructor',
            label,
          ),
        );
      }
      for (final m in _call.allMatches(clean)) {
        final cls = m[1]!;
        final named = m[2] ?? '';
        final key = ConstructorIndex.key(cls, named);
        final paren = m.end - 1;
        final label = _label(cls, named);
        final line = lineAt(m.start);
        final argument = firstArgument(clean, paren);
        if (argument != null && _patternArgument.hasMatch(argument)) {
          continue; // an object pattern in a `switch`, not a call
        }
        final before = clean.substring(
          m.start < 16 ? 0 : m.start - 16,
          m.start,
        );
        if (_caseBefore.hasMatch(before)) continue; // the positional pattern
        final segments = topLevelSegments(clean, paren, generics: false);
        if (segments != null && segments.any(_elision.contains)) continue;
        final documented = documentedStyle(clean, paren);
        final quoted = documented != null;

        final counts = index.arities[key];
        if (counts != null && counts.length == 1 && !quoted) {
          final expected = counts.single;
          final passed = callArity(clean, paren);
          if (expected != null &&
              passed != null &&
              passed != expected &&
              parameterStyle(clean, paren) != namedOnly) {
            final plural = expected == 1 ? '' : 's';
            faults.add(
              SampleFault(
                line,
                'ARITY',
                '$label takes $expected argument$plural, the sample passes '
                    '$passed',
                label,
              ),
            );
          }
        }

        final styles = index.styles[key];
        if (styles == null || styles.length != 1) continue;
        final style = styles.single;
        if (style == empty) continue;
        if (documented != null) {
          if (documented != style) {
            faults.add(
              SampleFault(
                line,
                'SIGNATURE',
                '$label is documented $documented, the constructor is $style',
                label,
              ),
            );
          }
          continue;
        }
        if (parameterStyle(clean, paren) != positional) continue;
        if (argument == null || argument.isEmpty) continue;
        final isNamed = _namedArgument.hasMatch(argument);
        if (style == namedOnly && !isNamed) {
          faults.add(
            SampleFault(
              line,
              'POSITIONAL',
              '$label takes named parameters only',
              label,
            ),
          );
        } else if (style == positional && isNamed) {
          faults.add(
            SampleFault(
              line,
              'NAMED',
              '$label takes a positional argument first',
              label,
            ),
          );
        }
      }
    }
    return faults;
  }
}

/// One miscalled constructor: the document [line], the [fault] (`CONST`,
/// `ARITY`, `SIGNATURE`, `POSITIONAL`, `NAMED`), its [detail] and the
/// constructor's [label] (`Class` or `Class.named`).
class SampleFault {
  const SampleFault(this.line, this.fault, this.detail, this.label);

  final int line;
  final String fault;
  final String detail;
  final String label;

  @override
  String toString() => '$line: $fault -- $detail';
}

/// The constructors a package's `lib/` declares, each `Class|named` key
/// with the set of its parameter kinds, of whether it is `const`, and of
/// its required argument count (null for a count that is no single
/// number). Sets, because a name declared two ways across files leaves no
/// single rule to apply: every check skips a key whose set is not single.
class ConstructorIndex {
  ConstructorIndex({
    required this.styles,
    required this.consts,
    required this.arities,
  });

  final Map<String, Set<String>> styles;
  final Map<String, Set<bool>> consts;
  final Map<String, Set<int?>> arities;

  /// The key of constructor [named] (empty for the unnamed one) of [cls].
  static String key(String cls, String named) => '$cls|$named';

  /// The index of the package in [packageDir]: its library files (a path
  /// with a `lib` segment below it, outside nested packages, skipped
  /// folders and generated files).
  static ConstructorIndex read(String packageDir) {
    final index = ConstructorIndex(styles: {}, consts: {}, arities: {});
    for (final file in _libraryFiles(packageDir)) {
      final String text;
      try {
        text = File(file).readAsStringSync();
      } on Object {
        continue;
      }
      final declared = {
        for (final m in DartSamplesRule._class.allMatches(text)) m[1]!,
      };
      if (declared.isEmpty) continue;
      for (final m in DartSamplesRule._constructor.allMatches(text)) {
        final name = m.namedGroup('name')!;
        if (!declared.contains(name)) continue; // a method call, not a ctor
        final k = key(name, m.namedGroup('named') ?? '');
        index.styles
            .putIfAbsent(k, () => {})
            .add(DartSamplesRule.parameterStyle(text, m.end - 1));
        index.consts
            .putIfAbsent(k, () => {})
            .add(m.namedGroup('mods')!.contains('const'));
        index.arities
            .putIfAbsent(k, () => {})
            .add(DartSamplesRule.parameterArity(text, m.end - 1));
      }
    }
    return index;
  }

  /// The union of [indexes], per key: a name two declare differently gets a
  /// set of two and is skipped, as one declared two ways in one package is.
  static ConstructorIndex merged(List<ConstructorIndex> indexes) {
    if (indexes.length == 1) return indexes.single;
    final out = ConstructorIndex(styles: {}, consts: {}, arities: {});
    for (final i in indexes) {
      i.styles.forEach((k, v) => out.styles.putIfAbsent(k, () => {}).addAll(v));
      i.consts.forEach((k, v) => out.consts.putIfAbsent(k, () => {}).addAll(v));
      i.arities.forEach(
        (k, v) => out.arities.putIfAbsent(k, () => {}).addAll(v),
      );
    }
    return out;
  }

  static List<String> _libraryFiles(String packageDir) {
    final out = <String>[];
    void walk(String dir, bool inLib) {
      final List<FileSystemEntity> entries;
      try {
        entries = Directory(dir).listSync(followLinks: false);
      } on FileSystemException {
        return;
      }
      for (final e in entries) {
        final name = p.basename(e.path);
        if (e is Directory) {
          if (DartSamplesRule.skipDirs.contains(name)) continue;
          // A nested package's files are that package's.
          if (File(p.join(e.path, 'pubspec.yaml')).existsSync()) continue;
          walk(e.path, inLib || name == 'lib');
        } else if (e is File &&
            inLib &&
            name.endsWith('.dart') &&
            !DartSamplesRule.skipSuffixes.any(name.endsWith)) {
          out.add(e.path);
        }
      }
    }

    walk(packageDir, false);
    return out..sort();
  }
}
