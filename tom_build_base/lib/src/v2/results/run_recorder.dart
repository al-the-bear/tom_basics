/// The timing hook of the build tools (workspace tooling, part
/// Measurements): every run of a tool that hands [ToolRunner] a
/// [RunRecorder] is recorded in the one result format, with its duration
/// per part and the 1-minute load at its start and end where reading it is
/// cheap.
library;

import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;

import '../core/tool_runner.dart';
import '../repos/repos_manifest.dart' show reposHostId, findReposRoot;
import '../workspace_utils.dart' show findWorkspaceRootOrNull;
import 'result_format.dart';
import 'result_store.dart';

/// The environment variable that turns recording off for a process
/// (`TOM_NO_RUN_RECORD=1`): a test harness or a nested run that must not
/// write.
const noRunRecordEnv = 'TOM_NO_RUN_RECORD';

/// The 1-minute load average, read where it costs next to nothing: Linux's
/// `/proc/loadavg`, macOS's `sysctl -n vm.loadavg` (one short process); null
/// on Windows and wherever it cannot be read.
double? oneMinuteLoad() {
  try {
    if (Platform.isLinux) {
      final text = File('/proc/loadavg').readAsStringSync();
      return double.tryParse(text.split(' ').first);
    }
    if (Platform.isMacOS) {
      final r = Process.runSync('sysctl', ['-n', 'vm.loadavg']);
      if (r.exitCode != 0) return null;
      // `{ 2.10 1.95 1.80 }`
      final fields = '${r.stdout}'
          .replaceAll(RegExp(r'[{}]'), ' ')
          .trim()
          .split(RegExp(r'\s+'));
      return double.tryParse(fields.first);
    }
  } on Object {
    return null;
  }
  return null;
}

/// A run id: `<yyyymmdd-HHMMSS>-<host>-<4 random hex digits>`, sorting by
/// start time.
String newRunId(DateTime start, String host) {
  String two(int n) => n.toString().padLeft(2, '0');
  final t = start.toUtc();
  final stamp =
      '${t.year}${two(t.month)}${two(t.day)}-'
      '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  final random = Random().nextInt(0x10000).toRadixString(16).padLeft(4, '0');
  final safeHost = host.replaceAll(RegExp('[^A-Za-z0-9_-]'), '_');
  return '$stamp-$safeHost-$random';
}

/// The parts and load samples of one run, collected while it runs.
class RunTimer {
  RunTimer({bool readLoad = true})
    : start = DateTime.now(),
      loadStart = readLoad ? oneMinuteLoad() : null,
      _readLoad = readLoad;

  final DateTime start;
  final double? loadStart;
  final bool _readLoad;
  final List<TimedPart> parts = [];
  final Stopwatch _watch = Stopwatch()..start();
  Duration _partStart = Duration.zero;

  /// The time since the run started.
  Duration get elapsed => _watch.elapsed;

  /// Records a part that took [duration].
  void add(String name, Duration duration, {bool ok = true}) =>
      parts.add(TimedPart(name, duration, ok: ok));

  /// Closes the part that began at the last [mark] (or the start) under
  /// [name].
  void mark(String name) {
    final now = _watch.elapsed;
    add(name, now - _partStart);
    _partStart = now;
  }

  /// The load at the end, read now.
  double? readLoadEnd() => _readLoad ? oneMinuteLoad() : null;
}

/// Writes a record of every run of a tool through [ToolRunner] (handed as
/// its `recorder`).
class RunRecorder {
  RunRecorder({
    required this.tool,
    this.toolVersion,
    this.readLoad = true,
    this.store = const ResultStore(),
    this.onError,
  });

  /// The tool's name in the record.
  final String tool;
  final String? toolVersion;

  /// Whether the load is read at the start and the end.
  final bool readLoad;
  final ResultStore store;

  /// Told when a record cannot be written (the run's result stands).
  final void Function(Object error)? onError;

  static RunRecord? _contributed;

  /// A command that builds its own record (the check runner: rule items
  /// with their findings) hands it here; [ToolRunner.runToCompletion] writes
  /// it instead of the generic record, with the run's startup parts, its
  /// arguments and the load added.
  static void contribute(RunRecord record) => _contributed = record;

  /// The record [contribute] was handed, taken (null when none).
  static RunRecord? takeContributed() {
    final r = _contributed;
    _contributed = null;
    return r;
  }

  /// Whether recording is on for this process ([noRunRecordEnv] unset).
  static bool get enabled {
    final v = Platform.environment[noRunRecordEnv];
    return v == null || v.isEmpty || v == '0';
  }

  /// The record of a run that [timer] timed: [command] what ran, [args] as
  /// given, [result] what came of it, [executionRoot] the folder it worked
  /// from. Every [ItemResult] becomes an item of [itemKind].
  RunRecord recordOf({
    required RunTimer timer,
    required String command,
    required List<String> args,
    required ToolResult result,
    required String executionRoot,
    ResultItemKind itemKind = ResultItemKind.buildStep,
  }) {
    final end = DateTime.now();
    final root = p.normalize(p.absolute(executionRoot));
    final host = reposHostId(findReposRoot(root) ?? root);
    final items = <ResultItem>[
      for (final item in result.itemResults)
        ResultItem(
          kind: itemKind,
          id: item.commandName == null || item.commandName == 'default'
              ? command
              : ':${item.commandName}',
          scope: ResultScope(
            ResultScopeKind.project,
            _relative(item.path, root),
          ),
          status: item.skipped
              ? ResultStatus.skip
              : (item.success ? ResultStatus.pass : ResultStatus.fail),
          reason: item.success ? null : (item.error ?? item.message),
          duration: item.duration,
        ),
    ];
    if (items.isEmpty) {
      items.add(
        ResultItem(
          kind: ResultItemKind.process,
          id: command,
          scope: const ResultScope.workspace(),
          status: result.success ? ResultStatus.pass : ResultStatus.fail,
          reason: result.success ? null : result.errorMessage,
          duration: timer.elapsed,
        ),
      );
    }
    return RunRecord(
      id: newRunId(timer.start, host),
      tool: tool,
      command: command,
      arguments: args,
      toolVersion: toolVersion,
      dartSdk: Platform.version.split(' ').first,
      host: host,
      os: Platform.operatingSystem,
      start: timer.start,
      end: end,
      root: root,
      exitCode: result.exitCode,
      parts: List.of(timer.parts),
      loadStart: timer.loadStart,
      loadEnd: timer.readLoadEnd(),
      items: items,
    );
  }

  /// Stores [run] (its project parts and, for a run over several projects,
  /// the whole at the workspace folder holding its root). A write that fails
  /// is reported to [onError] and does not change the run's result.
  List<String> write(RunRecord run) {
    try {
      final root = run.root ?? Directory.current.path;
      return store.store(
        run,
        workspaceRoot: findWorkspaceRootOrNull(root) ?? root,
      );
    } on Object catch (e) {
      onError?.call(e);
      return const [];
    }
  }

  static String _relative(String path, String root) {
    final abs = p.normalize(p.absolute(path));
    if (abs == root) return '.';
    return p.isWithin(root, abs)
        ? p.split(p.relative(abs, from: root)).join('/')
        : abs;
  }
}
