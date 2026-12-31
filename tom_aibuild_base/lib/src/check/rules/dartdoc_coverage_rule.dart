// ignore_for_file: deprecated_member_use
//
// analyzer 14 is mid-migration on the AST accessors this walk needs: some
// carry a `@Deprecated` pointing at a successor that is not yet the shape of
// what is returned here. The uses are correct against the shipped API.

/// `dartdoc.coverage`: a package's public API is documented at or above the
/// floor its `buildkit.yaml` states (`dartdoc.coverage: {floor: <percent>}`),
/// and the package enables `public_member_api_docs`.
///
/// **A ratchet.** The floor is the coverage measured when the package was
/// switched on, raised as documentation lands; it never falls. A measurement
/// below it fails; lowering a floor by hand is the check switched off, and
/// the diff of the `buildkit.yaml` says so. A package without a floor is not
/// measured: a generated package (its emitter owns its comments) and one
/// outside documentation scope simply carry none.
///
/// **What is counted.** Every public declaration of `lib/**.dart` and every
/// public member of one, parsed rather than resolved (whether a declaration
/// carries a doc comment is a syntactic question). Excluded as
/// `public_member_api_docs` excludes them: `main`, private names, an
/// `@override` member (its comment is inherited), a setter whose getter
/// exists (one property in `dart doc`). The lint has no denominator, so it
/// cannot state a percentage; this rule gives the denominator, the lint holds
/// the bar at edit time, and a measured package needs both.
///
/// **What it cannot see.** A doc comment's worth: `/// The name.` on
/// `String name` counts as documented. The percentage is the floor of the
/// truth, never the truth.
///
/// The port of tom_specs_clitool's `:gate-doc-coverage`.
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:path/path.dart' as p;

import 'package:tom_build_kit_base/tom_build_kit_base.dart' show ConfigOrigin;
import '../rule.dart';
import 'rule_process.dart' show dartNatures;

const _levels = {
  ConfigOrigin.workspace,
  ConfigOrigin.repository,
  ConfigOrigin.project,
};

/// One package's measured public-API documentation coverage.
class DocCoverage {
  const DocCoverage({
    required this.total,
    required this.documented,
    required this.undocumented,
    required this.lintEnabled,
  });

  /// Public declarations found: the denominator.
  final int total;

  /// Of those, the ones carrying a doc comment.
  final int documented;

  /// The undocumented ones, as `<file under lib>:<name>`, sorted.
  final List<String> undocumented;

  /// Whether the package enables `public_member_api_docs`.
  final bool lintEnabled;

  /// Coverage as a whole percent, floored; 100 only when nothing is missing.
  int get percent {
    if (total == 0) return 100;
    final floored = (100 * documented / total).floor();
    return documented == total ? 100 : (floored == 100 ? 99 : floored);
  }
}

/// Measures the package at [packagePath]: every `lib/**.dart` file's public
/// declarations and the public members of each.
DocCoverage measureDocCoverage(String packagePath) {
  final libDir = Directory(p.join(packagePath, 'lib'));
  final files = libDir.existsSync()
      ? (libDir
            .listSync(recursive: true)
            .whereType<File>()
            .map((f) => f.path)
            .where((f) => f.endsWith('.dart'))
            .toList()
          ..sort())
      : <String>[];
  final undocumented = <String>[];
  var total = 0;
  var documented = 0;
  void count(String label, Comment? doc) {
    total++;
    if (doc != null) {
      documented++;
    } else {
      undocumented.add(label);
    }
  }

  for (final path in files) {
    final unit = parseFile(
      path: p.normalize(p.absolute(path)),
      featureSet: FeatureSet.latestLanguageVersion(),
    ).unit;
    final where = p.split(p.relative(path, from: libDir.path)).join('/');
    for (final decl in unit.declarations) {
      _countDeclaration(decl, where, count);
    }
  }
  return DocCoverage(
    total: total,
    documented: documented,
    undocumented: undocumented..sort(),
    lintEnabled: _lintEnabled(packagePath),
  );
}

/// Whether [name] is public — Dart's own rule, plus the entry point.
///
/// `main` is excluded because an entry point is not API; the lint agrees, and
/// a package would otherwise be marked down for a `main` nobody calls.
bool _isPublic(String name) => name.isNotEmpty && !name.startsWith('_');

/// Whether [node] carries `@override`, whose comment is inherited.
bool _isOverride(AnnotatedNode node) =>
    node.metadata.any((a) => a.name.name == 'override');

/// Counts one top-level declaration and, for a type, its public members.
void _countDeclaration(
  CompilationUnitMember decl,
  String where,
  void Function(String label, Comment? doc) count,
) {
  if (decl is TopLevelVariableDeclaration) {
    for (final v in decl.variables.variables) {
      if (_isPublic(v.name.lexeme)) {
        count('$where:${v.name.lexeme}', decl.documentationComment);
      }
    }
    return;
  }
  if (decl is FunctionDeclaration) {
    final name = decl.name.lexeme;
    if (name == 'main' || !_isPublic(name)) return;
    count('$where:$name', decl.documentationComment);
    return;
  }
  final declName = _unitMemberName(decl);
  if (declName != null) {
    if (!_isPublic(declName)) return;
    count('$where:$declName', decl.documentationComment);
  }
  if (decl is ClassDeclaration) {
    _countMembers(
      decl.namePart.typeName.lexeme,
      where,
      decl.body.members,
      count,
    );
  } else if (decl is MixinDeclaration) {
    _countMembers(decl.name.lexeme, where, decl.body.members, count);
  } else if (decl is ExtensionDeclaration) {
    _countMembers(decl.name?.lexeme ?? '', where, decl.body.members, count);
  } else if (decl is EnumDeclaration) {
    final owner = decl.namePart.typeName.lexeme;
    for (final c in decl.body.constants) {
      count('$where:$owner.${c.name.lexeme}', c.documentationComment);
    }
    _countMembers(owner, where, decl.body.members, count);
  }
}

/// Counts the public members of a type body.
///
/// Three exclusions, each matching `public_member_api_docs` and each for its
/// reason: an **`@override`** member inherits its supertype's comment; a
/// **setter whose getter exists** is half of one read/write property that
/// `dart doc` renders as a single entry carrying the getter's text; and a
/// **private** name is not API.
void _countMembers(
  String owner,
  String where,
  List<ClassMember> members,
  void Function(String label, Comment? doc) count,
) {
  if (owner.isEmpty) return;
  final getters = <String>{
    for (final m in members)
      if (m is MethodDeclaration && m.isGetter) m.name.lexeme,
  };
  for (final m in members) {
    if (_isOverride(m)) continue;
    if (m is FieldDeclaration) {
      for (final v in m.fields.variables) {
        if (_isPublic(v.name.lexeme)) {
          count('$where:$owner.${v.name.lexeme}', m.documentationComment);
        }
      }
    } else if (m is MethodDeclaration) {
      final name = m.name.lexeme;
      if (!_isPublic(name)) continue;
      if (m.isSetter && getters.contains(name)) continue;
      count('$where:$owner.$name', m.documentationComment);
    } else if (m is ConstructorDeclaration) {
      final n = m.name?.lexeme;
      if (n != null && !_isPublic(n)) continue;
      count('$where:$owner.${n ?? "new"}()', m.documentationComment);
    }
  }
}

/// Whether [packagePath] enables `public_member_api_docs`.
bool _lintEnabled(String packagePath) {
  final f = File(p.join(packagePath, 'analysis_options.yaml'));
  if (!f.existsSync()) return false;
  for (final line in f.readAsLinesSync()) {
    final t = line.trim();
    if (t.startsWith('#')) continue;
    if (t.startsWith('public_member_api_docs:') && t.endsWith('true')) {
      return true;
    }
  }
  return false;
}

/// The declared name of a named top-level declaration — what analyzer 10's
/// `NamedCompilationUnitMember` gave (an extension never was one) — or null
/// for any other member, which the caller counts on its own.
String? _unitMemberName(CompilationUnitMember decl) => switch (decl) {
  ClassDeclaration(:final namePart) => namePart.typeName.lexeme,
  EnumDeclaration(:final namePart) => namePart.typeName.lexeme,
  ExtensionTypeDeclaration(:final namePart) => namePart.typeName.lexeme,
  MixinDeclaration(:final name) => name.lexeme,
  TypeAlias(:final name) => name.lexeme,
  _ => null,
};

/// `dartdoc.coverage`.
class DartdocCoverageRule extends CheckRule {
  const DartdocCoverageRule();

  @override
  String get id => 'dartdoc.coverage';

  @override
  int get version => 1;

  @override
  String get title =>
      'A package\'s public API is documented at or above its floor';

  @override
  String get rationale =>
      'A documentation sweep without a check is a photograph rather than a '
      'standard: coverage decays unnoticed. The floor in the package\'s '
      'buildkit.yaml records the bar and only rises; public_member_api_docs '
      'holds it at edit time (tom_specs_clitool\'s :gate-doc-coverage)';

  @override
  RuleRunClass get runClass => RuleRunClass.project;

  @override
  RuleTarget get target => const RuleTarget(natures: dartNatures);

  @override
  RuleInputs get inputs =>
      const RuleInputs(globs: ['lib/**.dart', 'analysis_options.yaml']);

  @override
  List<RuleParameter> get parameters => const [
    RuleParameter(
      'floor',
      defaultValue: null,
      levels: _levels,
      description:
          'The coverage the package may not fall below, a whole percent '
          '(0-100); it only rises. Without one the package is not measured.',
    ),
  ];

  @override
  Future<List<RuleFinding>> check(RuleContext context) async {
    final setting = context.parameters['floor'];
    if (setting == null) return const [];
    final scope = context.scope.path;
    final prefix = scope.isEmpty ? '' : '$scope/';
    final floor = setting is int ? setting : int.tryParse('$setting');
    if (floor == null || floor < 0 || floor > 100) {
      return [
        RuleFinding(
          'dartdoc.coverage.bad-floor',
          'the floor `$setting` is no whole percent from 0 to 100',
          file: '${prefix}buildkit.yaml',
        ),
      ];
    }
    final c = measureDocCoverage(context.snapshot.absolute(scope));
    return [
      if (!c.lintEnabled)
        RuleFinding(
          'dartdoc.coverage.no-lint',
          'the package does not enable `public_member_api_docs` in its '
              'analysis_options.yaml: the floor records the bar, the lint '
              'holds it at edit time, and a measured package needs both',
          file: '${prefix}analysis_options.yaml',
        ),
      if (c.percent < floor)
        RuleFinding(
          'dartdoc.coverage.below-floor',
          'public-API documentation coverage ${c.percent}% '
              '(${c.documented}/${c.total}) is below the floor of $floor%; '
              'undocumented: ${c.undocumented.take(5).join(', ')}'
              '${c.undocumented.length > 5 ? ', +${c.undocumented.length - 5} more' : ''}',
          file: '${prefix}lib',
          evidence: '${c.percent}% < $floor%',
          repeat: 'cd $scope && dart analyze',
        ),
    ];
  }
}
