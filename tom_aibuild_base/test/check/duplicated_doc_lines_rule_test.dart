/// `code.duplicated-doc-lines` on planted faults, run as `buildkit :check`
/// runs it (a project scope, its settings): a doc line added to both sources
/// is refused; one removed from one source leaves a stale baseline line that
/// `--fix` drops; and what counts as a doc line (tom_specs checksplit6).
///
/// Test IDs: AIBBAS-DDL-1..10.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_ddl_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  final shared = 'A shared explanation of how the tree renders a node.';
  final reviewerOnly = 'Only the reviewer says this, at length, about rows.';
  final editorOnly = 'Only the editor says this, at length, about its rows.';

  /// The reviewer project `rev` (its `lib/`) and the editor's `ed/lib`
  /// beside it, with [baseline] as the committed baseline.
  void fixture({
    List<String> rev = const [],
    List<String> ed = const [],
    List<String> baseline = const [],
  }) {
    write(
      'rev/lib/tree.dart',
      [for (final l in rev) '/// $l', 'void a() {}'].join('\n'),
    );
    write(
      'ed/lib/src/tree.dart',
      [for (final l in ed) '  /// $l', 'void b() {}'].join('\n'),
    );
    write('rev/shared_docs.txt', '# header\n\n${baseline.join('\n')}\n');
  }

  RuleContext context(Map<String, Object?> parameters) => RuleContext(
    scope: const RuleScope(RuleRunClass.project, 'rev'),
    parameters: parameters,
    snapshot: ScopeSnapshot(
      tomRoot: root,
      scopePath: 'rev',
      files: listScopeFiles(root, p.join(root, 'rev')),
    ),
  );

  const configured = {
    'files': ['lib', '../ed/lib'],
    'baseline': 'shared_docs.txt',
  };

  Future<List<(String, String?)>> run([
    Map<String, Object?> parameters = configured,
  ]) async => [
    for (final f in await const DuplicatedDocLinesRule().check(
      context(parameters),
    ))
      (f.code, f.evidence),
  ];

  test('AIBBAS-DDL-1: sources at the baseline pass; unconfigured the rule '
      'does nothing [2026-12-31]', () async {
    fixture(
      rev: [shared, reviewerOnly],
      ed: [shared, editorOnly],
      baseline: [shared],
    );
    expect(await run(), isEmpty);
    expect(await run(const {}), isEmpty);
  });

  test('AIBBAS-DDL-2: a doc line added to both sources is refused '
      '[2026-12-31]', () async {
    final added = 'A new explanation written into both trees at once.';
    fixture(rev: [shared, added], ed: [shared, added], baseline: [shared]);
    expect(await run(), [('code.duplicated-doc-lines.new', added)]);
  });

  test('AIBBAS-DDL-3: a line removed from one source leaves a stale baseline '
      'line; --fix drops it, keeping the comments [2026-12-31]', () async {
    fixture(rev: [shared], ed: [editorOnly], baseline: [shared]);
    expect(await run(), [('code.duplicated-doc-lines.stale-baseline', shared)]);
    final fixed = await const DuplicatedDocLinesRule().fix(context(configured));
    expect(fixed.written, ['rev/shared_docs.txt']);
    expect(await run(), isEmpty);
    final text = File(p.join(root, 'rev/shared_docs.txt')).readAsStringSync();
    expect(text, startsWith('# header'));
    expect(text, isNot(contains(shared)));
  });

  test('AIBBAS-DDL-4: --fix never adds a new shared line: that is added by '
      'hand, on purpose [2026-12-31]', () async {
    final added = 'A new explanation written into both trees at once.';
    fixture(rev: [added], ed: [added]);
    final fixed = await const DuplicatedDocLinesRule().fix(context(configured));
    expect(fixed.written, isEmpty);
    expect(await run(), [('code.duplicated-doc-lines.new', added)]);
    File(
      p.join(root, 'rev/shared_docs.txt'),
    ).writeAsStringSync('$added\n', mode: FileMode.append);
    expect(await run(), isEmpty);
  });

  test('AIBBAS-DDL-5: a source holding no doc line is a bad setting, never a '
      'clean comparison of nothing [2026-12-31]', () async {
    fixture(rev: [shared], ed: [shared], baseline: [shared]);
    expect(
      await run({
        'files': ['lib', '../absent/lib'],
        'baseline': 'shared_docs.txt',
      }),
      [('code.duplicated-doc-lines.bad-setting', null)],
    );
  });

  test('AIBBAS-DDL-6: fewer than two files, or no baseline file, is a bad '
      'setting [2026-12-31]', () async {
    fixture(rev: [shared], ed: [shared], baseline: [shared]);
    expect(
      await run({
        'files': ['lib'],
        'baseline': 'shared_docs.txt',
      }),
      [('code.duplicated-doc-lines.bad-setting', null)],
    );
    expect(await run({...configured, 'baseline': 'absent.txt'}), [
      ('code.duplicated-doc-lines.bad-setting', null),
    ]);
  });

  test(
    'AIBBAS-DDL-7: a file is a source as a folder is [2026-12-31]',
    () async {
      fixture(rev: [shared], ed: [shared], baseline: [shared]);
      expect(
        await run({
          'files': ['lib/tree.dart', '../ed/lib/src/tree.dart'],
          'baseline': 'shared_docs.txt',
        }),
        isEmpty,
      );
    },
  );

  group('AIBBAS-DDL-8..10: what counts as a doc line', () {
    test('AIBBAS-DDL-8: the threshold is exclusive: a line of exactly '
        '$docLineMinLength characters is not compared [2026-12-31]', () {
      write(
        't/a.dart',
        '/// ${'x' * docLineMinLength}\n/// ${'y' * (docLineMinLength + 1)}',
      );
      expect(docCommentLines(p.join(root, 't')), {
        'y' * (docLineMinLength + 1),
      });
    });

    test('AIBBAS-DDL-9: ordinary comments, code and non-Dart files are not '
        'doc lines; indentation is not part of the statement [2026-12-31]', () {
      final text = 'w' * (docLineMinLength + 1);
      write('t/a.dart', '// $text\nfinal s = "$text";\n      /// z$text');
      write('t/b.md', '/// q$text');
      expect(docCommentLines(p.join(root, 't')), {'z$text'});
    });

    test('AIBBAS-DDL-10: the baseline ignores blank lines and # comments '
        '[2026-12-31]', () {
      write('b.txt', '# c\n\n${'a' * 60}\n${'b' * 60}\n');
      expect(readDocLineBaseline(File(p.join(root, 'b.txt'))), {
        'a' * 60,
        'b' * 60,
      });
    });
  });
}
