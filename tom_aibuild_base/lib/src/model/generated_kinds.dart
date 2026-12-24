/// The kinds of tracked generated files and the steps that write them
/// (workspace_tooling part Hygiene, rule 1 point 4): one table in the model
/// instead of a pattern in a shell library. The dirty-work scan names each
/// generated file's kind and writing step from it, and a kind with a
/// freshness rule lets the scan confirm that a file is what its generator
/// writes from the current inputs.
library;

/// One kind of generated file.
class GeneratedKind {
  const GeneratedKind({
    required this.id,
    required this.title,
    required this.step,
    required this.pattern,
    this.freshnessRule,
    this.freshnessNature,
  });

  /// A short stable id, e.g. `d4rt-bridge`.
  final String id;

  /// What the files are, for people.
  final String title;

  /// The step that writes them, as a command a person would run (e.g.
  /// `buildkit :d4rtgen`).
  final String step;

  /// Matched against a repository-relative path with `/` separators.
  final RegExp pattern;

  /// The check rule that confirms a file of the kind is fresh (e.g.
  /// `generated.fresh`), or null when no check exists yet.
  final String? freshnessRule;

  /// The package nature the freshness rule checks the kind under (the rule's
  /// target), e.g. `d4rt` or `reflection`.
  final String? freshnessNature;

  /// Whether the kind has a freshness check.
  bool get hasFreshnessCheck => freshnessRule != null;
}

/// Every kind, the first match wins.
final List<GeneratedKind> generatedKinds = List.unmodifiable([
  GeneratedKind(
    id: 'd4rt-bridge',
    title: 'D4rt bridges',
    step: 'buildkit :d4rtgen',
    pattern: RegExp(r'\.b\.dart$'),
    freshnessRule: 'generated.fresh',
    freshnessNature: 'd4rt',
  ),
  GeneratedKind(
    id: 'reflection',
    title: 'Reflection seeds and segments',
    step: 'buildkit :reflectiongenerator',
    pattern: RegExp(r'\.reflection(_segment)?\.dart$'),
    freshnessRule: 'generated.fresh',
    freshnessNature: 'reflection',
  ),
  GeneratedKind(
    id: 'versioner',
    title: 'Version stamps',
    step: 'buildkit :versioner',
    pattern: RegExp(r'\.versioner\.dart$'),
  ),
  GeneratedKind(
    id: 'build-runner',
    title:
        'build_runner output (json_serializable, freezed, mockito, '
        'auto_route)',
    step: 'dart run build_runner build',
    pattern: RegExp(r'\.(g|freezed|mocks|gr)\.dart$'),
  ),
  GeneratedKind(
    id: 'build-state',
    title: 'buildkit build state',
    step: 'buildkit (incremental steps)',
    pattern: RegExp(r'(^|/)tom_build_state\.json$'),
  ),
  GeneratedKind(
    id: 'pub-lock',
    title: 'Dart lock files',
    step: 'buildkit :locks / dart pub get',
    pattern: RegExp(r'(^|/)pubspec\.lock$'),
  ),
  GeneratedKind(
    id: 'plugin-registrant',
    title: 'Flutter plugin registrants',
    step: 'flutter pub get',
    pattern: RegExp(
      r'(^|/)(GeneratedPluginRegistrant\.[A-Za-z]+|'
      r'generated_plugin_registrant\.[A-Za-z]+|generated_plugins\.cmake)$',
    ),
  ),
  GeneratedKind(
    id: 'podfile-lock',
    title: 'CocoaPods lock files',
    step: 'pod install (flutter build)',
    pattern: RegExp(r'(^|/)Podfile\.lock$'),
  ),
  GeneratedKind(
    id: 'npm-lock',
    title: 'npm lock files',
    step: 'npm install',
    pattern: RegExp(r'(^|/)package-lock\.json$'),
  ),
]);

/// The kind of [path] (repository-relative, `/` or `\` separators), or
/// null when it is no generated file.
GeneratedKind? generatedKindOf(String path) {
  final normal = path.replaceAll(r'\', '/');
  for (final kind in generatedKinds) {
    if (kind.pattern.hasMatch(normal)) return kind;
  }
  return null;
}

/// The kind with [id], or null.
GeneratedKind? generatedKindById(String id) {
  for (final kind in generatedKinds) {
    if (kind.id == id) return kind;
  }
  return null;
}
