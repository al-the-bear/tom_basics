/// `dart.format-package` — every Dart file of a switched-on package's source
/// directories is formatted: a mis-formatted file anywhere in them fails,
/// generated `*.b.dart` and files outside the directories are left alone, a
/// project of Dart scripts without a pubspec is checked as well, an
/// unresolved package is reported (its language version is unknown), a
/// directory outside the project (scripts the package runs) is checked, and
/// the rule is opt-in. The real `dart format` runs.
///
/// Test IDs: AIBBAS-DFP-1..7.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_dfp_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// A resolved package without dependencies, every file formatted.
  void package(String dir) {
    write('$dir/pubspec.yaml', 'name: pkg\nenvironment:\n  sdk: ^3.5.0\n');
    write('$dir/.dart_tool/package_config.json', '''
{"configVersion": 2, "packages": [
  {"name": "pkg", "rootUri": "../", "packageUri": "lib/", "languageVersion": "3.5"}
]}
''');
    write('$dir/lib/pkg.dart', 'int answer() => 42;\n');
    write('$dir/test/pkg_test.dart', 'void main() {}\n');
  }

  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = DartFormatPackageRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          'enabled': true,
          ...settings,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: project,
          files: listScopeFiles(root, p.join(root, project)),
        ),
      ),
    );
    return [for (final f in findings) '${f.code} ${f.file ?? ''}'.trim()];
  }

  test('AIBBAS-DFP-1: a formatted package passes; the rule is opt-in '
      '[2026-12-30]', () async {
    package('pkg');
    expect(await run('pkg'), isEmpty);
    write('pkg/lib/bad.dart', 'void bad( ){print(1);}\n');
    expect(await run('pkg', {'enabled': false}), isEmpty);
    expect(const DartFormatPackageRule().parameters.first.defaultValue, false);
    expect(const DartFormatPackageRule().inputs.changedOnly, isFalse);
  });

  test('AIBBAS-DFP-2: a mis-formatted file in any source directory fails, '
      'committed or not [2026-12-30]', () async {
    package('pkg');
    write('pkg/lib/src/bad.dart', 'void bad( ){print(1);}\n');
    write('pkg/test/bad_test.dart', 'void main( ){}\n');
    expect(await run('pkg'), [
      'dart.format-package.unformatted pkg/lib/src/bad.dart',
      'dart.format-package.unformatted pkg/test/bad_test.dart',
    ]);
  });

  test('AIBBAS-DFP-3: generated *.b.dart, a file outside the source '
      'directories and one in .dart_tool are left alone; `exclude` and '
      '`directories` are settings [2026-12-30]', () async {
    package('pkg');
    write('pkg/lib/src/bridges.b.dart', 'void gen( ){}\n');
    write('pkg/doc/snippet.dart', 'void snip( ){}\n');
    write('pkg/.dart_tool/build/x.dart', 'void x( ){}\n');
    expect(await run('pkg'), isEmpty);
    expect(
      await run('pkg', {
        'directories': ['lib', 'doc'],
      }),
      ['dart.format-package.unformatted pkg/doc/snippet.dart'],
    );
    expect(await run('pkg', {'exclude': <String>[]}), [
      'dart.format-package.unformatted pkg/lib/src/bridges.b.dart',
    ]);
  });

  test('AIBBAS-DFP-4: a project of Dart scripts without a pubspec is checked '
      '[2026-12-30]', () async {
    write('harness/tool/fine.dart', "import 'dart:io';\n\nvoid main() {}\n");
    expect(await run('harness'), isEmpty);
    write('harness/tool/bad.dart', 'void main( ){}\n');
    expect(await run('harness'), [
      'dart.format-package.unformatted harness/tool/bad.dart',
    ]);
  });

  test('AIBBAS-DFP-5: an unresolved package is reported, not formatted to '
      'another language version [2026-12-30]', () async {
    package('pkg');
    File(p.join(root, 'pkg/.dart_tool/package_config.json')).deleteSync();
    expect(await run('pkg'), [
      'dart.format-package.not-resolved pkg/pubspec.yaml',
    ]);
  });

  test('AIBBAS-DFP-6: a file that does not parse is the formatter failing, '
      'never a pass [2026-12-30]', () async {
    package('pkg');
    write('pkg/lib/broken.dart', 'void broken( {\n');
    expect(await run('pkg'), ['dart.format-package.failed']);
  });

  test('AIBBAS-DFP-7: a directory outside the project (`../harness/tool`) is '
      'listed from disk and checked; its tool folders and excluded files are '
      'left alone [2026-12-30]', () async {
    package('pkg');
    write('harness/tool/fine.dart', 'void main() {}\n');
    write('harness/tool/bad.dart', 'void main( ){}\n');
    write('harness/tool/gen.b.dart', 'void gen( ){}\n');
    write('harness/tool/.dart_tool/x.dart', 'void x( ){}\n');
    expect(await run('pkg'), isEmpty);
    expect(
      await run('pkg', {
        'directories': ['lib', '../harness/tool'],
      }),
      ['dart.format-package.unformatted harness/tool/bad.dart'],
    );
    expect(const DartFormatPackageRule().inputs.pathParameters, [
      'directories',
    ]);
  });
}
