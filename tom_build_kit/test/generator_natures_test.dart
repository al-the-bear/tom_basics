// BK-GNAT: the generators run only on the projects with their nature
// (tom_build_base's `d4rt` and `reflection`). `:d4rtgen` and
// `:reflectiongenerator` are fake generators wired by path in the fixture's
// `nested_tools:`; each appends `<tool> <project>` to gen.log beside the
// projects. `both` configures both generators, `builder` the tom_reflection
// builder in its build.yaml, `plain` neither (it has a build.yaml without
// that builder).
@TestOn('vm')
@Timeout(Duration(minutes: 10))
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_kit_base/src/v2/incremental/generator_steps.dart';

import 'helpers/dart_script.dart';


/// A fake generator named [name]: its definition, its version, and a run
/// that logs the tool and the project.
String _fakegen(String name) =>
    '''#!/bin/sh
if [ "\$1" = "--dump-definitions" ]; then
cat <<YAML
name: $name
version: 1.0.0
description: A fake generator
mode: single_command
features:
  project_traversal: true
works_with_natures: [DartProjectFolder]
YAML
exit 0
fi
if [ "\$1" = "--version" ]; then echo "$name 1.0.0 (fake)"; exit 0; fi
echo "$name \$(basename "\$PWD")" >> ../gen.log
''';

void main() {
  late Directory root;

  void write(String rel, String text) => File(p.join(root.path, rel))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync(text);

  List<String> generated() {
    final log = File(p.join(root.path, 'gen.log'));
    return log.existsSync()
        ? (log.readAsLinesSync().where((l) => l.trim().isNotEmpty).toList()
            ..sort())
        : [];
  }

  setUp(() {
    final dartTool = Directory(p.join(Directory.current.path, '.dart_tool'))
      ..createSync(recursive: true);
    root = dartTool.createTempSync('generator_natures_test_');
    final wiring = StringBuffer('nested_tools:\n');
    for (final tool in ['d4rtgen', 'reflectiongenerator']) {
      final fake = File(p.join(root.path, 'fakebin', tool))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(_fakegen(tool));
      Process.runSync('chmod', ['+x', fake.path]);
      wiring.write(
        '  $tool:\n    binary: ${fake.path}\n    mode: standalone\n',
      );
    }
    write('buildkit_master.yaml', '$wiring');
    for (final name in ['both', 'builder', 'plain']) {
      write('$name/pubspec.yaml', 'name: $name\nenvironment:\n  sdk: ^3.0.0\n');
    }
    write(
      'both/buildkit.yaml',
      'd4rtgen:\n  generate: true\n'
          'tom_reflection_generator:\n  generate_for: [lib/a.dart]\n',
    );
    write(
      'builder/build.yaml',
      'targets:\n  \$default:\n    builders:\n'
          '      tom_reflection_generator:\n        enabled: true\n',
    );
    write('plain/buildkit.yaml', 'project_id: PLAIN\n');
    write('plain/build.yaml', 'targets:\n  \$default:\n    builders: {}\n');
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<String> buildkit(List<String> args, {String? scan}) async {
    final r = await Process.run('dart', [
      ...dartScriptArgs(buildkitScript),
      '-R',
      root.path,
      '-s',
      scan ?? root.path,
      '-r',
      ...args,
    ], workingDirectory: root.path);
    final out = '${r.stdout}${r.stderr}';
    expect(r.exitCode, 0, reason: out);
    return out;
  }

  test('BK-GNAT-1: over the workspace, :d4rtgen and :reflectiongenerator run '
      'only on the projects with their nature; the others are passed over '
      'quietly [2026-12-22]', () async {
    final out = await buildkit([':d4rtgen', ':reflectiongenerator']);
    expect(generated(), [
      'd4rtgen both',
      'reflectiongenerator both',
      'reflectiongenerator builder',
    ]);
    expect(out, isNot(contains('>>> plain')));
    expect(out, isNot(contains('=== Skipped ===')));
  });

  test('BK-GNAT-2: a project named with -p, or the folder buildkit runs in, '
      'is skipped with the nature it lacks [2026-12-22]', () async {
    final named = await buildkit([
      '-p',
      'plain',
      ':d4rtgen',
      ':reflectiongenerator',
    ]);
    expect(generated(), isEmpty);
    expect(named, contains(generatorSkipReasons['d4rtgen']));
    expect(named, contains('no reflection nature'));
    final inside = await buildkit([
      ':d4rtgen',
    ], scan: p.join(root.path, 'plain'));
    expect(generated(), isEmpty);
    expect(inside, contains(generatorSkipReasons['d4rtgen']));
  });

  test('BK-GNAT-3: the natures decide by the build files [2026-12-22]', () {
    final both = p.join(root.path, 'both');
    final builder = p.join(root.path, 'builder');
    final plain = p.join(root.path, 'plain');
    expect(generatorApplies['d4rtgen']!(both), isTrue);
    expect(generatorApplies['d4rtgen']!(builder), isFalse);
    expect(generatorApplies['reflectiongenerator']!(builder), isTrue);
    expect(generatorApplies['reflectiongenerator']!(plain), isFalse);
    expect(generatorApplies['reflector']!(both), isFalse);
  });
}
