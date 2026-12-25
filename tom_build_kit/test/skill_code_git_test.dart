/// The library of the area `code` (build_tom 04_wst2): `git_lib.sh`,
/// the repository steps of `repos_lib.sh` / `core_lib.sh` and
/// `test_tree_guard.sh`, ported to `skill_git.dart`, `skill_log.dart` and
/// `skill_repo_steps.dart`. The cases of `test_repo_hooks.sh`, the pure
/// functions with the cases the fixture tests pin, and the git steps on
/// throwaway repositories.
///
/// Test IDs: BK-CSK-1..14.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_git.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_log.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_repo_steps.dart';

late Directory base;
late Map<String, String> env;

ProcessResult git(String dir, List<String> args, {bool check = true}) {
  final r = Process.runSync(
    'git',
    args,
    workingDirectory: dir,
    environment: env,
  );
  if (check && r.exitCode != 0) throw StateError('git $args: ${r.stderr}');
  return r;
}

String out(String dir, List<String> args) =>
    '${git(dir, args, check: false).stdout}'.trim();

void write(String path, String text) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsStringSync(text);

/// A repository with one commit; its origin a bare clone when [origin].
String repo(String name, {bool origin = false}) {
  final dir = p.join(base.path, name);
  git(base.path, ['init', '-q', '-b', 'main', dir]);
  write(p.join(dir, 'seed'), 'seed\n');
  git(dir, ['add', 'seed']);
  git(dir, ['commit', '-qm', 'seed']);
  if (origin) {
    final bare = p.join(base.path, '$name.git');
    git(base.path, ['clone', '-q', '--bare', dir, bare]);
    git(dir, ['remote', 'add', 'origin', bare]);
    git(dir, ['fetch', '-q', 'origin']);
    git(dir, ['branch', '-q', '-u', 'origin/main']);
  }
  return dir;
}

void commit(String dir, String file, String text, String msg) {
  write(p.join(dir, file), text);
  git(dir, ['add', '--', file]);
  git(dir, ['commit', '-qm', msg]);
}

({SkillLog log, StringBuffer o, StringBuffer e, SkillGit g}) tools({
  bool dryRun = false,
  String? root,
}) {
  final o = StringBuffer();
  final e = StringBuffer();
  final log = SkillLog(out: o, err: e, dryRun: dryRun);
  return (log: log, o: o, e: e, g: SkillGit(log, environment: env, root: root));
}

void main() {
  setUp(() {
    base = Directory(
      Directory.systemTemp
          .createTempSync('bk_csk_git_')
          .resolveSymbolicLinksSync(),
    );
    final cfg = File(p.join(base.path, 'gitconfig'))
      ..writeAsStringSync(
        '[user]\n\tname = t\n\temail = t@t\n[init]\n\tdefaultBranch = main\n',
      );
    env = {
      ...Platform.environment,
      'GIT_CONFIG_GLOBAL': cfg.path,
      'GIT_CONFIG_NOSYSTEM': '1',
    }..remove('TOM_WS_ROOT');
  });
  tearDown(() => base.deleteSync(recursive: true));

  group('the log (core_lib.sh)', () {
    test('BK-CSK-1: tom_log prefixes and streams, --quiet, tom_run, '
        'tom_step_done, tom_iso_date [2026-12-24]', () async {
      final o = StringBuffer(), e = StringBuffer();
      final log = SkillLog(out: o, err: e);
      log
        ..info('i')
        ..warn('w')
        ..error('x')
        ..step('s')
        ..log('odd', 'y');
      expect('$o', '[info] i\n[step] s\n[odd] y\n');
      expect('$e', '[warn] w\n[err]  x\n');
      final q = StringBuffer();
      SkillLog(out: q, err: StringBuffer(), quiet: true)
        ..info('gone')
        ..step('kept');
      expect('$q', '[step] kept\n');
      final d = StringBuffer();
      final dry = SkillLog(out: d, err: StringBuffer(), dryRun: true);
      var ran = false;
      expect(await dry.run(['git', 'push'], () async => ran = true), isTrue);
      expect(ran, isFalse);
      expect('$d', '[info] DRY-RUN: git push\n');
      final s = StringBuffer();
      SkillLog(out: s, err: StringBuffer())
        ..stepDone('k', 0)
        ..stepDone('k', 0, 'pulled')
        ..stepDone('k', 3, 'n')
        ..stepDone('k', 1, 'see above');
      expect('$s'.split('\n'), [
        '[step] k: ok',
        '[step] k: ok — pulled',
        '[step] k: DECISION NEEDED (exit=3) — n',
        '[step] k: FAIL (exit=1) — see above',
        '',
      ]);
      expect(
        skillIsoDate(DateTime.utc(2026, 3, 4, 5, 6, 7)),
        '2026-03-04T05:06:07Z',
      );
    });
  });

  group('the pure parts of git_lib.sh', () {
    test('BK-CSK-2: the secret scan names .env, *.pem, credentials.*, '
        'not a look-alike [2026-12-24]', () {
      final t = tools();
      expect(
        skillSecretScanPorcelain(
          [' M lib/a.dart', '?? notes.env.md'],
          'r',
          t.log,
        ),
        isTrue,
      );
      expect('${t.e}', isEmpty);
      expect(
        skillSecretScanPorcelain(
          [
            '?? .env',
            ' M cfg/server.pem',
            'A  x/credentials.json',
            '?? .env.local',
          ],
          'libs/lib',
          t.log,
        ),
        isFalse,
      );
      expect('${t.e}'.split('\n').where((l) => l.isNotEmpty).toList(), [
        '[err]    libs/lib: SECRET-LIKE PATH would be staged: .env — refusing auto-stage',
        '[err]    libs/lib: SECRET-LIKE PATH would be staged: cfg/server.pem — refusing auto-stage',
        '[err]    libs/lib: SECRET-LIKE PATH would be staged: x/credentials.json — refusing auto-stage',
        '[err]    libs/lib: SECRET-LIKE PATH would be staged: .env.local — refusing auto-stage',
      ]);
    });

    test('BK-CSK-3: both sides of a rename, quotes stripped; the sibling '
        'workspaces of repo_structure.md [2026-12-24]', () {
      expect(
        skillPorcelainAllPaths([
          'R  old.txt -> new.txt',
          ' M "a b.txt"',
          '?? x/',
        ]),
        ['old.txt', 'new.txt', 'a b.txt', 'x/'],
      );
      final root = p.join(base.path, 'root');
      write(p.join(root, 'repo_structure.md'), '''
# Structure

```yaml
sibling_repos:
  # a comment
  - name: alpha
    url: git@x:alpha.git   # inline
    has_ai: true
  - name: beta
    location: nested
```
''');
      final s = skillSiblingRepos(root);
      expect(s.map((x) => x.name), ['alpha', 'beta']);
      expect(s[0].abs, '${base.path}/alpha');
      expect(s[0].url, 'git@x:alpha.git');
      expect(s[0].hasAi, 'true');
      expect(s[1].abs, '$root/beta');
      expect(s[1].url, 'TBD');
      expect(skillSiblingRepos(base.path), isEmpty);
    });
  });

  group('tom_enable_repo_hooks (test_repo_hooks.sh)', () {
    String hookRepo(
      String name, {
      bool hook = false,
      bool guard = false,
      bool armed = false,
    }) {
      final dir = repo(name);
      if (hook) {
        write(p.join(dir, '.githooks', 'pre-commit'), '#!/bin/sh\nexit 0\n');
        git(dir, ['add', '.githooks/pre-commit']);
      }
      if (guard) {
        write(p.join(dir, 'tool', 'guard.dart'), '');
        git(dir, ['add', 'tool/guard.dart']);
      }
      if (hook || guard) git(dir, ['commit', '-qm', 'hook']);
      if (armed) git(dir, ['config', 'core.hooksPath', '.githooks']);
      return dir;
    }

    test('BK-CSK-4: armed; idempotent; no .githooks is inert, named, the '
        'config left unset; a missing guard named; no clone inert '
        '[2026-12-24]', () async {
      final t = tools();
      final complete = hookRepo('complete', hook: true, guard: true);
      expect(await t.g.enableRepoHooks(complete, ['tool/guard.dart']), isTrue);
      expect(
        out(complete, ['config', '--local', '--get', 'core.hooksPath']),
        '.githooks',
      );
      expect(
        '${t.o}',
        contains('hooks (complete): enabled core.hooksPath=.githooks'),
      );

      final already = hookRepo('already', hook: true, guard: true, armed: true);
      expect(await t.g.enableRepoHooks(already, ['tool/guard.dart']), isTrue);

      final noHook = hookRepo('no_hook', guard: true);
      final t3 = tools();
      expect(await t3.g.enableRepoHooks(noHook, ['tool/guard.dart']), isFalse);
      expect('${t3.e}', contains('pre-commit'));
      expect(
        out(noHook, ['config', '--local', '--get', 'core.hooksPath']),
        isEmpty,
      );

      final noGuard = hookRepo('no_guard', hook: true);
      final t4 = tools();
      expect(await t4.g.enableRepoHooks(noGuard, ['tool/guard.dart']), isFalse);
      expect('${t4.e}', contains('tool/guard.dart'));

      Directory(p.join(base.path, 'plain_dir')).createSync();
      final t5 = tools();
      expect(
        await t5.g.enableRepoHooks(p.join(base.path, 'plain_dir')),
        isFalse,
      );
      expect('${t5.e}${t5.o}', isEmpty);
    });
  });

  group('the git steps of git_lib.sh', () {
    test('BK-CSK-5: tom_ensure_on_branch: another branch, detached ahead, '
        'behind, diverged (merged, nothing lost) [2026-12-24]', () async {
      final t = tools();
      final r = repo('attach');
      git(r, ['checkout', '-q', '-b', 'other']);
      expect(await t.g.ensureOnBranch(r), isTrue);
      expect(out(r, ['symbolic-ref', '--short', 'HEAD']), 'main');

      git(r, ['checkout', '-q', '--detach']);
      commit(r, 'a.txt', 'a', 'detached ahead');
      final ahead = out(r, ['rev-parse', 'HEAD']);
      expect(await t.g.ensureOnBranch(r, 'main'), isTrue);
      expect(out(r, ['rev-parse', 'main']), ahead);
      expect(out(r, ['symbolic-ref', '--short', 'HEAD']), 'main');

      git(r, ['checkout', '-q', '--detach', 'HEAD~1']);
      expect(await t.g.ensureOnBranch(r), isTrue);
      expect(out(r, ['rev-parse', 'HEAD']), ahead, reason: 'B contains C');

      git(r, ['checkout', '-q', '--detach']);
      commit(r, 'd.txt', 'd', 'detached side');
      final side = out(r, ['rev-parse', 'HEAD']);
      git(r, ['checkout', '-q', 'main']);
      commit(r, 'm.txt', 'm', 'main side');
      git(r, ['checkout', '-q', '--detach', side]);
      expect(await t.g.ensureOnBranch(r), isTrue);
      expect(out(r, ['symbolic-ref', '--short', 'HEAD']), 'main');
      expect(
        git(r, [
          'merge-base',
          '--is-ancestor',
          side,
          'HEAD',
        ], check: false).exitCode,
        0,
      );
      expect(out(r, ['log', '--format=%s']), contains('main side'));
    });

    test('BK-CSK-6: tom_commit_paths commits exactly the named paths: a '
        'foreign staged file stays staged, _ai and an unmapped clone are '
        'dropped; the dry run commits nothing [2026-12-24]', () async {
      final t = tools(root: base.path);
      final r = repo('paths');
      write(p.join(r, 'mine.txt'), 'mine\n');
      write(p.join(r, 'foreign.txt'), 'foreign\n');
      git(r, ['add', 'foreign.txt']);
      repo('paths/nested');
      final porcelain = ['?? mine.txt', '?? nested/', '?? _ai'];
      expect(await t.g.porcelainDropEmbedded(r, porcelain), ['?? mine.txt']);
      expect(await t.g.porcelainUnmappedRepos(r), ['nested']);
      final dry = tools(dryRun: true, root: base.path);
      expect(await dry.g.commitPaths(r, 'msg', porcelain), isTrue);
      expect(
        '${dry.o}',
        contains("DRY-RUN: git -C $r commit -m 'msg' -- <1 path(s)>"),
      );
      expect(out(r, ['log', '--format=%s']), 'seed');
      expect(await t.g.commitPaths(r, 'only mine', porcelain), isTrue);
      expect(
        out(r, ['show', '--name-only', '--format=%s', 'HEAD']),
        'only mine\n\nmine.txt',
      );
      expect(out(r, ['diff', '--cached', '--name-only']), 'foreign.txt');
      expect(await t.g.commitPaths(r, 'nothing', const []), isTrue);
    });

    test('BK-CSK-7: tom_push_current absorbs a concurrent remote advance; '
        'nothing ahead is a no-op; is_clean [2026-12-24]', () async {
      final t = tools();
      final a = repo('pa', origin: true);
      final b = p.join(base.path, 'pb');
      git(base.path, ['clone', '-q', p.join(base.path, 'pa.git'), b]);
      expect(await t.g.isClean(a), 0);
      expect(await t.g.pushCurrent(a), isTrue);
      expect('${t.o}', isEmpty, reason: 'nothing ahead: no push');
      commit(b, 'b.txt', 'b', 'peer');
      git(b, ['push', '-q', 'origin', 'main']);
      commit(a, 'a.txt', 'a', 'mine');
      expect(await t.g.isClean(a), 1);
      expect(await t.g.pushCurrent(a), isTrue);
      expect(
        '${t.e}',
        contains('push rejected in $a — merging origin/main and retrying'),
      );
      final remote = out(p.join(base.path, 'pa.git'), [
        'log',
        '--format=%s',
        'main',
      ]);
      expect(remote, allOf(contains('peer'), contains('mine')));
      expect(await t.g.isClean(p.join(base.path, 'nowhere')), 2);
    });

    test('BK-CSK-8: tom_push_checked_out_branch: a branch origin lacks is '
        'named, not pushed; a real conflict on retry fails, aborted '
        '[2026-12-24]', () async {
      final t = tools();
      final a = repo('pc', origin: true);
      git(a, ['checkout', '-q', '-b', 'scratch']);
      commit(a, 's.txt', 's', 'scratch');
      expect(await t.g.pushCheckedOutBranch(a, 'pc'), isTrue);
      expect(
        '${t.e}',
        contains(
          "pc: on branch 'scratch', which origin does not have — not pushed",
        ),
      );
      expect(
        out(p.join(base.path, 'pc.git'), ['branch', '--list', 'scratch']),
        isEmpty,
      );

      git(a, ['checkout', '-q', 'main']);
      final b = p.join(base.path, 'pcb');
      git(base.path, ['clone', '-q', p.join(base.path, 'pc.git'), b]);
      commit(b, 'c.txt', 'theirs', 'theirs');
      git(b, ['push', '-q', 'origin', 'main']);
      commit(a, 'c.txt', 'ours', 'ours');
      final t2 = tools();
      expect(await t2.g.pushCheckedOutBranch(a, 'pc'), isFalse);
      expect('${t2.e}', contains('merge: non-gitlink conflict in $a'));
      expect('${t2.e}', contains('pc: push failed'));
      expect(File(p.join(a, '.git', 'MERGE_HEAD')).existsSync(), isFalse);
      expect(await t2.g.rebaseInProgress(a), isFalse);
    });
  });

  group(
    'the root and the test-tree guard (repos_lib.sh, test_tree_guard.sh)',
    () {
      test('BK-CSK-9: tom_root by TOM_WS_ROOT or the marker; a _wsnew root '
          'refused without its own GIT_CONFIG_GLOBAL, passed with it '
          '[2026-12-24]', () {
        final root = p.join(base.path, 'Code', 'myroot');
        write(p.join(root, '.tom', 'tom_root.yaml'), 'version: 1\n');
        Directory(p.join(root, 'deep', 'er')).createSync(recursive: true);
        expect(skillTomRoot(p.join(root, 'deep', 'er'), const {}), root);
        expect(skillTomRoot(base.path, const {'TOM_WS_ROOT': '/x'}), '/x');
        expect(skillTomRoot(base.path, const {}), isNull);
        expect(skillTestTreeRefusal(root, const {}), isNull);

        final tt = p.join(base.path, 'Code_wsnew', 'myroot');
        write(p.join(tt, '.tom', 'tom_root.yaml'), 'version: 1\n');
        final refusal = skillTestTreeRefusal(tt, {
          'GIT_CONFIG_GLOBAL': env['GIT_CONFIG_GLOBAL']!,
        }, who: 'tom_pull_code');
        expect(refusal, hasLength(3));
        expect(
          refusal!.first,
          startsWith('tom_pull_code: refused - the root $tt is a test tree'),
        );
        final cfg = p.join(base.path, 'Code_wsnew', 'gitconfig');
        write(cfg, '');
        expect(skillTestTreeRefusal(tt, {'GIT_CONFIG_GLOBAL': cfg}), isNull);

        final o = StringBuffer(), e = StringBuffer();
        final log = SkillLog(out: o, err: e);
        expect(
          skillTestTreeGuardScript(tt, {'GIT_CONFIG_GLOBAL': cfg}, log),
          0,
        );
        expect('$o', 'TOM_TEST_TREE_GUARD_OK $tt\n');
        expect(skillTestTreeGuardScript(tt, const {}, log), 2);
        expect(
          '$e',
          contains('GIT_CONFIG_GLOBAL (unset) is not a file inside'),
        );
      });
    },
  );
}
