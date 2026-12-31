/// The commit guard (`ai.commit-guard`, `ai.commit-guard-advisory`), ported
/// from `_ai/schemas/test_todo_schema_guard.py`: every case parts A-C did
/// not port (the staged, schema, reference, erasure, advisory, quest
/// checkout, migrate, batch-reader and git-listing cases; TGD-1..49) and the
/// two hook cases of `_ai/schemas/test_ai_layout.py` part D left (6 and 7;
/// TGD-50..51), plus what the port decided (TGD-52..56).
///
/// The Python cases ran the guard, or the real hook shim, in scratch
/// repositories. Here the same scratch repositories are built with real git
/// and the ENGINE runs with the scratch repository as its directory
/// (`runGuard(cwd: ...)`); a hook's environment (a worktree's GIT_DIR, the
/// temporary GIT_INDEX_FILE of `git commit --only`, the private index of
/// Migrate...) is handed to it as `environment`. The rule itself runs in
/// TGD-54 (the process's directory decides the repository, so it is run
/// from here and names it not checked).
///
/// Test IDs: AIBBAS-TGD-1..56.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rule.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_references.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_schema_guard.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_shape.dart';
import 'package:tom_aibuild_base/src/check/snapshot.dart';

// --- the fixtures of test_todo_schema_guard.py ------------------------------

const valid = '''
quest: demo
todos:
  - id: demo1
    description: A valid item
    status: completed
    completed_date: 2026-07-27
''';

const advisory = '''
quest: demo
todos:
  - id: tree-wide
    description: Scopes a bare directory, which pass 5 asks about.
    status: not-started
    scope:
      files:
        - tom_ai/core/
  - id: will-create
    description: Names a file that does not exist yet, which pass 6 asks about.
    status: not-started
    scope:
      files:
        - tom_ai/core/never_written.dart
''';

const uiNulls = '''
quest: demo
todos:
  - id: uinull1
    title: null
    description: written by the VS Code todo panel
    status: not-started
    priority: null
    tags: null
    scope: null
    references: null
    decisions:
      - summary: which way round
        decision_needed: null
        decision: null
    notes: null
    created: null
    updated: null
    completed_date: null
    completed_by: null
    author: null
    archived: null
    deleted: null
''';

const requiredNull = '''
quest: demo
todos:
  - id: reqnull1
    description: null
    status: not-started
''';

const duplicateKey = '''
quest: demo
todos:
  - id: dup1
    description: A stamped completion date, then a null under the same key.
    status: completed
    completed_date: 2026-09-08
    completed_date: null
''';

const oldDialect = '''
quest: demo
todos:
  - id: demo2
    text: written in the pre-migration dialect
    status: done
    completed: 2026-07-27
    resolution: fixed it
''';

const inProgress = '''
quest: demo
todos:
  - id: prog1
    description: valid today, uses in-progress
    status: in-progress
''';

const refLive = '''
quest: demo
todos:
  - id: base-item
    description: The dependency target.
    status: completed
  - id: ref-local
    description: Depends on a todo in this file.
    status: not-started
    dependencies:
      - base-item
  - id: ref-archived
    description: Depends on a todo in the archived sibling.
    status: not-started
    dependencies:
      - archived-target
''';

const refArchived = '''
quest: demo
todos:
  - id: archived-target
    description: Lives in the archived sibling of the live file.
    status: completed
''';

const timestampedDate = '''
quest: demo
todos:
  - id: demo1
    description: Completed, the date written as a timestamp
    status: completed
    completed_date: 2026-10-20T12:37:25+0200
    created: 2026-10-01
''';

const qxTodos = '''
quest: qx
todos:
  - id: qx1
    description: A valid item of a repo-based quest
    status: not-started
''';

const questRules = {
  '.gitattributes': '*.todo.yaml merge=ai-yaml-smart\n',
  '.gitignore': 'history/trail/\n',
};

const mqLive = '''
quest: mq
todos:
  - id: mq1
    description: A todo of the quest being migrated
    status: not-started
    dependencies:
      - mq0
''';

const mqArchived = '''
quest: mq
todos:
  - id: mq0
    description: Archived, the target of mq1's edge
    status: completed
''';

const otherLive = '''
quest: other
todos:
  - id: o1
    description: Blocked by a todo of the migrated quest
    status: blocked
    blocked_by:
      - mq/mq1
  - id: o2
    description: Another todo
    status: not-started
''';

const questsFolder =
    'quests:\n  - { id: mq, type: folder }\n  - { id: other, type: folder }\n';

const splitLive = '''
quest: demo
todos:
  - id: base-item
    description: The dependency target. Nothing here points anywhere.
    status: completed
''';

const splitArchived = '''
quest: demo
todos:
  - id: arch-dependent
    description: Depends on a todo that lives in the live file.
    status: not-started
    dependencies:
      - base-item
''';

const moveLive = '''
quest: demo
todos:
  - id: keeper
    description: Stays in the live file throughout.
    status: not-started
  - id: mover
    description: A completed todo, about to be archived.
    status: completed
    completed_date: 2026-08-21
''';

const moveArchived = '''
quest: demo
todos:
  - id: already-archived
    description: Archived in an earlier pass.
    status: completed
    completed_date: 2026-07-01
''';

final movedOut = moveLive.split('  - id: mover').first;

const movedIn = '''$moveArchived  - id: mover
    description: A completed todo, about to be archived.
    status: completed
    completed_date: 2026-08-21
    archived: 2026-08-21
''';

/// The fixtures the preflight discovers (the Python walks its globals).
final fixtures = <String, String>{
  'VALID': valid,
  'ADVISORY': advisory,
  'UI_NULLS': uiNulls,
  'REQUIRED_NULL': requiredNull,
  'DUPLICATE_KEY': duplicateKey,
  'OLD_DIALECT': oldDialect,
  'IN_PROGRESS': inProgress,
  'REF_LIVE': refLive,
  'REF_ARCHIVED': refArchived,
  'TIMESTAMPED_DATE': timestampedDate,
  'QX_TODOS': qxTodos,
  'MQ_LIVE': mqLive,
  'MQ_ARCHIVED': mqArchived,
  'OTHER_LIVE': otherLive,
  'SPLIT_LIVE': splitLive,
  'SPLIT_ARCHIVED': splitArchived,
  'MOVE_LIVE': moveLive,
  'MOVE_ARCHIVED': moveArchived,
  'MOVED_OUT': movedOut,
  'MOVED_IN': movedIn,
};

const invalidByDesign = {
  'REQUIRED_NULL',
  'OLD_DIALECT',
  'DUPLICATE_KEY',
  'TIMESTAMPED_DATE',
};

// --- helpers ----------------------------------------------------------------

late Directory sandbox;

String tomRootOfThisCheckout() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) throw StateError('no Tom root above ${Directory.current}');
    dir = up;
  }
}

final liveSchema = File(
  p.join(tomRootOfThisCheckout(), '_ai', 'schemas', 'yaml', 'todo.schema.json'),
).readAsStringSync();

/// Git without the user's configuration (no global hooks path, signing).
const gitEnv = {
  'GIT_AUTHOR_NAME': 'test',
  'GIT_AUTHOR_EMAIL': 'test@example.invalid',
  'GIT_COMMITTER_NAME': 'test',
  'GIT_COMMITTER_EMAIL': 'test@example.invalid',
  'GIT_CONFIG_GLOBAL': '/dev/null',
  'GIT_CONFIG_NOSYSTEM': '1',
};

ProcessResult run(List<String> args, String cwd, {Map<String, String>? env}) {
  final r = Process.runSync(
    'git',
    args,
    workingDirectory: cwd,
    environment: {...gitEnv, ...?env},
  );
  return r;
}

void write(String repo, String rel, String text) {
  final f = File(p.join(repo, rel));
  f.parent.createSync(recursive: true);
  f.writeAsStringSync(text);
}

void append(String repo, String rel, String text) =>
    File(p.join(repo, rel)).writeAsStringSync(text, mode: FileMode.append);

/// A fresh `_ai` with [files] committed, nested in its own case folder (the
/// Tom root the sweep walks), never reused between cases.
String newRepo(String name, Map<String, String> files) {
  final caseRoot = p.join(sandbox.path, name);
  final repo = p.join(caseRoot, '_ai');
  Directory(p.join(repo, 'schemas', 'yaml')).createSync(recursive: true);
  Directory(p.join(repo, 'quests', 'demo')).createSync(recursive: true);
  write(repo, todoSchemaRepoPath, liveSchema);
  files.forEach((rel, text) => write(repo, rel, text));
  run(['init', '-q', '-b', 'main'], repo);
  run(['add', '-A'], repo);
  run(['commit', '-qm', 'base'], repo);
  return repo;
}

void editSchema(String repo, void Function(Map<String, Object?> s) fn) {
  final f = File(p.join(repo, todoSchemaRepoPath));
  final s = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
  fn(s);
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(s));
}

Map<String, Object?> todoDef(Map<String, Object?> s) =>
    (s[r'$defs'] as Map<String, Object?>)['todo'] as Map<String, Object?>;

Map<String, Object?> todoProps(Map<String, Object?> s) =>
    todoDef(s)['properties'] as Map<String, Object?>;

/// The guard on [repo]'s commit, run from [cwd] (default [repo]), its Tom
/// root the case folder.
Future<GuardVerdict> guard(
  String repo, {
  String? cwd,
  String? ai,
  Map<String, String>? env,
}) {
  final aiDir = ai ?? repo;
  final root = p.dirname(aiDir);
  forgetQuestDirectories();
  return runGuard(
    aiDir: aiDir,
    tomRoot: root,
    cwd: cwd ?? repo,
    environment: env == null ? null : {...Platform.environment, ...env},
    disk: AiCorpus.onDisk(root),
  );
}

/// The verdict as one text, the way the Python's output was searched.
String said(GuardVerdict v) => [
  ?v.notChecked,
  for (final f in v.blocking)
    '${f.kind} ${f.path} ${f.todoId ?? ''} ${f.field ?? ''} '
        '${f.target ?? ''} ${f.detail}',
  for (final f in v.disk) 'disk ${f.path} ${f.field ?? ''} ${f.detail}',
  ...v.advisory,
].join('\n');

int exitOf(GuardVerdict v) => v.refused ? 1 : 0;

List<String> blockingKinds(GuardVerdict v) => [
  for (final f in v.blocking) f.kind,
];

/// Puts [content] in the index under [pathBytes] without touching the disk
/// (a name the filesystem will not hold); false when git declined it.
Future<bool> stageByName(
  String repo,
  List<int> pathBytes,
  String content,
) async {
  final h = await Process.start('git', [
    'hash-object',
    '-w',
    '--stdin',
  ], workingDirectory: repo);
  final shaF = h.stdout.transform(utf8.decoder).join();
  final hErr = h.stderr.drain<void>();
  h.stdin.add(utf8.encode(content));
  await h.stdin.close();
  final sha = (await shaF).trim();
  await hErr;
  await h.exitCode;
  final u = await Process.start('git', [
    'update-index',
    '--add',
    '-z',
    '--index-info',
  ], workingDirectory: repo);
  final uOut = u.stdout.drain<void>();
  final uErr = u.stderr.drain<void>();
  u.stdin.add([...utf8.encode('100644 $sha\t'), ...pathBytes, 0]);
  await u.stdin.close();
  await uOut;
  await uErr;
  expect(await u.exitCode, 0);
  final listed =
      Process.runSync(
            'git',
            ['ls-files', '-z'],
            workingDirectory: repo,
            stdoutEncoding: null,
          ).stdout
          as List<int>;
  final want = String.fromCharCodes(pathBytes);
  return String.fromCharCodes(listed).split('\u0000').contains(want);
}

/// A sandbox `_ai` and a repo-based quest `qx` in it: a clone, or a
/// worktree of `_ai/.quest-repos/quests.git` on `quest/qx`.
(String, String) questCheckout(
  String name, {
  bool multi = false,
  Map<String, String> files = const {},
}) {
  final ai = newRepo(name, {'quests/demo/todos.demo.todo.yaml': valid});
  final q = p.join(ai, 'quests', 'qx');
  final seed = p.join(p.dirname(ai), 'seed');
  Directory(seed).createSync(recursive: true);
  final base = {
    'todos.qx.todo.yaml': qxTodos,
    'overview.qx.md': '# qx\n',
    ...questRules,
    ...files,
  };
  base.forEach((rel, text) => write(seed, rel, text));
  run(['init', '-q', '-b', multi ? 'quest/qx' : 'main'], seed);
  run(['add', '-A'], seed);
  run(['commit', '-qm', 'scaffold'], seed);
  if (multi) {
    final bare = p.join(ai, '.quest-repos', 'quests.git');
    run(['clone', '-q', '--bare', seed, bare], ai);
    run(['worktree', 'add', '-q', q, 'quest/qx'], bare);
  } else {
    run(['clone', '-q', seed, q], ai);
  }
  return (ai, q);
}

/// Writes and stages one file of [repo].
void stage(String repo, String rel, String text, {Map<String, String>? env}) {
  write(repo, rel, text);
  run(['add', '--', rel], repo, env: env);
}

/// Commits what is staged, unchecked (the hook's verdict is the engine's).
void commitStaged(String repo, [String message = 'edit']) =>
    run(['commit', '-qm', message, '--no-verify'], repo);

void checked(GuardVerdict v) {
  expect(v.notChecked, isNull);
}

/// The sandbox `_ai` with folder quests `mq` and `other` (Migrate...).
String migrateRepo(String name) {
  final ai = newRepo(name, {'quests/demo/todos.demo.todo.yaml': valid});
  write(ai, 'quests/mq/todos.mq.todo.yaml', mqLive);
  write(ai, 'quests/mq/todos-archived.mq.todo.yaml', mqArchived);
  write(ai, 'quests/mq/overview.mq.md', '# mq\n');
  write(ai, 'quests/other/todos.other.todo.yaml', otherLive);
  write(ai, 'quests.yaml', questsFolder);
  write(ai, '.gitignore', '__pycache__/\n');
  run(['add', '-A'], ai);
  run(['commit', '-qm', 'folder quests', '--no-verify'], ai);
  return ai;
}

/// The Migrate... commit's index, private (GIT_INDEX_FILE): read from
/// HEAD, the folder removed, quests.yaml and .gitignore added; answers the
/// environment the hook would get.
Map<String, String> migrateIndex(
  String ai,
  String entry, {
  void Function(String ai, Map<String, String> env)? extra,
}) {
  write(
    ai,
    'quests.yaml',
    questsFolder.replaceFirst('{ id: mq, type: folder }', entry) +
        (entry.contains('multi')
            ? 'repos:\n  quests: { url: git@example.invalid:quests.git }\n'
            : ''),
  );
  write(ai, '.gitignore', '__pycache__/\n/quests/mq/\n');
  final env = {'GIT_INDEX_FILE': p.join(p.dirname(ai), 'index-mq')};
  run(['read-tree', 'HEAD'], ai, env: env);
  run(['rm', '-r', '-q', '--cached', '--', 'quests/mq'], ai, env: env);
  run(['add', '--', 'quests.yaml', '.gitignore'], ai, env: env);
  extra?.call(ai, env);
  return env;
}

String splitRepo(String name) => newRepo(name, {
  'quests/demo/todos.demo.todo.yaml': splitLive,
  'quests/demo/todos-archived.demo.todo.yaml': splitArchived,
});

String moveRepo(String name) => newRepo(name, {
  'quests/demo/todos.demo.todo.yaml': moveLive,
  'quests/demo/todos-archived.demo.todo.yaml': moveArchived,
});

/// A fixture whose Tom root holds one code workspace beside `_ai`.
String advisoryRepo(String name, Map<String, String> files) {
  final repo = newRepo(name, files);
  Directory(
    p.join(p.dirname(repo), 'ws', 'tom_ai', 'core'),
  ).createSync(recursive: true);
  return repo;
}

String gitShow(String repo, String object) =>
    run(['show', object], repo).stdout as String;

void main() {
  setUp(() {
    sandbox = Directory.systemTemp.createTempSync('aibb_tgd_');
    // The real path: git answers its top level resolved (/private/var).
    sandbox = Directory(sandbox.resolveSymbolicLinksSync());
  });
  tearDown(() {
    if (sandbox.existsSync()) sandbox.deleteSync(recursive: true);
  });

  group('staged data (invariant 1)', () {
    test('AIBBAS-TGD-1: staged_good: a clean staged todo commits', () async {
      final repo = newRepo('staged_good', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(
        repo,
        'quests/demo/todos.b.todo.yaml',
        valid.replaceAll('demo1', 'demo3'),
      );
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-2: staged_bad: a staged todo in the pre-migration '
        'dialect is refused', () async {
      final repo = newRepo('staged_bad', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      append(
        repo,
        'quests/demo/todos.demo.todo.yaml',
        oldDialect.split('todos:\n')[1],
      );
      run(['add', '-A'], repo);
      final v = await guard(repo);
      final out = said(v);
      for (final key in [
        'completed',
        'resolution',
        'text',
        "'done' is not one of",
      ]) {
        expect(out, contains(key));
      }
      expect(exitOf(v), 1);
      expect(blockingKinds(v).toSet(), {'data'});
    });

    test('AIBBAS-TGD-3: staged_ui_nulls_commit: every optional field an '
        'explicit null commits', () async {
      final repo = newRepo('staged_ui_nulls', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(repo, 'quests/demo/todos.ui.todo.yaml', uiNulls);
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-4: staged_required_null_refused: a null in a required '
        'field is a fault', () async {
      final repo = newRepo('staged_required_null', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(repo, 'quests/demo/todos.req.todo.yaml', requiredNull);
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(said(v), contains("None is not of type 'string'"));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-5: staged_non_utf8_is_refused_not_crashed', () async {
      final repo = newRepo('non_utf8', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      File(p.join(repo, 'quests/demo/todos.binary.todo.yaml')).writeAsBytesSync(
        [...utf8.encode('quest: demo\ntodos: []\n# '), 0xa3, 0xa3, 10],
      );
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(said(v), contains('not UTF-8'));
      expect(v.blocking.single.kind, 'data');
      expect(v.blocking.single.path, 'quests/demo/todos.binary.todo.yaml');
      expect(exitOf(v), 1);
    });

    test(
      'AIBBAS-TGD-6: a_filename_git_would_quote_is_still_this_commit',
      () async {
        const accented = 'quests/demo/todos.café.todo.yaml';
        const newlined = 'quests/demo/todos.two\nlines.todo.yaml';
        final repo = newRepo('quoted_names', {
          'quests/demo/todos.demo.todo.yaml': valid,
        });
        expect(
          await stageByName(repo, utf8.encode(accented), oldDialect),
          isTrue,
        );
        final newlineStaged = await stageByName(
          repo,
          utf8.encode(newlined),
          oldDialect,
        );
        final v = await guard(repo);
        final paths = {for (final f in v.blocking) f.path};
        expect(paths, contains(accented));
        if (newlineStaged) expect(paths, contains(newlined));
        expect(blockingKinds(v), everyElement('data'));
        expect(exitOf(v), 1);
      },
    );

    test('AIBBAS-TGD-7: a_tracked_path_that_is_not_utf8_is_a_verdict_not_a_'
        'crash', () async {
      final repo = newRepo('not_utf8_path', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      await stageByName(repo, [
        ...utf8.encode('quests/demo/todos.bad'),
        0xa3,
        ...utf8.encode('.todo.yaml'),
      ], valid);
      final v = await guard(repo);
      expect(v.blocking.single.kind, 'paths-unreadable');
      expect(said(v), contains("cannot read this repository's paths"));
      expect(said(v), contains('git ls-files'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-8: a_broken_clone_path_and_a_broken_file_path_get_'
        'different_remedies (the function half)', () {
      final clone = brokenPathRemedy(
        'git rev-parse --show-toplevel: not UTF-8 (...)',
      );
      final tracked = brokenPathRemedy('git ls-files -z: not UTF-8 (...)');
      expect(clone, allOf(contains('clone'), contains('re-clone')));
      expect(tracked, allOf(contains('rename'), contains('git ls-files')));
      expect(clone, isNot(tracked));
    });

    test('AIBBAS-TGD-9: every_git_listing_asks_for_z: no listing goes '
        'through the raw git helpers', () {
      final src = File(
        'lib/src/check/rules/ai/todo_schema_guard.dart',
      ).readAsStringSync();
      final calls = RegExp(
        r'(?<![\w<])_git(?:Ok)?\(\s*(?:const\s*)?\[?\s*'
        r"(?:'([\w-]+)')?",
      ).allMatches(src).toList();
      // Anti-vacuity: the matcher must see the direct calls there are.
      expect(calls.length, greaterThanOrEqualTo(5));
      const listings = {
        'ls-files',
        'ls-tree',
        'diff',
        'status',
        'for-each-ref',
        'show-ref',
        'grep',
      };
      final bad = [
        for (final m in calls)
          if (listings.contains(m[1])) m[0],
      ];
      expect(bad, isEmpty, reason: 'listings bypassing gitPaths (-z)');
    });

    test('AIBBAS-TGD-10: dirty_worktree_does_not_block: an unstaged bad file '
        'warns', () async {
      final repo = newRepo('dirty_worktree', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(repo, 'quests/demo/todos.dirty.todo.yaml', oldDialect);
      final v = await guard(repo);
      expect(exitOf(v), 0, reason: said(v));
      expect(v.disk.map((f) => f.path).toSet(), {
        '_ai/quests/demo/todos.dirty.todo.yaml',
      });
    });

    test(
      'AIBBAS-TGD-11: sweep_reports_only_what_the_commit_does_not_carry',
      () async {
        final repo = newRepo('sweep_scope', {
          'quests/demo/todos.demo.todo.yaml': valid,
        });
        write(repo, 'quests/demo/todos.staged.todo.yaml', oldDialect);
        write(
          repo,
          'quests/demo/todos.later.todo.yaml',
          valid.replaceAll('demo1', 'demo5'),
        );
        run([
          'add',
          'quests/demo/todos.staged.todo.yaml',
          'quests/demo/todos.later.todo.yaml',
        ], repo);
        write(repo, 'quests/demo/todos.later.todo.yaml', oldDialect);
        write(repo, 'quests/demo/todos.dirty.todo.yaml', oldDialect);
        write(p.dirname(repo), 'elsewhere/todos.outside.todo.yaml', oldDialect);
        final v = await guard(repo);
        expect(
          {for (final f in v.blocking) f.path},
          {'quests/demo/todos.staged.todo.yaml'},
        );
        expect(
          {for (final f in v.disk) p.basename(f.path!)},
          {
            'todos.dirty.todo.yaml',
            'todos.later.todo.yaml',
            'todos.outside.todo.yaml',
          },
        );
        expect(commitGuardAdvisoryFindings(v).map((f) => f.repeat).toSet(), {
          'not blocking: not part of this commit',
        });
        expect(exitOf(v), 1);
      },
    );

    test('AIBBAS-TGD-16: staged_duplicate_key_refused: the report names the '
        'key and the line', () async {
      final repo = newRepo('staged_dup', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(repo, 'quests/demo/todos.dup.todo.yaml', duplicateKey);
      run(['add', '-A'], repo);
      final v = await guard(repo);
      final out = said(v);
      expect(out, contains('duplicate key'));
      expect(out, contains('completed_date'));
      expect(out, contains('todos.dup.todo.yaml'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-17: staged_timestamp_in_date_field_refused', () async {
      final repo = newRepo('staged_ts_date', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(repo, 'quests/demo/todos.demo.todo.yaml', timestampedDate);
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(said(v), contains("is not a 'date'"));
      expect(said(v), contains('completed_date'));
      expect(exitOf(v), 1);
    });
  });

  group('schema edits (invariant 2, --schema-diff)', () {
    test('AIBBAS-TGD-12: widen_schema_passes', () async {
      final repo = newRepo('widen', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      editSchema(repo, (s) => todoProps(s)['reviewer'] = {'type': 'string'});
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-13: tighten_schema_refused: a new required property '
        'invalidating a valid file', () async {
      final repo = newRepo('tighten', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      editSchema(repo, (s) {
        final t = todoDef(s);
        t['required'] = {
          ...((t['required'] as List?) ?? const []).cast<String>(),
          'priority',
        }.toList()..sort();
      });
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(said(v), contains("'priority' is a required property"));
      expect(blockingKinds(v), contains('schema-edit'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-14: already_broken_not_blamed (--schema-diff)', () async {
      final repo = newRepo('already_broken', {
        'quests/demo/todos.inprog.todo.yaml': inProgress,
        'quests/demo/todos.broken.todo.yaml': oldDialect,
      });
      editSchema(
        repo,
        (s) => (todoProps(s)['status'] as Map<String, Object?>)['enum'] = [
          'not-started',
          'completed',
        ],
      );
      run(['add', '-A'], repo);
      commitStaged(repo, 'narrow enum');
      final r = await guardSchemaDiff(repo, 'HEAD~1', 'HEAD');
      final paths = {for (final f in r.findings) p.basename(f.path!)};
      expect(paths, contains('todos.inprog.todo.yaml'));
      expect(paths, isNot(contains('todos.broken.todo.yaml')));
      expect(r.exitCode, 1);
    });

    test('AIBBAS-TGD-15: ci_mode_widen_passes (--schema-diff)', () async {
      final repo = newRepo('ci_widen', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      editSchema(repo, (s) => todoProps(s)['reviewer'] = {'type': 'string'});
      run(['add', '-A'], repo);
      commitStaged(repo, 'widen');
      final r = await guardSchemaDiff(repo, 'HEAD~1', 'HEAD');
      expect(r.exitCode, 0, reason: r.message);
      expect(r.message, contains('invalidates nothing'));
    });
  });

  group('quest checkouts', () {
    test('AIBBAS-TGD-18: quest_repo_bad_todo_refused', () async {
      final (ai, q) = questCheckout('quest_repo_bad');
      stage(
        q,
        'todos.qx.todo.yaml',
        oldDialect.replaceFirst('quest: demo', 'quest: qx'),
      );
      final v = await guard(q, ai: ai);
      checked(v);
      expect(said(v), contains('quests/qx/todos.qx.todo.yaml'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-19: quest_repo_good_commit_passes', () async {
      final (ai, q) = questCheckout('quest_repo_good');
      stage(
        q,
        'todos.qx.todo.yaml',
        '$qxTodos  - id: qx2\n    description: more\n'
            '    status: not-started\n',
      );
      final v = await guard(q, ai: ai);
      checked(v);
      expect(exitOf(v), 0, reason: said(v));
    });

    test(
      'AIBBAS-TGD-20: quest_repo_rules_files_are_part_of_its_layout',
      () async {
        final (ai, q) = questCheckout(
          'quest_repo_rules',
          files: {'.gitattributes': '', '.gitignore': ''},
        );
        // The scaffold committed them empty; drop them and add them again so
        // the index ADDS them (as a fresh checkout's first commit does).
        run(['rm', '-q', '--cached', '.gitattributes', '.gitignore'], q);
        commitStaged(q, 'without rules');
        write(q, '.gitattributes', '*.todo.yaml merge=ai-yaml-smart\n');
        write(q, '.gitignore', 'history/trail/\n');
        run(['add', '-A'], q);
        final v = await guard(q, ai: ai);
        checked(v);
        expect(exitOf(v), 0, reason: said(v));
      },
    );

    test('AIBBAS-TGD-21: quest_repo_stray_script_refused', () async {
      final (ai, q) = questCheckout('quest_repo_stray');
      stage(q, 'run.py', 'print(1)\n');
      final v = await guard(q, ai: ai);
      expect(v.blocking.single.kind, 'layout');
      expect(v.blocking.single.path, 'quests/qx/run.py');
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-22: quest_worktree_bad_todo_refused', () async {
      final (ai, q) = questCheckout('quest_worktree_bad', multi: true);
      stage(
        q,
        'todos.qx.todo.yaml',
        oldDialect.replaceFirst('quest: demo', 'quest: qx'),
      );
      final v = await guard(q, ai: ai);
      checked(v);
      expect(said(v), contains('quests/qx/todos.qx.todo.yaml'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-23: quest_worktree_good_commit_passes', () async {
      final (ai, q) = questCheckout('quest_worktree_good', multi: true);
      stage(q, 'notes/quest-notes.md', '# notes\n');
      final v = await guard(q, ai: ai);
      checked(v);
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-24: quest_worktree_commit_only_refused: the hook '
        "environment's GIT_DIR and temporary GIT_INDEX_FILE", () async {
      final (ai, q) = questCheckout('quest_worktree_only', multi: true);
      write(
        q,
        'todos.qx.todo.yaml',
        oldDialect.replaceFirst('quest: demo', 'quest: qx'),
      );
      // What `git commit --only -- todos.qx.todo.yaml` hands its hook: a
      // temporary index from HEAD plus the path, and the worktree's GIT_DIR.
      final gitDir = p.normalize(
        p.join(q, (run(['rev-parse', '--git-dir'], q).stdout as String).trim()),
      );
      final env = {
        'GIT_INDEX_FILE': p.join(p.dirname(ai), 'index-only'),
        'GIT_DIR': gitDir,
      };
      run(['read-tree', 'HEAD'], q, env: env);
      run(['add', '--', 'todos.qx.todo.yaml'], q, env: env);
      // The checkout's own index stages nothing: only the hook's sees it.
      expect(exitOf(await guard(q, ai: ai)), 0);
      final v = await guard(q, ai: ai, env: env);
      checked(v);
      expect(said(v), contains('quests/qx/todos.qx.todo.yaml'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-25: quest_repo_snapshot_passes_scope (the guard half: '
        'a todo file and a trail together refuse nothing here)', () async {
      final (ai, q) = questCheckout('quest_repo_snapshot');
      write(
        q,
        'todos.qx.todo.yaml',
        '$qxTodos  - id: qx3\n    description: s\n    status: not-started\n',
      );
      write(q, 'live-trail.md', '# trail\n');
      run(['add', '-A'], q);
      // The scope refusal (family-mixed) is ai.commit-scope's, and
      // TOM_AI_WIDE_COMMIT is its hatch; the guard passes either way.
      final v = await guard(q, ai: ai);
      checked(v);
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-26: quest_repo_references: a quest of the surrounding '
        '_ai resolves, a dependency naming nothing is refused', () async {
      final (ai, q) = questCheckout('quest_repo_refs');
      stage(
        q,
        'todos.qx.todo.yaml',
        '$qxTodos    blocked_by:\n      - demo/demo1\n',
      );
      final ok = await guard(q, ai: ai);
      expect(exitOf(ok), 0, reason: said(ok));
      commitStaged(q);
      stage(
        q,
        'todos.qx.todo.yaml',
        '$qxTodos    dependencies:\n      - nope\n',
      );
      final v = await guard(q, ai: ai);
      expect(said(v), contains('nope'));
      expect(blockingKinds(v), contains('reference'));
      expect(exitOf(v), 1);
    });

    test(
      'AIBBAS-TGD-27: other_repo_with_the_hooks_path_is_named_not_checked',
      () async {
        final ai = newRepo('hook_foreign', {
          'quests/demo/todos.demo.todo.yaml': valid,
        });
        final other = p.join(p.dirname(ai), 'other');
        Directory(other).createSync();
        run(['init', '-q'], other);
        stage(other, 'todos.x.todo.yaml', oldDialect);
        final v = await guard(other, ai: ai);
        expect(v.notChecked, contains('not checked'));
        expect(exitOf(v), 0);
      },
    );
  });

  group('Migrate... commits', () {
    const repoEntry =
        '{ id: mq, type: repo, url: git@example.invalid:quest_mq.git, '
        'branch: main }';

    test('AIBBAS-TGD-28: migrate_commit_to_a_repo_passes', () async {
      final ai = migrateRepo('migrate_repo');
      final env = migrateIndex(ai, repoEntry);
      final v = await guard(ai, env: env);
      expect(blockingKinds(v), isNot(contains('erasure')));
      expect(exitOf(v), 0, reason: said(v));
    });

    test(
      'AIBBAS-TGD-29: migrate_commit_to_a_multi_quest_repo_passes',
      () async {
        final ai = migrateRepo('migrate_multi');
        final env = migrateIndex(ai, '{ id: mq, type: multi, repo: quests }');
        final v = await guard(ai, env: env);
        expect(blockingKinds(v), isNot(contains('erasure')));
        expect(exitOf(v), 0, reason: said(v));
      },
    );

    test(
      'AIBBAS-TGD-30: migrate_commit_still_refuses_an_erasure_beside_it',
      () async {
        final ai = migrateRepo('migrate_erasure');
        final env = migrateIndex(
          ai,
          repoEntry,
          extra: (repo, env) {
            write(
              repo,
              'quests/other/todos.other.todo.yaml',
              otherLive.split('  - id: o2').first,
            );
            run(
              ['add', '--', 'quests/other/todos.other.todo.yaml'],
              repo,
              env: env,
            );
          },
        );
        final v = await guard(ai, env: env);
        expect(blockingKinds(v), contains('erasure'));
        expect(
          v.blocking.where((f) => f.kind == 'erasure').single.todoId,
          'o2',
        );
        expect(exitOf(v), 1);
      },
    );
  });

  group('references (invariants 3 and 4)', () {
    test(
      'AIBBAS-TGD-31: ref_ok: edges that resolve inside one file commit',
      () async {
        final repo = newRepo('ref_ok', {
          'quests/demo/todos.demo.todo.yaml': valid,
        });
        write(
          repo,
          'quests/demo/todos.other.todo.yaml',
          refLive.replaceFirst(
            '  - id: ref-archived\n'
                '    description: Depends on a todo in the archived sibling.\n'
                '    status: not-started\n'
                '    dependencies:\n'
                '      - archived-target\n',
            '',
          ),
        );
        run(['add', '-A'], repo);
        final v = await guard(repo);
        expect(exitOf(v), 0, reason: said(v));
      },
    );

    test('AIBBAS-TGD-32: ref_archived_sibling: an edge into the archived '
        'sibling resolves', () async {
      final repo = newRepo('ref_archived', {
        'quests/demo/todos.demo.todo.yaml': refLive,
        'quests/demo/todos-archived.demo.todo.yaml': refArchived,
      });
      append(
        repo,
        'quests/demo/todos.demo.todo.yaml',
        '  - id: later\n    description: added now\n    status: not-started\n',
      );
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-33: ref_dangling: a staged edge naming no todo is '
        'refused', () async {
      final repo = newRepo('ref_dangling', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      append(
        repo,
        'quests/demo/todos.demo.todo.yaml',
        '  - id: hopeful\n'
            '    description: Depends on something that was never filed.\n'
            '    status: not-started\n'
            '    dependencies:\n'
            '      - never-existed\n',
      );
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(said(v), contains('never-existed'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-34: ref_rename_strands_other_file', () async {
      final repo = splitRepo('ref_rename');
      write(
        repo,
        'quests/demo/todos.demo.todo.yaml',
        splitLive.replaceAll('base-item', 'base-item-renamed'),
      );
      run(['add', 'quests/demo/todos.demo.todo.yaml'], repo);
      final v = await guard(repo);
      final regression = v.blocking.where(
        (f) => f.kind == 'reference-regression',
      );
      expect(regression, isNotEmpty);
      expect(
        regression.map((f) => f.path),
        contains('quests/demo/todos-archived.demo.todo.yaml'),
      );
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-35: ref_delete_strands: a deletion strands the edges '
        'into it', () async {
      final repo = splitRepo('ref_delete');
      run(['rm', '-q', 'quests/demo/todos.demo.todo.yaml'], repo);
      final v = await guard(repo);
      final regression = [
        for (final f in v.blocking)
          if (f.kind == 'reference-regression') f,
      ];
      expect(regression.map((f) => f.target), contains('base-item'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-36: ref_duplicate_id: one id twice in one file', () async {
      final repo = newRepo('ref_duplicate', {
        'quests/demo/todos.demo.todo.yaml': refLive,
      });
      append(
        repo,
        'quests/demo/todos.demo.todo.yaml',
        '  - id: base-item\n'
            '    description: A second definition of an id already in this '
            'file.\n'
            '    status: not-started\n',
      );
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(said(v), contains('defined 2 times'));
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-37: ref_pre_existing_not_blamed', () async {
      final repo = newRepo('ref_pre_existing', {
        'quests/demo/todos.demo.todo.yaml': valid,
        'quests/demo/todos.legacy.todo.yaml':
            '${valid.replaceAll('demo1', 'legacy1')}  - id: legacy2\n'
            '    description: Points at a quest that was deleted years ago.\n'
            '    status: not-started\n'
            '    dependencies:\n'
            '      - long-gone\n',
      });
      write(
        repo,
        'quests/demo/todos.fresh.todo.yaml',
        valid.replaceAll('demo1', 'fresh1'),
      );
      run(['add', 'quests/demo/todos.fresh.todo.yaml'], repo);
      final v = await guard(repo);
      expect(said(v), isNot(contains('long-gone')));
      expect(exitOf(v), 0);
    });
  });

  group('erasure (invariant 5)', () {
    test('AIBBAS-TGD-38: erase_half_archive_refused', () async {
      final repo = moveRepo('erase_half');
      write(repo, 'quests/demo/todos.demo.todo.yaml', movedOut);
      write(repo, 'quests/demo/todos-archived.demo.todo.yaml', movedIn);
      run(['add', 'quests/demo/todos.demo.todo.yaml'], repo);
      final v = await guard(repo);
      expect(blockingKinds(v), ['erasure']);
      expect(v.blocking.single.todoId, 'mover');
      expect(said(v), isNot(contains('keeper')));
      expect(
        commitGuardFindings('_ai', v).single.repeat,
        contains('stage the sibling file'),
      );
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-39: erase_full_archive_passes', () async {
      final repo = moveRepo('erase_full');
      write(repo, 'quests/demo/todos.demo.todo.yaml', movedOut);
      write(repo, 'quests/demo/todos-archived.demo.todo.yaml', movedIn);
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-40: erase_whole_file_deletion_not_blamed', () async {
      final repo = moveRepo('erase_delete');
      run(['rm', '-q', 'quests/demo/todos.demo.todo.yaml'], repo);
      final v = await guard(repo);
      expect(blockingKinds(v), isNot(contains('erasure')));
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-41: erase_in_unstaged_file_not_blamed', () async {
      final repo = moveRepo('erase_unstaged');
      write(repo, 'quests/demo/todos.demo.todo.yaml', movedOut);
      write(
        repo,
        'quests/demo/todos-archived.demo.todo.yaml',
        '$moveArchived  - id: unrelated\n'
            '    description: An ordinary addition to the archive.\n'
            '    status: completed\n',
      );
      run(['add', 'quests/demo/todos-archived.demo.todo.yaml'], repo);
      final v = await guard(repo);
      expect(blockingKinds(v), isNot(contains('erasure')));
      expect(exitOf(v), 0, reason: said(v));
    });
  });

  group('advisory (SCE188) and the disk sweep', () {
    test('AIBBAS-TGD-42: advisory_printed_on_a_passing_todo_commit', () async {
      final repo = advisoryRepo('advisory_printed', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(repo, 'quests/demo/todos.more.todo.yaml', advisory);
      run(['add', '-A'], repo);
      final v = await guard(repo);
      final out = said(v);
      expect(out, contains('todo-advisory'));
      expect(out, contains('scope: 1 live todo(s) scope a bare directory'));
      expect(out, contains('artefacts: 1 scope.files path(s) not on disk'));
      expect(
        out,
        contains('resolved against ${p.join(p.dirname(repo), 'ws')}'),
      );
      expect(out, contains('never blocks'));
      expect(exitOf(v), 0);
      expect(
        commitGuardAdvisoryFindings(v).map((f) => f.code),
        everyElement('ai.commit-guard-advisory.advisory'),
      );
    });

    test('AIBBAS-TGD-43: advisory_silent_when_no_todo_is_staged', () async {
      final repo = advisoryRepo('advisory_silent', {
        'quests/demo/todos.demo.todo.yaml': advisory,
      });
      write(repo, 'quests/demo/notes.md', 'prose\n');
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(v.advisory, isEmpty);
      expect(exitOf(v), 0, reason: said(v));
    });

    test('AIBBAS-TGD-44: advisory_not_printed_on_a_refused_commit', () async {
      final repo = advisoryRepo('advisory_refused', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(repo, 'quests/demo/todos.demo.todo.yaml', oldDialect);
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(v.advisory, isEmpty);
      expect(exitOf(v), 1);
    });

    test('AIBBAS-TGD-45: disk_sweep_skips_a_file_deleted_after_the_walk', () {
      const gone = 'vanished/todos.gone.todo.yaml';
      final disk = AiCorpus(
        root: sandbox.path,
        files: const [gone],
        texts: const {},
        data: const {},
        parseErrors: const {gone: TodoParseError('gone: No such file')},
      );
      expect(
        checkDiskCorpus(disk, TodoSchemaValidator(jsonDecode(liveSchema))),
        isEmpty,
      );
    });

    test('AIBBAS-TGD-48: fixture_repos_do_not_share_a_corpus_root', () {
      final a = newRepo('iso_a', {'quests/demo/todos.demo.todo.yaml': valid});
      final b = newRepo('iso_b', {
        'quests/demo/todos.demo.todo.yaml': valid.replaceAll('demo1', 'demo9'),
      });
      write(
        b,
        'quests/demo/todos.marker.todo.yaml',
        valid.replaceAll('demo1', 'demo8'),
      );
      final seenA = AiCorpus.onDisk(p.dirname(a)).files;
      final seenB = AiCorpus.onDisk(p.dirname(b)).files;
      expect(seenA, isNotEmpty);
      expect(seenB, contains('_ai/quests/demo/todos.marker.todo.yaml'));
      expect(seenA, isNot(contains('_ai/quests/demo/todos.marker.todo.yaml')));
      expect(seenB.length, seenA.length + 1);
    });
  });

  group('the batch reader', () {
    test('AIBBAS-TGD-46: batch_reader_matches_the_per_file_reader', () async {
      final files = {
        'quests/demo/todos.demo.todo.yaml': valid,
        'quests/demo/todos.b.todo.yaml': valid.replaceAll('demo1', 'demo3'),
        'quests/demo/todos.c.todo.yaml': valid.replaceAll('demo1', 'demo4'),
      };
      final repo = newRepo('batch_reader_matches', files);
      final paths = files.keys.toList()..sort();
      final got = await readBlobs(GuardRepo(repo), 'HEAD', paths);
      expect(got.keys.toList()..sort(), paths);
      for (final x in paths) {
        expect(got[x], gitShow(repo, 'HEAD:$x'));
      }
    });

    test('AIBBAS-TGD-47: batch_reader_skips_a_missing_object', () async {
      final files = {
        'quests/demo/todos.demo.todo.yaml': valid,
        'quests/demo/todos.b.todo.yaml': valid.replaceAll('demo1', 'demo3'),
      };
      final repo = newRepo('batch_reader_missing', files);
      final got = await readBlobs(GuardRepo(repo), 'HEAD', const [
        'quests/demo/todos.demo.todo.yaml',
        'quests/demo/todos.gone.todo.yaml',
        'quests/demo/todos.b.todo.yaml',
      ]);
      expect(got.keys, isNot(contains('quests/demo/todos.gone.todo.yaml')));
      expect(got.keys.toSet(), files.keys.toSet());
      for (final x in files.keys) {
        expect(got[x], gitShow(repo, 'HEAD:$x'));
      }
      expect(await readBlobs(GuardRepo(repo), 'HEAD', const []), isEmpty);
    });
  });

  test('AIBBAS-TGD-49: preflight_schema_accepts_the_fixtures: the fixtures '
      'validate, and those invalid by design do not', () {
    final validator = TodoSchemaValidator(jsonDecode(liveSchema));
    final docs = <String, Object?>{};
    for (final e in fixtures.entries) {
      try {
        docs[e.key] = parseTodoYaml(e.value, origin: e.key);
      } on TodoParseError {
        continue;
      }
    }
    expect(docs.length, greaterThanOrEqualTo(8));
    for (final e in docs.entries) {
      final errors = validator.iterErrors(e.value);
      if (invalidByDesign.contains(e.key)) {
        expect(errors, isNotEmpty, reason: '${e.key} now validates');
      } else {
        expect(errors, isEmpty, reason: '${e.key}: ${errors.join('; ')}');
      }
    }
  });

  group('the layout through the guard (test_ai_layout.py 6, 7)', () {
    String scratchAi() {
      final repo = newRepo('e2e', {
        'quests/q/overview.q.md': '# Q\n',
        'quests/q/old_tool.py': 'print(1)\n',
        'schemas/ai_layout_exceptions.txt':
            'quests/q/old_tool.py  # grandfathered\n',
      });
      return repo;
    }

    Future<GuardVerdict> tryCommit(String repo, String rel, String text) async {
      stage(repo, rel, text);
      final v = await guard(repo);
      if (v.refused) {
        run(['reset', '-q', '--', rel], repo);
        File(p.join(repo, rel)).deleteSync();
      } else {
        commitStaged(repo, 'add $rel');
      }
      return v;
    }

    test(
      'AIBBAS-TGD-50: guard_refuses_stray: a new top-level entry and a '
      "script at a quest's top are refused, a document folder passes",
      () async {
        final repo = scratchAi();
        final r1 = await tryCommit(repo, 'clarifications/x.md', '# x\n');
        final r2 = await tryCommit(repo, 'quests/q/run.py', 'print(1)\n');
        final r3 = await tryCommit(repo, 'quests/q/ideas/plan.md', '# plan\n');
        expect(blockingKinds(r1), ['layout']);
        expect(said(r1), contains('clarifications'));
        expect(blockingKinds(r2), ['layout']);
        expect(said(r2), contains('run.py'));
        expect(exitOf(r3), 0, reason: said(r3));
      },
    );

    test('AIBBAS-TGD-51: guard_keeps_old: a grandfathered path is committed '
        'again', () async {
      final repo = scratchAi();
      final r4 = await tryCommit(repo, 'quests/q/old_tool.py', 'print(2)\n');
      expect(exitOf(r4), 0, reason: said(r4));
    });
  });

  group("the port's decisions", () {
    test('AIBBAS-TGD-52: --refs-only judges the committed corpus at a '
        'revision on references alone', () async {
      final repo = newRepo('refs_only', {
        'quests/demo/todos.demo.todo.yaml': refLive,
        'quests/demo/todos-archived.demo.todo.yaml': refArchived,
      });
      final clean = await guardRefsOnly(repo);
      expect(clean.exitCode, 0);
      expect(clean.message, 'todo-refs: 4 ids at HEAD   failing: 0');
      append(
        repo,
        'quests/demo/todos.demo.todo.yaml',
        '  - id: lost\n    description: x\n    status: not-started\n'
            '    dependencies:\n      - nowhere\n',
      );
      run(['add', '-A'], repo);
      commitStaged(repo);
      final broken = await guardRefsOnly(repo);
      expect(broken.exitCode, 1);
      expect(broken.findings.single.kind, 'stranded');
      expect(broken.message, contains('(stranded=1)'));
      final before = await guardRefsOnly(repo, rev: 'HEAD~1');
      expect(before.exitCode, 0);
    });

    test('AIBBAS-TGD-53: the rule findings: paths under the scope, the '
        "Python's reference kind kept in the detail", () {
      final v = GuardVerdict(
        blocking: const [
          AiFinding(
            'reference',
            'quests/demo/todos.demo.todo.yaml',
            todoId: 'a',
            field: 'dependencies',
            target: 'b',
            detail: 'stranded: names no todo in this quest',
          ),
          AiFinding('paths-unreadable', null, detail: 'cannot read'),
        ],
        disk: const [
          AiFinding('disk-invalid', 'x/todos.x.todo.yaml', detail: 'bad'),
        ],
        advisory: const ['head', '  scope: 0', '  artefacts: 0', 'tail'],
      );
      final f = commitGuardFindings('_ai', v);
      expect(f.map((x) => x.file), [
        '_ai/quests/demo/todos.demo.todo.yaml',
        null,
      ]);
      expect(f.first.code, 'ai.commit-guard.reference');
      expect(f.first.evidence, 'a dependencies b');
      expect(f.first.message, contains('stranded: '));
      final a = commitGuardAdvisoryFindings(v);
      expect(a.map((x) => x.code), [
        'ai.commit-guard-advisory.disk-invalid',
        'ai.commit-guard-advisory.advisory',
        'ai.commit-guard-advisory.advisory',
      ]);
      expect(a.map((x) => x.message).skip(1), ['scope: 0', 'artefacts: 0']);
    });

    test('AIBBAS-TGD-54: the rules: commit-only, uncached; outside a staged '
        'run nothing; started outside _ai (the Tom root), they judge _ai '
        'itself, the two sharing one verdict', () async {
      const guardRule = AiCommitGuardRule();
      const advisoryRule = AiCommitGuardAdvisoryRule();
      expect(guardRule.id, 'ai.commit-guard');
      expect(advisoryRule.id, 'ai.commit-guard-advisory');
      for (final CheckRule r in [guardRule, advisoryRule]) {
        expect(r.staged, StagedUse.only);
        expect(r.inputs.deterministic, isFalse);
        expect(r.runClass, RuleRunClass.repository);
        expect(r.target.repositoryKinds, {'ai'});
      }
      expect(guardRule.severity.name, 'error');
      expect(advisoryRule.severity.name, 'warning');

      final repo = newRepo('rule', {'quests/demo/todos.demo.todo.yaml': valid});
      RuleContext context({required bool staged}) => RuleContext(
        scope: const RuleScope(RuleRunClass.repository, '_ai'),
        parameters: const {},
        snapshot: ScopeSnapshot(
          tomRoot: p.dirname(repo),
          scopePath: '_ai',
          files: const [],
          staged: staged,
        ),
      );
      expect(await guardRule.check(context(staged: false)), isEmpty);
      expect(await advisoryRule.check(context(staged: false)), isEmpty);
      // The test runs in the package's own repository, outside the
      // sandbox `_ai`: a run started outside `_ai` judges `_ai`'s commit.
      expect(stagedRunDirectory(repo), repo);
      expect(
        stagedRunDirectory(repo, cwd: p.join(repo, 'quests')),
        p.join(repo, 'quests'),
      );
      stage(
        repo,
        'quests/demo/todos.demo.todo.yaml',
        valid.replaceFirst('status: completed', 'status: done'),
      );
      final found = await guardRule.check(context(staged: true));
      expect(found.map((f) => f.code), ['ai.commit-guard.data']);
      expect(found.single.file, '_ai/quests/demo/todos.demo.todo.yaml');
      expect(await advisoryRule.check(context(staged: true)), isEmpty);
    });

    test('AIBBAS-TGD-55: commitRepo: _ai itself, a quest checkout with its '
        'prefix, any other repository none', () async {
      final (ai, q) = questCheckout('commit_repo');
      final self = await commitRepo(ai, cwd: ai);
      expect(self!.prefix, '');
      expect(self.dir, ai);
      Directory(p.join(q, 'sub')).createSync();
      final inside = await commitRepo(ai, cwd: p.join(q, 'sub'));
      expect(inside!.prefix, 'quests/qx/');
      expect(inside.ai, ai);
      expect(
        inside.object('HEAD', 'quests/qx/todos.qx.todo.yaml'),
        'HEAD:todos.qx.todo.yaml',
      );
      expect(await commitRepo(ai, cwd: Directory.current.path), isNull);
    });

    test('AIBBAS-TGD-56: an unreadable staged schema is a refusal, never a '
        'crash', () async {
      final repo = newRepo('bad_schema', {
        'quests/demo/todos.demo.todo.yaml': valid,
      });
      write(repo, todoSchemaRepoPath, '{ not json');
      run(['add', '-A'], repo);
      final v = await guard(repo);
      expect(blockingKinds(v), ['schema-unreadable']);
    });
  });
}
