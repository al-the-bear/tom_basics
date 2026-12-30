/// `dart.shipped-paths` — every relative path literal in a shipped script of
/// a published package resolves inside the package: what counts as an
/// escaping literal (both resolution bases, comments, directives, the
/// not-a-path marker, climbing literals only), which files are scanned (the
/// shipped directories, what pub leaves out, `exclude`), and the rule around
/// it (opt-in, unpublished packages, the finding).
///
/// Test IDs: AIBBAS-SPA-1..17.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_spa_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  List<String> found([String package = '']) => [
    for (final e in findEscapingPathLiterals(p.join(root, package))) '$e',
  ];

  test('AIBBAS-SPA-1: a literal reaching outside the package is reported '
      'with its file, line and text [2026-12-30]', () {
    write('example/a.dart', "var f = File('../../elsewhere/thing.yaml');");
    expect(found(), ['example/a.dart:1  ../../elsewhere/thing.yaml']);
  });

  test('AIBBAS-SPA-2: a literal resolving inside the package from the '
      "script's folder passes [2026-12-30]", () {
    write('documents/x.yaml', 'a: 1');
    write('example/a.dart', "var f = File('../documents/x.yaml');");
    expect(found(), isEmpty);
  });

  test('AIBBAS-SPA-3: a literal resolving inside the package from the '
      'package root passes [2026-12-30]', () {
    // From the root, `../<package folder>/...` climbs out and back in; from
    // the script's folder the same literal names nothing.
    final self = p.basename(root);
    write('documents/x.yaml', 'a: 1');
    write('bin/a.dart', "var f = File('../$self/documents/x.yaml');");
    expect(found(), isEmpty);
    write('bin/b.dart', "var f = File('../$self/documents/absent.yaml');");
    expect(found(), hasLength(1));
  });

  test('AIBBAS-SPA-4: a path that exists nowhere is reported even when it '
      'does not climb out [2026-12-30]', () {
    write('example/a.dart', "var f = File('../documents/absent.yaml');");
    expect(found(), hasLength(1));
  });

  test(
    'AIBBAS-SPA-5: comments and directives are not scanned [2026-12-30]',
    () {
      write('example/a.dart', '''
// see ../../tom_som_conformance/samples/x.yaml
/// and ../meta/...
import '../../other/lib.dart';
export '../../other/lib.dart';
''');
      expect(found(), isEmpty);
    },
  );

  test('AIBBAS-SPA-6: a line marked as no path is not scanned, an unmarked '
      'one is [2026-12-30]', () {
    write('test/a.dart', '''
var target = '../RGN'; $notAPathMarker
var f = File('../../elsewhere/thing.yaml');
''');
    expect(found(), ['test/a.dart:2  ../../elsewhere/thing.yaml']);
  });

  test('AIBBAS-SPA-7: a literal that never climbs is not scanned '
      '[2026-12-30]', () {
    write('example/a.dart', "var f = File('documents/absent.yaml');");
    expect(found(), isEmpty);
  });

  test('AIBBAS-SPA-8: only the shipped script directories are scanned, each '
      'of them [2026-12-30]', () {
    write('lib/a.dart', "var f = File('../../elsewhere/thing.yaml');");
    expect(found(), isEmpty);
    for (final d in defaultShippedScriptDirs) {
      write('$d/a.dart', "var f = File('../../elsewhere/thing.yaml');");
    }
    expect(found(), hasLength(defaultShippedScriptDirs.length));
  });

  test(
    'AIBBAS-SPA-9: a .pubignore-d directory is out of scope [2026-12-30]',
    () {
      write('tool/a.dart', "var f = File('../../elsewhere/thing.yaml');");
      expect(found(), hasLength(1));
      write('.pubignore', '# a comment\ntool/\n');
      expect(found(), isEmpty);
    },
  );

  test('AIBBAS-SPA-10: a .pubignore-d file is out of scope, its siblings are '
      'not [2026-12-30]', () {
    write('test/bound_test.dart', "var f = File('../../elsewhere/x.yaml');");
    write('test/own_test.dart', "var f = File('../../elsewhere/y.yaml');");
    write('.pubignore', '# workspace-bound\ntest/bound_test.dart\n');
    expect(found(), ['test/own_test.dart:1  ../../elsewhere/y.yaml']);
  });

  test('AIBBAS-SPA-11: .pubignore patterns are read as pub reads them: a glob '
      'and a re-inclusion [2026-12-30]', () {
    write('test/a_test.dart', "var f = File('../../elsewhere/x.yaml');");
    write('test/keep.dart', "var f = File('../../elsewhere/y.yaml');");
    write('.pubignore', 'test/*.dart\n!test/keep.dart\n');
    expect(found(), ['test/keep.dart:1  ../../elsewhere/y.yaml']);
  });

  test('AIBBAS-SPA-12: without a .pubignore the .gitignore decides; a '
      '.pubignore replaces it [2026-12-30]', () {
    write('tool/a.dart', "var f = File('../../elsewhere/x.yaml');");
    write('.gitignore', 'tool/\n');
    expect(found(), isEmpty);
    write('.pubignore', 'build/\n');
    expect(found(), hasLength(1));
  });

  test('AIBBAS-SPA-13: double-quoted literals are scanned; files in '
      '.dart_tool are not [2026-12-30]', () {
    write('example/a.dart', 'var f = File("../../elsewhere/thing.yaml");');
    write('test/.dart_tool/x.dart', "var f = File('../../elsewhere/z');");
    expect(found(), hasLength(1));
  });

  test('AIBBAS-SPA-14: a missing package yields no findings [2026-12-30]', () {
    expect(found('absent'), isEmpty);
  });

  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = ShippedPathsRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(
          RuleRunClass.project,
          project,
          natures: const ['dart_package'],
        ),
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
    return [
      for (final f in findings) '${f.code} ${f.file}:${f.line} ${f.evidence}',
    ];
  }

  test('AIBBAS-SPA-15: the rule reports each literal at its file and line; it '
      'is opt-in [2026-12-30]', () async {
    write('pkg/pubspec.yaml', 'name: pkg\n');
    write('pkg/example/a.dart', "var f = File('../../other/x.yaml');");
    expect(await run('pkg'), [
      'dart.shipped-paths.outside-package pkg/example/a.dart:1 '
          '../../other/x.yaml',
    ]);
    expect(await run('pkg', {'enabled': false}), isEmpty);
    expect(const ShippedPathsRule().parameters.first.defaultValue, isFalse);
  });

  test('AIBBAS-SPA-16: a package that is not published is not checked '
      '[2026-12-30]', () async {
    write('pkg/pubspec.yaml', 'name: pkg\npublish_to: none\n');
    write('pkg/example/a.dart', "var f = File('../../other/x.yaml');");
    expect(await run('pkg'), isEmpty);
  });

  test(
    'AIBBAS-SPA-17: `directories` and `exclude` are settings [2026-12-30]',
    () async {
      write('pkg/pubspec.yaml', 'name: pkg\n');
      write('pkg/example/a.dart', "var f = File('../../other/x.yaml');");
      write('pkg/tool/b.dart', "var f = File('../../other/y.yaml');");
      expect(
        await run('pkg', {
          'directories': ['tool'],
        }),
        [
          'dart.shipped-paths.outside-package pkg/tool/b.dart:1 ../../other/y.yaml',
        ],
      );
      expect(
        await run('pkg', {
          'exclude': ['example/'],
        }),
        [
          'dart.shipped-paths.outside-package pkg/tool/b.dart:1 ../../other/y.yaml',
        ],
      );
    },
  );
}
