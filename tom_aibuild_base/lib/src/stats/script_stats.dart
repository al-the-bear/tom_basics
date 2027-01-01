/// The run statistics of the scripts buildkit runs (Tom Checks, part buildkit
/// additions: Run statistics; decisions DP-part-buildkit-7 and -10).
///
/// One file per workspace folder and at the Tom root,
/// `testlog/results/script-stats.json` ([ScriptStats.relativePath]), beside
/// the run records of `testlog/results/` but never pushed out: per script id
/// how often it ran, when it last ran, how long its last run took and its
/// average duration. Every run buildkit makes of a script counts
/// ([ScriptStats.record]); a script that is not yet Dart is started through
/// `buildkit :script` and counts with the code `wrapped`
/// ([ScriptStat.wrapped]). The file lives under `testlog/`, which is never
/// tracked. Its format is [ScriptStats.formatVersion] (see
/// `doc/script_stats.md`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// The statistics of one script.
class ScriptStat {
  const ScriptStat({
    required this.runs,
    required this.lastRun,
    required this.lastDuration,
    required this.averageDuration,
    this.code,
  });

  /// `code` of a script started through `buildkit :script`: still not
  /// integrated (a script that is not yet Dart), but run through buildkit.
  static const wrapped = 'wrapped';

  /// How often it ran.
  final int runs;

  /// When its last run started (UTC).
  final DateTime lastRun;

  /// How long its last run took.
  final Duration lastDuration;

  /// The mean duration of all its runs.
  final Duration averageDuration;

  /// How the script was last run: [wrapped] (through `buildkit :script`), or
  /// null (a run buildkit makes itself).
  final String? code;

  /// This entry after one more run of [duration] started [at]; [code] is the
  /// run's (`null` keeps none).
  ScriptStat counted(Duration duration, DateTime at, {String? code}) {
    final n = runs + 1;
    final mean =
        (averageDuration.inMicroseconds * runs + duration.inMicroseconds) / n;
    return ScriptStat(
      runs: n,
      lastRun: at.toUtc(),
      lastDuration: duration,
      averageDuration: Duration(microseconds: mean.round()),
      code: code,
    );
  }

  /// The first run of a script.
  static ScriptStat first(Duration duration, DateTime at, {String? code}) =>
      ScriptStat(
        runs: 1,
        lastRun: at.toUtc(),
        lastDuration: duration,
        averageDuration: duration,
        code: code,
      );

  Map<String, Object?> toJson() => {
    'runs': runs,
    'lastRun': lastRun.toUtc().toIso8601String(),
    'lastDuration': lastDuration.inMilliseconds,
    'averageDuration': averageDuration.inMilliseconds,
    if (code != null) 'code': code,
  };

  /// An entry of the file, or null when it is not one.
  static ScriptStat? fromJson(Object? json) {
    if (json is! Map) return null;
    final runs = json['runs'];
    final last = DateTime.tryParse('${json['lastRun']}');
    final lastMs = json['lastDuration'];
    final avgMs = json['averageDuration'];
    if (runs is! int ||
        runs < 1 ||
        last == null ||
        lastMs is! int ||
        avgMs is! int) {
      return null;
    }
    final code = json['code'];
    return ScriptStat(
      runs: runs,
      lastRun: last.toUtc(),
      lastDuration: Duration(milliseconds: lastMs),
      averageDuration: Duration(milliseconds: avgMs),
      code: code is String ? code : null,
    );
  }
}

/// The statistics file of one folder (a workspace folder or the Tom root).
class ScriptStats {
  ScriptStats(this.scripts);

  /// The file, relative to its folder.
  static const relativePath = 'testlog/results/script-stats.json';

  /// The file's format.
  static const formatVersion = 1;

  /// Per script id, its statistics.
  final Map<String, ScriptStat> scripts;

  /// The file of [folder].
  static String fileOf(String folder) =>
      p.join(folder, 'testlog', 'results', 'script-stats.json');

  /// The statistics of [folder]; empty when it has no file, or when the file
  /// cannot be read (an entry that is not one is left out).
  static ScriptStats load(String folder) {
    final file = File(fileOf(folder));
    if (!file.existsSync()) return ScriptStats({});
    Object? json;
    try {
      json = jsonDecode(file.readAsStringSync());
    } on FormatException {
      return ScriptStats({});
    } on FileSystemException {
      return ScriptStats({});
    }
    final scripts = json is Map ? json['scripts'] : null;
    final out = <String, ScriptStat>{};
    if (scripts is Map) {
      for (final e in scripts.entries) {
        final s = ScriptStat.fromJson(e.value);
        if (s != null) out['${e.key}'] = s;
      }
    }
    return ScriptStats(out);
  }

  /// Counts one run of [scriptId] that started [at] and took [duration] in
  /// the file of [folder], and answers the script's new entry. The file is
  /// read again and written through a temporary file renamed over it, so a
  /// reader never sees half a file; two runs that end at the same moment may
  /// count as one (the statistics are a signal, not an audit log).
  static ScriptStat record(
    String folder,
    String scriptId,
    Duration duration, {
    DateTime? at,
    String? code,
  }) {
    final stats = load(folder);
    final when = at ?? DateTime.now().subtract(duration);
    final old = stats.scripts[scriptId];
    final entry = old == null
        ? ScriptStat.first(duration, when, code: code)
        : old.counted(duration, when, code: code);
    stats.scripts[scriptId] = entry;
    stats.write(folder);
    return entry;
  }

  /// Writes the file of [folder] (the folders are created).
  void write(String folder) {
    final file = File(fileOf(folder));
    file.parent.createSync(recursive: true);
    final ids = scripts.keys.toList()..sort();
    final text = const JsonEncoder.withIndent('  ').convert({
      'formatVersion': formatVersion,
      'scripts': {for (final id in ids) id: scripts[id]!.toJson()},
    });
    final tmp = File('${file.path}.$pid.tmp');
    tmp.writeAsStringSync('$text\n');
    tmp.renameSync(file.path);
  }
}

/// The id a script is counted under: its path relative to [folder] with `/`
/// (e.g. `.claude/skills/_lib/dirty_work.py`), or its absolute path with `/`
/// when it lies outside [folder].
String scriptIdOf(String folder, String path) {
  final abs = p.normalize(p.absolute(path));
  final root = p.normalize(p.absolute(folder));
  final rel = p.isWithin(root, abs) ? p.relative(abs, from: root) : abs;
  return rel.replaceAll(r'\', '/');
}

/// The interpreter of a script, as `buildkit :script` starts it: from its
/// shebang line (`#!/usr/bin/env python3`, `#!/bin/bash -e`), else from its
/// extension (`.py`, `.sh`, `.bash`, `.dart`, `.js`, `.mjs`, `.cjs`, `.ts`,
/// `.rb`, `.pl`, `.ps1`); null when neither names one. [head] is the start of
/// the file (its first line is read); [windows] picks `python` over
/// `python3`, which a Windows host does not have.
List<String>? scriptInterpreter(
  String path, {
  String? head,
  bool windows = false,
}) {
  final first = head == null
      ? ''
      : const LineSplitter().convert(head).firstOrNull ?? '';
  if (first.startsWith('#!')) {
    final words = first.substring(2).trim().split(RegExp(r'\s+'))
      ..removeWhere((w) => w.isEmpty);
    if (words.isNotEmpty) {
      final isEnv = p.posix.basename(words.first) == 'env';
      final rest = isEnv
          ? words.skip(1).where((w) => w != '-S').toList()
          : words;
      if (rest.isNotEmpty) {
        // A shebang's absolute interpreter path does not exist on Windows:
        // its name is looked up on PATH there.
        final exe = windows ? p.posix.basename(rest.first) : rest.first;
        return [windows && exe == 'python3' ? 'python' : exe, ...rest.skip(1)];
      }
    }
  }
  final python = windows ? 'python' : 'python3';
  return switch (p.extension(path).toLowerCase()) {
    '.py' => [python],
    '.sh' || '.bash' => ['bash'],
    '.dart' => ['dart', 'run'],
    '.js' || '.mjs' || '.cjs' => ['node'],
    '.ts' => ['npx', 'tsx'],
    '.rb' => ['ruby'],
    '.pl' => ['perl'],
    '.ps1' => ['pwsh', '-File'],
    _ => null,
  };
}

/// The runs of this process, counted where they happen (a check rule, a
/// D4rt script, a pipeline step) and written to the statistics once, when
/// the run ends ([flush]). Off until the host tool turns it on ([enabled]:
/// the `buildkit` binary does; a library user or a test counts nothing).
/// Within one process a script counts once: its durations are added up, so
/// a rule run over fifty projects is one run of that rule.
abstract final class ScriptRuns {
  /// Whether runs are counted.
  static bool enabled = false;

  static final _pending = <String, ({Duration duration, String? code})>{};

  /// Counts [duration] for [scriptId] (an id, or a script's absolute path,
  /// made relative by [flush]).
  static void count(String scriptId, Duration duration, {String? code}) {
    if (!enabled) return;
    final old = _pending[scriptId];
    _pending[scriptId] = (
      duration: (old?.duration ?? Duration.zero) + duration,
      code: code ?? old?.code,
    );
  }

  /// The runs counted so far, taken (the counter is empty after).
  static Map<String, ({Duration duration, String? code})> take() {
    final out = Map.of(_pending);
    _pending.clear();
    return out;
  }

  /// Writes the runs counted so far into the statistics of [folder] (an
  /// absolute path inside it as its [scriptIdOf]) and answers their ids.
  /// [at] is when the runs started; a file that cannot be written is left
  /// (the statistics never fail a run).
  static List<String> flush(String folder, {DateTime? at}) {
    final runs = take();
    if (runs.isEmpty) return const [];
    final stats = ScriptStats.load(folder);
    final when = (at ?? DateTime.now()).toUtc();
    final ids = <String>[];
    for (final e in runs.entries) {
      final id = p.isAbsolute(e.key) ? scriptIdOf(folder, e.key) : e.key;
      final old = stats.scripts[id];
      stats.scripts[id] = old == null
          ? ScriptStat.first(e.value.duration, when, code: e.value.code)
          : old.counted(e.value.duration, when, code: e.value.code);
      ids.add(id);
    }
    try {
      stats.write(folder);
    } on FileSystemException {
      return const [];
    }
    return ids;
  }
}
