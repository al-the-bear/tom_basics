/// The fleet fixture `test_fleet_run_plan.sh`, ported (al_the_bear
/// 05a_wst1a2c): what the fleet library (fleet_run_lib.sh) does differently
/// from the old one (workspace layout part-fleet-skills, BP-15 (b),
/// DP-part-fleet-skills-6 (a)): no phases, no lock, test roots, --hosts.
///
/// No network, no ssh: the registry, reachability and the sub-skill runs are
/// the shell file's bash stand-ins ([_standIns], functions that replace the
/// library's own in the bash that runs a case); the plan, the passes, the
/// ledger and the report are the library's. Each case runs in a bash of its
/// own and reports its values; the assertions are here.
///
/// Test IDs: BK-FXF-44..50.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

const _standIns = r'''
each_fleet_host() {
  printf 'mac1\tme@10.20.30.7\t/Users/me/Code/myroot\tbash\ttrue\ttrue\tdarwin-arm64\n'
  printf 'linux2\tuser2@10.20.30.9\t/srv/fleet/myroot\tbash\ttrue\tfalse\tlinux-x64\n'
  printf 'linux1\tuser2@10.20.30.1\t/srv/fleet/myroot\tbash\ttrue\ttrue\tlinux-x64\n'
  printf 'win1\tuser3@10.20.30.6\t/c/work/myroot\tgitbash\tfalse\ttrue\twin32-x64\n'
}
reset_run() {
  TOM_DRY_RUN=0; TOM_QUIET=0
  TOM_FR_ROUNDS=2; TOM_FR_STRICT=0; TOM_FR_FROM=mac1; TOM_FR_HOSTS=""; TOM_FR_DIRTY=ask
  TOM_FR_NO_STALENESS=1; TOM_FLEET_WS_SUFFIX=""
  _FR_VPN_CHECKED=0; _FR_VPN_STATE=unknown; _FR_VPN_DETAIL=""
  _fr_ledger_reset; _fr_note_reset
  CALLS=(); OFFLINE=" linux2 "; FAIL_ON=""; DIRTY_RC=0; DIRTY_CALLS=0; SWEEPS=0
}
stub_live() {
  # A live (non-dry) run without a network: every primitive that would leave
  # this machine is replaced.
  _fr_vpn_preflight() { _FR_VPN_STATE=up; _FR_VPN_DETAIL="stand-in"; return 0; }
  _fr_reachable() { local d="$1" id; for id in $OFFLINE; do [[ "$d" == *"$(dest_of "$id")"* ]] && return 1; done; return 0; }
  _fr_run_on_host() { local id="$1" sub="$5"; CALLS+=("$sub@$id"); [[ " $FAIL_ON " == *" $sub@$id#${#CALLS[@]} "* ]] && return 1; return 0; }
  _fr_probe_head() { printf 'abc1234'; }
  _fr_probe_workspaces() { local w; shift 4; for w in "$@"; do echo abc1234; done; }
  _fr_merge_driver_preflight() { return 0; }
  _fr_skill_drift_preflight() { return 0; }
  _fr_dirty_preflight() { DIRTY_CALLS=$((DIRTY_CALLS + 1)); return "$DIRTY_RC"; }
  _fr_busy_preflight() { return 0; }
  _fr_record_targets() { FR_PEER_FLAGS=""; return 0; }
  _fr_advisory_todo_corpus() { SWEEPS=$((SWEEPS + 1)); CALLS+=("sweep"); return 0; }
}
dest_of() { case "$1" in linux2) echo 10.20.30.9 ;; linux1) echo 10.20.30.1 ;; win1) echo 10.20.30.6 ;; *) echo 10.20.30.7 ;; esac; }
''';

Future<SkillProbe> _case(String body) => probeSkillLib('$_standIns\n$body');

int _lines(String text, String needle) =>
    text.split('\n').where((l) => l.contains(needle)).length;

void main() {
  test(
    'BK-FXF-44: surface - no lock, phase, old entry point or submodule-walk '
    'function; what stays is defined; --no-lock and --force-lock are '
    'refused; --rounds, --hosts and --dirty are taken, another flag left '
    'for the sub-skill [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _case(r'''
emit old "$(declare -F | awk '{print $3}' | grep -E '^_fr_lock_|phased|^tom_full_reconcile|^each_(code_|workspace_)|deepest_first|^tom_dw_' | tr '\n' ' ')"
missing=""
for fn in tom_fleet_run tom_fleet_run_composite _fr_symmetric_passes _fr_run_with_watchdog _fr_elect_builders \
          _fr_dirty_preflight _fr_merge_driver_preflight _fr_skill_drift_preflight _fr_staleness_preflight \
          _fr_advisory_todo_corpus _fr_run_report each_repo tom_refuse_unguarded_test_tree; do
  declare -F "$fn" >/dev/null || missing="$missing missing:$fn"
done
emit missing "$missing"
for flag in --no-lock --force-lock; do
  reset_run; tom_remaining_args=("$flag")
  out="$(_fr_parse_args 2>&1)"; emit "$flag.rc" $?; emit "$flag" "$out"
done
reset_run; tom_remaining_args=(--rounds 3 --hosts mac1,linux1 --dirty=hold --keep-me)
_fr_parse_args
emit taken "$TOM_FR_ROUNDS|$TOM_FR_HOSTS|$TOM_FR_DIRTY"
emit left "${tom_remaining_args[*]}"
''');
      expect(p['old'], '');
      expect(p['missing'], '');
      for (final flag in ['--no-lock', '--force-lock']) {
        expect(p.rc(flag), 1, reason: '$flag is refused');
        expect(p[flag], contains('takes no fleet lock'));
      }
      expect(p['taken'], '3|mac1,linux1|hold');
      expect(p['left'], '--keep-me');
    },
  );

  test(
    'BK-FXF-45: suffix - TOM_FLEET_WS_SUFFIX turns a registry root into the '
    'host\'s test root (Linux, macOS, Git Bash), and commands run there carry '
    'TOM_WS_ROOT and the test folder\'s GIT_CONFIG_GLOBAL; without it '
    'nothing is added [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _case(r'''
reset_run
emit plain "$(_fr_suffixed_root /srv/fleet/myroot)"
emit plainenv "$(_fr_test_env /srv/fleet/myroot)$(_fr_test_env_export /srv/fleet/myroot)"
TOM_FLEET_WS_SUFFIX=_wsnew
emit linux "$(_fr_suffixed_root /srv/fleet/myroot)"
emit macos "$(_fr_suffixed_root /Users/me/work/myroot)"
emit gitbash "$(_fr_suffixed_root /c/work/myroot/)"
emit env "$(_fr_test_env /srv/fleet_wsnew/myroot)"
emit export "$(_fr_test_env_export /srv/fleet_wsnew/myroot)"
TOM_FLEET_TEST_GITCONFIG=gitconfig.global
emit named "$(_fr_test_env /srv/fleet_wsnew/myroot)"
TOM_FLEET_TEST_GITCONFIG=gitconfig
TOM_DRY_RUN=1
emit peer "$(_fr_run_on_host linux1 user2@10.20.30.1 /srv/fleet_wsnew/myroot bash tom_x_stub --flag 2>&1)"
emit win "$(_fr_run_on_host win1 user3@10.20.30.6 /c/work_wsnew/myroot gitbash tom_x_stub 2>&1)"
emit driver "$(_fr_run_on_host mac1 me@10.20.30.7 /Users/me/Code_wsnew/myroot bash tom_x_stub 2>&1)"
emit cmd "$(_fr_run_cmd_on_host linux1 user2@10.20.30.1 /srv/fleet_wsnew/myroot bash 'bash build.sh' 2>&1)"
TOM_FLEET_WS_SUFFIX=""
emit nosuffix "$(_fr_run_on_host linux1 user2@10.20.30.1 /srv/fleet/myroot bash tom_x_stub 2>&1)"
''');
      expect(p['plain'], '/srv/fleet/myroot');
      expect(p['plainenv'], '');
      expect(p['linux'], '/srv/fleet_wsnew/myroot');
      expect(p['macos'], '/Users/me/work_wsnew/myroot');
      expect(p['gitbash'], '/c/work_wsnew/myroot');
      expect(
        p['env'],
        "TOM_WS_ROOT='/srv/fleet_wsnew/myroot' "
        "GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig' ",
      );
      expect(
        p['export'],
        "export TOM_WS_ROOT='/srv/fleet_wsnew/myroot' "
        "GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig' && ",
      );
      expect(
        p['named'],
        contains("GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig.global'"),
      );
      expect(
        p['peer'],
        contains(
          "cd '/srv/fleet_wsnew/myroot' && TOM_WS_ROOT='/srv/fleet_wsnew/myroot' "
          "GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig' TOM_FR_FLEET_RUN=1 "
          "TOM_FR_ROLE=peer bash "
          "'/srv/fleet_wsnew/myroot/.claude/skills/tom_x_stub/tom_x_stub.sh' "
          '--flag',
        ),
      );
      expect(
        p['win'],
        contains(
          "bash.exe\" -lc \"cd '/c/work_wsnew/myroot' && "
          "TOM_WS_ROOT='/c/work_wsnew/myroot' "
          "GIT_CONFIG_GLOBAL='/c/work_wsnew/gitconfig' TOM_FR_FLEET_RUN=1",
        ),
      );
      expect(
        p['driver'],
        contains(
          "TOM_WS_ROOT='/Users/me/Code_wsnew/myroot' "
          "GIT_CONFIG_GLOBAL='/Users/me/Code_wsnew/gitconfig' "
          'TOM_FR_FLEET_RUN=1 TOM_FR_ROLE=driver bash '
          '/Users/me/Code_wsnew/myroot/.claude/skills/tom_x_stub/tom_x_stub.sh',
        ),
        reason: 'the driver row runs in its test root',
      );
      expect(
        p['cmd'],
        contains(
          "cd '/srv/fleet_wsnew/myroot' && export "
          "TOM_WS_ROOT='/srv/fleet_wsnew/myroot' "
          "GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig' && bash build.sh",
        ),
      );
      expect(p['nosuffix'], isNot(contains('GIT_CONFIG_GLOBAL')));
    },
  );

  test(
    'BK-FXF-46: plan - a --dry-run plan: --hosts keeps the hosts named (the '
    'others skipped, not uncovered), the roots printed before the walk, '
    'with the suffix the test roots; an AI plan leaves an ai:false host out '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _case(r'''
reset_run; TOM_DRY_RUN=1; TOM_FR_HOSTS=mac1,linux1,win1; TOM_FLEET_WS_SUFFIX=_wsnew
emit hosts "$(_fr_build_plan 0 2>&1; _fr_render_run_report t 2>&1)"
reset_run; TOM_DRY_RUN=1
emit all "$(_fr_build_plan 0 2>&1)"
reset_run; TOM_DRY_RUN=1
emit ai "$(_fr_build_plan 1 2>&1)"
''');
      final hosts = p['hosts'];
      expect(
        hosts,
        contains('plan: mac1 (local) root /Users/me/Code_wsnew/myroot'),
      );
      expect(
        hosts,
        contains(
          'plan: linux1 (ssh user2@10.20.30.1) root /srv/fleet_wsnew/myroot',
        ),
      );
      expect(
        hosts,
        contains('plan: win1 (ssh user3@10.20.30.6) root /c/work_wsnew/myroot'),
      );
      expect(hosts, contains('TEST ROOTS: TOM_FLEET_WS_SUFFIX=_wsnew'));
      expect(hosts, isNot(contains('plan: linux2')));
      expect(hosts, contains('linux2         unknown   skipped'));
      expect(hosts, contains('VPN: dry-run'));
      expect(_lines(p['all'], 'plan: '), 4);
      expect(
        p['all'],
        contains('plan: linux1 (ssh user2@10.20.30.1) root /srv/fleet/myroot'),
      );
      expect(p['all'], isNot(contains('TEST ROOTS')));
      expect(p['ai'], isNot(contains('plan: win1')));
    },
  );

  test(
    'BK-FXF-47: rounds - the symmetric double round-trip (pass 1 over the '
    'online hosts, pass 2 again, driver first); the split printed first; an '
    'offline host not covered fails the run; a failure is sticky; --rounds '
    '1; --strict; the report names the driver [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _case(r'''
reset_run; stub_live
emit twohosts "$(tom_fleet_run tom_sub_stub 0 2>&1; echo "rc=$?"; echo "calls=${CALLS[*]}")"
reset_run; stub_live; OFFLINE=""
emit online "$(tom_fleet_run tom_sub_stub 0 2>&1; echo "rc=$?")"
reset_run; stub_live; OFFLINE=""; FAIL_ON="tom_sub_stub@linux1#3"
emit sticky "$(tom_fleet_run tom_sub_stub 0 2>&1; echo "rc=$?")"
reset_run; stub_live; TOM_FR_ROUNDS=1; OFFLINE=""
emit one "$(tom_fleet_run tom_sub_stub 0 2>&1; echo "calls=${#CALLS[@]}")"
reset_run; stub_live; TOM_FR_STRICT=1
emit strict "$(tom_fleet_run tom_sub_stub 0 2>&1; echo "rc=$? calls=${#CALLS[@]}")"
''');
      final out = p['twohosts'];
      expect(
        out,
        contains(
          'calls=tom_sub_stub@mac1 tom_sub_stub@linux1 tom_sub_stub@win1 '
          'tom_sub_stub@mac1 tom_sub_stub@linux1 tom_sub_stub@win1',
        ),
      );
      expect(
        out,
        contains('network: 3 online (mac1 linux1 win1), 1 offline (linux2)'),
      );
      final lines = out.split('\n');
      final split = lines.indexWhere((l) => l.contains('network: 3 online'));
      final round = lines.indexWhere((l) => l.contains('round 1 / 2'));
      expect(
        split >= 0 && round >= 0 && split < round,
        isTrue,
        reason: 'the split comes before the first pass',
      );
      expect(out, contains('linux2         offline   not-run'));
      expect(out, contains('NOT covered : 1 — linux2'));
      expect(out, contains('rc=1'));
      expect(out, contains('driver: mac1'));
      expect(
        out.toLowerCase().replaceAll('unmeasured-block', ''),
        isNot(contains('lock')),
      );
      expect(out.toLowerCase(), isNot(contains('phase')));
      expect(p['online'], contains('rc=0'));
      expect(p['online'], contains('CONVERGED'));
      expect(
        p['online'],
        contains("only the root repository's HEAD was compared"),
      );
      expect(p['sticky'], contains('linux1         online    failed'));
      expect(p['sticky'], contains('rc=1'));
      expect(p['one'], contains('calls=4'));
      expect(p['strict'], contains('rc=1 calls=0'));
    },
  );

  test(
    'BK-FXF-48: dirty - uncommitted work stops a code run with exit 3 '
    'before any pass, with no report; an AI run does not ask, runs, and '
    'sweeps the todo corpus once [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _case(r'''
reset_run; stub_live; OFFLINE=""; DIRTY_RC=3
emit code "$(tom_fleet_run tom_sub_stub 0 2>&1; echo "rc=$? calls=${#CALLS[@]} asked=$DIRTY_CALLS")"
reset_run; stub_live; OFFLINE=""; DIRTY_RC=3
emit ai "$(tom_fleet_run tom_ai_sub 1 2>&1; echo "rc=$? asked=$DIRTY_CALLS sweeps=$SWEEPS")"
''');
      expect(p['code'], contains('rc=3 calls=0 asked=1'));
      expect(p['code'], isNot(contains('FLEET RUN REPORT')));
      expect(p['ai'], contains('rc=0 asked=0 sweeps=1'));
    },
  );

  test(
    'BK-FXF-49: composite - code over all hosts twice, then AI over the '
    'ai:true hosts twice, then the sweep; ONE report; the ai:false host '
    'keeps its code result; uncommitted code work stops both halves '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _case(r'''
reset_run; stub_live; OFFLINE=""
emit run "$(tom_fleet_run_composite tom_code_stub tom_ai_sub 2>&1; echo "rc=$?"; echo "calls=${CALLS[*]}")"
reset_run; stub_live; OFFLINE=""; DIRTY_RC=3
emit dirty "$(tom_fleet_run_composite tom_code_stub tom_ai_sub 2>&1; echo "rc=$? calls=${#CALLS[@]}")"
''');
      final out = p['run'];
      expect(
        out,
        contains(
          'calls=tom_code_stub@mac1 tom_code_stub@linux2 tom_code_stub@linux1 '
          'tom_code_stub@win1 tom_code_stub@mac1 tom_code_stub@linux2 '
          'tom_code_stub@linux1 tom_code_stub@win1 tom_ai_sub@mac1 '
          'tom_ai_sub@linux2 tom_ai_sub@linux1 tom_ai_sub@mac1 '
          'tom_ai_sub@linux2 tom_ai_sub@linux1 sweep',
        ),
      );
      expect(_lines(out, 'FLEET RUN REPORT'), 1);
      expect(out, contains('win1           online    ok'));
      expect(out, contains('rc=0'));
      expect(p['dirty'], contains('rc=3 calls=0'));
    },
  );

  test(
    'BK-FXF-50: fleetrun - a sub-skill started by the library sees '
    'TOM_FR_FLEET_RUN=1 and the forwarded flags; in a test root the '
    'driver\'s sub-skill gets that root and its git configuration '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await _case(r'''
reset_run
stand="$FX_SCRATCH/ws"
mkdir -p "$stand/.claude/skills/tom_probe_stub"
printf '#!/usr/bin/env bash\necho "fleet=${TOM_FR_FLEET_RUN:-0} root=${TOM_WS_ROOT:-unset} cfg=${GIT_CONFIG_GLOBAL##*/} args=$*"\n' > "$stand/.claude/skills/tom_probe_stub/tom_probe_stub.sh"
chmod +x "$stand/.claude/skills/tom_probe_stub/tom_probe_stub.sh"
emit stand "$stand"
emit driver "$(TOM_WS_ROOT="$stand" _fr_run_on_host mac1 me@10.20.30.7 /registry/spelling bash tom_probe_stub --x 2>&1)"
mkdir -p "$FX_SCRATCH/Code_wsnew/myroot/.claude/skills"
cp -R "$stand/.claude/skills/tom_probe_stub" "$FX_SCRATCH/Code_wsnew/myroot/.claude/skills/"
TOM_FLEET_WS_SUFFIX=_wsnew
emit test "$(_fr_run_on_host mac1 me@10.20.30.7 "$FX_SCRATCH/Code_wsnew/myroot" bash tom_probe_stub 2>&1)"
''');
      expect(p['driver'], contains('fleet=1 root=${p['stand']}'));
      expect(p['driver'], contains('args=--x'));
      final scratch = p['stand'].substring(0, p['stand'].length - '/ws'.length);
      expect(
        p['test'],
        contains('fleet=1 root=$scratch/Code_wsnew/myroot cfg=gitconfig'),
      );
    },
  );
}
