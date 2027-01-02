/// The fleet fixture `test_reconcile_git_config.sh`, ported (al_the_bear
/// 05a_wst1a2d): the reconcile must not depend on the user's git config, and
/// the fixture tests must not either (f27).
///
/// - isolation: `hermetic_git.sh` (which the remaining shell fixtures source)
///   and the Dart harness's [HermeticGit] hide a user configuration (here
///   one with merge.ff=only) from a fixture, and a skill writing
///   `git config --global` lands in the fixture's file, not the user's.
/// - hostile: the fleet code reconcile (the convergence fixture's converge
///   case) stays green when the user's configuration sets merge.ff=only,
///   pull.ff=only and pull.rebase=true. Before f27, merge.ff=only alone made
///   git refuse the content merge of `origin/<branch>` and left a host
///   unconverged.
///
/// Test IDs: BK-FXS-75..76.
@TestOn('posix')
// The skills run as processes, a fleet run over several hosts: slow on a
// loaded host.
@Timeout(Duration(minutes: 30))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fixture_paths.dart';
import 'helpers/fleet_convergence.dart';
import 'helpers/fleet_fixture.dart';

/// A configuration with merge.ff=only, pull.ff=only and pull.rebase=true in
/// [dir].
String _hostile(Directory dir) {
  final f = p.join(dir.path, 'hostile.gitconfig');
  for (final kv in [
    ['merge.ff', 'only'],
    ['pull.ff', 'only'],
    ['pull.rebase', 'true'],
  ]) {
    final r = Process.runSync('git', ['config', '-f', f, ...kv]);
    if (r.exitCode != 0) fail('git config -f $f ${kv.join(' ')}: ${r.stderr}');
  }
  return f;
}

bool _hasKey(String file, String key) =>
    Process.runSync('git', ['config', '-f', file, '--get', key]).exitCode == 0;

void main() {
  test(
    'BK-FXS-75: isolation - a user\'s merge.ff=only does not reach a fixture '
    '(hermetic_git.sh and HermeticGit), and a `git config --global` write '
    'lands in the fixture\'s file, not the user\'s [2027-01-02]',
    skip: fleetSkip,
    () async {
      final scratch = FleetScratch.create('git_config_isolation');
      final user = File(_hostile(scratch))
          .copySync(p.join(scratch.path, 'user.gitconfig'));
      // The user's environment: their global configuration, no fixture's.
      final userEnv = {
        for (final e in Platform.environment.entries)
          if (!e.key.startsWith('TOM_FIXTURE_')) e.key: e.value,
        'GIT_CONFIG_GLOBAL': user.path,
      };

      // hermetic_git.sh, as a shell fixture sources it.
      final r = await Process.run(
        fixtureBash,
        [
          '-c',
          r'''
. "$1/hermetic_git.sh"
printf "ff=%s\n" "$(git config --get merge.ff || echo unset)"
git config --global merge.f27-probe.driver true
printf "own=%s\n" "$GIT_CONFIG_GLOBAL"
''',
          '_',
          fixturePath(p.join(fleetLib, 'fixtures')),
        ],
        environment: userEnv,
        includeParentEnvironment: false,
      );
      final out = '${r.stdout}';
      expect(out, contains('ff=unset'), reason: '$out${r.stderr}');
      final own = RegExp(
        r'^own=(.*)$',
        multiLine: true,
      ).firstMatch(out)!.group(1)!;
      expect(
        _hasKey(user.path, 'merge.f27-probe.driver'),
        isFalse,
        reason: 'the write went to the user\'s file',
      );
      expect(_hasKey(own, 'merge.f27-probe.driver'), isTrue);
      File(own).deleteSync();

      // The Dart harness: its environment replaces the user's.
      final git = HermeticGit.create(scratch);
      final env = git.env();
      expect(env['GIT_CONFIG_GLOBAL'], fixturePath(git.config.path));
      final ff = Process.runSync(
        'git',
        ['config', '--get', 'merge.ff'],
        environment: {...env},
        includeParentEnvironment: false,
      );
      expect('${ff.stdout}'.trim(), isEmpty);
      Process.runSync(
        'git',
        ['config', '--global', 'merge.f27-probe.driver', 'true'],
        environment: {...env},
        includeParentEnvironment: false,
      );
      expect(_hasKey(user.path, 'merge.f27-probe.driver'), isFalse);
      expect(_hasKey(git.config.path, 'merge.f27-probe.driver'), isTrue);
    },
  );

  test(
    'BK-FXS-76: hostile - the fleet converges (the converge case) under '
    'merge.ff=only + pull.ff=only + pull.rebase=true included from the '
    'user\'s configuration [2027-01-02]',
    skip: convergenceSkip,
    () async {
      final hostileDir = FleetScratch.create('git_config_hostile_cfg');
      final f = await ConvergenceFleet.create(
        'git_config_hostile',
        include: _hostile(hostileDir),
      );
      expect(
        '${f.git.git(f.hosts.host(1), ['config', '--get', 'merge.ff']).stdout}'
            .trim(),
        'only',
        reason: 'the hostile configuration is in effect',
      );
      f.diverge();
      expectConverged(f, await f.full(f.hosts.host(1)));
    },
  );

  tearDownAll(FixtureShapes.dispose);
}
