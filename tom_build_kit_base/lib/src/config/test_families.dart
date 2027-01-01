/// The test families of a project's `buildkit.yaml` that testkit runs:
///
/// - `conformance:` — a shared corpus replayed by one runner per language,
///   with a parity table naming the runners that replay each corpus file;
/// - `golden:` — a golden writer per language, the logs compared byte for
///   byte (with a reference language's log, else with the committed log);
/// - `examples:` — programs run and their output compared with an expected
///   output (placeholders for values that change from run to run);
///
/// and the families a test profile runs instead of the project's tests
/// (`test-profiles: <name>:`): `memcheck:` (a native program and its
/// sanitizer build, then a leak checker), `companion-app:` (an app built and
/// started, test files driving it under an idle watchdog, stages a D4rt eval
/// callback may skip) and `platform:` (the tests in a Linux container, or
/// on Windows under Wine).
library;

import 'checks_config.dart' show ConfigProblem;

/// The keys of the top-level families in `buildkit.yaml`.
const conformanceKey = 'conformance';
const goldenKey = 'golden';
const examplesKey = 'examples';

/// The leak checkers of a memcheck target: `auto` takes `leaks --atExit` on
/// macOS, else valgrind, else LeakSanitizer on Linux.
const leakCheckers = ['auto', 'leaks', 'valgrind', 'lsan', 'none'];

/// The operating systems of a platform profile: a Linux container, or the
/// Windows build of the toolchain under Wine (in an amd64 Linux container).
const platformSystems = ['linux', 'windows'];

/// When a companion-app stage runs: before the driven test files or after.
const stageTimes = ['before', 'after'];

/// The default idle and wall-clock limits of a driven test file.
const defaultIdleTimeout = Duration(seconds: 300);
const defaultFileTimeout = Duration(seconds: 900);

/// The default command a companion app's test file is driven with.
const defaultDriveCommand = 'flutter test {file} --reporter json';

/// The default id of a companion-app run: its start minute.
const defaultCompanionRunId = '{date}';

/// The default folder of a companion-app run's logs, relative to the
/// project.
const defaultCompanionLogs = 'testlog/families/companion_{profile}_{id}';

/// A command of a family: run in [dir] (relative to the project) after the
/// [build] commands, with [env] added; [needs] names programs that must be
/// on the PATH, else the item is skipped with the reason.
class FamilyCommand {
  const FamilyCommand({
    required this.command,
    this.dir = '.',
    this.build = const [],
    this.env = const {},
    this.needs = const [],
  });

  final String command;
  final String dir;
  final List<String> build;
  final Map<String, String> env;
  final List<String> needs;
}

/// `conformance:`: the [corpus] folder (relative to the project) and its
/// [runners] by language; [parity] names, per corpus file (relative to the
/// corpus), the runners that replay it — a file it does not name is
/// replayed by every runner.
class ConformanceConfig {
  const ConformanceConfig({
    required this.corpus,
    required this.runners,
    this.parity = const {},
  });

  final String corpus;
  final Map<String, FamilyCommand> runners;
  final Map<String, List<String>> parity;

  /// The runners that replay the corpus file [file].
  List<String> runnersFor(String file) => parity[file] ?? runners.keys.toList();

  static ConformanceConfig? read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return null;
    final r = _Reader(file, conformanceKey, problems);
    final map = r.map(raw, conformanceKey);
    if (map == null) return null;
    r.known(map, conformanceKey, const {'corpus', 'runners', 'parity'});
    final corpus = r.string(map['corpus'], 'corpus', required: true);
    final runners = <String, FamilyCommand>{};
    final rawRunners = r.map(map['runners'], 'runners', required: true);
    for (final e in (rawRunners ?? const {}).entries) {
      final at = 'runners.${e.key}';
      final runner = r.command(e.value, at, const {});
      if (runner != null) runners['${e.key}'] = runner.$1;
    }
    if (rawRunners != null && rawRunners.isEmpty) {
      r.problem('runners', 'names no runner');
    }
    final parity = <String, List<String>>{};
    final rawParity = r.map(map['parity'], 'parity');
    for (final e in (rawParity ?? const {}).entries) {
      final names = r.list(e.value, 'parity.${e.key}');
      final unknown = [
        for (final n in names)
          if (!runners.containsKey(n)) n,
      ];
      if (unknown.isNotEmpty) {
        r.problem('parity.${e.key}', 'names no runner ${unknown.join(', ')}');
      }
      parity['${e.key}'] = names;
    }
    if (r.failed || corpus == null) return null;
    return ConformanceConfig(corpus: corpus, runners: runners, parity: parity);
  }
}

/// A golden writer: its command and the log it writes ([output], relative
/// to the project).
class GoldenWriter {
  const GoldenWriter(this.run, this.output);

  final FamilyCommand run;
  final String output;
}

/// `golden:`: the [writers] by language; with a [reference] every log must
/// be byte-identical to the reference's, else each log to its committed
/// version (`git show HEAD:<output>`).
class GoldenConfig {
  const GoldenConfig({required this.writers, this.reference});

  final Map<String, GoldenWriter> writers;
  final String? reference;

  static GoldenConfig? read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return null;
    final r = _Reader(file, goldenKey, problems);
    final map = r.map(raw, goldenKey);
    if (map == null) return null;
    r.known(map, goldenKey, const {'reference', 'writers'});
    final writers = <String, GoldenWriter>{};
    final rawWriters = r.map(map['writers'], 'writers', required: true);
    for (final e in (rawWriters ?? const {}).entries) {
      final at = 'writers.${e.key}';
      final parsed = r.command(e.value, at, const {'output'});
      if (parsed == null) continue;
      final output = r.string(
        parsed.$2['output'],
        '$at.output',
        required: true,
      );
      if (output != null) writers['${e.key}'] = GoldenWriter(parsed.$1, output);
    }
    final reference = r.string(map['reference'], 'reference');
    if (reference != null &&
        rawWriters != null &&
        !writers.containsKey(reference)) {
      r.problem('reference', 'names no writer `$reference`');
    }
    if (r.failed) return null;
    return GoldenConfig(writers: writers, reference: reference);
  }
}

/// An example: its command, the file holding its expected output ([expect],
/// relative to the project) and its expected exit code.
class ExampleEntry {
  const ExampleEntry(this.run, {required this.expect, this.exit = 0});

  final FamilyCommand run;
  final String expect;
  final int exit;
}

/// `examples:`: the [run] examples by name; [placeholders] maps a name to
/// the regular expression a `{{name}}` in an expected output's line stands
/// for (a version, a timestamp).
class ExamplesConfig {
  const ExamplesConfig({required this.run, this.placeholders = const {}});

  final Map<String, ExampleEntry> run;
  final Map<String, String> placeholders;

  static ExamplesConfig? read(
    Object? raw, {
    required String file,
    required List<ConfigProblem> problems,
  }) {
    if (raw == null) return null;
    final r = _Reader(file, examplesKey, problems);
    final map = r.map(raw, examplesKey);
    if (map == null) return null;
    r.known(map, examplesKey, const {'expect', 'placeholders', 'run'});
    final defaultExpect = r.string(map['expect'], 'expect');
    final placeholders = r.stringMap(map['placeholders'], 'placeholders');
    for (final e in placeholders.entries) {
      try {
        RegExp(e.value);
      } on FormatException catch (x) {
        r.problem(
          'placeholders.${e.key}',
          'no regular expression: ${x.message}',
        );
      }
    }
    final run = <String, ExampleEntry>{};
    final rawRun = r.map(map['run'], 'run', required: true);
    for (final e in (rawRun ?? const {}).entries) {
      final at = 'run.${e.key}';
      final parsed = r.command(e.value, at, const {'expect', 'exit'});
      if (parsed == null) continue;
      final expect =
          r.string(parsed.$2['expect'], '$at.expect') ?? defaultExpect;
      if (expect == null) {
        r.problem(at, 'has no `expect` (and `examples: expect:` is not set)');
        continue;
      }
      final exit = parsed.$2['exit'];
      if (exit != null && exit is! int) r.problem('$at.exit', 'is no number');
      run['${e.key}'] = ExampleEntry(
        parsed.$1,
        expect: expect,
        exit: exit is int ? exit : 0,
      );
    }
    if (r.failed) return null;
    return ExamplesConfig(run: run, placeholders: placeholders);
  }
}

/// A memcheck target: the native [program] built by [build] in [dir]; its
/// sanitizer build [sanitized] (optional) must run clean and print the same
/// output; then [leaks] checks the plain program for leaked memory.
class MemcheckTarget {
  const MemcheckTarget({
    required this.program,
    this.dir = '.',
    this.build = const [],
    this.args = const [],
    this.sanitized,
    this.leaks = 'auto',
    this.needs = const [],
  });

  final String program;
  final String dir;
  final List<String> build;
  final List<String> args;
  final String? sanitized;
  final String leaks;
  final List<String> needs;
}

/// A stage of a companion-app run: a command run [at] `before` or `after`
/// the driven files; [skip] is a D4rt eval callback that skips it when it
/// answers true.
class CompanionStage {
  const CompanionStage({
    required this.name,
    required this.command,
    this.at = 'before',
    this.skip,
  });

  final String name;
  final String command;
  final String at;
  final String? skip;
}

/// `companion-app:` of a test profile: the [app] folder, built with
/// [build] (in the app folder), optionally started with [start] (ready when
/// its output matches [ready], within [readyTimeout]) and stopped at the
/// end; the test files [drive] matches are driven one by one with
/// [driveCommand], each killed after [idleTimeout] without output or
/// [timeout] in all; [stages] run before or after them.
class CompanionApp {
  const CompanionApp({
    required this.app,
    required this.drive,
    this.build = const [],
    this.start,
    this.ready,
    this.readyTimeout = const Duration(seconds: 120),
    this.driveCommand = defaultDriveCommand,
    this.idleTimeout = defaultIdleTimeout,
    this.timeout = defaultFileTimeout,
    this.stages = const [],
    this.runId = defaultCompanionRunId,
    this.logs = defaultCompanionLogs,
    this.driveReport,
  });

  final String app;
  final List<String> build;
  final String? start;
  final String? ready;
  final Duration readyTimeout;
  final List<String> drive;
  final String driveCommand;
  final Duration idleTimeout;
  final Duration timeout;
  final List<CompanionStage> stages;

  /// `run-id:`: the run's id (`{id}`), with `{date}` the start minute
  /// (`yyyymmdd-HHMM`); a run given an id on the command line takes that
  /// instead, so two runs can share one.
  final String runId;

  /// `logs:`: the folder of the run's logs, relative to the project, with
  /// `{profile}` and `{id}`.
  final String logs;

  /// `drive-report:`: the file the drive command writes its package:test
  /// JSON report to (`--file-reporter json:<file>`), relative to the
  /// project, with the drive command's words (`{out}`, `{base}`, ...); its
  /// results are read from there, and the command's output, the readable
  /// reporter's, stays the file's log. Null: the command reports on stdout.
  final String? driveReport;
}

/// `platform:` of a test profile: [command] run in a container of [os] —
/// [image], or built from the Dockerfile folder [dockerfile] with
/// [buildArgs]; [prepare] runs on the host first. Without [closure] the
/// container mounts [mounts] (project folder to container path, read only),
/// the workspace read-only at `/src` and the run's folder at `/check`. With
/// [closure] it mounts nothing: the project's `path:` dependency closure is
/// archived on the host, copied in as `/packages.tar` and unpacked at
/// `/src` before [command]; the run's folder (its `closure.txt` listing the
/// folders) and [mounts] are copied in, and `/check` is copied back after.
class PlatformTarget {
  const PlatformTarget({
    required this.os,
    required this.command,
    this.image,
    this.dockerfile,
    this.buildArgs = const {},
    this.mounts = const {},
    this.prepare = const [],
    this.closure = false,
    this.env = const {},
  });

  final String os;
  final String command;
  final String? image;
  final String? dockerfile;
  final Map<String, String> buildArgs;
  final Map<String, String> mounts;
  final List<String> prepare;
  final bool closure;
  final Map<String, String> env;
}

/// Reads the family keys of a test profile [raw] into [errors]: the
/// memcheck targets, the companion app, the platform.
({
  Map<String, MemcheckTarget> memcheck,
  CompanionApp? companionApp,
  PlatformTarget? platform,
})
readProfileFamilies(
  Map<dynamic, dynamic> raw,
  List<String> errors,
  Duration? Function(Object?) parseDuration,
) {
  final r = _Reader('', '', null, errors: errors);
  final families = [
    for (final k in const ['memcheck', 'companion-app', 'platform'])
      if (raw[k] != null) k,
  ];
  if (families.length > 1) {
    errors.add('a profile runs one family (${families.join(', ')})');
  }
  final memcheck = <String, MemcheckTarget>{};
  final rawMem = r.map(raw['memcheck'], 'memcheck');
  for (final e in (rawMem ?? const {}).entries) {
    final at = 'memcheck.${e.key}';
    final t = r.map(e.value, at);
    if (t == null) continue;
    r.known(t, at, const {
      'dir',
      'build',
      'program',
      'args',
      'sanitized',
      'leaks',
      'needs',
    });
    final program = r.string(t['program'], '$at.program', required: true);
    final leaks = r.string(t['leaks'], '$at.leaks') ?? 'auto';
    if (!leakCheckers.contains(leaks)) {
      r.problem('$at.leaks', 'is one of ${leakCheckers.join(', ')}');
    }
    if (program == null) continue;
    memcheck['${e.key}'] = MemcheckTarget(
      program: program,
      dir: r.string(t['dir'], '$at.dir') ?? '.',
      build: r.list(t['build'], '$at.build'),
      args: r.list(t['args'], '$at.args'),
      sanitized: r.string(t['sanitized'], '$at.sanitized'),
      leaks: leaks,
      needs: r.list(t['needs'], '$at.needs'),
    );
  }
  CompanionApp? app;
  final rawApp = r.map(raw['companion-app'], 'companion-app');
  if (rawApp != null) {
    const at = 'companion-app';
    r.known(rawApp, at, const {
      'app',
      'build',
      'start',
      'ready',
      'ready-timeout',
      'drive',
      'drive-command',
      'idle-timeout',
      'timeout',
      'stages',
      'run-id',
      'logs',
      'drive-report',
    });
    Duration duration(String key, Duration fallback) {
      if (rawApp[key] == null) return fallback;
      final d = parseDuration(rawApp[key]);
      if (d == null) r.problem('$at.$key', 'is no duration (`60s`, `5m`)');
      return d ?? fallback;
    }

    final stages = <CompanionStage>[];
    final rawStages = r.map(rawApp['stages'], '$at.stages');
    for (final e in (rawStages ?? const {}).entries) {
      final sat = '$at.stages.${e.key}';
      final s = r.map(e.value, sat);
      if (s == null) continue;
      r.known(s, sat, const {'at', 'command', 'skip'});
      final command = r.string(s['command'], '$sat.command', required: true);
      final when = r.string(s['at'], '$sat.at') ?? 'before';
      if (!stageTimes.contains(when)) {
        r.problem('$sat.at', 'is `before` or `after`');
      }
      if (command != null) {
        stages.add(
          CompanionStage(
            name: '${e.key}',
            command: command,
            at: when,
            skip: r.string(s['skip'], '$sat.skip'),
          ),
        );
      }
    }
    final appDir = r.string(rawApp['app'], '$at.app', required: true);
    final drive = r.list(rawApp['drive'], '$at.drive');
    if (drive.isEmpty) r.problem('$at.drive', 'names no test file');
    final driveCommand =
        r.string(rawApp['drive-command'], '$at.drive-command') ??
        defaultDriveCommand;
    if (!driveCommand.contains('{file}')) {
      r.problem('$at.drive-command', 'has no `{file}`');
    }
    final ready = r.string(rawApp['ready'], '$at.ready');
    if (ready != null && rawApp['start'] == null) {
      r.problem('$at.ready', 'goes with `start`');
    }
    final runId =
        r.string(rawApp['run-id'], '$at.run-id') ?? defaultCompanionRunId;
    if (runId.contains('/') || runId.contains(r'\')) {
      r.problem('$at.run-id', 'is part of a folder name: no `/` or `\\`');
    }
    final logs = r.string(rawApp['logs'], '$at.logs') ?? defaultCompanionLogs;
    if (!logs.contains('{id}')) {
      r.problem('$at.logs', 'has no `{id}`: every run needs its own folder');
    }
    final driveReport = r.string(rawApp['drive-report'], '$at.drive-report');
    if (driveReport != null &&
        !driveReport.contains('{base}') &&
        !driveReport.contains('{file}')) {
      r.problem(
        '$at.drive-report',
        'has no `{base}` or `{file}`: every driven file needs its own report',
      );
    }
    if (appDir != null) {
      app = CompanionApp(
        app: appDir,
        build: r.list(rawApp['build'], '$at.build'),
        start: r.string(rawApp['start'], '$at.start'),
        ready: ready,
        readyTimeout: duration('ready-timeout', const Duration(seconds: 120)),
        drive: drive,
        driveCommand: driveCommand,
        idleTimeout: duration('idle-timeout', defaultIdleTimeout),
        timeout: duration('timeout', defaultFileTimeout),
        stages: stages,
        runId: runId,
        logs: logs,
        driveReport: driveReport,
      );
    }
  }
  PlatformTarget? platform;
  final rawPlatform = r.map(raw['platform'], 'platform');
  if (rawPlatform != null) {
    const at = 'platform';
    r.known(rawPlatform, at, const {
      'os',
      'image',
      'dockerfile',
      'build-args',
      'mounts',
      'prepare',
      'closure',
      'env',
      'command',
    });
    final os = r.string(rawPlatform['os'], '$at.os', required: true);
    if (os != null && !platformSystems.contains(os)) {
      r.problem('$at.os', 'is `linux` or `windows`');
    }
    final image = r.string(rawPlatform['image'], '$at.image');
    final dockerfile = r.string(rawPlatform['dockerfile'], '$at.dockerfile');
    if ((image == null) == (dockerfile == null)) {
      r.problem(at, 'names either `image` or `dockerfile`');
    }
    final closure = rawPlatform['closure'];
    if (closure != null && closure is! bool) {
      r.problem('$at.closure', 'is true or false');
    }
    final command = r.string(
      rawPlatform['command'],
      '$at.command',
      required: true,
    );
    if (os != null && command != null) {
      platform = PlatformTarget(
        os: os,
        command: command,
        image: image,
        dockerfile: dockerfile,
        buildArgs: r.stringMap(rawPlatform['build-args'], '$at.build-args'),
        mounts: r.stringMap(rawPlatform['mounts'], '$at.mounts'),
        prepare: r.list(rawPlatform['prepare'], '$at.prepare'),
        closure: closure == true,
        env: r.stringMap(rawPlatform['env'], '$at.env'),
      );
    }
  }
  return (memcheck: memcheck, companionApp: app, platform: platform);
}

/// Reads typed values, collecting what is wrong: as [ConfigProblem]s of
/// [file] under [section] (with [problems]), or as plain messages into
/// [errors].
class _Reader {
  _Reader(this.file, this.section, this.problems, {List<String>? errors})
    : errors = errors ?? [];

  final String file;
  final String section;
  final List<ConfigProblem>? problems;
  final List<String> errors;
  var failed = false;

  void problem(String at, String message) {
    failed = true;
    final key = at.startsWith(section) || section.isEmpty ? at : '$section.$at';
    if (problems != null) {
      problems!.add(ConfigProblem(file, key, message));
    } else {
      errors.add('$key: $message');
    }
  }

  Map<dynamic, dynamic>? map(Object? raw, String at, {bool required = false}) {
    if (raw == null) {
      if (required) problem(at, 'is missing');
      return null;
    }
    if (raw is! Map) {
      problem(at, 'is not a mapping');
      return null;
    }
    return raw;
  }

  void known(Map<dynamic, dynamic> raw, String at, Set<String> keys) {
    for (final k in raw.keys) {
      if (!keys.contains(k)) problem(at, 'unknown key `$k`');
    }
  }

  String? string(Object? raw, String at, {bool required = false}) {
    if (raw == null) {
      if (required) problem(at, 'is missing');
      return null;
    }
    if (raw is Map || raw is List) {
      problem(at, 'is no string');
      return null;
    }
    return '$raw';
  }

  List<String> list(Object? raw, String at) {
    if (raw == null) return const [];
    if (raw is String) return [raw];
    if (raw is! List) {
      problem(at, 'is no list');
      return const [];
    }
    return [for (final x in raw) '$x'];
  }

  Map<String, String> stringMap(Object? raw, String at) {
    if (raw == null) return const {};
    if (raw is! Map) {
      problem(at, 'is not a mapping');
      return const {};
    }
    return {for (final e in raw.entries) '${e.key}': '${e.value}'};
  }

  /// A [FamilyCommand] at [at] (a string: the command alone), and the
  /// mapping's other keys, [extra] being allowed beside the command's.
  (FamilyCommand, Map<dynamic, dynamic>)? command(
    Object? raw,
    String at,
    Set<String> extra,
  ) {
    if (raw is String) return (FamilyCommand(command: raw), const {});
    final m = map(raw, at);
    if (m == null) return null;
    known(m, at, {'dir', 'build', 'command', 'env', 'needs', ...extra});
    final command = string(m['command'], '$at.command', required: true);
    if (command == null) return null;
    return (
      FamilyCommand(
        command: command,
        dir: string(m['dir'], '$at.dir') ?? '.',
        build: list(m['build'], '$at.build'),
        env: stringMap(m['env'], '$at.env'),
        needs: list(m['needs'], '$at.needs'),
      ),
      m,
    );
  }
}
