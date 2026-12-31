/// The profile commands on a fixture workspace: `:build --profile` (a
/// `build-profiles:` entry with its environment and outputs, the
/// `application:` for the host and the web), `:run --profile` (a command
/// profile, the Flutter and Dart command lines, `before:` and `dir:`, the
/// symbolic simulator devices), `:bench` (`[PERF]` lines,
/// `--collect`, `--compare`, `--fail-on-regression`) and the project
/// pipelines (`:pipeline <name>` and `buildkit <name>`, a D4rt step on the
/// process's one warm interpreter, the workspace's pipeline otherwise).
///
/// Test IDs: BK-PRF-1..16.
@Timeout(Duration(minutes: 5))
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/d4rt.dart' show ScriptEngine;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/src/v2/bench/perf_records.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit_base/src/v2/executors/profile_executors.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';

/// A benchmark: prints `[PERF]` lines, `ms` from its first argument.
const _bench = r'''
void main(List<String> args) {
  final ms = args.isEmpty ? 120 : int.parse(args.first);
  print('warming up');
  print('[PERF] op=parse ms=$ms items=3');
  print('[PERF] op=tiny ms=2');
}
''';

void main() {
  late Directory root;
  late String ws;
  late String app;
  late String previous;

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  setUp(() {
    previous = Directory.current.path;
    root = Directory(
      p.join(
        Directory.systemTemp
            .createTempSync('bk_prf_')
            .resolveSymbolicLinksSync(),
        'root',
      ),
    );
    write('.tom/tom_root.yaml', 'version: 1\n');
    write('ws/buildkit_master.yaml', '''
pipelines:
  shared:
    core:
      - commands:
          - shell echo workspace > ws_ran.txt
''');
    write('ws/app/pubspec.yaml', 'name: app\nenvironment:\n  sdk: ^3.5.0\n');
    write('ws/app/bin/app.dart', "void main() => print('hello from app');\n");
    write('ws/app/tool/bench.dart', _bench);
    write('ws/app/config/app.yaml', 'mode: test\n');
    ws = p.join(root.path, 'ws');
    app = p.join(ws, 'app');
    Directory.current = app;
  });
  tearDown(() {
    Directory.current = previous;
    root.parent.deleteSync(recursive: true);
  });

  void buildkitYaml(String body) =>
      write('ws/app/buildkit.yaml', 'project_id: APP\n$body');

  Future<(int, String)> buildkit(
    List<String> args, {
    Map<String, CommandExecutor> executors = const {},
  }) async {
    final out = StringBuffer();
    exitCode = 0;
    final runOut = StringBuffer();
    await createBuildkitRunner(
      output: runOut,
      executors: {
        ...createBuildkitExecutors(),
        runCommandName: RunExecutor(out: out),
        benchCommandName: BenchExecutor(out: out),
        pipelineCommandName: PipelineExecutor(out: out),
        ...executors,
      },
      recorder: RunRecorder(tool: 'buildkit', readLoad: false),
    ).runToCompletion(args);
    final code = exitCode;
    exitCode = 0;
    return (code, '$out$runOut');
  }

  group(':build --profile', () {
    test('BK-PRF-1: a build profile runs its steps in order with its '
        'environment, then each output must exist [2026-12-25]', () async {
      buildkitYaml(r'''
build-profiles:
  probe:
    steps:
      - mkdir -p out
      - echo "$PROBE_FLAVOUR" > out/flavour.txt
    env: {PROBE_FLAVOUR: wasm}
    outputs: [out/flavour.txt]
  broken:
    steps: ["true"]
    outputs: [out/never.txt]
''');
      final (code, text) = await buildkit([':build', '--profile', 'probe']);
      expect(code, 0, reason: text);
      expect(File(p.join(app, 'out/flavour.txt')).readAsStringSync(), 'wasm\n');
      final (bad, _) = await buildkit([':build', '--profile', 'broken']);
      expect(bad, isNot(0));
    }, testOn: '!windows');

    test('BK-PRF-2: --dry-run prints the steps and runs none; a project '
        'without the profile is passed over [2026-12-25]', () async {
      buildkitYaml('build-profiles:\n  probe:\n    steps: [mkdir made]\n');
      final (code, _) = await buildkit([
        ':build',
        '--profile',
        'probe',
        '--dry-run',
      ]);
      expect(code, 0);
      expect(Directory(p.join(app, 'made')).existsSync(), isFalse);
      final none = await runBuildProfile(
        app,
        'app',
        'nothing',
        dryRun: false,
        sink: StringBuffer(),
      );
      expect(none.success, isTrue);
      expect(none.message, 'no build profile `nothing` (it has probe)');
    });

    test('BK-PRF-3: --profile application compiles the Dart entry for the '
        'host with the bundled files beside it; --profile web compiles it to '
        'JavaScript [2026-12-25]', () async {
      buildkitYaml('''
application:
  name: app
  entry: bin/app.dart
  platforms: [$hostPlatform, web]
  bundle: [config/*.yaml]
''');
      final out = StringBuffer();
      final host = await runBuildProfile(
        app,
        'app',
        'application',
        dryRun: false,
        sink: out,
      );
      expect(host.success, isTrue, reason: '${host.error}\n$out');
      final exe = p.join(
        app,
        'build/application',
        hostPlatform,
        Platform.isWindows ? 'app.exe' : 'app',
      );
      expect(Process.runSync(exe, []).stdout, 'hello from app\n');
      expect(
        File(
          p.join(app, 'build/application', hostPlatform, 'config/app.yaml'),
        ).existsSync(),
        isTrue,
      );
      expect(host.message, contains('1 file(s) bundled'));
      final web = await runBuildProfile(
        app,
        'app',
        'web',
        dryRun: false,
        sink: out,
      );
      expect(web.success, isTrue, reason: '${web.error}\n$out');
      expect(
        File(p.join(app, 'build/application/web/app.js')).existsSync(),
        isTrue,
      );
    });

    test('BK-PRF-4: a platform the application is not built for, another '
        'host\'s platform for a Dart entry, and a Flutter-less app without '
        'entry are refused [2026-12-25]', () async {
      buildkitYaml('application:\n  name: app\n  platforms: [web]\n');
      final notListed = await runBuildProfile(
        app,
        'app',
        hostPlatform,
        dryRun: true,
        sink: StringBuffer(),
      );
      expect(notListed.error, contains('built for web'));
      final noEntry = await runBuildProfile(
        app,
        'app',
        'web',
        dryRun: true,
        sink: StringBuffer(),
      );
      expect(noEntry.error, contains('no Flutter app'));
      buildkitYaml('application:\n  name: app\n  entry: bin/app.dart\n');
      final other = hostPlatform == 'linux' ? 'windows' : 'linux';
      final cross = await runBuildProfile(
        app,
        'app',
        other,
        dryRun: true,
        sink: StringBuffer(),
      );
      expect(cross.error, contains('on a $other host'));
    });
  });

  group(':run --profile', () {
    test('BK-PRF-5: a command profile runs in the project folder with its '
        'arguments and environment; its exit code is the command\'s '
        '[2026-12-25]', () async {
      write('ws/app/tool/show.dart', r'''
import 'dart:io';
void main(List<String> args) {
  print('args=${args.join(',')} mode=${Platform.environment['RUN_MODE']}');
  exit(args.contains('fail') ? 3 : 0);
}
''');
      buildkitYaml('''
run:
  show:
    command: [dart, tool/show.dart]
    args: [a, b]
    env: {RUN_MODE: demo}
  failing:
    command: [dart, tool/show.dart, fail]
''');
      final (code, text) = await buildkit([':run', '--profile', 'show']);
      expect(code, 0, reason: text);
      expect(text, contains('args=a,b mode=demo'));
      final (failed, _) = await buildkit([':run', '--profile', 'failing']);
      expect(failed, 3);
      final (missing, none) = await buildkit([':run', '--profile', 'nope']);
      expect(missing, 2, reason: none);
    });

    test('BK-PRF-6: the Flutter and Dart command lines: device and '
        'configuration, overridden on the command line; --dry-run runs '
        'nothing [2026-12-25]', () async {
      const phone = RunProfile(
        name: 'phone',
        target: 'lib/main.dart',
        device: 'iphone',
        configuration: 'profile',
        args: ['--flavor', 'dev'],
      );
      expect(
        runCommandOf(
          phone,
          flutter: true,
          device: 'macos',
          configuration: 'release',
        ),
        [
          'flutter',
          'run',
          '-d',
          'macos',
          '--release',
          '-t',
          'lib/main.dart',
          '--flavor',
          'dev',
        ],
      );
      // A Dart file runs as `dart <file>`: `dart run` would read an `@` in
      // its path (a worktree `<clone>@<name>`) as `package@version`.
      expect(runCommandOf(phone, flutter: false), [
        'dart',
        'lib/main.dart',
        '--flavor',
        'dev',
      ]);
      // A package executable (no `.dart` file) still runs with `dart run`.
      const exe = RunProfile(name: 'exe', target: 'tool:serve');
      expect(runCommandOf(exe, flutter: false), ['dart', 'run', 'tool:serve']);
      const none = RunProfile(name: 'none');
      expect(runCommandOf(none, flutter: false), ['dart', 'run']);
      buildkitYaml('run:\n  app:\n    target: bin/app.dart\n');
      final (code, text) = await buildkit([
        ':run',
        '--profile',
        'app',
        '--dry-run',
      ]);
      expect(code, 0, reason: text);
      expect(text, contains(r'APP: $ dart bin/app.dart'));
      expect(text, isNot(contains('hello from app')));
      final (badConfig, _) = await buildkit([
        ':run',
        '--profile',
        'app',
        '--config',
        'fast',
      ]);
      expect(badConfig, 2);
    });

    test('BK-PRF-15: before: runs its shell commands first, in dir: (the '
        'folder the program runs in); the run stops at the first that '
        'fails; dir: that does not exist is refused [2026-12-27]', () async {
      write('ws/app/nested/tool/show.dart', r'''
import 'dart:io';
void main() => print('ran in ${Directory.current.path.split('/').last} '
    'after ${File('prepared.txt').readAsStringSync().trim()}');
''');
      buildkitYaml('''
run:
  nested:
    dir: nested
    before:
      - echo one > prepared.txt
      - echo "\$RUN_MODE" >> prepared.txt
    env: {RUN_MODE: two}
    command: [dart, tool/show.dart]
  stops:
    before: [exit 4, echo never > never.txt]
    command: [dart, bin/app.dart]
  nowhere:
    dir: gone
    command: [dart, bin/app.dart]
''');
      final (code, text) = await buildkit([':run', '--profile', 'nested']);
      expect(code, 0, reason: text);
      expect(text, contains('ran in nested after one\ntwo'));
      expect(text, contains(r'APP: $ echo one > prepared.txt'));
      final (stopped, why) = await buildkit([':run', '--profile', 'stops']);
      expect(stopped, 4, reason: why);
      expect(File(p.join(app, 'never.txt')).existsSync(), isFalse);
      expect(why, isNot(contains('hello from app')));
      final (dry, plan) = await buildkit([
        ':run',
        '--profile',
        'stops',
        '--dry-run',
      ]);
      expect(dry, 0, reason: plan);
      expect(plan, contains(r'APP: $ exit 4'));
      expect(plan, contains(r'APP: $ dart bin/app.dart'));
      final (gone, _) = await buildkit([':run', '--profile', 'nowhere']);
      expect(gone, 2);
    });

    test('BK-PRF-16: device ipad / iphone picks a booted simulator of its '
        'kind, else the first of it on the newest iOS runtime, boots it and '
        'shows the Simulator app [2026-12-27]', () async {
      final listing = {
        'devices': {
          'com.apple.CoreSimulator.SimRuntime.iOS-17-5': [
            {'udid': 'OLD-PAD', 'name': 'iPad Air', 'state': 'Shutdown'},
            {'udid': 'OLD-PHONE', 'name': 'iPhone 15', 'state': 'Booted'},
          ],
          'com.apple.CoreSimulator.SimRuntime.iOS-18-2': [
            {'udid': 'NEW-PAD', 'name': 'iPad Pro', 'state': 'Shutdown'},
            {'udid': 'NEW-PHONE', 'name': 'iPhone 16', 'state': 'Shutdown'},
          ],
          'com.apple.CoreSimulator.SimRuntime.watchOS-11-0': [
            {'udid': 'WATCH', 'name': 'iPad Watch', 'state': 'Booted'},
          ],
        },
      };
      expect(pickSimulator('ipad', listing)?.udid, 'NEW-PAD');
      expect(pickSimulator('iphone', listing)?.udid, 'OLD-PHONE');
      expect(pickSimulator('ipad', const {'devices': {}}), isNull);
      expect(pickSimulator('macos', listing), isNull);

      final calls = <String>[];
      Future<ProcessResult> exec(String program, List<String> args) async {
        calls.add([program, ...args].join(' '));
        return ProcessResult(
          1,
          0,
          args.contains('-j') ? jsonEncode(listing) : '',
          '',
        );
      }

      final said = StringBuffer();
      expect(await prepareSimulator('ipad', exec, said), 'NEW-PAD');
      expect(calls, [
        'xcrun simctl list devices available -j',
        'xcrun simctl bootstatus NEW-PAD -b',
        'open -a Simulator',
      ]);
      expect(said.toString(), contains('iPad Pro (NEW-PAD), booting'));
      expect(
        await prepareSimulator(
          'ipad',
          (_, _) async => ProcessResult(1, 0, '{"devices":{}}', ''),
          said,
        ),
        isNull,
      );

      write('ws/app/pubspec.yaml', '''
name: app
environment:
  sdk: ^3.5.0
dependencies:
  flutter:
    sdk: flutter
''');
      buildkitYaml('run:\n  ipad:\n    device: ipad\n    before: [echo x]\n');
      final (code, text) = await buildkit([
        ':run',
        '--profile',
        'ipad',
        '--dry-run',
      ]);
      expect(code, 0, reason: text);
      expect(text, contains('device ipad: an available iPad simulator'));
      expect(text, contains(r'APP: $ flutter run -d ipad'));
    });
  });

  group(':bench', () {
    test('BK-PRF-7: the benchmark runs and its [PERF] measurements are '
        'shown; nothing is kept without --collect [2026-12-25]', () async {
      buildkitYaml('bench:\n  parse:\n    command: [dart, tool/bench.dart]\n');
      final (code, text) = await buildkit([':bench']);
      expect(code, 0, reason: text);
      expect(text, contains('warming up'));
      expect(text, matches(RegExp(r'parse\s+120 ms  items=3')));
      expect(Directory(p.join(app, benchRunFolder)).existsSync(), isFalse);
    });

    test('BK-PRF-8: --collect keeps the run with its header; two collected '
        'runs compare op by op [2026-12-25]', () async {
      buildkitYaml('''
bench:
  parse:
    command: [dart, tool/bench.dart, "100"]
''');
      final first = BenchExecutor(
        out: StringBuffer(),
        clock: () => DateTime(2026, 12, 25, 10, 0),
      );
      final (c1, t1) = await buildkit(
        [':bench', '--collect'],
        executors: {benchCommandName: first},
      );
      expect(c1, 0, reason: '$t1${first.out}');
      buildkitYaml('''
bench:
  parse:
    command: [dart, tool/bench.dart, "300"]
''');
      final second = BenchExecutor(
        out: StringBuffer(),
        clock: () => DateTime(2026, 12, 25, 11, 0),
      );
      await buildkit(
        [':bench', '--collect', '--label', 'slow'],
        executors: {benchCommandName: second},
      );
      final runs = runFiles(app, 'parse');
      expect(runs.map((f) => p.basename(f.path)), [
        'parse_20261225-1000.csv',
        'parse_20261225-1100-slow.csv',
      ]);
      final run = PerfRun.parseCsv(runs.first.readAsStringSync());
      expect(run.header['bench'], 'parse');
      expect(run.header['command'], 'dart tool/bench.dart 100');
      expect(run.measurements.map((m) => m.op), ['parse', 'tiny']);

      final (ok, compared) = await buildkit([':bench', '--compare']);
      expect(ok, 0, reason: compared);
      expect(compared, contains('APP parse:'));
      expect(compared, contains('SLOWER'));
      expect(compared, contains('noise (under the floor)'));
      final (failed, _) = await buildkit([
        ':bench',
        '--compare',
        '--fail-on-regression',
      ]);
      expect(failed, 1);
      final (looser, _) = await buildkit([
        ':bench',
        '--compare',
        '--fail-on-regression',
        '--tolerance',
        '3',
      ]);
      expect(looser, 0);
    });

    test('BK-PRF-9: --compare takes two run files; a benchmark that prints no '
        '[PERF] line fails; no benchmark is exit 2 [2026-12-25]', () async {
      write('ws/a.csv', '# run: a\nop,ms,extra\nparse,100,\n');
      write('ws/b.csv', '# run: b\nop,ms,extra\nparse,90,\n');
      final (code, text) = await buildkit([
        ':bench',
        '--compare',
        p.join(ws, 'a.csv'),
        p.join(ws, 'b.csv'),
      ]);
      expect(code, 0, reason: text);
      expect(text, contains('No op moved beyond the tolerance.'));
      buildkitYaml('bench:\n  silent:\n    command: [dart, bin/app.dart]\n');
      final (silent, said) = await buildkit([':bench']);
      expect(silent, 1);
      expect(said, contains('no [PERF] line'));
      buildkitYaml('');
      final (none, _) = await buildkit([':bench']);
      expect(none, 2);
    });
  });

  group('project pipelines', () {
    setUp(() {
      write('ws/app/tool/steps/note.dart', r'''
import 'package:tom_aibuild_base/scripting.dart';

Future<void> step(StepContext c) async {
  c.write('out/${c.args.first}.txt', 'noted');
  c.log('noted ${c.args.first}');
}
''');
      buildkitYaml('''
pipelines:
  bundle:
    core:
      - commands:
          - print bundling
          - shell echo project > ran.txt
          - d4rt tool/steps/note.dart one
          - d4rt tool/steps/note.dart two
  shared:
    core:
      - commands:
          - shell echo project-shared > shared.txt
''');
    });

    test('BK-PRF-10: :pipeline <name> runs the project\'s pipeline in its '
        'folder; its D4rt steps share the process\'s one interpreter '
        '[2026-12-25]', () async {
      final warmBefore = ScriptEngine.created
          ? ScriptEngine.instance.warmCalls
          : 0;
      final (code, text) = await buildkit([':pipeline', 'bundle']);
      expect(code, 0, reason: text);
      expect(text, contains('pipeline bundle (project:'));
      expect(text, contains('bundling'));
      expect(File(p.join(app, 'ran.txt')).readAsStringSync(), 'project\n');
      expect(File(p.join(app, 'out/one.txt')).readAsStringSync(), 'noted');
      expect(File(p.join(app, 'out/two.txt')).readAsStringSync(), 'noted');
      expect(ScriptEngine.created, isTrue);
      expect(
        ScriptEngine.instance.warmCalls - warmBefore,
        greaterThanOrEqualTo(1),
        reason: 'the second step ran on the warm interpreter',
      );
    });

    test('BK-PRF-11: `buildkit <name>` in the project runs its pipeline, '
        'before the workspace\'s of the same name [2026-12-25]', () async {
      final (code, text) = await buildkit(['shared']);
      expect(code, 0, reason: text);
      expect(
        File(p.join(app, 'shared.txt')).readAsStringSync(),
        'project-shared\n',
      );
      expect(File(p.join(ws, 'ws_ran.txt')).existsSync(), isFalse);
      final (bundled, said) = await buildkit(['bundle']);
      expect(bundled, 0, reason: said);
      expect(File(p.join(app, 'out/two.txt')).existsSync(), isTrue);
    });

    test('BK-PRF-12: outside the project, the workspace\'s pipeline; -p runs '
        'the named project\'s [2026-12-25]', () async {
      Directory.current = ws;
      final (code, text) = await buildkit([':pipeline', 'shared']);
      expect(code, 0, reason: text);
      expect(text, contains('(workspace:'));
      expect(File(p.join(ws, 'ws_ran.txt')).existsSync(), isTrue);
      final (named, said) = await buildkit([
        '-p',
        'APP',
        ':pipeline',
        'shared',
      ]);
      expect(named, 0, reason: said);
      expect(File(p.join(app, 'shared.txt')).existsSync(), isTrue);
    });

    test('BK-PRF-13: an unknown pipeline is exit 2; an unprefixed command '
        'is refused [2026-12-25]', () async {
      final (unknown, _) = await buildkit([':pipeline', 'nothing']);
      expect(unknown, 2);
      buildkitYaml('pipelines:\n  bad: {core: [{commands: [rm -rf x]}]}\n');
      final (refused, _) = await buildkit([':pipeline', 'bad']);
      expect(refused, isNot(0));
      final (asName, said) = await buildkit(['bad']);
      expect(asName, isNot(0));
      expect(said, contains('Unknown command "rm -rf x"'));
    });
  });

  group('pipeline arguments', () {
    setUp(() {
      write('ws/app/tool/steps/args.dart', r'''
import 'package:tom_aibuild_base/scripting.dart';

Future<void> step(StepContext c) async {
  c.write('out/d4rt_args.txt', c.args.join('|'));
}
''');
      buildkitYaml(r'''
pipelines:
  args:
    defaultArgs: [':all']
    core:
      - commands:
          - print got %{args.count}
          - shell printf '%s\n' %{args} > shell_args.txt
          - d4rt tool/steps/args.dart %{args}
''');
    });

    List<String> lines(String name) =>
        File(p.join(app, name)).readAsLinesSync();

    test('BK-PRF-15: the words after -- reach shell and d4rt steps one each; '
        'without them the defaults; also through `buildkit <name>` and -p '
        '[2026-12-31]', () async {
      final (code, text) = await buildkit([':pipeline', 'args']);
      expect(code, 0, reason: text);
      expect(text, contains('got 1'));
      expect(lines('shell_args.txt'), [':all']);
      expect(lines('out/d4rt_args.txt'), [':all']);

      final (given, said) = await buildkit([
        ':pipeline',
        'args',
        '--',
        ':test',
        'two words',
        "it's",
      ]);
      expect(given, 0, reason: said);
      expect(lines('shell_args.txt'), [':test', 'two words', "it's"]);
      expect(lines('out/d4rt_args.txt'), [":test|two words|it's"]);

      final (byName, named) = await buildkit(['args', '--', ':licences']);
      expect(byName, 0, reason: named);
      expect(lines('shell_args.txt'), [':licences']);

      Directory.current = ws;
      final (withP, viaP) = await buildkit([
        '-p',
        'APP',
        ':pipeline',
        'args',
        '--',
        'a b',
      ]);
      expect(withP, 0, reason: viaP);
      expect(lines('shell_args.txt'), ['a b']);
    }, testOn: '!windows');
  });

  test('BK-PRF-14: :runner no longer answers to `run`; :run is the run '
      'profile command [2026-12-25]', () async {
    final (_, text) = await buildkit([':run', '--help']);
    expect(text, contains("Run a project's run: profile"));
  });
}
