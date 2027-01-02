/// `buildkit :skill-push-code` and `:skill-local-push` (build_tom
/// 04_wst2), the ports of `tom_push_code` and `tom_local_push`: the cases
/// of `fleet_fx_local_push_patch_branch_test.dart`, `test_lock_safety_net.sh` (push,
/// merge, dry run), the push parts of `fleet_fx_worktrees_test.dart` and the
/// single-host parts of `fleet_fx_symmetric_code_convergence_test.dart` (diverged
/// commits of several hosts converge through pull and local push, one host
/// after the other; a second round changes nothing), each on a fresh
/// fixture fleet.
///
/// Test IDs: BK-CSK-40..55.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/skill_code_fixture.dart';

late CodeFleet f;
late String h;

const b = codeForkBranch;

String all(CodeRun r) => '${r.out}${r.err}';

/// A stand-in for the dirty area's `tom_dw_local_preflight`: 3 and the
/// decision line when the fork holds uncommitted work.
Future<int> Function(String, String) dirtyPreflight(String repo) =>
    (skill, mode) async {
      final s = f.status(repo);
      if (mode != 'ask' || s.isEmpty) return 0;
      stdout.writeln('TOM_DIRTY_DECISION_DOC=<doc>');
      return 3;
    };

void main() {
  setUp(() {
    if (codeSkip != null) return;
    f = CodeFleet.build(hosts: 1);
    h = f.h(1);
    f.standInDrivers();
  });
  tearDown(() {
    if (codeSkip == null) f.dispose();
  });

  group('a fork on its patch branch (fleet_fx_local_push_patch_branch_test.dart)', () {
    test(
      'BK-CSK-40: level: nothing pushed, no failure, no main [2026-12-24]',
      () async {
        final before = f.tip('fork', b);
        final r = await runCode(f, h, [':skill-local-push', '--dirty=hold']);
        expect(r.exit, 0, reason: all(r));
        expect(f.tip('fork', b), before);
        expect(f.tip('fork', 'main'), isEmpty);
        expect(all(r), isNot(contains('push failed')));
      },
      skip: codeSkip,
    );

    test(
      'BK-CSK-41: ahead: pushed to origin/$b, no main created [2026-12-24]',
      () async {
        final fork = '$h/forks/fork';
        File('$fork/README.md')
            .writeAsStringSync('local\n', mode: FileMode.append);
        f.git(fork, ['commit', '-qam', 'local patch']);
        final r = await runCode(f, h, [':skill-local-push', '--dirty=hold']);
        expect(r.exit, 0, reason: all(r));
        expect(f.tip('fork', b), f.head(fork));
        expect(f.tip('fork', 'main'), isEmpty);
      },
      skip: codeSkip,
    );

    test('BK-CSK-42: no_upstream: left on its own branch, nothing pushed, '
        'named [2026-12-24]', () async {
      final fork = '$h/forks/fork';
      f.git(fork, ['checkout', '-q', '-b', 'scratch']);
      File('$fork/README.md').writeAsStringSync('s\n', mode: FileMode.append);
      f.git(fork, ['commit', '-qam', 'scratch work']);
      final r = await runCode(f, h, [':skill-local-push', '--dirty=hold']);
      expect(r.exit, 0, reason: all(r));
      expect(f.tip('fork', 'scratch'), isEmpty);
      expect(f.tip('fork', 'main'), isEmpty);
      expect(f.branchOf(fork), 'scratch');
      expect(r.err, contains("on branch 'scratch'"));
      expect(
        r.err,
        contains("LEFT  forks/fork: on branch 'scratch', repos.yaml says '$b'"),
      );
    }, skip: codeSkip);

    test('BK-CSK-43: detached: back on $b and pushed [2026-12-24]', () async {
      final fork = '$h/forks/fork';
      f.git(fork, ['checkout', '-q', '--detach']);
      File('$fork/README.md').writeAsStringSync('d\n', mode: FileMode.append);
      f.git(fork, ['commit', '-qam', 'detached patch']);
      final dh = f.head(fork);
      final r = await runCode(f, h, [':skill-local-push', '--dirty=hold']);
      expect(r.exit, 0, reason: all(r));
      expect(f.branchOf(fork), b);
      expect(f.tip('fork', b), dh);
      expect(r.out, contains("(forks/fork) detached - back on '$b'"));
    }, skip: codeSkip);

    test('BK-CSK-44: dirty: ask stops (exit 3, the decision, nothing pushed); '
        'hold pushes the committed work and leaves the file; commit-all '
        'commits it with the message and pushes [2026-12-24]', () async {
      final fork = '$h/forks/fork';
      f.commitFile(fork, 'committed.txt', 'c', 'committed');
      final ch = f.head(fork);
      write('$fork/wip.txt', 'wip\n');
      final ask = await runCode(f, h, [
        ':skill-local-push',
      ], preflight: dirtyPreflight(fork));
      expect(ask.exit, 3, reason: all(ask));
      expect(f.tip('fork', b), isNot(ch));
      expect(
        ask.out,
        contains(
          'DECISION NEEDED (exit=3) — decision needed on uncommitted work',
        ),
      );
      final hold = await runCode(f, h, [':skill-local-push', '--dirty=hold']);
      expect(hold.exit, 0, reason: all(hold));
      expect(f.tip('fork', b), ch);
      expect(f.status(fork, 'wip.txt'), isNotEmpty);
      expect(hold.err, contains('HELD  forks/fork: 1 path(s)'));
      final all1 = await runCode(f, h, [
        ':skill-local-push',
        '--dirty=commit-all',
        'fixture: commit-all',
      ]);
      expect(all1.exit, 0, reason: all(all1));
      expect(f.status(fork), isEmpty);
      expect(f.subjects('fork', b), contains('fixture: commit-all'));
    }, skip: codeSkip);

    test('BK-CSK-45: commit-all without a message: the default message; a '
        'secret-like file is not committed (exit 1) [2026-12-24]', () async {
      final lib = '$h/libs/lib';
      write('$lib/notes.txt', 'n\n');
      final r = await runCode(f, h, [
        ':skill-local-push',
        '--dirty=commit-all',
      ]);
      expect(r.exit, 0, reason: all(r));
      expect(
        f.subjects('lib').first,
        startsWith(
          'chore: local push - commit local work in libs/lib on host1 at ',
        ),
      );
      write('$lib/.env', 'SECRET=1\n');
      final s = await runCode(f, h, [
        ':skill-local-push',
        '--dirty=commit-all',
      ]);
      expect(s.exit, 1);
      expect(s.err, contains('libs/lib: secret-pattern files - not committed'));
      expect(f.status(lib, '.env'), isNotEmpty);
    }, skip: codeSkip);

    test('BK-CSK-46: usage: --dirty validated, one message at most '
        '(exit 2) [2026-12-24]', () async {
      final bad = await runCode(f, h, [':skill-local-push', '--dirty=maybe']);
      expect(bad.exit, 2);
      expect(
        bad.err,
        contains(
          "tom_local_push: --dirty must be ask, hold, usual or commit-all (got 'maybe')",
        ),
      );
      final two = await runCode(f, h, [
        ':skill-local-push',
        '--dirty=hold',
        'one',
        'two',
      ]);
      expect(two.exit, 2);
      expect(two.err, contains('one commit message at most'));
    }, skip: codeSkip);

    test('BK-CSK-47: push_code: the fork pushed to its patch branch; '
        'uncommitted work named, not staged (exit 1); an uncommitted .env '
        'refuses the run (exit 2), nothing pushed [2026-12-24]', () async {
      final fork = '$h/forks/fork';
      File('$fork/README.md').writeAsStringSync('p\n', mode: FileMode.append);
      f.git(fork, ['commit', '-qam', 'patch for push_code']);
      final ph = f.head(fork);
      final r = await runCode(f, h, [':skill-push-code']);
      expect(r.exit, 0, reason: all(r));
      expect(f.tip('fork', b), ph);
      expect(f.tip('fork', 'main'), isEmpty);
      expect(r.out, contains('=== forks/fork'));
      expect(r.out, contains('  unpushed:'));
      write('$h/libs/lib/untracked_work.txt', 'u\n');
      final d = await runCode(f, h, [':skill-push-code']);
      expect(d.exit, 1);
      expect(
        f.out('$h/libs/lib', ['diff', '--cached', '--name-only']),
        isEmpty,
      );
      expect(d.out, contains('  - libs/lib'));
      File('$fork/README.md').writeAsStringSync('q\n', mode: FileMode.append);
      f.git(fork, ['commit', '-qam', 'second patch']);
      write('$h/libs/lib/.env', 'SECRET=1\n');
      final s = await runCode(f, h, [':skill-push-code']);
      expect(s.exit, 2);
      expect(f.tip('fork', b), ph);
      expect(s.err.toLowerCase(), contains('secret'));
      expect(s.out, contains('FAIL (exit=2) — secret guard'));
    }, skip: codeSkip);

    test('BK-CSK-48: push_code: a detached root put back on its branch '
        'first, then pushed [2026-12-24]', () async {
      f.git(h, ['checkout', '-q', '--detach']);
      f.commitFile(h, 'notes.txt', 'n', 'root: detached');
      final r = await runCode(f, h, [':skill-push-code']);
      expect(r.exit, 0, reason: all(r));
      expect(f.branchOf(h), 'main');
      expect(f.tip('root', 'main'), f.head(h));
      expect(r.out, contains(".: detached - back on 'main' first"));
      expect(r.out, contains('RUN: tom_ensure_on_branch $h main'));
    }, skip: codeSkip);
  });

  group('the lock safety net (test_lock_safety_net.sh)', () {
    late String l;
    var n = 0;
    Future<(int, String)> stubDart(List<String> cmd, String cwd) async {
      if (cmd.skip(1).join(' ') != 'pub get --enforce-lockfile') return (9, '');
      if (cwd.endsWith('appbad')) {
        return (1, 'lock does not match pubspec.yaml');
      }
      return (0, '');
    }

    void apps() {
      l = '$h/libs/lib';
      for (final a in ['appok', 'appbad']) {
        write('$l/$a/pubspec.yaml', 'name: $a\n');
        write('$l/$a/bin/main.dart', 'void main() {}\n');
        write('$l/$a/lib/x.dart', '// x\n');
        write('$l/$a/pubspec.lock', 'packages: {}\n');
        write('$l/$a/.gitignore', '!/pubspec.lock\n');
      }
      f.git(l, ['add', '-A']);
      f.git(l, ['add', '-f', 'appok/pubspec.lock', 'appbad/pubspec.lock']);
      f.git(l, ['commit', '-qm', 'two applications']);
      f.git(l, ['push', '-q', 'origin', 'HEAD']);
    }

    void dirtyBoth() {
      n++;
      write(
        '$l/appok/pubspec.lock',
        'packages: {} # refreshed by an IDE, $n\n',
      );
      write('$l/appbad/pubspec.lock', 'packages: {} # stale\n');
      File('$l/appok/lib/x.dart')
          .writeAsStringSync('// edited\n', mode: FileMode.append);
    }

    test('BK-CSK-49: push: the resolving lock committed as Locks: refresh '
        '(host1) and pushed, the failing one and the source left, both '
        'named; the report names the lock commit [2026-12-24]', () async {
      apps();
      dirtyBoth();
      final r = await runCode(f, h, [
        ':skill-push-code',
      ], locksRunner: stubDart);
      expect(
        f.out(l, ['log', '-1', '--format=%s']),
        'Locks: refresh (host1)',
        reason: all(r),
      );
      expect(f.out(l, ['log', '-1', '--format=%b']), contains('- appok'));
      expect(
        f.out(l, ['show', '--name-only', '--format=', 'HEAD']),
        'appok/pubspec.lock',
      );
      expect(f.subjects('lib').first, 'Locks: refresh (host1)');
      expect(f.status(l, 'appbad/pubspec.lock'), startsWith(' M'));
      expect(r.err, contains('appbad/pubspec.lock does not resolve'));
      expect(f.status(l, 'appok/lib/x.dart'), startsWith(' M'));
      expect(r.out, contains('lock commits (Locks: refresh), per repository'));
      expect(r.out, matches(RegExp(r'libs/lib [0-9a-f]+ \(appok\)')));
      expect(r.exit, 1, reason: 'the source file is uncommitted work');
    }, skip: codeSkip);

    test(
      'BK-CSK-50: a repository in the middle of a merge: no lock touched; '
      '--dry-run commits nothing and says what it would [2026-12-24]',
      () async {
        apps();
        write('$l/appok/pubspec.lock', 'packages: {} # during a merge\n');
        final head = f.head(l);
        write('$l/.git/MERGE_HEAD', '$head\n');
        await runCode(f, h, [':skill-push-code'], locksRunner: stubDart);
        expect(f.head(l), head);
        expect(f.status(l, 'appok/pubspec.lock'), startsWith(' M'));
        File('$l/.git/MERGE_HEAD').deleteSync();
        final d = await runCode(f, h, [
          ':skill-push-code',
          '--dry-run',
        ], locksRunner: stubDart);
        expect(f.head(l), head);
        expect(
          d.out,
          contains('would commit Locks: refresh (host1) in libs/lib'),
        );
      },
      skip: codeSkip,
    );

    test('BK-CSK-68: push: a lock whose pubspec.yaml has uncommitted changes '
        'is not committed and is named as going with it '
        '(test_lock_safety_net.sh pubspec) [2026-12-29]', () async {
      apps();
      dirtyBoth();
      File('$l/appok/pubspec.yaml')
          .writeAsStringSync('dependencies: {}\n', mode: FileMode.append);
      final head = f.head(l);
      final r = await runCode(f, h, [
        ':skill-push-code',
      ], locksRunner: stubDart);
      expect(f.head(l), head, reason: all(r));
      expect(f.status(l, 'appok/pubspec.lock'), startsWith(' M'));
      expect(f.status(l, 'appok/pubspec.yaml'), startsWith(' M'));
      expect(
        all(r),
        contains('appok/pubspec.lock goes with its uncommitted pubspec.yaml'),
      );
    }, skip: codeSkip);

    test('BK-CSK-51: local push commits the resolving lock before the check '
        'for uncommitted work [2026-12-24]', () async {
      apps();
      write('$l/appok/pubspec.lock', 'packages: {} # refreshed\n');
      final r = await runCode(f, h, [
        ':skill-local-push',
        '--dirty=hold',
      ], locksRunner: stubDart);
      expect(r.exit, 0, reason: all(r));
      expect(f.subjects('lib').first, 'Locks: refresh (host1)');
      expect(f.status(l), isEmpty);
    }, skip: codeSkip);
  });

  group('run worktrees (fleet_fx_worktrees_test.dart, the push parts)', () {
    test('BK-CSK-52: push_code and local push --dirty=hold exit 0 with a run '
        'tree under .worktrees: nothing of it walked, pushed or committed '
        '[2026-12-24]', () async {
      final wt = '$h/.worktrees/r1', wl = '$wt/libs/lib';
      f.git(h, ['worktree', 'add', '-q', '-b', 'run/r1', wt]);
      f.git('$h/libs/lib', ['worktree', 'add', '-q', '-b', 'run/r1', wl]);
      f.commitFile(
        wl,
        'run.txt',
        'run work',
        'run r1: committed on the run branch',
      );
      final runCommit = f.head(wl);
      write('$wl/wip_run.txt', 'in progress\n');
      void untouched() {
        expect(f.tip('lib', 'run/r1'), isEmpty);
        expect(f.tip('root', 'run/r1'), isEmpty);
        expect(f.status(wl, 'wip_run.txt'), isNotEmpty);
        expect(f.out(wl, ['rev-parse', 'run/r1']), runCommit);
        expect(
          f.git('$h/libs/lib', [
            'merge-base',
            '--is-ancestor',
            runCommit,
            'main',
          ], check: false).exitCode,
          isNot(0),
        );
        expect(f.out(h, ['ls-files', '.worktrees']), isEmpty);
        expect(f.out(h, ['worktree', 'list']), contains('.worktrees/r1 '));
      }

      final pc = await runCode(f, h, [':skill-push-code']);
      expect(pc.exit, 0, reason: all(pc));
      expect(all(pc), isNot(contains('worktrees')));
      expect(pc.out, isNot(contains('  - .\n')));
      untouched();
      final lp = await runCode(f, h, [':skill-local-push', '--dirty=hold']);
      expect(lp.exit, 0, reason: all(lp));
      expect(all(lp), isNot(contains('worktrees')));
      untouched();
    }, skip: codeSkip);
  });

  // Three hosts through two rounds of pull and local push: on Windows each
  // git process is slow enough that the file's five minutes do not suffice
  // (legiondary01, 2026-12-29: over five minutes for BK-CSK-53).
  group(
    'convergence on single hosts (fleet_fx_symmetric_code_convergence_test.dart)',
    timeout: Timeout.factor(Platform.isWindows ? 4 : 1),
    () {
      late CodeFleet g;
      setUp(() {
        if (codeSkip != null) return;
        g = CodeFleet.build(hosts: 3, prefix: 'bk_csk_conv_');
        g.standInDrivers();
      });
      tearDown(() {
        if (codeSkip == null) g.dispose();
      });

      String hd(int n, String rel) => g.head(p.join(g.h(n), rel));

      test(
        'BK-CSK-53: diverged unpushed commits of three hosts converge by pull '
        'and local push host after host, twice round; a further round changes '
        'nothing [2026-12-24]',
        () async {
          g.commitFile(
            '${g.h(1)}/libs/lib',
            'from_host1.txt',
            'host1',
            'lib: host1',
          );
          g.commitFile(
            '${g.h(3)}/libs/lib',
            'from_host3.txt',
            'host3',
            'lib: host3',
          );
          g.commitFile(
            '${g.h(2)}/code/app',
            'from_host2.txt',
            'host2',
            'app: host2',
          );
          g.commitFile(
            '${g.h(3)}/code/app/inner',
            'from_host3.txt',
            'host3',
            'inner: host3',
          );
          g.commitFile(g.h(2), 'notes_host2.txt', 'host2', 'root: host2');
          Future<void> round() async {
            for (final n in [1, 2, 3]) {
              // The hosts hold unpushed commits on purpose and publish them with
              // the local push next: --dirty=hold (repo_skills.md § 2.4, rule 6
              // asks about them otherwise).
              final pull = await runCode(g, g.h(n), [
                ':skill-pull-code',
                '--dirty=hold',
              ]);
              expect(pull.exit, 0, reason: all(pull));
              final push = await runCode(g, g.h(n), [
                ':skill-local-push',
                '--dirty=hold',
              ]);
              expect(push.exit, 0, reason: all(push));
            }
          }

          await round();
          expect(
            g.out('${g.h(1)}/libs/lib', ['log', '--format=%s']),
            isNot(contains('lib: host3')),
            reason: 'one round: the first host lacks the last one\'s commit',
          );
          await round();
          for (final (rel, name) in [
            ('libs/lib', 'lib'),
            ('code/app', 'app'),
            ('code/app/inner', 'inner'),
            ('.', 'root'),
          ]) {
            final o = g.tip(name, 'main');
            expect(
              [hd(1, rel), hd(2, rel), hd(3, rel)],
              [o, o, o],
              reason: rel,
            );
          }
          expect(g.subjects('lib'), containsAll(['lib: host1', 'lib: host3']));
          expect(g.subjects('app'), contains('app: host2'));
          expect(g.subjects('inner'), contains('inner: host3'));
          expect(g.subjects('root'), contains('root: host2'));
          final before = [
            for (final n in [1, 2, 3])
              for (final r in ['.', 'libs/lib', 'code/app', 'code/app/inner'])
                hd(n, r),
          ];
          await round();
          expect([
            for (final n in [1, 2, 3])
              for (final r in ['.', 'libs/lib', 'code/app', 'code/app/inner'])
                hd(n, r),
          ], before);
        },
        skip: codeSkip,
      );

      test('BK-CSK-54: suffix and guard: a test root under _wsnew runs with '
          'its folder\'s git configuration, and is refused without it, nothing '
          'pushed [2026-12-24]', () async {
        g.commitFile(
          '${g.h(1)}/libs/lib',
          'from_host1.txt',
          'host1',
          'lib: host1',
        );
        final ws = '${g.hosts}_wsnew';
        Directory(g.hosts).renameSync(ws);
        final root = '$ws/host1';
        final refused = await runCode(g, root, [
          ':skill-local-push',
          '--dirty=hold',
        ]);
        expect(refused.exit, 2);
        expect(
          refused.err,
          contains('tom_local_push: refused - the root $root is a test tree'),
        );
        expect(g.subjects('lib'), isNot(contains('lib: host1')));
        File(g.env['GIT_CONFIG_GLOBAL']!).copySync('$ws/gitconfig');
        final ok = await runCode(
          g,
          root,
          [':skill-local-push', '--dirty=hold'],
          extraEnv: {'GIT_CONFIG_GLOBAL': '$ws/gitconfig'},
        );
        expect(ok.exit, 0, reason: all(ok));
        expect(g.subjects('lib'), contains('lib: host1'));
      }, skip: codeSkip);
    },
  );

  group('push_code usage', () {
    test('BK-CSK-55: an unknown argument is exit 2 [2026-12-24]', () async {
      final r = await runCode(f, h, [':skill-push-code', 'extra']);
      expect(r.exit, 2);
      expect(r.err, contains('tom_push_code: unknown argument(s): extra'));
    }, skip: codeSkip);
  });
}
