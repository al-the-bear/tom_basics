/// The fleet fixture `test_repo_hooks.sh`, ported (al_the_bear 05a_wst1a2):
/// `tom_enable_repo_hooks` arms a repository's tracked hooks and refuses a
/// clone where arming would leave git running nothing (SCE133). A tracked
/// hook travels with its repository, the `git config` that makes git run it
/// does not; writing `core.hooksPath` onto a clone whose `.githooks/` is not
/// there yet is the worst state: git runs nothing, and every later check
/// that reads the config back reports the host as guarded.
///
/// Test IDs: BK-FXL-8..12.
@TestOn('vm')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fixture_paths.dart';
import 'helpers/fleet_fixture.dart';

void main() {
  late Directory scratch;
  late HermeticGit git;

  setUp(() {
    scratch = FleetScratch.create('repo_hooks');
    git = HermeticGit.create(scratch);
  });
  tearDownAll(FixtureShapes.dispose);

  /// A clone with one commit and the parts named: `hook` (a tracked
  /// `.githooks/pre-commit`), `guard` (a tracked `tool/guard.dart`), `armed`
  /// (`core.hooksPath` set).
  Future<String> repo(String name, Set<String> parts) async {
    final shape = (parts.toList()..sort()).join('+');
    final dest = Directory(p.join(scratch.path, name));
    await FixtureShapes.copy('repo_hooks_$shape', dest, (t) {
      git.git(t.path, ['init', '-q']);
      File(p.join(t.path, 'seed')).writeAsStringSync('');
      git.git(t.path, ['add', 'seed']);
      if (parts.contains('hook')) {
        final hook = File(p.join(t.path, '.githooks', 'pre-commit'))
          ..createSync(recursive: true)
          ..writeAsStringSync('#!/bin/sh\nexit 0\n');
        makeExecutable(hook.path);
        git.git(t.path, ['add', '.githooks/pre-commit']);
      }
      if (parts.contains('guard')) {
        File(p.join(t.path, 'tool', 'guard.dart'))
          ..createSync(recursive: true)
          ..writeAsStringSync('');
        git.git(t.path, ['add', 'tool/guard.dart']);
      }
      git.git(t.path, ['commit', '-qm', 'seed']);
      if (parts.contains('armed')) {
        git.git(t.path, ['config', 'core.hooksPath', '.githooks']);
      }
    });
    return dest.path;
  }

  Future<ProcessResult> enable(
    String dir, [
    String? guard = 'tool/guard.dart',
  ]) => runSkillLib(
    'tom_enable_repo_hooks "\$@"',
    args: [fixturePath(dir), ?guard],
    env: git.env(),
  );

  String hooksPath(String dir) =>
      '${git.git(dir, ['config', '--local', '--get', 'core.hooksPath'], check: false).stdout}'
          .trim();

  test(
    'BK-FXL-8: a tracked hook, not armed: armed, core.hooksPath=.githooks '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await repo('complete', {'hook', 'guard'});
      expect((await enable(r)).exitCode, 0);
      expect(hooksPath(r), '.githooks');
    },
  );

  test(
    'BK-FXL-9: an armed clone is armed again, idempotent [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await repo('already', {'hook', 'guard', 'armed'});
      expect((await enable(r)).exitCode, 0);
      expect(hooksPath(r), '.githooks');
    },
  );

  test(
    'BK-FXL-10: no .githooks/ - inert (1), names the missing pre-commit '
    'and leaves core.hooksPath unset [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await repo('no_hook', {'guard'});
      final res = await enable(r);
      expect(res.exitCode, 1);
      expect('${res.stdout}${res.stderr}', contains('pre-commit'));
      expect(hooksPath(r), isEmpty, reason: 'git would run nothing');
    },
  );

  test(
    'BK-FXL-11: the required guard missing - inert (1), the guard named '
    '[2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = await repo('no_guard', {'hook'});
      final res = await enable(r);
      expect(res.exitCode, 1);
      expect('${res.stdout}${res.stderr}', contains('tool/guard.dart'));
    },
  );

  test(
    'BK-FXL-12: a folder that is no clone - inert (1) [2027-01-02]',
    skip: fleetSkip,
    () async {
      final plain = Directory(p.join(scratch.path, 'plain_dir'))..createSync();
      expect((await enable(plain.path, null)).exitCode, 1);
    },
  );
}
