import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../run_folder.dart';

/// The generator natures: a project whose `buildkit.yaml` (or `build.yaml`)
/// configures one of the framework's code generators. buildkit detects them
/// like any nature, so a tool selects by them (`--nature d4rt`), the project
/// listing names them, and the Tom AI extension's package-type guidelines
/// choose by them (a package of type `d4rt` gets the D4rt rules).
///
/// A generator nature is always beside the project's language nature
/// (`dart_package`, `flutter`, ...): a D4rt or reflection package is a Dart
/// package too.

/// D4rt bridge generation is configured: `buildkit.yaml` has a `d4rtgen:`
/// section (the section `:d4rtgen` reads).
class D4rtGeneratorFolder extends RunFolder {
  D4rtGeneratorFolder(super.fsFolder);

  /// Whether the folder configures D4rt bridge generation.
  static bool configuredIn(String dirPath) =>
      _buildkitKeys(dirPath).contains('d4rtgen');

  @override
  String toString() => 'D4rtGeneratorFolder($path)';
}

/// Reflection generation is configured: `buildkit.yaml` has a
/// `tom_reflection_generator:` or `tom_reflector:` section, or `build.yaml`
/// configures the `tom_reflection` builder (the configuration the
/// reflection generator reads when the buildkit section is missing).
class ReflectionGeneratorFolder extends RunFolder {
  ReflectionGeneratorFolder(super.fsFolder);

  /// Whether the folder configures reflection generation.
  static bool configuredIn(String dirPath) {
    final keys = _buildkitKeys(dirPath);
    if (keys.contains('tom_reflection_generator') ||
        keys.contains('tom_reflector')) {
      return true;
    }
    final buildYaml = File(p.join(dirPath, 'build.yaml'));
    if (!buildYaml.existsSync()) return false;
    try {
      return RegExp(
        r'^\s*tom_reflection\w*\s*:',
        multiLine: true,
      ).hasMatch(buildYaml.readAsStringSync());
    } on FileSystemException {
      return false;
    }
  }

  @override
  String toString() => 'ReflectionGeneratorFolder($path)';
}

/// The top-level keys of the folder's `buildkit.yaml`; empty without one or
/// when it does not read as a map.
Set<String> _buildkitKeys(String dirPath) {
  final file = File(p.join(dirPath, 'buildkit.yaml'));
  if (!file.existsSync()) return const {};
  try {
    final yaml = loadYaml(file.readAsStringSync());
    return yaml is Map ? {for (final k in yaml.keys) '$k'} : const {};
  } on Exception {
    return const {};
  }
}
