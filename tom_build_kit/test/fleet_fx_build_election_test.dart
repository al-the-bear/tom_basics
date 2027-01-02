/// The fleet fixture `test_build_election.sh`, ported (al_the_bear
/// 05a_wst1a2c): tom_create_all_binaries builds each platform once (build_tom
/// build_completion20). From the hosts reachable in a run, the fleet library
/// elects one builder per binaries platform: the real `_fr_elect_builders`
/// on hand-set plan arrays (no network), and `each_fleet_host` on the live
/// registry.
///
/// Test IDs: BK-FXF-14..19.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

/// The registry rows of the case and the plan order: the election's
/// builders (space-separated, in registry order) and its lines.
Future<SkillProbe> _elect(List<String> rows, List<int> order) =>
    probeSkillLib('''
FR_IDS=(); FR_BUILDS=(); FR_PLATFORMS=(); FR_ORDER=()
for row in ${rows.join(' ')}; do
  FR_IDS+=("\${row%%:*}"); row="\${row#*:}"
  FR_BUILDS+=("\${row%%:*}"); FR_PLATFORMS+=("\${row#*:}")
done
FR_ORDER=(${order.join(' ')})
_fr_elect_builders
out=""
for i in "\${!FR_IDS[@]}"; do
  [[ "\${FR_ELECTED[\$i]:-0}" == "1" ]] && out="\$out \${FR_IDS[\$i]}"
done
emit builders "\${out# }"
emit lines "\${#FR_ELECTION[@]}"
emit election "\${FR_ELECTION[*]}"
''');

const _registry = [
  'mac1:true:darwin-arm64',
  'linux2:false:linux-x64',
  'linux1:true:linux-x64',
  'win1:true:win32-x64',
];

void main() {
  test(
    'BK-FXF-14: all - every host online: the preferred builders (mac1, '
    'linux1, win1) build, linux2 (build:false) does not; one election line '
    'per platform [2027-01-02]',
    skip: fleetSkip,
    () async {
      final e = await _elect(_registry, [0, 1, 2, 3]);
      expect(e['builders'], 'mac1 linux1 win1');
      expect(e['lines'], '3', reason: e['election']);
    },
  );

  test(
    'BK-FXF-15: fallback - linux1 offline: linux2 builds Linux, and the '
    'fallback is named [2027-01-02]',
    skip: fleetSkip,
    () async {
      final e = await _elect(_registry, [0, 1, 3]);
      expect(e['builders'], 'mac1 linux2 win1');
      expect(
        e['election'],
        contains('linux-x64: linux2 (its preferred builder is offline)'),
      );
    },
  );

  test(
    'BK-FXF-16: twice - two build:true hosts of one platform: only the first '
    'in registry order builds, whichever host drives [2027-01-02]',
    skip: fleetSkip,
    () async {
      final e = await _elect(
        [
          'mac1:true:darwin-arm64',
          'linux2:true:linux-x64',
          'linux1:true:linux-x64',
        ],
        [2, 0, 1],
      );
      expect(e['builders'], 'mac1 linux2');
    },
  );

  test(
    'BK-FXF-17: none - no reachable host of a platform: nobody builds it '
    'and the election names it NOT BUILT [2027-01-02]',
    skip: fleetSkip,
    () async {
      final e = await _elect(_registry, [0, 1, 2]);
      expect(e['builders'], 'mac1 linux1');
      expect(e['election'], contains('win32-x64: NOT BUILT'));
    },
  );

  test(
    'BK-FXF-18: noplat - a host without platform: never builds '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final e = await _elect(['mac1:true:darwin-arm64', 'odd:true:'], [0, 1]);
      expect(e['builders'], 'mac1');
    },
  );

  test(
    'BK-FXF-19: registry - each_fleet_host on the live registry yields seven '
    'columns, a platform and a boolean build for every host [2027-01-02]',
    skip:
        fleetSkip ??
        (File(p.join(fleetRoot, '.tom', 'fleet.yaml')).existsSync()
            ? null
            : 'no .tom/fleet.yaml at this root (the live registry)'),
    () async {
      final probe = await probeSkillLib(
        'emitrc rows each_fleet_host',
        extra: {'TOM_WS_ROOT': fleetRoot},
        cwd: fleetRoot,
      );
      final rows = probe['rows'].split('\n').where((l) => l.isNotEmpty);
      expect(rows, isNotEmpty, reason: 'no registry rows');
      for (final row in rows) {
        final cols = row.split('\t');
        expect(cols, hasLength(7), reason: row);
        expect(cols[6], isNotEmpty, reason: '${cols[0]}: no platform');
        expect(cols[5], anyOf('true', 'false'), reason: '${cols[0]}: build');
      }
    },
  );
}
