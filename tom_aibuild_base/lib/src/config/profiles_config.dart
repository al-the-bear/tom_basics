/// The build, application, run and bench sections of a `buildkit.yaml`:
/// `build-profiles:` (`buildkit :build --profile <name>`), `application:`
/// (`buildkit :build --profile application` and per platform), `run:`
/// (`buildkit :run --profile <name>`) and `bench:` (`buildkit :bench`).
library;

import 'checks_config.dart' show ConfigProblem;
import 'project_tools.dart' show toolNamePattern;

/// The keys of the sections.
const buildProfilesKey = 'build-profiles';
const applicationKey = 'application';
const runProfilesKey = 'run';
const benchKey = 'bench';

/// A profile's or benchmark's name: lower case, digits, `-` and `_`.
const profileEntryNamePattern = toolNamePattern;

/// The platforms an application is built for.
const applicationPlatforms = [
  'macos',
  'linux',
  'windows',
  'web',
  'android',
  'ios',
];

/// The configurations a run profile runs in.
const runConfigurations = ['debug', 'profile', 'release'];

/// A named build of a project: shell commands run in order in its folder.
class BuildProfile {
  const BuildProfile({
    required this.name,
    required this.steps,
    this.description = '',
    this.env = const {},
    this.outputs = const [],
  });

  final String name;
  final String description;

  /// Shell commands, run in order in the project folder; the first failure
  /// stops the profile.
  final List<String> steps;

  /// Environment variables the steps run with.
  final Map<String, String> env;

  /// What the profile produces, globs relative to the project: each must
  /// match a file once the steps passed.
  final List<String> outputs;

  static Map<String, BuildProfile> read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) => _named(raw, buildProfilesKey, file, problems, (name, v, problem) {
    final errors = [
      ..._unknown(v, const {'description', 'steps', 'env', 'outputs'}),
      if (!_nonEmptyList(v['steps'])) '`steps` is no list of commands',
      ..._optionalList(v, const ['outputs']),
      ..._optionalMap(v, const ['env']),
    ];
    if (errors.isNotEmpty) return errors;
    return BuildProfile(
      name: name,
      description: v['description']?.toString() ?? '',
      steps: _strings(v['steps']),
      env: _map(v['env']),
      outputs: _strings(v['outputs']),
    );
  });
}

/// A project's application: what it is called, its entry point, the
/// platforms it is built for and the files bundled beside it.
class ApplicationConfig {
  const ApplicationConfig({
    required this.name,
    this.entry,
    this.platforms = const [],
    this.bundle = const [],
    this.output = defaultOutput,
  });

  /// Where the builds go: `<output>/<platform>/`.
  static const defaultOutput = 'build/application';

  final String name;

  /// The Dart entry point (`bin/main.dart`); null for a Flutter app, which
  /// is built with `flutter build <platform>`.
  final String? entry;

  /// The platforms it is built for; empty: the host's.
  final List<String> platforms;

  /// Files copied beside the executable, globs relative to the project.
  final List<String> bundle;

  /// The output folder, relative to the project.
  final String output;

  static ApplicationConfig? read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return null;
    void problem(String message) =>
        problems.add(ConfigProblem(file, applicationKey, message));
    if (raw is! Map) {
      problem('not a mapping');
      return null;
    }
    final errors = [
      ..._unknown(raw, const {
        'name',
        'entry',
        'platforms',
        'bundle',
        'output',
      }),
      if (raw['name'] is! String || (raw['name'] as String).isEmpty)
        '`name` is no text',
      if (raw['entry'] != null &&
          (raw['entry'] is! String ||
              !(raw['entry'] as String).endsWith('.dart')))
        '`entry` is no .dart path',
      ..._optionalList(raw, const ['platforms', 'bundle']),
      for (final x
          in raw['platforms'] is List ? raw['platforms'] as List : const [])
        if (!applicationPlatforms.contains('$x'))
          '`$x` is none of the platforms ${applicationPlatforms.join(', ')}',
      if (raw['output'] != null && raw['output'] is! String)
        '`output` is no path',
    ];
    if (errors.isNotEmpty) {
      errors.forEach(problem);
      return null;
    }
    return ApplicationConfig(
      name: raw['name'] as String,
      entry: raw['entry'] as String?,
      platforms: _strings(raw['platforms']),
      bundle: _strings(raw['bundle']),
      output: raw['output'] as String? ?? defaultOutput,
    );
  }
}

/// A named run of a project's program: its target or command, the device
/// and configuration, arguments and environment.
class RunProfile {
  const RunProfile({
    required this.name,
    this.description = '',
    this.target,
    this.command = const [],
    this.device,
    this.configuration,
    this.args = const [],
    this.env = const {},
    this.before = const [],
    this.dir,
  });

  final String name;
  final String description;

  /// The entry point (`bin/server.dart`, `lib/main.dart`); null: the
  /// package's default.
  final String? target;

  /// The program and its arguments instead of [target] (no shell).
  final List<String> command;

  /// The Flutter device (`-d`).
  final String? device;

  /// One of [runConfigurations]; null: debug.
  final String? configuration;
  final List<String> args;
  final Map<String, String> env;

  /// `before:`: shell commands run first, in order, in the folder the
  /// program runs in; the run stops at the first that fails.
  final List<String> before;

  /// `dir:`: the folder the program runs in, relative to the project (an
  /// app nested in it); null: the project folder.
  final String? dir;

  static Map<String, RunProfile> read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) => _named(raw, runProfilesKey, file, problems, (name, v, problem) {
    final errors = [
      ..._unknown(v, const {
        'description',
        'target',
        'command',
        'device',
        'configuration',
        'args',
        'env',
        'before',
        'dir',
      }),
      ..._optionalList(v, const ['command', 'args', 'before']),
      ..._optionalMap(v, const ['env']),
      if (v['target'] != null && v['command'] != null)
        'one of `target` and `command`, not both',
      if (v['configuration'] != null &&
          !runConfigurations.contains(v['configuration']))
        '`configuration` is none of ${runConfigurations.join(', ')}',
      if (v['dir'] != null &&
          (v['dir'].toString().startsWith('/') ||
              RegExp(r'^[A-Za-z]:[\\/]').hasMatch(v['dir'].toString())))
        '`dir` is relative to the project',
    ];
    if (errors.isNotEmpty) return errors;
    return RunProfile(
      name: name,
      description: v['description']?.toString() ?? '',
      target: v['target']?.toString(),
      command: _strings(v['command']),
      device: v['device']?.toString(),
      configuration: v['configuration']?.toString(),
      args: _strings(v['args']),
      env: _map(v['env']),
      before: _strings(v['before']),
      dir: v['dir']?.toString(),
    );
  });
}

/// A benchmark: a program whose output carries `[PERF] op=<name> ms=<n>`
/// lines.
class BenchEntry {
  const BenchEntry({
    required this.name,
    required this.command,
    this.description = '',
    this.env = const {},
  });

  final String name;
  final String description;

  /// The program and its arguments (no shell), run in the project folder.
  final List<String> command;
  final Map<String, String> env;

  static Map<String, BenchEntry> read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) => _named(raw, benchKey, file, problems, (name, v, problem) {
    final errors = [
      ..._unknown(v, const {'description', 'command', 'env'}),
      if (!_nonEmptyList(v['command'])) '`command` is no list',
      ..._optionalMap(v, const ['env']),
    ];
    if (errors.isNotEmpty) return errors;
    return BenchEntry(
      name: name,
      description: v['description']?.toString() ?? '',
      command: _strings(v['command']),
      env: _map(v['env']),
    );
  });
}

/// Reads a section of named entries: [build] answers the entry or the list
/// of what is wrong with it (each a problem naming it).
Map<String, T> _named<T>(
  Object? raw,
  String key,
  String file,
  List<ConfigProblem> problems,
  Object Function(
    String name,
    Map<dynamic, dynamic> value,
    void Function(String) problem,
  )
  build,
) {
  if (raw == null) return const {};
  if (raw is! Map) {
    problems.add(ConfigProblem(file, key, 'not a mapping'));
    return const {};
  }
  final name = RegExp(profileEntryNamePattern);
  final out = <String, T>{};
  for (final e in raw.entries) {
    final at = '$key.${e.key}';
    void problem(String message) =>
        problems.add(ConfigProblem(file, at, message));
    if (!name.hasMatch('${e.key}')) {
      problem('not a name (lower case, digits, - and _)');
      continue;
    }
    if (e.value is! Map) {
      problem('not a mapping');
      continue;
    }
    final built = build('${e.key}', e.value as Map, problem);
    if (built is List<String>) {
      built.forEach(problem);
      continue;
    }
    out['${e.key}'] = built as T;
  }
  return out;
}

List<String> _unknown(Map<dynamic, dynamic> v, Set<String> known) => [
  for (final k in v.keys)
    if (!known.contains(k)) 'unknown key `$k`',
];

bool _nonEmptyList(Object? v) => v is List && v.isNotEmpty;

List<String> _optionalList(Map<dynamic, dynamic> v, List<String> keys) => [
  for (final k in keys)
    if (v[k] != null && v[k] is! List) '`$k` is no list',
];

List<String> _optionalMap(Map<dynamic, dynamic> v, List<String> keys) => [
  for (final k in keys)
    if (v[k] != null && v[k] is! Map) '`$k` is no mapping',
];

List<String> _strings(Object? v) => [
  for (final x in v is List ? v : const <Object?>[]) '$x',
];

Map<String, String> _map(Object? v) => {
  if (v is Map)
    for (final e in v.entries) '${e.key}': '${e.value}',
};
