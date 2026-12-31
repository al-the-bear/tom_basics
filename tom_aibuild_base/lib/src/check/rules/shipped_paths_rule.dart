/// `dart.shipped-paths`: every relative path literal in a script a published
/// package ships resolves inside that package.
///
/// **Why.** A consumer runs what a package's `example/` (or `bin/`, `tool/`)
/// invites them to run, from a hosted install that holds the package and
/// nothing beside it. A script reading `../../other_package/sample.yaml`
/// resolves in the repository and names nothing from the archive: the package
/// resolves, the code compiles, and the script fails only when it is run.
/// `dart.shipped-imports` catches the same escape in a directive, where the
/// compiler would catch it too; a path literal fails silently, at run time.
///
/// **Two resolution bases.** `File('x')` resolves against the current
/// directory, the package root under `dart run` and `dart test`;
/// `Platform.script.resolve('x')` against the script's own folder. Which one
/// applies is not visible from the literal, so a literal passes when it lands
/// on something that exists inside the package from *either* base, and is
/// reported only when neither does: the rule reports paths that can be shown
/// to be wrong.
///
/// **What is scanned.** The Dart files of the package's shipped script
/// directories (`directories`: `example`, `examples`, `bin`, `tool`, `test` —
/// `dart pub publish` ships `test/`, and a shipped test reaching out of its
/// package is the same defect), listed from disk so a script not committed
/// yet is checked as it will ship; files pub leaves out (`.pubignore`, else
/// `.gitignore`, read as `dart.shipped-imports` reads them) and `exclude` are
/// not. Only a literal beginning `../` is a candidate: a path that never
/// climbs cannot leave the package. Comment lines and `import` / `export` /
/// `part` lines are not scanned (prose may name a neighbour; a directive is
/// `dart.shipped-imports`'), nor a line carrying [notAPathMarker] (a `../`
/// string that is no file path, e.g. a document place).
///
/// **What it cannot see.** A path assembled from components
/// (`p.join(root, 'pkg', 'x')`) carries no `../` literal; recognising one is
/// evaluation, not a lexical scan.
///
/// The port of tom_specs_clitool's `:gate-shipped-paths`.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart' show ConfigOrigin;
import '../rule.dart';
import 'rule_process.dart' show dartNatures;
import 'shipped_imports_rule.dart'
    show pubIgnorePatterns, pubIgnored, publishesNowhere;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// The shipped directories `dart.shipped-paths` scans by default.
const defaultShippedScriptDirs = ['example', 'examples', 'bin', 'tool', 'test'];

/// The trailing comment that marks the `../` literals of its line as no path
/// (a document place, not a file).
const notAPathMarker = '// shipped-path: not a path';

/// A `'…'` or `"…"` literal starting with at least one `../` segment.
final _climbingLiteral = RegExp('''['"]((?:\\.\\./)+[^'"\\n]*)['"]''');

/// Whether [line] is a comment or a directive (not scanned).
bool _isCommentOrDirective(String line) {
  final t = line.trimLeft();
  return t.startsWith('//') ||
      t.startsWith('*') ||
      t.startsWith('/*') ||
      t.startsWith('import ') ||
      t.startsWith('export ') ||
      t.startsWith('part ');
}

/// One path literal that resolves nowhere inside its package.
class EscapingPathLiteral {
  const EscapingPathLiteral(this.file, this.line, this.literal);

  /// The file holding it, relative to the package, with `/`.
  final String file;

  /// Its 1-based line.
  final int line;

  /// The literal as written.
  final String literal;

  @override
  String toString() => '$file:$line  $literal';
}

/// Every escaping path literal of the package at [packageDir]: the Dart files
/// of [directories] that pub ships (its `.pubignore`, else `.gitignore`) and
/// [exclude] (patterns as `.pubignore` lines) does not name.
List<EscapingPathLiteral> findEscapingPathLiterals(
  String packageDir, {
  List<String> directories = defaultShippedScriptDirs,
  List<String> exclude = const [],
}) {
  final root = p.normalize(p.absolute(packageDir));
  if (!Directory(root).existsSync()) return const [];
  final patterns = pubIgnorePatterns(root);
  final out = <EscapingPathLiteral>[];
  bool inside(String path) {
    final n = p.normalize(path);
    return (n == root || p.isWithin(root, n)) &&
        (File(n).existsSync() || Directory(n).existsSync());
  }

  for (final name in directories) {
    final dir = Directory(p.join(root, name));
    if (!dir.existsSync()) continue;
    final files = [
      for (final e in dir.listSync(recursive: true, followLinks: false))
        if (e is File && e.path.endsWith('.dart')) e.path,
    ]..sort();
    for (final file in files) {
      final relative = p.split(p.relative(file, from: root)).join('/');
      if (relative.split('/').contains('.dart_tool')) continue;
      if (pubIgnored(relative, patterns)) continue;
      if (exclude.isNotEmpty && pubIgnored(relative, exclude)) continue;
      final lines = File(file).readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (_isCommentOrDirective(line) || line.contains(notAPathMarker)) {
          continue;
        }
        for (final m in _climbingLiteral.allMatches(line)) {
          final literal = m.group(1)!;
          // The two bases a Dart path literal resolves against.
          if (inside(p.join(p.dirname(file), literal)) ||
              inside(p.join(root, literal))) {
            continue;
          }
          out.add(EscapingPathLiteral(relative, i + 1, literal));
        }
      }
    }
  }
  return out;
}

/// `dart.shipped-paths`.
class ShippedPathsRule extends CheckRule {
  const ShippedPathsRule();

  @override
  String get id => 'dart.shipped-paths';

  @override
  int get version => 1;

  @override
  String get title =>
      'A published package\'s shipped scripts read no path outside it';

  @override
  String get rationale =>
      'A consumer runs a shipped example, tool or test from a hosted install '
      'that holds the package and nothing beside it: a relative path literal '
      'that leaves the package resolves in the repository and names nothing '
      'there (tom_specs_clitool\'s :gate-shipped-paths)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  /// A literal's verdict depends on whether its target exists anywhere in
  /// the package: never cached (a read of the shipped scripts).
  @override
  RuleInputs get inputs => const RuleInputs(
    globs: ['pubspec.yaml', '.pubignore', '.gitignore', '**.dart'],
    deterministic: false,
  );

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'enabled',
      defaultValue: false,
      levels: _levels,
      description:
          'Run the rule (opt-in: switch a published package on once its '
          'shipped scripts read only what it ships).',
    ),
    RuleParameter(
      'directories',
      defaultValue: defaultShippedScriptDirs,
      levels: _levels,
      description: 'The shipped script directories scanned, package-relative.',
    ),
    RuleParameter(
      'exclude',
      defaultValue: <String>[],
      levels: _levels,
      description:
          'Shipped files not checked (package-relative patterns, matched as '
          'the .pubignore lines are). Prefer naming a workspace-bound file in '
          'the .pubignore: then it does not ship at all.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    if (context.parameters['enabled'] != true) return const [];
    final scope = context.scope.path;
    final dir = context.snapshot.absolute(scope);
    final pubspec = File(p.join(dir, 'pubspec.yaml'));
    if (!pubspec.existsSync()) return const [];
    if (publishesNowhere(pubspec.readAsStringSync())) return const [];
    List<String> strings(Object? v, List<String> fallback) => v is List
        ? [for (final x in v) '$x']
        : v is String
        ? [v]
        : fallback;
    return [
      for (final e in findEscapingPathLiterals(
        dir,
        directories: strings(
          context.parameters['directories'],
          defaultShippedScriptDirs,
        ),
        exclude: strings(context.parameters['exclude'], const []),
      ))
        RuleFinding(
          'dart.shipped-paths.outside-package',
          'reads `${e.literal}`, which resolves to nothing inside its package '
              'from the package root or the script\'s folder, and is absent '
              'from the archive a consumer installs: ship the data inside '
              'the package, or name the script in the package\'s .pubignore',
          file: scope.isEmpty ? e.file : '$scope/${e.file}',
          line: e.line,
          evidence: e.literal,
        ),
    ];
  }
}
