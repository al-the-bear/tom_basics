// :skill-create-all-binaries (build_tom 04_wst2): the cases of
// test_create_all_binaries.sh (asis, core, watchdog, notbuilt, dirty,
// nobuild, nobinaries) on three hermetic hosts behind the stand-in ssh, the REAL
// sub-skills on every host and only build_binaries.sh a stub; the fleet-build
// part of fleet_fx_push_binaries_per_platform_test.dart (each builder pushes only its
// platform, origin keeps all of them, no history rewritten); the dry run
// compared with tom_create_all_binaries.sh's; and the pure parts.
@TestOn('vm')
@Timeout(Duration(minutes: 15))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/fleet_run/fleet_run_commands.dart';

import 'helpers/skill_fleet_run_fixture.dart';

final bool _buildkit = () {
  try {
    return Process.runSync('buildkit', ['--version']).exitCode == 0;
  } on ProcessException {
    return false;
  }
}();

final String? _skip = fleetSkills == null
    ? 'the fleet skills (.claude/skills) are not above this package'
    : !fleetPython
    ? 'python3 with PyYAML and jsonschema is needed by the sub-skills'
    : !_buildkit
    ? 'the sub-skills need a buildkit on PATH'
    : fleetRunMergeDriverBundle == null
    ? 'no built _ai merge drivers (tom_binaries/merge_drivers/ai_merge_drivers.cjs)'
    : null;

/// A three-host fleet of builders (`build_fleet`): each host the preferred
/// builder of `plat<N>`, the `_ai` merge drivers in its tom_binaries, a
/// stub build_binaries.sh at its top that marks its start and end in
/// [marks], raises code/app's buildNumber and writes its platform's binary.
class _BuildFleet {
  _BuildFleet({String extra = ''}) : f = FleetRunFixture.build() {
    marks = p.join(f.fx.base.path, 'marks');
    Directory(marks).createSync();
    f.writeRegistry(f.hosts, builders: true, extra: extra);
    for (var n = 1; n <= 3; n++) {
      final h = f.host(n);
      final md = p.join(h, 'bin', 'tom_binaries', 'merge_drivers');
      Directory(md).createSync(recursive: true);
      File(
        fleetRunMergeDriverBundle!,
      ).copySync(p.join(md, 'ai_merge_drivers.cjs'));
      File(
        p.join(h, 'bin', 'tom_binaries', '.git', 'info', 'exclude'),
      ).writeAsStringSync('/merge_drivers/\n', mode: FileMode.append);
      File(
        p.join(h, '.git', 'info', 'exclude'),
      ).writeAsStringSync('/build_binaries.sh\n', mode: FileMode.append);
      stub(n);
    }
  }

  final FleetRunFixture f;
  late final String marks;

  String _now(String what) =>
      "python3 -c 'import time; print(time.time())' > '$marks/$what'";

  /// The stub build of host [n]; [first] runs right after its start mark.
  void stub(int n, {String first = ''}) {
    final h = f.host(n);
    final s = File(p.join(h, 'build_binaries.sh'))
      ..writeAsStringSync('''
#!/usr/bin/env bash
root="$h"
${_now('start.host$n')}
echo "\$*" > '$marks/args.host$n'
$first
[ -f '$marks/hang.host$n' ] && sleep 600
sleep 2
v="\$root/code/app/lib/app.versioner.dart"
cur="\$(sed -n 's/.*buildNumber = \\([0-9]*\\).*/\\1/p' "\$v" 2>/dev/null)"; cur="\${cur:-0}"
printf 'const buildNumber = %s;\\n' "\$((cur + 10 + $n))" > "\$v"
mkdir -p "\$TOM_BINARY_PATH/plat$n" && echo "binary of plat$n" > "\$TOM_BINARY_PATH/plat$n/tool"
${_now('end.host$n')}
''');
    Process.runSync('chmod', ['+x', s.path]);
  }

  Future<({int exit, String out, String err})> cab([
    List<String> args = const [],
  ]) => fleetRunBk(
    f.host(1),
    [':skill-create-all-binaries', '--no-vpn-check', ...args],
    env: f.envFor(f.host(1)),
    ssh: f.ssh,
  );

  bool onOrigin(String file) =>
      Process.runSync('git', [
        '--git-dir',
        p.join(f.remotes, 'bin.git'),
        'show',
        'main:$file',
      ]).exitCode ==
      0;

  /// The arguments build_binaries.sh of host [n] was started with.
  String argsOf(int n) =>
      File(p.join(marks, 'args.host$n')).readAsStringSync().trim();

  bool get started => Directory(
    marks,
  ).listSync().any((e) => p.basename(e.path).startsWith('start.'));

  /// The three builds ran at the same time: every start before every end.
  bool get overlapped {
    double t(String w) =>
        double.parse(File(p.join(marks, w)).readAsStringSync());
    final s = [for (var n = 1; n <= 3; n++) t('start.host$n')];
    final e = [for (var n = 1; n <= 3; n++) t('end.host$n')];
    return s.reduce((a, b) => a > b ? a : b) <
        e.reduce((a, b) => a < b ? a : b);
  }

  void dispose() => f.dispose();
}

void main() {
  group('BK-FRN-30 the pure parts', () {
    test('BK-FRN-30a the build command of a bash and a Git Bash host: '
        'always the committed state, --core for the core binaries '
        '[2026-12-25]', () {
      expect(
        fleetRunBuildCommand('bash', '/srv/r', 'bin/tom_binaries', '.'),
        "TOM_BINARY_PATH='/srv/r/bin/tom_binaries/tom' nice -n 10 bash -l "
        "'./build_binaries.sh' --as-committed",
      );
      expect(
        fleetRunBuildCommand(
          'gitbash',
          '/c/work/r',
          'bin/tom_binaries',
          'code',
        ),
        "TOM_BINARY_PATH='c:/work/r/bin/tom_binaries/tom' powershell "
        "-ExecutionPolicy Bypass -File 'code/build_binaries.ps1' -AsCommitted",
      );
      expect(
        fleetRunBuildCommand('bash', '/srv/r', 'b', '.', core: true),
        endsWith("'./build_binaries.sh' --as-committed --core"),
      );
      expect(
        fleetRunBuildCommand('gitbash', '/c/r', 'b', '.', core: true),
        endsWith("'./build_binaries.ps1' -AsCommitted -Core"),
      );
    });

    test('BK-FRN-30b --build-timeout', () {
      expect(fleetRunParseBuildTimeout(['--build-timeout', '3']).seconds, 3);
      expect(fleetRunParseBuildTimeout(['--build-timeout=0']).seconds, 0);
      expect(fleetRunParseBuildTimeout([]).seconds, 21600);
      expect(fleetRunParseBuildTimeout(['--x', '']).unknown, ['--x']);
      expect(
        fleetRunParseBuildTimeout(['--build-timeout=1h']).error,
        "--build-timeout must be a non-negative integer of seconds (got '1h')",
      );
    });

    test('BK-FRN-30c every line of a builder carries its host', () {
      final out = StringBuffer();
      final s = FleetRunPrefixSink(out, '  [h2] ')
        ..write('a\nb')
        ..writeln('c')
        ..write('d');
      s.close();
      expect('$out', '  [h2] a\n  [h2] bc\n  [h2] d\n');
    });

    test('BK-FRN-30d the command is wired', () {
      expect(
        fleetRunSkillCommands.map((c) => c.name),
        contains('skill-create-all-binaries'),
      );
      expect(fleetRunSkillExecutors(), contains('skill-create-all-binaries'));
    });
  });

  group('BK-FRN-31 tom_create_all_binaries on three builders', () {
    test(
      'BK-FRN-31a asis: each host builds what it has checked out (no '
      'reconcile, no pull), in parallel, as committed [2026-12-25]',
      () async {
        final b = _BuildFleet();
        addTearDown(b.dispose);
        final f = b.f;
        f.commit(
          p.join(f.host(3), 'libs/lib'),
          'from_host3.txt',
          'host3',
          'lib: host3',
        );
        final binBefore = f.originHead('bin');
        b.stub(
          1,
          first:
              "[ -f '${f.host(1)}/libs/lib/from_host3.txt' ] && touch "
              "'${b.marks}/seen.1'",
        );
        String heads() => [
          for (var n = 1; n <= 3; n++)
            for (final r in ['code/app', 'libs/lib'])
              f.head(p.join(f.host(n), r)),
        ].join(' ');
        final before = heads();
        final r = await b.cab();
        final all = '${r.out}${r.err}';
        expect(r.exit, 0, reason: all);
        expect(File(p.join(b.marks, 'seen.1')).existsSync(), isFalse);
        expect(
          all,
          isNot(
            contains(
              RegExp(
                'tom_reconcile_code|tom_reconcile_ai|tom_pull_code|'
                'tom_pull_binaries|tom_pull_ai',
              ),
            ),
          ),
        );
        expect(heads(), before);
        for (var n = 1; n <= 3; n++) {
          final st = Process.runSync('git', [
            'status',
            '--porcelain',
            '--',
            'lib/app.versioner.dart',
          ], workingDirectory: p.join(f.host(n), 'code/app'));
          expect('${st.stdout}', startsWith(' M'), reason: 'host$n');
          expect(b.argsOf(n), '--as-committed', reason: 'host$n');
        }
        expect(b.overlapped, isTrue);
        for (var n = 1; n <= 3; n++) {
          expect(b.onOrigin('tom/plat$n/tool'), isTrue, reason: 'plat$n');
        }
        // The fleet build of fleet_fx_push_binaries_per_platform_test.dart: each builder
        // pushed only its platform, origin keeps all, history not rewritten.
        expect(
          Process.runSync('git', [
            '--git-dir',
            p.join(f.remotes, 'bin.git'),
            'merge-base',
            '--is-ancestor',
            binBefore,
            'main',
          ]).exitCode,
          0,
        );
        expect(RegExp('FLEET RUN REPORT').allMatches(all), hasLength(1));
        expect(all, contains('covered     : 3'));
        expect(all, contains('plat2: host2'));
        expect(all, contains(RegExp(r'^  \[host2\] ', multiLine: true)));
        for (var n = 1; n <= 3; n++) {
          final z = Directory(p.join(f.host(n), 'ztmp'));
          expect(
            z.existsSync() &&
                z.listSync().any(
                  (e) => p.basename(e.path).startsWith('tom_dirty_baseline_'),
                ),
            isFalse,
          );
        }
      },
      skip: _skip,
    );

    test('BK-FRN-31d core: every build is started --as-committed --core '
        '[2026-12-25]', () async {
      final b = _BuildFleet();
      addTearDown(b.dispose);
      final r = await b.cab(['--core']);
      final all = '${r.out}${r.err}';
      expect(r.exit, 0, reason: all);
      for (var n = 1; n <= 3; n++) {
        expect(b.argsOf(n), '--as-committed --core', reason: 'host$n');
      }
      expect(all, contains('build=core (as committed)'));
    }, skip: _skip);

    test(
      'BK-FRN-31b watchdog: host2 killed and failed, the others built',
      () async {
        final b = _BuildFleet();
        addTearDown(b.dispose);
        File(p.join(b.marks, 'hang.host2')).writeAsStringSync('');
        final r = await b.cab(['--build-timeout', '3']);
        final all = '${r.out}${r.err}';
        expect(r.exit, isNot(0));
        expect(all, contains(RegExp(r'\[host2\].*KILLED')));
        expect(
          r.out,
          contains(RegExp(r'^  host2 +online +failed', multiLine: true)),
        );
        expect(b.onOrigin('tom/plat1/tool'), isTrue);
        expect(b.onOrigin('tom/plat3/tool'), isTrue);
        expect(b.onOrigin('tom/plat2/tool'), isFalse);
      },
      skip: _skip,
    );

    test(
      'BK-FRN-31c notbuilt: an offline fourth platform fails the run',
      () async {
        final b = _BuildFleet(
          extra:
              '  - id: host4\n    hostnames: ["fixture-host4"]\n'
              '    ssh: host4@nowhere\n    root: "/nowhere/root"\n'
              '    shell: bash\n    ai: true\n    build: true\n'
              '    platform: plat4\n',
        );
        addTearDown(b.dispose);
        final r = await b.cab();
        final all = '${r.out}${r.err}';
        expect(r.exit, isNot(0));
        expect(all, contains(RegExp('plat4.*NOT BUILT')));
        for (var n = 1; n <= 3; n++) {
          expect(b.onOrigin('tom/plat$n/tool'), isTrue);
        }
      },
      skip: _skip,
    );
  });

  group('BK-FRN-32 dirty work and nothing to build', () {
    test('BK-FRN-32a dirty: uncommitted work does not stop the build and '
        'is left as it was [2026-12-25]', () async {
      final b = _BuildFleet();
      addTearDown(b.dispose);
      final wip = File(p.join(b.f.host(2), 'libs/lib/wip.txt'))
        ..writeAsStringSync('work in progress\n');
      final r = await b.cab();
      expect(r.exit, 0, reason: '${r.out}${r.err}');
      expect(File(p.join(b.marks, 'end.host2')).existsSync(), isTrue);
      expect(wip.readAsStringSync(), 'work in progress\n');
      final st = Process.runSync('git', [
        'status',
        '--porcelain',
        '--',
        'wip.txt',
      ], workingDirectory: p.join(b.f.host(2), 'libs/lib'));
      expect('${st.stdout}', startsWith('??'));
    }, skip: _skip);

    test('BK-FRN-32b nobuild and nobinaries: exit 2, named', () async {
      final b = _BuildFleet();
      addTearDown(b.dispose);
      final h1 = b.f.host(1);
      File(p.join(h1, 'build_binaries.sh')).renameSync(p.join(h1, 'bb.sh'));
      var r = await b.cab();
      expect(r.exit, 2);
      expect('${r.out}${r.err}', contains('has build_binaries.sh at its top'));
      File(p.join(h1, 'bb.sh')).renameSync(p.join(h1, 'build_binaries.sh'));
      final m = File(p.join(h1, 'repos.yaml'));
      m.writeAsStringSync(
        m
            .readAsLinesSync()
            .where((l) => !l.contains('kind: binaries'))
            .map((l) => '$l\n')
            .join(),
      );
      r = await b.cab();
      expect(r.exit, 2);
      expect(
        '${r.out}${r.err}',
        contains('repos.yaml has no `kind: binaries` entry'),
      );
      expect(b.started, isFalse);
    }, skip: _skip);

    test(
      'BK-FRN-32c usage: an unknown argument, a bad --build-timeout',
      () async {
        final b = _BuildFleet();
        addTearDown(b.dispose);
        var r = await b.cab(['bogus']);
        expect(r.exit, 2);
        expect(
          r.err,
          contains('tom_create_all_binaries: unknown argument(s): bogus'),
        );
        r = await b.cab(['--build-timeout=1h']);
        expect(r.exit, 2);
        expect(
          r.err,
          contains('--build-timeout must be a non-negative integer'),
        );
      },
      skip: _skip,
    );
  });

  group('BK-FRN-33 the dry run against tom_create_all_binaries.sh', () {
    test('BK-FRN-33a the same lines (each builder\'s in its order)', () async {
      final b = _BuildFleet();
      addTearDown(b.dispose);
      final f = b.f;
      final env = f.envFor(f.host(1));
      final script = Process.runSync(
        'bash',
        [
          p.join(
            fleetSkills!,
            'tom_create_all_binaries',
            'tom_create_all_binaries.sh',
          ),
          '--dry-run',
          '--no-vpn-check',
        ],
        environment: env,
        includeParentEnvironment: false,
        workingDirectory: f.host(1),
      );
      final r = await b.cab(['--dry-run']);
      String norm(String s) => s.replaceAll(RegExp(r'\d{8}_\d{6}'), 'RUNID');
      final prefixed = RegExp(r'^  \[(host\d)\] ');
      Map<String, List<String>> split(String out) {
        final m = <String, List<String>>{};
        for (final l in norm(out).split('\n')) {
          final k = prefixed.firstMatch(l)?.group(1) ?? '-';
          (m[k] ??= []).add(l);
        }
        return m;
      }

      expect(r.exit, script.exitCode);
      expect(split(r.out), split('${script.stdout}'));
      expect(norm(r.err), norm('${script.stderr}'));
    }, skip: _skip);
  });
}
