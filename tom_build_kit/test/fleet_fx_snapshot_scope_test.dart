/// The fleet fixture `test_snapshot_commit_scope.sh`, ported (al_the_bear
/// 05a_wst1a2): a snapshot of `_ai` gets past the commit-scope guard, a
/// session's sweep does not. `tom_push_ai` and `tom_reconcile_ai` snapshot
/// with `git add -A` - every quest's todo files and trail together, the
/// shape `_ai/schemas/commit_scope.py` refuses from a session - so a
/// snapshot says it is deliberate with `TOM_AI_WIDE_COMMIT=1` on that one
/// commit.
///
/// A real repository carries the tree's real guard and hook (`_ai/schemas`,
/// `_ai/.githooks`); its buildkit is a stand-in that accepts, because from a
/// copy buildkit would judge the real `_ai`'s index (build_tom
/// aiscoperoot1): the Python guard is what is judged here.
///
/// Test IDs: BK-FXL-15..18.
@TestOn('vm')
// The skills run as processes: slow on a loaded host.
@Timeout(Duration(minutes: 5))
@Tags(['fleet-fixture'])
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';

import 'helpers/fleet_fixture.dart';

void main() {
  String ai() => p.join(fleetRoot, '_ai');
  final skip =
      fleetSkip ??
      (File(p.join(fleetRoot, '_ai', 'schemas', 'todo_schema_guard.py'))
                  .existsSync() &&
              File(p.join(fleetRoot, '_ai', '.githooks', 'pre-commit'))
                  .existsSync()
          ? null
          : 'no _ai guard (schemas/, .githooks/) in this tree');

  late Directory scratch;
  late HermeticGit git;
  late String repo;
  late Map<String, String> env;

  setUp(() async {
    if (skip != null) return;
    scratch = FleetScratch.create('snapshot_scope');
    git = HermeticGit.create(scratch);
    repo = p.join(scratch.path, 'ai');
    await FixtureShapes.copy('snapshot_scope_ai', Directory(repo), (t) async {
      git.git(t.path, ['init', '-q']);
      await copyTree(
        Directory(p.join(ai(), 'schemas')),
        Directory(p.join(t.path, 'schemas')),
      );
      await copyTree(
        Directory(p.join(ai(), '.githooks')),
        Directory(p.join(t.path, '.githooks')),
      );
      // The real _ai's ignores too: the hook's Python writes
      // schemas/__pycache__/, ignored in _ai.
      File(p.join(ai(), '.gitignore')).copySync(p.join(t.path, '.gitignore'));
      final cache = Directory(p.join(t.path, 'schemas', '__pycache__'));
      if (cache.existsSync()) cache.deleteSync(recursive: true);
      File(p.join(t.path, 'quests', 'alpha', 'todos.alpha.todo.yaml'))
        ..createSync(recursive: true)
        ..writeAsStringSync('todos: []\n');
      File(p.join(t.path, 'quests', 'alpha', 'live-trail.md'))
          .writeAsStringSync('# trail\n');
      git.git(t.path, ['add', '-A']);
      git.git(t.path, ['commit', '-q', '-m', 'base']);
      git.git(t.path, ['config', 'core.hooksPath', '.githooks']);
      // The parity log the copied hook writes is not what this test judges.
      File(p.join(t.path, '.git', 'info', 'exclude')).writeAsStringSync(
        'quests/al_the_bear/history/\n',
        mode: FileMode.append,
      );
    });
    final bk = File(p.join(scratch.path, 'accept_buildkit'))
      ..writeAsStringSync(
        '#!/bin/sh\n[ "\$1" = "--version" ] && { echo "BuildKit stand-in"; '
        'exit 0; }\nexit 0\n',
      );
    makeExecutable(bk.path);
    env = git.env({'TOM_AI_HOOK_BUILDKIT': bk.path})
      ..remove('TOM_AI_WIDE_COMMIT');
  });
  tearDownAll(FixtureShapes.dispose);

  void edit(String what) {
    File(p.join(repo, 'quests', 'alpha', 'todos.alpha.todo.yaml'))
        .writeAsStringSync('todos: []\n# $what\n');
    File(p.join(repo, 'quests', 'alpha', 'live-trail.md'))
        .writeAsStringSync('# trail\n$what\n');
    git.git(repo, ['add', '-A']);
  }

  ProcessResult commit(
    String message, [
    Map<String, String> extra = const {},
  ]) => Process.runSync(
    'git',
    ['-C', repo, 'commit', '-q', '-m', message],
    environment: {...env, ...extra},
    includeParentEnvironment: false,
  );

  test(
    'BK-FXL-15: a sweep of a todo file and its trail is refused by the '
    'commit-scope guard [2027-01-02]',
    skip: skip,
    () {
      edit('one');
      final r = commit("a session's sweep");
      final out = '${r.stdout}${r.stderr}';
      expect(r.exitCode, isNot(0));
      expect(out, contains('commit-scope'));
      expect(out, contains('trail'));
    },
  );

  test(
    'BK-FXL-16: the same staged set commits as a snapshot with '
    'TOM_AI_WIDE_COMMIT=1 [2027-01-02]',
    skip: skip,
    () {
      edit('one');
      final r = commit('chore: snapshot', {'TOM_AI_WIDE_COMMIT': '1'});
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
      expect(
        '${git.git(repo, ['status', '--porcelain']).stdout}'.trim(),
        isEmpty,
      );
    },
  );

  test(
    'BK-FXL-17: the permission does not outlive its commit - the next '
    'sweep is refused again [2027-01-02]',
    skip: skip,
    () {
      edit('one');
      expect(
        commit('chore: snapshot', {'TOM_AI_WIDE_COMMIT': '1'}).exitCode,
        0,
      );
      edit('two');
      expect(commit('the next sweep').exitCode, isNot(0));
    },
  );

  test(
    'BK-FXL-18: both snapshot skills pass TOM_AI_WIDE_COMMIT=1 on their '
    'snapshot commit, and neither exports it [2027-01-02]',
    skip: fleetSkip,
    () {
      for (final skill in [
        'tom_push_ai/tom_push_ai.sh',
        'tom_reconcile_ai/tom_reconcile_ai.sh',
      ]) {
        final text = File(p.join(fleetSkills!, skill)).readAsStringSync();
        expect(
          text,
          contains(r'env TOM_AI_WIDE_COMMIT=1 git -C "$ai_path" commit'),
          reason: '$skill passes it on the snapshot commit',
        );
        expect(
          RegExp(
            r'^\s*export\s+TOM_AI_WIDE_COMMIT',
            multiLine: true,
          ).hasMatch(text),
          isFalse,
          reason: '$skill does not export it',
        );
      }
    },
  );
}
