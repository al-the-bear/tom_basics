/// The fleet fixture `test_merge_driver_preflight.sh`, ported (al_the_bear
/// 05a_wst1a2c): the fleet merge-driver preflight's verdicts.
/// `_fr_driver_verdict <layer> <rc> [<output>]` (fleet_run_lib.sh) turns one
/// host's run of `_lib/check_merge_drivers.sh` into a verdict - pure: no
/// ssh, no git.
///
/// Test IDs: BK-FXF-1..4.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

/// Each `[layer, rc, output]` with the verdict `_fr_driver_verdict` gives it.
Future<List<String>> _verdicts(List<List<String>> cases) async {
  final script = StringBuffer();
  for (var i = 0; i < cases.length; i++) {
    final c = cases[i].map((a) => "'${a.replaceAll("'", r"'\''")}'").join(' ');
    script.writeln('emit v$i "\$(_fr_driver_verdict $c)"');
  }
  final probe = await probeSkillLib('$script');
  return [for (var i = 0; i < cases.length; i++) probe['v$i']];
}

const _noFile =
    'bash: .claude/skills/_lib/check_merge_drivers.sh: No such file or '
    'directory';

void main() {
  test(
    'BK-FXF-1: rc 0 is ok, on every layer [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _verdicts([
        ['code', '0'],
        ['ai', '0'],
        ['all', '0'],
      ]),
      ['ok', 'ok', 'ok'],
    ),
  );

  test(
    'BK-FXF-2: rc 1 with probe output is failed (the pass must not start) '
    '[2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _verdicts([
        ['ai', '1', 'FAIL ai-yaml-smart     the merge lost theirsentry'],
        ['code', '1', 'FAIL generated-newer-wins could not be registered'],
      ]),
      ['failed', 'failed'],
    ),
  );

  test(
    'BK-FXF-3: a checkout without check_merge_drivers.sh (rc 127) is '
    'unmeasured on a code pass, unmeasured-block on a pass that merges _ai '
    '[2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _verdicts([
        ['code', '127'],
        ['ai', '127'],
        ['all', '127'],
      ]),
      ['unmeasured', 'unmeasured-block', 'unmeasured-block'],
    ),
  );

  test(
    'BK-FXF-4: rc 1 with bash\'s "No such file" (PowerShell turns 127 '
    'into 1 on win1) reads the same as 127 [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _verdicts([
        ['code', '1', _noFile],
        ['ai', '1', _noFile],
      ]),
      ['unmeasured', 'unmeasured-block'],
    ),
  );
}
