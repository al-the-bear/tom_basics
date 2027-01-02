/// The fleet fixture `test_pull_code_remote_tips.sh`, ported (al_the_bear
/// 05a_wst1a2e): tom_pull_code pulls each repository on its own (workspace
/// layout part-fleet-skills, 10b_wslayout-1). A remote history - even one
/// with a merge whose linearisation would conflict - is taken in without a
/// rebase and without a false conflict, and a real conflict is reported for
/// that one repository only, with nothing lost (todo pullrebase1).
///
/// Each case on a fresh two-host [FixtureFleet], the real skill on host1,
/// `--dirty=hold` (these cases hold local commits on purpose; the ask before
/// a pull is the pull-reconcile-rules test's). A case's steps run in bash as
/// the shell file wrote them; the assertions are here.
///
/// Test IDs: BK-FXP-1..5.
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
pull() { (cd "$H1" && TOM_WS_ROOT="$H1" bash "$FX_SKILLS/tom_pull_code/tom_pull_code.sh" --dirty=hold "$@") > "$FX_SCRATCH/out" 2>&1; }
out() { cat "$FX_SCRATCH/out"; }
level() { [ "$(git -C "$1" rev-parse HEAD)" = "$(git -C "$1" rev-parse "origin/$2")" ] && [ "$(git -C "$1" symbolic-ref -q --short HEAD)" = "$2" ] && [ -z "$(git -C "$1" status --porcelain)" ]; }
yes_no() { "$@" && echo yes || echo no; }
''';

void main() {
  final skip = skipWithout('buildkit');

  /// A fresh fleet and the case's [script] on it.
  Future<SkillProbe> run(String script) async {
    final scratch = FleetScratch.create('pull_code');
    final git = HermeticGit.create(scratch);
    final fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
    );
    return probeFleet(fleet, git, '$_helpers\n$script');
  }

  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXP-1: tips - host2 pushes a history with a merge that keeps a '
    'deletion against a modification (linearised it conflicts); host1 pulls '
    'twice: both exit 0, lib on main == origin/main, attached, clean, the '
    'merge commit as is, nothing in progress, no conflict reported '
    '[2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
L2="$H2/libs/lib"
cf "$L2" f.txt "base" "f base" && git -C "$L2" push -q origin HEAD:main
git -C "$H1/libs/lib" pull -q --ff-only origin main
git -C "$L2" checkout -q -b side && cf "$L2" f.txt "modified" "modify f"
git -C "$L2" checkout -q main && git -C "$L2" rm -q f.txt && git -C "$L2" commit -q -m "delete f"
git -C "$L2" merge -q -s ours --no-edit side >/dev/null && git -C "$L2" push -q origin HEAD:main
pull; emit rc1 $?; pull; emit rc2 $?
emit out "$(out)"
emit level "$(yes_no level "$H1/libs/lib" main)"
emit head "$(git -C "$H1/libs/lib" rev-parse HEAD)"
emit origin "$(git -C "$FIXTURE_REMOTES/lib.git" rev-parse main)"
{ [ -e "$H1/libs/lib/.git/MERGE_HEAD" ] || [ -d "$H1/libs/lib/.git/rebase-merge" ]; } && emit inprog yes || emit inprog no
''');
      expect('${r['rc1']}${r['rc2']}', '00', reason: r['out']);
      expect(r['level'], 'yes');
      expect(r['head'], r['origin'], reason: 'no linearising rebase');
      expect(r['inprog'], 'no');
      expect(r['out'].toLowerCase(), isNot(contains('conflict')));
    },
  );

  test(
    'BK-FXP-2: conflict - an unpushed lib commit conflicting with origin: '
    'exit non-zero, only libs/lib named FAILED, no merge in progress, the '
    'local commit still there; code/app still pulled [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
cf "$H2/libs/lib" g.txt "remote" "remote g" && git -C "$H2/libs/lib" push -q origin HEAD:main
cf "$H2/code/app" a.txt "remote app" "remote app" && git -C "$H2/code/app" push -q origin HEAD:main
cf "$H1/libs/lib" g.txt "local" "local g"; emit mine "$(git -C "$H1/libs/lib" rev-parse HEAD)"
pull; emit rc $?
emit out "$(out)"
[ -e "$H1/libs/lib/.git/MERGE_HEAD" ] && emit merging yes || emit merging no
emit head "$(git -C "$H1/libs/lib" rev-parse HEAD)"
emit app "$(git -C "$H1/code/app" rev-parse HEAD)"; emit app_origin "$(git -C "$FIXTURE_REMOTES/app.git" rev-parse main)"
''');
      final out = r['out'];
      expect(r['rc'], isNot('0'), reason: out);
      expect(
        out.split('\n').where((l) => l.contains('FAILED')),
        hasLength(1),
        reason: out,
      );
      expect(out, contains('FAILED libs/lib'));
      expect(r['merging'], 'no');
      expect(r['head'], r['mine']);
      expect(r['app'], r['app_origin']);
    },
  );

  test(
    'BK-FXP-3: merge - diverged without a conflict and nothing uncommitted: '
    'merged, exit 0, not pushed [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
cf "$H2/libs/lib" r.txt "remote" "remote r" && git -C "$H2/libs/lib" push -q origin HEAD:main
cf "$H1/libs/lib" l.txt "local" "local l"
pull; emit rc $?; emit out "$(out)"
emit local "$(git -C "$H1/libs/lib" log --format=%s)"
emit origin "$(git -C "$FIXTURE_REMOTES/lib.git" log --format=%s main)"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['local'].split('\n'), containsAll(['remote r', 'local l']));
      expect(r['origin'].split('\n'), isNot(contains('local l')));
    },
  );

  test(
    'BK-FXP-4: dirty - diverged with an uncommitted tracked change: left, '
    'not merged, the work still uncommitted, exit 1 [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
cf "$H2/libs/lib" r.txt "remote" "remote r" && git -C "$H2/libs/lib" push -q origin HEAD:main
cf "$H1/libs/lib" l.txt "local" "local l"; echo "wip" >> "$H1/libs/lib/l.txt"
pull; emit rc $?; emit out "$(out)"
emit local "$(git -C "$H1/libs/lib" log --format=%s)"
emit l "$(cat "$H1/libs/lib/l.txt")"
''');
      expect(r['rc'], '1', reason: r['out']);
      expect(r['out'], contains('LEFT   libs/lib'));
      expect(r['local'].split('\n'), isNot(contains('remote r')));
      expect(r['l'], contains('wip'));
    },
  );

  test(
    'BK-FXP-5: fork - a fork that diverged from origin: FAILED, not merged, '
    'exit 1 [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
F1="$H1/forks/fork"; F2="$H2/forks/fork"
cf "$F2" p.txt "remote patch" "remote patch" && git -C "$F2" push -q origin "HEAD:$FIXTURE_FORK_BRANCH"
cf "$F1" q.txt "local patch" "local patch"; emit mine "$(git -C "$F1" rev-parse HEAD)"
pull; emit rc $?; emit out "$(out)"
emit head "$(git -C "$F1" rev-parse HEAD)"
''');
      expect(r['rc'], '1', reason: r['out']);
      expect(r['out'], contains('FAILED forks/fork'));
      expect(r['head'], r['mine']);
    },
  );
}
