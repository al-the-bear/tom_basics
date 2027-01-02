/// The fleet fixture `test_pull_reconcile_rules.sh`, ported (al_the_bear
/// 05a_wst1a2e): the rules for pull and reconcile (repo_skills.md § 2.4),
/// each on a fresh fleet, the real skills. The fleets are [SkillHosts]: the
/// skills on every host, a registry (driver host1), a stand-in ssh that runs
/// a peer's command in that host's tree here. A case's steps run in bash as
/// the shell file wrote them; the assertions are here.
///
/// Test IDs: BK-FXP-12..19.
@TestOn('posix')
// The skills run as processes, a fleet run over several hosts: slow on a
// loaded host.
@Timeout(Duration(minutes: 30))
@Tags(['fleet-fixture'])
library;

import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';
import 'helpers/fleet_hosts.dart';

const _helpers = r'''
PULL="$FX_SKILLS/tom_pull_code/tom_pull_code.sh"
RECONCILE="$FX_SKILLS/tom_reconcile_code/tom_reconcile_code.sh"
FULL_PULL="$FX_SKILLS/tom_full_pull_code/tom_full_pull_code.sh"
DIRTY="$FX_SKILLS/tom_dirty_work/tom_dirty_work.sh"
OUT="$FX_SCRATCH/out"
on() { local h="$1"; shift; (cd "$h" && TOM_WS_ROOT="$h" "$@") > "$OUT" 2>&1; }
peer_pull() { local h="$1"; shift; on "$h" env TOM_FR_FLEET_RUN=1 TOM_FR_ROLE=peer bash "$PULL" --dirty=hold "$@"; }
head_of() { git -C "$1" rev-parse HEAD; }
origin_of() { git -C "$FIXTURE_REMOTES/$1.git" rev-parse "refs/heads/${2:-main}"; }
doc_of() { sed -n 's/^TOM_DIRTY_DECISION_DOC=//p' "$OUT" | tail -1; }
answer() { # answer <doc> <question id> <text>
  "$FX_PY" - "$1" "$2" "$3" <<'PYEOF'
import re, sys
p, qid, text = sys.argv[1:4]
lines = open(p, encoding="utf-8").read().split("\n")
cur, done = None, False
for i, line in enumerate(lines):
    m = re.match(r"^> \*\*❓ (DW[RCU]?-\d+) ", line)
    if m:
        cur = m.group(1)
    if line.startswith("> **Answer:**") and cur == qid:
        lines[i] = "> **Answer:** " + text; done = True
open(p, "w", encoding="utf-8").write("\n".join(lines))
sys.exit(0 if done else 1)
PYEOF
}
VERS="lib/app.versioner.dart"
''';

void main() {
  final skip = skipWithout('buildkit') ?? pythonSkip;

  /// A fresh fleet of [hosts] hosts and the case's [script] on it.
  Future<SkillProbe> run(String script, {int hosts = 2}) async {
    final scratch = FleetScratch.create('pull_rules');
    final git = HermeticGit.create(scratch);
    final h = await SkillHosts.create(scratch, git, hosts: hosts);
    return probeFleet(
      h.fleet,
      git,
      'HOSTS=${_q(h.hostsDir)}\n$_helpers\n$script',
      extra: {...h.env(), 'FX_PY': skillPython!},
    );
  }

  tearDownAll(FixtureShapes.dispose);

  test(
    'BK-FXP-12: artefact (rule 4) - a peer\'s modified version stamp is put '
    'back before the pull; the incoming change to the file arrives, the '
    'tree clean, the output says so [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
printf 'const buildNumber = 2;\n' > "$H2/code/app/$VERS" && git -C "$H2/code/app" commit -q -am "app: build 2" && git -C "$H2/code/app" push -q origin HEAD:main
printf 'const buildNumber = 99;\n' > "$H1/code/app/$VERS"
peer_pull "$H1"; emit rc $?; emit out "$(cat "$OUT")"
emit head "$(head_of "$H1/code/app")"; emit origin "$(origin_of app)"
emit status "$(git -C "$H1/code/app" status --porcelain --untracked-files=no)"
emit stamp "$(cat "$H1/code/app/$VERS")"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['head'], r['origin']);
      expect(r['status'], '');
      expect(r['stamp'], contains('buildNumber = 2'));
      expect(r['out'], contains('build artefact(s) put back'));
    },
  );

  test(
    'BK-FXP-13: dropped (rule 4) - a peer\'s local commit holding only a '
    'build artefact, on no remote, is dropped (refs/tom/dropped/ keeps it); '
    'the peer ends on origin [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
cf "$H2/code/app" remote.txt "remote" "app: remote" && git -C "$H2/code/app" push -q origin HEAD:main
printf 'const buildNumber = 7;\n' > "$H1/code/app/$VERS" && git -C "$H1/code/app" commit -q -am "binaries build: what it wrote"
emit stamp "$(head_of "$H1/code/app")"
peer_pull "$H1"; emit rc $?; emit out "$(cat "$OUT")"
emit head "$(head_of "$H1/code/app")"; emit origin "$(origin_of app)"
emit dropped "$(git -C "$H1/code/app" for-each-ref --format='%(objectname)' refs/tom/dropped/)"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['head'], r['origin']);
      expect(r['dropped'].split('\n'), contains(r['stamp']));
      expect(r['out'], contains('only build artefacts dropped'));
    },
  );

  test(
    'BK-FXP-14: target (rule 3) - with --targets a peer\'s pull and a peer\'s '
    'reconcile take the recorded commit, not the later one origin holds; a '
    'repository not in the file takes origin and is named [2027-01-02]',
    skip: skip,
    () async {
      const setup = r'''
cf "$H2/libs/lib" t1.txt "one" "lib: t1" && git -C "$H2/libs/lib" push -q origin HEAD:main
t1="$(head_of "$H2/libs/lib")"; emit t1 "$t1"
cf "$H2/libs/lib" t2.txt "two" "lib: t2 (later)" && git -C "$H2/libs/lib" push -q origin HEAD:main
mkdir -p "$H1/ztmp"; printf 'libs/lib\t%s\n' "$t1" > "$H1/ztmp/targets.tsv"
''';
      final pull = await run('''
$setup
peer_pull "\$H1" --targets=ztmp/targets.tsv; emit rc \$?; emit out "\$(cat "\$OUT")"
emit head "\$(head_of "\$H1/libs/lib")"
''');
      expect(pull['rc'], '0', reason: pull['out']);
      expect(pull['head'], pull['t1']);
      expect(pull['out'], contains('not in the target'));
      final recon = await run('''
$setup
on "\$H1" env TOM_FR_FLEET_RUN=1 TOM_FR_ROLE=peer bash "\$RECONCILE" --dirty=hold --targets=ztmp/targets.tsv; emit rc \$?; emit out "\$(cat "\$OUT")"
emit head "\$(head_of "\$H1/libs/lib")"
''');
      expect(recon['rc'], '0', reason: recon['out']);
      expect(recon['head'], recon['t1']);
    },
  );

  test(
    'BK-FXP-15: ask (rule 6) - a lone pull finding an uncommitted real '
    'change and an unpushed commit with real changes stops with 3 and one '
    'document asking group by group, nothing pulled; --apply pushes the '
    'commit answered (a); --dirty=hold pulls around the change [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
cf "$H2/libs/lib" r.txt "remote" "lib: remote" && git -C "$H2/libs/lib" push -q origin HEAD:main
printf 'edit\n' >> "$H1/libs/lib/README.md"
cf "$H1/code/app" mine.txt "mine" "app: mine, not pushed"
before="$(head_of "$H1/libs/lib")"
on "$H1" bash "$PULL"; emit rc $?; emit out "$(cat "$OUT")"
doc="$(doc_of)"
[ -f "$doc" ] && emit doc "$(cat "$doc")" || emit doc ""
[ "$(head_of "$H1/libs/lib")" = "$before" ] && emit unpulled yes || emit unpulled no
answer "$doc" DWU-1 "(a)" && on "$H1" bash "$DIRTY" --apply "$doc"; emit apply_rc $?; emit apply "$(cat "$OUT")"
emit app "$(head_of "$H1/code/app")"; emit app_origin "$(git -C "$FIXTURE_REMOTES/app.git" rev-parse main)"
on "$H1" bash "$PULL" --dirty=hold; emit hold_rc $?; emit hold "$(cat "$OUT")"
emit lib_log "$(git -C "$H1/libs/lib" log --format=%s)"
emit readme "$(cat "$H1/libs/lib/README.md")"
''');
      final doc = r['doc'];
      expect(r['rc'], '3', reason: r['out']);
      expect(doc, isNotEmpty, reason: 'a decision document is named');
      expect(doc, contains('❓ DW-1 '));
      expect(doc, contains('libs/lib'));
      expect(doc, contains('❓ DWU-1 '));
      expect(doc, contains('app: mine, not pushed'));
      expect(r['unpulled'], 'yes');
      expect(r['apply_rc'], '0', reason: r['apply']);
      expect(r['app'], r['app_origin']);
      expect(r['hold_rc'], '0', reason: r['hold']);
      expect(r['lib_log'].split('\n'), contains('lib: remote'));
      expect(r['readme'], contains('edit'));
    },
  );

  test(
    'BK-FXP-16: untracked (rule 8) - an untracked file is reported, the pull '
    'goes on, the file stays untracked [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
cf "$H2/libs/lib" r.txt "remote" "lib: remote" && git -C "$H2/libs/lib" push -q origin HEAD:main
printf 'scratch\n' > "$H1/libs/lib/scratch.txt"
on "$H1" bash "$PULL"; emit rc $?; emit out "$(cat "$OUT")"
emit head "$(head_of "$H1/libs/lib")"; emit origin "$(origin_of lib)"
emit status "$(git -C "$H1/libs/lib" status --porcelain scratch.txt)"
''');
      expect(r['rc'], '0', reason: r['out']);
      expect(r['out'], contains('untracked file(s) that are not ignored'));
      expect(r['head'], r['origin']);
      expect(r['status'], '?? scratch.txt');
    },
  );

  test(
    'BK-FXP-17: conflict (rule 5) - a conflict of real changes is aborted '
    '(nothing changed) and put into the decision document (exit 3, the '
    'TOM_CONFLICT line); answered (a), --apply merges it with the incoming '
    'side; code/app still pulled [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
cf "$H2/libs/lib" g.txt "remote" "lib: remote g" && git -C "$H2/libs/lib" push -q origin HEAD:main
cf "$H2/code/app" a.txt "remote app" "app: remote" && git -C "$H2/code/app" push -q origin HEAD:main
cf "$H1/libs/lib" g.txt "local" "lib: local g"; mine="$(head_of "$H1/libs/lib")"
on "$H1" bash "$PULL" --dirty=hold; emit rc $?; emit out "$(cat "$OUT")"
doc="$(doc_of)"
[ -f "$doc" ] && emit doc "$(cat "$doc")" || emit doc ""
{ [ "$(head_of "$H1/libs/lib")" = "$mine" ] && ! [ -e "$H1/libs/lib/.git/MERGE_HEAD" ]; } && emit untouched yes || emit untouched no
emit app "$(head_of "$H1/code/app")"; emit app_origin "$(origin_of app)"
answer "$doc" DWC-1 "(a)" && on "$H1" bash "$DIRTY" --apply "$doc"; emit apply_rc $?; emit apply "$(cat "$OUT")"
emit g "$(cat "$H1/libs/lib/g.txt")"
git -C "$H1/libs/lib" merge-base --is-ancestor "$mine" HEAD && git -C "$H1/libs/lib" merge-base --is-ancestor "$(origin_of lib)" HEAD && emit merged yes || emit merged no
''');
      expect(r['rc'], '3', reason: r['out']);
      expect(
        r['out']
            .split('\n')
            .any((l) => l.startsWith('TOM_CONFLICT\tlibs/lib\tg.txt\t')),
        isTrue,
      );
      expect(r['untouched'], 'yes');
      expect(r['doc'], contains('❓ DWC-1 '));
      expect(r['doc'], contains('g.txt'));
      expect(r['app'], r['app_origin']);
      expect(r['apply_rc'], '0', reason: r['apply']);
      expect(r['g'], 'remote');
      expect(r['merged'], 'yes');
    },
  );

  test(
    'BK-FXP-18: leases (rule 11) - lease_probe.py names the host of an '
    'active lease and leaves out a stale one; busy_probe.sh names a running '
    'binaries build and ends with PROBED [2027-01-02]',
    skip: skip,
    () async {
      final r = await probeSkillLib(
        r'''
OUT="$FX_SCRATCH/out"; L="$FX_SCRATCH/leases"
mkdir -p "$L/.tom" && git init -q --bare "$L/remote.git" && git init -q "$L/repo"
git -C "$L/repo" commit -q --allow-empty -m init && git -C "$L/repo" remote add origin "$L/remote.git"
printf 'version: 1\ndriver: host1\nhosts:\n  - id: host1\n    hostnames: ["fixture-host1"]\n  - id: host2\n    hostnames: ["fixture-host2"]\n' > "$L/.tom/fleet.yaml"
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
msg="{\"format\":1,\"leases\":[{\"id\":\"a\",\"resources\":[\"git://x/y/z\"],\"purpose\":\"work\",\"holder\":{\"machine\":\"fixture-host2.local\",\"window\":\"w\",\"quest\":\"q\",\"run\":\"r1\",\"todo\":\"t1\"},\"claimedAt\":\"$now\",\"renewedAt\":\"$now\"},{\"id\":\"b\",\"resources\":[\"git://x/y/z\"],\"purpose\":\"work\",\"holder\":{\"machine\":\"fixture-host1\",\"window\":\"w\",\"quest\":\"q\",\"run\":\"old\"},\"claimedAt\":\"2020-01-01T00:00:00Z\",\"renewedAt\":\"2020-01-01T00:00:00Z\"}]}"
tree="$(git -C "$L/repo" hash-object -t tree -w /dev/null 2>/dev/null || git -C "$L/repo" mktree </dev/null)"
c="$(printf '%s' "$msg" | git -C "$L/repo" commit-tree "$tree")"
git -C "$L/repo" push -q origin "$c:refs/tom-leases/table"
"$FX_PY" "$FX_LIB/lease_probe.py" --root "$L" "$L/repo" > "$OUT" 2>&1
emit leases "$(cat "$OUT")"
(exec -a build_binaries.sh sleep 30) &
bpid=$!
sleep 1
bash "$FX_LIB/busy_probe.sh" > "$OUT" 2>&1
kill "$bpid" 2>/dev/null; wait "$bpid" 2>/dev/null
emit bpid "$bpid"; emit busy "$(cat "$OUT")"
''',
        lib: null,
        extra: {'FX_PY': skillPython!},
      );
      expect(
        r['leases']
            .split('\n')
            .any(
              (l) => l.startsWith(
                'LEASE\thost2\tfixture-host2.local\trepo\tq/r1\tt1\t',
              ),
            ),
        isTrue,
        reason: r['leases'],
      );
      expect(r['leases'], isNot(contains('q/old')));
      expect(
        r['busy']
            .split('\n')
            .any((l) => l.startsWith('BUSY\t${r['bpid']}\tbuild_binaries.sh')),
        isTrue,
        reason: r['busy'],
      );
      expect(r['busy'].split('\n'), contains('PROBED'));
    },
  );

  test(
    'BK-FXP-19: fleet (rules 3, 5, 9) - tom_full_pull_code on three hosts '
    'takes the driver\'s committed state (not a later commit on origin) to '
    'both peers in one pass, the driver not pulled; both peers\' conflicts '
    'in ONE document, their repositories untouched; the report names the '
    'driver as the source [2027-01-02]',
    skip: skip,
    () async {
      final r = await run(r'''
cf "$H1/libs/lib" d.txt "driver" "lib: the driver's" && git -C "$H1/libs/lib" push -q origin HEAD:main
driver_lib="$(head_of "$H1/libs/lib")"; emit driver_lib "$driver_lib"
git clone -q "$FIXTURE_REMOTES/lib.git" "$FX_SCRATCH/later" && cf "$FX_SCRATCH/later" later.txt "later" "lib: later" && git -C "$FX_SCRATCH/later" push -q origin HEAD:main
cf "$H1/code/app" c.txt "driver" "app: the driver's" && git -C "$H1/code/app" push -q origin HEAD:main
cf "$H2/code/app" c.txt "host2" "app: host2's"; emit m2 "$(head_of "$H2/code/app")"
cf "$H3/code/app" c.txt "host3" "app: host3's"; emit m3 "$(head_of "$H3/code/app")"
on "$H1" env FIXTURE_SSH_HOSTS="$HOSTS" bash "$FULL_PULL" --no-vpn-check --dirty=hold; emit rc $?; emit out "$(cat "$OUT")"
doc="$(doc_of)"
[ -f "$doc" ] && emit doc "$(cat "$doc")" || emit doc ""
emit h1 "$(head_of "$H1/libs/lib")"; emit h2 "$(head_of "$H2/libs/lib")"; emit h3 "$(head_of "$H3/libs/lib")"
emit a2 "$(head_of "$H2/code/app")"; emit a3 "$(head_of "$H3/code/app")"
''', hosts: 3);
      final doc = r['doc'];
      expect(r['rc'], '3', reason: r['out']);
      expect(r['h2'], r['driver_lib']);
      expect(r['h3'], r['driver_lib']);
      expect(r['h1'], r['driver_lib'], reason: 'the driver was not pulled');
      expect(
        doc.split('\n').where((l) => l.contains('❓ DWC-')),
        hasLength(2),
        reason: doc,
      );
      expect(doc.split('\n'), contains(startsWith('## host2')));
      expect(doc.split('\n'), contains(startsWith('## host3')));
      expect(r['a2'], r['m2']);
      expect(r['a3'], r['m3']);
      expect(
        RegExp(r'host1 +local +source').hasMatch(r['out']),
        isTrue,
        reason: r['out'],
      );
    },
  );
}

/// [s] single-quoted for bash.
String _q(String s) => "'${s.replaceAll("'", r"'\''")}'";
