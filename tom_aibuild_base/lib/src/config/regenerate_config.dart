/// The `regenerate:` section of a `buildkit.yaml`: the generated artefacts
/// of a project other than its D4rt bridges and reflection files (fixtures,
/// schemas, OpenAPI documents, migrations, assets), each with the files it
/// reads, the files it writes and the generator that writes them.
/// `buildkit :regenerate` runs them, regenerating only when the inputs'
/// hashes changed, and `--check` says whether the outputs are current.
library;

import 'checks_config.dart' show ConfigProblem;
import 'project_tools.dart' show toolNamePattern;

/// The key of the section.
const regenerateKey = 'regenerate';

/// The kinds of a `regenerate:` entry.
const regenerateKinds = [
  'fixtures',
  'schemas',
  'openapi',
  'migrations',
  'assets',
];

/// An entry's name: lower case, digits, `-` and `_` (as a tool's).
const regenerateNamePattern = toolNamePattern;

/// One entry of a project's `regenerate:` section.
class RegenerateEntry {
  const RegenerateEntry({
    required this.name,
    required this.kind,
    required this.inputs,
    required this.outputs,
    this.command = const [],
    this.tool,
    this.args = const [],
    this.check = const [],
    this.description = '',
  });

  final String name;

  /// One of [regenerateKinds].
  final String kind;
  final String description;

  /// The files it reads, globs relative to the project.
  final List<String> inputs;

  /// The files it writes, globs relative to the project.
  final List<String> outputs;

  /// The generator as a command (program and arguments, no shell), run in
  /// the project folder; empty when [tool] names it.
  final List<String> command;

  /// The generator as a program of the project's `tools:` section (run
  /// compiled, as `buildkit :tool` runs it), with [args].
  final String? tool;
  final List<String> args;

  /// A command that checks, writing nothing, whether the outputs are
  /// current (exit 0 when they are); empty: a tool's `freshness:`, else
  /// `--check` regenerates in place and compares.
  final List<String> check;

  /// Reads [raw] (the section's YAML value) of [file]; what breaks the
  /// section's rules goes to [problems] and is left out.
  static Map<String, RegenerateEntry> read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return const {};
    void problem(String at, String message) =>
        problems.add(ConfigProblem(file, at, message));
    if (raw is! Map) {
      problem(regenerateKey, 'not a mapping');
      return const {};
    }
    final name = RegExp(regenerateNamePattern);
    final out = <String, RegenerateEntry>{};
    for (final e in raw.entries) {
      final at = '$regenerateKey.${e.key}';
      final value = e.value;
      if (!name.hasMatch('${e.key}')) {
        problem(at, 'not an entry name (lower case, digits, - and _)');
        continue;
      }
      if (value is! Map) {
        problem(at, 'not a mapping');
        continue;
      }
      final errors = _errors(value);
      if (errors.isNotEmpty) {
        for (final message in errors) {
          problem(at, message);
        }
        continue;
      }
      List<String> list(String key) => [
        for (final x in (value[key] as List?) ?? const <Object?>[]) '$x',
      ];
      out['${e.key}'] = RegenerateEntry(
        name: '${e.key}',
        kind: '${value['kind']}',
        description: value['description']?.toString() ?? '',
        inputs: list('inputs'),
        outputs: list('outputs'),
        command: list('command'),
        tool: value['tool']?.toString(),
        args: list('args'),
        check: list('check'),
      );
    }
    return out;
  }

  static const _known = {
    'kind',
    'description',
    'inputs',
    'outputs',
    'command',
    'tool',
    'args',
    'check',
  };

  static List<String> _errors(Map<dynamic, dynamic> value) {
    bool nonEmptyList(String key) =>
        value[key] is List && (value[key] as List).isNotEmpty;
    return [
      for (final k in value.keys)
        if (!_known.contains(k)) 'unknown key `$k`',
      if (!regenerateKinds.contains(value['kind']))
        '`kind` is none of ${regenerateKinds.join(', ')}',
      for (final k in ['inputs', 'outputs'])
        if (!nonEmptyList(k)) '`$k` is no list of globs',
      for (final k in ['command', 'args', 'check'])
        if (value[k] != null && value[k] is! List) '`$k` is no list',
      if (nonEmptyList('command') == (value['tool'] != null))
        'exactly one of `command` and `tool` names the generator',
      if (value['args'] != null && value['tool'] == null)
        '`args` goes with `tool`',
    ];
  }
}
