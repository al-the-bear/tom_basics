// PackageTreeWriter (lib/src/package_tree_writer.dart):
//
// - TW-1 the same tree written twice changes nothing the second time: every
//   file unchanged, no modification time moved, the ledger as it was;
// - TW-2 a changed file is rewritten, the others left alone;
// - TW-3 a file the previous run wrote and this one does not is deleted, with
//   the folders it leaves empty;
// - TW-4 hand-written files beside the output — in its own folders too — are
//   never deleted or rewritten;
// - TW-5 the order is stable: statuses and ledger sorted;
// - TW-6 a path outside the output root, or the ledger's, is refused.
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_om_generator_base/tom_om_generator_base.dart';

void main() {
  late Directory out;
  late PackageTreeWriter writer;
  setUp(() {
    out = Directory.systemTemp.createTempSync('tree_writer_');
    writer = PackageTreeWriter(out.path);
  });
  tearDown(() => out.deleteSync(recursive: true));

  File file(String rel) => File(p.joinAll([out.path, ...rel.split('/')]));

  const tree = {
    'pubspec.yaml': 'name: g\nversion: 0.1.0\n',
    'lib/g.dart': 'library;\n',
    'lib/src/model.dart': 'class A {}\n',
    'meta/model.json': '{}\n',
  };

  test('TW-1 the same tree written twice: no change the second time', () async {
    final first = writer.write(tree);
    expect(
      first.withStatus(TreeFileStatus.created),
      tree.keys.toList()..sort(),
    );

    final stamps = {
      for (final rel in [...tree.keys, PackageTreeWriter.defaultLedgerFileName])
        rel: file(rel).lastModifiedSync(),
    };
    // Coarse file systems keep whole seconds: a rewrite would show.
    await Future<void>.delayed(const Duration(milliseconds: 1100));

    final second = PackageTreeWriter(out.path).write(tree);
    expect(second.isUnchanged, isTrue, reason: '${second.files}');
    expect(second.files.length, tree.length);
    for (final e in stamps.entries) {
      expect(file(e.key).lastModifiedSync(), e.value, reason: e.key);
    }
  });

  test('TW-2 a changed file is rewritten, the others left alone', () {
    writer.write(tree);
    final result = writer.write({
      ...tree,
      'lib/src/model.dart': 'class B {}\n',
    });
    expect(result.withStatus(TreeFileStatus.changed), ['lib/src/model.dart']);
    expect(result.withStatus(TreeFileStatus.unchanged).length, 3);
    expect(file('lib/src/model.dart').readAsStringSync(), 'class B {}\n');
  });

  test(
    'TW-3 a file the previous run wrote and this one does not is deleted',
    () {
      writer.write(tree);
      final result = writer.write(
        Map.of(tree)
          ..remove('meta/model.json')
          ..remove('lib/src/model.dart'),
      );
      expect(result.withStatus(TreeFileStatus.deleted), [
        'lib/src/model.dart',
        'meta/model.json',
      ]);
      expect(file('meta/model.json').existsSync(), isFalse);
      expect(Directory(p.join(out.path, 'meta')).existsSync(), isFalse);
      expect(Directory(p.join(out.path, 'lib', 'src')).existsSync(), isFalse);
      expect(file('lib/g.dart').existsSync(), isTrue);
    },
  );

  test('TW-4 hand-written files are never deleted or rewritten', () {
    file('test/hand_test.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('// by hand\n');
    file('lib/src/hand.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync('// by hand\n');
    file('README.md').writeAsStringSync('# Kept by hand\n');

    writer.write(tree);
    final result = writer.write({'pubspec.yaml': tree['pubspec.yaml']!});

    expect(result.files.keys, isNot(contains('lib/src/hand.dart')));
    for (final rel in [
      'test/hand_test.dart',
      'lib/src/hand.dart',
      'README.md',
    ]) {
      expect(file(rel).existsSync(), isTrue, reason: rel);
    }
    expect(file('lib/src/hand.dart').readAsStringSync(), '// by hand\n');
    // The generated files of lib/src went; the folder stays for the hand-written one.
    expect(file('lib/src/model.dart').existsSync(), isFalse);
  });

  test('TW-5 statuses and ledger are in sorted order', () {
    final result = writer.write({
      'z.txt': 'z\n',
      'a/b.txt': 'b\n',
      'm.txt': 'm\n',
    });
    expect(result.files.keys.toList(), ['a/b.txt', 'm.txt', 'z.txt']);
    final ledger = file(PackageTreeWriter.defaultLedgerFileName)
        .readAsLinesSync()
        .where((l) => !l.startsWith('#'))
        .toList();
    expect(ledger, ['a/b.txt', 'm.txt', 'z.txt']);
  });

  test('TW-6 a path outside the output root, or the ledger, is refused', () {
    for (final bad in ['../x.txt', '/abs.txt', 'a/../../x.txt', '.']) {
      expect(() => writer.write({bad: ''}), throwsArgumentError, reason: bad);
    }
    expect(
      () => writer.write({PackageTreeWriter.defaultLedgerFileName: ''}),
      throwsArgumentError,
    );
    expect(out.listSync(), isEmpty, reason: 'a refused run writes nothing');
  });

  test('TW-7 a writer with its own ledger name keeps its own ledger', () {
    PackageTreeWriter(
      out.path,
      ledgerFileName: '.mine',
    ).write({'a.txt': 'a\n'});
    expect(file('.mine').existsSync(), isTrue);
    expect(file(PackageTreeWriter.defaultLedgerFileName).existsSync(), isFalse);
  });
}
