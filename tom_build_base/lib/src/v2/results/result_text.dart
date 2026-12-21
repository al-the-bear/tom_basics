/// A run record as the run report's text for people: the summary line, the
/// failures grouped by rule (or command), one line per passed group (`-v`
/// lists every item), the footer explaining the exit code, and one total
/// line — the only line with `--quiet`.
library;

import '../core/tool_runner.dart' show formatDuration;
import 'result_format.dart';

/// What each exit code of a run means (the run report's codes).
const runExitCodeMeanings = {
  0: 'every item passed: nothing needs you',
  1: 'an item failed: something needs you',
  2: 'refused, or a required tool is missing: nothing ran or nothing changed',
  3: 'a decision is open',
};

/// [run] as text; [quiet] gives the total line only, [verbose] lists every
/// item of the passed groups.
String renderRunText(
  RunRecord run, {
  bool verbose = false,
  bool quiet = false,
}) {
  final total = runTotalLine(run);
  if (quiet) return total;
  final lines = <String>[
    '${run.tool} ${run.command} — ${run.start.toLocal().toIso8601String().substring(0, 19)} '
        'on ${run.host ?? '?'}, ${formatDuration(run.duration)}',
  ];
  final byGroup = <String, List<ResultItem>>{};
  for (final item in run.items) {
    byGroup.putIfAbsent(item.id, () => []).add(item);
  }
  final failed = {
    for (final e in byGroup.entries)
      if (e.value.any(_needsYou)) e.key: e.value,
  };
  for (final e in failed.entries) {
    lines.add('');
    lines.add('=== ${e.key} ===');
    for (final item in e.value.where(_needsYou)) {
      lines.add(
        '  ${_status(item)} ${_scope(item.scope)}'
        '${item.reason == null ? '' : ' — ${item.reason}'}',
      );
      for (final f in item.findings) {
        lines.add('    ${_finding(f)}');
      }
      if (item.findings.isEmpty && item.findingCount > 0) {
        lines.add('    ${item.findingCount} finding(s)');
      }
    }
  }
  final passed = [
    for (final e in byGroup.entries)
      if (!failed.containsKey(e.key)) e,
  ];
  if (passed.isNotEmpty) lines.add('');
  for (final e in passed) {
    final skipped = e.value.where((i) => i.status == ResultStatus.skip).length;
    lines.add(
      '  ok ${e.key}: ${e.value.length} item(s)'
      '${skipped == 0 ? '' : ', $skipped skipped'}',
    );
    if (verbose) {
      for (final item in e.value) {
        final took = item.duration == null
            ? ''
            : ' ${formatDuration(item.duration!)}';
        lines.add(
          '    ${item.status.wire} ${_scope(item.scope)}$took'
          '${item.fromCache ? ' (cache)' : ''}',
        );
      }
    }
  }
  lines
    ..add('')
    ..add(
      'Exit ${run.exitCode}: ${runExitCodeMeanings[run.exitCode] ?? 'see the items above'}',
    )
    ..add(total);
  return lines.join('\n');
}

/// The one total line of [run]: items per status, the duration and the exit
/// code.
String runTotalLine(RunRecord run) {
  final counts = run.statusCounts;
  final parts = [
    for (final s in ResultStatus.values)
      if (counts[s]! > 0 || s == ResultStatus.pass || s == ResultStatus.fail)
        '${counts[s]} ${s == ResultStatus.timedOut ? 'timed out' : s.wire}',
  ];
  final findings = run.items.fold<int>(0, (n, i) => n + i.findingCount);
  return 'Total: ${run.items.length} item(s), ${parts.join(', ')}'
      '${findings == 0 ? '' : ', $findings finding(s)'} '
      'in ${formatDuration(run.duration)} (exit ${run.exitCode})';
}

bool _needsYou(ResultItem i) => switch (i.status) {
  ResultStatus.pass || ResultStatus.skip => false,
  ResultStatus.fail => i.subStatus != ResultSubStatus.expectedFailure,
  ResultStatus.error || ResultStatus.timedOut => true,
};

String _status(ResultItem i) =>
    '${i.status.wire.toUpperCase()}'
    '${i.subStatus == null ? '' : ' (${i.subStatus!.wire})'}';

String _scope(ResultScope s) =>
    s.kind == ResultScopeKind.workspace ? 'workspace' : s.path;

String _finding(Finding f) {
  final where = f.location == null ? '' : ' ${f.location}';
  final excepted = f.exception == null
      ? ''
      : ' [excepted: ${f.exception!.reason}]';
  final repeat = f.repeat == null ? '' : ' (repeat: ${f.repeat})';
  return '${f.severity.wire} ${f.code}$where: ${f.message}$excepted$repeat';
}
