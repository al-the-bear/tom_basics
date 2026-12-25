/// The skills built on the fleet run and the single-host composites
/// (build_tom 04_wst2):
///
/// * `tom_pull` ([skillPullSteps]): pull_code → pull_ai → pull_binaries;
/// * `tom_push` ([skillPushSteps]): push_ai → push_binaries → push_code;
/// * `tom_reconcile` ([SkillLocalComposite.reconcile]): reconcile_code, then
///   reconcile_ai, the AI half not run after a decision (exit 3) or a
///   refusal (exit 2) of the code half;
/// * the progress log of the long fleet runs ([FleetRunProgressLog],
///   `tom_setup_progress_log`).
///
/// Each step runs as its own process, as the scripts run it: the skill
/// script `<skills>/<name>/<name>.sh` beside them, with `bash` (that script
/// may be the one-line `exec buildkit :skill-<name>`).
library;

import 'dart:io';

import '../code/skill_log.dart';
import 'fleet_run_process.dart';

/// `tom_pull`'s steps, in order.
const skillPullSteps = ['tom_pull_code', 'tom_pull_ai', 'tom_pull_binaries'];

/// `tom_push`'s steps, in order.
const skillPushSteps = ['tom_push_ai', 'tom_push_binaries', 'tom_push_code'];

/// A single-host composite: each step the skill script of its name in
/// [skillsDir], run with [forward] (`--dry-run`, `--quiet`) through
/// [streamer].
class SkillLocalComposite {
  /// A composite named [skill].
  SkillLocalComposite({
    required this.skill,
    required this.skillsDir,
    required this.log,
    required this.streamer,
    required this.forward,
    this.environment,
  });

  /// The skill's name in its messages (`SKILL`).
  final String skill;

  /// The skills folder (`<root>/.claude/skills`).
  final String skillsDir;

  /// The log.
  final SkillLog log;

  /// What runs a step, its output streamed.
  final FleetRunStreamer streamer;

  /// The flags every step gets.
  final List<String> forward;

  /// The steps' environment (null: this process's).
  final Map<String, String>? environment;

  String _script(String name) => '$skillsDir/$name/$name.sh';

  Future<int> _bash(String script, List<String> args) =>
      streamer('bash', [script, ...args], environment: environment);

  /// `tom_pull` / `tom_push`: every one of [steps] in order, the run going
  /// on after a failed step; 0 every step ok, 1 a step failed. [machine]
  /// is named in the first line, [okNote] in the closing one.
  Future<int> runSteps(
    List<String> steps, {
    required String machine,
    required String okNote,
  }) async {
    final failed = <String>[];
    log.info('$skill: starting (machine=$machine)');
    for (final name in steps) {
      final script = _script(name);
      if (!File(script).existsSync()) {
        log.error('$skill: $name not found: $script');
        failed.add(name);
        continue;
      }
      log.step('$skill: $name');
      if (await _bash(script, forward) != 0) failed.add(name);
    }
    if (failed.isEmpty) {
      log.stepDone(skill, 0, okNote);
      return 0;
    }
    log.stepDone(skill, 1, 'failed: ${failed.join(' ')}');
    return 1;
  }

  /// `tom_reconcile`: `tom_reconcile_code` with [forward] and [dirty]
  /// (`--dirty=<mode>`, when given), then `tom_reconcile_ai`. 0 both ok,
  /// 1 a half failed, 2 the code half refused, 3 a decision is needed.
  Future<int> reconcile({String? dirty}) async {
    log.step('$skill: code (tom_reconcile_code)');
    final rc = await _bash(_script('tom_reconcile_code'), [
      ...forward,
      if (dirty != null) '--dirty=$dirty',
    ]);
    var overall = 0;
    switch (rc) {
      case 0:
        break;
      case 3:
        log.stepDone(
          skill,
          3,
          'decision needed on uncommitted work - the AI half did not run',
        );
        return 3;
      case 2:
        log.stepDone(skill, 2, 'the code half refused');
        return 2;
      default:
        overall = 1;
    }
    log.step('$skill: AI state (tom_reconcile_ai)');
    if (await _bash(_script('tom_reconcile_ai'), forward) != 0) overall = 1;
    log.stepDone(skill, overall, 'code exit $rc');
    return overall;
  }
}

/// A [StringSink] writing to two sinks (`tee -a`).
class _Tee implements StringSink {
  _Tee(this.a, this.b);
  final StringSink a;
  final IOSink b;

  @override
  void write(Object? obj) {
    a.write(obj);
    b.write(obj);
  }

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) {
    a.writeAll(objects, separator);
    b.writeAll(objects, separator);
  }

  @override
  void writeCharCode(int charCode) {
    a.writeCharCode(charCode);
    b.writeCharCode(charCode);
  }

  @override
  void writeln([Object? obj = '']) {
    a.writeln(obj);
    b.writeln(obj);
  }
}

/// `tom_setup_progress_log <name>`: a long fleet run's stdout and stderr
/// teed into `<root>/ztmp/<name>_<YYYYMMDD_HHMMSS>.log`, revealed in VS
/// Code (`code -r`, best-effort). A no-op when `TOM_LOG_FILE` is set (a
/// sub-skill inherits it and never tees twice), under the dry run, or
/// without a root.
class FleetRunProgressLog {
  FleetRunProgressLog._(this.out, this.err, this.file, this._sink);

  /// [out] / [err] as they are: no progress log.
  FleetRunProgressLog.none(this.out, this.err) : file = null, _sink = null;

  /// Sets the log up for [name] in [root] (see the class comment).
  static Future<FleetRunProgressLog> setup({
    required String name,
    required String? root,
    required StringSink out,
    required StringSink err,
    required Map<String, String> environment,
    required bool dryRun,
    bool quiet = false,
    DateTime? now,
  }) async {
    if ((environment['TOM_LOG_FILE'] ?? '').isNotEmpty || dryRun) {
      return FleetRunProgressLog.none(out, err);
    }
    if (root == null || root.isEmpty) return FleetRunProgressLog.none(out, err);
    final IOSink sink;
    final String file;
    try {
      Directory('$root/ztmp').createSync(recursive: true);
      final t = now ?? DateTime.now();
      String two(int v) => v.toString().padLeft(2, '0');
      file =
          '$root/ztmp/${name}_${t.year}${two(t.month)}${two(t.day)}_'
          '${two(t.hour)}${two(t.minute)}${two(t.second)}.log';
      sink = File(file).openWrite(mode: FileMode.append);
    } on FileSystemException {
      return FleetRunProgressLog.none(out, err);
    }
    final log = FleetRunProgressLog._(
      _Tee(out, sink),
      _Tee(err, sink),
      file,
      sink,
    );
    if (!quiet) {
      log.out.writeln(
        '[info] progress log → $file (open in VS Code; tail to follow live)',
      );
    }
    try {
      await Process.run('code', ['-r', file]);
    } on ProcessException {
      // No `code` CLI (a headless host): nothing to reveal.
    }
    return log;
  }

  /// stdout, teed.
  final StringSink out;

  /// stderr, teed.
  final StringSink err;

  /// The log file, or null.
  final String? file;
  final IOSink? _sink;

  /// The environment the run's processes get: `TOM_LOG_FILE` exported.
  Map<String, String> environmentFor(Map<String, String> env) =>
      file == null ? env : {...env, 'TOM_LOG_FILE': file!};

  /// Flushes and closes the file.
  Future<void> close() async => _sink?.close();
}
