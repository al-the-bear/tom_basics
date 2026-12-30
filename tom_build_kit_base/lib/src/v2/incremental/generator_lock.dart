/// A consumer's `tom_d4rt_generator` lock moved to the installed generator
/// before `:d4rtgen` regenerates it (build_tom binstamps2, decision (c)).
///
/// WHY. The binaries build regenerates every consumer's bridges with the
/// installed d4rtgen, while each consumer certifies its bridges against the
/// generator its own `pubspec.lock` resolves (`checkBridgeFreshness`). When
/// the two emit different code, the build wrote bridges the consumer's test
/// calls stale. Moving the lock to the generator that writes the bridges, in
/// the same run, keeps the two the same; the binaries build commits both.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

/// The environment value the binaries build sets for its buildkit
/// subprocess: `1` moves the generator locks ([moveGeneratorLock]).
const generatorLockEnv = 'TOM_BUILDKIT_GENERATOR_LOCK';

/// The package whose lock is moved.
const generatorPackage = 'tom_d4rt_generator';

/// What [moveGeneratorLock] found or did.
enum GeneratorLockOutcome {
  /// The package does not lock the generator: nothing to move.
  notLocked,

  /// The lock already resolves the installed generator.
  alreadyLocked,

  /// `pub upgrade` moved the lock to the installed generator.
  moved,

  /// After `pub upgrade` the lock still resolves another version: the
  /// package's constraint (or pub.dev) does not give the installed one.
  notAdmitted,
}

/// The outcome, the version locked before, and the package's constraint.
typedef GeneratorLockMove = ({
  GeneratorLockOutcome outcome,
  String? from,
  String? constraint,
});

/// Runs `[executable] [args]` in [workingDirectory].
typedef GeneratorPubRunner =
    Future<ProcessResult> Function(
      String executable,
      List<String> args,
      String workingDirectory,
    );

/// The version in a generator's `--version` answer
/// (`D4rt Bridge Generator 1.77.0+42.3c8314cfb (...)` → `1.77.0`), or null.
String? installedGeneratorVersion(String versionOutput) => RegExp(
  r'\b(\d+\.\d+\.\d+(?:-[0-9A-Za-z.]+)?)',
).firstMatch(versionOutput)?.group(1);

/// The version of [package] in the `pubspec.lock` of [projectPath], or null.
String? lockedPackageVersion(String projectPath, String package) {
  final file = File(p.join(projectPath, 'pubspec.lock'));
  if (!file.existsSync()) return null;
  final doc = loadYaml(file.readAsStringSync());
  if (doc is! YamlMap) return null;
  final entry = (doc['packages'] as YamlMap?)?[package];
  return entry is YamlMap ? entry['version']?.toString() : null;
}

/// The constraint [package] has in the `pubspec.yaml` of [projectPath]
/// (`path: ...` for a path dependency), or null.
String? packageConstraint(String projectPath, String package) {
  final file = File(p.join(projectPath, 'pubspec.yaml'));
  if (!file.existsSync()) return null;
  final doc = loadYaml(file.readAsStringSync());
  if (doc is! YamlMap) return null;
  for (final section in const [
    'dependencies',
    'dev_dependencies',
    'dependency_overrides',
  ]) {
    final deps = doc[section];
    if (deps is! YamlMap || !deps.containsKey(package)) continue;
    final value = deps[package];
    if (value is YamlMap && value['path'] != null) {
      return 'path: ${value['path']}';
    }
    return value is YamlMap ? '${value['version'] ?? value}' : '$value';
  }
  return null;
}

Future<ProcessResult> _runPub(
  String executable,
  List<String> args,
  String workingDirectory,
) => Process.run(
  executable,
  args,
  workingDirectory: workingDirectory,
  runInShell: Platform.isWindows,
);

/// Moves the [package] lock of [projectPath] to [target]: nothing when it
/// is not locked or already there, else `dart|flutter pub upgrade <package>`
/// (only that package) and a look at the lock again.
Future<GeneratorLockMove> moveGeneratorLock({
  required String projectPath,
  required String target,
  String package = generatorPackage,
  bool flutter = false,
  GeneratorPubRunner? runPub,
}) async {
  final locked = lockedPackageVersion(projectPath, package);
  final constraint = packageConstraint(projectPath, package);
  if (locked == null) {
    return (
      outcome: GeneratorLockOutcome.notLocked,
      from: null,
      constraint: constraint,
    );
  }
  if (locked == target) {
    return (
      outcome: GeneratorLockOutcome.alreadyLocked,
      from: locked,
      constraint: constraint,
    );
  }
  await (runPub ?? _runPub)(flutter ? 'flutter' : 'dart', [
    'pub',
    'upgrade',
    package,
  ], projectPath);
  final now = lockedPackageVersion(projectPath, package);
  return (
    outcome: now == target
        ? GeneratorLockOutcome.moved
        : GeneratorLockOutcome.notAdmitted,
    from: locked,
    constraint: constraint,
  );
}
