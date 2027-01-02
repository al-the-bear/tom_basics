/// The fleet fixture `test_dirty_work.sh`, ported (al_the_bear 05a_wst1a2d):
/// `tom_dirty_work` - the uncommitted work of a tree of independent clones
/// is found, grouped and decided on, never committed unasked (al_the_bear
/// todo reconcilework1; workspace layout part-fleet-skills).
///
/// Each case on its own one-host [FixtureFleet] with a one-host registry and
/// the skills linked in (`.claude`; --fleet and --apply run the host's own
/// copy), the real skill. A case's steps on the tree run in bash as the
/// shell file wrote them, and report their values; the assertions are here.
///
/// Test IDs: BK-FXS-16..28.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

/// The shell file's helpers, in every case's bash.
const _helpers = r'''
DIRTY="$FX_SKILLS/tom_dirty_work/tom_dirty_work.sh"
RENDER="$FX_LIB/dirty_work.py"
LABEL=host1
scan() { TOM_WS_ROOT="$H" bash "$DIRTY" --scan 2>/dev/null; }
group_field() { printf '%s\n' "$1" | awk -F'\t' -v r="$2" -v g="$3" -v f="$4" '$1=="GROUP" && $3==r && $4==g {print $f}'; }
dirty_rows() { printf '%s\n' "$1" | awk -F'\t' -v r="$2" '$1=="DIRTY" && $3==r {print $4 " " $7}'; }
scanned() { printf '%s\n' "$1" | awk -F'\t' '$1=="SCANNED"{print $2}'; }
answer() { # answer <doc> <repo> <group> <text> - an answer under that group's question
  "$FX_PY" - "$1" "$2" "$3" "$4" <<'PYEOF'
import re, sys
p, repo, group, text = sys.argv[1:5]
lines = open(p, encoding="utf-8").read().split("\n")
want = None
for i, line in enumerate(lines):
    m = re.search(r"<!-- dw: (.*?) -->", line)
    if m:
        meta = dict(kv.split("=", 1) for kv in m.group(1).split(" ") if "=" in kv)
        want = meta.get("id") if (meta.get("group") == group and repo in m.group(1)) else want
cur = None
for i, line in enumerate(lines):
    m = re.match(r"^> \*\*❓ (DWR?-\d+) ", line)
    if m:
        cur = m.group(1)
    if line.startswith("> **Answer:**") and cur == want:
        lines[i] = "> **Answer:** " + text
open(p, "w", encoding="utf-8").write("\n".join(lines))
sys.exit(0 if want else 1)
PYEOF
}
pre='source "$1/_lib/repos_lib.sh"; source "$1/_lib/dirty_scan_lib.sh"; shift; "$@"'
''';

void main() {
  final skip = skipWithout('buildkit') ?? pythonSkip;
  late HermeticGit git;
  late String h;

  /// A one-host fleet with its registry and the skills linked in.
  Future<void> build() async {
    final scratch = FleetScratch.create('dirty_work');
    git = HermeticGit.create(scratch);
    final fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
      hosts: 1,
    );
    h = fleet.host(1);
    writeFleetYaml(h, 'host1', [
      (
        id: 'host1',
        ssh: 'nobody@192.0.2.1',
        root: h,
        shell: 'bash',
        ai: true,
        build: null,
        platform: null,
      ),
    ]);
    Link(p.join(h, '.claude')).createSync(p.dirname(fleetSkills!));
    File(p.join(h, '.git', 'info', 'exclude'))
        .writeAsStringSync('/.claude\n', mode: FileMode.append);
  }

  /// A case's bash in the tree ([build] first, unless [tree] is false).
  Future<SkillProbe> run(String script, {bool tree = true}) async {
    if (tree) await build();
    return probeSkillLib(
      '${tree ? 'H=${_q(h)}\n' : ''}$_helpers\n$script',
      lib: null,
      git: tree ? git : null,
      extra: {'FX_PY': skillPython!},
    );
  }

  List<String> lines(String s) =>
      s.split('\n').where((l) => l.isNotEmpty).toList()..sort();

  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXS-16: scan - every uncommitted path of the entries and the root in '
    'its group with a fingerprint; an upstream scanned, _ai and the binaries '
    'not; a clone inside another clone\'s folder under its own path; '
    'SCANNED closes it; a group\'s fingerprint moves with it alone '
    '[2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
printf 'edit\n' >> "$H/libs/lib/README.md"
printf 'new\n' > "$H/libs/lib/wip.txt"
printf '// regenerated\n' >> "$H/code/app/lib/app.versioner.dart"
printf 'KEY=1\n' > "$H/code/app/.env"
printf 'inner work\n' >> "$H/code/app/inner/README.md"
printf 'x\n' >> "$H/up/up/README.md"
printf 'y\n' >> "$H/state/_ai/quests/q/todos.q.todo.yaml"
printf 'z\n' >> "$H/bin/tom_binaries/tom/readme.txt"
printf 'root note\n' > "$H/note.md"
s="$(scan)"
printf '%s\n' "$s" | grep -q '^SCANNED' && emit has_scanned yes || emit has_scanned no
emit scanned "$(scanned "$s")"
for r in libs/lib code/app code/app/inner up/up host1 state/_ai bin/tom_binaries; do emit "rows:$r" "$(dirty_rows "$s" "$r")"; done
emit new_count "$(group_field "$s" libs/lib new 5)"
fp1="$(group_field "$s" libs/lib modified 7)"; fpn1="$(group_field "$s" libs/lib new 7)"
emit fp_mod "$fp1"
printf 'second\n' > "$H/libs/lib/wip2.txt"
s="$(scan)"
emit fp_mod2 "$(group_field "$s" libs/lib modified 7)"
emit fp_new1 "$fpn1"; emit fp_new2 "$(group_field "$s" libs/lib new 7)"
''');
      expect(r['has_scanned'], 'yes', reason: r.output);
      expect(
        r['scanned'],
        '6',
        reason: '5 clones of kind code/fork/upstream + the root',
      );
      expect(lines(r['rows:libs/lib']), ['modified README.md', 'new wip.txt']);
      expect(lines(r['rows:code/app']), [
        'generated lib/app.versioner.dart',
        'secret .env',
      ]);
      expect(r['rows:code/app/inner'], 'modified README.md');
      expect(r['rows:up/up'], 'modified README.md');
      expect(r['rows:host1'], 'new note.md');
      expect(r['rows:state/_ai'], '');
      expect(r['rows:bin/tom_binaries'], '');
      expect(r['new_count'], '1');
      expect(r['fp_mod'], isNotEmpty);
      expect(
        r['fp_mod2'],
        r['fp_mod'],
        reason: 'the modified group\'s fingerprint moved with the new one',
      );
      expect(r['fp_new2'], isNot(r['fp_new1']));
    },
  );

  test(
    'BK-FXS-17: worktrees - work in a run worktree under .worktrees/ is '
    'scanned as a repository of its own; the root does not list '
    '.worktrees/; a worktree is no unknown repository [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
git -C "$H/libs/lib" worktree add -q "$H/.worktrees/run1/libs/lib" -b run1
printf 'run edit\n' >> "$H/.worktrees/run1/libs/lib/README.md"
printf 'run file\n' > "$H/.worktrees/run1/libs/lib/run.txt"
s="$(scan)"
emit run "$(dirty_rows "$s" .worktrees/run1/libs/lib)"
emit main "$(dirty_rows "$s" libs/lib)"
emit root "$(dirty_rows "$s" host1)"
emit unknown "$(printf '%s\n' "$s" | awk -F'\t' '$1=="UNKNOWN"')"
emit scanned "$(scanned "$s")"
''');
      expect(lines(r['run']), ['modified README.md', 'new run.txt']);
      expect(r['main'], '');
      expect(r['root'], '');
      expect(r['unknown'], '');
      expect(r['scanned'], '7');
    },
  );

  test(
    'BK-FXS-18: unknown - a repository that is no entry is reported '
    '(UNKNOWN), never scanned nor listed as the root\'s; one under an '
    'unmanaged: path is not reported [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
git init -q "$H/stray/repo"; printf 'x\n' > "$H/stray/repo/f.txt"
git init -q "$H/tools/scratch"; printf 'x\n' > "$H/tools/scratch/f.txt"
s="$(scan)"
emit unknown "$(printf '%s\n' "$s" | awk -F'\t' '$1=="UNKNOWN"')"
emit files "$(printf '%s\n' "$s" | awk -F'\t' '$1=="DIRTY" && $7 ~ /f\.txt/')"
emit root "$(dirty_rows "$s" host1)"
''');
      expect(r['unknown'], 'UNKNOWN\thost1\tstray/repo');
      expect(r['files'], '');
      expect(r['root'], '');
    },
  );

  test(
    'BK-FXS-19: apply_group - --apply-group commits exactly one group (a '
    'staged deletion included, F26) with the message given, refuses a stale '
    'fingerprint (4), never commits a secret-like path, stashes under a '
    'findable name; a group in a run worktree is committed on the run\'s '
    'branch; a repository not on this host fails (1) [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
lib="$H/libs/lib"; app="$H/code/app"
git -C "$lib" rm -q README.md
printf 'new work\n' > "$lib/wip.txt"
printf 'KEY=1\n' > "$app/.env"
s="$(scan)"
emit mod_count "$(group_field "$s" libs/lib modified 5)"
fp_mod="$(group_field "$s" libs/lib modified 7)"; fp_added="$(group_field "$s" libs/lib new 7)"
fp_sec="$(group_field "$s" code/app secret 7)"
msg="$(printf 'refactor: drop the readme' | base64)"
TOM_WS_ROOT="$H" bash "$DIRTY" --apply-group "$LABEL" libs/lib modified "$fp_mod" commit "$msg" >/dev/null 2>&1; emit commit_rc $?
emit subject "$(git -C "$lib" log -1 --pretty=%s)"
git -C "$lib" cat-file -e HEAD:README.md 2>/dev/null && emit deleted no || emit deleted yes
emit files "$(git -C "$lib" show --name-only --pretty=format: HEAD | sed '/^$/d')"
[ -f "$lib/wip.txt" ] && emit wip1 yes || emit wip1 no
TOM_WS_ROOT="$H" bash "$DIRTY" --apply-group "$LABEL" libs/lib new deadbeef stash "" >/dev/null 2>&1; emit stale_rc $?
[ -f "$lib/wip.txt" ] && emit wip2 yes || emit wip2 no
TOM_WS_ROOT="$H" bash "$DIRTY" --apply-group "$LABEL" code/app secret "$fp_sec" commit "" >/dev/null 2>&1; emit secret_rc $?
emit env_log "$(git -C "$app" log --oneline -- .env)"
TOM_WS_ROOT="$H" bash "$DIRTY" --apply-group "$LABEL" libs/lib new "$fp_added" stash "" >/dev/null 2>&1; emit stash_rc $?
[ -f "$lib/wip.txt" ] && emit wip3 yes || emit wip3 no
emit stashes "$(git -C "$lib" stash list)"
git -C "$app" worktree add -q "$H/.worktrees/run1/code/app" -b run1
printf 'run\n' > "$H/.worktrees/run1/code/app/run.txt"
s="$(scan)"
fp_run="$(group_field "$s" .worktrees/run1/code/app new 7)"
TOM_WS_ROOT="$H" bash "$DIRTY" --apply-group "$LABEL" .worktrees/run1/code/app new "$fp_run" commit "" >/dev/null 2>&1; emit run_rc $?
git -C "$app" cat-file -e run1:run.txt 2>/dev/null && emit on_run yes || emit on_run no
git -C "$app" cat-file -e main:run.txt 2>/dev/null && emit on_main yes || emit on_main no
TOM_WS_ROOT="$H" bash "$DIRTY" --apply-group "$LABEL" no/such/repo new x commit "" >/dev/null 2>&1; emit nosuch_rc $?
''');
      expect(r['mod_count'], '1', reason: 'the deletion is the modified group');
      expect(r['commit_rc'], '0');
      expect(r['subject'], 'refactor: drop the readme');
      expect(r['deleted'], 'yes', reason: 'the staged deletion was committed');
      expect(r['files'], 'README.md');
      expect(r['wip1'], 'yes', reason: 'another group was touched');
      expect(r['stale_rc'], '4');
      expect(r['wip2'], 'yes');
      expect(r['secret_rc'], '4');
      expect(r['env_log'], '', reason: '.env was committed');
      expect(r['stash_rc'], '0');
      expect(r['wip3'], 'no');
      expect(r['stashes'], contains('tom_dirty_work'));
      expect(r['run_rc'], '0');
      expect(r['on_run'], 'yes');
      expect(r['on_main'], 'no');
      expect(r['nosuch_rc'], '1');
    },
  );

  test(
    'BK-FXS-20: baseline - --baseline records what is dirty now (buildkit '
    'writes it); what becomes dirty later is not in it [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
printf 'before\n' > "$H/libs/lib/before.txt"
TOM_WS_ROOT="$H" bash "$DIRTY" --baseline ztmp/base.tsv >/dev/null 2>&1; emit rc $?
[ -s "$H/ztmp/base.tsv" ] && emit nonempty yes || emit nonempty no
printf 'after\n' > "$H/libs/lib/after.txt"
emit base "$(cat "$H/ztmp/base.tsv" 2>/dev/null)"
''');
      expect(r['rc'], '0');
      expect(r['nonempty'], 'yes');
      expect(r['base'], contains('before.txt'));
      expect(r['base'], isNot(contains('after.txt')));
    },
  );

  test(
    'BK-FXS-21: noskill - a buildkit without the :skill-* commands: --scan '
    'and --baseline refused (2) with the message naming the buildkit and '
    'tom_pull_binaries; tom_local_push stops (1) instead of going on without '
    'a scan [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
printf 'edit\n' >> "$H/libs/lib/README.md"
old="$H/ztmp/oldbk"; mkdir -p "$old"
printf '#!/bin/sh\ncase "$1" in --version) echo "buildkit 1.37.0" ;; *) exit 1 ;; esac\n' > "$old/buildkit"
chmod +x "$old/buildkit"; emit old "$old/buildkit"
out="$(TOM_WS_ROOT="$H" TOM_BUILDKIT="$old/buildkit" bash "$DIRTY" --scan 2>&1)"; emit scan_rc $?; emit scan "$out"
TOM_WS_ROOT="$H" TOM_BUILDKIT="$old/buildkit" bash "$DIRTY" --baseline ztmp/base.tsv >/dev/null 2>&1; emit base_rc $?
[ -e "$H/ztmp/base.tsv" ] && emit base_file yes || emit base_file no
out="$(cd "$H" && TOM_WS_ROOT="$H" TOM_BUILDKIT="$old/buildkit" bash "$FX_SKILLS/tom_local_push/tom_local_push.sh" 2>&1)"; emit push_rc $?; emit push "$out"
''');
      final old = r['old'];
      expect(r['scan_rc'], '2');
      expect(
        r['scan'],
        matches(
          RegExp(
            'has no :skill-dirty-scan - found: ${RegExp.escape(old)} '
            r'\(buildkit 1\.37\.0\)[\s\S]*tom_pull_binaries',
          ),
        ),
      );
      expect(r['scan'], isNot(contains('SCANNED')));
      expect(r['base_rc'], '2');
      expect(r['base_file'], 'no');
      expect(r['push_rc'], '1');
      expect(r['push'], contains('no scan for uncommitted work'));
    },
  );

  test(
    'BK-FXS-22: local_ask - a lone run stops with 3 and a decision document '
    '(naming tom_dirty_work --apply and the unknown repository), changing '
    'nothing; hold, a fleet run and --dry-run go on; a clean tree with only '
    'an unknown repository goes on [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
printf 'edit\n' >> "$H/libs/lib/README.md"
git init -q "$H/stray"
before="$(git -C "$H/libs/lib" status --porcelain)"
out="$(env TOM_WS_ROOT="$H" bash -c "$pre" _ "$FX_SKILLS" tom_dw_local_preflight tom_x_stub ask 2>&1)"; emit ask $?
emit out "$out"
doc="$(printf '%s\n' "$out" | sed -n 's/^TOM_DIRTY_DECISION_DOC=//p')"
[ -f "$doc" ] && emit doc "$(cat "$doc")" || emit doc ""
[ "$before" = "$(git -C "$H/libs/lib" status --porcelain)" ] && emit same yes || emit same no
env TOM_WS_ROOT="$H" bash -c "$pre" _ "$FX_SKILLS" tom_dw_local_preflight tom_x_stub hold >/dev/null 2>&1; emit hold $?
env TOM_WS_ROOT="$H" TOM_FR_FLEET_RUN=1 bash -c "$pre" _ "$FX_SKILLS" tom_dw_local_preflight tom_x_stub ask >/dev/null 2>&1; emit fleet $?
env TOM_WS_ROOT="$H" bash -c 'source "$1/_lib/repos_lib.sh"; source "$1/_lib/dirty_scan_lib.sh"; TOM_DRY_RUN=1; tom_dw_local_preflight tom_x_stub ask' _ "$FX_SKILLS" >/dev/null 2>&1; emit dry $?
git -C "$H/libs/lib" checkout -q -- README.md
env TOM_WS_ROOT="$H" bash -c "$pre" _ "$FX_SKILLS" tom_dw_local_preflight tom_x_stub ask >/dev/null 2>&1; emit clean $?
''');
      expect(r['ask'], '3', reason: r['out']);
      final doc = r['doc'];
      expect(doc, isNotEmpty, reason: 'no decision document');
      expect(r['same'], 'yes');
      expect(doc, contains('tom_dirty_work --apply'));
      expect(doc, contains('Unknown nested repositories'));
      expect(doc, contains('host1: `stray`'));
      expect(r['out'], contains('tom_dirty_work --apply'));
      expect(r['hold'], '0');
      expect(r['fleet'], '0');
      expect(r['dry'], '0');
      expect(r['clean'], '0');
    },
  );

  test(
    'BK-FXS-23: fleet_apply - --fleet on a one-host registry: exit 3 and one '
    'document (a question per group, DW-0 above them); --apply carries the '
    'answers out (commit with the message, stash, leave) and records them; '
    'nothing pushed; a clean fleet 0; an unknown mode 2; a host that could '
    'not be scanned 1, named [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
printf 'edit\n' >> "$H/libs/lib/README.md"
printf 'park me\n' > "$H/code/app/park.txt"
printf 'leave me\n' > "$H/forks/fork/leave.txt"
out="$(TOM_WS_ROOT="$H" bash "$DIRTY" --fleet --no-vpn-check 2>&1)"; emit fleet_rc $?; emit fleet "$out"
doc="$(printf '%s\n' "$out" | sed -n 's/^TOM_DIRTY_DECISION_DOC=//p')"
[ -f "$doc" ] || { emit nodoc yes; exit 0; }
emit questions "$(grep '❓ DW-' "$doc" | grep -vc '❓ DW-0 ')"
grep -q '❓ DW-0 ' "$doc" && emit dw0 yes || emit dw0 no
answer "$doc" libs/lib modified "(a) docs: readme note"; emit a1 $?
answer "$doc" code/app new "(b)"; emit a2 $?
out="$(TOM_WS_ROOT="$H" bash "$DIRTY" --apply "$doc" 2>&1)"; emit apply_rc $?; emit apply "$out"
emit subject "$(git -C "$H/libs/lib" log -1 --pretty=%s)"
[ -f "$H/code/app/park.txt" ] && emit parked no || emit parked yes
emit stashes "$(git -C "$H/code/app" stash list)"
[ -f "$H/forks/fork/leave.txt" ] && emit left yes || emit left no
grep -q 'committed 1 path' "$doc" && emit recorded yes || emit recorded no
emit ahead "$(git -C "$H/libs/lib" rev-list --count origin/main..HEAD)"
rm -f "$H/forks/fork/leave.txt" "$H"/ztmp/tom_dirty_work_* 2>/dev/null
git -C "$H/code/app" stash drop -q 2>/dev/null
rm -rf "$H/ztmp"
out="$(TOM_WS_ROOT="$H" bash "$DIRTY" --fleet --no-vpn-check 2>&1)"; emit clean_rc $?; emit clean "$out"
TOM_WS_ROOT="$H" bash "$DIRTY" --nonsense >/dev/null 2>&1; emit usage_rc $?
rm -f "$H/.claude"
out="$(TOM_WS_ROOT="$H" bash "$DIRTY" --fleet --no-vpn-check 2>&1)"; emit unscanned_rc $?; emit unscanned "$out"
''');
      expect(r['fleet_rc'], '3', reason: r['fleet']);
      expect(r.values.containsKey('nodoc'), isFalse, reason: r['fleet']);
      expect(r['questions'], '3');
      expect(r['dw0'], 'yes');
      expect(r['a1'], '0');
      expect(r['a2'], '0');
      expect(r['apply_rc'], '0', reason: r['apply']);
      expect(r['subject'], 'docs: readme note');
      expect(r['parked'], 'yes', reason: 'the stashed file is still there');
      expect(r['stashes'], contains('tom_dirty_work'));
      expect(r['left'], 'yes', reason: 'the unanswered group was touched');
      expect(r['recorded'], 'yes');
      expect(r['ahead'], '1', reason: 'nothing was pushed');
      expect(r['clean_rc'], '0', reason: r['clean']);
      expect(r['usage_rc'], '2');
      expect(r['unscanned_rc'], '1', reason: r['unscanned']);
      expect(r['unscanned'], contains('NOT scanned on host1'));
    },
  );

  test(
    'BK-FXS-24: apply_bare - an (a) answer without a message commits with '
    'the default `chore: commit uncommitted ...` message (the empty message '
    'field of the plan is not swallowed) [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
printf 'edit\n' >> "$H/libs/lib/README.md"
out="$(TOM_WS_ROOT="$H" bash "$DIRTY" --fleet --no-vpn-check 2>&1)"; emit fleet_rc $?
doc="$(printf '%s\n' "$out" | sed -n 's/^TOM_DIRTY_DECISION_DOC=//p')"
answer "$doc" libs/lib modified "(a)"; emit a $?
out="$(TOM_WS_ROOT="$H" bash "$DIRTY" --apply "$doc" 2>&1)"; emit apply_rc $?; emit apply "$out"
emit subject "$(git -C "$H/libs/lib" log -1 --pretty=%s)"
''');
      expect(r['fleet_rc'], '3');
      expect(r['a'], '0');
      expect(r['apply_rc'], '0', reason: r['apply']);
      expect(
        r['subject'],
        startsWith('chore: commit uncommitted modified files in libs/lib on '),
      );
    },
  );

  test(
    'BK-FXS-25: doc - the renderer (dirty_work.py): a question per group and '
    'per repository with several groups, no commit option for a secret-like '
    'path, the not-scanned host and the UNKNOWN row named, --tool used; the '
    'answers become the right actions [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
d="$FX_SCRATCH/doc"; mkdir -p "$d"
now=2000000000 T=$'\t'
{
  echo "mac1${T}DIRTY${T}myroot${T}tom_ai/d4rt${T}generated${T} M${T}3600${T}lib/a.b.dart"
  echo "mac1${T}DIRTY${T}myroot${T}tom_ai/d4rt${T}modified${T} M${T}900000${T}lib/src/x.dart"
  echo "mac1${T}GROUP${T}myroot${T}tom_ai/d4rt${T}generated${T}1${T}3600${T}fpgen"
  echo "mac1${T}GROUP${T}myroot${T}tom_ai/d4rt${T}modified${T}1${T}900000${T}fpmod"
  echo "mac1${T}UNKNOWN${T}myroot${T}scratch/clone"
  echo "mac1${T}SCANNED${T}12"
  echo "linux1${T}DIRTY${T}myroot${T}myroot${T}secret${T}??${T}200000${T}.env"
  echo "linux1${T}GROUP${T}myroot${T}myroot${T}secret${T}1${T}200000${T}fpsec"
  echo "linux1${T}SCANNED${T}12"
} > "$d/scan.tsv"
"$FX_PY" "$RENDER" render --scan "$d/scan.tsv" --out "$d/doc.md" --skill test --tool tom_dirty_work --now "$now" \
  --not-scanned "linux2=offline"; emit render $?
doc="$d/doc.md"; emit doc "$(cat "$doc")"
sec_id="$(grep -o 'dw: id=DW-[0-9]* .*group=secret' "$doc" | grep -o 'DW-[0-9]*' | head -1)"
awk -v id="$sec_id" 'index($0,"❓ " id " ")>0{f=1} f&&/^> - \(a\)/{print "HAS_A"} f&&/^> \*\*Answer/{exit}' "$doc" | grep -q HAS_A && emit secret_a yes || emit secret_a no
answer "$doc" tom_ai/d4rt modified "(a) fix: x.dart edge case"; emit answered $?
plan="$("$FX_PY" "$RENDER" plan --doc "$doc" --unanswered leave)"; emit plan_rc $?
emit commit_mod "$(printf '%s\n' "$plan" | awk -F'\t' '$4=="modified" && $6=="commit"')"
emit gen_not_left "$(printf '%s\n' "$plan" | awk -F'\t' '$4=="generated" && $6!="leave"')"
"$FX_PY" "$RENDER" render --scan "$d/scan.tsv" --out "$d/old.md" --skill test --now "$now"; emit render_old $?
emit old "$(cat "$d/old.md")"
''', tree: false);
      final doc = r['doc'];
      expect(r['render'], '0');
      expect(doc, contains('❓ DW-'));
      expect(doc, contains('❓ DWR-'));
      expect(doc, contains('linux2'));
      expect(doc, contains('mac1: `scratch/clone`'));
      expect(doc, contains('`tom_dirty_work --apply`'));
      expect(r['secret_a'], 'no', reason: 'the secret group offers (a) commit');
      expect(r['answered'], '0');
      expect(r['plan_rc'], '0');
      expect(r['commit_mod'], isNotEmpty);
      expect(r['gen_not_left'], '', reason: 'the unanswered group is left');
      expect(r['render_old'], '0');
      expect(r['old'], contains('`tom_dirty_work --apply`'));
    },
  );

  test(
    'BK-FXS-26: usual_doc - the proposal table first, a group a running todo '
    'owns proposed "leave for <owner>", a row no rule covers NOT COVERED '
    '(counted), DW-0, the ignored and stamp bullets; covered exits 1 with a '
    'row not covered, 0 when every row is owned; DW-0 (a) gives every group '
    'its proposal [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
d="$FX_SCRATCH/usual_doc"; mkdir -p "$d"
now=2000000000 T=$'\t'
{
  echo "mac1${T}DIRTY${T}myroot${T}tom_ai/d4rt${T}modified${T} M${T}900${T}lib/src/x.dart"
  echo "mac1${T}GROUP${T}myroot${T}tom_ai/d4rt${T}modified${T}1${T}900${T}fpmod"
  echo "mac1${T}OWNER${T}myroot${T}tom_ai/d4rt${T}modified${T}q/t1_abcd-x (lease)"
  echo "mac1${T}DIRTY${T}myroot${T}tom_ai/kit${T}new${T}??${T}900${T}notes.txt"
  echo "mac1${T}GROUP${T}myroot${T}tom_ai/kit${T}new${T}1${T}900${T}fpnew"
  echo "mac1${T}IGNORED${T}myroot${T}tom_ai/kit${T}testlog/${T}4"
  echo "mac1${T}STAMP${T}myroot${T}myroot${T}.tom/json-schema/ai/.generated-by"
  echo "mac1${T}SCANNED${T}3"
} > "$d/scan.tsv"
"$FX_PY" "$RENDER" render --scan "$d/scan.tsv" --out "$d/doc.md" --skill test --tool tom_dirty_work --now "$now"; emit render $?
doc="$d/doc.md"; emit doc "$(cat "$doc")"
emit table_l "$(grep -n '^| Rule | Host |' "$doc" | cut -d: -f1)"
emit first_q "$(grep -n '❓ DW-' "$doc" | head -1 | cut -d: -f1)"
out="$("$FX_PY" "$RENDER" covered --scan "$d/scan.tsv")"; emit covered_rc $?; emit covered "$out"
grep -v 'tom_ai/kit' "$d/scan.tsv" > "$d/owned.tsv"
"$FX_PY" "$RENDER" covered --scan "$d/owned.tsv" >/dev/null; emit owned_rc $?
"$FX_PY" - "$doc" <<'PYEOF2'
import sys
p = sys.argv[1]
t = open(p, encoding="utf-8").read().split("\n")
cur = None
for i, l in enumerate(t):
    if l.startswith("> **❓ "):
        cur = l.split()[2]
    if l.startswith("> **Answer:**") and cur == "DW-0":
        t[i] = "> **Answer:** (a)"
open(p, "w", encoding="utf-8").write("\n".join(t))
PYEOF2
plan="$("$FX_PY" "$RENDER" plan --doc "$doc" --unanswered leave)"; emit plan_rc $?
emit owned_left "$(printf '%s\n' "$plan" | awk -F'\t' '$3=="tom_ai/d4rt" && $4=="modified" && $6=="leave"')"
emit ownerless "$(printf '%s\n' "$plan" | awk -F'\t' '$3=="tom_ai/kit" && $4=="new"')"
''', tree: false);
      final doc = r['doc'];
      final docLines = doc.split('\n');
      bool line(String pattern) =>
          docLines.any((l) => RegExp(pattern).hasMatch(l));
      expect(r['render'], '0');
      expect(r['table_l'], isNotEmpty, reason: 'no proposal table');
      expect(doc, contains('❓ DW-0 '));
      expect(
        int.parse(r['table_l']),
        lessThan(int.parse(r['first_q'])),
        reason: 'the table is on top',
      );
      expect(
        line(r'^\| .*NOT COVERED.* \| mac1 \| `myroot › tom_ai/kit` \|'),
        isTrue,
      );
      expect(
        line(
          r'^\| 4 .* \| mac1 \| `myroot › tom_ai/d4rt` \| .* \| \(c\) leave '
          r'for q/t1_abcd-x \(lease\) \|',
        ),
        isTrue,
      );
      expect(doc, contains('1 row(s) NOT COVERED'));
      expect(
        line(r'Never tracked.*`tom_ai/kit` testlog/ \(4 file\(s\)\)'),
        isTrue,
      );
      expect(line(r'stamp-only change.*\.generated-by'), isTrue);
      expect(r['covered_rc'], '1');
      expect(
        r['covered'].split('\n'),
        contains(startsWith('NOT COVERED  mac1  myroot › tom_ai/kit')),
      );
      expect(r['owned_rc'], '0');
      expect(r['plan_rc'], '0');
      expect(r['owned_left'], isNotEmpty);
      expect(r['ownerless'], isNotEmpty);
    },
  );

  /// The usual rules of the scan need a buildkit with `:skill-dirty-scan
  /// --repair`; a case without one says so (the shell file skipped it).
  const usualBuildkit = r'''
usual_buildkit() {
  local bk
  bk="$(env TOM_WS_ROOT="$H" bash -c 'source "$1/_lib/repos_lib.sh"; tom_buildkit_bin' _ "$FX_SKILLS" 2>/dev/null)" || return 1
  "$bk" :skill-dirty-scan --help 2>/dev/null | grep -q -- '--repair'
}
usual_buildkit || { emit skipped yes; exit 0; }
own_todo() {
  ln -s state/_ai "$H/_ai" 2>/dev/null; printf '/_ai\n' >> "$H/.git/info/exclude"
  mkdir -p "$H/state/_ai/quests/q"
  cat > "$H/state/_ai/quests/q/todos.q.todo.yaml" <<EOF
todos:
  - id: t1_abcd-x
    title: the running todo
    status: in-progress
    scope:
      projects: [$1]
EOF
}
''';

  test(
    'BK-FXS-27: usual_scan - the scan takes rules 1, 3 and 4: untracked '
    'files in testlog/ an IGNORED row and the .gitignore repaired in a '
    'commit of its own; a stamp-only .generated-by a STAMP row; a group an '
    'in-progress todo owns an OWNER row [2027-01-02]',
    skip: skip,
    () async {
      final r = await run('''
$usualBuildkit
printf 'name: lib\\n' > "\$H/libs/lib/pubspec.yaml"
mkdir -p "\$H/libs/lib/.tom/s"; printf '{"build": "1", "schemas": 2}\\n' > "\$H/libs/lib/.tom/s/.generated-by"
git -C "\$H/libs/lib" add pubspec.yaml .tom/s/.generated-by && git -C "\$H/libs/lib" commit -qm "stamp"; emit setup \$?
printf '{"build": "2", "schemas": 2}\\n' > "\$H/libs/lib/.tom/s/.generated-by"
mkdir -p "\$H/code/app/testlog"; printf 'log\\n' > "\$H/code/app/testlog/run.csv"
printf 'edit\\n' >> "\$H/libs/lib/README.md"
own_todo lib
s="\$(TOM_WS_ROOT="\$H" bash "\$DIRTY" --scan 2>/dev/null)"
emit testlog_q "\$(printf '%s\\n' "\$s" | awk -F'\\t' '\$1=="DIRTY" && \$7 ~ /testlog/')"
emit stamp_q "\$(printf '%s\\n' "\$s" | awk -F'\\t' '\$1=="DIRTY" && \$7 ~ /generated-by/')"
emit stamp "\$(printf '%s\\n' "\$s" | awk -F'\\t' '\$1=="STAMP" && \$3=="libs/lib" && \$4==".tom/s/.generated-by"')"
emit owner "\$(printf '%s\\n' "\$s" | awk -F'\\t' '\$1=="OWNER" && \$3=="libs/lib" && \$4=="modified" && \$5 ~ /q\\/t1_abcd-x/')"
grep -qx 'testlog/' "\$H/code/app/.gitignore" 2>/dev/null && emit ignored yes || emit ignored no
emit repair_files "\$(git -C "\$H/code/app" show --name-only --format= HEAD)"
emit repair_msg "\$(git -C "\$H/code/app" log -1 --format=%s)"
s="\$(TOM_WS_ROOT="\$H" bash "\$DIRTY" --scan 2>/dev/null)"
emit ignored_rows "\$(printf '%s\\n' "\$s" | awk -F'\\t' '\$1=="IGNORED"')"
''');
      if (r.values.containsKey('skipped')) {
        markTestSkipped(
          'this buildkit has no :skill-dirty-scan --repair (tom_pull_binaries)',
        );
        return;
      }
      expect(r['setup'], '0');
      expect(r['testlog_q'], '', reason: 'a testlog file is a question');
      expect(r['stamp_q'], '', reason: 'a stamp-only .generated-by is asked');
      expect(r['stamp'], isNotEmpty);
      expect(r['owner'], isNotEmpty);
      expect(r['ignored'], 'yes');
      expect(r['repair_files'], '.gitignore');
      expect(
        r['repair_msg'],
        startsWith('gitignore testlog/ (the usual rules)'),
      );
      expect(r['ignored_rows'], '');
    },
  );

  test(
    'BK-FXS-28: usual_local - --dirty=usual in a lone run: every group owned '
    'by a running todo goes on (0) and prints the table; a group none covers '
    'stops with 3 and the document, the row NOT COVERED [2027-01-02]',
    skip: skip,
    () async {
      final r = await run('''
$usualBuildkit
printf 'name: lib\\n' > "\$H/libs/lib/pubspec.yaml"
git -C "\$H/libs/lib" add pubspec.yaml && git -C "\$H/libs/lib" commit -qm "pubspec"; emit setup \$?
printf 'edit\\n' >> "\$H/libs/lib/README.md"
own_todo lib
out="\$(env TOM_WS_ROOT="\$H" bash -c "\$pre" _ "\$FX_SKILLS" tom_dw_local_preflight tom_x_stub usual 2>&1)"; emit owned_rc \$?; emit owned "\$out"
printf 'x\\n' >> "\$H/code/app/README.md"
out="\$(env TOM_WS_ROOT="\$H" bash -c "\$pre" _ "\$FX_SKILLS" tom_dw_local_preflight tom_x_stub usual 2>&1)"; emit free_rc \$?
doc="\$(printf '%s\\n' "\$out" | sed -n 's/^TOM_DIRTY_DECISION_DOC=//p')"
[ -f "\$doc" ] && emit doc "\$(cat "\$doc")" || emit doc ""
''');
      if (r.values.containsKey('skipped')) {
        markTestSkipped(
          'this buildkit has no :skill-dirty-scan --repair (tom_pull_binaries)',
        );
        return;
      }
      expect(r['setup'], '0');
      expect(r['owned_rc'], '0', reason: r['owned']);
      expect(r['owned'], isNot(contains('TOM_DIRTY_DECISION_DOC=')));
      expect(r['owned'], contains('leave for q/t1_abcd-x'));
      expect(r['free_rc'], '3');
      expect(r['doc'], isNotEmpty);
      expect(
        r['doc']
            .split('\n')
            .any(
              (l) =>
                  RegExp(r'NOT COVERED.* \| `host1 › code/app` \|').hasMatch(l),
            ),
        isTrue,
      );
    },
  );
}

/// [s] single-quoted for bash.
String _q(String s) => "'${s.replaceAll("'", r"'\''")}'";
