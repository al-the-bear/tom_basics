/// Running a Flutter package's browser-only tests from its ordinary suite.
///
/// A package keeps its `@TestOn('browser')` files in `test/browser/`. An
/// ordinary `flutter test` skips them silently, so a browser half that only
/// those files execute would be compiled and never run. The package's own
/// suite therefore holds one VM test that drives the directory on Chrome and
/// fails when it does not pass:
///
/// ```dart
/// final suite = TomBrowserSuite();
/// test('test/browser passes on Chrome', () async {
///   final failure = TomBrowserSuite.failureOf(await suite.run());
///   expect(failure, isNull, reason: failure);
/// }, skip: suite.skipReason);
/// ```
///
/// The child run is bounded: when it has not exited after
/// [TomBrowserSuite.timeout] (shorter than the ten minutes a caller's test
/// allows), its process tree is killed and the failure quotes the child's
/// last output, so a hang names where it hung. Every line the child writes is
/// kept, and handed to `onOutput` as it arrives.
///
/// Framework-free like the rest of this package: it answers a skip reason and
/// a failure, and the caller's test framework asserts on them.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'process_tree.dart';

/// The browser-only tests of the package in [workingDirectory].
final class TomBrowserSuite {
  /// The directory, relative to [workingDirectory], holding the browser tests.
  final String directory;

  /// The package root; the current directory by default, which is where
  /// `flutter test` runs a package's suite.
  final String workingDirectory;

  /// How long the child may run before its process tree is killed. Shorter
  /// than the ten minutes the callers' tests allow, so the run's own failure,
  /// with the child's last output, is what a hang reports.
  final Duration timeout;

  /// How long the output is read after the child exited. A process the child
  /// started (Chrome, a test host) inherits its output pipes and may outlive
  /// it; waiting for the pipes to close would then wait for that process.
  final Duration outputGrace;

  /// Called with every line the child writes (stdout and stderr), as it
  /// arrives; null keeps the output for the result only.
  final void Function(String line)? onOutput;

  final Map<String, String> _environment;

  /// The variable that turns the run off, for a machine without Chrome.
  static const skipVariable = 'TOM_SKIP_BROWSER_TESTS';

  /// The exit code of a [run] that did not finish within [timeout]: no
  /// process exits with it (a killed POSIX process answers the negative
  /// signal, a Windows one a non-negative code).
  static const timedOutExitCode = -1000000;

  /// How many of the child's last lines a timed-out run quotes.
  static const tailLines = 80;

  TomBrowserSuite({
    this.directory = 'test/browser',
    String? workingDirectory,
    Map<String, String>? environment,
    this.timeout = const Duration(minutes: 8),
    this.outputGrace = const Duration(seconds: 5),
    this.onOutput,
  }) : workingDirectory = workingDirectory ?? Directory.current.absolute.path,
       _environment = environment ?? Platform.environment;

  /// The `flutter` executable of the SDK running this suite, or null.
  ///
  /// `flutter test` sets `FLUTTER_ROOT` for the processes it starts; the
  /// suite uses the SDK it is already running under rather than whichever
  /// `flutter` a `PATH` lookup would find.
  String? get flutterExecutable {
    final root = _environment['FLUTTER_ROOT'];
    if (root == null || root.isEmpty) return null;
    return '$root/bin/${Platform.isWindows ? 'flutter.bat' : 'flutter'}';
  }

  /// Why the run cannot happen here, naming what would make it run; null when
  /// it can.
  String? get skipReason {
    if (_environment[skipVariable] == '1') {
      return '$skipVariable=1 is set; unset it to run $directory on Chrome';
    }
    final flutter = flutterExecutable;
    if (flutter == null || !File(flutter).existsSync()) {
      return 'FLUTTER_ROOT does not point at a flutter executable '
          '(${_environment['FLUTTER_ROOT'] ?? 'unset'})';
    }
    if (!Directory('$workingDirectory/$directory').existsSync()) {
      return 'no $directory directory in $workingDirectory';
    }
    return null;
  }

  /// Runs `flutter test --platform chrome` over [directory].
  ///
  /// [defines] reach the browser code as `--dart-define`s
  /// (`String.fromEnvironment`) — the one channel from the VM test that drives
  /// the run into the page, for an address or a token the VM side knows only
  /// at run time, such as a server it started.
  ///
  /// `flutter` on Windows is `flutter.bat`, which only a shell runs; the
  /// child is started through one there. Its stdin is closed at once: nothing
  /// answers a prompt. The result is the child's exit code and output; a run
  /// past [timeout] has its process tree killed and answers
  /// [timedOutExitCode], its stderr naming the timeout and quoting the
  /// child's last [tailLines] lines.
  ///
  /// Throws a [StateError] when [skipReason] is not null.
  Future<ProcessResult> run({Map<String, String> defines = const {}}) async {
    final reason = skipReason;
    if (reason != null) throw StateError(reason);
    final arguments = [
      'test',
      '--platform',
      'chrome',
      for (final define in defines.entries)
        '--dart-define=${define.key}=${define.value}',
      directory,
    ];
    final process = await Process.start(
      flutterExecutable!,
      arguments,
      workingDirectory: workingDirectory,
      runInShell: Platform.isWindows,
    );
    unawaited(process.stdin.close().catchError((Object _) {}));

    final stdoutText = StringBuffer();
    final stderrText = StringBuffer();
    final tail = <String>[];
    StreamSubscription<String> read(
      Stream<List<int>> stream,
      StringBuffer into,
      String label,
    ) => stream
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .listen((line) {
          into.writeln(line);
          tail.add('$label$line');
          if (tail.length > tailLines) tail.removeAt(0);
          onOutput?.call(line);
        });
    final subscriptions = [
      read(process.stdout, stdoutText, ''),
      read(process.stderr, stderrText, 'stderr: '),
    ];
    final outputRead = Future.wait([
      for (final s in subscriptions) s.asFuture<void>(),
    ]);

    int? exitCode;
    try {
      exitCode = await process.exitCode.timeout(timeout);
    } on TimeoutException {
      killProcessTree(process.pid);
      await process.exitCode.timeout(
        const Duration(seconds: 10),
        onTimeout: () => timedOutExitCode,
      );
    }
    // Read what is still on its way, but never wait on a process that only
    // inherited the pipes.
    await outputRead.timeout(outputGrace, onTimeout: () => const []);
    for (final s in subscriptions) {
      await s.cancel();
    }

    if (exitCode == null) {
      return ProcessResult(
        process.pid,
        timedOutExitCode,
        '$stdoutText',
        '$stderrText'
            '\n`flutter ${arguments.join(' ')}` did not finish within '
            '$timeout; its process tree was killed. Its last output:\n'
            '${tail.join('\n')}',
      );
    }
    return ProcessResult(
      process.pid,
      exitCode,
      '$stdoutText',
      '$stderrText',
    );
  }

  /// Why [result] is not a passing browser suite, with its output; null when
  /// it is one.
  ///
  /// A run that exits 0 must also say `All tests passed`: `flutter test` over
  /// a directory whose every file was skipped exits 0 and asserted nothing.
  static String? failureOf(ProcessResult result) {
    final out = '${result.stdout}';
    if (result.exitCode == timedOutExitCode) {
      return 'the browser suite did not finish in time.\n${result.stderr}';
    }
    if (result.exitCode != 0) {
      return 'the browser suite failed (exit ${result.exitCode}).\n'
          'stdout:\n$out\nstderr:\n${result.stderr}';
    }
    if (!out.contains('All tests passed')) {
      return 'the browser suite exited 0 without reporting a passing run, '
          'which is what a fully-skipped directory looks like.\n'
          'stdout:\n$out';
    }
    return null;
  }
}

/// Kills [pid] and every process it started, with the tree taken before the
/// signal (a killed parent's children are no longer its descendants).
/// Windows: `taskkill /T /F`, which walks the tree itself.
void killProcessTree(int pid) {
  if (Platform.isWindows) {
    Process.runSync('taskkill', ['/PID', '$pid', '/T', '/F']);
    return;
  }
  final Set<int> tree;
  try {
    tree = processTreeOf(pid);
  } on ProcessException {
    Process.killPid(pid, ProcessSignal.sigkill);
    return;
  }
  for (final member in tree) {
    Process.killPid(member, ProcessSignal.sigkill);
  }
}
