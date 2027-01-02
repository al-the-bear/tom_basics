/// The fleet fixture `test_reconcile_code.sh`, ported (al_the_bear
/// 05a_wst1a2d): `tom_reconcile_code` and `tom_reconcile` on a fleet of
/// independent clones (workspace layout part-fleet-skills, al_the_bear
/// 10a_wslayout-1). Each case on its own two-host [FixtureFleet], the real
/// skill run on host1 or host2 (it runs buildkit's `:skill-reconcile-code`).
///
/// Test IDs: BK-FXS-41..53.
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
  final skip = skipWithout('buildkit');
  late HermeticGit git;
  late FixtureFleet fleet;
  late String h1;
  late String h2;

  setUp(() async {
    if (skip != null) return;
    final scratch = FleetScratch.create('reconcile_code');
    git = HermeticGit.create(scratch);
    fleet = await FixtureFleet.create(
      Directory(p.join(scratch.path, 'fleet')),
      git,
    );
    h1 = fleet.host(1);
    h2 = fleet.host(2);
  });
  tearDownAll(FixtureShapes.dispose);

  Future<(int, String)> recon(String host, [List<String> args = const []]) =>
      runSkillIn(host, 'tom_reconcile_code', args, env: git.env());
  Future<(int, String)> composite(
    String host, [
    List<String> args = const [],
  ]) => runSkillIn(host, 'tom_reconcile', args, env: git.env());

  void commit(String repo, String file, String content, String msg) =>
      git.commitFile(repo, file, content, msg);
  void pushFrom(String repo, String branch) =>
      git.git(repo, ['push', '-q', 'origin', 'HEAD:refs/heads/$branch']);
  String head(String dir) => git.head(dir);
  String origin(String name, [String branch = 'main']) =>
      '${git.git(fleet.remote(name), ['rev-parse', 'refs/heads/$branch']).stdout}'
          .trim();
  String lib(String host) => p.join(host, 'libs', 'lib');
  String app(String host) => p.join(host, 'code', 'app');
  String status(String repo, String path) =>
      '${git.git(repo, ['status', '--porcelain', path]).stdout}';
  bool onOrigin(String name, String path) =>
      git.git(fleet.remote(name), [
        'cat-file',
        '-e',
        'main:$path',
      ], check: false).exitCode ==
      0;

  test(
    'BK-FXS-41: converge - a local commit on host1 and a remote commit from '
    'host2 in one repository: after host1\'s run origin has both and host1 '
    'equals it, only the changed repository named; after host2\'s run host2 '
    'too [2027-01-02]',
    skip: skip,
    () async {
      commit(lib(h2), 'remote.txt', 'from host2', 'host2 change');
      pushFrom(lib(h2), 'main');
      commit(lib(h1), 'local.txt', 'from host1', 'host1 change');
      var (rc, out) = await recon(h1);
      expect(rc, 0, reason: out);
      final subjects = git.subjects(fleet.remote('lib'), 'main');
      expect(subjects, containsAll(['host1 change', 'host2 change']));
      expect(head(lib(h1)), origin('lib'));
      expect(out, contains('libs/lib'));
      expect(out, isNot(contains('code/app:')));
      (rc, out) = await recon(h2);
      expect(rc, 0, reason: out);
      expect(head(lib(h2)), origin('lib'));
    },
  );

  test(
    'BK-FXS-42: generated - both sides changed app.versioner.dart: the '
    'newer build (5) wins, no conflict, pushed [2027-01-02]',
    skip: skip,
    () async {
      commit(
        app(h2),
        'lib/app.versioner.dart',
        'const buildNumber = 5;',
        'host2 build 5',
      );
      pushFrom(app(h2), 'main');
      commit(
        app(h1),
        'lib/app.versioner.dart',
        'const buildNumber = 3;',
        'host1 build 3',
      );
      final (rc, out) = await recon(h1);
      expect(rc, 0, reason: out);
      expect(
        File(p.join(app(h1), 'lib', 'app.versioner.dart')).readAsStringSync(),
        contains('buildNumber = 5'),
      );
      expect(head(app(h1)), origin('app'));
    },
  );

  test(
    'BK-FXS-43: ask - a lone run with uncommitted work exits 3 with the '
    'decision document and changes nothing [2027-01-02]',
    skip: skip,
    () async {
      commit(lib(h2), 'README.md', 'remote readme', 'host2 readme');
      pushFrom(lib(h2), 'main');
      final before = head(lib(h1));
      File(p.join(lib(h1), 'README.md')).writeAsStringSync('local edit\n');
      final (rc, out) = await recon(h1);
      expect(rc, 3, reason: out);
      expect(
        out,
        contains(RegExp(r'^TOM_DIRTY_DECISION_DOC=', multiLine: true)),
      );
      expect(head(lib(h1)), before);
      expect(
        File(p.join(lib(h1), 'README.md')).readAsStringSync(),
        contains('local edit'),
      );
    },
  );

  test(
    'BK-FXS-44: hold - --dirty=hold: a file the incoming commit would '
    'overwrite holds that repository (exit 0), the file keeps its content '
    'uncommitted, nothing of host1 on origin, another repository '
    'reconciled [2027-01-02]',
    skip: skip,
    () async {
      commit(lib(h2), 'README.md', 'remote readme', 'host2 readme');
      pushFrom(lib(h2), 'main');
      commit(app(h2), 'other.txt', 'x', 'host2 app');
      pushFrom(app(h2), 'main');
      final before = head(lib(h1));
      File(p.join(lib(h1), 'README.md')).writeAsStringSync('local edit\n');
      final (rc, out) = await recon(h1, ['--dirty=hold']);
      expect(rc, 0, reason: out);
      expect(head(lib(h1)), before);
      expect(out, contains('libs/lib: held'));
      expect(
        File(p.join(lib(h1), 'README.md')).readAsStringSync(),
        contains('local edit'),
      );
      expect(status(lib(h1), 'README.md'), isNotEmpty);
      expect(
        '${git.git(fleet.remote('lib'), ['log', '--format=%B', 'main']).stdout}',
        isNot(contains('local edit')),
      );
      expect(head(app(h1)), origin('app'));
    },
  );

  test(
    'BK-FXS-45: staged - a file another session staged is not swept into a '
    'commit: the local commit is pushed, the staged file stays staged and '
    'is not on origin [2027-01-02]',
    skip: skip,
    () async {
      commit(lib(h1), 'mine.txt', 'mine', 'host1 own commit');
      File(p.join(lib(h1), 'theirs.txt')).writeAsStringSync('other session\n');
      git.git(lib(h1), ['add', 'theirs.txt']);
      final (rc, out) = await recon(h1, ['--dirty=hold']);
      expect(rc, 0, reason: out);
      expect(head(lib(h1)), origin('lib'));
      expect(
        '${git.git(lib(h1), ['diff', '--cached', '--name-only']).stdout}'.split(
          '\n',
        ),
        contains('theirs.txt'),
      );
      expect(onOrigin('lib', 'theirs.txt'), isFalse);
    },
  );

  test(
    'BK-FXS-46: own_since - --own-since: a file written after the baseline '
    'is committed and pushed; one uncommitted before it is not '
    '[2027-01-02]',
    skip: skip,
    () async {
      File(p.join(lib(h1), 'before.txt')).writeAsStringSync('before\n');
      final base = p.join(h1, 'ztmp', 'base.tsv');
      await runSkillIn(h1, 'tom_dirty_work', [
        '--baseline',
        base,
      ], env: git.env());
      File(p.join(lib(h1), 'built.txt')).writeAsStringSync('built\n');
      final (rc, out) = await recon(h1, ['--dirty=hold', '--own-since=$base']);
      expect(rc, 0, reason: out);
      expect(onOrigin('lib', 'built.txt'), isTrue);
      expect(onOrigin('lib', 'before.txt'), isFalse);
      expect(status(lib(h1), 'before.txt'), isNotEmpty);
    },
  );

  test(
    'BK-FXS-47: fork - a fork behind origin is fast-forwarded; a diverged '
    'fork is reported (exit 1) and not merged [2027-01-02]',
    skip: skip,
    () async {
      final f1 = p.join(h1, 'forks', 'fork');
      final f2 = p.join(h2, 'forks', 'fork');
      const branch = FixtureFleet.forkBranch;
      commit(f2, 'patch2.txt', 'p2', 'host2 patch');
      pushFrom(f2, branch);
      var (rc, out) = await recon(h1);
      expect(rc, 0, reason: out);
      expect(head(f1), origin('fork', branch));
      commit(f2, 'patch3.txt', 'p3', 'host2 patch 3');
      pushFrom(f2, branch);
      commit(f1, 'local.txt', 'l', 'host1 diverging patch');
      final before = head(f1);
      (rc, out) = await recon(h1);
      expect(rc, 1, reason: out);
      expect(out, contains('forks/fork: fork has diverged'));
      expect(head(f1), before);
      expect(
        '${git.git(f1, ['rev-list', '--merges', 'HEAD']).stdout}'.trim(),
        isEmpty,
      );
    },
  );

  test(
    'BK-FXS-48: upstream - an upstream moved off its pin is checked out at '
    'the pin again [2027-01-02]',
    skip: skip,
    () async {
      final up = p.join(h1, 'up', 'up');
      commit(up, 'x.txt', 'x', 'off-pin');
      final (rc, out) = await recon(h1);
      expect(rc, 0, reason: out);
      expect(head(up), fleet.upPin);
    },
  );

  test(
    'BK-FXS-49: missing - a missing entry is cloned and reported '
    '[2027-01-02]',
    skip: skip,
    () async {
      Directory(lib(h1)).deleteSync(recursive: true);
      final (rc, out) = await recon(h1);
      expect(rc, 0, reason: out);
      expect(
        FileSystemEntity.typeSync(p.join(lib(h1), '.git')),
        isNot(FileSystemEntityType.notFound),
      );
      expect(out, contains('libs/lib: cloned'));
    },
  );

  test(
    'BK-FXS-50: unknown - a repository under the root that is no entry '
    'stops the run (exit 1), named, before anything is touched '
    '[2027-01-02]',
    skip: skip,
    () async {
      commit(lib(h2), 'remote.txt', 'r', 'host2 change');
      pushFrom(lib(h2), 'main');
      final before = head(lib(h1));
      git.git(h1, ['init', '-q', p.join(h1, 'libs', 'stray')]);
      final (rc, out) = await recon(h1);
      expect(rc, 1, reason: out);
      expect(out, contains('libs/stray'));
      expect(head(lib(h1)), before);
    },
  );

  test(
    'BK-FXS-51: dry_run - --dry-run takes nothing in and pushes nothing '
    '[2027-01-02]',
    skip: skip,
    () async {
      commit(lib(h2), 'remote.txt', 'r', 'host2 change');
      pushFrom(lib(h2), 'main');
      commit(app(h1), 'local.txt', 'l', 'host1 change');
      // The merge drivers registered, as on a host an earlier reconcile or
      // install.sh set up (the shell file's cases shared one configuration,
      // so earlier cases had registered them): a dry run only says it would.
      final reg = await runSkillLib(
        'tom_register_generated_merge_driver',
        env: git.env(),
      );
      expect(reg.exitCode, 0, reason: '${reg.stdout}${reg.stderr}');
      final bLib = head(lib(h1));
      final bAppOrigin = origin('app');
      final (rc, out) = await recon(h1, ['--dry-run']);
      expect(rc, 0, reason: out);
      expect(head(lib(h1)), bLib);
      expect(origin('app'), bAppOrigin);
    },
  );

  test(
    'BK-FXS-52: quiet - a second run with nothing to do reports no change '
    '[2027-01-02]',
    skip: skip,
    () async {
      final (rc, _) = await recon(h1);
      final (rc2, out) = await recon(h1);
      expect(rc, 0);
      expect(rc2, 0, reason: out);
      expect(out, contains('nothing to take in or push'));
      expect(out, contains(' 0 change(s)'));
    },
  );

  test(
    'BK-FXS-53: composite - tom_reconcile: with uncommitted work it stops at '
    'the code half (exit 3, the AI half not started); with --dirty=hold the '
    'code half runs and the AI half (tom_reconcile_ai) is started '
    '[2027-01-02]',
    skip: skip,
    () async {
      File(p.join(lib(h1), 'README.md')).writeAsStringSync('local edit\n');
      var (rc, out) = await composite(h1);
      expect(rc, 3, reason: out);
      expect(out, isNot(contains('AI state (tom_reconcile_ai)')));
      commit(app(h2), 'other.txt', 'x', 'host2 app');
      pushFrom(app(h2), 'main');
      (rc, out) = await composite(h1, ['--dirty=hold']);
      expect(head(app(h1)), origin('app'));
      expect(out, contains('AI state (tom_reconcile_ai)'));
      expect(out, contains('tom_reconcile: '));
      expect(rc, lessThanOrEqualTo(1), reason: out);
    },
  );
}
