import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// With `--verbose` a host prints the invocation of each nested tool before it
/// runs it, and says which host option it leaves out because the nested tool
/// does not declare it (build_tom nestedargsv1): which options reach a nested
/// tool used to be visible only from their effect.
///
/// Test IDs: BLDBAS-NIV-1..3.
void main() {
  late Directory root;

  /// A standalone nested tool that answers `--dump-definitions`, declaring
  /// `--force` when [force]; run, it notes its arguments in `ran.log`.
  String fakeTool(String name, {required bool force}) {
    final path = p.join(root.path, 'bin', name);
    File(path)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('''#!/bin/sh
if [ "\$1" = "--dump-definitions" ]; then
cat <<'YAML'
name: $name
version: 1.0.0
description: A fake generator
mode: single_command
works_with_natures: [DartProjectFolder]
features:
  project_traversal: true
  dry_run: false
${force ? 'global_options:\n  - name: force\n    type: flag\n    description: Rewrite' : ''}
YAML
exit 0
fi
echo "$name \$*" >> "${root.path}/ran.log"
''');
    Process.runSync('chmod', ['+x', path]);
    return path;
  }

  setUp(() {
    root = Directory(
      Directory.systemTemp.createTempSync('bb_niv_').resolveSymbolicLinksSync(),
    );
    File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    File(p.join(root.path, 'alpha', 'pubspec.yaml'))
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('name: alpha\n');
  });
  tearDown(() => root.deleteSync(recursive: true));

  /// Runs a host whose wiring names [binary] as the standalone command
  /// `:gen`, with [args], and returns what was printed.
  Future<(ToolResult, List<String>)> runHost(
    String binary,
    List<String> args,
  ) async {
    final tool = ToolDefinition(
      name: 'host',
      description: 'A host tool',
      version: '1.0.0',
      mode: ToolMode.multiCommand,
      features: NavigationFeatures.all,
      globalOptions: const [
        OptionDefinition.flag(name: 'force', description: 'Force'),
      ],
      defaultIncludes: [
        ToolWiringEntry(
          binary: binary,
          mode: WiringMode.standalone,
          name: 'gen',
        ),
      ],
    );
    final printed = <String>[];
    final result = await runZoned(
      () => ToolRunner(
        tool: tool,
        output: StringBuffer(),
      ).run(['-R', root.path, '-s', root.path, '-r', ...args, ':gen']),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => printed.add(line),
      ),
    );
    return (result, printed);
  }

  test('BLDBAS-NIV-1: -v prints the nested invocation with every argument it '
      'passes, --force among them when the nested tool declares it '
      '[2026-12-13]', () async {
    final gen = fakeTool('forcegen', force: true);
    final (result, printed) = await runHost(gen, ['-v', '--force']);
    expect(result.success, isTrue, reason: printed.join('\n'));
    expect(printed, contains('[nested] $gen --nested --verbose --force'));
    expect(printed.where((l) => l.contains('not forwarded')), isEmpty);
    expect(
      File(p.join(root.path, 'ran.log')).readAsStringSync(),
      contains('forcegen --nested --verbose --force'),
      reason: 'the line names what the nested tool received',
    );

    final (_, quiet) = await runHost(gen, ['--force']);
    expect(
      quiet.where((l) => l.startsWith('[nested]')),
      isEmpty,
      reason: 'only with --verbose',
    );
  }, testOn: '!windows');

  test('BLDBAS-NIV-2: an option the nested tool does not declare is named as '
      'not forwarded [2026-12-13]', () async {
    final gen = fakeTool('plaingen', force: false);
    final (result, printed) = await runHost(gen, ['-v', '--force']);
    expect(result.success, isTrue, reason: printed.join('\n'));
    expect(printed, contains('[nested] $gen --nested --verbose'));
    expect(
      printed,
      contains('--force not forwarded: plaingen does not declare it'),
    );
  }, testOn: '!windows');
  test('BLDBAS-NIV-3: the printed line can be run as it stands: an argument '
      'with a space or a quote is quoted, a glob survives the console-markdown '
      'rendering [2026-12-13]', () {
    final executor = NestedToolExecutor(
      binary: 'gen',
      hostCommandName: 'gen',
      isStandalone: true,
    );
    final nestedArgs = [
      '--nested',
      '--glob',
      'lib/**/*.dart',
      '--title',
      "a b",
      "it's",
      '',
    ];
    final lines = executor.invocationLines(
      hostArgs: const CliArgs(),
      nestedArgs: nestedArgs,
    );
    expect(lines, [
      "[nested] gen --nested --glob lib/**/*.dart --title 'a b' 'it'\\''s' ''",
    ]);
    final rendered = runZoned(
      () => executor.invocationLines(
        hostArgs: const CliArgs(),
        nestedArgs: nestedArgs,
      ),
      zoneValues: {kConsoleMarkdownZoneKey: true},
    ).map((l) => renderConsoleMarkdown(l, styled: false));
    expect(rendered.single, lines.single);
  });
}
