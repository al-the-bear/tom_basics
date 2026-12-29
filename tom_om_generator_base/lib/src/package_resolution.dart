/// Whether a Dart package needs resolving before it can be analysed.
///
/// A package that declares dependencies but has no package config resolves
/// none of its imports: an analyser reads every imported type as unresolved.
/// The analyzer bootstrap asks this question to refuse such a package rather
/// than read a model with nothing resolved.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// Whether the pubspec at [packageRoot] declares a non-empty `dependencies:`.
/// A folder without a pubspec, or with no dependencies, needs no resolution.
bool declaresDependencies(String packageRoot) {
  final pubspec = File(p.join(packageRoot, 'pubspec.yaml'));
  if (!pubspec.existsSync()) return false;
  return RegExp(
    r'^dependencies:\s*\n\s+\S',
    multiLine: true,
  ).hasMatch(pubspec.readAsStringSync());
}
