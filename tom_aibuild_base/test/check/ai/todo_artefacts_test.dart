/// Pass 6, ARTEFACTS (`ai.artefacts`): ported from
/// `_ai/schemas/test_todo_artefacts.py`.
///
/// The corpus case (AIBBAS-TAR-13) reads the live tree and is skipped where
/// there is none; the report case (`the_report_carries_the_ground`) runs
/// the Python reporting entry point and has no Dart counterpart: here the
/// rule carries no ground line, [artefactsGround] does (AIBBAS-TAR-17).
///
/// Test IDs: AIBBAS-TAR-1..19.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/ai_support.dart';
import 'package:tom_aibuild_base/src/check/rules/ai/todo_artefacts.dart';

/// A one-file corpus of `(id, status, scope.files)`.
Map<String, Object?> corpus(
  List<(String, String, List<Object?>)> todos, {
  String name = 'todos.zom.todo.yaml',
}) => {
  'fake/$name': {
    'quest': 'zom',
    'todos': [
      for (final (id, status, files) in todos)
        {
          'id': id,
          'status': status,
          'scope': {'files': files},
        },
    ],
  },
};

String? _liveTomRoot() {
  var dir = Directory.current.absolute.path;
  while (true) {
    if (File(p.join(dir, '.tom', 'tom_root.yaml')).existsSync()) return dir;
    final up = p.dirname(dir);
    if (up == dir) return null;
    dir = up;
  }
}

final _ground = RegExp(
  r'^resolved against (.+) at ([0-9a-f]{7,}) of (\d{4}-\d{2}-\d{2})$',
);

String _git(String root, List<String> args) {
  final r = Process.runSync(
    'git',
    ['-C', root, ...args],
    environment: {
      'GIT_AUTHOR_NAME': 't',
      'GIT_COMMITTER_NAME': 't',
      'GIT_AUTHOR_EMAIL': 't@example.invalid',
      'GIT_COMMITTER_EMAIL': 't@example.invalid',
      'GIT_CONFIG_GLOBAL': '/dev/null',
      'GIT_CONFIG_NOSYSTEM': '1',
    },
  );
  if (r.exitCode != 0) throw StateError('git $args: ${r.stderr}');
  return '${r.stdout}'.trim();
}

void main() {
  late Directory tmp;
  late String ws;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_tar_');
    ws = p.join(tmp.path, 'ws');
    Directory(
      p.join(ws, 'pkg', 'test', 'stdlib', 'collection'),
    ).createSync(recursive: true);
    Directory(p.join(ws, 'docs', 'notes')).createSync(recursive: true);
    File(p.join(ws, 'pkg', 'pubspec.yaml')).writeAsStringSync('name: pkg\n');
    File(
      p.join(ws, 'pkg', 'test', 'scb17_map_set_inherited_surface_test.dart'),
    ).writeAsStringSync('// the port, at the flat path\n');
  });
  tearDown(() {
    tmp.deleteSync(recursive: true);
    forgetCorpusCaches();
  });

  test('AIBBAS-TAR-1: the scc52 incident is caught as artefact-elsewhere, '
      'naming the file (the_scc52_incident_is_caught) [2026-12-25]', () {
    final f = checkArtefacts(
      corpus([
        (
          'scc52',
          'in-progress',
          ['pkg/test/stdlib/collection/map_set_inherited_surface_test.dart'],
        ),
      ]),
      [ws],
    );
    expect(f, hasLength(1));
    expect(f.single.kind, 'artefact-elsewhere');
    expect(f.single.detail, contains('scb17_map_set_inherited_surface_test'));
    expect(f.single.path, 'fake/todos.zom.todo.yaml');
    expect(f.single.todoId, 'scc52');
    expect(f.single.field, 'scope.files');
  });

  test('AIBBAS-TAR-2: the proposed "all scope.files exist" check would have '
      'missed it (the_proposed_check_would_have_missed_it) [2026-12-25]', () {
    expect(
      File(
        p.join(
          ws,
          'pkg/test/stdlib/collection/map_set_inherited_surface_test.dart',
        ),
      ).existsSync(),
      isFalse,
    );
  });

  test('AIBBAS-TAR-3: a file that is there reports nothing '
      '(present_file_is_silent) [2026-12-25]', () {
    expect(
      checkArtefacts(
        corpus([
          (
            'a',
            'not-started',
            ['pkg/test/scb17_map_set_inherited_surface_test.dart'],
          ),
        ]),
        [ws],
      ),
      isEmpty,
    );
  });

  test('AIBBAS-TAR-4: a missing file with nothing like it is '
      'artefact-absent (missing_file_is_absent) [2026-12-25]', () {
    final f = checkArtefacts(
      corpus([
        ('a', 'not-started', ['pkg/test/brand_new_thing_test.dart']),
      ]),
      [ws],
    );
    expect([for (final x in f) x.kind], ['artefact-absent']);
  });

  test('AIBBAS-TAR-5: a path with no existing ancestor is '
      'artefact-unresolved (no_ancestor_is_unresolved) [2026-12-25]', () {
    final f = checkArtefacts(
      corpus([
        ('a', 'not-started', ['nowhere/at/all/thing.dart']),
      ]),
      [ws],
    );
    expect([for (final x in f) x.kind], ['artefact-unresolved']);
  });

  test('AIBBAS-TAR-6: a workspace file of no package is still resolved '
      '(a_pathless_package_is_still_resolved) [2026-12-25]', () {
    final f = checkArtefacts(
      corpus([
        ('a', 'not-started', ['docs/notes/new_note.md']),
      ]),
      [ws],
    );
    expect([for (final x in f) x.kind], ['artefact-absent']);
  });

  test('AIBBAS-TAR-7: archived, deleted and suggested todo files are '
      'skipped (terminal_files_are_skipped) [2026-12-25]', () {
    final todos = [
      ('a', 'not-started', <Object?>['nowhere/x.dart']),
    ];
    expect(checkArtefacts(corpus(todos), [ws]), hasLength(1));
    for (final name in [
      'todos-deleted.zom.todo.yaml',
      'todos-archived.zom.todo.yaml',
      'todos-suggested.zom.todo.yaml',
    ]) {
      expect(checkArtefacts(corpus(todos, name: name), [ws]), isEmpty);
    }
  });

  test('AIBBAS-TAR-8: completed and cancelled todos are silent '
      '(closed_todos_are_silent) [2026-12-25]', () {
    expect(
      checkArtefacts(
        corpus([
          ('done', 'completed', ['nowhere/x.dart']),
          ('gone', 'cancelled', ['nowhere/y.dart']),
        ]),
        [ws],
      ),
      isEmpty,
    );
  });

  test('AIBBAS-TAR-9: a bare directory is not this pass\'s business '
      '(bare_directories_are_not_this_passs_business) [2026-12-25]', () {
    expect(
      checkArtefacts(
        corpus([
          ('a', 'not-started', ['pkg/test/']),
        ]),
        [ws],
      ),
      isEmpty,
    );
  });

  test('AIBBAS-TAR-10: a short stem does not match everything '
      '(a_short_stem_does_not_match_everything) [2026-12-25]', () {
    File(p.join(ws, 'pkg/test/big_map_test.dart')).writeAsStringSync('//\n');
    final f = checkArtefacts(
      corpus([
        ('a', 'not-started', ['pkg/test/map.dart']),
      ]),
      [ws],
    );
    expect([for (final x in f) x.kind], ['artefact-absent']);
  });

  test('AIBBAS-TAR-11: the pass is advisory: its rule\'s severity is a '
      'warning (nothing_blocks) [2026-12-25]', () {
    final f = checkArtefacts(
      corpus([
        ('a', 'not-started', ['nowhere/x.dart']),
      ]),
      [ws],
    );
    expect(f, isNotEmpty);
    expect(const AiArtefactsRule().severity.name, 'warning');
  });

  test('AIBBAS-TAR-12: no code roots is silent, not wrong '
      '(no_roots_is_silent_not_wrong) [2026-12-25]', () {
    expect(
      checkArtefacts(
        corpus([
          ('a', 'not-started', ['x.dart']),
        ]),
        const [],
      ),
      isEmpty,
    );
  });

  final live = _liveTomRoot();
  test(
    'AIBBAS-TAR-13: on the real corpus every finding is well formed '
    '(the_corpus_is_read) [2026-12-25]',
    () {
      final c = corpusOnDisk(live!);
      expect(c.data.length, greaterThanOrEqualTo(10));
      final roots = [
        for (final r in codeRootsOnDisk(live))
          r.isEmpty ? live : p.join(live, r),
      ];
      expect(roots, isNotEmpty);
      for (final f in checkArtefacts(c.data, roots)) {
        expect({
          'artefact-elsewhere',
          'artefact-unresolved',
          'artefact-absent',
        }, contains(f.kind));
        expect(f.todoId, isNotEmpty);
        expect(f.target, isNotEmpty);
      }
    },
    skip: live == null ? 'no Tom root above the package' : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );

  test('AIBBAS-TAR-14: a checkout a commit behind gives a different '
      'revision for the same corpus (a_behind_checkout_gives_a_different_'
      'revision_for_the_same_corpus) [2026-12-25]', () {
    final current = p.join(tmp.path, 'current');
    final behind = p.join(tmp.path, 'behind');
    Directory(p.join(current, 'pkg')).createSync(recursive: true);
    _git(current, ['init', '-q']);
    File(
      p.join(current, 'pkg', 'pubspec.yaml'),
    ).writeAsStringSync('name: pkg\n');
    _git(current, ['add', '-A']);
    _git(current, ['commit', '-q', '-m', 'first']);
    final first = _git(current, ['rev-parse', '--short', 'HEAD']);
    File(
      p.join(current, 'pkg', 'arrived.dart'),
    ).writeAsStringSync('// arrived with the second commit\n');
    _git(current, ['add', '-A']);
    _git(current, ['commit', '-q', '-m', 'second']);
    final second = _git(current, ['rev-parse', '--short', 'HEAD']);
    _git(tmp.path, ['clone', '-q', current, behind]);
    _git(behind, ['checkout', '-q', first]);

    final todo = corpus([
      ('a', 'in-progress', ['pkg/arrived.dart']),
    ]);
    expect(checkArtefacts(todo, [current]), isEmpty);
    expect(checkArtefacts(todo, [behind]), hasLength(1));
    final here = _ground.firstMatch(artefactsGround([current]).single)!;
    final there = _ground.firstMatch(artefactsGround([behind]).single)!;
    expect(here.group(1), current);
    expect(here.group(2), second);
    expect(there.group(1), behind);
    expect(there.group(2), first);
    expect(first, isNot(second));
  });

  test('AIBBAS-TAR-15: a folder inside a checkout does not borrow its '
      'revision (a_directory_inside_a_checkout_does_not_borrow_its_'
      'revision) [2026-12-25]', () {
    final outer = p.join(tmp.path, 'outer');
    final inner = p.join(outer, 'inner');
    Directory(inner).createSync(recursive: true);
    _git(outer, ['init', '-q']);
    File(p.join(outer, 'f.txt')).writeAsStringSync('x\n');
    _git(outer, ['add', '-A']);
    _git(outer, ['commit', '-q', '-m', 'one']);
    expect(artefactsGround([inner]), [
      'resolved against $inner, which is not a git checkout of its own',
    ]);
  });

  test('AIBBAS-TAR-16: no roots says nothing was checked '
      '(no_roots_says_nothing_was_checked) [2026-12-25]', () {
    final line = artefactsGround(const []).single;
    expect(line, contains('no code workspace was found'));
    expect(line, contains('no path was checked'));
  });

  test('AIBBAS-TAR-17: the ground names every root, sorted, once per root '
      '[2026-12-25]', () {
    final b = p.join(tmp.path, 'b'), a = p.join(tmp.path, 'a');
    Directory(a).createSync();
    Directory(b).createSync();
    expect(artefactsGround([b, a]), [
      'resolved against $a, which is not a git checkout of its own',
      'resolved against $b, which is not a git checkout of its own',
    ]);
  });

  test('AIBBAS-TAR-18: findings are ordered elsewhere, unresolved, absent, '
      'then by todo id and path [2026-12-25]', () {
    final f = checkArtefacts(
      corpus([
        ('z', 'not-started', ['pkg/test/brand_new_thing_test.dart']),
        ('b', 'not-started', ['nowhere/x.dart']),
        ('a', 'not-started', ['nowhere/y.dart']),
        (
          'c',
          'in-progress',
          ['pkg/test/stdlib/collection/map_set_inherited_surface_test.dart'],
        ),
      ]),
      [ws],
    );
    expect(
      [for (final x in f) '${x.kind} ${x.todoId}'],
      [
        'artefact-elsewhere c',
        'artefact-unresolved a',
        'artefact-unresolved b',
        'artefact-absent z',
      ],
    );
  });

  test('AIBBAS-TAR-19: a scope.files string is read as Python iterates it '
      '(its characters) and a non-string entry is skipped [2026-12-25]', () {
    final f = checkArtefacts(
      corpus([
        ('a', 'not-started', [42, 'nowhere/x.dart']),
      ]),
      [ws],
    );
    expect(f, hasLength(1));
    final chars = checkArtefacts(
      {
        'fake/todos.zom.todo.yaml': {
          'todos': [
            {
              'id': 's',
              'status': 'not-started',
              'scope': {'files': 'qz'},
            },
          ],
        },
      },
      [ws],
    );
    expect([for (final x in chars) x.target], ['q', 'z']);
  });
}
