/// One public symbol of a package, as the exported-API reader of the
/// application lists it (`BuildKitHooks.exportedSymbols`, read with the
/// analyzer in tom_aibuild_base) and `:unreferenced` audits it.
library;

import 'package:path/path.dart' as p;

/// One exported symbol the audit checked.
class ExportedSymbol {
  const ExportedSymbol({
    required this.package,
    required this.file,
    required this.line,
    required this.symbol,
    required this.kind,
    required this.namedInOwnFile,
    required this.usedWithinDeclaration,
    this.declaredTestSeam = false,
  });

  final String package;

  /// Absolute path of the declaring file.
  final String file;
  final int line;

  /// `Name` or `Type.member`.
  final String symbol;

  /// `class`, `function`, `getter`, `method`, `field`, `constructor`, …
  final String kind;

  /// Whether the declaring file names the symbol outside its own declaration
  /// — outside the body of the type that holds it, for a member.
  final bool namedInOwnFile;

  /// Whether the symbol is used **inside** its own declaration — by its own
  /// type's other members, for a member. An unreferenced symbol that is has
  /// the wrong visibility and becomes private; one that is not is deleted.
  final bool usedWithinDeclaration;

  /// Whether the declaration — or the type that holds it — is marked
  /// `@visibleForTesting`: a test seam, stated where it is.
  final bool declaredTestSeam;

  @override
  String toString() => '$package $symbol ($kind) at ${p.basename(file)}:$line';
}
