/// Rules on a package's code that no analyzer lint states:
///
/// - `code.forbidden-patterns` (project): a code shape is used only by the
///   package that owns it (`patterns`, each with its owners and its
///   remedy). The workspace's first: a hand-rolled undo/redo stack anywhere
///   but `tom_undo`, whose `TomUndoStack` applies an entry before it moves
///   it. Six hand-rolled stacks turned up where two were expected, each
///   with its own idea of what a failed undo leaves behind. Ported from the
///   agent container's `_bin/check_undo_stacks.py` as configuration.
/// - `code.analyzer-excludes` (project): an `analyzer: exclude:` entry of
///   `analysis_options.yaml` that hides a `.dart` file of the package's own
///   `lib/` carries a `hides:` note (what is behind it and why that is
///   acceptable). Under an unannotated `lib/src/ast/**` exclusion
///   tom_reflector stopped compiling for seven months while `dart analyze`
///   reported it clean. Ported from `_bin/check_analyzer_excludes.py` (its
///   `--measure` stays a manual step: it edits the file and runs the
///   analyzer once per entry).
library;

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;

import '../../config/typed_config.dart' show ConfigOrigin;
import '../rule.dart';
import 'rule_process.dart' show dartNatures;

/// [source] with its comments and string literals blanked, line breaks
/// kept, so a line found afterwards is the line in the file. Dart's
/// comment and string forms: `//`, `/* */`, single, double, triple and raw
/// quotes.
String blankCommentsAndStrings(String source) {
  final out = StringBuffer();
  String blank(String s) => s.replaceAll(RegExp(r'[^\n]'), ' ');
  final n = source.length;
  var i = 0;
  while (i < n) {
    if (source.startsWith('//', i)) {
      final j = source.indexOf('\n', i);
      i = j < 0 ? n : j;
      continue;
    }
    if (source.startsWith('/*', i)) {
      final k = source.indexOf('*/', i + 2);
      final j = k < 0 ? n : k + 2;
      out.write(blank(source.substring(i, j)));
      i = j;
      continue;
    }
    final c = source[i];
    if (c == "'" || c == '"') {
      final raw = i > 0 && source[i - 1] == 'r';
      final triple = source.startsWith(c * 3, i);
      final quote = triple ? c * 3 : c;
      var j = i + quote.length;
      while (j < n && !source.startsWith(quote, j)) {
        if (source[j] == r'\' && !raw) {
          j++;
        } else if (!triple && source[j] == '\n') {
          break;
        }
        j++;
      }
      j = j + quote.length > n ? n : j + quote.length;
      out.write(blank(source.substring(i, j)));
      i = j;
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

/// One configured forbidden pattern.
class ForbiddenPattern {
  ForbiddenPattern({
    required this.name,
    required this.regexes,
    required this.files,
    required this.exclude,
    required this.owners,
    required this.exempt,
    required this.message,
  });

  /// Reads a `patterns` entry; null when it names no `name` or `regex`.
  static ForbiddenPattern? fromConfig(Object? value) {
    if (value is! Map) return null;
    final name = value['name'];
    final regex = value['regex'];
    final regexes = [
      if (regex is String) regex,
      if (regex is List) ...regex.map((r) => '$r'),
    ];
    if (name is! String || regexes.isEmpty) return null;
    List<String> list(Object? v, List<String> fallback) => v is List
        ? [for (final e in v) '$e']
        : v is String
        ? [v]
        : fallback;
    return ForbiddenPattern(
      name: name,
      regexes: [for (final r in regexes) RegExp(r, multiLine: true)],
      files: list(value['files'], const ['lib/**.dart']),
      exclude: list(value['exclude'], const []),
      owners: list(value['owners'], const []),
      exempt: RegExp(
        value['exempt'] is String
            ? value['exempt'] as String
            : '$name:\\s*ok\\b',
      ),
      message: value['message'] is String ? value['message'] as String : '',
    );
  }

  /// The id in the finding code: `code.forbidden-patterns.<name>`.
  final String name;

  /// What a use matches, read on the code with comments and strings
  /// blanked (for `.dart` files); group 1, when there is one, is the name
  /// reported.
  final List<RegExp> regexes;

  /// Globs (relative to the package) of the files read.
  final List<String> files;

  /// Globs (relative to the package) of the files not read.
  final List<String> exclude;

  /// The packages (their folder names) that may use it.
  final List<String> owners;

  /// A note on the line of a use or the line above it that exempts it.
  final RegExp exempt;

  /// The remedy, said with every finding.
  final String message;

  /// `(line, name)` of every use in [source] (a file named [path]).
  List<(int, String)> uses(String path, String source) {
    final code = path.endsWith('.dart')
        ? blankCommentsAndStrings(source)
        : source;
    final lines = source.split('\n');
    final found = <(int, String)>{};
    for (final regex in regexes) {
      for (final m in regex.allMatches(code)) {
        final start = m.groupCount >= 1 && m.group(1) != null
            ? m.start + m.group(0)!.indexOf(m.group(1)!)
            : m.start;
        final line = '\n'.allMatches(code.substring(0, start)).length + 1;
        final nearby = lines.sublist(line >= 2 ? line - 2 : 0, line);
        if (nearby.any(exempt.hasMatch)) continue;
        found.add((line, m.groupCount >= 1 ? m.group(1) ?? '' : m.group(0)!));
      }
    }
    return found.toList()..sort((a, b) => a.$1.compareTo(b.$1));
  }
}

/// `code.forbidden-patterns`.
class ForbiddenPatternsRule extends CheckRule {
  const ForbiddenPatternsRule();

  @override
  String get id => 'code.forbidden-patterns';

  @override
  int get version => 2;

  @override
  String get title =>
      'A code pattern is used only by the package that owns '
      'it';

  @override
  String get rationale =>
      'one implementation per concern: a second hand-rolled copy (an undo '
      'stack beside TomUndoStack) has its own idea of the edge cases '
      '(_bin/check_undo_stacks.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target =>
      const RuleTarget(repositoryKinds: {'code', 'workspace'});

  /// Its files are configured: never cached.
  @override
  RuleInputs get inputs => const RuleInputs(deterministic: false);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'patterns',
      defaultValue: <Object?>[],
      description:
          'Each `{name, regex (one or a list), files?, exclude?, owners?, '
          'exempt?, message}`: `files` / `exclude` globs relative to the '
          'package (default `lib/**.dart`), `owners` the package folder '
          'names that may use it, `exempt` a regular expression of the note '
          'that exempts a use on its line or the line above (default '
          '`<name>: ok`).',
      levels: {ConfigOrigin.workspace, ConfigOrigin.repository},
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final patterns = [
      for (final v in (context.parameters['patterns'] as List?) ?? const [])
        ?ForbiddenPattern.fromConfig(v),
    ];
    final s = context.snapshot;
    final package = p.posix.basename(context.scope.path);
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final out = <RuleFinding>[];
    for (final pattern in patterns) {
      if (pattern.owners.contains(package)) continue;
      final exclude = [for (final g in pattern.exclude) Glob(g)];
      final files = {for (final g in pattern.files) ...s.glob(g)};
      var read = 0;
      for (final file in files.toList()..sort()) {
        final rel = file.substring(prefix.length);
        if (exclude.any((g) => g.matches(rel))) continue;
        final text = s.text(file);
        if (text == null) continue;
        read++;
        for (final (line, name) in pattern.uses(rel, text)) {
          out.add(
            RuleFinding(
              'code.forbidden-patterns.${pattern.name}',
              '${name.isEmpty ? 'a use' : '`$name`'} of ${pattern.name}'
                  '${pattern.owners.isEmpty ? '' : ', which belongs to '
                            '${pattern.owners.join(', ')}'}'
                  '${pattern.message.isEmpty ? '' : ': ${pattern.message}'}',
              file: file,
              line: line,
              evidence: name,
            ),
          );
        }
      }
      // A pattern whose files read nothing in a package with Dart in its
      // lib/ reads the wrong files (a mistyped `files:` glob).
      if (read == 0 && s.glob('lib/**.dart').isNotEmpty) {
        out.add(
          readNothingFinding(
            'code.forbidden-patterns',
            'the pattern ${pattern.name} read no file '
                '(files: ${pattern.files.join(', ')})',
            file: context.scope.path.isEmpty ? null : context.scope.path,
          ),
        );
      }
    }
    return out;
  }
}

/// An analyzer exclude glob as a regular expression over package-relative
/// paths: `**` crosses folders, `*` and `?` do not, `**/x` matches a bare
/// `x` too.
RegExp analyzerGlob(String pattern) {
  final out = StringBuffer('^');
  var i = 0;
  while (i < pattern.length) {
    if (pattern.startsWith('**/', i)) {
      out.write('(?:.*/)?');
      i += 3;
    } else if (pattern.startsWith('**', i)) {
      out.write('.*');
      i += 2;
    } else if (pattern[i] == '*') {
      out.write('[^/]*');
      i++;
    } else if (pattern[i] == '?') {
      out.write('[^/]');
      i++;
    } else {
      out.write(RegExp.escape(pattern[i]));
      i++;
    }
  }
  return RegExp('$out\$');
}

/// The entries of the `exclude:` lists of an `analysis_options.yaml`
/// [text]: `(line, glob, annotated)`. Read by hand, not as YAML, because
/// the comment block above an entry is part of what is checked: an entry is
/// annotated when that block, or its own trailing comment, holds `hides:`.
List<(int, String, bool)> analyzerExcludes(String text) {
  final found = <(int, String, bool)>[];
  var inList = false;
  var indent = 0;
  var comments = <String>[];
  final lines = text.split('\n');
  for (var n = 0; n < lines.length; n++) {
    final line = lines[n];
    final stripped = line.trim();
    final lineIndent = line.length - line.trimLeft().length;
    if (RegExp(r'^\s*exclude:\s*$').hasMatch(line)) {
      inList = true;
      indent = lineIndent;
      comments = [];
      continue;
    }
    if (!inList) continue;
    if (stripped.isEmpty) {
      comments = [];
      continue;
    }
    if (stripped.startsWith('#')) {
      comments.add(stripped);
      continue;
    }
    if (lineIndent <= indent) {
      inList = false;
      continue;
    }
    final item = RegExp(r'^\s*-\s*(.+?)\s*(?:#\s*(.*))?$').firstMatch(line);
    if (item == null) {
      inList = false;
      continue;
    }
    final trailing = item.group(2) ?? '';
    final annotated =
        comments.any((c) => c.contains('hides:')) ||
        trailing.contains('hides:');
    var glob = item.group(1)!.trim();
    if (glob.length >= 2 &&
        (glob.startsWith('"') || glob.startsWith("'")) &&
        glob.endsWith(glob[0])) {
      glob = glob.substring(1, glob.length - 1);
    }
    found.add((n + 1, glob, annotated));
    comments = [];
  }
  return found;
}

/// `code.analyzer-excludes`.
class AnalyzerExcludesRule extends CheckRule {
  const AnalyzerExcludesRule();

  @override
  String get id => 'code.analyzer-excludes';

  @override
  int get version => 1;

  @override
  String get title =>
      'An analyzer exclusion of the package\'s own lib/ says '
      'what it hides';

  @override
  String get rationale =>
      'an excluded subtree stops being analyzed and may stop compiling '
      'unseen (tom_reflector lib/src/ast/**: 855 errors after seven months); '
      'the exclusion states what it hides and why '
      '(_bin/check_analyzer_excludes.py)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(
    fileGlobs: ['analysis_options.yaml'],
    natures: dartNatures,
  );

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['analysis_options.yaml', 'lib/**.dart']);

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final s = context.snapshot;
    final prefix = context.scope.path.isEmpty ? '' : '${context.scope.path}/';
    final options = '${prefix}analysis_options.yaml';
    final text = s.text(options);
    if (text == null) return const [];
    final lib = [
      for (final f in s.glob('lib/**.dart')) f.substring(prefix.length),
    ];
    if (lib.isEmpty) return const [];
    final out = <RuleFinding>[];
    for (final (line, glob, annotated) in analyzerExcludes(text)) {
      if (annotated) continue;
      final matcher = analyzerGlob(glob);
      final hidden = lib.where(matcher.hasMatch).length;
      if (hidden == 0) continue;
      out.add(
        RuleFinding(
          'code.analyzer-excludes.unannotated',
          'excludes $hidden file(s) of the package\'s own lib/ from analysis '
              'without saying what it hides: lift it (and fix what it '
              'hid), or note above it `# hides: <what, why, measured when>`',
          file: options,
          line: line,
          evidence: glob,
        ),
      );
    }
    return out;
  }
}
