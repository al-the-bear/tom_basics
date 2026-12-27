import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// A wired command's options are parsed as its nested tool declares them:
/// the arguments are parsed again once lazy wiring has added the commands,
/// so a value option (`--out <folder>`) reaches the nested tool with its
/// value instead of as a flag.
///
/// Test IDs: BLDBAS-WOV-1..2.

void main() {
  late Directory root;
  late String fakegen;

  setUp(() {
    root = Directory(
      Directory.systemTemp.createTempSync('bb_wov_').resolveSymbolicLinksSync(),
    );
    File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    File(p.join(root.path, 'alpha', 'pubspec.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: alpha\n');
    // A nested multi-command tool with a value option and a flag: answers
    // --dump-definitions, otherwise notes the arguments it was given.
    fakegen = p.join(root.path, 'bin', 'fakegen');
    File(fakegen)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('''#!/bin/sh
if [ "\$1" = "--dump-definitions" ]; then
cat <<'YAML'
name: fakegen
version: 1.0.0
description: A fake generator
mode: multi_command
features:
  project_traversal: true
  dry_run: false
commands:
  gen:
    description: Generates
    options:
      - { name: out, type: option, description: Where it writes, value_name: dir }
      - { name: fast, type: flag, description: Quickly }
    works_with_natures: [DartProjectFolder]
YAML
exit 0
fi
echo "\$@" >> "${root.path}/args.log"
''');
    Process.runSync('chmod', ['+x', fakegen]);
  });
  tearDown(() => root.deleteSync(recursive: true));

  ToolDefinition tool() => ToolDefinition(
    name: 'host',
    description: 'A host tool',
    version: '1.0.0',
    mode: ToolMode.multiCommand,
    features: NavigationFeatures.all,
    defaultIncludes: [
      ToolWiringEntry(
        binary: fakegen,
        mode: WiringMode.multiCommand,
        commands: {'fakegen': 'gen'},
      ),
    ],
  );

  test('BLDBAS-WOV-1: a wired command\'s value option reaches the nested '
      'tool with its value; a flag stays a flag [2026-12-27]', () async {
    final result = await ToolRunner(tool: tool(), output: StringBuffer()).run([
      '-R',
      root.path,
      '-s',
      root.path,
      '-r',
      ':fakegen',
      '--out',
      'build/x',
      '--fast',
    ]);
    expect(result.success, isTrue);
    expect(
      File(p.join(root.path, 'args.log')).readAsStringSync().trim(),
      '--nested :gen --out build/x --fast',
    );
  }, testOn: '!windows');

  test('BLDBAS-WOV-2: the value given as --out=<value> arrives the same '
      '[2026-12-27]', () async {
    final result = await ToolRunner(
      tool: tool(),
      output: StringBuffer(),
    ).run(['-R', root.path, '-s', root.path, '-r', ':fakegen', '--out=b']);
    expect(result.success, isTrue);
    expect(
      File(p.join(root.path, 'args.log')).readAsStringSync().trim(),
      '--nested :gen --out b',
    );
  }, testOn: '!windows');
}
