/// Opt-in phase timings of a tool run (a code generator's `--timings`).
///
/// A run with timings measures where its wall time goes, per named phase, and
/// counts named lookups (how often each is called and how many distinct keys
/// it hits). The phase names, the counted lookups and any further tables are
/// the tool's; this library holds the mechanics and the phase table.
///
/// Off by default, and then free: every hook ([timedPhase], [timedPhaseSync],
/// [timedCount]) first asks [PhaseTimings.current], which is null outside
/// [PhaseTimings.run], and calls straight through. What the tool produces
/// never depends on it.
///
/// **Self time and inclusive time.** Phases nest. Each phase records its
/// *self* time (elapsed minus the phases nested directly in it) and its
/// *inclusive* time (elapsed, counted once when a phase re-enters itself).
/// Self times add up to the measured total, which makes the table a
/// breakdown. The nesting is carried in zone values, not in a stack, so a
/// phase started by a future that runs interleaved with another still finds
/// its own parent.
library;

import 'dart:async';

/// Accumulated time of one phase.
class PhaseStats {
  /// Number of times the phase was entered.
  int calls = 0;

  /// Microseconds spent in the phase itself, nested phases excluded.
  int selfMicros = 0;

  /// Microseconds from entering the outermost instance to leaving it.
  int inclusiveMicros = 0;
}

/// Calls of one counted lookup and the distinct keys they hit.
class CountStats {
  /// Number of calls.
  int calls = 0;

  /// The distinct keys (a file path, a library identifier, ...).
  final Set<String> keys = {};
}

/// One entered phase; the zone value that gives nested phases their parent.
class _Frame {
  _Frame(this.name, this.parent);

  final String name;
  final _Frame? parent;

  /// Microseconds of the phases nested directly in this one.
  int childMicros = 0;

  bool hasAncestorNamed(String phase) {
    for (var frame = parent; frame != null; frame = frame.parent) {
      if (frame.name == phase) return true;
    }
    return false;
  }
}

/// Zone key of the active [PhaseTimings].
final Object _timingsKey = Object();

/// Zone key of the innermost entered phase.
final Object _frameKey = Object();

/// The phase timings of one run, activated with [run].
///
/// A tool may extend it with its own statistics and tables; its hooks then
/// find the subclass through [current].
///
/// ```dart
/// final timings = PhaseTimings();
/// await timings.run(() async {
///   await timedPhase('parse', parseAll);
///   timedPhaseSync('write', writeAll);
/// });
/// print(timings.report(title: 'mytool timings', order: ['parse', 'write']));
/// ```
class PhaseTimings {
  /// The collector of the run in progress, null when timings are off.
  static PhaseTimings? get current =>
      Zone.current[_timingsKey] as PhaseTimings?;

  /// Phase statistics by phase name.
  final Map<String, PhaseStats> phases = {};

  /// Lookup statistics by lookup name.
  final Map<String, CountStats> counts = {};

  final Stopwatch _total = Stopwatch();

  /// Microseconds from the start of [run] to its end (or to now, while it
  /// runs).
  int get totalMicros => _total.elapsedMicroseconds;

  /// Runs [body] with this collector active (see [current]).
  Future<T> run<T>(Future<T> Function() body) async {
    _total.start();
    try {
      return await runZoned(body, zoneValues: {_timingsKey: this});
    } finally {
      _total.stop();
    }
  }

  /// Measures [body] as phase [name].
  Future<T> phase<T>(String name, Future<T> Function() body) async {
    final frame = _Frame(name, Zone.current[_frameKey] as _Frame?);
    final stopwatch = Stopwatch()..start();
    try {
      return await runZoned(body, zoneValues: {_frameKey: frame});
    } finally {
      _close(frame, stopwatch.elapsedMicroseconds);
    }
  }

  /// Measures the synchronous [body] as phase [name].
  T phaseSync<T>(String name, T Function() body) {
    final frame = _Frame(name, Zone.current[_frameKey] as _Frame?);
    final stopwatch = Stopwatch()..start();
    try {
      return runZoned(body, zoneValues: {_frameKey: frame});
    } finally {
      _close(frame, stopwatch.elapsedMicroseconds);
    }
  }

  /// Records a phase [name] of [micros] that already ended, nested in the
  /// phase entered now: for a phase boundary only visible from a callback.
  void recordNestedPhase(String name, int micros) {
    _close(_Frame(name, Zone.current[_frameKey] as _Frame?), micros);
  }

  void _close(_Frame frame, int elapsed) {
    final stats = phases.putIfAbsent(frame.name, PhaseStats.new);
    stats.calls++;
    stats.selfMicros += elapsed - frame.childMicros;
    if (!frame.hasAncestorNamed(frame.name)) stats.inclusiveMicros += elapsed;
    frame.parent?.childMicros += elapsed;
  }

  /// Counts one call of the lookup [name] for [key].
  void count(String name, String key) {
    final stats = counts.putIfAbsent(name, CountStats.new);
    stats.calls++;
    stats.keys.add(key);
  }

  /// The report's head and phase table: a blank line, `<title>, total <s> s`,
  /// a blank line and the table of the phases — those of [order] that ran, in
  /// that order, then the others in the order they first ended — with a last
  /// row for the time no phase holds. A tool appends its own tables.
  String report({required String title, List<String> order = const []}) {
    final total = totalMicros;
    final names = [
      ...order.where(phases.containsKey),
      ...phases.keys.where((name) => !order.contains(name)),
    ];
    var selfSum = 0;
    final rows = <List<String>>[];
    for (final name in names) {
      final stats = phases[name]!;
      selfSum += stats.selfMicros;
      rows.add([
        name,
        '${stats.calls}',
        formatSeconds(stats.selfMicros),
        formatPercent(stats.selfMicros, total),
        formatSeconds(stats.inclusiveMicros),
      ]);
    }
    rows.add([
      'unattributed',
      '',
      formatSeconds(total - selfSum),
      formatPercent(total - selfSum, total),
      '',
    ]);
    return (StringBuffer()
          ..writeln()
          ..writeln('$title, total ${formatSeconds(total)} s')
          ..writeln()
          ..writeln(
            formatTable(
              ['Phase', 'Calls', 'Self s', 'Self %', 'Inclusive s'],
              rows,
              rightAligned: {1, 2, 3, 4},
            ),
          ))
        .toString();
  }

  /// [micros] as seconds with two decimals (`1.25`).
  static String formatSeconds(int micros) => (micros / 1e6).toStringAsFixed(2);

  /// [part] as a percentage of [whole] with one decimal (`12.5 %`); empty
  /// when [whole] is zero.
  static String formatPercent(int part, int whole) =>
      whole == 0 ? '' : '${(100 * part / whole).toStringAsFixed(1)} %';

  /// A fixed-width text table: [header], a dashed rule, [rows]; columns two
  /// spaces apart, those in [rightAligned] padded on the left; trailing
  /// spaces cut.
  static String formatTable(
    List<String> header,
    List<List<String>> rows, {
    Set<int> rightAligned = const {},
  }) {
    final widths = [
      for (var i = 0; i < header.length; i++)
        [
          header[i],
          ...rows.map((r) => r[i]),
        ].map((cell) => cell.length).reduce((a, b) => a > b ? a : b),
    ];
    String line(List<String> cells) => [
      for (var i = 0; i < cells.length; i++)
        rightAligned.contains(i)
            ? cells[i].padLeft(widths[i])
            : cells[i].padRight(widths[i]),
    ].join('  ').trimRight();
    return [
      line(header),
      line([for (final w in widths) '-' * w]),
      ...rows.map(line),
    ].join('\n');
  }
}

/// Measures [body] as phase [name] when timings are on; otherwise just runs it.
Future<T> timedPhase<T>(String name, Future<T> Function() body) {
  final timings = PhaseTimings.current;
  return timings == null ? body() : timings.phase(name, body);
}

/// Synchronous [timedPhase].
T timedPhaseSync<T>(String name, T Function() body) {
  final timings = PhaseTimings.current;
  return timings == null ? body() : timings.phaseSync(name, body);
}

/// Counts one call of the lookup [name] for [key] when timings are on.
void timedCount(String name, String key) {
  PhaseTimings.current?.count(name, key);
}
