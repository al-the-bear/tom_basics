/// The todo-schema hook, the todo-corpus sweep and the snapshot commit of
/// `_ai` (build_tom 04_wst2), the ports of `tom_enable_todo_schema_hook`,
/// `tom_check_todo_corpus` with its throttle and call log,
/// `report_todo_corpus_sweep.sh` (`:skill-todo-corpus-sweep`) and the
/// snapshot skills' wide commit: the cases of `test_todo_schema_hook.sh`,
/// `test_todo_corpus_sweep.sh` (1-4 and 6; case 5, the fleet orchestrator's
/// summary, is the fleet_run area's) and `test_snapshot_commit_scope.sh`.
///
/// The real guard, hook and validator of `_ai` (`TOM_AI_DIR`, else the
/// root's `_ai`) are copied into each fixture, never stubbed; without them
/// a case is a named skip.
///
/// Test IDs: BK-AIS-40..62.
@TestOn('vm')
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit/src/v2/skill/ai/ai_commands.dart';
import 'package:tom_build_kit/src/v2/skill/code/skill_git.dart';

import 'helpers/skill_ai_fixture.dart';

late AiFixture fx;
late StringBuffer out;
late StringBuffer err;

AiTodoCorpus corpus({Map<String, String> extra = const {}}) {
  final env = {...fx.env, ...extra};
  return AiTodoCorpus(
    SkillGit(aiLog(out, err), environment: env),
    environment: env,
  );
}

String all() => '$out$err';

const _valid = '''
quest: demo
todos:
  - id: %s
    description: A valid item
    status: completed
    completed_date: 2026-07-27
''';

const _oldDialect = '''
quest: demo
todos:
  - id: %s
    text: written in the pre-migration dialect
    status: done
    completed: 2026-07-27
''';

/// `make_ws <name> <outside> [--no-marker] [--no-validator]`: a workspace
/// root with an `_ai` clone, one todo inside `_ai`, one outside it.
String makeWs(
  String name,
  String outside, {
  bool marker = true,
  bool validator = true,
}) {
  final root = fx.at(name);
  write(
    p.join(root, '_ai', 'quests', 'demo', 'quest.yaml'),
    'type: folder\nrepositories: []\n',
  );
  fx.git(root, ['init', '-q', p.join(root, '_ai')]);
  if (marker) write(p.join(root, '.tom', 'tom_root.yaml'), 'version: 1\n');
  final schemas = p.join(root, '_ai', 'schemas');
  if (validator) {
    _copyDir(p.join(aiStateDir!, 'schemas'), schemas);
    write(p.join(schemas, 'ai_layout_exceptions.txt'), '');
  } else {
    Directory(schemas).createSync(recursive: true);
  }
  write(
    p.join(root, '_ai', 'quests', 'demo', 'todos.demo.todo.yaml'),
    _valid.replaceAll('%s', 'inside'),
  );
  write(
    p.join(root, 'workspace.todo.yaml'),
    outside.replaceAll('%s', 'outside'),
  );
  return root;
}

void _copyDir(String from, String to) {
  for (final e in Directory(from).listSync(recursive: true)) {
    final rel = p.relative(e.path, from: from);
    if (rel.split(p.separator).contains('__pycache__') || e is! File) continue;
    _copy(e.path, p.join(to, rel));
  }
}

void _copy(String from, String to) {
  File(to).parent.createSync(recursive: true);
  File(from).copySync(to);
}

bool swept(String text) => text.contains('validating the *.todo.yaml corpus');

void main() {
  setUp(() {
    fx = AiFixture.create();
    out = StringBuffer();
    err = StringBuffer();
  });
  tearDown(() => fx.dispose());

  group('the todo-schema hook (test_todo_schema_hook.sh)', () {
    String repo(String name, Set<String> parts) {
      final r = fx.at(name);
      fx.git(fx.base, ['init', '-q', r]);
      if (parts.contains('hooks')) {
        write(p.join(r, '.githooks', 'pre-commit'), '#!/bin/sh\nexit 1\n');
        Process.runSync('chmod', ['+x', p.join(r, '.githooks', 'pre-commit')]);
      }
      if (parts.contains('guard')) {
        write(
          p.join(r, 'schemas', 'todo_schema_guard.py'),
          '# stand-in for the real guard\n',
        );
      }
      if (parts.contains('enabled')) {
        fx.git(r, ['config', 'core.hooksPath', '.githooks']);
      }
      return r;
    }

    String hooksPath(String r) =>
        fx.out(r, ['config', '--local', '--get', 'core.hooksPath']);

    test('BK-AIS-40: a complete clone → enabled, core.hooksPath=.githooks '
        '[2026-12-24]', () async {
      final r = repo('complete', {'hooks', 'guard'});
      expect(await corpus().enableTodoSchemaHook(r), isTrue, reason: all());
      expect(hooksPath(r), '.githooks');
    });

    test('BK-AIS-41: already enabled → idempotent [2026-12-24]', () async {
      final r = repo('already', {'hooks', 'guard', 'enabled'});
      expect(await corpus().enableTodoSchemaHook(r), isTrue);
      expect(all(), isNot(contains('enabled core.hooksPath')));
    });

    test('BK-AIS-42: no .githooks/ → inert, names pre-commit, config '
        'untouched [2026-12-24]', () async {
      final r = repo('no_hooks', {'guard'});
      expect(await corpus().enableTodoSchemaHook(r), isFalse);
      expect(all(), contains('pre-commit'));
      expect(hooksPath(r), isEmpty);
    });

    test('BK-AIS-43: no schemas/ → inert, names the guard (the silent case) '
        '[2026-12-24]', () async {
      final r = repo('no_guard', {'hooks', 'enabled'});
      expect(await corpus().enableTodoSchemaHook(r), isFalse);
      expect(all(), contains('todo_schema_guard.py'));
    });

    test('BK-AIS-44: the real shim pointed at a clone without the guard fails '
        'open and announces the skip [2026-12-24]', () {
      final r = repo('shim_no_guard', {});
      final hook = p.join(r, '.githooks', 'pre-commit');
      _copy(p.join(aiStateDir!, '.githooks', 'pre-commit'), hook);
      Process.runSync('chmod', ['+x', hook]);
      final res = Process.runSync(
        './.githooks/pre-commit',
        const [],
        workingDirectory: r,
        environment: fx.env,
      );
      expect(res.exitCode, 0);
      expect('${res.stdout}${res.stderr}', contains('todo-schema'));
    }, skip: aiGuardSkip);
  });

  group('the todo-corpus sweep (test_todo_corpus_sweep.sh)', () {
    test('BK-AIS-45: a clean corpus, files in and out of _ai → 0 '
        '[2026-12-24]', () async {
      final root = makeWs('clean', _valid);
      expect(await corpus().check('$root/_ai', root), 0, reason: all());
    }, skip: aiValidatorSkip);

    test('BK-AIS-46: a malformed todo OUTSIDE _ai → 1, the file named '
        '[2026-12-24]', () async {
      final root = makeWs('outside_bad', _oldDialect);
      expect(await corpus().check('$root/_ai', root), 1);
      expect(all(), contains('workspace.todo.yaml'));
      expect(all(), contains('the corpus above does not validate'));
    }, skip: aiValidatorSkip);

    test('BK-AIS-47: a root without the workspace marker → 0, a loud skip '
        '[2026-12-24]', () async {
      final root = makeWs('no_marker', _oldDialect, marker: false);
      expect(await corpus().check('$root/_ai', root), 0);
      expect(all(), contains('not a workspace root'));
    }, skip: aiValidatorSkip);

    test('BK-AIS-48: the validator absent (a stale clone) → 0, names it '
        '[2026-12-24]', () async {
      final root = makeWs('no_validator', _oldDialect, validator: false);
      expect(await corpus().check('$root/_ai', root), 0);
      expect(all(), contains('validate_todo_corpus.py'));
    }, skip: aiStateDir == null ? 'NOT MEASURED: no _ai' : null);

    group('the throttle', () {
      test('BK-AIS-49: interval 0 sweeps and stamps; again with a fresh '
          'stamp; the default interval is 0 [2026-12-24]', () async {
        final root = makeWs('throttle', _valid);
        final stamp = '$root/_ai/.git/tom_last_todo_sweep';
        await corpus().check('$root/_ai', root, 0);
        expect(swept(all()), isTrue);
        expect(File(stamp).existsSync(), isTrue);
        for (var i = 0; i < 2; i++) {
          out.clear();
          await corpus().check('$root/_ai', root);
          expect(swept(all()), isTrue, reason: 'call $i');
        }
      }, skip: aiValidatorSkip);

      test('BK-AIS-50: a fresh stamp inside the interval skips and says when; '
          'an old one sweeps again [2026-12-24]', () async {
        final root = makeWs('throttle2', _valid);
        final stamp = '$root/_ai/.git/tom_last_todo_sweep';
        await corpus().check('$root/_ai', root, 0);
        out.clear();
        await corpus().check('$root/_ai', root, 60);
        expect(swept(all()), isFalse);
        expect(all(), matches(RegExp(r'swept \d+m ago \(throttle 60m')));
        File(stamp).setLastModifiedSync(DateTime(2000));
        out.clear();
        await corpus().check('$root/_ai', root, 60);
        expect(swept(all()), isTrue);
      }, skip: aiValidatorSkip);

      test('BK-AIS-51: a defect still stamps; an unstampable clone sweeps '
          '[2026-12-24]', () async {
        final bad = makeWs('throttle_bad', _oldDialect);
        await corpus().check('$bad/_ai', bad, 60);
        expect(File('$bad/_ai/.git/tom_last_todo_sweep').existsSync(), isTrue);
        final nogit = makeWs('throttle_nogit', _valid);
        Directory('$nogit/_ai/.git').deleteSync(recursive: true);
        out.clear();
        await corpus().check('$nogit/_ai', nogit, 60);
        expect(swept(all()), isTrue);
      }, skip: aiValidatorSkip);

      test('BK-AIS-52: each call recorded with its outcome and interval, in '
          'the git directory, never tracked [2026-12-24]', () async {
        final root = makeWs('calllog', _valid);
        final c = corpus();
        await c.check('$root/_ai', root, 60);
        await c.check('$root/_ai', root, 60);
        await c.check('$root/_ai', root);
        final rows = [
          for (final l in File(
            '$root/_ai/.git/tom_todo_sweep.log',
          ).readAsLinesSync())
            l.split('\t').skip(2).join(' '),
        ];
        expect(rows, ['swept 60', 'throttled 60', 'swept 0']);
        expect(
          fx.out('$root/_ai', ['status', '--porcelain']),
          isNot(contains('sweep')),
        );
      }, skip: aiValidatorSkip);
    });

    test('BK-AIS-53: the log is capped at 400 lines and keeps the newest '
        '[2026-12-24]', () {
      final ai = fx.at('cap/_ai');
      fx.git(fx.base, ['init', '-q', ai]);
      for (var i = 0; i < aiTodoSweepLogMax + 25; i++) {
        aiTodoSweepRecord(ai, 'throttled', 60, now: 1790000000 + i);
      }
      final lines = File('$ai/.git/tom_todo_sweep.log').readAsLinesSync();
      expect(lines, hasLength(aiTodoSweepLogMax));
      expect(
        lines.last.split('\t').first,
        '${1790000000 + aiTodoSweepLogMax + 24}',
      );
    });

    test('BK-AIS-54: the rate: nothing from three days; ten days give it, '
        'without the reconcile path\'s call [2026-12-24]', () {
      final ai = fx.at('rate/_ai');
      fx.git(fx.base, ['init', '-q', ai]);
      const t0 = 1790000000;
      aiTodoSweepRecord(ai, 'swept', 60, now: t0);
      aiTodoSweepRecord(ai, 'throttled', 60, now: t0 + 3 * 86400);
      expect(aiTodoSweepRate(ai), isNull);
      aiTodoSweepRecord(ai, 'swept', 0, now: t0 + 5 * 86400);
      aiTodoSweepRecord(ai, 'throttled', 60, now: t0 + 10 * 86400);
      expect(
        aiTodoSweepRate(ai),
        matches(
          RegExp(
            r'^pull path: 3 call\(s\) over 10 day\(s\) since \d{4}-\d\d-\d\d, '
            r'0\.3 a day; 1 swept, 2 throttled$',
          ),
        ),
      );
    });

    test('BK-AIS-55: the rate as the shell computes it, parity with '
        'tom_todo_sweep_rate [2026-12-24]', () {
      final ai = fx.at('rate2/_ai');
      fx.git(fx.base, ['init', '-q', ai]);
      const t0 = 1790000000;
      for (final (d, o) in [
        (0, 'swept'),
        (4, 'throttled'),
        (8, 'swept'),
        (11, 'throttled'),
      ]) {
        aiTodoSweepRecord(ai, o, 60, now: t0 + d * 86400 + 4321);
      }
      final r = fx.lib(
        fx.base,
        'tom_todo_sweep_rate "${ai.replaceAll('"', r'\"')}"',
      );
      expect('${aiTodoSweepRate(ai)}\n', r.out);
    }, skip: aiScriptSkip);

    test('BK-AIS-56: a sweep prints the rate once a week is on record '
        '[2026-12-24]', () async {
      final root = makeWs('ratesweep', _valid);
      const t0 = 1790000000;
      for (final (d, o) in [
        (0, 'swept'),
        (3, 'throttled'),
        (5, 'swept'),
        (10, 'throttled'),
      ]) {
        aiTodoSweepRecord('$root/_ai', o, d == 5 ? 0 : 60, now: t0 + d * 86400);
      }
      await corpus(
        extra: {'TOM_TODO_SWEEP_NOW': '${t0 + 11 * 86400}'},
      ).check('$root/_ai', root, 60);
      expect(all(), contains('pull path: 4 call(s) over 11 day(s)'));
      expect(all(), contains('2 swept, 2 throttled'));
    }, skip: aiValidatorSkip);

    test('BK-AIS-57: :skill-todo-corpus-sweep: the sweep of the canonical '
        '_ai, every line on stdout; without a clone it says so '
        '[2026-12-24]', () async {
      final root = makeWs('report', _oldDialect);
      write(p.join(root, '.tom', 'machine_id'), 'testhost\n');
      write(p.join(root, 'repos.yaml'), '''
version: 1
root: {url: ${fx.url('root')}, branch: main}
repos:
  - {path: _ai, url: ${fx.url('ai')}, kind: ai, branch: main}
''');
      final r = await runAi(fx, root, [':skill-todo-corpus-sweep']);
      expect(r.exit, 0);
      expect(r.err, isEmpty);
      expect(r.out, contains('validating the *.todo.yaml corpus under $root'));
      expect(r.out, contains('the corpus above does not validate'));
      Directory('$root/_ai/.git').deleteSync(recursive: true);
      final none = await runAi(fx, root, [':skill-todo-corpus-sweep']);
      expect(none.out, 'todo-corpus sweep: no _ai clone on this host\n');
    }, skip: aiValidatorSkip);
  });

  group('the snapshot commit scope (test_snapshot_commit_scope.sh)', () {
    late String repo;
    setUp(() {
      if (aiGuardSkip != null) return;
      repo = fx.at('ai');
      Directory(
        p.join(repo, 'quests', 'alpha', 'history'),
      ).createSync(recursive: true);
      fx.git(fx.base, ['init', '-q', repo]);
      _copyDir(p.join(aiStateDir!, 'schemas'), p.join(repo, 'schemas'));
      _copyDir(p.join(aiStateDir!, '.githooks'), p.join(repo, '.githooks'));
      Process.runSync('chmod', ['+x', p.join(repo, '.githooks', 'pre-commit')]);
      File(
        p.join(aiStateDir!, '.gitignore'),
      ).copySync(p.join(repo, '.gitignore'));
      write(p.join(repo, 'quests/alpha/todos.alpha.todo.yaml'), 'todos: []\n');
      write(p.join(repo, 'quests/alpha/live-trail.md'), '# trail\n');
      fx.git(repo, ['add', '-A']);
      fx.git(repo, ['commit', '-q', '-m', 'base']);
      fx.git(repo, ['config', 'core.hooksPath', '.githooks']);
    });

    void edit(String what) {
      write(
        p.join(repo, 'quests/alpha/todos.alpha.todo.yaml'),
        'todos: []\n# $what\n',
      );
      write(p.join(repo, 'quests/alpha/live-trail.md'), '# trail\n$what\n');
      fx.git(repo, ['add', '-A']);
    }

    test('BK-AIS-58: a session\'s sweep of a todo file and its trail is '
        'refused [2026-12-24]', () {
      edit('one');
      final r = fx.git(repo, ['commit', '-q', '-m', 'a sweep'], check: false);
      expect(r.exitCode, isNot(0));
      expect(
        '${r.stdout}${r.stderr}',
        allOf(contains('commit-scope'), contains('trail')),
      );
    }, skip: aiGuardSkip);

    test('BK-AIS-59: the snapshot commit says so and is accepted; the '
        'permission does not outlive it [2026-12-24]', () async {
      edit('one');
      final git = SkillGit(aiLog(out, err), environment: fx.env);
      expect(
        await aiSnapshotCommit(git, repo, const ['-q'], hostname: 'hostA'),
        isTrue,
        reason: all(),
      );
      expect(fx.out(repo, ['status', '--porcelain']), isEmpty);
      expect(
        fx.out(repo, ['log', '-1', '--format=%s']),
        startsWith('chore: snapshot ai state on hostA at '),
      );
      expect(fx.env.containsKey('TOM_AI_WIDE_COMMIT'), isFalse);
      expect(Platform.environment['TOM_AI_WIDE_COMMIT'], isNull);
      edit('two');
      expect(
        fx.git(repo, ['commit', '-q', '-m', 'next'], check: false).exitCode,
        isNot(0),
      );
    }, skip: aiGuardSkip);

    test('BK-AIS-60: the command it runs names the variable on that one '
        'command (the run line) [2026-12-24]', () async {
      final git = SkillGit(aiLog(out, err, dryRun: true), environment: fx.env);
      await aiSnapshotCommit(
        git,
        repo,
        const [],
        hostname: 'h',
        now: DateTime.utc(2026, 12, 24, 1, 2, 3),
      );
      expect(
        '$out',
        '[info] DRY-RUN: env TOM_AI_WIDE_COMMIT=1 git -C $repo commit -m '
            'chore: snapshot ai state on h at 2026-12-24T01:02:03Z\n',
      );
    }, skip: aiGuardSkip);
  });
}
