/// The fleet fixture `test_build_watchdog.sh`, ported (al_the_bear
/// 05a_wst1a2c): the wall-clock watchdog around each per-host build (CS-45,
/// F24 / D63) - one hung build fails that host loudly instead of wedging the
/// whole fleet run. It drives the real helper, `_fr_run_with_watchdog` of
/// fleet_run_lib.sh, never an emulation.
///
/// Test IDs: BK-FXF-9..13.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

void main() {
  test(
    'BK-FXF-9: ok - a fast command completes, status 0 passes through '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final probe = await probeSkillLib(
        "_fr_run_with_watchdog 30 fast bash -c 'exit 0'; emit rc \$?",
      );
      expect(probe['rc'], '0');
    },
  );

  test(
    'BK-FXF-10: status - a non-zero status is returned verbatim, not masked '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final probe = await probeSkillLib(
        "_fr_run_with_watchdog 30 fails bash -c 'exit 7'; emit rc \$?",
      );
      expect(probe['rc'], '7');
    },
  );

  test(
    'BK-FXF-11: timeout - a hung command is killed and 124 returned within '
    'budget + grace, and the whole process tree is reaped (a grandchild '
    'sleep never touches its marker) [2027-01-02]',
    skip: fleetSkip,
    () async {
      final probe = await probeSkillLib(r'''
marker="$FX_SCRATCH/finished.marker"
start=$(date +%s)
_fr_run_with_watchdog 2 hung bash -c "sleep 20; touch '$marker'"; emit rc $?
emit elapsed $(( $(date +%s) - start ))
# Give any surviving grandchild the remaining time to (wrongly) touch it.
sleep 3
[ -e "$marker" ] && emit marker yes || emit marker no
''');
      expect(probe['rc'], '124');
      expect(
        int.parse(probe['elapsed']),
        lessThanOrEqualTo(12),
        reason: 'the watchdog did not fire promptly',
      );
      expect(probe['marker'], 'no', reason: 'a grandchild survived the kill');
    },
  );

  test(
    'BK-FXF-12: disabled - a budget <= 0 runs the command unbounded and '
    'returns its status [2027-01-02]',
    skip: fleetSkip,
    () async {
      final probe = await probeSkillLib(
        "_fr_run_with_watchdog 0 unbounded bash -c 'exit 5'; emit rc \$?",
      );
      expect(probe['rc'], '5');
    },
  );

  test(
    'BK-FXF-13: vanished - a host that drops off the network mid-command is '
    'detected in minutes, not at the build budget (ServerAliveInterval x '
    'ServerAliveCountMax <= 300 s) [2027-01-02]',
    skip: fleetSkip,
    () async {
      final probe = await probeSkillLib(r'emit opts " ${TOM_FR_SSH_OPTS[*]} "');
      final opts = probe['opts'];
      final interval = RegExp(r'ServerAliveInterval=(\d+)').firstMatch(opts);
      final count = RegExp(r'ServerAliveCountMax=(\d+)').firstMatch(opts);
      expect(interval, isNotNull, reason: 'no ServerAliveInterval: $opts');
      expect(count, isNotNull, reason: 'no ServerAliveCountMax: $opts');
      expect(
        int.parse(interval!.group(1)!) * int.parse(count!.group(1)!),
        lessThanOrEqualTo(300),
      );
    },
  );
}
