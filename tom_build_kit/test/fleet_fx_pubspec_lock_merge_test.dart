/// The fleet fixture `test_pubspec_lock_merge.sh`, ported (al_the_bear
/// 05a_wst1a2a): a conflicting pubspec.lock is never line-merged - the side
/// changed last wins whole (oqa2, decision 2). A lock is one resolution,
/// valid only as a whole; the `pubspec-lock-last-changed` driver finds, for
/// each side's content, the newest commit that wrote it and keeps the side
/// whose commit is newer.
///
/// Test IDs: BK-FXK-4..8.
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

/// A two-package lock body.
String _lock(String foo, String bar) =>
    'packages:\n  bar:\n    version: "$bar"\n  foo:\n    version: "$foo"\n'
    'sdks:\n  dart: ">=3.13.0 <4.0.0"\n';

void main() {
  late Directory scratch;
  late HermeticGit git;

  setUp(() async {
    if (fleetSkip != null) return;
    scratch = FleetScratch.create('pubspec_lock_merge');
    git = HermeticGit.create(scratch);
    final r = await runSkillLib(
      'tom_register_generated_merge_driver',
      env: git.env(),
    );
    expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
  });

  void commitAt(String repo, int epoch, String message) => git.git(
    repo,
    ['commit', '-qam', message],
    extra: {
      'GIT_COMMITTER_DATE': '@$epoch +0000',
      'GIT_AUTHOR_DATE': '@$epoch +0000',
    },
  );

  /// A repository: the base lock at t=1000, the branch `topic` changes foo at
  /// [tTopic], main changes bar at [tMain] (both rewrite the whole small
  /// file: a conflicting hunk).
  String fresh(String name, int tTopic, int tMain) {
    final r = p.join(scratch.path, name);
    git.git(scratch.path, ['init', '-q', r]);
    final lock = File(p.join(r, 'app', 'pubspec.lock'))
      ..createSync(recursive: true)
      ..writeAsStringSync(_lock('1.0.0', '1.0.0'));
    git.git(r, ['add', '-A']);
    git.git(
      r,
      ['commit', '-qm', 'base'],
      extra: {
        'GIT_COMMITTER_DATE': '@1000 +0000',
        'GIT_AUTHOR_DATE': '@1000 +0000',
      },
    );
    git.git(r, ['checkout', '-q', '-b', 'topic']);
    lock.writeAsStringSync(_lock('2.0.0', '1.0.0'));
    commitAt(r, tTopic, 'topic: foo 2');
    git.git(r, ['checkout', '-q', 'main']);
    lock.writeAsStringSync(_lock('1.0.0', '3.0.0'));
    commitAt(r, tMain, 'main: bar 3');
    return r;
  }

  String lockOf(String repo) =>
      File(p.join(repo, 'app', 'pubspec.lock')).readAsStringSync();

  void noMarkers(String repo) => expect(
    RegExp(r'^(<<<<<<<|>>>>>>>)', multiLine: true).hasMatch(lockOf(repo)),
    isFalse,
  );

  String driver() =>
      '${git.git(scratch.path, ['config', '--global', '--get', 'merge.pubspec-lock-last-changed.driver']).stdout}'
          .trim();

  test(
    'BK-FXK-4: tom_register_generated_merge_driver registers the driver '
    'and binds **/pubspec.lock to it in the global attributes '
    '[2027-01-02]',
    skip: fleetSkip,
    () {
      expect(
        driver(),
        matches(
          RegExp(
            r'tom_pubspec_lock_last_changed.py|:merge-driver pubspec-lock-last-changed ',
          ),
        ),
      );
      final attrs =
          '${git.git(scratch.path, ['config', '--global', '--get', 'core.attributesFile']).stdout}'
              .trim();
      expect(
        File(attrs).readAsStringSync(),
        matches(
          RegExp(
            r'^\*\*/pubspec\.lock *merge=pubspec-lock-last-changed',
            multiLine: true,
          ),
        ),
      );
    },
  );

  test(
    'BK-FXK-5: main changed the lock later - merging main into the branch '
    "takes main's lock whole, no conflict [2027-01-02]",
    skip: fleetSkip,
    () {
      final r = fresh('r1', 2000, 3000);
      git.git(r, ['checkout', '-q', 'topic']);
      git.git(r, ['merge', '-q', '--no-edit', 'main']);
      noMarkers(r);
      expect(lockOf(r), _lock('1.0.0', '3.0.0'));
    },
  );

  test(
    "BK-FXK-6: the branch changed it later - the merge keeps the branch's "
    'lock [2027-01-02]',
    skip: fleetSkip,
    () {
      final r = fresh('r2', 3000, 2000);
      git.git(r, ['checkout', '-q', 'topic']);
      git.git(r, ['merge', '-q', '--no-edit', 'main']);
      noMarkers(r);
      expect(lockOf(r), _lock('2.0.0', '1.0.0'));
    },
  );

  test(
    'BK-FXK-7: rebasing the branch (changed later) onto main keeps the '
    "branch's lock: ours and theirs swap in a rebase, dates do not "
    '[2027-01-02]',
    skip: fleetSkip,
    () {
      final r = fresh('r3', 3000, 2000);
      git.git(r, ['checkout', '-q', 'topic']);
      final rebase = git.git(r, ['rebase', '-q', 'main'], check: false);
      if (rebase.exitCode != 0) git.git(r, ['rebase', '--abort'], check: false);
      expect(rebase.exitCode, 0, reason: '${rebase.stderr}');
      noMarkers(r);
      expect(lockOf(r), _lock('2.0.0', '1.0.0'));
    },
  );

  test(
    'BK-FXK-8: a side whose content no commit wrote - theirs is taken, '
    'exit 0, never markers [2027-01-02]',
    skip: fleetSkip,
    () async {
      final r = fresh('r4', 2000, 3000);
      String side(String name, String version) {
        final f = File(p.join(scratch.path, name))
          ..writeAsStringSync(_lock(version, version));
        return fixturePath(f.path);
      }

      final o = side('O', '9.0.0');
      final a = side('A', '7.0.0');
      final b = side('B', '8.0.0');
      final cmd = driver()
          .replaceFirst('%O', o)
          .replaceFirst('%A', a)
          .replaceFirst('%B', b)
          .replaceFirst('%L', '7')
          .replaceFirst('%P', 'app/pubspec.lock');
      final res = await Process.run(
        fixtureBash,
        ['-c', cmd],
        workingDirectory: r,
        environment: git.env(),
        includeParentEnvironment: false,
      );
      expect(res.exitCode, 0, reason: '${res.stdout}${res.stderr}');
      expect(
        File(p.join(scratch.path, 'A')).readAsStringSync(),
        _lock('8.0.0', '8.0.0'),
      );
    },
  );
}
