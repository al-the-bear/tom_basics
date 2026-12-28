/// `dart.shipped-imports` — tom_core's check_shipped_imports.py: a Dart file
/// a published package ships whose relative `import`, `export` or `part`
/// resolves outside the package; the script's self-test cases (the damaged
/// file, the anchored, directory and negated `.pubignore` lines), the two
/// historical faults (a gate test importing the repository's `tool/`, a
/// test importing a sibling package's test contract), what ships (tracked,
/// `.pubignore` else `.gitignore`, `publish_to: none`) and the `fnmatch`
/// reading of a pattern.
///
/// Test IDs: AIBBAS-SHI-1..9.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/shipped_imports_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_shi_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  void git(List<String> args) {
    final r = Process.runSync('git', args, workingDirectory: root);
    if (r.exitCode != 0) fail('git ${args.join(' ')}: ${r.stderr}');
  }

  /// A repository holding [files], every one of them tracked.
  void repo(Map<String, String> files) {
    files.forEach(write);
    git(['init', '-q']);
    git(['add', '-A']);
  }

  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = ShippedImportsRule();
    final findings = await rule.check(
      RuleContext(
        scope: RuleScope(RuleRunClass.project, project),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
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

  test('AIBBAS-SHI-1: the script\'s self-test: a shipped file damaged with '
      'an import of the repository\'s tool/ reports exactly that URI; the '
      'clean file reports nothing [2026-12-28]', () {
    write('core/tom_x/lib/src/a.dart', "import 'b.dart';\nclass A {}\n");
    final file = p.join(root, 'core/tom_x/lib/src/a.dart');
    final pkg = p.join(root, 'core/tom_x');
    final clean = File(file).readAsStringSync();
    expect(escapingUris(file, clean, pkg), isEmpty);
    final damaged = "import '../../../tool/package_gate.dart';\n$clean";
    expect(escapingUris(file, damaged, pkg), [
      '../../../tool/package_gate.dart',
    ]);
  });

  test('AIBBAS-SHI-2: the script\'s .pubignore self-test cases: anchored, '
      'directory, a file of a similar name, and the negated line '
      're-including only its own file [2026-12-28]', () {
    expect(
      pubIgnored('test/formatting_test.dart', ['test/formatting_test.dart']),
      isTrue,
    );
    expect(pubIgnored('test/a/b_test.dart', ['test/']), isTrue);
    expect(pubIgnored('lib/test_util.dart', ['test/']), isFalse);
    expect(pubIgnored('pubspec.lock', ['*.lock', '!/pubspec.lock']), isFalse);
    expect(pubIgnored('other.lock', ['*.lock', '!/pubspec.lock']), isTrue);
  });

  test('AIBBAS-SHI-3: gitignore reading of a pattern: unanchored names match '
      'at any depth, a slash anchors, a trailing slash needs a directory, '
      'the last match decides [2026-12-28]', () {
    // A name without a slash matches a file or a directory at any depth.
    expect(pubIgnored('test/gate/x_test.dart', ['x_test.dart']), isTrue);
    expect(pubIgnored('test/gate/x_test.dart', ['gate']), isTrue);
    expect(pubIgnored('lib/gate.dart', ['gate']), isFalse);
    // A leading slash anchors to the package directory.
    expect(pubIgnored('test/gate/x.dart', ['/gate']), isFalse);
    expect(pubIgnored('gate/x.dart', ['/gate']), isTrue);
    // A trailing slash matches a directory, never the file itself.
    expect(pubIgnored('test', ['test/']), isFalse);
    expect(pubIgnored('a/test/b.dart', ['test/']), isTrue);
    // The last matching line decides.
    expect(pubIgnored('test/a.dart', ['test/', '!test/a.dart']), isFalse);
    expect(pubIgnored('test/a.dart', ['!test/a.dart', 'test/']), isTrue);
    expect(pubIgnored('lib/a.dart', []), isFalse);
  });

  test('AIBBAS-SHI-4: a pattern is read as fnmatch reads it: `*` crosses '
      '`/`, `?`, sets, negated sets, ranges, an unclosed `[` [2026-12-28]', () {
    bool m(String pattern, String s) => fnmatchRegExp(pattern).hasMatch(s);
    expect(m('test/*', 'test/a/b.dart'), isTrue);
    expect(m('*_test.dart', 'a/b_test.dart'), isTrue);
    expect(m('a?c', 'abc'), isTrue);
    expect(m('a?c', 'ac'), isFalse);
    expect(m('[ab]x', 'bx'), isTrue);
    expect(m('[!ab]x', 'bx'), isFalse);
    expect(m('[!ab]x', 'cx'), isTrue);
    expect(m('[a-c]x', 'bx'), isTrue);
    expect(m('[a-c]x', 'dx'), isFalse);
    expect(m('[c-a]x', 'bx'), isFalse);
    expect(m('[]a]', ']'), isTrue);
    expect(m('a[b', 'a[b'), isTrue);
    expect(m('a.b', 'aXb'), isFalse);
    expect(m('A.dart', 'a.dart'), isFalse);
    // The script's anchored line through the rule's matcher.
    expect(pubIgnored('test/x/y_test.dart', ['test/*_test.dart']), isTrue);
  });

  test('AIBBAS-SHI-5: the historical fault: a published package\'s gate test '
      'imports the repository\'s tool/; naming it in .pubignore repairs it '
      '[2026-12-28]', () async {
    repo({
      'core/tool/package_gate.dart': 'void gate() {}\n',
      'core/tom_x/pubspec.yaml': 'name: tom_x\n',
      'core/tom_x/lib/tom_x.dart': "export 'src/a.dart';\n",
      'core/tom_x/lib/src/a.dart': "import 'package:path/path.dart';\n",
      'core/tom_x/test/repo_doc_gates_test.dart':
          "import 'package:test/test.dart';\n"
          "import '../../tool/package_gate.dart';\n",
    });
    expect(await run('core/tom_x'), [
      'dart.shipped-imports.outside-package '
          'core/tom_x/test/repo_doc_gates_test.dart:2 '
          '../../tool/package_gate.dart',
    ]);
    write(
      'core/tom_x/.pubignore',
      '# bound to the repository\n'
          'test/repo_doc_gates_test.dart\n',
    );
    expect(await run('core/tom_x'), isEmpty);
  });

  test('AIBBAS-SHI-6: the second historical fault: a test importing a '
      'sibling package\'s test contract; export, part, part of and a URI on '
      'the next line are read; package:, dart: and in-package URIs are not '
      'faults [2026-12-28]', () async {
    repo({
      'core/tom_k/pubspec.yaml': 'name: tom_k\n',
      'core/tom_k/test/contract.dart': 'void contract() {}\n',
      'core/tom_s/pubspec.yaml': 'name: tom_s\nversion: 1.0.0\n',
      'core/tom_s/lib/src/a.dart':
          "import 'dart:io';\n"
          "import 'package:tom_k/tom_k.dart';\n"
          "import 'b.dart';\n"
          "export '../../lib/src/b.dart';\n"
          "part 'a.part.dart';\n",
      'core/tom_s/lib/src/a.part.dart': "part of 'a.dart';\n",
      'core/tom_s/lib/src/b.dart': "export\n  '../../../tom_k/lib/k.dart';\n",
      'core/tom_s/test/scheduling_db_test.dart':
          "import '../../tom_k/test/contract.dart';\n"
          "part of '../../other/lib.dart';\n",
    });
    expect(await run('core/tom_s'), [
      'dart.shipped-imports.outside-package core/tom_s/lib/src/b.dart:2 '
          '../../../tom_k/lib/k.dart',
      'dart.shipped-imports.outside-package '
          'core/tom_s/test/scheduling_db_test.dart:1 '
          '../../tom_k/test/contract.dart',
      'dart.shipped-imports.outside-package '
          'core/tom_s/test/scheduling_db_test.dart:2 ../../other/lib.dart',
    ]);
  });

  test('AIBBAS-SHI-7: what ships: publish_to none ships nothing, an untracked '
      'file is not shipped, .pubignore replaces .gitignore, .gitignore '
      'applies without one [2026-12-28]', () async {
    repo({
      'pkg/pubspec.yaml': "name: pkg\npublish_to: 'none'\n",
      'pkg/test/a_test.dart': "import '../../tool/x.dart';\n",
    });
    expect(await run('pkg'), isEmpty);
    write('pkg/pubspec.yaml', 'name: pkg\n');
    expect(await run('pkg'), hasLength(1));
    write('pkg/test/b_test.dart', "import '../../tool/y.dart';\n");
    expect(await run('pkg'), hasLength(1), reason: 'b_test is untracked');
    write('pkg/.gitignore', 'test/\n');
    expect(await run('pkg'), isEmpty);
    write('pkg/.pubignore', 'build/\n');
    expect(
      await run('pkg'),
      hasLength(1),
      reason: 'pub reads .pubignore alone, never both',
    );
  });

  test(
    'AIBBAS-SHI-8: a symbolic link is resolved as the file system has it '
    'and the exclude parameter leaves a file unchecked [2026-12-28]',
    () async {
      repo({
        'pkg/pubspec.yaml': 'name: pkg\n',
        'pkg/lib/a.dart': "import 'shared/s.dart';\n",
        'outside/s.dart': 'void s() {}\n',
      });
      Link(p.join(root, 'pkg/lib/shared')).createSync(p.join(root, 'outside'));
      expect(await run('pkg'), [
        'dart.shipped-imports.outside-package pkg/lib/a.dart:1 shared/s.dart',
      ]);
      expect(
        await run('pkg', {
          'exclude': ['lib/a.dart'],
        }),
        isEmpty,
      );
      expect(publishesNowhere('name: x\npublish_to: none\n'), isTrue);
      expect(publishesNowhere('name: x\npublish_to: "none"  \n'), isTrue);
      expect(publishesNowhere('name: x\n# publish_to: none\n'), isFalse);
      expect(publishesNowhere('name: x\npublish_to: https://x\n'), isFalse);
    },
  );

  test('AIBBAS-SHI-9: a package in no git repository cannot be judged; a '
      'folder without a pubspec is no package [2026-12-28]', () async {
    write('pkg/pubspec.yaml', 'name: pkg\n');
    write('pkg/lib/a.dart', "import '../../x.dart';\n");
    await expectLater(run('pkg'), throwsA(isA<RuleCannotRun>()));
    write('nopkg/lib/a.dart', "import '../../x.dart';\n");
    expect(await run('nopkg'), isEmpty);
  });

  test('AIBBAS-SHI-10: the directives are read from the parsed unit: an '
      'import quoted in a string (a test writing a fixture package, '
      'tom_d4rt_generator\'s gen070) is none; the configurations of a '
      'conditional import are read [2026-12-28]', () {
    const quoted = '''
void main() {
  const fixture = \'\'\'
import '../../../dep/lib/dep.dart';
\'\'\';
  print(fixture);
}
''';
    expect(directiveUris(quoted), isEmpty);
    const conditional = '''
import 'a.dart' if (dart.library.io) '../../outside.dart';
export 'b.dart';
part 'c.dart';
''';
    expect(directiveUris(conditional), [
      ('a.dart', 1),
      ('../../outside.dart', 1),
      ('b.dart', 2),
      ('c.dart', 3),
    ]);
  });
}
