/// `:skill-stash-triage` (build_tom 04_wst2), the port of the fleet skill
/// `tom_stash_triage`: the cases of `_lib/fixtures/test_stash_triage.sh` on
/// real repositories with real stashes (no ssh, no network), plus the walk
/// over the repo-based quests of `_ai` and the refusals. Where the skill
/// script can run (python3 with PyYAML), the command's stdout, stderr and
/// exit code are compared with the script's on the same tree.
///
/// Test IDs: BK-STT-10..17.
@TestOn('vm')
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/stash/stash_triage_decisions.dart';
import 'package:tom_build_kit/src/v2/skill/stash/stash_triage_git.dart';

import 'helpers/skill_stash_fixture.dart';

final _skip = stashSkills == null
    ? 'the fleet skills (.claude/skills) are not above this package'
    : null;

/// Expects the command's run [dart] to equal the script's [script].
void expectParity(
  ({int exit, String out, String err}) dart,
  ({int exit, String out, String err}) script,
) {
  expect(dart.out, script.out, reason: 'stdout');
  expect(dart.err, script.err, reason: 'stderr');
  expect(dart.exit, script.exit, reason: 'exit');
}

void main() {
  late StashSandbox box;
  setUp(() => box = StashSandbox());
  tearDown(() => box.delete());

  Future<String> classOf(String repo, String message) async {
    final sha = box.shaOf(repo, message)!;
    final git = StashGit(repo, box.env);
    final patch = p.join(box.base, 'probe.patch');
    File(patch).writeAsBytesSync(await stashPatch(git, sha));
    return stashClassifyPatch(git, patch);
  }

  test('BK-STT-10: already landed is already-upstream; unique work is '
      'applies-cleanly, a moved-on tree conflicts, neither droppable; an '
      'untracked-only stash is not empty [2026-12-24]', () async {
    final repo = box.caseRepo();
    expect(await classOf(repo, 'already-upstream'), 'already-upstream');
    final clean = await classOf(repo, 'applies-cleanly');
    expect(clean, 'applies-cleanly');
    expect(stashDroppable(clean), isFalse);
    final conflicts = await classOf(repo, 'conflicts');
    expect(conflicts, 'conflicts');
    expect(stashDroppable(conflicts), isFalse);
    expect(await classOf(repo, 'untracked-only'), isNot('empty'));
  }, skip: _skip);

  test('BK-STT-11: already-upstream only when reverse applies and forward '
      'fails, checked against git apply directly [2026-12-24]', () async {
    final repo = box.caseRepo();
    final git = StashGit(repo, box.env);
    for (final m in ['already-upstream', 'applies-cleanly', 'conflicts']) {
      final patch = p.join(box.base, 'rule.patch');
      File(patch).writeAsBytesSync(await stashPatch(git, box.shaOf(repo, m)!));
      final fwd = await git.ok(['apply', '--check', patch]);
      final rev = await git.ok(['apply', '--check', '-R', patch]);
      if (await stashClassifyPatch(git, patch) == 'already-upstream') {
        expect(rev && !fwd, isTrue, reason: m);
      }
    }
  }, skip: _skip);

  test('BK-STT-12: a bare run drops nothing and exports every stash first; '
      'the report is the script\'s [2026-12-24]', () async {
    final repo = box.caseRepo();
    final before = box.subjects(repo);
    final export = p.join(box.root, 'export');
    final args = ['--repo', repo, '--export', export, '--quiet'];
    final script = stashScriptRuns ? box.script(box.root, args) : null;
    final dart = await box.bk(box.root, args);
    expect(dart.exit, 0, reason: dart.err);
    expect(box.subjects(repo), before);
    final patches = Directory(
      export,
    ).listSync().where((e) => e.path.endsWith('.patch')).length;
    expect(patches, before.length);
    expect(dart.out, contains('4 stash(es): 1 already-upstream, 0 empty'));
    expect(dart.err, contains('stash(es) need a judgement'));
    if (script != null) expectParity(dart, script);
    // --dry-run parses after the command name and changes nothing.
    final dry = await box.bk(box.root, [...args, '--dry-run']);
    expect(dry.out, dart.out);
    expect(dry.exit, 0);
    final loud = await box.bk(box.root, ['--repo', repo, '--export', export]);
    expect(loud.out, contains('[info]   patches exported to: $export'));
    if (stashScriptRuns) {
      expectParity(
        loud,
        box.script(box.root, ['--repo', repo, '--export', export]),
      );
    }
  }, skip: _skip);

  test('BK-STT-13: --drop-upstream drops what it judged droppable and '
      'nothing else, by sha [2026-12-24]', () async {
    final repo = box.dropRepo();
    final args = [
      '--repo',
      repo,
      '--export',
      p.join(box.root, 'export2'),
      '--drop-upstream',
      '--quiet',
    ];
    final dart = await box.bk(box.root, args);
    expect(dart.exit, 0, reason: dart.err);
    final left = box.subjects(repo).join(' ');
    expect(left, contains('keep-me'));
    expect(left, isNot(contains('drop-me')));
    expect(dart.out, contains('↳ dropped (patch kept at host1__repo2__'));
    expect(dart.out, contains('[step] dropped 1; 1 left for a human'));
    if (stashScriptRuns) {
      // A twin sandbox: the same commits at the same date, the same shas.
      final twin = StashSandbox();
      try {
        final repo2 = twin.dropRepo();
        final script = twin.script(twin.root, [
          ...['--repo', repo2, '--export', p.join(twin.root, 'export2')],
          '--drop-upstream',
          '--quiet',
        ]);
        expect(twin.subjects(repo2), box.subjects(repo));
        expect(
          dart.out.replaceAll(box.root, '<root>'),
          script.out.replaceAll(twin.root, '<root>'),
        );
        expect(dart.exit, script.exit);
      } finally {
        twin.delete();
      }
    }
  }, skip: _skip);

  test('BK-STT-14: the content axis names what a stash holds; a stash '
      'naming no files is unknown and never disposable [2026-12-24]', () async {
    final repo = box.contentRepo();
    final git = StashGit(repo, box.env);
    expect(stashDart(box.env), isNotNull, reason: 'format-only needs dart');
    Future<String> sub(String m) {
      final sha = box.shaOf(repo, m)!;
      return stashSubstance(
        git,
        sha,
        formatOnly: () => stashFormatOnly(git, sha, environment: box.env),
      );
    }

    expect(await sub('trail'), 'trail-only');
    expect(await sub('generated'), 'generated-only');
    expect(await sub('whitespace'), 'whitespace-only');
    expect(await sub('substantive'), 'substantive');
    expect(await sub('dartformat'), 'format-only');
    expect(await sub('formattoken'), 'substantive');
    box.stash(
      repo,
      'untracked4',
      files: {'fresh.txt': 'brand new\n'},
      untracked: true,
    );
    final u = await sub('untracked4');
    expect(u, 'unknown');
    expect(stashDisposable('conflicts', u), isFalse);
    final args = [
      '--repo',
      repo,
      '--export',
      p.join(box.root, 'export4'),
      '--quiet',
    ];
    final dart = await box.bk(box.root, args);
    expect(dart.out, contains('7 stash(es)'));
    if (stashScriptRuns) expectParity(dart, box.script(box.root, args));
  }, skip: _skip);

  test(
    'BK-STT-15: the walk covers the root and every entry once (a run '
    'worktree adds no row), exports, and drops nothing [2026-12-24]',
    () async {
      final h = box.fleet();
      for (final r in ['libs/lib', 'state/_ai', 'forks/fork']) {
        box.stash(
          p.join(h, r),
          'parked in $r',
          files: {'parked.txt': 'parked in $r\n'},
          untracked: true,
        );
      }
      File(
        p.join(h, 'repos.yaml'),
      ).writeAsStringSync('root parked\n', mode: FileMode.append);
      box.git(h, ['stash', 'push', '-q', '-m', 'parked in the root']);
      box.git(p.join(h, 'libs', 'lib'), [
        'worktree',
        'add',
        '-q',
        p.join(h, '.worktrees', 'run1', 'libs', 'lib'),
        '-b',
        'run1',
      ]);
      final export = p.join(box.base, 'export_walk');
      final args = ['--export', export, '--quiet'];
      final script = stashScriptRuns ? box.script(h, args) : null;
      final dart = await box.bk(h, args);
      expect(dart.exit, 0, reason: dart.err);
      expect('parked in'.allMatches(dart.out).length, 4, reason: dart.err);
      expect(dart.out, contains('4 stash(es)'));
      expect(Directory(export).listSync().length, greaterThanOrEqualTo(4));
      expect(box.subjects(p.join(h, 'libs', 'lib')).length, 1);
      expect(box.subjects(p.join(h, 'state', '_ai')).length, 1);
      if (script != null) expectParity(dart, script);
    },
    skip: _skip,
  );

  test(
    'BK-STT-16: the repo-based quests of _ai are walked; a multi-quest '
    'worktree judges only the stashes of its own branch [2026-12-24]',
    () async {
      final h = box.fleet();
      final ai = p.join(h, 'state', '_ai');
      // A single-quest clone (type repo).
      write(
        p.join(ai, 'quest_repos', 'solo.quest.yaml'),
        'type: repo\nurl: x\n',
      );
      final solo = box.repo(p.join(ai, 'quests', 'solo'), {'a.txt': 'a\n'});
      box.stash(solo, 'solo work', files: {'a.txt': 'a\nb\n'});
      // A multi-quest repository: a bare clone and one worktree per quest.
      final seed = box.repo(p.join(box.base, 'mseed'), {'m.txt': 'm\n'});
      final bare = p.join(ai, '.quest-repos', 'm.git');
      box.git(box.base, ['clone', '-q', '--bare', seed, bare]);
      for (final q in ['qa', 'qb']) {
        write(
          p.join(ai, 'quest_repos', '$q.quest.yaml'),
          'type: multi\nrepo: {name: m, url: x}\n',
        );
        box.git(bare, [
          'worktree',
          'add',
          '-q',
          '-b',
          'quest/$q',
          p.join(ai, 'quests', q),
        ]);
      }
      box.stash(
        p.join(ai, 'quests', 'qa'),
        'qa work',
        files: {'m.txt': 'qa\n'},
      );
      final args = ['--export', p.join(box.base, 'export_q'), '--quiet'];
      final script = stashScriptRuns ? box.script(h, args) : null;
      final dart = await box.bk(h, args);
      expect(dart.exit, 0, reason: dart.err);
      expect(dart.out, contains('solo work'));
      expect('qa work'.allMatches(dart.out).length, 1);
      expect(dart.out, contains('state/_ai/quests/qa'));
      expect(dart.out, contains('2 stash(es)'));
      if (script != null) expectParity(dart, script);
    },
    skip: _skip,
  );

  test('BK-STT-17: no fleet setup and an unguarded test tree stop with 2; '
      'an export folder that cannot be made with 1 [2026-12-24]', () async {
    final bare = p.join(box.base, 'nosetup');
    Directory(bare).createSync();
    final noSetup = await box.bk(bare, ['--quiet']);
    expect(noSetup.exit, 2);
    expect(noSetup.err, startsWith('[err]  $bare/.tom/fleet.yaml is missing'));
    if (stashScriptRuns) expectParity(noSetup, box.script(bare, ['--quiet']));

    final tree = p.join(box.base, 'Code_wsnew', 'myroot');
    StashSandbox.writeFleet(tree, 'host1');
    final guarded = await box.bk(tree, ['--quiet']);
    expect(guarded.exit, 2);
    expect(guarded.err, contains('tom_stash_triage: refused - the root'));
    if (stashScriptRuns) expectParity(guarded, box.script(tree, ['--quiet']));

    final file = p.join(box.root, 'a_file');
    write(file, 'x');
    final args = ['--repo', box.root, '--export', p.join(file, 'sub')];
    final blocked = await box.bk(box.root, args);
    expect(blocked.exit, 1);
    expect(blocked.err, contains('cannot create the export directory'));
    if (stashScriptRuns) expectParity(blocked, box.script(box.root, args));
  }, skip: _skip);
}
