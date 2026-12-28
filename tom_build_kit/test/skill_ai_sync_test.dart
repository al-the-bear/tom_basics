/// `buildkit :skill-pull-ai`, `:skill-push-ai`, `:skill-reconcile-ai`
/// (build_tom 04_wst2), the ports of `tom_pull_ai`, `tom_push_ai` and
/// `tom_reconcile_ai`: the preamble and the early exits; the cases of
/// `test_ai_plain_clone.sh` (a plain AI-state clone beside `_ai`), compared
/// with the scripts on twin roots; and `test_ai_quest_repos.sh` (the
/// repo-based quests of `_ai`: setup, picks, not-unknown, converge,
/// snapshot, pull, push, conflict, guard; the stash, dirty-scan and
/// fleet-status probe cases are those areas', the reader case is in
/// skill_ai_quests_test.dart).
///
/// The merges go through the real `_ai` merge drivers (the root's
/// tom_binaries bundle, run by Node, probed with Python): without them the
/// cases are named skips.
///
/// Test IDs: BK-AIS-70..99.
@TestOn('vm')
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/ai/ai_commands.dart';
import 'package:tom_build_kit/src/v2/skill/skill_repos.dart';

import 'helpers/skill_ai_fixture.dart';

late AiFixture fx;

String all(AiRun r) => '${r.out}${r.err}';

/// A host root [name]: repos.yaml naming [entries] (and `bin` as the
/// binaries clone holding the real drivers' bundle), and `_ai` cloned.
String host(String name, {String extra = ''}) {
  final h = fx.root(
    name,
    host: name,
    reposYaml:
        '''
version: 1
root: {url: ${fx.url('root')}, branch: main}
repos:
$extra  - {path: _ai, url: ${fx.url('ai')}, kind: ai, branch: main}
  - {path: bin, url: ${fx.url('bin')}, kind: binaries, branch: main}
''',
  );
  if (aiBundle != null) {
    final to = p.join(h, 'bin', 'merge_drivers', 'ai_merge_drivers.cjs');
    Directory(p.dirname(to)).createSync(recursive: true);
    File(aiBundle!).copySync(to);
  }
  fx.git(fx.base, ['clone', '-q', fx.url('ai'), p.join(h, '_ai')]);
  return h;
}

Future<AiRun> skill(
  String root,
  String command, {
  AiDriverCheck? driverCheck,
  Map<String, String> extraEnv = const {},
}) => runAi(
  fx,
  root,
  [command],
  driverCheck: driverCheck,
  hostname: p.basename(root),
  extraEnv: extraEnv,
);

/// The `[step]` lines of a run, the root made `<root>` and short shas `<sha>`.
List<String> steps(String text, String root) => [
  for (final l in text.split('\n'))
    if (l.startsWith('[step]'))
      l
          .replaceAll(root, '<root>')
          .replaceAll(RegExp(r'(at|head=) [0-9a-f]{7,}'), r'$1 <sha>'),
];

void main() {
  setUp(() => fx = AiFixture.create());
  tearDown(() => fx.dispose());

  group('the preamble and the early exits', () {
    late String h;
    setUp(() {
      fx.origin('ai', (w) => write(p.join(w, 'README.md'), '# ai\n'));
      h = host('hostA');
    });

    test(
      'BK-AIS-70: no fleet setup naming this host → exit 2 [2026-12-24]',
      () async {
        File(p.join(h, '.tom', 'machine_id')).deleteSync();
        for (final c in [
          ':skill-pull-ai',
          ':skill-push-ai',
          ':skill-reconcile-ai',
        ]) {
          final r = await skill(h, c, driverCheck: () async => true);
          expect(r.exit, 2, reason: '$c ${all(r)}');
          expect(r.err, contains('matches no `hostnames`'));
        }
      },
    );

    test('BK-AIS-71: a merge-driver check that fails stops before any merge, '
        'exit 1 [2026-12-24]', () async {
      for (final (c, s) in [
        (':skill-pull-ai', 'tom_pull_ai'),
        (':skill-push-ai', 'tom_push_ai'),
        (':skill-reconcile-ai', 'tom_reconcile_ai'),
      ]) {
        final r = await skill(h, c, driverCheck: () async => false);
        expect(r.exit, 1);
        expect(r.err, contains('[err]  $s: aborting before any merge.'));
        expect(r.out, isNot(contains('[step]')));
      }
    });

    test('BK-AIS-72: the real check without a buildkit on the PATH names it '
        'and stops [2026-12-24]', () async {
      // The drivers run through buildkit; a PATH without one leaves nothing
      // to register (the test runs on dart, so no buildkit is this process).
      final path = [
        for (final d in (Platform.environment['PATH'] ?? '').split(':'))
          if (!File(p.join(d, 'buildkit')).existsSync()) d,
      ].join(':');
      final r = await skill(
        h,
        ':skill-pull-ai',
        extraEnv: {'PATH': path},
      );
      expect(r.exit, 1);
      expect(r.err, contains('no buildkit to run the _ai merge drivers'));
      expect(r.err, contains('could not register the _ai merge drivers'));
    }, skip: aiSkillsSkip);

    test('BK-AIS-73: a root whose repos.yaml names no AI clone for this host '
        'skips (exit 0) [2026-12-24]', () async {
      write(p.join(h, 'repos.yaml'), '''
version: 1
root: {url: ${fx.url('root')}, branch: main}
repos:
  - {path: bin, url: ${fx.url('bin')}, kind: binaries, branch: main}
''');
      for (final (c, s) in [
        (':skill-pull-ai', 'tom_pull_ai'),
        (':skill-push-ai', 'tom_push_ai'),
        (':skill-reconcile-ai', 'tom_reconcile_ai'),
      ]) {
        final r = await skill(h, c, driverCheck: () async => true);
        expect(r.exit, 0, reason: all(r));
        expect(r.out, contains('[step] $s: ok — skipped (no mounts)'));
        expect(r.err, contains('has no `kind: ai` entry for this machine'));
      }
    });

    test('BK-AIS-74: the dry run names the commands and changes nothing '
        '[2026-12-24]', () async {
      write(p.join(h, '_ai', 'new.md'), 'x\n');
      final r = await runAi(
        fx,
        h,
        [':skill-push-ai', '--dry-run'],
        driverCheck: () async => true,
        hostname: 'hostA',
      );
      expect(r.exit, 0, reason: all(r));
      expect(r.out, contains('DRY-RUN: git -C $h/_ai add -A'));
      expect(fx.out(p.join(h, '_ai'), ['status', '--porcelain']), '?? new.md');
    });
  });

  group('a plain AI-state clone (test_ai_plain_clone.sh)', () {
    late String a;
    late String b;
    setUp(() {
      fx.origin('ai', (w) => write(p.join(w, 'README.md'), '# ai\n'));
      fx.origin('brain', (w) {
        write(p.join(w, '.gitignore'), '/tom_brain/\n/live/\n');
        write(p.join(w, 'trail', 'summary', 'README.md'), '# summaries\n');
      });
      const brain =
          '  - {path: state/brain, url: BRAIN, kind: ai, branch: main}\n';
      a = host('hostA', extra: brain.replaceFirst('BRAIN', fx.url('brain')));
      b = host('hostB', extra: brain.replaceFirst('BRAIN', fx.url('brain')));
    });

    test('BK-AIS-75: 1. queries: the agent state alone in ai-rows, the brain '
        'in ai-plain, tom_ai_path the _ai [2026-12-24]', () {
      final q = SkillReposQuery(
        manifestFile: p.join(a, 'repos.yaml'),
        host: 'hostA',
      );
      expect(q.run('ai-rows'), ['_ai\t']);
      expect(q.run('ai-url'), [fx.url('ai')]);
      expect(q.run('ai-plain'), ['state/brain\t${fx.url('brain')}\tmain']);
      final paths = aiPaths(
        fx,
        a,
        StringBuffer(),
        StringBuffer(),
        host: 'hostA',
      );
      expect(paths.aiPath(), '$a/_ai');
    });

    test('BK-AIS-76: 2-5. heal, push, reconcile, pull; the guard never armed '
        'in the brain [2026-12-24]', () async {
      final heal = await skill(a, ':skill-pull-ai');
      expect(heal.exit, 0, reason: all(heal));
      expect((await skill(b, ':skill-pull-ai')).exit, 0);
      expect(
        fx.out(p.join(a, 'state', 'brain'), [
          'symbolic-ref',
          '--short',
          'HEAD',
        ]),
        'main',
      );
      final paths = aiPaths(
        fx,
        a,
        StringBuffer(),
        StringBuffer(),
        host: 'hostA',
      );
      expect(await paths.eachAiRepo(), ['$a/_ai', '$a/state/brain']);

      write(p.join(a, 'state/brain/trail/summary/a.md'), 'summary A\n');
      write(p.join(a, 'state/brain/live/store.db'), 'live store\n');
      final push = await skill(a, ':skill-push-ai');
      expect(push.exit, 0, reason: all(push));
      final origin = fx.at('origin/brain.git');
      expect(fx.out(origin, ['show', 'main:trail/summary/a.md']), 'summary A');
      expect(
        fx.out(origin, [
          'log',
          '-1',
          '--format=%s',
          'main',
          '--',
          'trail/summary/a.md',
        ]),
        startsWith('chore: snapshot ai state on hostA at '),
      );
      expect(
        fx.out(origin, ['ls-tree', '-r', '--name-only', 'main']),
        isNot(contains('live/')),
      );
      expect(
        fx.out(p.join(a, 'state/brain'), ['status', '--porcelain']),
        isEmpty,
      );

      write(p.join(b, 'state/brain/trail/summary/b.md'), 'summary B\n');
      final rec = await skill(b, ':skill-reconcile-ai');
      expect(rec.exit, 0, reason: all(rec));
      expect(
        File(p.join(b, 'state/brain/trail/summary/a.md')).readAsStringSync(),
        'summary A\n',
      );
      expect(fx.out(origin, ['show', 'main:trail/summary/b.md']), 'summary B');
      expect((await skill(a, ':skill-pull-ai')).exit, 0);
      expect(
        File(p.join(a, 'state/brain/trail/summary/b.md')).readAsStringSync(),
        'summary B\n',
      );
      expect(
        fx.out(p.join(a, 'state/brain'), ['rev-parse', 'HEAD']),
        fx.out(p.join(b, 'state/brain'), ['rev-parse', 'HEAD']),
      );
      expect(
        fx.out(p.join(b, 'state/brain'), [
          'config',
          '--local',
          '--get',
          'core.hooksPath',
        ]),
        isEmpty,
      );
    }, skip: aiDriversSkip);

    test(
      'BK-AIS-77: parity: the same step lines and exit codes as the '
      'scripts on twin roots (pull heal, push, reconcile) [2026-12-24]',
      () async {
        for (final (c, s) in [
          (':skill-pull-ai', 'tom_pull_ai'),
          (':skill-push-ai', 'tom_push_ai'),
          (':skill-reconcile-ai', 'tom_reconcile_ai'),
        ]) {
          write(p.join(a, 'state/brain/trail/summary/$s.md'), '$s\n');
          write(p.join(b, 'state/brain/trail/summary/$s.md'), '$s\n');
          final dart = await skill(a, c);
          final script = fx.script(b, s);
          expect(
            dart.exit,
            script.exit,
            reason: '$s\n${all(dart)}\n---\n${all(script)}',
          );
          expect(steps(dart.out, a), steps(script.out, b), reason: s);
        }
      },
      skip: aiDriversSkip ?? aiScriptSkip,
    );
  });

  group('the repo-based quests (test_ai_quest_repos.sh)', () {
    late String a;
    late String b;
    const attrs =
        '*.todo.yaml merge=ai-yaml-smart\noverview.*.md merge=ai-md-sections\n';

    String todos(String q, List<String> ids) => [
      'quest: $q',
      'todos:',
      for (final id in ids) ...[
        '  - id: $id',
        '    title: $id',
        '    description: $id',
        '    status: not-started',
      ],
      '',
    ].join('\n');
    String overview(String q) =>
        '# $q\n\n## Purpose\n\nThe quest $q.\n\n## Notes\n\nnone\n';
    String q(String h, String id) => p.join(h, '_ai', 'quests', id);

    Future<void> setupQuests(String h) async {
      final out = StringBuffer();
      final err = StringBuffer();
      final paths = aiPaths(fx, h, out, err, host: p.basename(h));
      final walk = AiQuestsWalk(paths, AiMergeDrivers(paths, skillsLib: ''));
      for (final row in walk.eachAiQuest(which: AiQuestWhich.missing)!) {
        expect(await walk.questAdd(row), isTrue, reason: '$out$err');
      }
    }

    AiQuestsWalk walkOf(String h) {
      final paths = aiPaths(
        fx,
        h,
        StringBuffer(),
        StringBuffer(),
        host: p.basename(h),
      );
      return AiQuestsWalk(paths, AiMergeDrivers(paths, skillsLib: ''));
    }

    setUp(() {
      if (aiDriversSkip != null || aiGuardSkip != null) return;
      fx.origin('qs', (w) {
        write(p.join(w, '.gitattributes'), attrs);
        write(p.join(w, 'overview.qs.md'), overview('qs'));
        write(p.join(w, 'todos.qs.todo.yaml'), todos('qs', ['qs-1']));
      });
      fx.origin('quests', (w) {
        write(p.join(w, 'README.md'), '# quests\n');
        fx.git(w, ['add', '-A']);
        fx.git(w, ['commit', '-q', '-m', 'readme']);
        for (final id in ['qm1', 'qm2']) {
          fx.git(w, ['checkout', '-q', '--orphan', 'quest/$id']);
          fx.git(w, ['rm', '-q', '-rf', '.']);
          write(p.join(w, '.gitattributes'), attrs);
          write(p.join(w, 'overview.$id.md'), overview(id));
          write(p.join(w, 'todos.$id.todo.yaml'), todos(id, ['$id-1']));
          fx.git(w, ['add', '-A']);
          fx.git(w, ['commit', '-q', '-m', '$id: scaffold']);
        }
        fx.git(w, ['checkout', '-q', 'main']);
      });
      fx.origin('ai', (w) {
        write(
          p.join(w, 'quest_repos', 'qs.quest.yaml'),
          'type: repo\nurl: ${fx.url('qs')}\nbranch: main\n',
        );
        for (final id in ['qm1', 'qm2']) {
          write(
            p.join(w, 'quest_repos', '$id.quest.yaml'),
            'type: multi\nrepo:\n  name: quests\n  url: ${fx.url('quests')}\n',
          );
        }
        write(
          p.join(w, '.gitignore'),
          '/.quest-repos/\n/quests/qs/\n/quests/qm1/\n/quests/qm2/\n__pycache__/\n',
        );
        write(p.join(w, '.gitattributes'), attrs);
        write(p.join(w, 'quests', 'f1', 'overview.f1.md'), overview('f1'));
        for (final e in Directory(
          p.join(aiStateDir!, '.githooks'),
        ).listSync()) {
          if (e is File) {
            final to = p.join(w, '.githooks', p.basename(e.path));
            Directory(p.dirname(to)).createSync(recursive: true);
            e.copySync(to);
          }
        }
        for (final e in Directory(
          p.join(aiStateDir!, 'schemas'),
        ).listSync(recursive: true)) {
          final rel = p.relative(e.path, from: p.join(aiStateDir!, 'schemas'));
          if (e is! File || rel.contains('__pycache__')) continue;
          final to = p.join(w, 'schemas', rel);
          Directory(p.dirname(to)).createSync(recursive: true);
          e.copySync(to);
        }
        write(
          p.join(w, 'workspaces', 'wsx.yaml'),
          'quests:\n  - f1\n  - qm2\n',
        );
      });
      a = host('hostA');
      b = host('hostB');
    });

    test('BK-AIS-80: 1. setup: the missing quests cloned, ONE bare clone with '
        'a worktree per multi quest; hooksPath _ai/.githooks; a re-added '
        'worktree keeps unpushed work [2026-12-24]', () async {
      final missing = walkOf(a).eachAiQuest(which: AiQuestWhich.missing)!;
      expect(missing.map((r) => r.id), ['qm1', 'qm2', 'qs']);
      await setupQuests(a);
      expect(walkOf(a).eachAiQuest(which: AiQuestWhich.missing), isEmpty);
      expect(fx.out(q(a, 'qs'), ['symbolic-ref', '--short', 'HEAD']), 'main');
      expect(
        Directory(
          p.join(a, '_ai', '.quest-repos'),
        ).listSync().map((e) => p.basename(e.path)),
        ['quests.git'],
      );
      expect(
        fx.out(q(a, 'qm1'), ['symbolic-ref', '--short', 'HEAD']),
        'quest/qm1',
      );
      expect(
        fx.out(p.join(a, '_ai', '.quest-repos', 'quests.git'), [
          'config',
          'remote.origin.fetch',
        ]),
        aiQuestFetchRefspec,
      );
      expect(fx.out(p.join(a, '_ai'), ['status', '--porcelain']), isEmpty);
      expect(
        fx.out(q(a, 'qs'), ['config', 'core.hooksPath']),
        '$a/_ai/.githooks',
      );
      expect(
        fx.out(q(a, 'qm1'), ['config', 'core.hooksPath']),
        '$a/_ai/.githooks',
      );
      write(p.join(q(a, 'qm2'), 'unpushed.md'), 'unpushed\n');
      fx.git(q(a, 'qm2'), ['add', 'unpushed.md']);
      fx.git(q(a, 'qm2'), ['commit', '-q', '--no-verify', '-m', 'unpushed']);
      final kept = fx.out(q(a, 'qm2'), ['rev-parse', 'HEAD']);
      fx.git(p.join(a, '_ai'), [
        '--git-dir=$a/_ai/.quest-repos/quests.git',
        'worktree',
        'remove',
        q(a, 'qm2'),
      ]);
      await setupQuests(a);
      expect(fx.out(q(a, 'qm2'), ['rev-parse', 'HEAD']), kept);
      expect(
        fx.out(q(a, 'qm2'), ['rev-parse', '--abbrev-ref', '@{u}']),
        'origin/quest/qm2',
      );
    }, skip: aiDriversSkip ?? aiGuardSkip);

    test('BK-AIS-81: 2-3. picks; the quest checkouts are no unknown '
        'repositories, a stray clone is [2026-12-24]', () async {
      await setupQuests(a);
      final w = walkOf(a);
      expect(
        w
            .eachAiQuest(which: AiQuestWhich.all, workspace: 'wsx')!
            .map((r) => r.id),
        ['qm2'],
      );
      expect(
        w
            .eachAiQuest(which: AiQuestWhich.all, workspace: 'nolist')!
            .map((r) => r.id),
        ['qm1', 'qm2', 'qs'],
      );
      List<String> unknown() =>
          SkillReposQuery(manifestFile: p.join(a, 'repos.yaml')).run('unknown');
      expect(unknown(), isEmpty);
      fx.git(a, ['init', '-q', p.join(a, 'stray')]);
      expect(unknown(), ['stray']);
    }, skip: aiDriversSkip ?? aiGuardSkip);

    test('BK-AIS-82: 4-8, 11. converge (A, B, A, B), snapshot, pull, push, '
        'conflict, guard [2026-12-24]', () async {
      await setupQuests(a);
      await setupQuests(b);
      // 4. converge
      write(
        p.join(q(a, 'qs'), 'todos.qs.todo.yaml'),
        todos('qs', ['qs-1', 'qs-a']),
      );
      File(p.join(q(a, 'qs'), 'overview.qs.md')).writeAsStringSync(
        '\n## From A\n\nA was here.\n',
        mode: FileMode.append,
      );
      write(
        p.join(q(a, 'qm1'), 'todos.qm1.todo.yaml'),
        todos('qm1', ['qm1-1', 'qm1-a']),
      );
      write(
        p.join(q(a, 'f1'), 'overview.f1.md'),
        '${overview('f1')}\n## A\n\nfolder quest edit\n',
      );
      write(
        p.join(q(b, 'qs'), 'todos.qs.todo.yaml'),
        todos('qs', ['qs-1', 'qs-b']),
      );
      File(p.join(q(b, 'qs'), 'overview.qs.md')).writeAsStringSync(
        '\n## From B\n\nB was here.\n',
        mode: FileMode.append,
      );
      write(
        p.join(q(b, 'qm1'), 'todos.qm1.todo.yaml'),
        todos('qm1', ['qm1-1', 'qm1-b']),
      );
      write(p.join(q(b, 'qm2'), 'notes.md'), 'b notes\n');
      final codes = <int>[];
      for (final h in [a, b, a, b]) {
        final r = await skill(h, ':skill-reconcile-ai');
        codes.add(r.exit);
        if (r.exit != 0) fail('reconcile on ${p.basename(h)}: ${all(r)}');
      }
      expect(codes, [0, 0, 0, 0]);
      for (final id in ['qs', 'qm1', 'qm2']) {
        expect(
          fx.out(q(a, id), ['rev-parse', 'HEAD']),
          fx.out(q(b, id), ['rev-parse', 'HEAD']),
          reason: id,
        );
        expect(
          fx.out(q(a, id), ['rev-parse', 'HEAD']),
          fx.out(q(a, id), ['rev-parse', '@{u}']),
          reason: id,
        );
      }
      expect(
        fx.out(p.join(a, '_ai'), ['rev-parse', 'HEAD']),
        fx.out(p.join(b, '_ai'), ['rev-parse', 'HEAD']),
      );
      final qsTodos = File(
        p.join(q(b, 'qs'), 'todos.qs.todo.yaml'),
      ).readAsStringSync();
      for (final id in ['qs-1', 'qs-a', 'qs-b']) {
        expect(qsTodos, contains('id: $id'));
      }
      expect(
        RegExp(r'^## From [AB]', multiLine: true).allMatches(
          File(p.join(q(a, 'qs'), 'overview.qs.md')).readAsStringSync(),
        ),
        hasLength(2),
      );
      expect(
        File(p.join(q(a, 'qm2'), 'notes.md')).readAsStringSync(),
        'b notes\n',
      );
      expect(
        File(p.join(q(b, 'f1'), 'overview.f1.md')).readAsStringSync(),
        contains('folder quest edit'),
      );
      expect(
        fx.out(fx.at('origin/quests.git'), ['rev-list', '--count', 'main']),
        '1',
      );
      // 5. snapshot
      expect(
        fx.out(q(a, 'qm2'), [
          'log',
          '-1',
          '--format=%s',
          'origin/quest/qm2',
          '--',
          'notes.md',
        ]),
        startsWith('chore: snapshot ai state on'),
      );
      // 6. pull
      File(
        p.join(q(b, 'qm2'), 'notes.md'),
      ).writeAsStringSync('later from b\n', mode: FileMode.append);
      fx.git(q(b, 'qm2'), ['commit', '-q', '--no-verify', '-am', 'b: later']);
      fx.git(q(b, 'qm2'), ['push', '-q', 'origin', 'quest/qm2']);
      final pull = await skill(a, ':skill-pull-ai');
      expect(pull.exit, 0, reason: all(pull));
      expect(
        File(p.join(q(a, 'qm2'), 'notes.md')).readAsLinesSync().last,
        'later from b',
      );
      // 7. push
      File(
        p.join(q(a, 'qs'), 'overview.qs.md'),
      ).writeAsStringSync('\n## Pushed\n\nfrom A\n', mode: FileMode.append);
      final push = await skill(a, ':skill-push-ai');
      expect(push.exit, 0, reason: all(push));
      expect(
        fx.out(fx.at('origin/qs.git'), ['rev-parse', 'main']),
        fx.out(q(a, 'qs'), ['rev-parse', 'HEAD']),
      );
      // 8. conflict
      await skill(b, ':skill-pull-ai');
      String swap(String h, String to) {
        final f = File(p.join(q(h, 'qm1'), 'overview.qm1.md'));
        f.writeAsStringSync(
          f.readAsStringSync().replaceFirst(
            RegExp(r'^none$', multiLine: true),
            to,
          ),
        );
        return to;
      }

      swap(a, 'A says so');
      swap(b, 'B says otherwise');
      await skill(a, ':skill-reconcile-ai');
      final conflict = await skill(b, ':skill-reconcile-ai');
      expect(conflict.exit, 1);
      expect(
        RegExp('quest qm1.*conflicts').allMatches(conflict.err),
        hasLength(1),
      );
      expect(fx.out(q(b, 'qm1'), ['ls-files', '--unmerged']), isEmpty);
      expect(
        File(p.join(q(b, 'qm1'), 'overview.qm1.md')).readAsStringSync(),
        contains('B says otherwise'),
      );
      // 11. guard
      fx.git(p.join(a, '_ai'), [
        'checkout',
        '-q',
        '--',
        'quests/f1',
      ], check: false);
      fx.git(q(a, 'qs'), ['checkout', '-q', '--', '.'], check: false);
      final good = fx.out(fx.at('origin/qs.git'), ['rev-parse', 'main']);
      write(
        p.join(q(a, 'qs'), 'todos.qs.todo.yaml'),
        '${todos('qs', ['qs-1'])}  - id: qs-old\n    text: the pre-migration dialect\n    status: done\n',
      );
      final refused = await skill(a, ':skill-push-ai');
      expect(refused.exit, 1, reason: all(refused));
      expect(all(refused), contains('quests/qs/todos.qs.todo.yaml'));
      expect(all(refused), isNot(contains('guard not found')));
      expect(fx.out(fx.at('origin/qs.git'), ['rev-parse', 'main']), good);
      fx.git(q(a, 'qs'), ['reset', '-q']);
      final committed = fx.out(q(a, 'qs'), ['show', 'HEAD:todos.qs.todo.yaml']);
      final added = todos('qs', ['qs-g']).split('\n').skip(2).join('\n');
      write(p.join(q(a, 'qs'), 'todos.qs.todo.yaml'), '$committed\n$added');
      write(p.join(q(a, 'qs'), 'live-trail.md'), '# trail\n');
      final passed = await skill(a, ':skill-push-ai');
      expect(passed.exit, 0, reason: all(passed));
      expect(all(passed), contains('todo-advisory'));
      expect(
        fx.out(fx.at('origin/qs.git'), ['rev-parse', 'main']),
        fx.out(q(a, 'qs'), ['rev-parse', 'HEAD']),
      );
    }, skip: aiDriversSkip ?? aiGuardSkip);

    test('BK-AIS-83: the walk names a quest on another branch and leaves it '
        '(exit 1) [2026-12-24]', () async {
      await setupQuests(a);
      fx.git(q(a, 'qs'), ['checkout', '-q', '-b', 'side']);
      final out = StringBuffer();
      final err = StringBuffer();
      final paths = aiPaths(fx, a, out, err, host: 'hostA');
      final walk = AiQuestsWalk(paths, AiMergeDrivers(paths, skillsLib: ''));
      expect(await walk.walk('pull', 'tom_pull_ai'), 1);
      expect(
        '$err',
        contains("tom_pull_ai[quest qs]: on 'side', not main - not synced"),
      );
      expect(
        '$out',
        contains('[step] tom_pull_ai[quest qs]: FAIL (exit=1) — repo, main'),
      );
    }, skip: aiDriversSkip ?? aiGuardSkip);
  });
}
