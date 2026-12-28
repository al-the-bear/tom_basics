/// `dart.downstream` — tom_core's check_downstream_consumers.py: the
/// configured consumers of a workspace (a package, or a folder of packages)
/// are resolved, analyzed with their own options, and have their generated
/// reflection files analyzed by name for errors; a consumer that is not
/// there, one that does not resolve, and one whose code no longer compiles
/// against the framework are findings at stable files, so a path-based
/// exception can name them.
///
/// Test IDs: AIBBAS-DWN-1..7.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/downstream_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_dwn_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// A framework package `ws/fw` and a consumer `ws/apps/<name>` depending
  /// on it by path, its generated reflection file excluded by its options
  /// as the consumers' are.
  void consumer(String name, {String code = 'void f() => login("x");'}) {
    write('ws/fw/pubspec.yaml', '''
name: fw
environment:
  sdk: ^3.0.0
''');
    write('ws/fw/lib/fw.dart', 'void login(String user) {}\n');
    write('ws/apps/$name/pubspec.yaml', '''
name: $name
environment:
  sdk: ^3.0.0
dependencies:
  fw:
    path: ../../fw
''');
    write('ws/apps/$name/analysis_options.yaml', '''
analyzer:
  exclude:
    - "**/*.reflection.dart"
''');
    write('ws/apps/$name/lib/$name.dart', '''
import 'package:fw/fw.dart';

$code
''');
    write('ws/apps/$name/lib/main.reflection.dart', '''
import 'package:fw/fw.dart';

void g() => login('y');
''');
  }

  Future<List<RuleFinding>> run(Map<String, Object?> settings) async {
    const rule = DownstreamRule();
    return rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.workspace, 'ws'),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          ...settings,
        },
        snapshot: ScopeSnapshot(tomRoot: root, scopePath: 'ws', files: []),
      ),
    );
  }

  test('AIBBAS-DWN-1: a consumer that builds against the framework is clean, '
      'its folder\'s packages found [2026-12-28]', () async {
    consumer('app_a');
    expect(
      await run({
        'consumers': ['apps'],
      }),
      isEmpty,
    );
    expect(
      await run({
        'consumers': ['apps/app_a'],
      }),
      isEmpty,
    );
  });

  test('AIBBAS-DWN-2: the historical fault: the framework gains a required '
      'argument; the consumer\'s call site and its excluded reflection file '
      'are findings at their files [2026-12-28]', () async {
    consumer('app_a');
    write('ws/fw/lib/fw.dart', 'void login(String user, String reason) {}\n');
    final findings = await run({
      'consumers': ['apps'],
    });
    expect(findings.map((f) => (f.code, f.file, f.line, f.evidence)), [
      (
        'dart.downstream.error',
        'ws/apps/app_a/lib/app_a.dart',
        3,
        'not_enough_positional_arguments',
      ),
      (
        'dart.downstream.generated',
        'ws/apps/app_a/lib/main.reflection.dart',
        3,
        'not_enough_positional_arguments',
      ),
    ]);
    expect(findings.first.message, startsWith('the consumer ws/apps/app_a: '));
    expect(findings.first.repeat, 'cd ws/apps/app_a && dart analyze');
  });

  test('AIBBAS-DWN-3: every diagnostic its own options report counts, infos '
      'included unless `infos` is off [2026-12-28]', () async {
    consumer('app_a', code: 'final x = "a";\nvoid f() => login(x);');
    write('ws/apps/app_a/analysis_options.yaml', '''
linter:
  rules:
    - prefer_single_quotes
''');
    final all = await run({
      'consumers': ['apps/app_a'],
    });
    expect(all.map((f) => (f.code, f.evidence)), [
      ('dart.downstream.info', 'prefer_single_quotes'),
    ]);
    expect(
      await run({
        'consumers': ['apps/app_a'],
        'infos': false,
      }),
      isEmpty,
    );
  });

  test('AIBBAS-DWN-4: a consumer that is not checked out, or a folder with no '
      'package, is a finding, not a skip [2026-12-28]', () async {
    write('ws/empty/README.md', '# x\n');
    final findings = await run({
      'consumers': ['gone', 'empty'],
    });
    expect(findings.map((f) => (f.code, f.file)), [
      ('dart.downstream.missing', 'ws/gone'),
      ('dart.downstream.missing', 'ws/empty'),
    ]);
  });

  test('AIBBAS-DWN-5: a consumer that does not resolve is pub-get at its '
      'pubspec [2026-12-28]', () async {
    write('ws/apps/app_b/pubspec.yaml', '''
name: app_b
environment:
  sdk: ^3.0.0
dependencies:
  nowhere:
    path: ../../nowhere
''');
    final findings = await run({
      'consumers': ['apps'],
    });
    expect(findings.map((f) => (f.code, f.file)), [
      ('dart.downstream.pub-get', 'ws/apps/app_b/pubspec.yaml'),
    ]);
    expect(findings.single.repeat, 'cd ws/apps/app_b && dart pub get');
  });

  test('AIBBAS-DWN-6: no consumers configured is nothing; a setting that is '
      'no path is bad-setting [2026-12-28]', () async {
    expect(await run(const {}), isEmpty);
    final bad = await run({
      'consumers': [3],
    });
    expect(bad.single.code, 'dart.downstream.bad-setting');
  });

  test('AIBBAS-DWN-7: the declarations and the helpers: a workspace rule, '
      'never cached; Flutter packages recognised; generated files found '
      'outside .dart_tool and build [2026-12-28]', () {
    const rule = DownstreamRule();
    expect(rule.runClass, RuleRunClass.workspace);
    expect(rule.inputs.deterministic, isFalse);
    expect(
      {for (final x in rule.parameters) x.name: x.defaultValue},
      {
        'consumers': isEmpty,
        'pubGet': true,
        'infos': true,
        'generated': ['**/*.reflection.dart'],
      },
    );
    write('f/pubspec.yaml', 'dependencies:\n  flutter:\n    sdk: flutter\n');
    write('d/pubspec.yaml', 'name: d\n');
    expect(isFlutterPackage(p.join(root, 'f')), isTrue);
    expect(isFlutterPackage(p.join(root, 'd')), isFalse);
    for (final f in [
      'lib/a.reflection.dart',
      'test/b.reflection.dart',
      'a.reflection.dart',
      'build/c.reflection.dart',
      '.dart_tool/d.reflection.dart',
      'lib/e.dart',
    ]) {
      write('d/$f', '');
    }
    expect(generatedFiles(p.join(root, 'd'), ['**/*.reflection.dart']), [
      'a.reflection.dart',
      'lib/a.reflection.dart',
      'test/b.reflection.dart',
    ]);
  });
}
