/// `generated.fresh` with registered generators — tom_core's
/// check_generated_resource_tables.py: a package's table generators are run
/// with a scratch folder standing in for the package and each output is
/// compared line by line with the committed file; the gate's self-test
/// (an entry edited out of a table is one differing line, an unedited table
/// is clean), a missing table, an output the generator does not write, a
/// failing generator, malformed settings, the line count, and the setting
/// read from a project's `buildkit.yaml` through the runner.
///
/// Test IDs: AIBBAS-GFT-1..8.
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_aibuild_base/src/check/rules/generated_fresh_rule.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../model/fixture.dart';

/// A generated table of [n] entries, as the forms package's generators
/// write one: a header, one `'key': value,` line per entry, a footer.
String table(int n, {int skip = -1}) => [
  '// GENERATED CODE - DO NOT MODIFY BY HAND',
  'const tomIcons = <String, int>{',
  for (var i = 0; i < n; i++)
    if (i != skip) "  'icon_$i': $i,",
  '};',
  '',
].join('\n');

void main() {
  late Directory tmp;
  late String root;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('aibb_gft_');
    root = tmp.resolveSymbolicLinksSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String rel, String text) => File(p.join(root, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  /// A resolved package `forms` with a Dart generator writing [generated]
  /// to `lib/src/res/icons.g.dart`, relative to its working directory as
  /// the forms package's generators do, and [committed] as the committed
  /// table (none when null).
  void package({required String generated, String? committed}) {
    write('forms/pubspec.yaml', 'name: forms\n');
    write(
      'forms/.dart_tool/package_config.json',
      '{"configVersion": 2, "packages": []}\n',
    );
    write('forms/tool/table.txt', generated);
    write('forms/tool/gen.dart', '''
import 'dart:io';

void main() {
  final source = File.fromUri(Platform.script.resolve('table.txt'));
  File('lib/src/res/icons.g.dart').writeAsStringSync(source.readAsStringSync());
}
''');
    if (committed != null) write('forms/lib/src/res/icons.g.dart', committed);
  }

  const icons = {
    'script': 'tool/gen.dart',
    'outputs': ['lib/src/res/icons.g.dart'],
  };

  Future<List<RuleFinding>> run(List<Object?> generators) async {
    const rule = GeneratedFreshRule();
    return rule.check(
      RuleContext(
        scope: const RuleScope(RuleRunClass.project, 'forms'),
        parameters: {
          for (final x in rule.parameters) x.name: x.defaultValue,
          'generators': generators,
        },
        snapshot: ScopeSnapshot(
          tomRoot: root,
          scopePath: 'forms',
          files: listScopeFiles(root, p.join(root, 'forms')),
        ),
      ),
    );
  }

  test('AIBBAS-GFT-1: the gate\'s self-test: an entry edited out of the '
      'committed table is one differing line against a real regeneration, '
      'and the unedited table is clean [2026-12-28]', () async {
    package(generated: table(40), committed: table(40, skip: 39));
    final stale = await run([icons]);
    expect(stale.map((f) => (f.code, f.file, f.line)), [
      ('generated.fresh.stale', 'forms/lib/src/res/icons.g.dart', 42),
    ]);
    expect(stale.single.message, startsWith('1 line(s) differ'));
    expect(stale.single.repeat, 'cd forms && dart tool/gen.dart');
    write('forms/lib/src/res/icons.g.dart', table(40));
    expect(await run([icons]), isEmpty);
    // The scratch folders are gone, and nothing of the package was written.
    expect(
      Directory(
        p.join(root, 'forms/.dart_tool/buildkit_generated'),
      ).existsSync(),
      isFalse,
    );
    expect(
      File(p.join(root, 'forms/lib/src/res/icons.g.dart')).readAsStringSync(),
      table(40),
    );
  });

  test('AIBBAS-GFT-2: the fault count is the differing lines, added plus '
      'removed, so one more entry is one more fault [2026-12-28]', () {
    expect(lineDifference(table(5), table(5)).count, 0);
    expect(lineDifference(table(5, skip: 2), table(5)), (
      count: 1,
      firstLine: 5,
    ));
    expect(lineDifference(table(5), table(7)).count, 2);
    expect(
      lineDifference(
        table(5),
        table(5).replaceFirst("'icon_1'", "'icon_x'"),
      ).count,
      2,
    );
    expect(lineDifference('a\nb\n', 'a\r\nb').count, 0);
    expect(lineDifference('', 'a\nb\n'), (count: 2, firstLine: 1));
  });

  test('AIBBAS-GFT-3: a table that is not committed is missing; an output '
      'the generator does not write is no-output [2026-12-28]', () async {
    package(generated: table(3));
    final missing = await run([icons]);
    expect(missing.map((f) => (f.code, f.file)), [
      ('generated.fresh.missing', 'forms/lib/src/res/icons.g.dart'),
    ]);
    write('forms/lib/src/res/colors.g.dart', 'x\n');
    final none = await run([
      {
        'script': 'tool/gen.dart',
        'outputs': ['lib/src/res/icons.g.dart', 'lib/src/res/colors.g.dart'],
      },
    ]);
    expect(none.map((f) => (f.code, f.file)), [
      ('generated.fresh.missing', 'forms/lib/src/res/icons.g.dart'),
      ('generated.fresh.no-output', 'forms/lib/src/res/colors.g.dart'),
    ]);
  });

  test('AIBBAS-GFT-4: a failing generator is a finding with what it printed; '
      'an executable that does not start is no-tool [2026-12-28]', () async {
    package(generated: table(3), committed: table(3));
    write('forms/tool/broken.dart', '''
void main() {
  print('Error: material_ui not resolved');
  throw StateError('no');
}
''');
    final failed = await run([
      {
        'script': 'tool/broken.dart',
        'outputs': ['lib/src/res/icons.g.dart'],
      },
    ]);
    expect(failed.single.code, 'generated.fresh.failed');
    expect(failed.single.message, contains('material_ui not resolved'));
    expect(failed.single.file, 'forms/tool/broken.dart');
    final missing = await run([
      {
        'command': ['no_such_generator_aibb'],
        'outputs': ['lib/src/res/icons.g.dart'],
      },
    ]);
    expect(missing.single.code, 'generated.fresh.no-tool');
  });

  test('AIBBAS-GFT-5: a command generator runs in the scratch folder, with '
      '{package} and {out} filled in and a working directory inside it '
      '[2026-12-28]', () async {
    package(generated: table(3), committed: table(3));
    write('forms/gen/res/icons.g.dart', table(3));
    final findings = await run([
      {
        'command': [
          'sh',
          '-c',
          'cp {package}/tool/table.txt res/icons.g.dart; '
              'test "\$PWD" = "\$(cd {out}/gen; pwd)"',
        ],
        'outputs': ['res/icons.g.dart'],
        'workingDirectory': 'gen',
      },
    ]);
    expect(findings, isEmpty);
    write('forms/gen/res/icons.g.dart', table(2));
    final stale = await run([
      {
        'command': ['sh', '-c', 'cp {package}/tool/table.txt res/icons.g.dart'],
        'outputs': ['res/icons.g.dart'],
        'workingDirectory': 'gen',
      },
    ]);
    expect(stale.map((f) => (f.code, f.file)), [
      ('generated.fresh.stale', 'forms/gen/res/icons.g.dart'),
    ]);
  }, testOn: '!windows');

  test('AIBBAS-GFT-6: a setting that is no generator is bad-setting; no '
      'generators is nothing [2026-12-28]', () async {
    package(generated: table(3), committed: table(3));
    expect(await run(const []), isEmpty);
    final bad = await run([
      'tool/gen.dart',
      {'script': 'tool/gen.dart'},
      {
        'script': 'tool/gen.dart',
        'command': ['x'],
        'outputs': ['a'],
      },
      {
        'script': 'tool/gen.dart',
        'outputs': ['../outside.dart'],
      },
      {
        'script': 'tool/gen.dart',
        'outputs': ['a'],
        'workingDirectory': '/abs',
      },
    ]);
    expect(
      bad.map((f) => f.code),
      List.filled(5, 'generated.fresh.bad-setting'),
    );
    expect(bad.first.file, 'forms/buildkit.yaml');
  });

  test('AIBBAS-GFT-7: the declared parameters and inputs: generators at '
      'project level, flutterRoot at workspace level, the generators\' '
      'paths join the cache key [2026-12-28]', () {
    const rule = GeneratedFreshRule();
    final byName = {for (final x in rule.parameters) x.name: x};
    expect(byName['generators']!.defaultValue, isEmpty);
    expect(byName['generators']!.levels, {ConfigOrigin.project});
    expect(byName['flutterRoot']!.defaultValue, isNull);
    expect(byName['flutterRoot']!.levels, {ConfigOrigin.workspace});
    expect(rule.inputs.pathParameters, ['generators']);
    expect(rule.inputs.tools, contains('dart'));
    expect(rule.target.natures, {'d4rt', 'reflection'});
  });

  group('through the runner', () {
    late ModelFixture f;
    late Directory cache;
    setUp(() {
      f = ModelFixture.create();
      cache = Directory.systemTemp.createTempSync('aibb_gft_run_');
    });
    tearDown(() {
      f.delete();
      cache.deleteSync(recursive: true);
    });

    test('AIBBAS-GFT-8: the generators a project\'s buildkit.yaml registers '
        'are run beside its reflection check [2026-12-28]', () async {
      final quiet = p.join(cache.path, 'reflectiongenerator');
      File(quiet).writeAsStringSync('#!/bin/sh\nexit 0\n');
      Process.runSync('chmod', ['+x', quiet]);
      f.write('wa/buildkit_master.yaml', '''
checks:
  settings:
    generated.fresh: {reflectiongenerator: $quiet}
''');
      f.write('wa/pkg/one/buildkit.yaml', '''
project_id: ONE
tom_reflection_generator:
  entry_points: []
checks:
  settings:
    generated.fresh:
      generators:
        - command: [sh, -c, "printf 'a\\\\nc\\\\n' > out.txt"]
          outputs: [out.txt]
''');
      f.write('wa/pkg/one/out.txt', 'a\nb\nc\n');
      f.write(
        'wa/pkg/one/.dart_tool/package_config.json',
        '{"configVersion": 2, "packages": []}\n',
      );
      final model = await WorkspaceModel.discover(f.abs('wa'), host: 'h1');
      final run = await CheckRunner(
        model,
        rules: const [GeneratedFreshRule()],
        options: CheckOptions(
          useCache: false,
          toolVersion: 'test',
          cacheFolder: p.join(cache.path, 'verdicts'),
          hashCacheFile: p.join(cache.path, 'hashes.json'),
        ),
      ).run();
      final one = run.record.items.singleWhere(
        (i) => i.id == 'generated.fresh' && i.scope.path == 'pkg/one',
      );
      expect(one.status, ResultStatus.fail);
      expect(one.findings.map((x) => (x.code, x.location!.file)), [
        ('generated.fresh.stale', 'wa/pkg/one/out.txt'),
      ]);
      expect(one.findings.single.message, startsWith('1 line(s) differ'));
    }, testOn: '!windows');
  });
}
