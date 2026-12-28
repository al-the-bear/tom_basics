/// The public API of a Dart package as its entry points export it: the
/// top-level declarations of every `lib/*.dart` library (`show` / `hide`
/// applied) and the public members of the types among them, read with the
/// analyzer's parser. Shared by `buildkit :unreferenced` (what nothing names)
/// and the API-summary check (`docs.api-summary`, `buildkit :apisummary`:
/// what no summary names).
library;

import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/token.dart';
import 'package:path/path.dart' as p;
import 'package:tom_build_base/seams.dart'
    show PublicDeclaration, exportedDeclarationsOf;

/// Members that implement `Object` and are named by the language, not by a
/// consumer.
const _objectMembers = {'toString', 'hashCode', 'noSuchMethod', 'runtimeType'};

final _identifier = RegExp(r'[A-Za-z_$][A-Za-z0-9_$]*');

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

/// The public API of the package [packageName] at [packageDir]: the
/// top-level declarations its `lib/*.dart` entry points export
/// (`exportedDeclarationsOf`, with `show`/`hide` applied), and for a type
/// among them its public members — methods, getters, setters, fields and
/// named constructors; not `@override` members, operators or the `Object`
/// members. An extension's own name is left out unless
/// [includeExtensionNames]: no call site writes it, but a document does.
/// Top-level variables only with [includeVariables].
List<ExportedSymbol> exportedSymbolsOf(
  String packageDir,
  String packageName, {
  bool includeExtensionNames = false,
  bool includeVariables = false,
  List<String> alsoFrom = const [],
}) {
  final exported = exportedTopLevelOf(
    packageDir,
    includeVariables: includeVariables,
    alsoFrom: alsoFrom,
  );
  final byFile = <String, Set<String>>{};
  for (final d in exported.values) {
    byFile.putIfAbsent(p.normalize(p.absolute(d.file)), () => {}).add(d.name);
  }
  return [
    for (final entry in byFile.entries)
      ..._symbolsDeclaredIn(
        entry.key,
        packageName,
        entry.value,
        includeExtensionNames: includeExtensionNames,
      ),
  ];
}

/// The top-level declarations the `lib/*.dart` entry points of the package
/// at [packageDir] export, by name; top-level variables only with
/// [includeVariables]. [alsoFrom] names the folders of packages whose API
/// this package re-exports and documents as its own (a package split in
/// two, the part that moved re-exported by the one that stayed): their entry
/// points count as this package's.
Map<String, PublicDeclaration> exportedTopLevelOf(
  String packageDir, {
  bool includeVariables = false,
  List<String> alsoFrom = const [],
}) {
  final exported = <String, PublicDeclaration>{};
  for (final entryPoint in [
    ..._entryPointsOf(packageDir),
    for (final other in alsoFrom) ..._entryPointsOf(other),
  ]) {
    for (final e in exportedDeclarationsOf(
      entryPoint,
      includeVariables: includeVariables,
    ).entries) {
      exported.putIfAbsent(e.key, () => e.value);
    }
  }
  return exported;
}

/// The `lib/*.dart` files of [packageDir]: its public entry points.
List<String> _entryPointsOf(String packageDir) {
  final lib = Directory(p.join(packageDir, 'lib'));
  if (!lib.existsSync()) return const [];
  return [
    for (final entity in lib.listSync().whereType<File>())
      if (entity.path.endsWith('.dart')) entity.path,
  ]..sort();
}

/// The exported symbols declared in [file]: the top-level declarations whose
/// names are in [wanted], and the public members of those that are types.
List<ExportedSymbol> _symbolsDeclaredIn(
  String file,
  String package,
  Set<String> wanted, {
  bool includeExtensionNames = false,
}) {
  final result = parseString(
    content: File(file).readAsStringSync(),
    path: file,
    throwIfDiagnostics: false,
  );
  final lines = result.lineInfo;
  final found = <ExportedSymbol>[];

  // Every identifier occurrence in the file with its offset — identifier
  // tokens, and identifiers inside string literals, so a name a table holds
  // as a string is a use. Comments are not tokens, so they do not count.
  final occurrences = <String, List<int>>{};
  for (
    var token = result.unit.beginToken;
    token.type != TokenType.EOF;
    token = token.next!
  ) {
    if (token.isIdentifier) {
      occurrences.putIfAbsent(token.lexeme, () => []).add(token.offset);
    } else if (token.type == TokenType.STRING ||
        token.type == TokenType.STRING_INTERPOLATION_IDENTIFIER) {
      for (final m in _identifier.allMatches(token.lexeme)) {
        occurrences
            .putIfAbsent(m.group(0)!, () => [])
            .add(token.offset + m.start);
      }
    }
  }

  bool namedOutside(String name, int start, int end) =>
      (occurrences[name] ?? const []).any((o) => o < start || o >= end);

  /// Named inside [start]–[end] more than once: the declaration and a use.
  bool usedInside(String name, int declaredAt, int start, int end) =>
      (occurrences[name] ?? const []).any(
        (o) => o != declaredAt && o >= start && o < end,
      );

  ExportedSymbol symbol(
    String name,
    String kind,
    int offset, {
    required AstNode self,
    bool seam = false,
  }) => ExportedSymbol(
    declaredTestSeam: seam,
    package: package,
    file: file,
    line: lines.getLocation(offset).lineNumber,
    symbol: name,
    kind: kind,
    namedInOwnFile: namedOutside(
      name.contains('.') ? name.substring(name.indexOf('.') + 1) : name,
      self.offset,
      self.end,
    ),
    usedWithinDeclaration: usedInside(
      name.contains('.') ? name.substring(name.indexOf('.') + 1) : name,
      offset,
      self.offset,
      self.end,
    ),
  );

  void members(
    String owner,
    AstNode self,
    List<ClassMember> list, {
    required bool ownerIsSeam,
  }) {
    for (final member in list) {
      if (member.metadata.any((a) => a.name.name == 'override')) continue;
      final seam = ownerIsSeam || _isTestSeam(member.metadata);
      switch (member) {
        case MethodDeclaration():
          final name = member.name.lexeme;
          if (member.isOperator ||
              name.startsWith('_') ||
              _objectMembers.contains(name)) {
            continue;
          }
          found.add(
            symbol(
              '$owner.$name',
              member.isGetter
                  ? 'getter'
                  : member.isSetter
                  ? 'setter'
                  : 'method',
              member.name.offset,
              self: self,
              seam: seam,
            ),
          );
        case FieldDeclaration():
          for (final variable in member.fields.variables) {
            final name = variable.name.lexeme;
            if (name.startsWith('_')) continue;
            found.add(
              symbol(
                '$owner.$name',
                'field',
                variable.name.offset,
                self: self,
                seam: seam,
              ),
            );
          }
        case ConstructorDeclaration():
          final name = member.name?.lexeme;
          if (name == null || name.startsWith('_')) continue;
          found.add(
            symbol(
              '$owner.$name',
              'constructor',
              member.name!.offset,
              self: self,
              seam: seam,
            ),
          );
        case PrimaryConstructorBody():
          // The body of a primary constructor; the constructor itself is
          // named by the type.
          break;
      }
    }
  }

  for (final declaration in result.unit.declarations) {
    switch (declaration) {
      case ClassDeclaration():
        final name = declaration.namePart.typeName;
        if (!wanted.contains(name.lexeme)) continue;
        final seam = _isTestSeam(declaration.metadata);
        found.add(
          symbol(
            name.lexeme,
            'class',
            name.offset,
            self: declaration,
            seam: seam,
          ),
        );
        members(
          name.lexeme,
          declaration,
          declaration.body.members,
          ownerIsSeam: seam,
        );
      case MixinDeclaration():
        final name = declaration.name;
        if (!wanted.contains(name.lexeme)) continue;
        final seam = _isTestSeam(declaration.metadata);
        found.add(
          symbol(
            name.lexeme,
            'mixin',
            name.offset,
            self: declaration,
            seam: seam,
          ),
        );
        members(
          name.lexeme,
          declaration,
          declaration.body.members,
          ownerIsSeam: seam,
        );
      case EnumDeclaration():
        final name = declaration.namePart.typeName;
        if (!wanted.contains(name.lexeme)) continue;
        final seam = _isTestSeam(declaration.metadata);
        found.add(
          symbol(
            name.lexeme,
            'enum',
            name.offset,
            self: declaration,
            seam: seam,
          ),
        );
        members(
          name.lexeme,
          declaration,
          declaration.body.members,
          ownerIsSeam: seam,
        );
      case ExtensionDeclaration():
        // An extension's name is never written at a call site — its members
        // are reached through the extended type — so the name is not a
        // symbol a consumer names; its members are, and each is checked.
        final name = declaration.name;
        if (name == null || !wanted.contains(name.lexeme)) continue;
        if (includeExtensionNames) {
          found.add(
            symbol(
              name.lexeme,
              'extension',
              name.offset,
              self: declaration,
              seam: _isTestSeam(declaration.metadata),
            ),
          );
        }
        members(
          name.lexeme,
          declaration,
          declaration.body.members,
          ownerIsSeam: _isTestSeam(declaration.metadata),
        );
      case ExtensionTypeDeclaration():
        final name = declaration.namePart.typeName;
        if (!wanted.contains(name.lexeme)) continue;
        final seam = _isTestSeam(declaration.metadata);
        found.add(
          symbol(
            name.lexeme,
            'extension type',
            name.offset,
            self: declaration,
            seam: seam,
          ),
        );
        members(
          name.lexeme,
          declaration,
          declaration.body.members,
          ownerIsSeam: seam,
        );
      case FunctionDeclaration():
        final name = declaration.name.lexeme;
        if (!wanted.contains(name)) continue;
        found.add(
          symbol(
            name,
            declaration.isGetter
                ? 'getter'
                : declaration.isSetter
                ? 'setter'
                : 'function',
            declaration.name.offset,
            self: declaration,
            seam: _isTestSeam(declaration.metadata),
          ),
        );
      case TopLevelVariableDeclaration():
        for (final variable in declaration.variables.variables) {
          final name = variable.name.lexeme;
          if (!wanted.contains(name)) continue;
          found.add(
            symbol(
              name,
              'variable',
              variable.name.offset,
              self: declaration,
              seam: _isTestSeam(declaration.metadata),
            ),
          );
        }
      case TypeAlias():
        final name = declaration.name.lexeme;
        if (!wanted.contains(name)) continue;
        found.add(
          symbol(
            name,
            'typedef',
            declaration.name.offset,
            self: declaration,
            seam: _isTestSeam(declaration.metadata),
          ),
        );
      default:
        break;
    }
  }
  return found;
}

/// Whether [metadata] carries `@visibleForTesting` (from `package:meta`, or
/// re-exported by `package:flutter/foundation.dart`).
bool _isTestSeam(List<Annotation> metadata) =>
    metadata.any((a) => a.name.name == 'visibleForTesting');
