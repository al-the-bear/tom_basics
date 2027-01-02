/// The fleet fixture `test_pull_code_replaced_history.sh`, ported (al_the_bear
/// 05a_wst1a2e): tom_pull_code refuses a repository whose origin history was
/// replaced, instead of merging or rebasing the old history onto it (todo
/// uamhist1, 10b_wslayout-1). One pull on a one-host [FixtureFleet]: libs/lib's
/// origin replaced by an unrelated history, code/app with an ordinary new
/// commit on origin.
///
/// Test IDs: BK-FXP-6..7.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

void main() {
  final skip = skipWithout('buildkit');
  late SkillProbe r;

  setUpAll(() async {
    if (skip != null) return;
    final scratch = FleetScratch.create('replaced_history');
    final git = HermeticGit.create(scratch);
    final fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
      hosts: 1,
    );
    r = await probeFleet(fleet, git, r'''
H="$H1"
emit old_head "$(git -C "$H/libs/lib" rev-parse HEAD)"
fresh="$FX_SCRATCH/fresh"; git init -q -b main "$fresh"
printf 'one\ntwo\nthree\n' > "$fresh/f.txt"; git -C "$fresh" add -A; git -C "$fresh" commit -qm "new root"
git -C "$fresh" push -q --force "$FIXTURE_REMOTES/lib.git" main
emit new_head "$(git --git-dir="$FIXTURE_REMOTES/lib.git" rev-parse main)"
s="$FX_SCRATCH/app_other"; git clone -q "$FIXTURE_REMOTES/app.git" "$s"; echo three >> "$s/three.txt"
git -C "$s" add -A; git -C "$s" commit -qm "app three"; git -C "$s" push -q origin HEAD:main
emit app_tip "$(git --git-dir="$FIXTURE_REMOTES/app.git" rev-parse main)"
( cd "$H" && TOM_WS_ROOT="$H" bash "$FX_SKILLS/tom_pull_code/tom_pull_code.sh" ) > "$FX_SCRATCH/log" 2>&1; emit rc $?
emit log "$(cat "$FX_SCRATCH/log")"
emit head "$(git -C "$H/libs/lib" rev-parse HEAD)"
emit origin "$(git --git-dir="$FIXTURE_REMOTES/lib.git" rev-parse main)"
emit count "$(git --git-dir="$FIXTURE_REMOTES/lib.git" rev-list --count main)"
emit app "$(git -C "$H/code/app" rev-parse HEAD)"
''');
  });
  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXP-6: refused - origin of libs/lib replaced by an unrelated history: '
    'exit 1, libs/lib named with re-clone, its HEAD unchanged, origin keeps '
    'only the new history [2027-01-02]',
    skip: skip,
    () {
      expect(r['rc'], isNot('0'), reason: r['log']);
      expect(r['head'], r['old_head']);
      expect(r['log'], contains('libs/lib'));
      expect(r['log'].toLowerCase(), contains('re-clone'));
      expect(r['origin'], r['new_head']);
      expect(r['count'], '1');
    },
  );

  test(
    'BK-FXP-7: others - code/app, with an ordinary new commit on origin, is '
    'still pulled [2027-01-02]',
    skip: skip,
    () => expect(r['app'], r['app_tip']),
  );
}
