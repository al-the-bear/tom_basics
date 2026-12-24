/// How the fleet run starts the processes whose output the user watches
/// live — a sub-skill on a host, a build — and the build watchdog
/// (`_fr_run_with_watchdog`, `_fr_kill_tree` of `fleet_run_lib.sh`).
///
/// Probes whose output the run reads (reachability, HEADs, scans) go
/// through the walk's [FleetProcessRunner]; what the script lets stream to
/// the terminal goes through a [FleetRunStreamer], which writes the output
/// to the run's sinks as it arrives. A test injects either; no real host is
/// dialled.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../fleet_status/fleet_walk.dart';

/// A handle the watchdog terminates a running command through. The default
/// streamer registers the process it starts ([attach]); [terminate] then
/// signals its whole process tree, deepest first.
class FleetRunKillSwitch {
  int? _pid;
  bool _fired = false;

  /// Whether the watchdog fired.
  bool get fired => _fired;

  /// Registers the process [pid] (the streamer calls it after the start).
  void attach(int pid) => _pid = pid;

  /// Signals the attached process and all its descendants with [signal]
  /// (`_fr_kill_tree`): `pgrep -P` walks the children (macOS and Linux, the
  /// only driver platforms). Nothing attached: nothing to do.
  Future<void> terminate([ProcessSignal signal = ProcessSignal.sigterm]) async {
    _fired = true;
    final pid = _pid;
    if (pid != null) await fleetRunKillTree(pid, signal);
  }
}

/// `_fr_kill_tree <pid> [signal]`: [signal] to [pid] and every descendant,
/// deepest first, best-effort.
Future<void> fleetRunKillTree(int pid, ProcessSignal signal) async {
  try {
    final r = await Process.run('pgrep', ['-P', '$pid']);
    for (final c in '${r.stdout}'.split(RegExp(r'\s+'))) {
      final child = int.tryParse(c);
      if (child != null) await fleetRunKillTree(child, signal);
    }
  } on ProcessException {
    // No pgrep: the process itself is still signalled.
  }
  Process.killPid(pid, signal);
}

/// Runs [executable] with [arguments], its stdout and stderr streamed to the
/// run's sinks as they arrive; answers the exit code (127 when it cannot be
/// started). [kill], when given, is attached to the process.
typedef FleetRunStreamer =
    Future<int> Function(
      String executable,
      List<String> arguments, {
      Map<String, String>? environment,
      String? workingDirectory,
      FleetRunKillSwitch? kill,
    });

/// The real [FleetRunStreamer] onto [out] and [err]: [Process.start] with
/// exactly [environment] (when given: no parent environment mixed in),
/// stdin closed at once.
FleetRunStreamer fleetRunStreamProcess(StringSink out, StringSink err) =>
    (executable, arguments, {environment, workingDirectory, kill}) async {
      final Process proc;
      try {
        proc = await Process.start(
          executable,
          arguments,
          environment: environment,
          includeParentEnvironment: environment == null,
          workingDirectory: workingDirectory,
        );
      } on ProcessException catch (e) {
        err.writeln('$executable: ${e.message}');
        return 127;
      }
      kill?.attach(proc.pid);
      unawaited(proc.stdin.close().catchError((_) {}));
      const text = Utf8Decoder(allowMalformed: true);
      final o = proc.stdout.transform(text).forEach(out.write);
      final e = proc.stderr.transform(text).forEach(err.write);
      final code = await proc.exitCode;
      await Future.wait([o, e]);
      return code;
    };

/// A [FleetRunStreamer] over a captured [runner] (tests, and a caller that
/// injects a stand-in for ssh): the output is written to [out] and [err]
/// when the process ends. It cannot be terminated.
FleetRunStreamer fleetRunStreamerOf(
  FleetProcessRunner runner,
  StringSink out,
  StringSink err,
) => (executable, arguments, {environment, workingDirectory, kill}) async {
  final r = await runner(
    executable,
    arguments,
    environment: environment,
    workingDirectory: workingDirectory,
  );
  if (r.stdout.isNotEmpty) out.write(r.stdout);
  if (r.stderr.isNotEmpty) err.write(r.stderr);
  return r.exitCode < 0 ? 127 : r.exitCode;
};

/// `_fr_run_with_watchdog <budget_s> <label> <cmd>`: [body] under a
/// wall-clock watchdog on the driver, so a hung build cannot wedge the
/// whole fleet run.
///
/// * [budgetSeconds] <= 0: the watchdog is off; [body]'s exit code is
///   answered as it is.
/// * > 0: when [body] outlives the budget, [warn] gets one line, its process
///   tree is sent TERM through the [FleetRunKillSwitch] [body] was given,
///   then KILL after a grace of up to [graceSeconds], and 124 is answered
///   (coreutils `timeout`'s convention); otherwise [body]'s own exit code.
///
/// The script polls every `TOM_FR_WATCHDOG_POLL` seconds (default 5); here a
/// timer fires at the budget, which is the same contract without the poll's
/// granularity. When [body] is an ssh, killing the tree kills the local ssh
/// client: a build on the peer may go on there as an orphan, but the
/// driver's loop is free to report and go on.
Future<int> fleetRunWithWatchdog(
  int budgetSeconds,
  String label,
  Future<int> Function(FleetRunKillSwitch kill) body, {
  required void Function(String line) warn,
  int graceSeconds = 5,
}) async {
  final kill = FleetRunKillSwitch();
  final running = body(kill);
  if (budgetSeconds <= 0) return running;
  final done = Completer<int>();
  unawaited(running.then(done.complete, onError: done.completeError));
  final first = await Future.any([
    done.future,
    Future<int?>.delayed(Duration(seconds: budgetSeconds), () => null),
  ]);
  if (first != null) return first;
  warn(
    'watchdog: $label exceeded ${budgetSeconds}s wall-clock — terminating '
    '(hung? see the streamed log for the wedged step/package)',
  );
  await kill.terminate();
  final graceful = await Future.any([
    done.future.then<bool>((_) => true),
    Future<bool>.delayed(Duration(seconds: graceSeconds), () => false),
  ]);
  if (!graceful) await kill.terminate(ProcessSignal.sigkill);
  try {
    await done.future.timeout(const Duration(seconds: 5));
  } on Object {
    // Reaped or not, the watchdog answers 124.
  }
  return 124;
}
