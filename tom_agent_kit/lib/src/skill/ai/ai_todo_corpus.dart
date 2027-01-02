/// The todo-schema hook and the todo-corpus sweep of `_ai`: the rest of
/// `.claude/skills/_lib/ai_lib.sh`, and `report_todo_corpus_sweep.sh`.
///
/// * [AiTodoCorpus.enableTodoSchemaHook] arms an `_ai` clone's
///   `*.todo.yaml` guard — only when the hook and the guard it invokes are
///   there (a hook pointed at a clone without them checks nothing).
/// * [AiTodoCorpus.check] sweeps the WHOLE fleet's `*.todo.yaml` corpus with
///   `_ai/schemas/validate_todo_corpus.py`, including the todo files outside
///   `_ai` no pre-commit guard sees. Advisory (1 for a defect, never a
///   failed sync); it skips loudly without the validator, without
///   pyyaml/jsonschema, or for a root that is no workspace root. An interval
///   in minutes throttles it on the stamp in the clone's git directory;
///   each call is recorded in the call log beside it, and once a week of
///   calls is on record the pull path's rate is printed.
///
/// The validator and the guard are `_ai`'s own Python (its schemas): they
/// are run, not ported.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

import '../code/skill_git.dart';
import '../code/skill_log.dart';
import 'ai_support.dart';

/// `TOM_TODO_SWEEP_LOG_MAX`: the call log's lines.
const aiTodoSweepLogMax = 400;

/// `TOM_TODO_SWEEP_RATE_MIN_DAYS`: the days on record before a rate.
const aiTodoSweepRateMinDays = 7;

/// `_tom_todo_sweep_stamp <ai>`: the clone's sweep stamp, or null when it
/// has no `.git` folder (a non-clone gets no stamp, and is swept).
String? aiTodoSweepStamp(String ai) =>
    Directory(p.join(ai, '.git')).existsSync()
    ? '$ai/.git/tom_last_todo_sweep'
    : null;

/// `_tom_todo_sweep_log <ai>`: the clone's call log, or null.
String? aiTodoSweepLog(String ai) => Directory(p.join(ai, '.git')).existsSync()
    ? '$ai/.git/tom_todo_sweep.log'
    : null;

/// `_tom_file_age_minutes <file>`: whole minutes since its mtime (truncated
/// as the shell's arithmetic is), or null.
int? aiFileAgeMinutes(String file, {DateTime? now}) {
  final FileStat st;
  try {
    st = File(file).statSync();
  } on FileSystemException {
    return null;
  }
  if (st.type == FileSystemEntityType.notFound) return null;
  final nowS = (now ?? DateTime.now()).millisecondsSinceEpoch ~/ 1000;
  final mtime = st.modified.millisecondsSinceEpoch ~/ 1000;
  return (nowS - mtime) ~/ 60;
}

String _localDate(int epoch) {
  final d = DateTime.fromMillisecondsSinceEpoch(epoch * 1000);
  String two(int v) => v.toString().padLeft(2, '0');
  return '${d.year.toString().padLeft(4, '0')}-${two(d.month)}-${two(d.day)}';
}

/// `_tom_todo_sweep_record <ai> <outcome> <interval>`: one line
/// `<epoch>\t<date>\t<outcome>\t<interval>` in the call log, capped at
/// [aiTodoSweepLogMax] lines (oldest dropped). [now] is the epoch
/// (`TOM_TODO_SWEEP_NOW`, else the clock). Never fails.
void aiTodoSweepRecord(String ai, String outcome, int interval, {int? now}) {
  final log = aiTodoSweepLog(ai);
  if (log == null) return;
  final at = now ?? DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final f = File(log);
  try {
    f.writeAsStringSync(
      '$at\t${_localDate(at)}\t$outcome\t$interval\n',
      mode: FileMode.append,
    );
    final lines = f.readAsLinesSync();
    if (lines.length > aiTodoSweepLogMax) {
      final keep = lines.sublist(lines.length - aiTodoSweepLogMax);
      final tmp = File('$log.tmp')..writeAsStringSync('${keep.join('\n')}\n');
      tmp.renameSync(log);
    }
  } on FileSystemException {
    // a log that cannot be written costs the measurement, not the sweep
  }
}

/// printf's `%.0f`: ties to even, as C rounds a value exactly halfway.
String _fixed0(double v) {
  final floor = v.floorToDouble();
  final frac = v - floor;
  if (frac == 0.5) {
    return (floor % 2 == 0 ? floor : floor + 1).toStringAsFixed(0);
  }
  return v.toStringAsFixed(0);
}

/// `tom_todo_sweep_rate <ai>`: how often the PULL path called the sweep on
/// this clone (calls that asked for an interval), and how many swept; null
/// until the record spans [aiTodoSweepRateMinDays] days.
String? aiTodoSweepRate(String ai) {
  final log = aiTodoSweepLog(ai);
  if (log == null || !File(log).existsSync()) return null;
  final List<String> lines;
  try {
    lines = File(log).readAsLinesSync();
  } on FileSystemException {
    return null;
  }
  var n = 0, swept = 0;
  num first = 0, last = 0;
  var since = '';
  for (final line in lines) {
    final f = line.split('\t');
    if (f.length < 4 || (num.tryParse(f[3].trim()) ?? 0) <= 0) continue;
    final at = num.tryParse(f[0].trim()) ?? 0;
    if (n == 0) {
      first = at;
      since = f[1];
    }
    n++;
    last = at;
    if (f[2] == 'swept') swept++;
  }
  if (n == 0) return null;
  final days = (last - first) / 86400;
  if (days < aiTodoSweepRateMinDays) return null;
  return 'pull path: $n call(s) over ${_fixed0(days)} day(s) since $since, '
      '${(n / days).toStringAsFixed(1)} a day; $swept swept, '
      '${n - swept} throttled';
}

/// The hook and the sweep, logged through [log], Python run by [python].
class AiTodoCorpus {
  AiTodoCorpus(this.git, {AiPython? python, this.environment})
    : python = python ?? AiPython(environment: git.environment);

  /// Git with the run's log.
  final SkillGit git;

  /// `tom_py`.
  final AiPython python;

  /// The environment read (`TOM_TODO_SWEEP_NOW`).
  final Map<String, String>? environment;

  SkillLog get log => git.log;

  int? get _now => int.tryParse(
    (environment ?? Platform.environment)['TOM_TODO_SWEEP_NOW'] ?? '',
  );

  /// `tom_enable_todo_schema_hook <repo>`: `true` live, `false` inert.
  /// Without pyyaml/jsonschema it warns that the hook will skip.
  Future<bool> enableTodoSchemaHook(String repo) async {
    if (!await git.enableRepoHooks(repo, ['schemas/todo_schema_guard.py'])) {
      return false;
    }
    if (!await python.imports('yaml, jsonschema')) {
      log.warn(
        '  todo-schema hook: python is missing pyyaml/jsonschema on this host —',
      );
      log.warn(
        '    the hook will skip (fail-open). Install them to make it bite:',
      );
      log.warn(
        '      pip install --user pyyaml jsonschema   # or: apt-get install '
        'python3-yaml python3-jsonschema',
      );
    }
    return true;
  }

  /// `tom_check_todo_corpus <ai> <root> [<interval>=0]`: 0 clean or
  /// skipped, 1 a corpus defect.
  Future<int> check(String ai, String? root, [int interval = 0]) async {
    final script = '$ai/schemas/validate_todo_corpus.py';
    if (!File(script).existsSync()) {
      log.warn(
        '  todo-corpus sweep: $script is missing — clone predates it; skipping.',
      );
      return 0;
    }
    if (!await python.imports('yaml, jsonschema')) {
      log.warn(
        '  todo-corpus sweep: python is missing pyyaml/jsonschema — skipping.',
      );
      return 0;
    }
    if (root == null ||
        root.isEmpty ||
        !File(p.join(root, '.tom', 'tom_root.yaml')).existsSync()) {
      log.warn(
        "  todo-corpus sweep: '${root == null || root.isEmpty ? '<empty>' : root}' "
        'is not a workspace root — skipping.',
      );
      log.warn(
        '    A partial sweep would report a clean corpus it never looked at.',
      );
      return 0;
    }
    final stamp = aiTodoSweepStamp(ai);
    if (interval > 0 && stamp != null && File(stamp).existsSync()) {
      final age = aiFileAgeMinutes(stamp);
      if (age != null && age < interval) {
        log.info(
          '  todo-corpus sweep: skipped — swept ${age}m ago (throttle '
          '${interval}m; TOM_TODO_SWEEP_INTERVAL_MIN)',
        );
        aiTodoSweepRecord(ai, 'throttled', interval, now: _now);
        return 0;
      }
    }
    return _sweep(ai, root, script, stamp, interval);
  }

  Future<int> _sweep(
    String ai,
    String root,
    String script,
    String? stamp,
    int interval,
  ) async {
    log.info(
      '  todo-corpus sweep: validating the *.todo.yaml corpus under $root',
    );
    final r = await python.run([aiNativePath(script), '--root', root]);
    _write(log.out, '${r.stdout}');
    _write(log.err, '${r.stderr}');
    if (stamp != null) {
      try {
        File(stamp).writeAsStringSync('');
      } on FileSystemException {
        // `: > "$stamp" 2>/dev/null || true`
      }
    }
    aiTodoSweepRecord(ai, 'swept', interval, now: _now);
    final rate = aiTodoSweepRate(ai);
    if (rate != null) log.info('  todo-corpus sweep: $rate');
    if (r.exitCode == 0) return 0;
    log.warn('  todo-corpus sweep: the corpus above does not validate.');
    log.warn(
      '    This pass is the ONLY one that sees todo files outside `_ai`;',
    );
    log.warn(
      '    those repos run no pre-commit guard, so a defect there reaches',
    );
    log.warn(
      '    main and is found here rather than being refused at the commit.',
    );
    log.warn('    Details:  python3 _ai/schemas/validate_todo_corpus.py -v');
    return 1;
  }

  static void _write(StringSink sink, String text) {
    if (text.isEmpty) return;
    sink.write(text.endsWith('\n') ? text : '$text\n');
  }

  /// `report_todo_corpus_sweep.sh`: THIS host's sweep (interval 0) from the
  /// canonical `_ai` clone [ai], or the line that there is none; every line
  /// on [log]'s stdout (the script's `2>&1`).
  Future<void> report(String? ai, String? root) async {
    if (ai == null ||
        ai.isEmpty ||
        !Directory(p.join(ai, '.git')).existsSync()) {
      log.echo('todo-corpus sweep: no _ai clone on this host');
      return;
    }
    await check(ai, root);
  }
}
