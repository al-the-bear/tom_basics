/// The `[PERF] op=<name> ms=<n> [key=value ...]` lines a benchmark prints,
/// collected into a run file and compared between two runs (`buildkit
/// :bench`; the record format of tom_reflector's `tool/perf_collect.dart`
/// and `tool/perf_compare.dart`, which it takes over).
///
/// A run file is `testlog/bench/<bench>_<YYYYMMDD-HHMM>[-<label>].csv`:
/// `# key: value` header lines (bench, run, started, host, dart, commit,
/// command), then the CSV `op,ms,extra`, one row per `[PERF]` line in the
/// order printed.
library;

import 'dart:math' as math;

/// One `[PERF] op=<name> ms=<n> [key=value ...]` line.
class PerfMeasurement {
  const PerfMeasurement(this.op, this.ms, [this.extra = const {}]);

  final String op;
  final int ms;

  /// The other `key=value` pairs of the line, in the order printed.
  final Map<String, String> extra;

  static final _line = RegExp(r'\[PERF\] op=(\S+) ms=(\d+)((?: \S+=\S*)*)');

  /// The measurement on [line], or null when it holds no `[PERF]` report.
  static PerfMeasurement? parseLine(String line) {
    final match = _line.firstMatch(line);
    if (match == null) return null;
    final extra = <String, String>{};
    for (final pair in match[3]!.trim().split(' ')) {
      if (pair.isEmpty) continue;
      final equals = pair.indexOf('=');
      extra[pair.substring(0, equals)] = pair.substring(equals + 1);
    }
    return PerfMeasurement(match[1]!, int.parse(match[2]!), extra);
  }

  String get extraText =>
      extra.entries.map((e) => '${e.key}=${e.value}').join(' ');
}

/// The measurements of one run, with its header.
class PerfRun {
  PerfRun(this.header, this.measurements);

  /// `run`, `started`, `host`, `dart`, `commit`, `tests`, ...
  final Map<String, String> header;
  final List<PerfMeasurement> measurements;

  /// The measurements in a test run's output.
  static List<PerfMeasurement> collect(Iterable<String> lines) => [
    for (final line in lines) ?PerfMeasurement.parseLine(line),
  ];

  /// The run file's text.
  String toCsv() {
    final buffer = StringBuffer();
    for (final entry in header.entries) {
      buffer.writeln('# ${entry.key}: ${entry.value}');
    }
    buffer.writeln('op,ms,extra');
    for (final m in measurements) {
      buffer.writeln('${m.op},${m.ms},${m.extraText}');
    }
    return buffer.toString();
  }

  /// Reads a run file written by [toCsv].
  static PerfRun parseCsv(String text) {
    final header = <String, String>{};
    final measurements = <PerfMeasurement>[];
    for (final line in text.split('\n')) {
      if (line.startsWith('# ')) {
        final colon = line.indexOf(': ');
        if (colon > 0) {
          header[line.substring(2, colon)] = line.substring(colon + 2);
        }
        continue;
      }
      if (line.trim().isEmpty || line == 'op,ms,extra') continue;
      final fields = line.split(',');
      final extraText = fields.length > 2 ? fields.sublist(2).join(',') : '';
      final parsed = PerfMeasurement.parseLine(
        '[PERF] op=${fields[0]} ms=${fields[1]}'
        '${extraText.isEmpty ? '' : ' $extraText'}',
      );
      if (parsed == null) {
        throw FormatException('Not a measurement row: $line');
      }
      measurements.add(parsed);
    }
    return PerfRun(header, measurements);
  }

  /// Per op: its time, the median when the run reported it more than once,
  /// and its extras from the last report.
  Map<String, PerfMeasurement> byOp() {
    final times = <String, List<int>>{};
    final last = <String, PerfMeasurement>{};
    for (final m in measurements) {
      (times[m.op] ??= []).add(m.ms);
      last[m.op] = m;
    }
    return {
      for (final op in times.keys)
        op: PerfMeasurement(op, _median(times[op]!), last[op]!.extra),
    };
  }
}

int _median(List<int> values) {
  final sorted = [...values]..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : ((sorted[middle - 1] + sorted[middle]) / 2).round();
}

/// How an op's time moved from one run to the next.
enum PerfVerdict {
  /// Slower by more than the tolerance.
  slower,

  /// Faster by more than the tolerance.
  faster,

  /// Within the tolerance.
  steady,

  /// Under the noise floor in both runs: the ratio says nothing.
  noise,

  /// Reported by the newer run only.
  added,

  /// Reported by the older run only.
  gone,
}

/// One op of a comparison.
class PerfChange {
  const PerfChange(this.op, this.before, this.after, this.verdict);

  final String op;
  final PerfMeasurement? before;
  final PerfMeasurement? after;
  final PerfVerdict verdict;

  /// after / before; null when either run lacks the op or `before` is 0 ms.
  double? get ratio => before == null || after == null || before!.ms == 0
      ? null
      : after!.ms / before!.ms;

  /// The extras whose value differs between the runs (`codeChars: 1 -> 2`).
  Map<String, String> get changedExtras {
    if (before == null || after == null) return const {};
    final keys = {...before!.extra.keys, ...after!.extra.keys};
    return {
      for (final key in keys)
        if (before!.extra[key] != after!.extra[key])
          key: '${before!.extra[key] ?? '-'} -> ${after!.extra[key] ?? '-'}',
    };
  }
}

/// Compares [before] with [after] op by op. An op moved when its ratio leaves
/// `1 ± tolerance` (0.25: slower above 1.25, faster below 1 / 1.25); ops under
/// [noiseFloorMs] in both runs are noise.
List<PerfChange> comparePerfRuns(
  PerfRun before,
  PerfRun after, {
  double tolerance = 0.25,
  int noiseFloorMs = 50,
}) {
  final old = before.byOp();
  final current = after.byOp();
  final ops = [
    ...old.keys,
    ...current.keys.where((op) => !old.containsKey(op)),
  ];
  return [
    for (final op in ops)
      PerfChange(
        op,
        old[op],
        current[op],
        _verdict(old[op], current[op], tolerance, noiseFloorMs),
      ),
  ];
}

PerfVerdict _verdict(
  PerfMeasurement? before,
  PerfMeasurement? after,
  double tolerance,
  int noiseFloorMs,
) {
  if (before == null) return PerfVerdict.added;
  if (after == null) return PerfVerdict.gone;
  if (math.max(before.ms, after.ms) < noiseFloorMs) return PerfVerdict.noise;
  // A 0 ms run against one above the floor: treat 0 as 1 ms.
  final ratio = after.ms / math.max(before.ms, 1);
  if (ratio > 1 + tolerance) return PerfVerdict.slower;
  if (ratio < 1 / (1 + tolerance)) return PerfVerdict.faster;
  return PerfVerdict.steady;
}

/// The comparison as a table, one op per line, the moved ones marked.
String formatComparison(
  PerfRun before,
  PerfRun after,
  List<PerfChange> changes,
) {
  final buffer = StringBuffer()
    ..writeln('before: ${_describe(before)}')
    ..writeln('after:  ${_describe(after)}');
  if (before.header['host'] != after.header['host']) {
    buffer.writeln(
      'WARNING: the runs are from different hosts '
      '(${before.header['host']} / ${after.header['host']}): '
      'compare runs of one machine; across machines a ratio means little.',
    );
  }
  buffer.writeln();
  final width = changes.fold<int>(2, (w, c) => math.max(w, c.op.length));
  buffer.writeln(
    '${'op'.padRight(width)}  ${'before'.padLeft(8)}  ${'after'.padLeft(8)}'
    '  ${'ratio'.padLeft(6)}  verdict',
  );
  for (final change in changes) {
    final ratio = change.ratio;
    final extras = change.changedExtras.entries
        .map((e) => '${e.key}: ${e.value}')
        .join(', ');
    buffer.writeln(
      '${change.op.padRight(width)}  '
      '${_ms(change.before).padLeft(8)}  ${_ms(change.after).padLeft(8)}  '
      '${(ratio == null ? '-' : '${ratio.toStringAsFixed(2)}x').padLeft(6)}  '
      '${_verdictText(change.verdict)}${extras.isEmpty ? '' : '  ($extras)'}',
    );
  }
  final moved = changes
      .where(
        (c) =>
            c.verdict == PerfVerdict.slower || c.verdict == PerfVerdict.faster,
      )
      .toList();
  buffer
    ..writeln()
    ..writeln(
      moved.isEmpty
          ? 'No op moved beyond the tolerance.'
          : 'Moved: ${moved.map((c) => '${c.op} ${c.ratio!.toStringAsFixed(2)}x '
                '(${_verdictText(c.verdict)})').join('; ')}',
    );
  return buffer.toString();
}

String _describe(PerfRun run) => [
  run.header['run'] ?? '?',
  if (run.header['host'] != null) 'host ${run.header['host']}',
  if (run.header['commit'] != null) 'commit ${run.header['commit']}',
].join(', ');

String _ms(PerfMeasurement? m) => m == null ? '-' : '${m.ms} ms';

String _verdictText(PerfVerdict verdict) => switch (verdict) {
  PerfVerdict.slower => 'SLOWER',
  PerfVerdict.faster => 'faster',
  PerfVerdict.steady => 'steady',
  PerfVerdict.noise => 'noise (under the floor)',
  PerfVerdict.added => 'new op',
  PerfVerdict.gone => 'no longer reported',
};
