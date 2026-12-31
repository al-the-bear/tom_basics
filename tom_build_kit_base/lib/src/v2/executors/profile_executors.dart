/// The profile commands of buildkit, on the sections of a project's
/// `buildkit.yaml` (tom_aibuild_base `profiles_config.dart`):
///
/// - `:build --profile <name>`: a `build-profiles:` entry (shell steps, the
///   environment, the outputs checked), or the `application:` built for the
///   host (`application`) or a platform (`macos`, `linux`, `windows`, `web`,
///   `android`, `ios`) — [runBuildProfile];
/// - `:run --profile <name>`: a `run:` profile ([RunExecutor]);
/// - `:bench`: the `bench:` programs and their `[PERF]` lines, `--collect`
///   and `--compare` ([BenchExecutor]);
/// - `:pipeline <name>`: a pipeline of the project (`pipelines:` of its
///   `buildkit.yaml`), else of the workspace ([PipelineExecutor]).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:glob/glob.dart';
import 'package:glob/list_local_fs.dart';
import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

import '../bench/perf_records.dart';
import '../buildkit_hooks.dart';
import '../dart_script_command.dart';

/// The names of the commands.
const String runCommandName = 'run';
const String benchCommandName = 'bench';
const String pipelineCommandName = 'pipeline';

/// The profile name that builds the `application:` for the host.
const applicationProfile = 'application';

/// The typed `buildkit.yaml` of the project at [dir]; null without one. What
/// breaks a section's rules goes to [problems].
ProjectConfig? projectConfigAt(String dir, List<ConfigProblem> problems) {
  final file = File(p.join(dir, kProjectConfigFile));
  if (!file.existsSync()) return null;
  final raw = loadYaml(file.readAsStringSync());
  return ProjectConfig.read(
    ConfigFile(
      kind: ConfigFileKind.project,
      path: kProjectConfigFile,
      absolutePath: file.path,
      raw: raw is Map ? plainJson(raw)! as Map<String, Object?> : const {},
    ),
    problems: problems,
  );
}

/// The host's platform name as an application's platforms list it.
String get hostPlatform => Platform.operatingSystem;

/// Whether the project at [dir] is a Flutter package (its pubspec depends on
/// the Flutter SDK).
bool isFlutterPackage(String dir) {
  final pubspec = File(p.join(dir, 'pubspec.yaml'));
  return pubspec.existsSync() &&
      RegExp(
        r'^\s+sdk:\s*flutter\s*$',
        multiLine: true,
      ).hasMatch(pubspec.readAsStringSync());
}

// ------------------------------------------------------------------ build

/// `:build --profile <name>` in the project at [dir]: the `build-profiles:`
/// entry of that name, else the `application:` for the host (`application`)
/// or for the platform [name]. Prints to [sink]; [dryRun] prints the
/// commands and runs none.
Future<ItemResult> runBuildProfile(
  String dir,
  String projectName,
  String name, {
  required bool dryRun,
  StringSink? sink,
}) async {
  final out = sink ?? stdout;
  final problems = <ConfigProblem>[];
  final config = projectConfigAt(dir, problems);
  ItemResult fail(String error) =>
      ItemResult.failure(path: dir, name: projectName, error: error);
  ItemResult ok(String message) =>
      ItemResult.success(path: dir, name: projectName, message: message);
  final profile = config?.buildProfiles[name];
  if (profile != null) {
    return _buildSteps(dir, profile, dryRun, out, fail, ok);
  }
  final app = config?.application;
  final platform = name == applicationProfile ? hostPlatform : name;
  if (app != null &&
      (name == applicationProfile || applicationPlatforms.contains(name))) {
    if (app.platforms.isNotEmpty && !app.platforms.contains(platform)) {
      return fail(
        'the application is built for ${app.platforms.join(', ')}, not '
        '$platform',
      );
    }
    return _buildApplication(dir, app, platform, dryRun, out, fail, ok);
  }
  final known = [
    ...?config?.buildProfiles.keys,
    if (app != null) ...[applicationProfile, ...app.platforms],
  ];
  return ok(
    'no build profile `$name`'
    '${known.isEmpty ? '' : ' (it has ${known.join(', ')})'}',
  );
}

Future<ItemResult> _buildSteps(
  String dir,
  BuildProfile profile,
  bool dryRun,
  StringSink out,
  ItemResult Function(String) fail,
  ItemResult Function(String) ok,
) async {
  for (final step in profile.steps) {
    out.writeln('  \$ $step');
    if (dryRun) continue;
    final code = await runShell(step, dir, profile.env, out);
    if (code != 0) return fail('`$step` exited with $code');
  }
  if (dryRun) return ok('dry run');
  final missing = [
    for (final g in profile.outputs)
      if (Glob(g, context: p.posix).listSync(root: dir).isEmpty) g,
  ];
  if (missing.isNotEmpty) {
    return fail('the profile produced no ${missing.join(', ')}');
  }
  return ok(
    'build profile ${profile.name}'
    '${profile.outputs.isEmpty ? '' : ': ${profile.outputs.join(', ')}'}',
  );
}

Future<ItemResult> _buildApplication(
  String dir,
  ApplicationConfig app,
  String platform,
  bool dryRun,
  StringSink out,
  ItemResult Function(String) fail,
  ItemResult Function(String) ok,
) async {
  final target = p.join(app.output, platform);
  final List<String> command;
  if (app.entry == null) {
    if (!isFlutterPackage(dir)) {
      return fail(
        'application: names no entry and the package is no Flutter app',
      );
    }
    command = [
      'flutter',
      'build',
      switch (platform) {
        'android' => 'apk',
        'ios' => 'ios',
        _ => platform,
      },
    ];
  } else if (platform == 'web') {
    command = [
      'dart',
      'compile',
      'js',
      app.entry!,
      '-o',
      p.join(target, '${app.name}.js'),
    ];
  } else if (platform == hostPlatform) {
    command = [
      'dart',
      'compile',
      'exe',
      app.entry!,
      '-o',
      p.join(target, Platform.isWindows ? '${app.name}.exe' : app.name),
    ];
  } else {
    return fail(
      'a Dart application is compiled for $platform on a $platform host '
      '(this is $hostPlatform)',
    );
  }
  out.writeln('  \$ ${command.join(' ')}');
  if (dryRun) return ok('dry run');
  Directory(p.join(dir, target)).createSync(recursive: true);
  final code = await runCommandLine(command, dir, const {}, out);
  if (code != 0) return fail('`${command.join(' ')}` exited with $code');
  final copied = app.entry == null ? 0 : _bundle(dir, app, target);
  return ok(
    'application ${app.name} for $platform'
    '${app.entry == null ? '' : ' in $target'}'
    '${copied == 0 ? '' : ', $copied file(s) bundled'}',
  );
}

/// Copies the application's bundled files into [target], keeping their
/// paths; answers how many.
int _bundle(String dir, ApplicationConfig app, String target) {
  var copied = 0;
  for (final g in app.bundle) {
    for (final e in Glob(g, context: p.posix).listSync(root: dir)) {
      if (e is! File) continue;
      final rel = p.relative(e.path, from: dir);
      final to = File(p.join(dir, target, rel))
        ..parent.createSync(recursive: true);
      File(e.path).copySync(to.path);
      copied++;
    }
  }
  return copied;
}

// -------------------------------------------------------------------- run

/// `buildkit :run --profile <name> [--device <id>] [--config <c>]`: runs a
/// project's `run:` profile — its command, else `flutter run` for a Flutter
/// app, else `dart run` — in the project folder, with the profile's
/// arguments and environment; its exit code is the command's.
class RunExecutor extends CommandExecutor {
  RunExecutor({this.out, this.exec});

  /// Where the program's output goes (tests); default the terminal.
  final StringSink? out;

  /// Runs the simulator tools (`xcrun`, `open`; tests); default
  /// [Process.run].
  final SimulatorExec? exec;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':run runs one profile of one project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(runCommandName);
    final name = options['profile']?.toString();
    if (name == null || name.isEmpty) {
      return const ToolResult.failure(
        'usage: buildkit :run --profile <name> [--device <id>] '
        '[--config debug|profile|release]',
        exitCode: 2,
      );
    }
    final model = await loadBuildkitModel(args);
    final found = pickConfiguredProject(
      model,
      args,
      (c) => c.runProfiles.containsKey(name),
      'a run profile `$name`',
    );
    if (found.error != null) {
      return ToolResult.failure(found.error, exitCode: 2);
    }
    final project = found.project!;
    final profile = found.config!.runProfiles[name]!;
    final config = options['config']?.toString() ?? profile.configuration;
    if (config != null && !runConfigurations.contains(config)) {
      return ToolResult.failure(
        '--config is one of ${runConfigurations.join(', ')}',
        exitCode: 2,
      );
    }
    final dir = profile.dir == null
        ? project.absolutePath
        : p.normalize(p.join(project.absolutePath, profile.dir));
    if (!Directory(dir).existsSync()) {
      return ToolResult.failure(
        'run profile $name: its dir `${profile.dir}` does not exist',
        exitCode: 2,
      );
    }
    final flutter = profile.command.isEmpty && isFlutterPackage(dir);
    var device = options['device']?.toString() ?? profile.device;
    if (flutter && device != null && simulatorKinds.containsKey(device)) {
      if (args.dryRun) {
        sink.writeln(
          '${project.id}: device $device: an available '
          '${simulatorKinds[device]} simulator, booted and shown',
        );
      } else {
        final udid = await prepareSimulator(
          device,
          exec ?? _processRun,
          sink,
        );
        if (udid == null) {
          return ToolResult.failure(
            'run profile $name: no ${simulatorKinds[device]} simulator '
            'available (install an iOS runtime in Xcode > Settings > '
            'Platforms, or create a simulator in Xcode > Window > Devices)',
          );
        }
        device = udid;
      }
    }
    for (final step in profile.before) {
      sink.writeln('${project.id}: \$ $step');
      if (args.dryRun) continue;
      final code = await runCommandLine(
        shellCommandOf(step),
        dir,
        profile.env,
        out,
        inherit: out == null,
      );
      if (code != 0) {
        return ToolResult.failure(
          'run profile $name: before: `$step` exited with $code',
          exitCode: code,
        );
      }
    }
    final command = runCommandOf(
      profile,
      flutter: flutter,
      device: device,
      configuration: config,
    );
    sink.writeln('${project.id}: \$ ${command.join(' ')}');
    if (args.dryRun) return const ToolResult.success();
    final code = await runCommandLine(
      command,
      dir,
      profile.env,
      out,
      inherit: out == null,
    );
    return code == 0
        ? const ToolResult.success()
        : ToolResult.failure(
            'run profile $name exited with $code',
            exitCode: code,
          );
  }
}

/// Runs a program and answers its result: [Process.run], replaceable in
/// tests.
typedef SimulatorExec =
    Future<ProcessResult> Function(String program, List<String> arguments);

Future<ProcessResult> _processRun(String program, List<String> arguments) =>
    Process.run(program, arguments);

/// The symbolic devices of a run profile (`device: ipad`) and the
/// simulator kind each picks.
const simulatorKinds = {'ipad': 'iPad', 'iphone': 'iPhone'};

/// A `before:` step as the command line of the platform's shell.
List<String> shellCommandOf(String step) =>
    Platform.isWindows ? ['cmd', '/c', step] : ['sh', '-c', step];

/// The simulator a symbolic [device] picks from `xcrun simctl list devices
/// available -j` ([listing]): a booted one of its kind, else the first of
/// its kind on the newest iOS runtime; null when there is none.
({String udid, String name, bool booted})? pickSimulator(
  String device,
  Map<String, Object?> listing,
) {
  final kind = simulatorKinds[device];
  if (kind == null) return null;
  final runtimes =
      (listing['devices'] as Map? ?? const {}).entries
          .where((e) => e.key.toString().contains('SimRuntime.iOS-'))
          .toList()
        ..sort((a, b) => _runtimeOrder(b.key.toString(), a.key.toString()));
  final candidates = [
    for (final runtime in runtimes)
      for (final d in (runtime.value as List? ?? const []).whereType<Map<Object?, Object?>>())
        if (d['name'].toString().startsWith(kind) &&
            d['isAvailable'] != false)
          (
            udid: d['udid'].toString(),
            name: d['name'].toString(),
            booted: d['state'] == 'Booted',
          ),
  ];
  if (candidates.isEmpty) return null;
  return candidates.firstWhere((c) => c.booted, orElse: () => candidates.first);
}

/// Compares two runtime keys (`...SimRuntime.iOS-18-2`) by their version.
int _runtimeOrder(String a, String b) {
  List<int> version(String key) => key
      .substring(key.indexOf('iOS-') + 4)
      .split('-')
      .map((s) => int.tryParse(s) ?? 0)
      .toList();
  final va = version(a), vb = version(b);
  for (var i = 0; i < va.length && i < vb.length; i++) {
    if (va[i] != vb[i]) return va[i].compareTo(vb[i]);
  }
  return va.length.compareTo(vb.length);
}

/// Picks the simulator a symbolic [device] names, boots it (waiting until
/// it has booted) and shows the Simulator app; answers its UDID, null when
/// there is no such simulator (or no `xcrun`, off macOS).
Future<String?> prepareSimulator(
  String device,
  SimulatorExec exec,
  StringSink sink,
) async {
  final ProcessResult listed;
  try {
    listed = await exec('xcrun', [
      'simctl',
      'list',
      'devices',
      'available',
      '-j',
    ]);
  } on ProcessException {
    return null;
  }
  if (listed.exitCode != 0) return null;
  final Object? listing;
  try {
    listing = jsonDecode(listed.stdout.toString());
  } on FormatException {
    return null;
  }
  if (listing is! Map<String, Object?>) return null;
  final sim = pickSimulator(device, listing);
  if (sim == null) return null;
  sink.writeln(
    'device $device: ${sim.name} (${sim.udid})'
    '${sim.booted ? ', booted' : ', booting'}',
  );
  await exec('xcrun', ['simctl', 'bootstatus', sim.udid, '-b']);
  await exec('open', ['-a', 'Simulator']);
  return sim.udid;
}

/// The command line of [profile]: its command with its arguments, else
/// `flutter run` (device, configuration, target) for a Flutter app, else the
/// Dart command of the target ([dartScriptCommand]: a file as `dart <file>`).
List<String> runCommandOf(
  RunProfile profile, {
  required bool flutter,
  String? device,
  String? configuration,
}) {
  if (profile.command.isNotEmpty) return [...profile.command, ...profile.args];
  if (flutter) {
    final d = device ?? profile.device;
    return [
      'flutter',
      'run',
      if (d != null) ...['-d', d],
      if (configuration != null) '--$configuration',
      if (profile.target != null) ...['-t', profile.target!],
      ...profile.args,
    ];
  }
  return dartScriptCommand(profile.target, profile.args);
}

// ------------------------------------------------------------------ bench

/// `buildkit :bench [--only <name>] [--collect [--label <l>]] [--compare
/// [<before.csv> <after.csv>]]`: runs the selected projects' `bench:`
/// programs (default the project of the current folder, else every project
/// declaring one) and shows their `[PERF]` measurements; `--collect` keeps
/// each run as a run file, `--compare` compares two runs of each benchmark
/// (the two newest, or the two files given) op by op.
class BenchExecutor extends CommandExecutor {
  BenchExecutor({this.out, this.clock});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  /// The run's time (tests); default now.
  final DateTime Function()? clock;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':bench selects its own projects (-p, --path, --only)',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(benchCommandName);
    final tolerance = double.tryParse('${options['tolerance'] ?? ''}') ?? 0.25;
    final floor = int.tryParse('${options['noise-floor'] ?? ''}') ?? 50;
    final failOnRegression = options['fail-on-regression'] == true;
    final positional =
        args.commandArgs[benchCommandName]?.positionalArgs ??
        args.positionalArgs;
    if (options['compare'] == true && positional.length == 2) {
      final before = PerfRun.parseCsv(File(positional[0]).readAsStringSync());
      final after = PerfRun.parseCsv(File(positional[1]).readAsStringSync());
      return _compare(sink, before, after, tolerance, floor, failOnRegression);
    }
    final model = await loadBuildkitModel(args);
    final only = listOption(options['only']);
    final benches = [
      for (final (project, config) in _selected(model, args, options))
        for (final b in config.bench.values)
          if (only.isEmpty || only.contains(b.name)) (project, b),
    ];
    if (benches.isEmpty) {
      return const ToolResult.failure(
        'no selected project declares a bench: entry',
        exitCode: 2,
      );
    }
    var failed = false;
    if (options['compare'] != true || options['collect'] == true) {
      for (final (project, bench) in benches) {
        final ok = await _runBench(
          sink,
          project,
          bench,
          collect: options['collect'] == true,
          label: options['label']?.toString(),
          dryRun: args.dryRun,
        );
        failed |= !ok;
      }
    }
    if (options['compare'] == true) {
      for (final (project, bench) in benches) {
        final runs = runFiles(project.absolutePath, bench.name);
        if (runs.length < 2) {
          sink.writeln(
            '${project.id} ${bench.name}: fewer than two runs to compare '
            '(buildkit :bench --collect)',
          );
          failed = true;
          continue;
        }
        sink.writeln('${project.id} ${bench.name}:');
        final result = _compare(
          sink,
          PerfRun.parseCsv(runs[runs.length - 2].readAsStringSync()),
          PerfRun.parseCsv(runs.last.readAsStringSync()),
          tolerance,
          floor,
          failOnRegression,
        );
        failed |= !result.success;
      }
    }
    return failed
        ? const ToolResult.failure(':bench: a benchmark failed or regressed')
        : const ToolResult.success();
  }

  Future<bool> _runBench(
    StringSink sink,
    Project project,
    BenchEntry bench, {
    required bool collect,
    required String? label,
    required bool dryRun,
  }) async {
    final dir = project.absolutePath;
    sink.writeln('${project.id} ${bench.name}: \$ ${bench.command.join(' ')}');
    if (dryRun) return true;
    final started = (clock ?? DateTime.now)();
    final lines = <String>[];
    final code = await runCommandLine(
      bench.command,
      dir,
      bench.env,
      _LineSink(sink, lines),
    );
    final measurements = PerfRun.collect(lines);
    if (measurements.isEmpty) {
      sink.writeln('  no [PERF] line in the output: nothing measured');
      return false;
    }
    for (final m in measurements) {
      sink.writeln(
        '  ${m.op.padRight(32)} ${'${m.ms} ms'.padLeft(10)}'
        '${m.extra.isEmpty ? '' : '  ${m.extraText}'}',
      );
    }
    if (collect) {
      final stamp = _stamp(started);
      final file = File(
        p.join(
          dir,
          benchRunFolder,
          '${bench.name}_$stamp${label == null ? '' : '-$label'}.csv',
        ),
      )..parent.createSync(recursive: true);
      final run = PerfRun({
        'bench': bench.name,
        'run': p.basenameWithoutExtension(file.path),
        'started': started.toIso8601String(),
        'host': Platform.localHostname,
        'dart': Platform.version.split(' ').first,
        'commit': ?_commit(dir),
        'command': bench.command.join(' '),
      }, measurements);
      file.writeAsStringSync(run.toCsv());
      sink.writeln('  collected: ${p.relative(file.path, from: dir)}');
    }
    if (code != 0) sink.writeln('  the benchmark exited with $code');
    return code == 0;
  }

  ToolResult _compare(
    StringSink sink,
    PerfRun before,
    PerfRun after,
    double tolerance,
    int floor,
    bool failOnRegression,
  ) {
    final changes = comparePerfRuns(
      before,
      after,
      tolerance: tolerance,
      noiseFloorMs: floor,
    );
    sink.write(formatComparison(before, after, changes));
    final slower = changes.any((c) => c.verdict == PerfVerdict.slower);
    return failOnRegression && slower
        ? const ToolResult.failure('an op got slower')
        : const ToolResult.success();
  }
}

/// Where a project's benchmark runs are kept, relative to it.
const benchRunFolder = 'testlog/bench';

/// The run files of [bench] in the project at [dir], oldest first.
List<File> runFiles(String dir, String bench) {
  final folder = Directory(p.join(dir, benchRunFolder));
  if (!folder.existsSync()) return const [];
  final name = RegExp('^${RegExp.escape(bench)}_(\\d{8}-\\d{4})(-.*)?\\.csv\$');
  final files = [
    for (final f in folder.listSync().whereType<File>())
      if (name.hasMatch(p.basename(f.path))) f,
  ];
  String stamp(File f) => name.firstMatch(p.basename(f.path))!.group(1)!;
  return files..sort((a, b) {
    final byStamp = stamp(a).compareTo(stamp(b));
    return byStamp != 0
        ? byStamp
        : a.statSync().modified.compareTo(b.statSync().modified);
  });
}

String _stamp(DateTime t) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${t.year}${two(t.month)}${two(t.day)}-${two(t.hour)}${two(t.minute)}';
}

String? _commit(String dir) {
  try {
    final r = Process.runSync('git', [
      'rev-parse',
      '--short',
      'HEAD',
    ], workingDirectory: dir);
    return r.exitCode == 0 ? '${r.stdout}'.trim() : null;
  } on ProcessException {
    return null;
  }
}

/// Passes output through to [sink] and keeps its lines.
class _LineSink implements StringSink {
  _LineSink(this.sink, this.lines);

  final StringSink sink;
  final List<String> lines;
  final StringBuffer _partial = StringBuffer();

  @override
  void write(Object? obj) {
    sink.write(obj);
    _partial.write(obj);
    final text = _partial.toString();
    final parts = text.split('\n');
    lines.addAll(parts.sublist(0, parts.length - 1));
    _partial
      ..clear()
      ..write(parts.last);
  }

  @override
  void writeln([Object? obj = '']) => write('$obj\n');

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      write(objects.join(separator));

  @override
  void writeCharCode(int charCode) => write(String.fromCharCode(charCode));
}

// --------------------------------------------------------------- pipeline

/// `buildkit :pipeline <name>`: the pipeline of that name of the project of
/// the current folder (or the one `-p` names: `pipelines:` of its
/// `buildkit.yaml`), run in the project folder; else the workspace's. The
/// same steps and options as `buildkit <name>`; a `d4rt` step runs on the
/// process's one warm interpreter.
/// The words after `--` are the pipeline's arguments (`%{args}`), passed on
/// in [CliArgs.passthroughArgs].
class PipelineExecutor extends CommandExecutor {
  PipelineExecutor({this.out});

  /// Where the pipeline's report goes (tests); default stdout.
  final StringSink? out;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':pipeline runs one pipeline',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final positional =
        args.commandArgs[pipelineCommandName]?.positionalArgs ??
        args.positionalArgs;
    if (positional.isEmpty) {
      return const ToolResult.failure(
        'usage: buildkit :pipeline <name> [-- <args>...]',
        exitCode: 2,
      );
    }
    final name = positional.first;
    var from = p.normalize(p.absolute(args.root ?? Directory.current.path));
    if (args.projectPatterns.isNotEmpty) {
      final model = await loadBuildkitModel(args);
      final found = pickConfiguredProject(
        model,
        args,
        (c) => true,
        'the project',
        fromPatternsOnly: true,
      );
      if (found.error != null) {
        return ToolResult.failure(found.error, exitCode: 2);
      }
      from = found.project!.absolutePath;
    }
    final hooks = BuildKitHooks.current;
    final handlers = hooks.pipelineStepHandlers.keys.toSet();
    final ToolPipelineConfig? config;
    try {
      final project = ToolPipelineConfigLoader.loadProject(
        tool: hooks.tool,
        fromDirectory: from,
        handlers: handlers,
      );
      config = project != null && project.pipelines.containsKey(name)
          ? project
          : ToolPipelineConfigLoader.load(
              tool: hooks.tool,
              fromDirectory: from,
              handlers: handlers,
            );
    } on FormatException catch (e) {
      return ToolResult.failure('Invalid pipeline command: ${e.message}');
    }
    if (config == null || !config.pipelines.containsKey(name)) {
      return ToolResult.failure(
        'no pipeline `$name` in the project or the workspace',
        exitCode: 2,
      );
    }
    sink.writeln(
      'pipeline $name (${config.isProject ? 'project' : 'workspace'}: '
      '${config.sourcePath})',
    );
    final ok = await ToolPipelineExecutor(
      tool: hooks.tool,
      output: sink,
      verbose: args.verbose,
      stepHandlers: hooks.pipelineStepHandlers,
    ).executeInvocation(pipelineName: name, config: config, cliArgs: args);
    return ok
        ? const ToolResult.success()
        : const ToolResult.failure('Pipeline execution failed');
  }
}

// ---------------------------------------------------------------- helpers

/// The workspace model of the buildkit workspace holding `--root` (or the
/// current folder).
Future<WorkspaceModel> loadBuildkitModel(CliArgs args) async {
  final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
  final root = findWorkspaceRootOrNull(start) ?? start;
  return WorkspaceModel.discover(root, projectRoot: root, log: stderr.writeln);
}

/// The one project [matches] means: the project holding the current
/// folder, else the only one among those `-p` selects (or, without `-p`,
/// among all) that matches.
({Project? project, ProjectConfig? config, String? error})
pickConfiguredProject(
  WorkspaceModel model,
  CliArgs args,
  bool Function(ProjectConfig) matches,
  String what, {
  bool fromPatternsOnly = false,
}) {
  final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
  final candidates = <(Project, ProjectConfig)>[];
  for (final project in model.projects) {
    final config = model.projectConfig(project);
    if (config == null || !matches(config)) continue;
    candidates.add((project, config));
  }
  if (!fromPatternsOnly && args.projectPatterns.isEmpty) {
    final here = model.projectAt(start);
    for (final (project, config) in candidates) {
      if (here != null && project.path == here.path) {
        return (project: project, config: config, error: null);
      }
    }
  }
  final narrowed = [
    for (final c in candidates)
      if (args.projectPatterns.isEmpty || _matches(c.$1, args.projectPatterns))
        c,
  ];
  if (narrowed.length == 1) {
    return (
      project: narrowed.single.$1,
      config: narrowed.single.$2,
      error: null,
    );
  }
  return (
    project: null,
    config: null,
    error: narrowed.isEmpty
        ? 'no selected project has $what'
        : 'several projects have $what '
              '(${narrowed.map((c) => c.$1.id).join(', ')}): run it in the '
              'project or name one with -p',
  );
}

/// The projects a `:bench` run covers: those `-p` / `--path` select, else
/// the project of the current folder, else every project.
List<(Project, ProjectConfig)> _selected(
  WorkspaceModel model,
  CliArgs args,
  Map<String, Object?> options,
) {
  final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
  final paths = listOption(options['path']);
  final all = [
    for (final project in model.projects)
      if (model.projectConfig(project) case final config?) (project, config),
  ];
  if (args.projectPatterns.isNotEmpty || paths.isNotEmpty) {
    return [
      for (final c in all)
        if ((args.projectPatterns.isEmpty ||
                _matches(c.$1, args.projectPatterns)) &&
            (paths.isEmpty ||
                paths.any((raw) {
                  final rel = model.paths.relative(raw) ?? raw;
                  return model.paths.isAtOrBelow(rel, c.$1.path) ||
                      model.paths.isAtOrBelow(c.$1.path, rel);
                })))
          c,
    ];
  }
  final here = model.projectAt(start);
  if (here != null) {
    return [
      for (final c in all)
        if (c.$1.path == here.path) c,
    ];
  }
  return all;
}

bool _matches(Project project, List<String> patterns) => patterns.any((g) {
  final glob = Glob(g, context: p.posix);
  return glob.matches(project.id) ||
      glob.matches(project.name) ||
      glob.matches(project.path);
});

/// A multi option's values: repeated, comma-separated, or one string.
List<String> listOption(Object? v) => [
  for (final e in switch (v) {
    final List<dynamic> l => l,
    final String s => [s],
    _ => const [],
  })
    for (final part in '$e'.split(','))
      if (part.trim().isNotEmpty) part.trim(),
];

/// Runs [command] (`sh -c`, `cmd /c` on Windows) in [dir] with [env],
/// its output to [out].
Future<int> runShell(
  String command,
  String dir,
  Map<String, String> env,
  StringSink out,
) => runCommandLine(
  Platform.isWindows ? ['cmd', '/c', command] : ['sh', '-c', command],
  dir,
  env,
  out,
);

/// Runs [command] in [dir] with [env]: its output streamed to [out], or the
/// terminal's when [inherit].
Future<int> runCommandLine(
  List<String> command,
  String dir,
  Map<String, String> env,
  StringSink? out, {
  bool inherit = false,
}) async {
  final Process process;
  try {
    process = await Process.start(
      command.first,
      command.skip(1).toList(),
      workingDirectory: dir,
      environment: env.isEmpty ? null : env,
      runInShell: Platform.isWindows,
      mode: inherit ? ProcessStartMode.inheritStdio : ProcessStartMode.normal,
    );
  } on ProcessException catch (e) {
    out?.writeln('${command.first}: ${e.message}');
    return 127;
  }
  if (!inherit) {
    final sink = out ?? stdout;
    await Future.wait([
      process.stdout.transform(utf8.decoder).forEach(sink.write),
      process.stderr.transform(utf8.decoder).forEach(sink.write),
    ]);
  }
  return process.exitCode;
}
