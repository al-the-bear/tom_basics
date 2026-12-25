/// One run of `buildkit :skill-fleet-verify`: the port of
/// `.claude/skills/tom_fleet_verify/tom_fleet_verify.sh` (build_tom
/// 04_wst2). Per registry host the todo-guard toolchain's versions (python,
/// PyYAML, jsonschema), the guard suite's verdict and whether the
/// todo-corpus sweep runs there; a host it could not measure is a row with
/// the verdict NOT MEASURED and is named in the summary, never dropped.
///
/// Exit 0 iff every registry host was measured and every suite passed; 1
/// when a host is unreachable, unmeasurable or red, or a sweep reported a
/// corpus defect.
library;

import 'fleet_skill_support.dart';
import 'fleet_verify_verdicts.dart';
import 'fleet_walk.dart';

/// The script run on a host (`_verify_payload`): no `$(...)`, no backticks
/// and no shell variables (PowerShell expands them on the driver before Git
/// Bash sees them); each value printed under a marker. The suite's output is
/// redirected to a file so the `py -3` fallback fires when `python3` fails.
String fleetVerifyPayload(String root) =>
    '''
cd '$root/_ai' 2>/dev/null || { echo '@@NOREPO'; exit 0; }
echo '@@HEAD'
git rev-parse --short HEAD
echo '@@PY'
python3 -c 'import sys, yaml, jsonschema; print(sys.version.split()[0], yaml.__version__, jsonschema.__version__)' 2>/dev/null || py -3 -c 'import sys, yaml, jsonschema; print(sys.version.split()[0], yaml.__version__, jsonschema.__version__)' 2>/dev/null
echo '@@SUITE'
rm -f /tmp/tom_fleet_verify_suite.txt
python3 schemas/test_todo_schema_guard.py > /tmp/tom_fleet_verify_suite.txt 2>&1 || py -3 schemas/test_todo_schema_guard.py > /tmp/tom_fleet_verify_suite.txt 2>&1
tail -1 /tmp/tom_fleet_verify_suite.txt
rm -f /tmp/tom_fleet_verify_suite.txt
cd '$root'
echo '@@SWEEPOUT'
if test -f .claude/skills/_lib/report_todo_corpus_sweep.sh; then bash .claude/skills/_lib/report_todo_corpus_sweep.sh 2>&1; else echo 'todo-corpus sweep: reporter absent from this clone'; fi
echo '@@SWEEPEND'
echo '@@END'
''';

/// The line after the marker `@@<name>` in [payload] (`\r` removed); empty
/// when it is itself a marker or there is none (`_field`).
String fleetVerifyField(String payload, String name) {
  final lines = payload.split('\n');
  final i = lines.indexOf('@@$name');
  if (i < 0) return '';
  final next = i + 1 < lines.length ? lines[i + 1] : lines[i];
  return next.startsWith('@@') ? '' : next.replaceAll('\r', '');
}

/// The lines between the markers `@@<from>` and `@@<to>` (`_block`).
String fleetVerifyBlock(String payload, String from, String to) {
  final out = <String>[];
  var inside = false;
  for (final l in payload.split('\n')) {
    if (l == '@@$to') inside = false;
    if (inside) out.add(l.replaceAll('\r', ''));
    if (l == '@@$from') inside = true;
  }
  return out.join('\n');
}

/// One run over the fleet (see the library comment).
class FleetVerifyRun {
  /// A run from the host [localId].
  FleetVerifyRun({
    required this.wsRoot,
    required this.localId,
    required this.setup,
    required this.walk,
    required this.log,
    required this.out,
  });

  /// The workspace root of this host (its `_ai` holds the CI workflow).
  final String? wsRoot;

  /// The fleet id of this host.
  final String localId;

  /// The parsed `.tom/fleet.yaml`.
  final Map<String, Object?> setup;

  /// The walk.
  final FleetWalk walk;

  /// The log lines.
  final FleetLog log;

  /// stdout.
  final StringSink out;

  int _seen = 0;
  final _unmeasured = <String>[];
  final _red = <String>[];
  final _sweepBad = <String>[];
  final _jsSeen = <String>[];

  void _row(String a, String b, String c, String d, String e, String f) =>
      out.writeln(
        '  ${fleetPadRight(a, 14)} ${fleetPadRight(b, 9)} '
        '${fleetPadRight(c, 9)} ${fleetPadRight(d, 24)} '
        '${fleetPadRight(e, 11)} $f',
      );

  /// The run; answers the exit code (0 or 1).
  Future<int> run() async {
    log.step('fleet verify — versions and guard verdict, per host');
    out.writeln();
    _row(
      'HOST',
      'NETWORK',
      'HEAD',
      'PY / PYYAML / JSONSCHEMA',
      'SUITE',
      'SWEEP',
    );
    for (final h in fleetHostsOf(setup)) {
      if (h.id.isEmpty) continue;
      _seen++;
      await _host(h);
    }
    out.writeln();
    _matrix();
    return _verdict();
  }

  Future<void> _host(FleetHost h) async {
    final net = (await walk.network(h)).name;
    if (net == 'offline') {
      _row(
        h.id,
        'offline',
        '-',
        '-',
        'NOT MEASURED',
        'NOT MEASURED (unreachable)',
      );
      _unmeasured.add('${h.id} (unreachable)');
      return;
    }
    final payload = await walk.run(h, fleetVerifyPayload(h.root));
    if (payload.isEmpty || payload.contains('@@NOREPO')) {
      _row(h.id, net, '?', '-', 'NOT MEASURED', 'NOT MEASURED (no _ai clone)');
      _unmeasured.add('${h.id} (no _ai clone)');
      return;
    }
    final head = fleetVerifyField(payload, 'HEAD');
    var vers = fleetVerifyField(payload, 'PY');
    var suite = fleetVerifyField(payload, 'SUITE');
    if (vers.isEmpty) vers = 'NOT MEASURED (no interpreter with the deps)';
    switch (fleetSuiteVerdict(suite).verdict) {
      case 'green':
        break;
      case 'red':
        _red.add('${h.id}: $suite');
      default:
        _unmeasured.add('${h.id} (suite gave no verdict)');
        suite = 'NOT MEASURED (${suite.isEmpty ? 'no output' : suite})';
    }
    // The third field of the versions (as awk splits it): the jsonschema
    // version, for the CI-coverage check.
    final words = vers.trim().split(RegExp(r'\s+'));
    if (words.length > 2 && words[2].isNotEmpty) _jsSeen.add(words[2]);
    final sweep = fleetSweepVerdict(
      fleetVerifyBlock(payload, 'SWEEPOUT', 'SWEEPEND'),
    ).verdict;
    if (sweep == 'defect') {
      _sweepBad.add(h.id);
    } else if (sweep != 'ran') {
      _unmeasured.add('${h.id} (sweep $sweep)');
    }
    _row(
      h.id,
      net,
      head.isEmpty ? '?' : head,
      vers.isEmpty ? '?' : vers,
      suite,
      sweep,
    );
  }

  /// Does CI exercise the jsonschema versions the fleet runs? The matrix is
  /// read from the workflow `_ai/.github/workflows/todo-schema.yml`.
  void _matrix() {
    final wf = '${wsRoot ?? ''}/_ai/.github/workflows/todo-schema.yml';
    final matrix = fleetMatrixVersions(wf);
    if (matrix == null || matrix.isEmpty) {
      log.warn(
        'could not read the CI matrix from $wf — coverage of the measured '
        'versions is unknown',
      );
      return;
    }
    final gap = fleetMatrixGap(_jsSeen, matrix).toSet().toList()..sort();
    if (gap.isNotEmpty) {
      log.warn(
        'CI does not exercise jsonschema ${gap.join(' ')} — the fleet runs '
        'it and the matrix does not pin it',
      );
      log.warn(
        '  add it to guard-matrix in todo-schema.yml, or the message contract '
        'goes unchecked for that host',
      );
    } else {
      log.info('  CI matrix covers every jsonschema version measured above');
    }
  }

  int _verdict() {
    final expected = fleetExpectedHosts(setup);
    if (!fleetCoverageOk(_seen, expected)) {
      log.error(
        'walked $_seen of $expected registry hosts — the sweep is incomplete '
        'and its verdict means nothing',
      );
      return 1;
    }
    final measured = _seen - _unmeasured.length;
    final uCsv = _unmeasured.join(',');
    final summary = fleetVerifySummary(
      measured,
      expected,
      uCsv,
      _red.join(','),
    );
    var ok = summary.ok;
    if (_sweepBad.isNotEmpty) {
      log.error('corpus defect reported by: ${_sweepBad.join(',')}');
      log.error('  Detail:  python3 _ai/schemas/validate_todo_corpus.py -v');
      ok = false;
    }
    if (ok) {
      log.step(summary.line);
      return 0;
    }
    log.error(summary.line);
    if (uCsv.isNotEmpty) {
      log.error(
        '  Those hosts were not checked. This run does not speak for them.',
      );
    }
    return 1;
  }
}
