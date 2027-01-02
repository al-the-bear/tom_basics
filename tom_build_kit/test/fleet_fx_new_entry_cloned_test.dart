/// The fleet fixture `test_new_entry_cloned.sh`, ported (al_the_bear
/// 05a_wst1a2e): a repository added to repos.yaml reaches every host, and a
/// new machine gets the whole tree (tom_pull_code, tom_clone; workspace
/// layout part-fleet-skills / part-manifest, 10b_wslayout-1).
///
/// Each case on a fresh two-host [FixtureFleet] (clone, clone_only and
/// clone_refuse share one, as in the shell file), the real skills. The
/// `_ai` merge-driver check of tom_clone needs the built drivers: the real
/// tree's bundle is committed into the fixture's tom_binaries when there is
/// one. A case's steps run in bash as the shell file wrote them; the
/// assertions are here.
///
/// Test IDs: BK-FXP-20..28.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 10))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fixture_paths.dart';
import 'helpers/fleet_fixture.dart';

const _helpers = r'''
PULL="$FX_SKILLS/tom_pull_code/tom_pull_code.sh"
CLONE="$FX_SKILLS/tom_clone/tom_clone.sh"
OUT="$FX_SCRATCH/out"
BUNDLE="$FX_REAL_BIN/merge_drivers/ai_merge_drivers.cjs"
# A real root carries its setup (.tom/fleet.yaml, committed); the fixture's is
# ignored, so a clone case commits host1's into the root first.
track_setup() { git -C "$H1" add -f .tom/fleet.yaml && git -C "$H1" commit -qm "the fleet setup" && git -C "$H1" push -q origin HEAD:main; }
bare() { # bare <name> -> a new origin with one commit on main
  local s="$FX_SCRATCH/seed_$1"; git init -q -b main "$s"; echo "$1" > "$s/README.md"; git -C "$s" add -A; git -C "$s" commit -qm "seed $1"
  git clone -q --bare "$s" "$FIXTURE_REMOTES/$1.git"; }
add_entry() { # add_entry <host> <path> <name> [kind] -> entry + ignore line, root pushed
  python3 - "$1/repos.yaml" "$2" "${FIXTURE_URLBASE}$3.git" "${4:-code}" <<'PY'
import sys
p, path, url, kind = sys.argv[1:]
t = open(p).read()
t = t.replace("\nlinks:", "\n  - {path: %s, url: \"%s\", kind: %s, branch: main}\nlinks:" % (path, url, kind), 1)
open(p, "w").write(t)
PY
  printf '/%s/\n' "${2%%/*}" >> "$1/.gitignore"
  git -C "$1" add repos.yaml .gitignore && git -C "$1" commit -qm "repos.yaml: $2" && git -C "$1" push -q origin HEAD:main; }
bin_add() { # bin_add <src> <path in bin.git> -> committed and pushed to the fixture's tom_binaries
  local s="$FX_SCRATCH/bin_clone"; [ -d "$s" ] || git clone -q "$FIXTURE_REMOTES/bin.git" "$s"
  mkdir -p "$s/$(dirname "$2")" && cp "$1" "$s/$2" && git -C "$s" add -f -- "$2" && git -C "$s" commit -qm "add $2" && git -C "$s" push -q origin HEAD:main; }
add_bundle() { [ -f "$BUNDLE" ] && bin_add "$BUNDLE" merge_drivers/ai_merge_drivers.cjs; return 0; }
clone_to() { # clone_to <tree> [args...] -> exit code; output in $OUT
  local t="$1"; shift
  (TOM_WS_ROOT= bash "$CLONE" "$t" --url "${FIXTURE_URLBASE}root.git" --host host1 "$@") > "$OUT" 2>&1; }
yes_no() { "$@" && echo yes || echo no; }
# clone_state <tree>: what clone_checks reads, emitted
clone_state() {
  local t="$1"
  emit out "$(cat "$OUT")"
  emit lib_branch "$(git -C "$t/libs/lib" symbolic-ref --short HEAD 2>/dev/null)"
  emit fork_branch "$(git -C "$t/forks/fork" symbolic-ref --short HEAD 2>/dev/null)"
  emit others "$(yes_no eval "[ -e '$t/bin/tom_binaries/.git' ] && [ -e '$t/state/_ai/.git' ] && [ -e '$t/code/app/inner/.git' ]")"
  emit up "$(git -C "$t/up/up" rev-parse HEAD 2>/dev/null)"
  emit ondemand "$(yes_no test -e "$t/up/ondemand")"
  emit link "$(readlink "$t/wsA/_ai" 2>/dev/null)"
  emit lib_url "$(git -C "$t/libs/lib" config remote.origin.url 2>/dev/null)"
  emit want_lib_url "$(fixture_url "$FIXTURE_REMOTES/lib.git")"
}
''';

void main() {
  final skip = skipWithout('buildkit');
  final realBin = realBinaries ?? '';

  /// A fresh fleet and its git.
  Future<(FixtureFleet, HermeticGit)> fleet() async {
    final scratch = FleetScratch.create('new_entry');
    final git = HermeticGit.create(scratch);
    final f = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
    );
    return (f, git);
  }

  Future<SkillProbe> on(FixtureFleet f, HermeticGit git, String script) =>
      probeFleet(
        f,
        git,
        '$_helpers\n$script',
        extra: {'FX_REAL_BIN': fixturePath(realBin)},
      );

  Future<SkillProbe> run(String script) async {
    final (f, git) = await fleet();
    return on(f, git, script);
  }

  /// The shell file's clone_checks on [r] (a clone of the fleet [f]).
  void cloneChecks(SkillProbe r, FixtureFleet f) {
    final out = r['out'];
    expect(r['rc'], '0', reason: out);
    expect(r['lib_branch'], 'main');
    expect(r['fork_branch'], FixtureFleet.forkBranch);
    expect(r['others'], 'yes');
    expect(r['up'], f.upPin);
    expect(r['ondemand'], 'no');
    expect(r['link'], '../state/_ai');
    expect(r['lib_url'], r['want_lib_url']);
    expect(out, contains('tom_repos'));
    expect(out, isNot(contains('FINDING missing')));
    expect(out, contains('entries for host1 cloned'));
    expect(out, isNot(contains('): not cloned')));
  }

  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXP-20: pull_added - host2 adds an entry pkgs/newpkg and pushes the '
    'root; host1\'s pull pulls the root first, then clones the entry on its '
    'branch from its url, and reports it [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
bare newpkg; add_entry "$H2" pkgs/newpkg newpkg
(cd "$H1" && TOM_WS_ROOT="$H1" bash "$PULL") > "$OUT" 2>&1; emit rc $?; emit out "$(cat "$OUT")"
emit branch "$(git -C "$H1/pkgs/newpkg" symbolic-ref --short HEAD)"
emit url "$(git -C "$H1/pkgs/newpkg" config remote.origin.url)"; emit want "$(fixture_url "$FIXTURE_REMOTES/newpkg.git")"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['branch'], 'main');
      expect(r['url'], r['want']);
      expect(r['out'], contains('pkgs/newpkg: now present'));
    },
  );

  test(
    'BK-FXP-21: pull_nested - an entry inside another entry\'s folder, both '
    'gone, comes after its parent (top-down): both cloned [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
rm -rf "$H1/code/app"
(cd "$H1" && TOM_WS_ROOT="$H1" bash "$PULL") > "$OUT" 2>&1; emit rc $?; emit out "$(cat "$OUT")"
emit both "$(yes_no eval "[ -e '$H1/code/app/.git' ] && [ -e '$H1/code/app/inner/.git' ]")"
emit url "$(git -C "$H1/code/app/inner" config remote.origin.url)"; emit want "$(fixture_url "$FIXTURE_REMOTES/inner.git")"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['both'], 'yes');
      expect(r['url'], r['want']);
    },
  );

  group('a new machine', () {
    late FixtureFleet f;
    late HermeticGit git;
    setUpAll(() async {
      if (skip != null) return;
      (f, git) = await fleet();
      await on(f, git, 'add_bundle');
    });

    test(
      'BK-FXP-22: clone - tom_clone into a fresh folder: every entry for the '
      'host on its branch / pin, the on-demand upstream not cloned, the _ai '
      'clone and its link, origins as repos.yaml says, nothing missing; the '
      'fallback path (no wssetup in the fixture\'s tom_binaries) named; '
      '.tom/machine_id written and ignored [2027-01-02]',
      skip: skip,
      () async {
        final r = await on(f, git, r'''
T="$FX_SCRATCH/newmachine/myroot"
track_setup
clone_to "$T"; emit rc $?
clone_state "$T"
emit machine_id "$(cat "$T/.tom/machine_id")"
git -C "$T" check-ignore -q .tom/machine_id && emit ignored yes || emit ignored no
emit status "$(git -C "$T" status --porcelain)"
''');
        cloneChecks(r, f);
        expect(r['out'], contains('no wssetup for this platform'));
        expect(r['machine_id'], 'host1');
        expect(r['ignored'], 'yes');
        expect(r['status'], '');
      },
    );

    test(
      'BK-FXP-23: clone_only - --only up/ondemand also clones the on-demand '
      'upstream at its pin [2027-01-02]',
      skip: skip,
      () async {
        final r = await on(f, git, r'''
T2="$FX_SCRATCH/newmachine_b/myroot"
track_setup
clone_to "$T2" --only up/ondemand; emit rc $?; emit out "$(cat "$OUT")"
emit head "$(git -C "$T2/up/ondemand" rev-parse HEAD)"
''');
        expect(r['rc'], '0', reason: r['out']);
        expect(r['head'], f.ondemandPin);
      },
    );

    test(
      'BK-FXP-24: clone_refuse - a non-empty target is refused (exit 2) and '
      'left as it was [2027-01-02]',
      skip: skip,
      () async {
        final r = await on(f, git, r'''
T3="$FX_SCRATCH/taken/myroot"; mkdir -p "$T3"; echo keep > "$T3/file.txt"
track_setup
clone_to "$T3"; emit rc $?; emit out "$(cat "$OUT")"
emit ls "$(ls -A "$T3")"; emit file "$(cat "$T3/file.txt")"
''');
        expect(r['rc'], '2', reason: r['out']);
        expect(r['ls'], 'file.txt');
        expect(r['file'], 'keep');
      },
    );
  });

  test(
    'BK-FXP-25: clone_quests - the _ai origin\'s descriptors name a '
    'single-quest repository and two quests of a multi-quest one, '
    'workspaces/pick.yaml picks one of each: --workspace pick sets up those '
    'two (the clone on main; the bare clone with a worktree of quest/qb), '
    'not the third, _ai clean; without --workspace all three [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
add_bundle
qseed="$FX_SCRATCH/qseed"; mkdir -p "$qseed"
git init -q -b main "$qseed/qs" && echo "# qs" > "$qseed/qs/overview.qs.md" && git -C "$qseed/qs" add -A && git -C "$qseed/qs" commit -qm qs
git clone -q --bare "$qseed/qs" "$FIXTURE_REMOTES/qs.git"
git init -q -b main "$qseed/multi" && echo "# quests" > "$qseed/multi/README.md" && git -C "$qseed/multi" add -A && git -C "$qseed/multi" commit -qm readme
for q in qa qb; do
  git -C "$qseed/multi" checkout -q --orphan "quest/$q" && git -C "$qseed/multi" rm -q -rf . >/dev/null
  echo "# $q" > "$qseed/multi/overview.$q.md" && git -C "$qseed/multi" add -A && git -C "$qseed/multi" commit -qm "$q"
done
git clone -q --bare "$qseed/multi" "$FIXTURE_REMOTES/multi.git"
git clone -q "$FIXTURE_REMOTES/state.git" "$qseed/state"
mkdir -p "$qseed/state/workspaces" "$qseed/state/quest_repos"
printf 'type: repo\nurl: %s\nbranch: main\n' "$FIXTURE_REMOTES/qs.git" > "$qseed/state/quest_repos/qs.quest.yaml"
for q in qa qb; do
  printf 'type: multi\nrepo:\n  name: multi\n  url: %s\n' "$FIXTURE_REMOTES/multi.git" > "$qseed/state/quest_repos/$q.quest.yaml"
done
printf 'quests:\n  - qs\n  - qb\n' > "$qseed/state/workspaces/pick.yaml"
printf '/.quest-repos/\n/quests/qs/\n/quests/qa/\n/quests/qb/\n' >> "$qseed/state/.gitignore"
git -C "$qseed/state" add -A && git -C "$qseed/state" commit -qm "quest descriptors" && git -C "$qseed/state" push -q origin HEAD:main
T6="$FX_SCRATCH/newmachine_q/myroot"
track_setup
clone_to "$T6" --workspace pick; emit rc $?; emit out "$(cat "$OUT")"
emit qs "$(git -C "$T6/state/_ai/quests/qs" symbolic-ref --short HEAD 2>/dev/null)"
emit qb "$(git -C "$T6/state/_ai/quests/qb" symbolic-ref --short HEAD 2>/dev/null)"
emit multi "$(yes_no test -d "$T6/state/_ai/.quest-repos/multi.git")"
emit qa "$(yes_no test -e "$T6/state/_ai/quests/qa")"
emit ai_status "$(git -C "$T6/state/_ai" status --porcelain)"
T7="$FX_SCRATCH/newmachine_r/myroot"
track_setup
clone_to "$T7"; emit all_rc $?; emit all_out "$(cat "$OUT")"
emit all "$(yes_no eval "[ -e '$T7/state/_ai/quests/qa/.git' ] && [ -e '$T7/state/_ai/quests/qb/.git' ] && [ -e '$T7/state/_ai/quests/qs/.git' ]")"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['qs'], 'main');
      expect(r['qb'], 'quest/qb');
      expect(r['multi'], 'yes');
      expect(r['qa'], 'no');
      expect(r['ai_status'], '');
      expect(r['out'], isNot(contains('FINDING unknown')));
      expect(r['all_rc'], '0', reason: r['all_out']);
      expect(r['all'], 'yes');
    },
  );

  test(
    'BK-FXP-26: clone_nested_bin - tom_binaries inside another entry\'s '
    'folder (as in the real tree): the enclosing entry is cloned first, both '
    'end up cloned from their urls [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
add_bundle
python3 - "$H1/repos.yaml" <<'PY'
import sys
p = sys.argv[1]; t = open(p).read(); t = t.replace("path: bin/tom_binaries,", "path: code/app/tom_binaries,"); open(p, "w").write(t)
PY
git -C "$H1" commit -qam "repos.yaml: tom_binaries inside code/app" && git -C "$H1" push -q origin HEAD:main
T5="$FX_SCRATCH/newmachine/myroot"
track_setup
clone_to "$T5"; emit rc $?; emit out "$(cat "$OUT")"
emit app "$(git -C "$T5/code/app" config remote.origin.url)"; emit want_app "$(fixture_url "$FIXTURE_REMOTES/app.git")"
emit bin "$(git -C "$T5/code/app/tom_binaries" config remote.origin.url)"; emit want_bin "$(fixture_url "$FIXTURE_REMOTES/bin.git")"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['app'], r['want_app']);
      expect(r['bin'], r['want_bin']);
    },
  );

  test(
    'BK-FXP-27: clone_plain_ai - a second kind: ai entry (a plain AI-state '
    'clone, tom_brain_state) is cloned beside _ai, on main from its url; '
    '_ai is still the agent state (cloned, its link made) [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
add_bundle
bare brain
add_entry "$H1" brainstate/brain brain ai
T8="$FX_SCRATCH/newmachine_p/myroot"
track_setup
clone_to "$T8"; emit rc $?; emit out "$(cat "$OUT")"
emit branch "$(git -C "$T8/brainstate/brain" symbolic-ref --short HEAD 2>/dev/null)"
emit url "$(git -C "$T8/brainstate/brain" config remote.origin.url 2>/dev/null)"; emit want "$(fixture_url "$FIXTURE_REMOTES/brain.git")"
emit ai "$(yes_no eval "[ -d '$T8/state/_ai/.git' ] && [ -L '$T8/wsA/_ai' ]")"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['branch'], 'main');
      expect(r['url'], r['want']);
      expect(r['ai'], 'yes');
    },
  );

  // The real tree's wssetup for this platform.
  final (plat, exe) = switch ((
    Platform.operatingSystem,
    Process.runSync('uname', ['-m']).stdout.toString().trim(),
  )) {
    ('macos', 'arm64') => ('darwin-arm64', 'wssetup'),
    ('linux', 'x86_64') => ('linux-x64', 'wssetup'),
    _ => ('', ''),
  };
  final wssetup = plat.isEmpty ? '' : p.join(realBin, 'tom', plat, exe);
  test(
    'BK-FXP-28: clone_wssetup - with the real tree\'s wssetup for this '
    'platform committed into the fixture\'s tom_binaries, tom_clone runs it '
    'and the tree is the same [2027-01-02]',
    skip:
        skip ??
        (wssetup.isEmpty || !File(wssetup).existsSync()
            ? 'no wssetup for this platform in the real tree\'s tom_binaries'
            : null),
    () async {
      final (f, git) = await fleet();
      final r = await on(f, git, '''
add_bundle
bin_add ${_q(wssetup)} "tom/$plat/$exe"
T4="\$FX_SCRATCH/newmachine/myroot"
track_setup
clone_to "\$T4"; emit rc \$?
clone_state "\$T4"
''');
      cloneChecks(r, f);
      expect(r['out'], contains('tom/$plat/$exe --tree='));
      expect(r['out'], isNot(contains('no wssetup for this platform')));
    },
  );
}

/// [s] single-quoted for bash.
String _q(String s) => "'${s.replaceAll("'", r"'\''")}'";
