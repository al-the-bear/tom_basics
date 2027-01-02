/// Native v2 executor for the `:stats` command: what the run records say
/// (tom_build_base's one result format, `testlog/results/` of the workspace
/// folder and of every project): the slowest and the most frequent
/// commands, the slowest parts, and the trend over time.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The name of the command.
const String statsCommandName = 'stats';

/// Reads the run records and summarises them.
class StatsExecutor extends CommandExecutor {
  StatsExecutor({this.out, this.now});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  /// The time the window ends at (tests); default now.
  final DateTime Function()? now;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':stats reads the records of the whole workspace',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(statsCommandName);
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = findWorkspaceRootOrNull(start) ?? start;
    if (options['scripts'] == true) {
      return _scripts(sink, root, json: options['json'] == true);
    }
    if (options['last'] == true) {
      final place = _placeOf(start, root);
      final last = const ResultStore().last(place);
      if (last == null) {
        return ToolResult.failure('no run recorded in $place', exitCode: 2);
      }
      sink.writeln(renderRunText(last, verbose: args.verbose));
      return const ToolResult.success();
    }
    final days = int.tryParse('${options['days'] ?? ''}') ?? 30;
    final top = int.tryParse('${options['top'] ?? ''}') ?? 10;
    final command = options['command'] as String?;
    final end = (now ?? DateTime.now)();
    final runs = await collectRuns(root);
    final window = [
      for (final r in runs)
        if (!r.start.isBefore(end.subtract(Duration(days: days))) &&
            (command == null || _matches(r.command, command)))
          r,
    ];
    final stats = RunStats.of(window, end: end, days: days);
    if (options['json'] == true) {
      sink.writeln(
        const JsonEncoder.withIndent('  ').convert(stats.toJson(top: top)),
      );
    } else {
      sink.writeln(stats.render(top: top, root: root));
    }
    return const ToolResult.success();
  }

  /// `--scripts`: the run statistics of the scripts
  /// (`testlog/results/script-stats.json`) of the workspace folder [root]
  /// and, when it is another folder, of the Tom root above it.
  static ToolResult _scripts(
    StringSink sink,
    String root, {
    required bool json,
  }) {
    final folders = [
      ...{root, ?tomRootAbove(root)},
    ];
    if (json) {
      sink.writeln(
        const JsonEncoder.withIndent('  ').convert({
          'folders': [
            for (final f in folders)
              {
                'folder': f,
                'file': ScriptStats.fileOf(f),
                'scripts': {
                  for (final e in ScriptStats.load(f).scripts.entries)
                    e.key: e.value.toJson(),
                },
              },
          ],
        }),
      );
      return const ToolResult.success();
    }
    for (final f in folders) {
      sink.writeln(renderScriptStats(f, ScriptStats.load(f)));
    }
    return const ToolResult.success();
  }

  /// The place whose `last.json` `--last` reads: the project holding
  /// [start] when it has records, else the workspace folder [root].
  static String _placeOf(String start, String root) {
    for (var dir = start; ; dir = p.dirname(dir)) {
      if (File(p.join(ResultStore.folderOf(dir), lastRunFile)).existsSync()) {
        return dir;
      }
      if (dir == root || p.dirname(dir) == dir) return root;
    }
  }

  static bool _matches(String recorded, String asked) {
    final want = asked.startsWith(':') ? asked : ':$asked';
    return recorded == asked ||
        recorded.split(' ').contains(want) ||
        recorded.split(' ').contains(asked);
  }

  /// Every run recorded under [root] (the workspace folder and its
  /// projects), each once: a run stored in several places (a project's part
  /// and the whole) counts as its whole, the record with the most items.
  static Future<List<RunRecord>> collectRuns(String root) async {
    final places = <String>{root};
    try {
      final model = await WorkspaceModel.discover(root, projectRoot: root);
      places.addAll(model.projects.map((x) => x.absolutePath));
    } on Object {
      // Without a listing, the workspace folder's records alone.
    }
    final byId = <String, RunRecord>{};
    for (final place in places) {
      for (final run in const ResultStore().read(place)) {
        final known = byId[run.id];
        if (known == null || run.items.length > known.items.length) {
          byId[run.id] = run;
        }
      }
    }
    return byId.values.toList()..sort((a, b) => a.start.compareTo(b.start));
  }
}

/// Durations of one name (a command or a part): how often, the median and
/// the longest, the total.
class DurationStat {
  DurationStat(this.name, List<Duration> durations)
    : count = durations.length,
      total = durations.fold(Duration.zero, (a, b) => a + b),
      median = _median(durations),
      max = durations.fold(Duration.zero, (a, b) => b > a ? b : a);

  final String name;
  final int count;
  final Duration total;
  final Duration median;
  final Duration max;

  Map<String, Object> toJson() => {
    'name': name,
    'count': count,
    'medianMs': median.inMilliseconds,
    'maxMs': max.inMilliseconds,
    'totalMs': total.inMilliseconds,
  };

  static Duration _median(List<Duration> ds) {
    if (ds.isEmpty) return Duration.zero;
    final sorted = [...ds]..sort();
    final mid = sorted.length ~/ 2;
    return sorted.length.isOdd
        ? sorted[mid]
        : (sorted[mid - 1] + sorted[mid]) ~/ 2;
  }
}

/// The summary of a window of runs.
class RunStats {
  RunStats._(
    this.runs,
    this.commands,
    this.parts,
    this.trend,
    this.days,
    this.hosts,
  );

  /// The runs of the window.
  final int runs;

  /// Per command, by run duration.
  final List<DurationStat> commands;

  /// Per timed part.
  final List<DurationStat> parts;

  /// Per command, the median duration of each week of the window, oldest
  /// first (null: no run that week).
  final Map<String, List<Duration?>> trend;
  final int days;
  final Set<String> hosts;

  static RunStats of(
    List<RunRecord> runs, {
    required DateTime end,
    int days = 30,
  }) {
    final byCommand = <String, List<RunRecord>>{};
    final byPart = <String, List<Duration>>{};
    for (final r in runs) {
      byCommand.putIfAbsent(r.command, () => []).add(r);
      for (final part in r.parts) {
        byPart.putIfAbsent(part.name, () => []).add(part.duration);
      }
    }
    final weeks = (days / 7).ceil().clamp(1, 52);
    final trend = <String, List<Duration?>>{};
    for (final e in byCommand.entries) {
      final buckets = List.generate(weeks, (_) => <Duration>[]);
      for (final r in e.value) {
        final age = end.difference(r.start).inDays ~/ 7;
        if (age < weeks) buckets[weeks - 1 - age].add(r.duration);
      }
      trend[e.key] = [
        for (final b in buckets) b.isEmpty ? null : DurationStat('', b).median,
      ];
    }
    return RunStats._(
      runs.length,
      [
        for (final e in byCommand.entries)
          DurationStat(e.key, [for (final r in e.value) r.duration]),
      ],
      [for (final e in byPart.entries) DurationStat(e.key, e.value)],
      trend,
      days,
      {for (final r in runs) r.host ?? '?'},
    );
  }

  List<DurationStat> _slowest(List<DurationStat> xs, int top) => ([
    ...xs,
  ]..sort((a, b) => b.median.compareTo(a.median))).take(top).toList();

  List<DurationStat> _frequent(List<DurationStat> xs, int top) =>
      ([...xs]..sort((a, b) => b.count.compareTo(a.count))).take(top).toList();

  Map<String, Object?> toJson({int top = 10}) => {
    'days': days,
    'runs': runs,
    'hosts': hosts.toList()..sort(),
    'slowestCommands': [for (final s in _slowest(commands, top)) s.toJson()],
    'frequentCommands': [for (final s in _frequent(commands, top)) s.toJson()],
    'slowestParts': [for (final s in _slowest(parts, top)) s.toJson()],
    'trend': {
      for (final s in _frequent(commands, top))
        s.name: [for (final d in trend[s.name]!) d?.inMilliseconds],
    },
  };

  String render({int top = 10, String? root}) {
    if (runs == 0) {
      return 'No runs recorded in the last $days day(s)'
          '${root == null ? '' : ' under $root'}.';
    }
    String row(DurationStat s) =>
        '  ${s.name.padRight(40)} ${'${s.count}'.padLeft(5)} x  '
        'median ${formatDuration(s.median).padLeft(9)}  '
        'max ${formatDuration(s.max).padLeft(9)}';
    final lines = <String>[
      '$runs run(s) in the last $days day(s) on ${(hosts.toList()..sort()).join(', ')}',
      '',
      '=== Slowest commands (median) ===',
      ..._slowest(commands, top).map(row),
      '',
      '=== Most frequent commands ===',
      ..._frequent(commands, top).map(row),
    ];
    if (parts.isNotEmpty) {
      lines
        ..add('')
        ..add('=== Slowest parts (median) ===')
        ..addAll(_slowest(parts, top).map(row));
    }
    lines
      ..add('')
      ..add('=== Trend: median per week, oldest first ===');
    for (final s in _frequent(commands, top)) {
      final weeks = trend[s.name]!
          .map((d) => d == null ? '-' : formatDuration(d))
          .join('  ');
      lines.add('  ${s.name.padRight(40)} $weeks');
    }
    return lines.join('\n');
  }
}

/// The Tom root above [folder] (the nearest folder holding
/// `.tom/tom_root.yaml`, [folder] itself included), or null.
String? tomRootAbove(String folder) {
  for (var dir = p.normalize(p.absolute(folder)); ; dir = p.dirname(dir)) {
    if (File(p.join(dir, kTomRootFile)).existsSync()) return dir;
    if (p.dirname(dir) == dir) return null;
  }
}

/// The table `:stats --scripts` prints for [folder]: one row per script,
/// the most recent run first.
String renderScriptStats(String folder, ScriptStats stats) {
  final b = StringBuffer(
    'Scripts run through buildkit - $folder '
    '(${ScriptStats.relativePath})\n',
  );
  if (stats.scripts.isEmpty) {
    b.write('  no script counted yet\n');
    return '$b';
  }
  final rows = stats.scripts.entries.toList()
    ..sort((a, b) => b.value.lastRun.compareTo(a.value.lastRun));
  final width = rows.map((e) => e.key.length).fold(6, (a, b) => a > b ? a : b);
  String two(int n) => n.toString().padLeft(2, '0');
  String when(DateTime t) {
    final l = t.toLocal();
    return '${l.year}-${two(l.month)}-${two(l.day)} ${two(l.hour)}:${two(l.minute)}';
  }

  b.writeln(
    '  ${'script'.padRight(width)}  ${'runs'.padLeft(5)}  '
    '${'last run'.padRight(16)}  ${'last'.padLeft(8)}  ${'average'.padLeft(8)}  code',
  );
  for (final e in rows) {
    final s = e.value;
    b.writeln(
      '  ${e.key.padRight(width)}  ${'${s.runs}'.padLeft(5)}  '
              '${when(s.lastRun).padRight(16)}  '
              '${formatDuration(s.lastDuration).padLeft(8)}  '
              '${formatDuration(s.averageDuration).padLeft(8)}  ${s.code ?? ''}'
          .trimRight(),
    );
  }
  b.write('  ${rows.length} script(s)\n');
  return '$b';
}
