/// The `tools:` section of a `buildkit.yaml`: the project's own Dart
/// programs, run by `buildkit :tool <name>` (compiled AOT on first use by
/// [ToolCache]) and by testkit's custom testers (`testkit: testers:`).
library;

import 'checks_config.dart' show ConfigProblem;

/// The key of the section.
const toolsKey = 'tools';

/// A tool's name: lower case, digits, `-` and `_`.
const toolNamePattern = r'^[a-z][a-z0-9_-]*$';

/// One program of a project's `tools:` section.
class ProjectTool {
  const ProjectTool({
    required this.name,
    required this.entry,
    this.description = '',
    this.inputs = const [],
    this.outputs = const [],
    this.freshness = const [],
  });

  final String name;

  /// The entry point, relative to the project (`tool/gen_tables.dart`).
  final String entry;
  final String description;

  /// The files it reads, globs relative to the project.
  final List<String> inputs;

  /// The files it writes, globs relative to the project.
  final List<String> outputs;

  /// The arguments that make it check, writing nothing, whether its outputs
  /// are current: exit 0 when they are (`buildkit :tool <name> --fresh`);
  /// empty when it has no such check.
  final List<String> freshness;

  /// Reads [raw] (the section's YAML value) of [file]; what breaks the
  /// section's rules goes to [problems] and is left out.
  static Map<String, ProjectTool> read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return const {};
    void problem(String at, String message) =>
        problems.add(ConfigProblem(file, at, message));
    if (raw is! Map) {
      problem(toolsKey, 'not a mapping');
      return const {};
    }
    final name = RegExp(toolNamePattern);
    final out = <String, ProjectTool>{};
    for (final e in raw.entries) {
      final at = '$toolsKey.${e.key}';
      final value = e.value;
      if (!name.hasMatch('${e.key}')) {
        problem(at, 'not a tool name (lower case, digits, - and _)');
        continue;
      }
      if (value is! Map) {
        problem(at, 'not a mapping');
        continue;
      }
      const known = {'entry', 'description', 'inputs', 'outputs', 'freshness'};
      final entry = value['entry'];
      final errors = [
        for (final k in value.keys)
          if (!known.contains(k)) 'unknown key `$k`',
        if (entry is! String || !entry.endsWith('.dart'))
          '`entry` is no .dart path',
        for (final k in ['inputs', 'outputs', 'freshness'])
          if (value[k] != null && value[k] is! List) '`$k` is no list',
      ];
      if (errors.isNotEmpty) {
        for (final message in errors) {
          problem(at, message);
        }
        continue;
      }
      List<String> list(String key) => [
        for (final x in (value[key] as List?) ?? const <Object?>[]) '$x',
      ];
      out['${e.key}'] = ProjectTool(
        name: '${e.key}',
        entry: entry as String,
        description: value['description']?.toString() ?? '',
        inputs: list('inputs'),
        outputs: list('outputs'),
        freshness: list('freshness'),
      );
    }
    return out;
  }
}
