/// The fleet fixture `test_fleet_verify.sh`, ported (al_the_bear
/// 05a_wst1a2c): `tom_fleet_verify` on the property it exists for - a host
/// it could not measure is a result, carried into the verdict, never a host
/// quietly removed from the denominator (win1 was off during two sweeps that
/// reported "byte-identical on every REACHABLE host"). The pieces of
/// fleet_verify_lib.sh, pure: no ssh, no fleet.
///
/// Test IDs: BK-FXF-20..33.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

Future<SkillProbe> _verify(String script) =>
    probeSkillLib(script, lib: 'fleet_verify_lib.sh');

Future<String> _sweepOf(String text) async {
  final probe = await probeSkillLib(
    'emit v "\$(tom_fv_sweep_verdict "\$FX_TEXT")"',
    lib: 'fleet_verify_lib.sh',
    extra: {'FX_TEXT': text},
  );
  return probe['v'];
}

void main() {
  test(
    'BK-FXF-20: names-the-gap, no-false-green - an unmeasured host is named '
    'in the summary line, the verdict is non-zero, and 3/4 never renders as '
    'VERIFIED [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _verify(
        'emitrc line tom_fv_summary 3 4 "linux2 (unreachable)" ""',
      );
      expect(p.rc('line'), isNot(0));
      expect(p['line'], allOf(contains('linux2'), contains('NOT MEASURED')));
      expect(p['line'], isNot(contains('VERIFIED')));
    },
  );

  test(
    'BK-FXF-21: clean-run - every host measured and green: VERIFIED, 4/4, '
    '0 [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _verify('emitrc line tom_fv_summary 4 4 "" ""');
      expect(p.rc('line'), 0);
      expect(p['line'], startsWith('VERIFIED'));
      expect(p['line'], contains('4/4'));
    },
  );

  test(
    'BK-FXF-22: suite-verdicts - N/N passed is green, N/M red, anything '
    'else unmeasured [2027-01-02]',
    skip: fleetSkip,
    () async {
      const probes = {
        '59/59 passed': 'green',
        '58/59 passed': 'red',
        '0/0 passed': 'unmeasured',
        '': 'unmeasured',
        '   ': 'unmeasured',
        'FAIL something': 'unmeasured',
        'all good': 'unmeasured',
        '8/8 passed': 'green',
      };
      final texts = probes.keys.toList();
      final script = StringBuffer();
      for (var i = 0; i < texts.length; i++) {
        script.writeln('emit v$i "\$(tom_fv_suite_verdict "\$FX_T$i")"');
      }
      final p = await probeSkillLib(
        '$script',
        lib: 'fleet_verify_lib.sh',
        extra: {for (var i = 0; i < texts.length; i++) 'FX_T$i': texts[i]},
      );
      for (var i = 0; i < texts.length; i++) {
        expect(p['v$i'], probes[texts[i]], reason: "'${texts[i]}'");
      }
    },
  );

  test(
    'BK-FXF-23: empty-is-not-red - no output is unmeasured (2), a red suite '
    'is 1 [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _verify(
        'emitrc e tom_fv_suite_verdict ""; emitrc r tom_fv_suite_verdict '
        '"58/59 passed"',
      );
      expect(p.rc('e'), 2);
      expect(p.rc('r'), 1);
    },
  );

  test(
    'BK-FXF-24: red-and-gap - both kinds of finding survive into one line '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _verify(
        'emitrc line tom_fv_summary 2 4 "linux2 (unreachable)" '
        '"linux1: 58/59 passed"',
      );
      expect(p.rc('line'), isNot(0));
      expect(p['line'], allOf(contains('linux2'), contains('linux1')));
    },
  );

  group('the CI matrix', () {
    late String workflow;
    setUp(() {
      if (fleetSkip != null) return;
      final dir = FleetScratch.create('fleet_verify_wf');
      workflow = p.join(dir.path, 'todo-schema.yml');
      File(workflow).writeAsStringSync('''
jobs:
  guard-matrix:
    strategy:
      matrix:
        jsonschema: ['4.10.3', '4.25.1', 'latest']
''');
    });

    test(
      'BK-FXF-25: matrix-read - the matrix is read from the workflow, and '
      'latest is not a pinned version [2027-01-02]',
      skip: fleetSkip,
      () async {
        final p = await _verify(
          'emit pins "\$(tom_fv_matrix_versions "$workflow")"',
        );
        expect(
          p['pins'].split(RegExp(r'\s+')).where((s) => s.isNotEmpty).join(' '),
          '4.10.3 4.25.1',
        );
      },
    );

    test(
      'BK-FXF-26: matrix-gap - a jsonschema version the fleet runs and the '
      'matrix does not pin is named [2027-01-02]',
      skip: fleetSkip,
      () async {
        final p = await _verify('''
pins="\$(tom_fv_matrix_versions "$workflow")"
emit covered "\$(tom_fv_matrix_gap "\$(printf '4.10.3\\n4.25.1\\n')" "\$pins")"
emit gap "\$(tom_fv_matrix_gap "\$(printf '4.10.3\\n4.99.0\\n')" "\$pins" | tr -d '\\n')"
''');
        expect(p['covered'].trim(), isEmpty);
        expect(p['gap'], '4.99.0');
      },
    );
  });

  // ---- the sweep's three skips, told apart and from a real run
  test(
    'BK-FXF-27: a stale clone (no validator) reads as a skip, not a sweep '
    '[2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _sweepOf(
        '[warn]   todo-corpus sweep: /x/schemas/validate_todo_corpus.py is '
        'missing — clone predates it; skipping.',
      ),
      'skip:no-validator',
    ),
  );

  test(
    'BK-FXF-28: an unprovisioned interpreter reads as a skip [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _sweepOf(
        '[warn]   todo-corpus sweep: python is missing pyyaml/jsonschema — '
        'skipping.',
      ),
      'skip:no-deps',
    ),
  );

  test(
    'BK-FXF-29: an unrecognised root reads as a skip [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _sweepOf(
        "[warn]   todo-corpus sweep: '/x/y' is not a workspace root — "
        'skipping.',
      ),
      'skip:bad-root',
    ),
  );

  test(
    'BK-FXF-30: a real sweep reads as ran [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _sweepOf(
        '[info]   todo-corpus sweep: validating the *.todo.yaml corpus under '
        '/ws\ncorpus: 77 files   failing: 0   errors: 0',
      ),
      'ran',
    ),
  );

  test(
    'BK-FXF-31: no output is unmeasured, not ran [2027-01-02]',
    skip: fleetSkip,
    () async => expect(await _sweepOf(''), 'unmeasured'),
  );

  test(
    'BK-FXF-32: sweep-defect - a defect wins over the "validating" line '
    'the same run printed [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _sweepOf(
        '[info]   todo-corpus sweep: validating the *.todo.yaml corpus under '
        '/ws\ncorpus: 77 files   failing: 2   errors: 0\n[warn]   todo-corpus '
        'sweep: the corpus above does not validate.',
      ),
      'defect',
    ),
  );

  test(
    'BK-FXF-33: a reporter that fails (the real sweep line of '
    'tom_fleet_verify.sh, against a stand-in reporter exiting 1) is a '
    'defect, a missing one skip:no-reporter [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _verify(r'''
SWEEP_LINE="$(grep -F 'report_todo_corpus_sweep.sh 2>&1' "$0/../tom_fleet_verify/tom_fleet_verify.sh" | head -1)"
emit line "$SWEEP_LINE"
STAND="$FX_SCRATCH/stand"
mkdir -p "$STAND/.claude/skills/_lib"
cat > "$STAND/.claude/skills/_lib/report_todo_corpus_sweep.sh" <<'REPORTER'
echo "[info]   todo-corpus sweep: validating the *.todo.yaml corpus under /ws"
echo "[warn]   todo-corpus sweep: the corpus above does not validate."
exit 1
REPORTER
failing="$(cd "$STAND" && bash -c "$SWEEP_LINE" 2>&1)"
rm -f "$STAND/.claude/skills/_lib/report_todo_corpus_sweep.sh"
missing="$(cd "$STAND" && bash -c "$SWEEP_LINE" 2>&1)"
emit failing "$(tom_fv_sweep_verdict "$failing")"
emit missing "$(tom_fv_sweep_verdict "$missing")"
''');
      expect(p['line'], isNotEmpty, reason: 'no sweep line in the skill');
      expect(p['failing'], 'defect');
      expect(p['missing'], 'skip:no-reporter');
    },
  );
}
