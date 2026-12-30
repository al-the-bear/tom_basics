/// The unreferenced-export audit: every public symbol a package exports from
/// `lib/` — a top-level declaration behind one of its `lib/*.dart` entry
/// points, or a public member of such a type — that **no other `lib/` or
/// `bin/` file names** reaches a user through nothing.
///
/// A feature that only its tests build, a getter nothing reads, a setting
/// that is edited and saved and does nothing: each looks finished, and is
/// found by a person noticing, which is the detector that does not scale.
/// This is the one that does.
///
/// **What counts as a consumer.** A `lib/` file of any audited package or of
/// any package in a consumer repository, a `bin/` file of an audited package,
/// or the `lib/` of a runnable application kept as an audited package's
/// `example/` — anywhere **outside the symbol's own declaration**: another
/// file, or the declaring file beyond the declaration itself (for a member,
/// beyond the body of the type that holds it). A `bin/` entry point is a path
/// a person can reach, which is the criterion. The declaration's own span
/// does not count, because that is where the dead shape lives: a field read by
/// its own type's codec and getter and by nothing else is named three times
/// and consumed nowhere. The rest of the file does count — a catalog that
/// registers the functions declared beside it is how they are reached. A
/// README is not a consumer, a test is not a consumer, `example/` and `tool/`
/// are not consumers. A finding says whether a test names it, because "built
/// by tests and nowhere else" is the shape worth recognising at once.
///
/// **What counts as exported.** The names each `lib/*.dart` entry point puts
/// in its export namespace (`exportedDeclarationsOf`, with `show`/`hide`
/// applied), and for a class, mixin, enum, extension or extension type among
/// them, its public members: methods, getters, setters, fields and named
/// constructors. Not members marked `@override`, not operators, not
/// `toString`/`hashCode`/`==`/`noSuchMethod`, not enum constants (reached by
/// `values` as often as by name), and not an extension's own name, which no
/// call site writes.
///
/// **Naming is textual, deliberately.** A symbol is referenced when its name
/// appears as an identifier in a consumer, comments stripped, strings kept.
/// That over-approximates, and the direction of the error is the safe one:
/// the audit can miss a dead symbol with a common name, and never reports a
/// live one. Resolving references would need every package's analysis context
/// and would still not see a name reached through a generated bridge or a
/// reflection table.
///
/// **Test seams are declared where they are.** A member that exists so a
/// suite can drive or observe what production does internally is marked
/// `@visibleForTesting`. The audit accepts such a symbol **when a test names
/// it**, and reports it when none does: a seam nothing uses is dead code with
/// a better excuse.
///
/// **The allowlist.** A symbol unreferenced by design for any other reason is
/// listed with a reason. An entry that no longer matches a finding — the
/// symbol gained a consumer, or is gone — **fails the audit**, so the list
/// cannot outlive what it excuses. An entry naming a type covers its members.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_base/seams.dart'
    show dartCodeWithoutComments, packagesIn;

import '../v2/buildkit_hooks.dart';
import 'exported_symbol.dart';

/// A symbol excused from the audit, and why.
class AllowedUnreferencedExport {
  const AllowedUnreferencedExport(this.package, this.symbol, this.reason);

  /// The declaring package, e.g. `my_app`.
  final String package;

  /// `Name` for a top-level declaration, `Type.member` for a member.
  final String symbol;

  /// Why nothing in `lib/` names it and nothing should. Never empty.
  final String reason;

  @override
  String toString() => '$package $symbol — $reason';
}

/// One symbol nothing in `lib/` or `bin/` names.
class UnreferencedExport {
  const UnreferencedExport(this.symbol, {required this.namedByTests});

  final ExportedSymbol symbol;

  /// Whether some `test/` file names it — "built by tests and nowhere else".
  final bool namedByTests;

  /// What to do about it, as the runner prints it.
  String get verdict => symbol.declaredTestSeam
      ? 'a declared test seam (@visibleForTesting) that no test names: delete it'
      : namedByTests
      ? 'named by tests only: wire it if a spec requires it, else delete it, '
            'or mark it @visibleForTesting if it is a seam'
      : symbol.usedWithinDeclaration
      ? 'named nowhere outside its own declaration (make it private)'
      : 'named nowhere';

  @override
  String toString() => '$symbol — $verdict';
}

/// What one run concluded.
class UnreferencedExportReport {
  const UnreferencedExportReport({
    required this.unreferenced,
    required this.allowed,
    required this.stale,
    required this.checked,
    required this.consumerFiles,
    required this.testSeams,
  });

  /// Findings not excused by the allowlist, sorted by package, file, line.
  final List<UnreferencedExport> unreferenced;

  /// Allowlist entries that matched a finding, with the finding.
  final List<(AllowedUnreferencedExport, UnreferencedExport)> allowed;

  /// Allowlist entries that matched nothing: the symbol is referenced now,
  /// or no longer exists. Either way the entry is stale and fails the audit.
  final List<AllowedUnreferencedExport> stale;

  /// Every exported symbol the run checked, as `package symbol`.
  final List<String> checked;

  /// How many exported symbols were checked. Zero means the scan proved
  /// nothing, and the runner says so.
  int get symbolsChecked => checked.length;

  /// How many `lib/` and `bin/` files were read as consumers.
  final int consumerFiles;

  /// The `@visibleForTesting` symbols nothing in `lib/` names and some test
  /// does — accepted as declared seams, counted so a run says how many.
  final int testSeams;

  bool get holds => unreferenced.isEmpty && stale.isEmpty && symbolsChecked > 0;
}

final _identifier = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

/// Runs the audit over the packages directly under [root] whose name starts
/// with [packagePrefix], except those in [exclude].
///
/// Consumers are the `lib/` and `bin/` of every audited package, the `lib/`
/// of a runnable application kept as an audited package's `example/` (its own
/// pubspec, named with [packagePrefix]), and the `lib/` of every package
/// directly under each of [consumerRepositories] — code that uses the audited
/// packages without being audited itself. Tests are the audited packages'
/// `test/` and the consumer repositories' packages' `test/`: a test seam an
/// application's suite drives is a seam in use.
UnreferencedExportReport auditUnreferencedExports({
  required String root,
  required String packagePrefix,
  Set<String> exclude = const {},
  List<String> consumerRepositories = const [],
  List<AllowedUnreferencedExport> allowlist = const [],
}) {
  final auditedPackages = [
    for (final pubspec in packagesIn(root))
      if (pubspec.name.startsWith(packagePrefix) &&
          !exclude.contains(pubspec.name))
        pubspec,
  ];
  final consumerRoots = <String>[
    for (final pubspec in auditedPackages) ...[
      p.join(pubspec.directory, 'lib'),
      p.join(pubspec.directory, 'bin'),
      for (final app in packagesIn(pubspec.directory))
        if (p.basename(app.directory) == 'example' &&
            app.name.startsWith(packagePrefix))
          p.join(app.directory, 'lib'),
    ],
    for (final repository in consumerRepositories)
      for (final pubspec in packagesIn(repository))
        p.join(pubspec.directory, 'lib'),
  ];
  final testRoots = [
    for (final pubspec in auditedPackages) p.join(pubspec.directory, 'test'),
    for (final repository in consumerRepositories)
      for (final pubspec in packagesIn(repository))
        p.join(pubspec.directory, 'test'),
  ];

  // name → the consumer files that contain it as an identifier.
  final namedIn = <String, Set<String>>{};
  var consumerFiles = 0;
  for (final file in _dartFilesUnder(consumerRoots)) {
    consumerFiles++;
    for (final name in _identifiersIn(file)) {
      namedIn.putIfAbsent(name, () => {}).add(file);
    }
  }
  final namedInTests = <String>{};
  for (final file in _dartFilesUnder(testRoots)) {
    namedInTests.addAll(_identifiersIn(file));
  }

  bool referenced(String name, String declaringFile) {
    final files = namedIn[name];
    if (files == null) return false;
    return files.any((f) => f != declaringFile);
  }

  final findings = <UnreferencedExport>[];
  final checked = <String>[];
  var testSeams = 0;
  final exportedSymbolsOf = BuildKitHooks.need(
    BuildKitHooks.current.exportedSymbols,
    'reading a package\'s exported API',
  );
  for (final pubspec in auditedPackages) {
    for (final symbol in exportedSymbolsOf(pubspec.directory, pubspec.name)) {
      checked.add('${pubspec.name} ${symbol.symbol}');
      final name = symbol.symbol.contains('.')
          ? symbol.symbol.substring(symbol.symbol.indexOf('.') + 1)
          : symbol.symbol;
      if (symbol.namedInOwnFile || referenced(name, symbol.file)) continue;
      final namedByTests = namedInTests.contains(name);
      if (symbol.declaredTestSeam && namedByTests) {
        testSeams++;
        continue;
      }
      findings.add(UnreferencedExport(symbol, namedByTests: namedByTests));
    }
  }
  findings.sort((a, b) {
    final byPackage = a.symbol.package.compareTo(b.symbol.package);
    if (byPackage != 0) return byPackage;
    final byFile = a.symbol.file.compareTo(b.symbol.file);
    if (byFile != 0) return byFile;
    return a.symbol.line.compareTo(b.symbol.line);
  });

  final allowed = <(AllowedUnreferencedExport, UnreferencedExport)>[];
  final stale = <AllowedUnreferencedExport>[];
  final remaining = <UnreferencedExport>[];
  final matched = <UnreferencedExport>{};
  for (final entry in allowlist) {
    final hits = [
      for (final f in findings)
        if (f.symbol.package == entry.package &&
            (f.symbol.symbol == entry.symbol ||
                f.symbol.symbol.startsWith('${entry.symbol}.')))
          f,
    ];
    if (hits.isEmpty) {
      stale.add(entry);
    } else {
      for (final hit in hits) {
        allowed.add((entry, hit));
        matched.add(hit);
      }
    }
  }
  for (final finding in findings) {
    if (!matched.contains(finding)) remaining.add(finding);
  }

  return UnreferencedExportReport(
    unreferenced: remaining,
    allowed: allowed,
    stale: stale,
    checked: List.unmodifiable(checked),
    consumerFiles: consumerFiles,
    testSeams: testSeams,
  );
}

Iterable<String> _dartFilesUnder(List<String> roots) sync* {
  for (final root in roots) {
    final dir = Directory(root);
    if (!dir.existsSync()) continue;
    for (final entity in dir.listSync(recursive: true, followLinks: false)) {
      if (entity is File && entity.path.endsWith('.dart')) {
        yield p.normalize(p.absolute(entity.path));
      }
    }
  }
}

/// Every identifier in [file], comments stripped, strings kept.
Set<String> _identifiersIn(String file) {
  final code = dartCodeWithoutComments(File(file).readAsStringSync());
  return {for (final m in _identifier.allMatches(code)) m.group(0)!};
}

