// Copyright (c) 2026 Peter Nicolai Alexis Kyaw
// SPDX-License-Identifier: BSD-3-Clause

/// The short processes detection runs (a version query, `reg query`,
/// Spotlight), behind a seam tests replace.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';


/// The result of a short process detection runs.
final class TomDetectionRun {
  /// A result from its parts. [timedOut] when it was stopped.
  const TomDetectionRun(
    this.exitCode,
    this.stdout,
    this.stderr, {
    this.timedOut = false,
  });

  /// The exit code (−1 when it could not be started or was stopped).
  final int exitCode;

  /// Its standard output.
  final String stdout;

  /// Its standard error.
  final String stderr;

  /// Whether it was stopped at the timeout.
  final bool timedOut;

  /// Whether it exited 0.
  bool get ok => exitCode == 0 && !timedOut;

  /// What it printed, both streams.
  String get output =>
      [stdout.trim(), stderr.trim()].where((s) => s.isNotEmpty).join('\n');
}

/// Runs [executable] with [arguments], stopped after [timeout].
typedef TomDetectionRunner =
    Future<TomDetectionRun> Function(
      String executable,
      List<String> arguments, {
      Duration timeout,
    });

/// The default runner: `Process.start`, killed at the timeout. Its output is
/// read as UTF-8, a malformed byte replaced: `reg.exe` answers in the
/// console's code page (a German Windows' *Schlüssel* is no UTF-8).
Future<TomDetectionRun> runDetectionProcess(
  String executable,
  List<String> arguments, {
  Duration timeout = const Duration(seconds: 15),
}) async {
  final Process process;
  try {
    process = await Process.start(executable, arguments);
  } on ProcessException catch (e) {
    return TomDetectionRun(-1, '', e.message);
  }
  const decoder = Utf8Decoder(allowMalformed: true);
  final out = process.stdout.transform(decoder).join();
  final err = process.stderr.transform(decoder).join();
  unawaited(process.stdin.close());
  var timedOut = false;
  final code = await process.exitCode.timeout(
    timeout,
    onTimeout: () {
      timedOut = true;
      process.kill(ProcessSignal.sigkill);
      return -1;
    },
  );
  return TomDetectionRun(
    code,
    await out.timeout(const Duration(seconds: 2), onTimeout: () => ''),
    await err.timeout(const Duration(seconds: 2), onTimeout: () => ''),
    timedOut: timedOut,
  );
}
