/// `dart.compiles` — tom_core's package_compile_guard.dart and the three
/// `test/package_compiles_test.dart` suites delegating to it: every file
/// under `lib/` and `test/` compiles (errors only), the analyzer was read
/// correctly (its exit code against the parsed diagnostics, including the
/// guard's historical fault of reading stderr), and the analyzer was handed
/// something to analyze; the analyzer failing to run is never "clean".
///
/// Test IDs: AIBBAS-DCO-1..8.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/dart_compiles_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_dco_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// A resolved package without dependencies.
  void package(String dir) {
    write('$dir/pubspec.yaml', '''
name: pkg
environment:
  sdk: ^3.5.0
''');
    write('$dir/.dart_tool/package_config.json', '''
{"configVersion": 2, "packages": [
  {"name": "pkg", "rootUri": "../", "packageUri": "lib/", "languageVersion": "3.5"}
]}
''');
    write('$dir/lib/pkg.dart', 'int answer() => 42;\n');
    write('$dir/test/pkg_test.dart', '''
import 'package:pkg/pkg.dart';

void main() => print(answer());
''');
  }

  /// A stand-in `dart` printing [stdout] and [stderr] and exiting [exit].
  String fakeDart(String stdout, {String stderr = '', int exit = 0}) {
    final path = p.join(root, 'bin_fake', 'dart');
    write('bin_fake/dart', '''
#!/bin/sh
cat <<'EOF'
$stdout
EOF
cat >&2 <<'EOF'
$stderr
EOF
exit $exit
''');
    Process.runSync('chmod', ['+x', path]);
    return path;
  }

  Future<List<String>> run(
    String project, [
    Map<String, Object?> settings = const {},
  ]) async {
    const rule = DartCompilesRule();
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
      for (final f in findings)
        '${f.code} ${f.file}${f.line == null ? '' : ':${f.line}'}'
            '${f.evidence == null ? '' : ' ${f.evidence}'}',
    ];
  }

  test('AIBBAS-DCO-1: a package whose lib/ and test/ compile passes; a '
      'warning (an unused variable) cannot fail it; the rule is opt-in '
      '[2026-12-28]', () async {
    package('pkg');
    write('pkg/lib/warn.dart', 'void f() {\n  var unused = 1;\n}\n');
    expect(await run('pkg'), isEmpty);
    expect(await run('pkg', {'enabled': false}), isEmpty);
    expect(const DartCompilesRule().parameters.first.defaultValue, isFalse);
  });

  test('AIBBAS-DCO-2: a compile error under lib/ and one under test/ are '
      'each reported at their file and line; a file outside the paths '
      '(bin/) is not analysed [2026-12-28]', () async {
    package('pkg');
    write('pkg/lib/broken.dart', 'int f() {\n  return undefinedName;\n}\n');
    write('pkg/test/broken_test.dart', 'void main() {\n  missing();\n}\n');
    write('pkg/bin/tool.dart', 'void main() => nowhere();\n');
    expect(await run('pkg'), [
      'dart.compiles.error pkg/lib/broken.dart:2 undefined_identifier',
      'dart.compiles.error pkg/test/broken_test.dart:2 undefined_function',
    ]);
    expect(
      await run('pkg', {
        'paths': ['bin'],
      }),
      ['dart.compiles.error pkg/bin/tool.dart:1 undefined_function'],
    );
  });

  test('AIBBAS-DCO-3: the analyzer was handed something to analyze: a path '
      'holding no Dart file, and a path that does not exist, are reported '
      'and never read as clean [2026-12-28]', () async {
    package('pkg');
    File(p.join(root, 'pkg/test/pkg_test.dart')).deleteSync();
    write('pkg/test/fixtures/data.json', '{}\n');
    expect(await run('pkg'), ['dart.compiles.empty-path pkg/test test']);
    expect(
      await run('pkg', {
        'paths': ['lib', 'tests'],
      }),
      ['dart.compiles.missing-path pkg/pubspec.yaml tests'],
    );
    expect(
      await run('pkg', {
        'paths': ['tests'],
      }),
      ['dart.compiles.missing-path pkg/pubspec.yaml tests'],
    );
  });

  test('AIBBAS-DCO-4: the historical fault: diagnostics read off stderr, '
      'where the analyzer writes nothing; the exit code 3 with no error '
      'parsed is a misreading, never clean [2026-12-28]', () async {
    package('pkg');
    final line =
        'ERROR|COMPILE_TIME_ERROR|UNDEFINED_IDENTIFIER|'
        '${p.join(root, 'pkg/lib/pkg.dart')}|1|5|3|Undefined name \'x\'.';
    final dart = fakeDart('', stderr: line, exit: 3);
    expect(await run('pkg', {'dart': dart}), [
      'dart.compiles.misread pkg/pubspec.yaml',
    ]);
  });

  test('AIBBAS-DCO-5: the reading check, both ways: an error parsed with '
      'exit 0 is a misreading too; errors with exit 3 agree; a message '
      'holding `|` is kept whole [2026-12-28]', () async {
    package('pkg');
    final file = p.join(root, 'pkg/lib/pkg.dart');
    final error = 'ERROR|COMPILE_TIME_ERROR|X|$file|1|5|3|a | b';
    final info = 'INFO|LINT|Y|$file|1|1|1|lint';
    expect(await run('pkg', {'dart': fakeDart('$error\n$info')}), [
      'dart.compiles.error pkg/lib/pkg.dart:1 x',
      'dart.compiles.misread pkg/pubspec.yaml',
    ]);
    const rule = DartCompilesRule();
    final findings = await rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.project, 'pkg'),
        parameters: {
          'enabled': true,
          'paths': DartCompilesRule.paths,
          'dart': fakeDart(error, exit: 3),
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'pkg',
          files: listScopeFiles(root, p.join(root, 'pkg')),
        ),
      ),
    );
    expect(findings.map((f) => f.code), ['dart.compiles.error']);
    expect(findings.single.message, 'x: a | b');
    // Warnings and infos with exit 2 agree and fail nothing.
    final warning = 'WARNING|STATIC_WARNING|W|$file|1|1|1|w';
    expect(await run('pkg', {'dart': fakeDart(warning, exit: 2)}), isEmpty);
  });

  test('AIBBAS-DCO-6: the analyzer failing to run is not clean: an exit '
      'above 3 (64, a usage error) fails, and so does a dart that cannot be '
      'started [2026-12-28]', () async {
    package('pkg');
    expect(
      await run('pkg', {
        'dart': fakeDart('', stderr: 'Usage: dart analyze', exit: 64),
      }),
      ['dart.compiles.failed pkg/pubspec.yaml'],
    );
    expect(await run('pkg', {'dart': p.join(root, 'no', 'dart')}), [
      'dart.compiles.no-tool pkg/pubspec.yaml',
    ]);
  });

  test('AIBBAS-DCO-7: a package without resolved dependencies is reported '
      'once, not as a flood of unresolved imports; a folder without a '
      'pubspec is no package [2026-12-28]', () async {
    package('pkg');
    File(p.join(root, 'pkg/.dart_tool/package_config.json')).deleteSync();
    expect(await run('pkg'), ['dart.compiles.not-resolved pkg/pubspec.yaml']);
    write('loose/lib/a.dart', 'x\n');
    expect(await run('loose'), isEmpty);
  });

  test('AIBBAS-DCO-8: which dart runs: the setting, the Flutter SDK\'s own '
      'dart for a Flutter package, else dart on PATH [2026-12-28]', () {
    final sdk = p.join(root, 'flutter');
    write('flutter/bin/cache/dart-sdk/bin/dart', '');
    final own = p.join(sdk, 'bin', 'cache', 'dart-sdk', 'bin', 'dart');
    expect(
      compilesDartExecutable(['flutter'], environment: {'FLUTTER_ROOT': sdk}),
      own,
    );
    expect(
      compilesDartExecutable(
        ['dart_package'],
        environment: {'FLUTTER_ROOT': sdk},
      ),
      'dart',
    );
    expect(compilesDartExecutable(['flutter'], environment: {}), 'dart');
    expect(
      compilesDartExecutable(
        ['flutter'],
        environment: {'FLUTTER_ROOT': p.join(root, 'none')},
      ),
      'dart',
    );
    expect(
      compilesDartExecutable(
        ['flutter'],
        setting: '/opt/dart',
        environment: {'FLUTTER_ROOT': sdk},
      ),
      '/opt/dart',
    );
  });
}
