/// The fleet skills' log, ported from `.claude/skills/_lib/core_lib.sh`:
/// `tom_log` (the `[info]` / `[warn]` / `[err] ` / `[step]` lines, warnings
/// and errors on stderr), `tom_run` (a command logged as `RUN:` and run, or
/// only logged as `DRY-RUN:`), `tom_step_done` (one line per step result)
/// and `tom_iso_date`.
///
/// Every `:skill-*` command of the area `code` writes through one
/// [SkillLog]; the other areas porting a skill may do the same, so a skill
/// keeps its texts on the same streams.
library;

import 'dart:convert';
import 'dart:io';

/// The log of one skill run, honouring `--dry-run` and `--quiet`.
class SkillLog {
  SkillLog({
    StringSink? out,
    StringSink? err,
    this.dryRun = false,
    this.quiet = false,
  }) : out = out ?? stdout,
       err = err ?? stderr;

  /// Where `info` and `step` lines go (stdout).
  final StringSink out;

  /// Where `warn` and `err` lines go (stderr).
  final StringSink err;

  /// `--dry-run`: [run] only logs.
  final bool dryRun;

  /// `--quiet`: no `info` line.
  final bool quiet;

  /// `tom_log <level> <msg>`: `info`, `warn`, `err` or `step`; any other
  /// level is written as `[<level>]`.
  void log(String level, String message) {
    if (quiet && level == 'info') return;
    final prefix = switch (level) {
      'info' => '[info]',
      'warn' => '[warn]',
      'err' => '[err] ',
      'step' => '[step]',
      _ => '[$level]',
    };
    final sink = level == 'err' || level == 'warn' ? err : out;
    sink.writeln('$prefix $message');
  }

  /// An `info` line.
  void info(String message) => log('info', message);

  /// A `warn` line (stderr).
  void warn(String message) => log('warn', message);

  /// An `err` line (stderr).
  void error(String message) => log('err', message);

  /// A `step` line.
  void step(String message) => log('step', message);

  /// A plain line on stdout (the scripts' `echo`).
  void echo(String line) => out.writeln(line);

  /// `tom_run`: logs [words] (`DRY-RUN: ...` under the dry run, else
  /// `RUN: ...` unless quiet) and, unless dry, runs [action]. Answers
  /// [action]'s result, or `true` under the dry run.
  Future<bool> run(List<String> words, Future<bool> Function() action) async {
    if (dryRun) {
      info('DRY-RUN: ${words.join(' ')}');
      return true;
    }
    if (!quiet) info('RUN: ${words.join(' ')}');
    return action();
  }

  /// `tom_run <program> <args...>`: the program's output passed through to
  /// [out] and [err]; `true` when it exits 0.
  Future<bool> runProcess(
    String program,
    List<String> args, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) => run([program, ...args], () async {
    final r = await passThrough(
      program,
      args,
      workingDirectory: workingDirectory,
      environment: environment,
    );
    return r == 0;
  });

  /// Runs [program], its stdout written to [out] and its stderr to [err];
  /// answers the exit code (127 when it cannot be started).
  Future<int> passThrough(
    String program,
    List<String> args, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) async {
    try {
      final r = await Process.run(
        program,
        args,
        workingDirectory: workingDirectory,
        environment: environment,
        stdoutEncoding: const Utf8Codec(allowMalformed: true),
        stderrEncoding: const Utf8Codec(allowMalformed: true),
      );
      _write(out, '${r.stdout}');
      _write(err, '${r.stderr}');
      return r.exitCode;
    } on ProcessException catch (e) {
      err.writeln('$program: ${e.message}');
      return 127;
    }
  }

  static void _write(StringSink sink, String text) {
    if (text.isEmpty) return;
    sink.write(text.endsWith('\n') ? text : '$text\n');
  }

  /// `tom_step_done <name> <code> [<note>]`: `ok`, `DECISION NEEDED
  /// (exit=3)` or `FAIL (exit=<code>)`, with the note after ` — `.
  void stepDone(String name, int code, [String note = '']) {
    final tail = note.isEmpty ? '' : ' — $note';
    if (code == 0) {
      step('$name: ok$tail');
    } else if (code == 3) {
      step('$name: DECISION NEEDED (exit=3)$tail');
    } else {
      step('$name: FAIL (exit=$code)$tail');
    }
  }
}

/// `tom_iso_date`: [at] (default now) in UTC, `%Y-%m-%dT%H:%M:%SZ`.
String skillIsoDate([DateTime? at]) {
  final u = (at ?? DateTime.now()).toUtc();
  String two(int v) => v.toString().padLeft(2, '0');
  return '${u.year.toString().padLeft(4, '0')}-${two(u.month)}-${two(u.day)}'
      'T${two(u.hour)}:${two(u.minute)}:${two(u.second)}Z';
}
