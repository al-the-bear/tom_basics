/// The fleet fixture `test_stash_triage.sh`, ported (al_the_bear
/// 05a_wst1a2d): `tom_stash_triage` on the two judgements that matter -
/// which stashes carry nothing (and may be dropped), and which carry
/// something (and must not be). The judgements are stash_triage_lib.sh's;
/// the walk over repos.yaml is the skill's.
///
/// One repository holds the four stashes of cases BK-FXS-29..35 (built in
/// setUpAll, in the shell file's order: already landed, unique work,
/// conflicting, untracked only); the drop, the content axis and the walk
/// each have their own repository or fleet. The sandbox is the root of the
/// `--repo` runs (its `.tom/machine_id` and fleet.yaml).
///
/// Test IDs: BK-FXS-29..40.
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
  late Directory sandbox;
  late HermeticGit git;

  /// stash_triage_lib.sh in the sandbox (`$S` the sandbox, `$REPO` the
  /// shared repository, `_class_of <message>` the class of a stash).
  Future<SkillProbe> lib(String script) => probeSkillLib(
    'S=${_q(sandbox.path)}; REPO="\$S/repo"\n'
    r'''
_sha_of() { git -C "$1" stash list --format='%H %gs' | awk -v m="$2" 'index($0, m) {print $1; exit}'; }
_class_of() {
  local sha p; sha="$(_sha_of "$REPO" "$1")"
  [[ -z "$sha" ]] && { printf 'MISSING'; return 0; }
  p="$FX_SCRATCH/probe.patch"
  _tst_patch "$REPO" "$sha" > "$p" 2>/dev/null
  _tst_classify "$REPO" "$p"
}
'''
    '$script',
    lib: 'stash_triage_lib.sh',
    git: git,
  );

  setUpAll(() async {
    if (fleetSkip != null) return;
    sandbox = FleetScratch.create('stash_triage');
    git = HermeticGit.create(sandbox);
    File(p.join(sandbox.path, '.tom', 'machine_id'))
      ..createSync(recursive: true)
      ..writeAsStringSync('host1\n');
    writeFleetYaml(sandbox.path, 'host1', [
      (
        id: 'host1',
        ssh: null,
        root: sandbox.path,
        shell: 'bash',
        ai: true,
        build: null,
        platform: null,
      ),
    ]);
    final r = await lib(r'''
git init -q "$REPO"
git -C "$REPO" config user.email fixture@example.com
git -C "$REPO" config user.name fixture
printf 'base\n' > "$REPO/tracked.txt"
printf 'other\n' > "$REPO/other.txt"
git -C "$REPO" add . && git -C "$REPO" commit -q -m base
# already-upstream: stash a change, then land the SAME content by another route.
printf 'base\nlanded\n' > "$REPO/tracked.txt"
git -C "$REPO" stash push -q -m "already-upstream" tracked.txt
printf 'base\nlanded\n' > "$REPO/tracked.txt"
git -C "$REPO" commit -q -am "landed by another route"
# applies-cleanly: work this tree does not have.
printf 'other\nunique local work\n' > "$REPO/other.txt"
git -C "$REPO" stash push -q -m "applies-cleanly" other.txt
# conflicts: stash a change, then move the same lines elsewhere (own file).
printf 'third\n' > "$REPO/third.txt"
git -C "$REPO" add third.txt && git -C "$REPO" commit -q -m third
printf 'third\nstashed variant\n' > "$REPO/third.txt"
git -C "$REPO" stash push -q -m "conflicts" third.txt
printf 'third\nTOTALLY DIFFERENT\n' > "$REPO/third.txt"
git -C "$REPO" commit -q -am "divergent change"
# untracked-only: nothing but a new file, stashed with -u.
printf 'brand new\n' > "$REPO/untracked_only.txt"
git -C "$REPO" stash push -q -u -m "untracked-only"
emit stashes "$(git -C "$REPO" stash list | wc -l | tr -d ' ')"
''');
    expect(r['stashes'], '4', reason: r.output);
  });
  tearDownAll(FixtureShapes.dispose);

  Future<String> classOf(String message) async =>
      (await lib('emit c "\$(_class_of $message)"'))['c'];
  Future<bool> droppable(String cls) async =>
      (await lib('_tst_droppable $cls; emit rc \$?'))['rc'] == '0';

  test(
    'BK-FXS-29: already-upstream - a stash whose change was later committed '
    'by another route reverse-applies: droppable, nothing would be lost '
    '[2027-01-02]',
    skip: fleetSkip,
    () async => expect(await classOf('already-upstream'), 'already-upstream'),
  );

  test(
    'BK-FXS-30: applies-cleanly - work the tree does NOT have is never '
    'droppable [2027-01-02]',
    skip: fleetSkip,
    () async {
      final c = await classOf('applies-cleanly');
      expect(c, 'applies-cleanly');
      expect(await droppable(c), isFalse);
    },
  );

  test(
    'BK-FXS-31: conflicts - a stash whose file changed incompatibly is '
    'conflicts: undeterminable from here, not droppable [2027-01-02]',
    skip: fleetSkip,
    () async {
      final c = await classOf('conflicts');
      expect(c, 'conflicts');
      expect(await droppable(c), isFalse);
    },
  );

  test(
    'BK-FXS-32: the rule - already-upstream requires reverse to apply AND '
    'forward to fail [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await lib(r'''
bad=""
for m in already-upstream applies-cleanly conflicts; do
  sha="$(_sha_of "$REPO" "$m")"
  _tst_patch "$REPO" "$sha" > "$FX_SCRATCH/rule.patch" 2>/dev/null
  f=1; rv=1
  git -C "$REPO" apply --check    "$FX_SCRATCH/rule.patch" >/dev/null 2>&1 && f=0
  git -C "$REPO" apply --check -R "$FX_SCRATCH/rule.patch" >/dev/null 2>&1 && rv=0
  c="$(_tst_classify "$REPO" "$FX_SCRATCH/rule.patch")"
  if [[ "$c" == "already-upstream" && ( $rv -ne 0 || $f -eq 0 ) ]]; then bad="$bad $m(fwd=$f rev=$rv)"; fi
done
emit bad "$bad"
''');
      expect(r['bad'], '', reason: 'classified already-upstream wrongly');
    },
  );

  test(
    'BK-FXS-33: untracked-only - a stash made with -u whose content is '
    'untracked files is not read as empty [2027-01-02]',
    skip: fleetSkip,
    () async => expect(
      await classOf('untracked-only'),
      isNot(anyOf('empty', 'MISSING')),
    ),
  );

  group('a bare run', () {
    late String before;
    late String export;
    setUpAll(() async {
      if (fleetSkip != null) return;
      export = p.join(sandbox.path, 'export');
      final r = await lib('''
emit before "\$(git -C "\$REPO" stash list | wc -l | tr -d ' ')"
TOM_WS_ROOT="\$S" bash "\$FX_SKILLS/tom_stash_triage/tom_stash_triage.sh" --repo "\$REPO" --export ${_q(export)} --quiet >"\$S/report.txt" 2>&1
emit after "\$(git -C "\$REPO" stash list | wc -l | tr -d ' ')"
''');
      before = r['before'];
      expect(r['after'], before, reason: 'a bare run dropped a stash');
    });

    test(
      'BK-FXS-34: no-drop-default - a bare run drops nothing [2027-01-02]',
      skip: fleetSkip,
      () => expect(before, '4'),
    );

    test(
      'BK-FXS-35: export-first - every stash\'s patch is written '
      '[2027-01-02]',
      skip: fleetSkip,
      () => expect(
        Directory(export)
            .listSync()
            .where((e) => e.path.endsWith('.patch'))
            .length
            .toString(),
        before,
      ),
    );
  });

  test(
    'BK-FXS-36: drop-by-sha - --drop-upstream in one run removes the '
    'droppable stash and nothing else, resolved by sha before any drop '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await lib(r'''
REPO2="$S/repo2"
git init -q "$REPO2"
git -C "$REPO2" config user.email fixture@example.com
git -C "$REPO2" config user.name fixture
printf 'a\n' > "$REPO2/a.txt"; printf 'b\n' > "$REPO2/b.txt"
git -C "$REPO2" add . && git -C "$REPO2" commit -q -m base
printf 'a\nlanded\n' > "$REPO2/a.txt"
git -C "$REPO2" stash push -q -m "drop-me" a.txt
printf 'a\nlanded\n' > "$REPO2/a.txt"
git -C "$REPO2" commit -q -am "landed by another route"
printf 'b\nunique\n' > "$REPO2/b.txt"
git -C "$REPO2" stash push -q -m "keep-me" b.txt
TOM_WS_ROOT="$S" bash "$FX_SKILLS/tom_stash_triage/tom_stash_triage.sh" --repo "$REPO2" --export "$S/export2" --drop-upstream --quiet >"$S/report2.txt" 2>&1
emit left "$(git -C "$REPO2" stash list --format='%gs' | tr '\n' ' ')"
''');
      expect(r['left'], contains('keep-me'));
      expect(r['left'], isNot(contains('drop-me')));
    },
  );

  group('the content axis', () {
    setUpAll(() async {
      if (fleetSkip != null) return;
      final r = await lib(r'''
REPO4="$S/repo4"
git init -q "$REPO4"
git -C "$REPO4" config user.email fixture@example.com
git -C "$REPO4" config user.name fixture
mkdir -p "$REPO4/quests/demo/history" "$REPO4/lib"
printf 'a\n'      > "$REPO4/quests/demo/live-trail.md"
printf 'b\n'      > "$REPO4/quests/demo/history/history.json"
printf 'v1\n'     > "$REPO4/lib/thing.versioner.dart"
printf 'x\n'      > "$REPO4/pubspec.lock"
printf 'void f() {\n  return;\n}\n' > "$REPO4/lib/real.dart"
printf 'void g(int a, int b) {\n  h(a, b);\n}\n' > "$REPO4/lib/fmt.dart"
git -C "$REPO4" add . && git -C "$REPO4" commit -q -m base
printf 'a2\n' > "$REPO4/quests/demo/live-trail.md"
printf 'b2\n' > "$REPO4/quests/demo/history/history.json"
git -C "$REPO4" stash push -q -m "trail" quests
printf 'v2\n' > "$REPO4/lib/thing.versioner.dart"
printf 'y\n'  > "$REPO4/pubspec.lock"
git -C "$REPO4" stash push -q -m "generated" lib/thing.versioner.dart pubspec.lock
printf 'void f() {\n    return;\n}\n' > "$REPO4/lib/real.dart"
git -C "$REPO4" stash push -q -m "whitespace" lib/real.dart
printf 'void f() {\n  return 1;\n}\n' > "$REPO4/lib/real.dart"
git -C "$REPO4" stash push -q -m "substantive" lib/real.dart
printf 'void g(int a,int b){h(a,b,);}\n' > "$REPO4/lib/fmt.dart"
git -C "$REPO4" stash push -q -m "dartformat" lib/fmt.dart
printf 'void g(int a,int b){h(b,a,);}\n' > "$REPO4/lib/fmt.dart"
git -C "$REPO4" stash push -q -m "formattoken" lib/fmt.dart
printf 'brand new\n' > "$REPO4/fresh.txt"
git -C "$REPO4" stash push -q -u -m "untracked4"
emit n "$(git -C "$REPO4" stash list | wc -l | tr -d ' ')"
''');
      expect(r['n'], '7', reason: r.output);
    });

    test(
      'BK-FXS-37: content-axis - trail, generated and whitespace-only '
      'stashes carry nothing; a dart format reformat is format-only, the '
      'same with one token changed substantive (needs a dart formatter: '
      'without one the case fails) [2027-01-02]',
      skip: fleetSkip,
      () async {
        final r = await lib(r'''
_tst_dart >/dev/null && emit dart yes || emit dart no
for m in trail generated whitespace substantive dartformat formattoken; do
  emit "sub:$m" "$(_tst_substance "$S/repo4" "$(_sha_of "$S/repo4" "$m")")"
done
''');
        expect(
          r['dart'],
          'yes',
          reason:
              'no dart formatter (TST_DART, dart or flutter on PATH): '
              'format-only NOT MEASURED',
        );
        expect(r['sub:trail'], 'trail-only');
        expect(r['sub:generated'], 'generated-only');
        expect(r['sub:whitespace'], 'whitespace-only');
        expect(r['sub:substantive'], 'substantive');
        expect(r['sub:dartformat'], 'format-only');
        expect(r['sub:formattoken'], 'substantive');
      },
    );

    test(
      'BK-FXS-38: a stash naming no files is unknown, never disposable '
      '[2027-01-02]',
      skip: fleetSkip,
      () async {
        final r = await lib(r'''
sub="$(_tst_substance "$S/repo4" "$(_sha_of "$S/repo4" untracked4)")"
emit sub "$sub"
_tst_disposable conflicts "$sub"; emit disposable $?
''');
        expect(r['sub'], 'unknown');
        expect(r['disposable'], isNot('0'));
      },
    );
  });

  test(
    'BK-FXS-39: veto-independence - either axis alone suffices, and a '
    'substantive conflict is not disposable [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await lib(r'''
_tst_disposable conflicts trail-only; emit a $?
_tst_disposable conflicts format-only; emit b $?
_tst_disposable already-upstream substantive; emit c $?
_tst_disposable conflicts substantive; emit d $?
''');
      expect([r['a'], r['b'], r['c']], ['0', '0', '0']);
      expect(r['d'], isNot('0'));
    },
  );

  test(
    'BK-FXS-40: the walk - on a fleet of clones the skill finds a stash in '
    'an entry, the kind: ai entry, a fork and the root, lists a repository '
    'once although it has a run worktree, exports first and drops nothing '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final fleet = await FixtureFleet.create(
        Directory(p.join(sandbox.path, 'fleet')),
        git,
        hosts: 1,
      );
      final h = fleet.host(1);
      final r = await lib('''
H=${_q(h)}
for r in libs/lib state/_ai forks/fork; do
  printf 'parked in %s\\n' "\$r" > "\$H/\$r/parked.txt"
  git -C "\$H/\$r" stash push -q -u -m "parked in \$r"
done
printf 'root parked\\n' >> "\$H/repos.yaml"; git -C "\$H" stash push -q -m "parked in the root"
git -C "\$H/libs/lib" worktree add -q "\$H/.worktrees/run1/libs/lib" -b run1 2>/dev/null
emit walk "\$(TOM_WS_ROOT="\$H" bash "\$FX_SKILLS/tom_stash_triage/tom_stash_triage.sh" --export "\$S/export_walk" --quiet 2>&1)"
emit exported "\$(ls "\$S/export_walk" 2>/dev/null | grep -c .)"
emit lib "\$(git -C "\$H/libs/lib" stash list | grep -c .)"
emit ai "\$(git -C "\$H/state/_ai" stash list | grep -c .)"
''');
      final walk = r['walk'];
      expect(
        walk.split('\n').where((l) => l.contains('parked in')),
        hasLength(4),
        reason: walk,
      );
      expect(walk, contains('4 stash(es)'));
      expect(int.parse(r['exported']), greaterThanOrEqualTo(4));
      expect(r['lib'], '1');
      expect(r['ai'], '1');
    },
  );
}

/// [s] single-quoted for bash.
String _q(String s) => "'${s.replaceAll("'", r"'\''")}'";
