// The pure decisions of the fleet run (build_tom 04_wst2): the cases of the
// skills' fixture tests fleet_fx_fleet_run_plan_test.dart (surface, suffix),
// fleet_fx_fleet_network_report_test.dart (prefix, verdict, anchor, parse, ledger,
// verdict_rc, notes), fleet_fx_skill_drift_preflight_test.dart,
// fleet_fx_merge_driver_preflight_test.dart, fleet_fx_symmetric_code_convergence_test.dart (verdict)
// and fleet_fx_build_election_test.dart, against the Dart functions.
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_run/fleet_run_commands.dart';

void main() {
  group('BK-FRN-1 the orchestrator flags (_fr_parse_args)', () {
    test('BK-FRN-1a --no-lock and --force-lock are refused', () {
      for (final flag in ['--no-lock', '--force-lock']) {
        final r = fleetRunParseArgs([flag]);
        expect(r.error, contains('takes no fleet lock'));
        expect(r.error, startsWith(flag));
      }
    });

    test('BK-FRN-1b --rounds, --hosts, --dirty are taken; the rest left', () {
      final r = fleetRunParseArgs([
        '--rounds',
        '3',
        '--hosts',
        'mac1,linux1',
        '--dirty=hold',
        '--keep-me',
      ]);
      expect(r.error, isNull);
      expect(r.options.rounds, 3);
      expect(r.options.hosts, 'mac1,linux1');
      expect(r.options.dirty, 'hold');
      expect(r.remaining, ['--keep-me']);
    });

    test('BK-FRN-1c the switches and --hosts=', () {
      final r = fleetRunParseArgs([
        '--strict',
        '--from',
        'x',
        '--hosts=a,b',
        '--no-vpn-check',
        '--no-staleness-check',
        '--no-driver-check',
      ]);
      final o = r.options;
      expect(
        [
          o.strict,
          o.from,
          o.hosts,
          o.noVpnCheck,
          o.noStaleness,
          o.noDriverCheck,
        ],
        [true, 'x', 'a,b', true, true, true],
      );
      expect(o.wanted('a'), isTrue);
      expect(o.wanted('c'), isFalse);
      expect(const FleetRunOptions().wanted('c'), isTrue);
    });

    test('BK-FRN-1d --dirty and --rounds are validated', () {
      expect(
        fleetRunParseArgs(['--dirty=commit-all']).error,
        "--dirty must be ask, hold or usual (got 'commit-all')",
      );
      expect(fleetRunParseArgs(['--dirty=usual']).error, isNull);
      expect(fleetRunParseArgs(['--dirty=usual']).options.dirty, 'usual');
      expect(
        fleetRunParseArgs(['--rounds', '0']).error,
        "--rounds must be a positive integer (got '0')",
      );
      expect(
        fleetRunParseArgs(['--rounds', 'x']).error,
        "--rounds must be a positive integer (got 'x')",
      );
      expect(fleetRunParseArgs(['--rounds']).options.rounds, 2);
    });

    test('BK-FRN-1e the environment', () {
      final o = FleetRunOptions.fromEnvironment({
        'TOM_FLEET_WS_SUFFIX': '_wsnew',
        'TOM_FLEET_TEST_GITCONFIG': 'gitconfig.global',
        'TOM_FR_NO_VPN_CHECK': '1',
        'TOM_FR_DIRTY': 'hold',
        'TOM_FR_ENTRIES_COMPARED': '1',
      });
      expect(o.suffix, '_wsnew');
      expect(o.testGitconfig, 'gitconfig.global');
      expect(o.noVpnCheck, isTrue);
      expect(o.dirty, 'hold');
      expect(o.entriesCompared, isTrue);
      expect(FleetRunOptions.fromEnvironment({}).testGitconfig, 'gitconfig');
    });
  });

  group('BK-FRN-2 the test roots (case suffix)', () {
    test('BK-FRN-2a without a suffix nothing changes', () {
      expect(
        fleetRunSuffixedRoot('/srv/fleet/myroot', ''),
        '/srv/fleet/myroot',
      );
      expect(fleetRunTestEnv('/srv/fleet/myroot', ''), '');
      expect(fleetRunTestEnvExport('/srv/fleet/myroot', ''), '');
    });

    test('BK-FRN-2b the test roots of Linux, macOS, Git Bash', () {
      expect(
        fleetRunSuffixedRoot('/srv/fleet/myroot', '_wsnew'),
        '/srv/fleet_wsnew/myroot',
      );
      expect(
        fleetRunSuffixedRoot('/Users/me/work/myroot', '_wsnew'),
        '/Users/me/work_wsnew/myroot',
      );
      expect(
        fleetRunSuffixedRoot('/c/work/myroot/', '_wsnew'),
        '/c/work_wsnew/myroot',
      );
    });

    test('BK-FRN-2c the environment of a sub-skill and of a command', () {
      expect(
        fleetRunTestEnv('/srv/fleet_wsnew/myroot', '_wsnew'),
        "TOM_WS_ROOT='/srv/fleet_wsnew/myroot' "
        "GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig' ",
      );
      expect(
        fleetRunTestEnvExport('/srv/fleet_wsnew/myroot', '_wsnew'),
        "export TOM_WS_ROOT='/srv/fleet_wsnew/myroot' "
        "GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig' && ",
      );
      expect(
        fleetRunTestEnv(
          '/srv/fleet_wsnew/myroot',
          '_wsnew',
          'gitconfig.global',
        ),
        contains("GIT_CONFIG_GLOBAL='/srv/fleet_wsnew/gitconfig.global'"),
      );
    });
  });

  group('BK-FRN-3 the VPN preflight (cases prefix, verdict, anchor, parse)', () {
    test('BK-FRN-3a the /24 from the registry destinations', () {
      expect(
        fleetRunVpnPrefix(['user1@10.20.30.7', 'user2@10.20.30.9']),
        '10.20.30.',
      );
      expect(
        fleetRunVpnPrefix(['user@build.example.com', 'user2@10.20.30.9']),
        '10.20.30.',
      );
      expect(fleetRunVpnPrefix(['user@build.example.com', 'TBD']), isNull);
      expect(fleetRunVpnPrefix(['u@10.20.30']), isNull);
    });

    test('BK-FRN-3b up, down, unknown', () {
      final up = fleetRunVpnVerdict('10.20.30.', [
        '192.168.1.24',
        '10.20.30.7',
        '127.0.0.1',
      ]);
      expect(up.verdict, FleetRunVpn.up);
      expect(up.address, '10.20.30.7');
      expect(
        fleetRunVpnVerdict('10.20.30.', ['192.168.1.24', '127.0.0.1']).verdict,
        FleetRunVpn.down,
      );
      expect(fleetRunVpnVerdict('10.20.30.', []).verdict, FleetRunVpn.unknown);
      expect(
        fleetRunVpnVerdict('10.20.30.', ['', '']).verdict,
        FleetRunVpn.unknown,
      );
    });

    test('BK-FRN-3c the match is anchored and octet-aware', () {
      expect(
        fleetRunVpnVerdict('10.20.30.', ['110.20.30.7']).verdict,
        FleetRunVpn.down,
      );
      expect(
        fleetRunVpnVerdict('10.20.30.', ['10.20.30.7.5']).verdict,
        FleetRunVpn.down,
      );
      expect(
        fleetRunVpnVerdict('10.20.30.', ['10.20.30.70']).address,
        '10.20.30.70',
      );
    });

    test('BK-FRN-3d Linux ip', () {
      expect(
        fleetRunParseIpAddrs(
          '1: lo    inet 127.0.0.1/8 scope host lo\\       valid_lft forever\n'
          '2: eth0    inet 81.169.172.105/24 brd 81.169.172.255 scope global eth0\n'
          '5: wg0    inet 10.20.30.1/24 scope global wg0\\       valid_lft forever\n',
        ),
        ['127.0.0.1', '81.169.172.105', '10.20.30.1'],
      );
    });

    test('BK-FRN-3e macOS ifconfig (inet6 excluded)', () {
      expect(
        fleetRunParseIfconfigAddrs(
          'lo0: flags=8049<UP,LOOPBACK,RUNNING,MULTICAST> mtu 16384\n'
          '        inet 127.0.0.1 netmask 0xff000000\n'
          '        inet6 ::1 prefixlen 128\n'
          'en0: flags=8863<UP,BROADCAST> mtu 1500\n'
          '        inet 192.168.68.50 netmask 0xffffff00 broadcast 192.168.68.255\n'
          'utun6: flags=8051<UP,POINTOPOINT,RUNNING,MULTICAST> mtu 1420\n'
          '        inet 10.20.30.7 --> 10.20.30.7 netmask 0xffffff00\n',
        ),
        ['127.0.0.1', '192.168.68.50', '10.20.30.7'],
      );
    });

    test('BK-FRN-3f Windows ipconfig, German and English', () {
      expect(
        fleetRunParseIpconfigAddrs(
          '   Verbindungslokale IPv6-Adresse  . : fe80::fa55:277c:a4f0:b808%15\r\n'
          '   IPv4-Adresse  . . . . . . . . . . : 192.168.68.56\r\n'
          '   IPv4-Adresse  . . . . . . . . . . : 10.20.30.6\r\n',
        ),
        ['192.168.68.56', '10.20.30.6'],
      );
      expect(
        fleetRunParseIpconfigAddrs(
          '   Link-local IPv6 Address . . . . . : fe80::1%15\n'
          '   IPv4 Address. . . . . . . . . . . : 10.20.30.6\n'
          '   Subnet Mask . . . . . . . . . . . : 255.255.255.0\n',
        ),
        ['10.20.30.6'],
      );
    });
  });

  group('BK-FRN-4 the run ledger (cases ledger, verdict_rc)', () {
    test(
      'BK-FRN-4a a failure is sticky; skipped is upgraded, never a downgrade',
      () {
        final l = FleetRunLedger()
          ..net('linux2', 'online')
          ..result('linux2', 'ok')
          ..result('linux2', 'failed')
          ..result('linux2', 'ok');
        expect(l.resultOf('linux2'), 'failed');
        l
          ..result('linux1', 'skipped')
          ..result('linux1', 'ok');
        expect(l.resultOf('linux1'), 'ok');
        l
          ..result('macpro', 'ok')
          ..result('macpro', 'skipped');
        expect(l.resultOf('macpro'), 'ok');
        l.result('win1', 'skipped');
        expect(l.netOf('win1'), 'unknown');
        expect(l.ids, hasLength(4));
      },
    );

    test('BK-FRN-4b the verdict fails on a failed or unreachable host', () {
      final mixed = FleetRunLedger()
        ..net('mac1', 'local')
        ..result('mac1', 'ok')
        ..net('linux2', 'online')
        ..result('linux2', 'ok')
        ..net('linux1', 'online')
        ..result('linux1', 'failed')
        ..net('win1', 'offline');
      expect(mixed.verdictOk, isFalse);
      final offline = FleetRunLedger()
        ..net('mac1', 'local')
        ..result('mac1', 'ok')
        ..net('linux2', 'offline');
      expect(offline.verdictOk, isFalse);
      final green = FleetRunLedger()
        ..net('mac1', 'local')
        ..result('mac1', 'ok')
        ..net('linux2', 'online')
        ..result('linux2', 'ok');
      expect(green.verdictOk, isTrue);
      final skipped = FleetRunLedger()
        ..result('mac1', 'ok')
        ..result('linux2', 'skipped');
      expect(skipped.verdictOk, isTrue);
    });

    test('BK-FRN-4c a note is said once', () {
      final n = FleetRunNotes()
        ..add('a')
        ..add('b')
        ..add('a');
      expect(n.all, ['a', 'b']);
      n.reset();
      expect(n.all, isEmpty);
    });
  });

  group('BK-FRN-5 the staleness notes (_fr_note_staleness)', () {
    test('BK-FRN-5a a stale host with its lag and the threshold', () {
      expect(
        fleetRunStalenessNotes(
          'threshold\t24\nstale\tlinux1\tai\t2322\t46d\tSTALE\n',
        ),
        [
          'staleness: linux1 (ai) was 2322 commit(s) behind when this run '
              'started; the oldest had waited 46d (threshold 24h)',
        ],
      );
    });

    test('BK-FRN-5b a level fleet adds nothing; uncommitted work is said', () {
      expect(fleetRunStalenessNotes('threshold\t24\n'), isEmpty);
      final n = fleetRunStalenessNotes(
        'threshold\t24\nstale\tlinux2\tcode\t7\t3d\tSTALE + UNCOMMITTED 4\n',
      );
      expect(
        n.last,
        '           linux2 (code) also held uncommitted work: UNCOMMITTED 4',
      );
    });
  });

  group('BK-FRN-6 the preflights verdicts', () {
    test('BK-FRN-6a skill drift: aligned, drifted, unknown, multi', () {
      expect(
        fleetRunSkillDriftList('abc123', [
          ('linux2', 'abc123'),
          ('linux1', 'abc123'),
        ]),
        isEmpty,
      );
      expect(
        fleetRunSkillDriftList('abc123', [
          ('linux2', 'def456'),
          ('linux1', 'abc123'),
        ]),
        ['linux2(def456)'],
      );
      expect(
        fleetRunSkillDriftList('abc123', [
          ('linux2', '?'),
          ('linux1', 'abc123'),
        ]),
        isEmpty,
      );
      expect(
        fleetRunSkillDriftList('abc123', [
          ('linux2', 'def456'),
          ('win1', 'xyz789'),
        ]),
        ['linux2(def456)', 'win1(xyz789)'],
      );
    });

    test('BK-FRN-6b merge drivers: ok, failed, predates', () {
      const noFile =
          'bash: .claude/skills/_lib/check_merge_drivers.sh: No such file or directory';
      final cases = <(String, String, int, String)>[
        ('ok', 'code', 0, ''),
        ('ok', 'ai', 0, ''),
        ('ok', 'all', 0, ''),
        (
          'failed',
          'ai',
          1,
          'FAIL ai-yaml-smart     the merge lost theirsentry',
        ),
        (
          'failed',
          'code',
          1,
          'FAIL generated-newer-wins could not be registered',
        ),
        ('unmeasured', 'code', 127, ''),
        ('unmeasured-block', 'ai', 127, ''),
        ('unmeasured-block', 'all', 127, ''),
        ('unmeasured', 'code', 1, noFile),
        ('unmeasured-block', 'ai', 1, noFile),
      ];
      for (final (want, layer, rc, out) in cases) {
        expect(
          fleetRunDriverVerdict(layer, rc, out),
          want,
          reason: '$layer $rc',
        );
      }
    });

    test('BK-FRN-6c the test-tree guard', () {
      expect(fleetRunGuardVerdict(0, 'TOM_TEST_TREE_GUARD_OK /x'), 'ok');
      expect(fleetRunGuardVerdict(0, ''), 'failed');
      expect(fleetRunGuardVerdict(2, 'refused - the root ...'), 'refused');
      expect(fleetRunGuardVerdict(127, ''), 'unmeasured');
      expect(
        fleetRunGuardVerdict(
          1,
          'bash: .claude/skills/_lib/test_tree_guard.sh: No such file or directory',
        ),
        'unmeasured',
      );
    });
  });

  group('BK-FRN-7 the builder election (fleet_fx_build_election_test.dart)', () {
    List<FleetRunCandidate> fleet(List<String> rows) => [
      for (final r in rows)
        (
          id: r.split(':')[0],
          build: r.split(':')[1] == 'true',
          platform: r.split(':')[2],
        ),
    ];
    List<String> builders(List<FleetRunCandidate> hosts, FleetRunElection e) =>
        [
          for (var i = 0; i < hosts.length; i++)
            if (e.elected[i]) hosts[i].id,
        ];
    final registry = fleet([
      'mac1:true:darwin-arm64',
      'linux2:false:linux-x64',
      'linux1:true:linux-x64',
      'win1:true:win32-x64',
    ]);

    test('BK-FRN-7a all online: the preferred builders', () {
      final e = fleetRunElectBuilders(registry, {0, 1, 2, 3});
      expect(builders(registry, e), ['mac1', 'linux1', 'win1']);
      expect(e.lines, hasLength(3));
    });

    test('BK-FRN-7b fallback: linux1 offline, linux2 builds Linux', () {
      final e = fleetRunElectBuilders(registry, {0, 1, 3});
      expect(builders(registry, e), ['mac1', 'linux2', 'win1']);
      expect(
        e.lines,
        contains('linux-x64: linux2 (its preferred builder is offline)'),
      );
    });

    test('BK-FRN-7c twice: the first in registry order, whoever drives', () {
      final h = fleet([
        'mac1:true:darwin-arm64',
        'linux2:true:linux-x64',
        'linux1:true:linux-x64',
      ]);
      expect(builders(h, fleetRunElectBuilders(h, {2, 0, 1})), [
        'mac1',
        'linux2',
      ]);
    });

    test('BK-FRN-7d none: NOT BUILT', () {
      final e = fleetRunElectBuilders(registry, {0, 1, 2});
      expect(builders(registry, e), ['mac1', 'linux1']);
      expect(e.lines.join(' '), contains('win32-x64: NOT BUILT'));
    });

    test('BK-FRN-7e a host without a platform never builds', () {
      final h = fleet(['mac1:true:darwin-arm64', 'odd:true:']);
      expect(builders(h, fleetRunElectBuilders(h, {0, 1})), ['mac1']);
    });
  });

  test('BK-FRN-8 a vanished host is detected within 300 s (case vanished)', () {
    int opt(String name) => int.parse(
      fleetRunSshOptions
          .firstWhere((o) => o.startsWith('$name='))
          .split('=')[1],
    );
    expect(
      opt('ServerAliveInterval') * opt('ServerAliveCountMax'),
      lessThanOrEqualTo(300),
    );
    expect(fleetRunSshOptions.first, '-n');
  });
}
