/// The decisions behind `buildkit :skill-fleet-verify`: the port of
/// `.claude/skills/_lib/fleet_verify_lib.sh` (build_tom 04_wst2). Pure: the
/// walk needs a fleet, the verdict does not.
///
/// [fleetSweepVerdict] is also what the fleet run reads a todo-corpus sweep
/// with (`tom_fv_sweep_verdict`, sourced by fleet_run_lib.sh).
library;

import 'dart:io';

/// What a suite's last line, or a sweep's output, says.
typedef FleetVerdict = ({String verdict, int code});

/// A suite's last line `N/M passed` read as `green` (code 0), `red` (1) or
/// `unmeasured` (2) (`tom_fv_suite_verdict`). Empty, any other shape, and
/// `0/0 passed` (vacuous) are unmeasured: silence is not failure.
FleetVerdict fleetSuiteVerdict(String line) {
  const unmeasured = (verdict: 'unmeasured', code: 2);
  if (line.replaceAll(' ', '').isEmpty) return unmeasured;
  final slash = line.indexOf('/');
  if (slash < 0 || !line.substring(slash + 1).contains(' passed')) {
    return unmeasured;
  }
  // n: what stands between the last space before the first `/` and it;
  // m: what follows the first `/` up to the next space.
  var n = line.substring(0, slash);
  n = n.substring(n.lastIndexOf(' ') + 1);
  var m = line.substring(slash + 1);
  final sp = m.indexOf(' ');
  if (sp >= 0) m = m.substring(0, sp);
  final digitStart = RegExp(r'^[0-9]');
  if (n.isEmpty ||
      m.isEmpty ||
      !digitStart.hasMatch(n) ||
      !digitStart.hasMatch(m)) {
    return unmeasured;
  }
  final ni = _arith(n);
  final mi = _arith(m);
  if (mi == 0) return unmeasured;
  if (ni == mi) return (verdict: 'green', code: 0);
  return (verdict: 'red', code: 1);
}

/// Bash arithmetic on a value that starts with a digit: its leading digits
/// (a value like `8x` is an error to bash; here it reads as 8).
int _arith(String s) =>
    int.tryParse(RegExp(r'^[0-9]+').firstMatch(s)?.group(0) ?? '') ?? 0;

/// What a todo-corpus sweep's output says (`tom_fv_sweep_verdict`): `ran`
/// (code 0), `defect` (1), `skip:<reason>` (2: no-reporter, no-library,
/// no-ai-clone, no-validator, no-deps, bad-root) or `unmeasured` (2).
///
/// Read from the output, never from the exit code: `tom_check_todo_corpus`
/// returns 0 for a clean sweep and for two skips. A defect run also prints
/// the `validating` line, so the defect is tested first.
FleetVerdict fleetSweepVerdict(String out) {
  if (out.trim().isEmpty) return (verdict: 'unmeasured', code: 2);
  const skips = [
    ('reporter absent from this clone', 'no-reporter'),
    ('no tom_lib.sh under', 'no-library'),
    ('no _ai clone on this host', 'no-ai-clone'),
    ('clone predates it; skipping', 'no-validator'),
    ('missing pyyaml/jsonschema', 'no-deps'),
    ('is not a workspace root', 'bad-root'),
  ];
  for (final (text, reason) in skips) {
    if (out.contains(text)) return (verdict: 'skip:$reason', code: 2);
  }
  if (out.contains('does not validate')) return (verdict: 'defect', code: 1);
  if (out.contains('validating the *.todo.yaml corpus')) {
    return (verdict: 'ran', code: 0);
  }
  return (verdict: 'unmeasured', code: 2);
}

/// The summary line of a verify run, and whether it is VERIFIED
/// (`tom_fv_summary`): every unmeasured host is NAMED on the line that
/// gives the verdict, and `3/4` never renders as done.
({String line, bool ok}) fleetVerifySummary(
  int measured,
  int expected,
  String unmeasured,
  String red,
) {
  if (unmeasured.isEmpty && red.isEmpty) {
    return (
      line: 'VERIFIED — $measured/$expected hosts measured, all suites green',
      ok: true,
    );
  }
  var out = '$measured/$expected hosts measured';
  if (unmeasured.isNotEmpty) out = '$out; NOT MEASURED: $unmeasured';
  if (red.isNotEmpty) out = '$out; SUITE RED: $red';
  return (line: out, ok: false);
}

/// The jsonschema versions the CI matrix of the workflow [path] pins, one
/// per entry, `latest` left out; null when the file cannot be read
/// (`tom_fv_matrix_versions`).
List<String>? fleetMatrixVersions(String path) {
  final file = File(path);
  final String text;
  try {
    text = file.readAsStringSync();
  } on FileSystemException {
    return null;
  }
  final re = RegExp(r'^ *jsonschema: *\[(.*)\].*$');
  final out = <String>[];
  for (final line in text.split('\n')) {
    final m = re.firstMatch(line);
    if (m == null) continue;
    for (final v in m.group(1)!.split(',')) {
      final clean = v.replaceAll(RegExp('[ \'"]'), '');
      if (clean.isNotEmpty && clean != 'latest') out.add(clean);
    }
  }
  return out;
}

/// The versions of [measured] that [matrix] does not pin, in order
/// (`tom_fv_matrix_gap`).
List<String> fleetMatrixGap(List<String> measured, List<String> matrix) => [
  for (final v in measured)
    if (v.isNotEmpty && !matrix.contains(v)) v,
];
