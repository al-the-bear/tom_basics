/// The fleet fixture `test_moved_entry_moved.sh`, ported (al_the_bear
/// 05a_wst1a2e): when repos.yaml moves an entry or changes its url, every
/// other host follows without cloning again (tom_pull_code; workspace layout
/// part-manifest § when a repository moves, 10b_wslayout-1). Each case on a
/// fresh two-host [FixtureFleet], the real skill on host1 (`--dirty=hold`:
/// the moved clone carries an unpushed commit on purpose).
///
/// Test IDs: BK-FXP-8..11.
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
PULL="$FX_SKILLS/tom_pull_code/tom_pull_code.sh"
pull() { (cd "$H1" && TOM_WS_ROOT="$H1" bash "$PULL" --dirty=hold) > "$FX_SCRATCH/out" 2>&1; }
edit_yaml() { # edit_yaml <host> <python expression on t> <message> -> committed and pushed
  python3 - "$1/repos.yaml" "$2" <<'PY'
import sys
p, expr = sys.argv[1:]
t = open(p).read(); t = eval(expr); open(p, "w").write(t)
PY
  git -C "$1" commit -qam "$3" && git -C "$1" push -q origin HEAD:main; }
''';

void main() {
  final skip = skipWithout('buildkit');

  Future<SkillProbe> run(String script) async {
    final scratch = FleetScratch.create('moved_entry');
    final git = HermeticGit.create(scratch);
    final fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
    );
    return probeFleet(fleet, git, '$_helpers\n$script');
  }

  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXP-8: moved - host2 moves libs/lib to shelf/lib and pushes the '
    'root; host1\'s pull moves its clone there with its unpushed commit and '
    'untracked file (moved, not cloned again), libs/lib gone, reported, '
    'exit 0 [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
printf 'local\n' > "$H1/libs/lib/mine.txt"; git -C "$H1/libs/lib" add mine.txt; git -C "$H1/libs/lib" commit -qm "unpushed on host1"
emit mine "$(git -C "$H1/libs/lib" rev-parse HEAD)"; echo scratch > "$H1/libs/lib/untracked.txt"
mkdir -p "$H2/shelf" && mv "$H2/libs/lib" "$H2/shelf/lib" && printf '/shelf/\n' >> "$H2/.gitignore" && git -C "$H2" add .gitignore
edit_yaml "$H2" 't.replace("path: libs/lib,", "path: shelf/lib,")' "repos.yaml: libs/lib -> shelf/lib"
pull; emit rc $?; emit out "$(cat "$FX_SCRATCH/out")"
emit head "$(git -C "$H1/shelf/lib" rev-parse HEAD 2>/dev/null)"
[ -f "$H1/shelf/lib/untracked.txt" ] && emit untracked yes || emit untracked no
[ -e "$H1/libs/lib/.git" ] && emit old yes || emit old no
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['head'], r['mine']);
      expect(r['untracked'], 'yes');
      expect(r['old'], 'no');
      expect(r['out'], contains('moved in repos.yaml'));
    },
  );

  test(
    'BK-FXP-9: url - host2 changes code/app\'s url to a new origin: host1\'s '
    'origin is re-pointed, a commit pushed to the new origin arrives, '
    'reported [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
git clone -q --bare "$FIXTURE_REMOTES/app.git" "$FIXTURE_REMOTES/app2.git"
edit_yaml "$H2" "t.replace('${FIXTURE_URLBASE}app.git', '${FIXTURE_URLBASE}app2.git')" "repos.yaml: code/app moved to app2"
s="$FX_SCRATCH/app2_other"; git clone -q "$FIXTURE_REMOTES/app2.git" "$s"; echo new > "$s/new.txt"; git -C "$s" add -A; git -C "$s" commit -qm "on app2"; git -C "$s" push -q origin HEAD:main
pull; emit rc $?; emit out "$(cat "$FX_SCRATCH/out")"
emit url "$(git -C "$H1/code/app" config remote.origin.url)"
emit want "$(fixture_url "$FIXTURE_REMOTES/app2.git")"
emit log "$(git -C "$H1/code/app" log --format=%s)"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['url'], r['want']);
      expect(r['log'].split('\n'), contains('on app2'));
      expect(r['out'], contains('origin re-pointed'));
    },
  );

  test(
    'BK-FXP-10: twice - two clones of the same url outside any entry are not '
    'moved (ambiguous): reported, exit 1, both left in place, nothing cloned '
    '[2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
edit_yaml "$H2" 't.replace("path: libs/lib,", "path: shelf/lib,")' "repos.yaml: libs/lib -> shelf/lib"
cp -R "$H1/libs/lib" "$H1/libs/lib_copy"
pull; emit rc $?; emit out "$(cat "$FX_SCRATCH/out")"
{ [ -e "$H1/libs/lib/.git" ] && [ -e "$H1/libs/lib_copy/.git" ] && [ ! -e "$H1/shelf/lib/.git" ]; } && emit left yes || emit left no
''');
      expect(r['rc'], '1', reason: r['out']);
      expect(r['out'], contains('two unknown clones'));
      expect(r['left'], 'yes');
    },
  );

  test(
    'BK-FXP-11: test_tree - in a test tree (a root in a _wsnew folder) an '
    'origin that differs from repos.yaml (a test mirror) is never '
    're-pointed, and it says so [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
mv "$FIXTURE_HOSTS" "${FIXTURE_HOSTS}_wsnew"; TT="${FIXTURE_HOSTS}_wsnew/host1"
cp "$GIT_CONFIG_GLOBAL" "${FIXTURE_HOSTS}_wsnew/gitconfig"
git clone -q --bare "$FIXTURE_REMOTES/app.git" "$FIXTURE_REMOTES/app_mirror.git"
git -C "$TT/code/app" remote set-url origin "${FIXTURE_URLBASE}app_mirror.git"
(cd "$TT" && GIT_CONFIG_GLOBAL="${FIXTURE_HOSTS}_wsnew/gitconfig" TOM_WS_ROOT="$TT" bash "$PULL" --dirty=hold) > "$FX_SCRATCH/out" 2>&1; emit rc $?
emit out "$(cat "$FX_SCRATCH/out")"
emit url "$(git -C "$TT/code/app" config remote.origin.url)"
emit want "$(fixture_url "$FIXTURE_REMOTES/app_mirror.git")"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['url'], r['want']);
      expect(r['out'], contains("a test tree's origin, left as it is"));
      expect(r['out'], isNot(contains('origin re-pointed')));
    },
  );
}
