/// The `regenerate:` section of a `buildkit.yaml`: the generated artefacts
/// of a project other than its D4rt bridges and reflection files (fixtures,
/// schemas, OpenAPI documents, migrations, assets, derived sources,
/// generated documents), each with the files it reads, the files it writes
/// and the generator that writes them. A glob starting with `../` names
/// files of another project of the same repository ([siblingBase]).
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
  'sources',
  'docs',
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

  /// The files it reads, globs relative to the project; one starting with
  /// `../` reads another project of the repository ([siblingBase]).
  final List<String> inputs;

  /// The files it writes, globs relative to the project; one starting with
  /// `../` writes into another project of the repository.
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
      for (final k in ['inputs', 'outputs'])
        if (nonEmptyList(k))
          for (final g in value[k] as List) ?regenerateGlobError('$g', k),
      for (final k in ['command', 'args', 'check'])
        if (value[k] != null && value[k] is! List) '`$k` is no list',
      if (nonEmptyList('command') == (value['tool'] != null))
        'exactly one of `command` and `tool` names the generator',
      if (value['args'] != null && value['tool'] == null)
        '`args` goes with `tool`',
    ];
  }
}

/// Whether a glob segment holds a glob character.
bool _isPattern(String segment) => segment.contains(RegExp(r'[*?\[\]{}]'));

/// What is wrong with [glob], an entry's input or output under [key]; null
/// when nothing is. A glob is relative to the project; `..` may only open it
/// (`../<project>/...`, a project of the same repository, which
/// `buildkit :regenerate` checks), followed by at least one plain folder.
String? regenerateGlobError(String glob, String key) {
  if (glob.startsWith('/') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(glob)) {
    return '`$key`: `$glob` is absolute; globs are relative to the project';
  }
  final segments = glob.split('/');
  final leading = segments.takeWhile((s) => s == '..').length;
  if (segments.skip(leading).contains('..')) {
    return '`$key`: `$glob` has `..` after its start; only a leading '
        '`../` names another project';
  }
  if (leading > 0 &&
      (segments.length == leading || _isPattern(segments[leading]))) {
    return '`$key`: `$glob` names no folder after `../`; write '
        '`../<project>/...`';
  }
  return null;
}

/// The folder a glob starting with `../` lies in, relative to the project:
/// its leading `..` segments and the plain folders after them, up to the
/// first segment with a glob character (a glob without one: the folder of
/// its file). Null for a glob of the project itself.
String? siblingBase(String glob) {
  final segments = glob.split('/');
  if (segments.isEmpty || segments.first != '..') return null;
  final base = <String>[];
  for (var i = 0; i < segments.length; i++) {
    final s = segments[i];
    if (_isPattern(s) || i == segments.length - 1) break;
    base.add(s);
  }
  return base.join('/');
}
