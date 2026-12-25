/// The kinds of generated files the dirty-work scan names, and the freshness
/// check that lets the decision document offer "commit as generated"
/// (workspace_tooling part Hygiene, rule 2; DP-part-hygiene-2).
///
/// A generated file's kind and writing step come from the model's table
/// (tom_aibuild_base `generatedKinds`). A kind with a freshness rule
/// (`generated.fresh`: D4rt bridges via `d4rtgen --dry-run`, reflection
/// files via `reflectiongenerator --check`) is checked per package; a file
/// the rule confirms is what its generator writes from the current inputs.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

/// One kind of generated file, as the scan names it.
class DwKind {
  /// A kind with its [id], [title], writing [step] and, when it has one,
  /// its freshness rule and the package nature the rule checks it under.
  const DwKind({
    required this.id,
    required this.title,
    required this.step,
    this.freshnessRule,
    this.freshnessNature,
  });

  /// The model's id, e.g. `d4rt-bridge`.
  final String id;

  /// What the files are, for people.
  final String title;

  /// The step that writes them, e.g. `buildkit :d4rtgen`.
  final String step;

  /// The check rule confirming a file of the kind, or null.
  final String? freshnessRule;

  /// The package nature [freshnessRule] checks the kind under.
  final String? freshnessNature;

  /// Whether the kind has a freshness check.
  bool get hasFreshnessCheck => freshnessRule != null;
}

/// The kind of a repository-relative path, or null for a file no tool writes.
typedef DwKindOf = DwKind? Function(String path);

DwKind _fromModel(GeneratedKind k) => DwKind(
  id: k.id,
  title: k.title,
  step: k.step,
  freshnessRule: k.freshnessRule,
  freshnessNature: k.freshnessNature,
);

/// The kind of [path] by the model's table (tom_aibuild_base
/// `generatedKindOf`), or null.
DwKind? dwDefaultKindOf(String path) {
  final kind = generatedKindOf(path);
  return kind == null ? null : _fromModel(kind);
}

/// The kind with [id] in the model's table, or null.
DwKind? dwKindById(String id) {
  final kind = generatedKindById(id);
  return kind == null ? null : _fromModel(kind);
}

/// One generated file the freshness check is asked about.
class DwFreshnessFile {
  /// [path] relative to its repository, of [kind] (which has a check).
  const DwFreshnessFile(this.path, this.kind);

  /// Relative to the repository, with `/`.
  final String path;
  final DwKind kind;
}

/// The freshness check: of [files] (in the repository at [repo], under the
/// Tom root [root]), the paths it confirms. A file it does not confirm —
/// stale, or the check could not run — is not in the answer.
typedef DwFreshnessCheck =
    Future<Set<String>> Function(
      String root,
      String repo,
      List<DwFreshnessFile> files,
    );

/// The package folder of [file] (absolute): the nearest folder at or above
/// it, inside [repo], holding a `pubspec.yaml`; null when none.
String? dwPackageOf(String repo, String file) {
  var dir = p.dirname(file);
  final top = p.normalize(repo);
  while (p.isWithin(top, dir) || p.equals(top, dir)) {
    if (File(p.join(dir, 'pubspec.yaml')).existsSync()) return dir;
    if (p.equals(top, dir)) break;
    dir = p.dirname(dir);
  }
  return null;
}

/// The default freshness check: the rule `generated.fresh` of
/// tom_aibuild_base, run once per package with the natures of the kinds
/// found in it. A file is confirmed when the rule names no finding for it
/// and no finding for the package as a whole (the tool missing or failing,
/// the package not resolved). A file outside a package is not confirmed.
Future<Set<String>> dwRuleFreshness(
  String root,
  String repo,
  List<DwFreshnessFile> files,
) async {
  final byPackage = <String, List<DwFreshnessFile>>{};
  for (final f in files) {
    final pkg = dwPackageOf(repo, p.join(repo, p.joinAll(f.path.split('/'))));
    if (pkg == null) continue;
    byPackage.putIfAbsent(pkg, () => []).add(f);
  }
  final confirmed = <String>{};
  for (final MapEntry(key: pkg, value: list) in byPackage.entries) {
    confirmed.addAll(await _checkPackage(root, repo, pkg, list));
  }
  return confirmed;
}

String _rootRel(String root, String abs) =>
    p.split(p.relative(abs, from: root)).join('/');

Future<Set<String>> _checkPackage(
  String root,
  String repo,
  String pkg,
  List<DwFreshnessFile> files,
) async {
  final scopePath = _rootRel(root, pkg);
  final natures = {for (final f in files) f.kind.freshnessNature!}.toList()
    ..sort();
  final List<RuleFinding> findings;
  try {
    findings = await const GeneratedFreshRule().check(
      RuleContext(
        scope: RuleScope(
          RuleRunClass.project,
          scopePath,
          projectId: p.basename(pkg),
          natures: natures,
        ),
        parameters: const {},
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: scopePath,
          files: const [],
        ),
      ),
    );
  } on Object {
    return const {};
  }
  final packageFails = findings.any(
    (f) => f.file == null || f.code == 'generated.fresh.not-resolved',
  );
  if (packageFails) return const {};
  final named = {for (final f in findings) f.file};
  return {
    for (final f in files)
      if (!named.contains(_rootRel(root, p.join(repo, f.path)))) f.path,
  };
}
