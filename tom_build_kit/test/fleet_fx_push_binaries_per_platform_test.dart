/// The fleet fixture `test_push_binaries_per_platform.sh`, ported (al_the_bear
/// 05a_wst1a2e): tom_push_binaries keeps every platform's binaries - "latest
/// build wins" holds per platform, never across platforms (todo binbuild1:
/// a host that was behind force-pushed, which would have deleted the
/// binaries the other platforms had just pushed) - and tom_pull_binaries
/// keeps only origin's newest commit on disk (diskcare3).
///
/// Each case on a fresh fleet of its own (the shell file's `fresh_fleet`): a
/// bare origin seeded with three platform folders and two host roots A and
/// B, each with its registry and a repos.yaml whose `kind: binaries` entry
/// is a clone of the origin. A case's steps run in bash as the shell file
/// wrote them; the assertions are here.
///
/// Test IDs: BK-FXP-36..51.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

const _helpers = r'''
SANDBOX="$FX_SCRATCH/sb"; mkdir -p "$SANDBOX"
SKILL="$FX_SKILLS/tom_push_binaries/tom_push_binaries.sh"
PULL="$FX_SKILLS/tom_pull_binaries/tom_pull_binaries.sh"
BIN_REL="bin/tom_binaries"
ORIGIN="$SANDBOX/origin.git"
fresh_fleet() {
  rm -rf "$SANDBOX"/*
  git init -q --bare -b main "$ORIGIN"
  local seed="$SANDBOX/seed"
  git init -q -b main "$seed"
  mkdir -p "$seed/tom/darwin-arm64" "$seed/tom/win32-x64" "$seed/tom/linux-x64"
  echo darwin-v1 > "$seed/tom/darwin-arm64/tool"
  echo win-v1    > "$seed/tom/win32-x64/tool.exe"
  echo linux-v1  > "$seed/tom/linux-x64/tool"
  git -C "$seed" add -A && git -C "$seed" -c user.email=f@x -c user.name=f commit -qm seed
  git -C "$seed" push -q "$ORIGIN" main
  for h in A B; do
    local ws="$SANDBOX/ws_$h"
    mkdir -p "$ws/${BIN_REL%/*}" "$ws/.tom"
    printf '# Marks this folder as the root of a Tom workspace (fixture).\nversion: 1\n' > "$ws/.tom/tom_root.yaml"
    printf 'host%s\n' "$h" > "$ws/.tom/machine_id"
    printf 'version: 1\ndriver: host%s\nhosts:\n  - id: host%s\n    hostnames: ["fixture-host%s"]\n    root: "%s"\n    shell: bash\n    ai: true\n' "$h" "$h" "$h" "$ws" > "$ws/.tom/fleet.yaml"
    printf 'version: 1\nroot: {url: git@example.invalid:fixture/root.git, branch: main}\nrepos:\n  - {path: %s, url: git@example.invalid:fixture/bin.git, kind: binaries, branch: main}\n' "$BIN_REL" > "$ws/repos.yaml"
    git clone -q "$ORIGIN" "$ws/$BIN_REL"
    git -C "$ws/$BIN_REL" config user.email "$h@fixture"
    git -C "$ws/$BIN_REL" config user.name "host $h"
  done
}
bin()  { echo "$SANDBOX/ws_$1/$BIN_REL"; }
push() { local h=$1; shift; ( cd "$SANDBOX/ws_$h" && TOM_WS_ROOT="$SANDBOX/ws_$h" bash "$SKILL" --quiet "$@" ) >"$SANDBOX/push_$h.log" 2>&1; }
pull() { local h=$1; shift; ( cd "$SANDBOX/ws_$h" && TOM_WS_ROOT="$SANDBOX/ws_$h" bash "$PULL" --quiet "$@" ) >"$SANDBOX/pull_$h.log" 2>&1; }
on_origin() { git --git-dir="$ORIGIN" show "main:$1" 2>/dev/null; }
origin_head() { git --git-dir="$ORIGIN" rev-parse main; }
ancestor() { git --git-dir="$ORIGIN" merge-base --is-ancestor "$1" main && echo yes || echo no; }
block_rebase() { # block_rebase <host> <times|always>: a pre-rebase hook that refuses (with a reason)
  local hooks; hooks="$(bin "$1")/.git/hooks"; mkdir -p "$hooks"
  printf '#!/bin/sh\nn=$(cat "%s/count" 2>/dev/null || echo 0); n=$((n+1)); echo $n > "%s/count"\n' "$hooks" "$hooks" > "$hooks/pre-rebase"
  if [[ "$2" == always ]]; then printf 'echo "fixture: tom/win32-x64/tool.exe is held open by another program" >&2\nexit 1\n' >> "$hooks/pre-rebase"
  else printf '[ $n -le %s ] && { echo "fixture: tool.exe held open (try $n)" >&2; exit 1; }\nexit 0\n' "$2" >> "$hooks/pre-rebase"; fi
  chmod +x "$hooks/pre-rebase"
  git -C "$(bin "$1")" config core.hooksPath "$hooks"
}
commits() { git -C "$1" rev-list --count HEAD 2>/dev/null; }
shallow() { git -C "$1" rev-parse --is-shallow-repository 2>/dev/null; }
shallow_clone() { # a depth-1 clone of origin for host <h>, as tom_clone makes it
  rm -rf "$(bin "$1")"
  git clone -q --depth 1 "file://$ORIGIN" "$(bin "$1")" && git -C "$(bin "$1")" remote set-url origin "$ORIGIN"
  git -C "$(bin "$1")" config user.email "$1@fixture"; git -C "$(bin "$1")" config user.name "host $1"
}
replace_origin() { # origin recreated with a fresh root
  local fresh="$SANDBOX/fresh"
  git init -q -b main "$fresh"
  mkdir -p "$fresh/tom/darwin-arm64"; echo darwin-fresh > "$fresh/tom/darwin-arm64/tool"
  git -C "$fresh" add -A && git -C "$fresh" -c user.email=f@x -c user.name=f commit -qm "fresh history"
  git -C "$fresh" push -q --force "$ORIGIN" main
}
fresh_fleet
''';

Future<SkillProbe> _case(String script) =>
    probeSkillLib('$_helpers\n$script', lib: null);

void main() {
  test(
    'BK-FXP-36: disjoint - A pushes darwin, then B (behind) pushes win32: '
    'origin has both, A\'s commit still an ancestor (no force) [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-v2 > "$(bin A)/tom/darwin-arm64/tool"; push A
a_head=$(origin_head)
echo win-v2 > "$(bin B)/tom/win32-x64/tool.exe"; push B; emit rc $?
emit darwin "$(on_origin tom/darwin-arm64/tool)"; emit win "$(on_origin tom/win32-x64/tool.exe)"
emit ancestor "$(ancestor "$a_head")"
''');
      expect(r['rc'], '0');
      expect(r['darwin'], 'darwin-v2');
      expect(r['win'], 'win-v2');
      expect(r['ancestor'], 'yes');
    },
  );

  test(
    'BK-FXP-37: same-platform - both rebuild darwin: the later (B) wins for '
    'darwin, linux and win32 kept, no force [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-A > "$(bin A)/tom/darwin-arm64/tool"; echo linux-A > "$(bin A)/tom/linux-x64/tool"; push A
a_head=$(origin_head)
echo darwin-B > "$(bin B)/tom/darwin-arm64/tool"; push B; emit rc $?
emit darwin "$(on_origin tom/darwin-arm64/tool)"; emit linux "$(on_origin tom/linux-x64/tool)"; emit win "$(on_origin tom/win32-x64/tool.exe)"
emit ancestor "$(ancestor "$a_head")"
''');
      expect(r['rc'], '0');
      expect(r['darwin'], 'darwin-B');
      expect(r['linux'], 'linux-A');
      expect(r['win'], 'win-v1');
      expect(r['ancestor'], 'yes');
    },
  );

  test(
    'BK-FXP-38: unpushed - B holds an unpushed commit on a clean tree and is '
    'behind: rebased onto origin and pushed, both platforms present '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-v3 > "$(bin A)/tom/darwin-arm64/tool"; push A
echo win-v3 > "$(bin B)/tom/win32-x64/tool.exe"
git -C "$(bin B)" add -A && git -C "$(bin B)" commit -qm "unpushed win build"
push B; emit rc $?
emit darwin "$(on_origin tom/darwin-arm64/tool)"; emit win "$(on_origin tom/win32-x64/tool.exe)"
''');
      expect(r['rc'], '0');
      expect(r['darwin'], 'darwin-v3');
      expect(r['win'], 'win-v3');
    },
  );

  test(
    'BK-FXP-39: dry-run - --dry-run leaves origin and the clone untouched '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-v4 > "$(bin A)/tom/darwin-arm64/tool"; push A
emit before_origin "$(origin_head)"; emit before_b "$(git -C "$(bin B)" rev-parse HEAD)"
echo win-v4 > "$(bin B)/tom/win32-x64/tool.exe"; push B --dry-run
emit after_origin "$(origin_head)"; emit after_b "$(git -C "$(bin B)" rev-parse HEAD)"
''');
      expect(r['after_origin'], r['before_origin']);
      expect(r['after_b'], r['before_b']);
    },
  );

  test(
    'BK-FXP-40: replaced history - origin recreated with a fresh root: an '
    'old clone\'s push is refused, the message says to re-clone, origin '
    'keeps its one fresh commit [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
replace_origin; emit fresh "$(origin_head)"
echo win-old-clone > "$(bin B)/tom/win32-x64/tool.exe"; push B; emit rc $?
emit origin "$(origin_head)"; emit log "$(cat "$SANDBOX/push_B.log")"
''');
      expect(r['rc'], isNot('0'));
      expect(r['origin'], r['fresh']);
      expect(r['log'], contains('unrelated to origin'));
      expect(r['log'], contains('clone it fresh'));
    },
  );

  test(
    'BK-FXP-41: commit message - names the platform (darwin-arm64), not the '
    'host [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-v6 > "$(bin A)/tom/darwin-arm64/tool"; push A
emit subject "$(git --git-dir="$ORIGIN" log -1 --format=%s main)"
emit host "$(hostname -s 2>/dev/null || hostname)"
''');
      expect(
        r['subject'],
        startsWith('chore: refresh binaries (darwin-arm64) at '),
      );
      expect(r['subject'], isNot(contains(r['host'])));
    },
  );

  test(
    'BK-FXP-42: pull, replaced history - tom_pull_binaries refuses an old '
    'clone and leaves its HEAD alone; the message says to delete and '
    're-clone [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
replace_origin
emit old "$(git -C "$(bin B)" rev-parse HEAD)"
pull B; emit rc $?
emit head "$(git -C "$(bin B)" rev-parse HEAD)"; emit log "$(cat "$SANDBOX/pull_B.log")"
''');
      expect(r['rc'], isNot('0'));
      expect(r['head'], r['old']);
      expect(r['log'], contains('unrelated to origin'));
      expect(r['log'], contains('clone it fresh'));
    },
  );

  test(
    'BK-FXP-43: pull, same history - an ordinary behind clone is reset to '
    'origin/main [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-v8 > "$(bin A)/tom/darwin-arm64/tool"; push A
pull B; emit rc $?; emit log "$(cat "$SANDBOX/pull_B.log")"
emit head "$(git -C "$(bin B)" rev-parse HEAD)"; emit origin "$(origin_head)"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['head'], r['origin']);
    },
  );

  test(
    'BK-FXP-44: rebase cannot start - git refuses the rebase before it '
    'starts: the push fails with git\'s reason after the retries, no rejected '
    'pushes, nothing reaches origin [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-v9 > "$(bin A)/tom/darwin-arm64/tool"; push A
emit before "$(origin_head)"
block_rebase B always
echo win-v9 > "$(bin B)/tom/win32-x64/tool.exe"
TOM_BIN_REBASE_TRIES=3 TOM_BIN_REBASE_WAIT=0 push B; emit rc $?
emit origin "$(origin_head)"; emit log "$(cat "$SANDBOX/push_B.log")"
''');
      expect(r['rc'], isNot('0'));
      expect(r['origin'], r['before']);
      expect(r['log'], contains('could not start (3 tries)'));
      expect(r['log'], contains('is held open by another program'));
      expect(r['log'], isNot(contains('push still rejected')));
    },
  );

  test(
    'BK-FXP-45: rebase starts late - refused twice, then allowed: retried, '
    'rebased and pushed, both platforms on origin [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-v10 > "$(bin A)/tom/darwin-arm64/tool"; push A
block_rebase B 2
echo win-v10 > "$(bin B)/tom/win32-x64/tool.exe"
TOM_BIN_REBASE_TRIES=5 TOM_BIN_REBASE_WAIT=0 push B; emit rc $?
emit win "$(on_origin tom/win32-x64/tool.exe)"; emit darwin "$(on_origin tom/darwin-arm64/tool)"
emit log "$(cat "$SANDBOX/push_B.log")"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['win'], 'win-v10');
      expect(r['darwin'], 'darwin-v10');
      expect(r['log'], contains('try 2/5'));
    },
  );

  test(
    'BK-FXP-46: pull, unpushed build - a clone holding a commit not on '
    'origin (a build whose push failed) is not reset: kept and named '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
echo darwin-v11 > "$(bin A)/tom/darwin-arm64/tool"; push A
echo win-v11 > "$(bin B)/tom/win32-x64/tool.exe"
git -C "$(bin B)" add -A && git -C "$(bin B)" commit -qm "a win build whose push failed"
emit kept "$(git -C "$(bin B)" rev-parse HEAD)"
pull B; emit rc $?
emit head "$(git -C "$(bin B)" rev-parse HEAD)"; emit log "$(cat "$SANDBOX/pull_B.log")"
''');
      expect(r['rc'], isNot('0'));
      expect(r['head'], r['kept']);
      expect(r['log'], contains('not on origin - not reset'));
      expect(r['log'], contains('tom_push_binaries'));
    },
  );

  test(
    'BK-FXP-47: pull converts a full clone - depth 1, one commit, at origin; '
    'a local tag and another remote\'s branch are gone, the lease table ref '
    'stays, tags not fetched [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
git -C "$(bin B)" tag old-release HEAD
git -C "$(bin B)" update-ref refs/remotes/otherhost/main HEAD
git -C "$(bin B)" update-ref refs/tom-leases-local/table HEAD
for v in 1 2 3; do echo "darwin-p$v" > "$(bin A)/tom/darwin-arm64/tool"; push A; done
pull B; emit rc $?; emit log "$(cat "$SANDBOX/pull_B.log")"
emit head "$(git -C "$(bin B)" rev-parse HEAD)"; emit origin "$(origin_head)"
emit commits "$(commits "$(bin B)")"; emit shallow "$(shallow "$(bin B)")"
emit tool "$(cat "$(bin B)/tom/darwin-arm64/tool")"
emit tags "$(git -C "$(bin B)" tag)"; emit other "$(git -C "$(bin B)" for-each-ref refs/remotes/otherhost)"
emit lease "$(git -C "$(bin B)" for-each-ref refs/tom-leases-local)"
emit tagopt "$(git -C "$(bin B)" config remote.origin.tagOpt)"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['head'], r['origin']);
      expect(r['commits'], '1');
      expect(r['shallow'], 'true');
      expect(r['tool'], 'darwin-p3');
      expect(r['tags'], '');
      expect(r['other'], '');
      expect(r['lease'], isNotEmpty);
      expect(r['tagopt'], '--no-tags');
    },
  );

  test(
    'BK-FXP-48: a depth-1 clone pushes after another host pushed first: '
    'rebased, pushed, both platforms on origin, no force, one commit left '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
shallow_clone A; shallow_clone B
echo darwin-s13 > "$(bin A)/tom/darwin-arm64/tool"; push A
a_head=$(origin_head)
echo win-s13 > "$(bin B)/tom/win32-x64/tool.exe"; push B; emit rc $?
emit log "$(cat "$SANDBOX/push_B.log")"
emit darwin "$(on_origin tom/darwin-arm64/tool)"; emit win "$(on_origin tom/win32-x64/tool.exe)"
emit ancestor "$(ancestor "$a_head")"
emit commits "$(commits "$(bin B)")"; emit shallow "$(shallow "$(bin B)")"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['darwin'], 'darwin-s13');
      expect(r['win'], 'win-s13');
      expect(r['ancestor'], 'yes');
      expect(r['commits'], '1');
      expect(r['shallow'], 'true');
    },
  );

  test(
    'BK-FXP-49: a depth-1 clone pulls what others pushed and stays at one '
    'commit; no unreachable objects left [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
shallow_clone A; shallow_clone B
echo darwin-s13 > "$(bin A)/tom/darwin-arm64/tool"; push A
echo win-s13 > "$(bin B)/tom/win32-x64/tool.exe"; push B
for v in 1 2 3; do echo "darwin-q$v" > "$(bin A)/tom/darwin-arm64/tool"; push A; done
pull B; emit rc $?; emit log "$(cat "$SANDBOX/pull_B.log")"
emit unreachable "$(git -C "$(bin B)" fsck --unreachable --no-reflogs 2>/dev/null | grep -c unreachable)"
emit head "$(git -C "$(bin B)" rev-parse HEAD)"; emit origin "$(origin_head)"
emit commits "$(commits "$(bin B)")"; emit tool "$(cat "$(bin B)/tom/darwin-arm64/tool")"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['head'], r['origin']);
      expect(r['commits'], '1');
      expect(r['unreachable'], '0');
      expect(r['tool'], 'darwin-q3');
    },
  );

  test(
    'BK-FXP-50: a failed push keeps the build committed in the clone, '
    'nothing trimmed away [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
shallow_clone B
block_rebase B always
echo darwin-v15 > "$(bin A)/tom/darwin-arm64/tool"; push A
echo win-v15 > "$(bin B)/tom/win32-x64/tool.exe"
TOM_BIN_REBASE_TRIES=1 TOM_BIN_REBASE_WAIT=0 push B; emit rc $?
emit subject "$(git -C "$(bin B)" log -1 --format=%s)"
emit tool "$(git -C "$(bin B)" show HEAD:tom/win32-x64/tool.exe)"
''');
      expect(r['rc'], isNot('0'));
      expect(
        r['subject'],
        startsWith('chore: refresh binaries (win32-x64) at '),
      );
      expect(r['tool'], 'win-v15');
    },
  );

  test(
    'BK-FXP-51: the clone of the binaries entry (tom_repo_present_or_clone) '
    'is depth 1, its origin the url repos.yaml names [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await _case(r'''
ws="$SANDBOX/ws_A"; rm -rf "$(bin A)"
printf 'version: 1\nroot: {url: git@example.invalid:fixture/root.git, branch: main}\nrepos:\n  - {path: %s, url: %s, kind: binaries, branch: main}\n' "$BIN_REL" "$ORIGIN" > "$ws/repos.yaml"
( cd "$ws" && TOM_WS_ROOT="$ws" TOM_QUIET=1 bash -c ". '$FX_LIB/repos_lib.sh'; TOM_DRY_RUN=0; tom_repo_present_or_clone '$BIN_REL'" ) >"$SANDBOX/clone_A.log" 2>&1; emit rc $?
emit log "$(cat "$SANDBOX/clone_A.log")"
emit shallow "$(shallow "$(bin A)")"; emit commits "$(commits "$(bin A)")"
emit url "$(git -C "$(bin A)" remote get-url origin)"; emit origin "$ORIGIN"
''');
      expect(r['rc'], '0', reason: r['log']);
      expect(r['shallow'], 'true');
      expect(r['commits'], '1');
      expect(r['url'], r['origin']);
    },
  );
}
