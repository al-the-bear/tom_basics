/// `buildkit :skill-pull-code` (build_tom 04_wst2), the port of
/// `tom_pull_code`: the cases of `fleet_fx_pull_code_remote_tips_test.dart`,
/// `fleet_fx_pull_code_replaced_history_test.dart`, `fleet_fx_moved_entry_moved_test.dart` and
/// the pull part of `fleet_fx_new_entry_cloned_test.dart`, each on a fresh fixture
/// fleet (`make_fixture_repos.sh`), plus the usage errors and a comparison
/// with the script's output on two identical fleets.
///
/// The rules for pull and reconcile (repo_skills.md § 2.4, al_the_bear
/// pullrules1 / pullparity1): BK-CSK-34..37.
///
/// Test IDs: BK-CSK-20..37.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/skill_code_fixture.dart';

late CodeFleet f;
late String h1;
late String h2;

bool inProgress(String repo) =>
    File(p.join(repo, '.git', 'MERGE_HEAD')).existsSync() ||
    Directory(p.join(repo, '.git', 'rebase-merge')).existsSync() ||
    Directory(p.join(repo, '.git', 'rebase-apply')).existsSync();

/// Lines of the run, both streams.
String all(CodeRun r) => '${r.out}${r.err}';

void main() {
  setUp(() {
    if (codeSkip != null) return;
    f = CodeFleet.build();
    h1 = f.h(1);
    h2 = f.h(2);
  });
  tearDown(() {
    if (codeSkip == null) f.dispose();
  });

  // BK-CSK-21, -22, -23 and -25 hold local commits on purpose: --dirty=hold,
  // as their shell fixtures do; the ask before a pull (repo_skills.md § 2.4,
  // rule 6) is BK-CSK-33's.
  group('remote tips (fleet_fx_pull_code_remote_tips_test.dart)', () {
    test('BK-CSK-20: tips: a remote merge history arrives as is, twice exit 0, '
        'no conflict reported [2026-12-24]', () async {
      final l2 = '$h2/libs/lib';
      f.commitFile(l2, 'f.txt', 'base', 'f base');
      f.git(l2, ['push', '-q', 'origin', 'HEAD:main']);
      f.git('$h1/libs/lib', ['pull', '-q', '--ff-only', 'origin', 'main']);
      f.git(l2, ['checkout', '-q', '-b', 'side']);
      f.commitFile(l2, 'f.txt', 'modified', 'modify f');
      f.git(l2, ['checkout', '-q', 'main']);
      f.git(l2, ['rm', '-q', 'f.txt']);
      f.git(l2, ['commit', '-q', '-m', 'delete f']);
      f.git(l2, ['merge', '-q', '-s', 'ours', '--no-edit', 'side']);
      f.git(l2, ['push', '-q', 'origin', 'HEAD:main']);
      final r1 = await runCode(f, h1, [':skill-pull-code']);
      final r2 = await runCode(f, h1, [':skill-pull-code']);
      expect('${r1.exit}${r2.exit}', '00', reason: all(r1) + all(r2));
      final lib = '$h1/libs/lib';
      expect(f.head(lib), f.tip('lib', 'main'));
      expect(f.branchOf(lib), 'main');
      expect(f.status(lib), isEmpty);
      expect(inProgress(lib), isFalse);
      expect(all(r1).toLowerCase(), isNot(contains('conflict')));
    }, skip: codeSkip);

    test('BK-CSK-21: conflict: only libs/lib failed, no merge in progress, the '
        'local commit kept, code/app still pulled [2026-12-24]', () async {
      f.commitFile('$h2/libs/lib', 'g.txt', 'remote', 'remote g');
      f.git('$h2/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
      f.commitFile('$h2/code/app', 'a.txt', 'remote app', 'remote app');
      f.git('$h2/code/app', ['push', '-q', 'origin', 'HEAD:main']);
      f.commitFile('$h1/libs/lib', 'g.txt', 'local', 'local g');
      final mine = f.head('$h1/libs/lib');
      final r = await runCode(f, h1, [':skill-pull-code', '--dirty=hold']);
      expect(r.exit, isNot(0));
      expect(RegExp('FAILED').allMatches(all(r)).length, 1, reason: all(r));
      expect(r.err, contains('FAILED libs/lib'));
      expect(inProgress('$h1/libs/lib'), isFalse);
      expect(f.head('$h1/libs/lib'), mine);
      expect(f.head('$h1/code/app'), f.tip('app', 'main'));
    }, skip: codeSkip);

    test('BK-CSK-22: merge: diverged without a conflict and nothing '
        'uncommitted is merged, not pushed [2026-12-24]', () async {
      f.commitFile('$h2/libs/lib', 'r.txt', 'remote', 'remote r');
      f.git('$h2/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
      f.commitFile('$h1/libs/lib', 'l.txt', 'local', 'local l');
      final r = await runCode(f, h1, [':skill-pull-code', '--dirty=hold']);
      expect(r.exit, 0, reason: all(r));
      final log = f.out('$h1/libs/lib', ['log', '--format=%s']);
      expect(log, allOf(contains('remote r'), contains('local l')));
      expect(f.subjects('lib'), isNot(contains('local l')));
      expect(
        r.out,
        contains('libs/lib: merged 1 remote commit(s) into 1 local'),
      );
    }, skip: codeSkip);

    test(
      'BK-CSK-23: dirty: diverged with uncommitted tracked work is left, '
      'exit 1; fork: a diverged fork fails, not merged [2026-12-24]',
      () async {
        f.commitFile('$h2/libs/lib', 'r.txt', 'remote', 'remote r');
        f.git('$h2/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
        f.commitFile('$h1/libs/lib', 'l.txt', 'local', 'local l');
        File('$h1/libs/lib/l.txt')
            .writeAsStringSync('wip\n', mode: FileMode.append);
        final f1 = '$h1/forks/fork', f2 = '$h2/forks/fork';
        f.commitFile(f2, 'p.txt', 'remote patch', 'remote patch');
        f.git(f2, ['push', '-q', 'origin', 'HEAD:$codeForkBranch']);
        f.commitFile(f1, 'q.txt', 'local patch', 'local patch');
        final fmine = f.head(f1);
        final r = await runCode(f, h1, [':skill-pull-code', '--dirty=hold']);
        expect(r.exit, 1);
        expect(r.err, contains('LEFT   libs/lib'));
        expect(
          f.out('$h1/libs/lib', ['log', '--format=%s']),
          isNot(contains('remote r')),
        );
        expect(File('$h1/libs/lib/l.txt').readAsStringSync(), contains('wip'));
        expect(r.err, contains('FAILED forks/fork'));
        expect(f.head(f1), fmine);
      },
      skip: codeSkip,
    );
  });

  group('replaced history (fleet_fx_pull_code_replaced_history_test.dart)', () {
    test(
      'BK-CSK-24: a replaced origin history is named, nothing merged, '
      'origin keeps the new history; others still pulled [2026-12-24]',
      () async {
        final oldHead = f.head('$h1/libs/lib');
        final fresh = p.join(f.base, 'fresh');
        f.git(f.base, ['init', '-q', '-b', 'main', fresh]);
        write('$fresh/f.txt', 'one\ntwo\nthree\n');
        f.git(fresh, ['add', '-A']);
        f.git(fresh, ['commit', '-qm', 'new root']);
        f.git(fresh, [
          'push',
          '-q',
          '--force',
          p.join(f.remotes, 'lib.git'),
          'main',
        ]);
        final newHead = f.tip('lib', 'main');
        f.commitFile('$h2/code/app', 'three.txt', 'three', 'app three');
        f.git('$h2/code/app', ['push', '-q', 'origin', 'HEAD:main']);
        final r = await runCode(f, h1, [':skill-pull-code']);
        expect(r.exit, isNot(0));
        expect(f.head('$h1/libs/lib'), oldHead);
        expect(all(r), contains('libs/lib'));
        expect(all(r).toLowerCase(), contains('re-clone'));
        expect(f.tip('lib', 'main'), newHead);
        expect(
          f.out(p.join(f.remotes, 'lib.git'), ['rev-list', '--count', 'main']),
          '1',
        );
        expect(f.head('$h1/code/app'), f.tip('app', 'main'));
      },
      skip: codeSkip,
    );
  });

  group('moved entries (fleet_fx_moved_entry_moved_test.dart)', () {
    test('BK-CSK-25: moved: the clone goes to the new path with its unpushed '
        'commit and untracked file, reported [2026-12-24]', () async {
      final lib1 = '$h1/libs/lib';
      f.commitFile(lib1, 'mine.txt', 'local', 'unpushed on host1');
      final mine = f.head(lib1);
      write('$lib1/untracked.txt', 'scratch\n');
      Directory('$h2/shelf').createSync();
      Directory('$h2/libs/lib').renameSync('$h2/shelf/lib');
      File('$h2/.gitignore')
          .writeAsStringSync('/shelf/\n', mode: FileMode.append);
      f.git(h2, ['add', '.gitignore']);
      f.editYaml(
        h2,
        (t) => t.replaceFirst('path: libs/lib,', 'path: shelf/lib,'),
        'repos.yaml: libs/lib -> shelf/lib',
      );
      final r = await runCode(f, h1, [':skill-pull-code', '--dirty=hold']);
      expect(r.exit, 0, reason: all(r));
      expect(f.head('$h1/shelf/lib'), mine);
      expect(File('$h1/shelf/lib/untracked.txt').existsSync(), isTrue);
      expect(
        FileSystemEntity.typeSync('$lib1/.git'),
        FileSystemEntityType.notFound,
      );
      expect(r.out, contains('moved in repos.yaml'));
    }, skip: codeSkip);

    test('BK-CSK-26: url: origin re-pointed, the commit on the new origin '
        'arrives, reported [2026-12-24]', () async {
      f.git(f.base, [
        'clone',
        '-q',
        '--bare',
        p.join(f.remotes, 'app.git'),
        p.join(f.remotes, 'app2.git'),
      ]);
      f.editYaml(
        h2,
        (t) => t.replaceAll('${f.urlBase}app.git', '${f.urlBase}app2.git'),
        'app2',
      );
      final s = p.join(f.base, 'app2_other');
      f.git(f.base, ['clone', '-q', p.join(f.remotes, 'app2.git'), s]);
      f.commitFile(s, 'new.txt', 'new', 'on app2');
      f.git(s, ['push', '-q', 'origin', 'HEAD:main']);
      final r = await runCode(f, h1, [':skill-pull-code']);
      expect(r.exit, 0, reason: all(r));
      expect(
        f.out('$h1/code/app', ['config', 'remote.origin.url']),
        '${f.urlBase}app2.git',
      );
      expect(
        f.out('$h1/code/app', ['log', '--format=%s']),
        contains('on app2'),
      );
      expect(r.out, contains('origin re-pointed'));
    }, skip: codeSkip);

    test('BK-CSK-27: twice: two unknown clones of the url are not moved, exit '
        '1, both left [2026-12-24]', () async {
      f.editYaml(
        h2,
        (t) => t.replaceFirst('path: libs/lib,', 'path: shelf/lib,'),
        'shelf',
      );
      final c = Process.runSync('cp', [
        '-R',
        '$h1/libs/lib',
        '$h1/libs/lib_copy',
      ]);
      expect(c.exitCode, 0);
      final r = await runCode(f, h1, [':skill-pull-code']);
      expect(r.exit, 1);
      expect(r.err, contains('two unknown clones'));
      expect(Directory('$h1/libs/lib/.git').existsSync(), isTrue);
      expect(Directory('$h1/libs/lib_copy/.git').existsSync(), isTrue);
      expect(
        FileSystemEntity.typeSync('$h1/shelf/lib/.git'),
        FileSystemEntityType.notFound,
      );
    }, skip: codeSkip);

    test('BK-CSK-28: test tree: a mirror origin is never re-pointed, said '
        'so; without its own git configuration the guard refuses (exit 2) '
        '[2026-12-24]', () async {
      final ws = '${f.hosts}_wsnew';
      Directory(f.hosts).renameSync(ws);
      final tt = '$ws/host1';
      File(f.env['GIT_CONFIG_GLOBAL']!).copySync('$ws/gitconfig');
      f.git(f.base, [
        'clone',
        '-q',
        '--bare',
        p.join(f.remotes, 'app.git'),
        p.join(f.remotes, 'app_mirror.git'),
      ]);
      f.git('$tt/code/app', [
        'remote',
        'set-url',
        'origin',
        '${f.urlBase}app_mirror.git',
      ]);
      final refused = await runCode(f, tt, [':skill-pull-code']);
      expect(refused.exit, 2);
      expect(
        refused.err,
        contains('tom_pull_code: refused - the root $tt is a test tree'),
      );
      final r = await runCode(
        f,
        tt,
        [':skill-pull-code'],
        extraEnv: {'GIT_CONFIG_GLOBAL': '$ws/gitconfig'},
      );
      expect(r.exit, 0, reason: all(r));
      expect(
        f.out('$tt/code/app', ['config', 'remote.origin.url']),
        '${f.urlBase}app_mirror.git',
      );
      expect(r.out, contains("a test tree's origin, left as it is"));
      expect(all(r), isNot(contains('origin re-pointed')));
    }, skip: codeSkip);
  });

  group('new entries (fleet_fx_new_entry_cloned_test.dart, the pull part)', () {
    test('BK-CSK-29: pull_added: an entry another host added is cloned on its '
        'branch from its url, reported [2026-12-24]', () async {
      f.bare('newpkg');
      final yaml = File('$h2/repos.yaml');
      yaml.writeAsStringSync(
        yaml.readAsStringSync().replaceFirst(
          '\nlinks:',
          '\n  - {path: pkgs/newpkg, url: "${f.urlBase}newpkg.git", kind: code, branch: main}\nlinks:',
        ),
      );
      File('$h2/.gitignore')
          .writeAsStringSync('/pkgs/\n', mode: FileMode.append);
      f.git(h2, ['add', 'repos.yaml', '.gitignore']);
      f.git(h2, ['commit', '-qm', 'repos.yaml: pkgs/newpkg']);
      f.git(h2, ['push', '-q', 'origin', 'HEAD:main']);
      final r = await runCode(f, h1, [':skill-pull-code']);
      expect(r.exit, 0, reason: all(r));
      expect(f.branchOf('$h1/pkgs/newpkg'), 'main');
      expect(
        f.out('$h1/pkgs/newpkg', ['config', 'remote.origin.url']),
        '${f.urlBase}newpkg.git',
      );
      expect(r.out, contains('pkgs/newpkg: now present'));
    }, skip: codeSkip);

    test('BK-CSK-30: pull_nested: a parent and the clone inside it both '
        'cloned, top-down [2026-12-24]', () async {
      Directory('$h1/code/app').deleteSync(recursive: true);
      final r = await runCode(f, h1, [':skill-pull-code']);
      expect(r.exit, 0, reason: all(r));
      expect(Directory('$h1/code/app/.git').existsSync(), isTrue);
      expect(Directory('$h1/code/app/inner/.git').existsSync(), isTrue);
      expect(
        f.out('$h1/code/app/inner', ['config', 'remote.origin.url']),
        '${f.urlBase}inner.git',
      );
    }, skip: codeSkip);

    test('BK-CSK-31: an upstream moved off its pin is put back; --dry-run '
        'changes nothing and says what it would [2026-12-24]', () async {
      final up = '$h1/up/up';
      final pin = f.manifest['FIXTURE_UP_PIN']!;
      f.git(up, ['checkout', '-q', '--detach']);
      f.commitFile(up, 'x.txt', 'x', 'off the pin');
      final off = f.head(up);
      f.commitFile('$h2/libs/lib', 'r.txt', 'remote', 'remote r');
      f.git('$h2/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
      final before = f.head('$h1/libs/lib');
      final dry = await runCode(f, h1, [':skill-pull-code', '--dry-run']);
      expect(dry.exit, 0, reason: all(dry));
      expect(f.head(up), off);
      expect(f.head('$h1/libs/lib'), before);
      expect(
        dry.out,
        contains('DRY-RUN: git -C $h1/libs/lib merge -q --ff-only origin/main'),
      );
      final r = await runCode(f, h1, [':skill-pull-code', '--quiet']);
      expect(r.exit, 0, reason: all(r));
      expect(f.head(up), pin);
      expect(r.out, isNot(contains('[info]')));
    }, skip: codeSkip);
  });

  group('usage', () {
    test('BK-CSK-32: an unknown argument, an undeclared option and a missing '
        'fleet setup are exit 2 [2026-12-24]', () async {
      final r = await runCode(f, h1, [':skill-pull-code', 'extra']);
      expect(r.exit, 2);
      expect(r.err, contains('tom_pull_code: unknown argument(s): extra'));
      final o = await runCode(f, h1, [':skill-pull-code', '--bogus']);
      expect(o.exit, 2, reason: o.err);
      expect(o.err, contains('has no option'));
      File('$h1/.tom/fleet.yaml').deleteSync();
      File('$h1/.tom/machine_id').deleteSync();
      final s = await runCode(f, h1, [':skill-pull-code']);
      expect(s.exit, 2);
      expect(s.err, contains('fleet.yaml is missing'));
    }, skip: codeSkip);
  });

  group('the rules for pull and reconcile (repo_skills.md § 2.4)', () {
    test(
      'BK-CSK-34: --targets takes the recorded commit, not the later one on '
      'origin; a repository it does not name takes origin and is named; a '
      'bad --dirty or an unreadable --targets is exit 2 [2026-12-27]',
      () async {
        final lib2 = '$h2/libs/lib';
        f.commitFile(lib2, 't1.txt', 'one', 'lib: t1');
        f.git(lib2, ['push', '-q', 'origin', 'HEAD:main']);
        final t1 = f.head(lib2);
        f.commitFile(lib2, 't2.txt', 'two', 'lib: t2 (later)');
        f.git(lib2, ['push', '-q', 'origin', 'HEAD:main']);
        Directory('$h1/ztmp').createSync(recursive: true);
        File('$h1/ztmp/targets.tsv').writeAsStringSync('libs/lib\t$t1\n');
        final r = await runCode(f, h1, [
          ':skill-pull-code',
          '--targets=ztmp/targets.tsv',
        ]);
        expect(r.exit, 0, reason: all(r));
        expect(f.head('$h1/libs/lib'), t1, reason: 'exactly the target');
        expect(
          r.err,
          contains('code/app: not in the target - takes origin/main'),
        );
        final bad = await runCode(f, h1, [':skill-pull-code', '--dirty=maybe']);
        expect(bad.exit, 2);
        expect(bad.err, contains('--dirty must be ask, hold or usual'));
        final none = await runCode(f, h1, [
          ':skill-pull-code',
          '--targets=ztmp/none.tsv',
        ]);
        expect(none.exit, 2);
        expect(none.err, contains('--targets file not readable'));
      },
      skip: codeSkip,
    );

    test('BK-CSK-35: a conflict of real changes (--dirty=hold) is printed as '
        'TOM_CONFLICT, aborted, and asked about in the decision document '
        '(DWC); exit 3 when it is the only failure [2026-12-27]', () async {
      f.commitFile('$h2/libs/lib', 'g.txt', 'remote', 'remote g');
      f.git('$h2/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
      f.commitFile('$h1/libs/lib', 'g.txt', 'local', 'local g');
      final mine = f.head('$h1/libs/lib');
      final r = await runCode(f, h1, [':skill-pull-code', '--dirty=hold']);
      expect(r.exit, 3, reason: all(r));
      expect(r.out, contains('TOM_CONFLICT\tlibs/lib\tg.txt\t$mine\t'));
      expect(f.head('$h1/libs/lib'), mine);
      expect(inProgress('$h1/libs/lib'), isFalse);
      final doc = RegExp(
        r'^TOM_DIRTY_DECISION_DOC=(.+)$',
        multiLine: true,
      ).firstMatch(r.out)![1]!;
      expect(
        File(doc).readAsStringSync(),
        contains('❓ DWC-1 — host1 · libs/lib'),
      );
      expect(r.err, contains('decided in the decision document'));
    }, skip: codeSkip);

    test('BK-CSK-36: untracked files are reported and do not stop the pull; '
        'an uncommitted real change does (exit 3, nothing pulled), '
        '--dirty=hold pulls around it [2026-12-27]', () async {
      f.commitFile('$h2/libs/lib', 'r.txt', 'remote', 'remote r');
      f.git('$h2/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
      File('$h1/libs/lib/scratch.txt').writeAsStringSync('scratch\n');
      var r = await runCode(f, h1, [':skill-pull-code']);
      expect(r.exit, 0, reason: all(r));
      expect(all(r), contains('1 untracked file(s) that are not ignored'));
      expect(File('$h1/libs/lib/scratch.txt').existsSync(), isTrue);
      f.commitFile('$h2/libs/lib', 's.txt', 'remote', 'remote s');
      f.git('$h2/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
      final before = f.head('$h1/libs/lib');
      File('$h1/libs/lib/README.md').writeAsStringSync('edit\n');
      r = await runCode(f, h1, [':skill-pull-code']);
      expect(r.exit, 3, reason: all(r));
      expect(f.head('$h1/libs/lib'), before, reason: 'nothing pulled');
      r = await runCode(f, h1, [':skill-pull-code', '--dirty=hold']);
      expect(r.exit, 0, reason: all(r));
      expect(f.head('$h1/libs/lib'), isNot(before));
    }, skip: codeSkip);

    test(
      'BK-CSK-37: a local commit in an upstream entry is not asked about '
      '(pinned, never pushed): the pull puts it back at its pin [2026-12-27]',
      () async {
        final up = '$h1/up/up';
        f.git(up, ['checkout', '-q', '--detach']);
        f.commitFile(up, 'x.txt', 'x', 'off the pin');
        final r = await runCode(f, h1, [':skill-pull-code']);
        expect(r.exit, 0, reason: all(r));
        expect(f.head(up), f.manifest['FIXTURE_UP_PIN']);
        expect(all(r), isNot(contains('DECISION NEEDED')));
      },
      skip: codeSkip,
    );
  });

  group('parity with tom_pull_code.sh', () {
    test(
      'BK-CSK-33: the same tree, the same lines (paths, origins and the '
      "decision document's time normalised); a diverged pull with local "
      'commits asks first (repo_skills.md § 2.4, rule 6) [2026-12-24]',
      () async {
        final g = CodeFleet.build(prefix: 'bk_csk_par_');
        addTearDown(g.dispose);
        void prepare(CodeFleet x) {
          final a = x.h(1), b = x.h(2);
          x.commitFile('$b/libs/lib', 'r.txt', 'remote', 'remote r');
          x.git('$b/libs/lib', ['push', '-q', 'origin', 'HEAD:main']);
          x.commitFile('$a/libs/lib', 'l.txt', 'local', 'local l');
          x.commitFile('$b/code/app', 'g.txt', 'remote', 'remote g');
          x.git('$b/code/app', ['push', '-q', 'origin', 'HEAD:main']);
          x.commitFile('$a/code/app', 'g.txt', 'local', 'local g');
          x.standInDrivers();
        }

        prepare(f);
        prepare(g);
        final dart = await runCode(f, h1, [':skill-pull-code']);
        final script = runScript(g, g.h(1), 'tom_pull_code', []);
        // The decision document is named by the second it is written in;
        // the two runs are seconds apart.
        String norm(String s, CodeFleet x) => s
            .replaceAll(x.dest, '<fleet>')
            .replaceAll(x.urlBase, '<url>')
            .replaceAll(
              RegExp(r'tom_dirty_work_\d{8}_\d{6}'),
              'tom_dirty_work_<stamp>',
            )
            .replaceAll(RegExp(r'\b[0-9a-f]{7,40}\b'), '<sha>');
        expect(dart.exit, script.exit);
        expect(norm(dart.out, f), norm(script.out, g));
        expect(norm(dart.err, f), norm(script.err, g));
        // repo_skills.md § 2.4, rule 6: a pull that finds local commits with
        // real changes on no remote asks first - exit 3, nothing pulled, one
        // decision document with a question for each repository.
        expect(dart.exit, 3);
        final doc = RegExp(
          r'^TOM_DIRTY_DECISION_DOC=(.+)$',
          multiLine: true,
        ).firstMatch(dart.out)![1]!;
        final text = File(doc).readAsStringSync();
        expect(text, contains('❓ DWU-1 — host1 · '));
        expect(text, contains('❓ DWU-2 — host1 · '));
        expect(text, contains('local l'));
        expect(text, contains('local g'));
      },
      skip: codeSkip ?? (codeScriptsRun ? null : 'bash / python3 with PyYAML'),
    );
  });
}
