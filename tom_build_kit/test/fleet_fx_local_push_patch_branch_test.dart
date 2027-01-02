/// The fleet fixture `test_local_push_patch_branch.sh`, ported (al_the_bear
/// 05a_wst1a2e): tom_local_push, tom_push_code and tom_reconcile_code on a
/// fork that lives on its own series branch, not `main` (todo bbhc28;
/// workspace layout part-fleet-skills, 10b_wslayout-2). The fixture's fork
/// (forks/fork) has only `tom/1.0-patches` on its origin; a push of `main`
/// there failed although the forks were level (mac1, 2026-11-09).
///
/// Each case on a fresh one-host [FixtureFleet], the real skills.
///
/// Test IDs: BK-FXP-29..35.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

const _helpers = r'''
H="$H1"; F="$H/forks/fork"; FO="$FIXTURE_REMOTES/fork.git"; LOG="$FX_SCRATCH/run.log"
LP="$FX_SKILLS/tom_local_push/tom_local_push.sh"
PC="$FX_SKILLS/tom_push_code/tom_push_code.sh"
RC="$FX_SKILLS/tom_reconcile_code/tom_reconcile_code.sh"
B=tom/1.0-patches
run() { local s="$1"; shift; ( cd "$H" && TOM_WS_ROOT="$H" bash "$s" "$@" ) > "$LOG" 2>&1; }
tip() { git --git-dir="$FO" rev-parse --verify --quiet "refs/heads/$1"; }
''';

void main() {
  final skip = skipWithout('buildkit');

  Future<SkillProbe> run(String script) async {
    final scratch = FleetScratch.create('local_push');
    final git = HermeticGit.create(scratch);
    final fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
      hosts: 1,
    );
    return probeFleet(fleet, git, '$_helpers\n$script');
  }

  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXP-29: level - level with origin/tom/1.0-patches: exit 0, no push '
    'failure, origin unchanged, no main created [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
emit before "$(tip $B)"
run "$LP" --dirty=hold; emit rc $?; emit log "$(cat "$LOG")"
emit after "$(tip $B)"; emit main "$(tip main)"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['after'], r['before']);
      expect(r['main'], '');
      expect(r['log'], isNot(contains('push failed')));
    },
  );

  test(
    'BK-FXP-30: ahead - an unpushed commit on the patch branch: pushed to '
    'origin/tom/1.0-patches, no main, exit 0 [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
echo local >> "$F/README.md"; git -C "$F" commit -qam "local patch"; emit lh "$(git -C "$F" rev-parse HEAD)"
run "$LP" --dirty=hold; emit rc $?; emit log "$(cat "$LOG")"
emit tip "$(tip $B)"; emit main "$(tip main)"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['tip'], r['lh']);
      expect(r['main'], '');
    },
  );

  test(
    'BK-FXP-31: no_upstream - the fork on a local branch origin does not '
    'have: left there, nothing pushed, named, exit 0 [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
git -C "$F" checkout -q -b scratch; echo s >> "$F/README.md"; git -C "$F" commit -qam "scratch work"
run "$LP" --dirty=hold; emit rc $?; emit log "$(cat "$LOG")"
emit scratch "$(tip scratch)"; emit main "$(tip main)"; emit branch "$(git -C "$F" symbolic-ref --short HEAD)"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['scratch'], '');
      expect(r['main'], '');
      expect(r['branch'], 'scratch');
      expect(r['log'], contains("on branch 'scratch'"));
    },
  );

  test(
    'BK-FXP-32: detached - detached at its branch head plus a new commit: '
    'put back on tom/1.0-patches and pushed there [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
git -C "$F" checkout -q --detach; echo d >> "$F/README.md"; git -C "$F" commit -qam "detached patch"; emit dh "$(git -C "$F" rev-parse HEAD)"
run "$LP" --dirty=hold; emit rc $?; emit log "$(cat "$LOG")"
emit branch "$(git -C "$F" symbolic-ref -q --short HEAD)"; emit tip "$(tip $B)"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['branch'], 'tom/1.0-patches');
      expect(r['tip'], r['dh']);
    },
  );

  test(
    'BK-FXP-33: dirty - uncommitted work: --dirty=ask stops with exit 3 and '
    'the decision document, nothing pushed; --dirty=hold pushes the committed '
    'work and leaves the file; --dirty=commit-all commits and pushes it '
    '[2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
echo c > "$F/committed.txt"; git -C "$F" add committed.txt; git -C "$F" commit -qm committed; emit ch "$(git -C "$F" rev-parse HEAD)"; echo wip > "$F/wip.txt"
run "$LP"; emit ask_rc $?; emit ask "$(cat "$LOG")"; emit ask_tip "$(tip $B)"
run "$LP" --dirty=hold; emit hold_rc $?; emit hold "$(cat "$LOG")"; emit hold_tip "$(tip $B)"
[ -f "$F/wip.txt" ] && emit wip yes || emit wip no
emit wip_status "$(git -C "$F" status --porcelain wip.txt)"
run "$LP" --dirty=commit-all "fixture: commit-all"; emit all_rc $?; emit all "$(cat "$LOG")"
emit all_status "$(git -C "$F" status --porcelain)"
emit log "$(git --git-dir="$FO" log --format=%s "$B")"
''');
      expect(r['ask_rc'], '3', reason: r['ask']);
      expect(r['ask_tip'], isNot(r['ch']));
      expect(r['ask'], contains('TOM_DIRTY_DECISION_DOC='));
      expect(r['hold_rc'], '0', reason: r['hold']);
      expect(r['hold_tip'], r['ch']);
      expect(r['wip'], 'yes');
      expect(r['wip_status'], isNotEmpty);
      expect(r['all_rc'], '0', reason: r['all']);
      expect(r['all_status'], '');
      expect(r['log'].split('\n'), contains('fixture: commit-all'));
    },
  );

  test(
    'BK-FXP-34: push_code - the ahead fork is pushed to its patch branch; an '
    'uncommitted file is named, not staged (exit 1); an uncommitted .env '
    'refuses the run (exit 2) and nothing is pushed [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
echo p >> "$F/README.md"; git -C "$F" commit -qam "patch for push_code"; emit ph "$(git -C "$F" rev-parse HEAD)"
run "$PC"; emit rc1 $?; emit log1 "$(cat "$LOG")"; emit tip1 "$(tip $B)"; emit main "$(tip main)"
echo u > "$H/libs/lib/untracked_work.txt"
run "$PC"; emit rc2 $?; emit log2 "$(cat "$LOG")"; emit staged "$(git -C "$H/libs/lib" diff --cached --name-only)"
echo q >> "$F/README.md"; git -C "$F" commit -qam "second patch"; echo "SECRET=1" > "$H/libs/lib/.env"
run "$PC"; emit rc3 $?; emit log3 "$(cat "$LOG")"; emit tip3 "$(tip $B)"
''');
      expect(r['rc1'], '0', reason: r['log1']);
      expect(r['tip1'], r['ph']);
      expect(r['main'], '');
      expect(r['rc2'], '1', reason: r['log2']);
      expect(r['staged'], '');
      expect(r['log2'], contains('- libs/lib'));
      expect(r['rc3'], '2', reason: r['log3']);
      expect(r['tip3'], r['ph']);
      expect(r['log3'].toLowerCase(), contains('secret'));
    },
  );

  test(
    'BK-FXP-35: reconcile - tom_reconcile_code on the level fork: exit 0, no '
    'push failure; on the ahead fork: the patch commit lands on '
    'origin/tom/1.0-patches, no main [2027-01-02]',
    skip: skip,
    () async {
      final level = await run(r'''
emit before "$(tip $B)"
run "$RC" --dirty=hold; emit rc $?; emit log "$(cat "$LOG")"
emit after "$(tip $B)"; emit main "$(tip main)"
''');
      expect(level['rc'], '0', reason: level['log']);
      expect(level['after'], level['before']);
      expect(level['main'], '');
      expect(level['log'], isNot(contains('push failed')));
      final ahead = await run(r'''
echo r >> "$F/README.md"; git -C "$F" commit -qam "reconcile patch"; emit rh "$(git -C "$F" rev-parse HEAD)"
run "$RC" --dirty=hold; emit rc $?; emit log "$(cat "$LOG")"
emit tip "$(tip $B)"; emit main "$(tip main)"
''');
      expect(ahead['rc'], '0', reason: ahead['log']);
      expect(ahead['tip'], ahead['rh']);
      expect(ahead['main'], '');
    },
  );
}
