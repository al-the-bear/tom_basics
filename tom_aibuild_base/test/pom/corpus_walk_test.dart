/// The POM's corpus walk below the Tom root: the build and tool folders,
/// test fixture folders and linked worktrees left out, a session folder
/// kept — main's tom_aibuild_base 0.52.1 walk (AIBBAS-TRF-43), now the one
/// definition in `lib/src/pom/corpus_walk.dart`.
///
/// Test IDs: AIBBAS-PCW-1..4.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/pom.dart';

/// The Tom root above the working directory (`.tom/tom_root.yaml`).
String? _tomRootAbove() {
  var dir = Directory.current.absolute;
  while (true) {
    if (File(p.join(dir.path, '.tom', 'tom_root.yaml')).existsSync()) {
      return dir.path;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) return null;
    dir = parent;
  }
}

void main() {
  late String root;

  void write(String rel, String text) =>
      File(p.joinAll([root, ...rel.split('/')]))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(text);

  setUp(() {
    root = Directory.systemTemp
        .createTempSync('pom_pcw_')
        .resolveSymbolicLinksSync();
  });
  tearDown(() => Directory(root).deleteSync(recursive: true));

  /// AIBBAS-TRF-43's tree.
  void trf43Tree() {
    const live =
        'todos:\n  - id: base-item\n    title: Base\n    status: not-started\n';
    write('_ai/quests/demo/todos.demo.todo.yaml', live);
    write(
      '_ai/quests/demo/history/h/sessions/default@default/session-todos.todo.yaml',
      'todos: []\n',
    );
    write(
      'code/repo@branch/.git',
      'gitdir: $root/code/repo/.git/worktrees/repo@branch\n',
    );
    write('code/repo@branch/pkg/fixtures/todo/deleted.todo.yaml', live);
    write('code/repo@branch/notes.todo.yaml', live);
    write('code/repo/pkg/test/c.todo.yaml', live);
    write('code/repo/pkg/fixtures/b.todo.yaml', live);
    write('code/other@thing/kept.todo.yaml', 'todos: []\n');
    write('code/repo/node_modules/x/y.todo.yaml', live);
    write('ztmp/scratch.todo.yaml', live);
  }

  const trf43Files = [
    '_ai/quests/demo/history/h/sessions/default@default/session-todos.todo.yaml',
    '_ai/quests/demo/todos.demo.todo.yaml',
    'code/other@thing/kept.todo.yaml',
  ];

  test('AIBBAS-PCW-1: the POM walks the Tom root leaving out fixtures, test '
      'folders, linked worktrees and the skipped folders; a session folder '
      'and an @ folder that is no worktree stay (AIBBAS-TRF-43\'s tree)', () {
    trf43Tree();
    final pom = Pom(aiFolder: p.join(root, '_ai'), root: root);
    expect(pom.corpusFiles(), trf43Files);
    expect(findCorpusFiles(root), trf43Files, reason: 'the one definition');
  });

  test('AIBBAS-PCW-2: readCorpus reads the walked files, each quest file '
      'with its quest', () {
    trf43Tree();
    final corpus = Pom(aiFolder: p.join(root, '_ai'), root: root).readCorpus();
    expect(corpus.files, hasLength(3));
    expect(corpus.problems, isEmpty);
    expect(corpus.find('demo', 'base-item'), isNotNull);
  });

  test('AIBBAS-PCW-3: without a root the walk starts at the folder holding '
      '_ai, and a linked folder is not entered twice', () {
    trf43Tree();
    Link(p.join(root, 'mount_ai')).createSync(p.join(root, '_ai'));
    final pom = Pom(aiFolder: p.join(root, 'mount_ai'));
    expect(pom.corpusRoot, root);
    expect(pom.corpusFiles(), trf43Files);
  });

  final liveRoot = _tomRootAbove();
  test('AIBBAS-PCW-4: the live corpus through the POM holds no file below a '
      'fixture or test folder or in a linked worktree', () {
    final pom = Pom(aiFolder: p.join(liveRoot!, '_ai'), root: liveRoot);
    final files = pom.corpusFiles();
    expect(files.length, greaterThanOrEqualTo(10));
    final leaked = [
      for (final f in files)
        if (f.split('/').any(corpusFixtureFolders.contains) ||
            f.split('/').any((s) => s.endsWith('@api_migration')))
          f,
    ];
    expect(leaked, isEmpty, reason: leaked.take(5).join('\n'));
    expect(pom.readCorpus().files, hasLength(files.length));
  }, skip: liveRoot == null ? 'no Tom root above the package' : false);
}
