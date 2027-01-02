/// The fleet fixture `test_skill_drift_preflight.sh`, ported (al_the_bear
/// 05a_wst1a2c): the F22 bootstrap-run preflight classifier. Each fleet host
/// runs the skills checked out on it at run start, so when the skills
/// themselves just changed, peers run their stale copy on that first run; the
/// fleet run warns when a host's root-repository HEAD differs from the
/// driver's. `_fr_skill_drift_list <driver_head> <id=head>...` is the pure
/// classifier behind the warning: each drifted host as `id(head)`, one per
/// line, the count as its return; a `?` head (unreachable) is skipped.
///
/// Test IDs: BK-FXF-5..8.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

/// `_fr_skill_drift_list` on [args]: its output and count.
Future<(String, int)> _drift(List<String> args) async {
  final probe = await probeSkillLib(
    'emitrc d _fr_skill_drift_list ${args.map((a) => "'$a'").join(' ')}',
  );
  return (probe['d'], probe.rc('d'));
}

void main() {
  test(
    'BK-FXF-5: aligned - every peer at the driver\'s HEAD: no output, 0 '
    '[2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _drift(['abc123', 'linux2=abc123', 'linux1=abc123']),
      ('', 0),
    ),
  );

  test(
    'BK-FXF-6: drifted - one peer on a stale skill HEAD is named, 1 '
    '[2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _drift(['abc123', 'linux2=def456', 'linux1=abc123']),
      ('linux2(def456)', 1),
    ),
  );

  test(
    'BK-FXF-7: unknown - a "?" (unreachable) peer is skipped, not a false '
    'bootstrap, 0 [2027-01-02]',
    skip: fleetSkip,
    () async =>
        expect(await _drift(['abc123', 'linux2=?', 'linux1=abc123']), ('', 0)),
  );

  test(
    'BK-FXF-8: multi - two peers differ: both named in order, 2 '
    '[2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await _drift(['abc123', 'linux2=def456', 'win1=xyz789']),
      ('linux2(def456)\nwin1(xyz789)', 2),
    ),
  );
}
