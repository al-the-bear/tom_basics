/// The fleet fixture `test_fleet_network_report.sh`, ported (al_the_bear
/// 05a_wst1a2c): the VPN preflight and the fleet run's network / result
/// report. With the VPN down on the driver every peer probe fails, and a run
/// that then says "CONVERGED - all reachable hosts" is a false green naming
/// no host; so the fleet runs refuse to start without an address in the
/// fleet subnet and close with a per-host network + result table. The pure
/// pieces of fleet_run_lib.sh behind both: prefix derivation, the verdict
/// (up / down / unknown - unknown fails open), anchored matching, the
/// platform address parsers (a German Windows says "IPv4-Adresse"), the
/// ledger (keyed by host id, a failure sticky), the report and its verdict,
/// and the advisory notes (they reach the summary, never the verdict).
///
/// Test IDs: BK-FXF-34..43.
@TestOn('posix')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

/// Driver ok, one peer ok, one failed, one offline.
const _mixed = '''
_fr_ledger_reset
_fr_ledger_net mac1 local;    _fr_ledger_result mac1 ok
_fr_ledger_net linux2 online; _fr_ledger_result linux2 ok
_fr_ledger_net linux1 online; _fr_ledger_result linux1 failed
_fr_ledger_net win1 offline
_FR_VPN_STATE="up"; _FR_VPN_DETAIL="10.20.30.7 in 10.20.30.0/24"
''';

bool _line(String out, String pattern, {bool caseSensitive = true}) => out
    .split('\n')
    .any((l) => RegExp(pattern, caseSensitive: caseSensitive).hasMatch(l));

void main() {
  test(
    'BK-FXF-34: prefix - the fleet /24 is derived from the registry\'s ssh '
    'destinations; a non-IPv4 one is skipped; none, or a 3-octet one, is a '
    'failure [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib('''
emitrc a _fr_vpn_prefix_from_dests "user1@10.20.30.7" "user2@10.20.30.9"
emitrc b _fr_vpn_prefix_from_dests "user@build.example.com" "user2@10.20.30.9"
emitrc c _fr_vpn_prefix_from_dests "user@build.example.com" "TBD"
emitrc d _fr_vpn_prefix_from_dests "u@10.20.30"
''');
      expect((p['a'], p.rc('a')), ('10.20.30.', 0));
      expect((p['b'], p.rc('b')), ('10.20.30.', 0));
      expect(p['c'], isEmpty);
      expect(p.rc('c'), isNot(0));
      expect(p['d'], isEmpty);
      expect(p.rc('d'), isNot(0));
    },
  );

  test(
    'BK-FXF-35: verdict - up (0, the in-subnet address named), down (1), '
    'unknown (2: nothing enumerable, or only empty addresses - fail open) '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib('''
emitrc up _fr_vpn_verdict "10.20.30." "192.168.1.24" "10.20.30.7" "127.0.0.1"
emitrc down _fr_vpn_verdict "10.20.30." "192.168.1.24" "127.0.0.1"
emitrc none _fr_vpn_verdict "10.20.30."
emitrc empty _fr_vpn_verdict "10.20.30." "" ""
''');
      expect((p['up'], p.rc('up')), ('10.20.30.7', 0));
      expect((p['down'], p.rc('down')), ('', 1));
      expect((p['none'], p.rc('none')), ('', 2));
      expect(p.rc('empty'), 2);
    },
  );

  test(
    'BK-FXF-36: anchor - the match is anchored and octet-aware: '
    '110.20.30.7 and 10.20.30.7.5 are outside, 10.20.30.70 inside '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib('''
emitrc a _fr_vpn_verdict "10.20.30." "110.20.30.7"
emitrc b _fr_vpn_verdict "10.20.30." "10.20.30.7.5"
emitrc c _fr_vpn_verdict "10.20.30." "10.20.30.70"
''');
      expect(p.rc('a'), 1);
      expect(p.rc('b'), 1);
      expect((p['c'], p.rc('c')), ('10.20.30.70', 0));
    },
  );

  test(
    'BK-FXF-37: parse - Linux ip, macOS ifconfig (inet6 excluded), German '
    'and English Windows ipconfig (no subnet mask) give bare IPv4s '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib(r'''
emit ip "$(printf '%s\n' \
  '1: lo    inet 127.0.0.1/8 scope host lo\       valid_lft forever' \
  '2: eth0    inet 81.169.172.105/24 brd 81.169.172.255 scope global eth0' \
  '5: wg0    inet 10.20.30.1/24 scope global wg0\       valid_lft forever' \
  | _fr_parse_ip_addrs)"
emit ifconfig "$(printf '%s\n' \
  'lo0: flags=8049<UP,LOOPBACK,RUNNING,MULTICAST> mtu 16384' \
  '        inet 127.0.0.1 netmask 0xff000000' \
  '        inet6 ::1 prefixlen 128' \
  'en0: flags=8863<UP,BROADCAST,SMART,RUNNING,SIMPLEX,MULTICAST> mtu 1500' \
  '        inet 192.168.68.50 netmask 0xffffff00 broadcast 192.168.68.255' \
  'utun6: flags=8051<UP,POINTOPOINT,RUNNING,MULTICAST> mtu 1420' \
  '        inet 10.20.30.7 --> 10.20.30.7 netmask 0xffffff00' \
  | _fr_parse_ifconfig_addrs)"
emit de "$(printf '%s\n' \
  '   Verbindungslokale IPv6-Adresse  . : fe80::fa55:277c:a4f0:b808%15' \
  '   IPv4-Adresse  . . . . . . . . . . : 192.168.68.56' \
  '   IPv4-Adresse  . . . . . . . . . . : 10.20.30.6' \
  | _fr_parse_ipconfig_addrs)"
emit en "$(printf '%s\n' \
  '   Link-local IPv6 Address . . . . . : fe80::1%15' \
  '   IPv4 Address. . . . . . . . . . . : 10.20.30.6' \
  '   Subnet Mask . . . . . . . . . . . : 255.255.255.0' \
  | _fr_parse_ipconfig_addrs)"
''');
      expect(p['ip'], '127.0.0.1\n81.169.172.105\n10.20.30.1');
      expect(p['ifconfig'], '127.0.0.1\n192.168.68.50\n10.20.30.7');
      expect(p['de'], '192.168.68.56\n10.20.30.6');
      expect(p['en'], '10.20.30.6');
    },
  );

  test(
    'BK-FXF-38: ledger - keyed by host id, a failure sticky across later '
    'passes, skipped upgraded by a real result and never downgrading one, '
    'an unprobed host unknown, one row per host [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib('''
_fr_ledger_reset
_fr_ledger_net linux2 online
_fr_ledger_result linux2 ok; _fr_ledger_result linux2 failed; _fr_ledger_result linux2 ok
emit linux2 "\$(_fr_ledger_get_result linux2)"
_fr_ledger_result linux1 skipped; _fr_ledger_result linux1 ok
emit linux1 "\$(_fr_ledger_get_result linux1)"
_fr_ledger_result macpro ok; _fr_ledger_result macpro skipped
emit macpro "\$(_fr_ledger_get_result macpro)"
_fr_ledger_result win1 skipped
emit win1net "\$(_fr_ledger_get_net win1)"
emit rows "\${#FR_LEDGER_IDS[@]}"
''');
      expect(p['linux2'], 'failed', reason: 'a failure is sticky');
      expect(p['linux1'], 'ok', reason: 'skipped is upgraded');
      expect(p['macpro'], 'ok', reason: 'skipped does not downgrade');
      expect(p['win1net'], 'unknown');
      expect(p['rows'], '4');
    },
  );

  test(
    'BK-FXF-39: report - every registry host is named with its network and '
    'result, the offline host OFFLINE, the failing one FAILED, a covered '
    'summary and the VPN status [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib(
        '$_mixed\nemit out "\$(_fr_render_run_report tom_full_reconcile 2>&1)"',
      );
      final out = p['out'];
      for (final host in ['mac1', 'linux2', 'linux1', 'win1']) {
        expect(out, contains(host));
      }
      expect(_line(out, 'win1.*offline', caseSensitive: false), isTrue);
      expect(_line(out, 'linux1.*failed', caseSensitive: false), isTrue);
      expect(out, contains('covered'));
      expect(out.toLowerCase(), contains('vpn'));
    },
  );

  test(
    'BK-FXF-40: verdict_rc - non-zero on a failed or unreachable host, '
    'zero when all are ok or a host was skipped by design [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib('''
$_mixed
_fr_report_verdict; emit mixed \$?
_fr_ledger_reset
_fr_ledger_net mac1 local; _fr_ledger_result mac1 ok
_fr_ledger_net linux2 offline
_fr_report_verdict; emit offline \$?
_fr_ledger_reset
_fr_ledger_net mac1 local; _fr_ledger_result mac1 ok
_fr_ledger_net linux2 online; _fr_ledger_result linux2 ok
_fr_report_verdict; emit green \$?
_fr_ledger_reset
_fr_ledger_net mac1 local; _fr_ledger_result mac1 ok
_fr_ledger_net linux2 online; _fr_ledger_result linux2 skipped
_fr_report_verdict; emit skipped \$?
''');
      expect(p['mixed'], isNot('0'));
      expect(p['offline'], isNot('0'));
      expect(p['green'], '0');
      expect(p['skipped'], '0');
    },
  );

  test(
    'BK-FXF-41: notes - a clean run adds no ADVISORY block; a note is '
    're-printed in the summary under ADVISORY; a note never fails the run '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib('''
$_mixed
_fr_note_reset
emit clean "\$(_fr_render_run_report tom_full_reconcile 2>&1)"
_fr_note "todo-corpus: the corpus does NOT validate — see the sweep above"
emit noted "\$(_fr_render_run_report tom_full_reconcile 2>&1)"
_fr_ledger_reset
_fr_ledger_net mac1 local; _fr_ledger_result mac1 ok
_fr_ledger_net linux1 online; _fr_ledger_result linux1 ok
_fr_note "todo-corpus: the corpus does NOT validate — see the sweep above"
_fr_report_verdict; emit rc \$?
''');
      expect(p['clean'].toLowerCase(), isNot(contains('advisory')));
      expect(p['noted'], contains('todo-corpus'));
      expect(p['noted'].toLowerCase(), contains('advisory'));
      expect(p['rc'], '0');
    },
  );

  test(
    'BK-FXF-42: the staleness notes - a stale host named with its lag and '
    'the threshold, the run still succeeds; a level fleet adds nothing; '
    'uncommitted work on a stale host said too; a missing findings file '
    'records nothing [2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib(r'''
printf 'threshold\t24\nstale\tlinux1\tai\t2322\t46d\tSTALE\n' > "$FX_SCRATCH/stale.tsv"
printf 'threshold\t24\n' > "$FX_SCRATCH/level.tsv"
printf 'threshold\t24\nstale\tlinux2\tcode\t7\t3d\tSTALE + UNCOMMITTED 4\n' > "$FX_SCRATCH/dirty.tsv"
_fr_ledger_reset
_fr_ledger_net mac1 local; _fr_ledger_result mac1 ok
_fr_ledger_net linux1 online; _fr_ledger_result linux1 ok
_fr_note_reset; _fr_note_staleness "$FX_SCRATCH/stale.tsv"
emit stale "$(_fr_render_run_report tom_full_reconcile 2>&1)"
_fr_report_verdict; emit stalerc $?
_fr_note_reset; _fr_note_staleness "$FX_SCRATCH/level.tsv"
emit levelnotes "${#FR_NOTES[@]}"
_fr_report_verdict; emit levelrc $?
_fr_note_reset; _fr_note_staleness "$FX_SCRATCH/dirty.tsv"
emit dirty "$(_fr_render_run_report tom_full_reconcile 2>&1)"
_fr_note_reset; _fr_note_staleness "$FX_SCRATCH/does_not_exist.tsv"
emit missingnotes "${#FR_NOTES[@]}"
''');
      expect(
        p['stale'],
        contains(
          'staleness: linux1 (ai) was 2322 commit(s) behind when this run '
          'started; the oldest had waited 46d (threshold 24h)',
        ),
      );
      expect(p['stalerc'], '0');
      expect(p['levelnotes'], '0');
      expect(p['levelrc'], '0');
      expect(
        p['dirty'],
        contains('linux2 (code) also held uncommitted work: UNCOMMITTED 4'),
      );
      expect(p['missingnotes'], '0');
    },
  );

  test(
    'BK-FXF-43: the staleness preflight against a stand-in tom_fleet_status '
    'records what it found and does not fail; without the skill it says NOT '
    'MEASURED once per run and does not fail; it removes its findings file '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final p = await probeSkillLib(r'''
stand="$FX_SCRATCH/ws"
mkdir -p "$stand/.claude/skills/tom_fleet_status"
cat > "$stand/.claude/skills/tom_fleet_status/tom_fleet_status.sh" <<'STUB'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  case "$1" in --findings) out="$2"; shift 2 ;; *) shift ;; esac
done
printf 'threshold\t24\nstale\twin1\tcode\t465\t61d\tSTALE\n' > "$out"
exit 1
STUB
chmod +x "$stand/.claude/skills/tom_fleet_status/tom_fleet_status.sh"
tom_root() { printf '%s' "$stand"; }
_fr_note_reset
TOM_DRY_RUN=0
_FR_STALENESS_UNMEASURED=0
TOM_FR_NO_STALENESS=0 _fr_staleness_preflight 0 >/dev/null 2>&1; emit rc $?
emit measured "${FR_NOTES[*]-}"
ls "$stand/ztmp"/fleet_staleness_*.tsv >/dev/null 2>&1 && emit leftover yes || emit leftover no
rm -rf "$stand/.claude/skills/tom_fleet_status"
_fr_note_reset
emitrc stub eval 'TOM_FR_NO_STALENESS=0 _fr_staleness_preflight 0 2>&1'
TOM_FR_NO_STALENESS=0 _fr_staleness_preflight 0 >/dev/null 2>&1
TOM_FR_NO_STALENESS=0 _fr_staleness_preflight 1 >/dev/null 2>&1
emit stubnotes "${FR_NOTES[*]-}"
emit stubcount "${#FR_NOTES[@]}"
''');
      expect(p['rc'], '0');
      expect(p['measured'], contains('win1 (code) was 465 commit(s) behind'));
      expect(p['leftover'], 'no', reason: 'the findings file was left');
      expect(p.rc('stub'), 0);
      expect(p['stub'], contains('NOT MEASURED'));
      expect(p['stubnotes'], contains('staleness: not measured'));
      expect(p['stubcount'], '1');
    },
  );
}
