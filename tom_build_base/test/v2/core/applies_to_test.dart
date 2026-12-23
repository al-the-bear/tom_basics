import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// `CommandExecutor.appliesTo`: a project the executor has no work in is
/// passed over quietly — no header, no result line, nothing in the run's
/// summary, not listed under `--list` — in a multi-command and in a
/// single-command tool.
///
/// Test IDs: BLDBAS-APL-1..3.

const _commands = [
  CommandDefinition(
    name: 'gen',
    description: 'Generates where the project configures it',
    requiresTraversal: true,
    supportsProjectTraversal: true,
    worksWithNatures: {DartProjectFolder},
  ),
  CommandDefinition(
    name: 'all',
    description: 'Runs in every project',
    requiresTraversal: true,
    supportsProjectTraversal: true,
    worksWithNatures: {DartProjectFolder},
  ),
];

const _multi = ToolDefinition(
  name: 'apltool',
  description: 'Tool for the appliesTo tests',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.all,
  commands: _commands,
);

const _single = ToolDefinition(
  name: 'aplsingle',
  description: 'Single-command tool for the appliesTo tests',
  version: '1.0.0',
  mode: ToolMode.singleCommand,
  features: NavigationFeatures.all,
  worksWithNatures: {DartProjectFolder},
);

/// Applies to a project holding `configured.txt`.
class _ConfiguredOnly extends CommandExecutor {
  final calls = <String>[];

  @override
  bool appliesTo(CommandContext context, CliArgs args) =>
      File(p.join(context.path, 'configured.txt')).existsSync();

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    calls.add(p.basename(context.path));
    return ItemResult.success(path: context.path, name: context.name);
  }
}

class _Every extends CommandExecutor {
  final calls = <String>[];

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    calls.add(p.basename(context.path));
    return ItemResult.success(path: context.path, name: context.name);
  }
}

void main() {
  late Directory root;
  late StringBuffer out;

  setUp(() {
    root = Directory(
      Directory.systemTemp.createTempSync('bb_apl_').resolveSymbolicLinksSync(),
    );
    File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
    for (final name in ['alpha', 'beta']) {
      File(p.join(root.path, name, 'pubspec.yaml'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('name: $name\n');
    }
    File(p.join(root.path, 'alpha', 'configured.txt')).writeAsStringSync('');
    out = StringBuffer();
  });
  tearDown(() => root.deleteSync(recursive: true));

  List<String> nav() => ['-R', root.path, '-s', root.path, '-r'];

  test('BLDBAS-APL-1: a multi-command run passes a project the executor does '
      'not apply to over quietly; the other commands still run there '
      '[2026-12-22]', () async {
    final gen = _ConfiguredOnly();
    final all = _Every();
    final runner = ToolRunner(
      tool: _multi,
      output: out,
      executors: {'gen': gen, 'all': all},
    );
    final result = await runner.run([...nav(), ':gen', ':all']);
    expect(result.success, isTrue);
    expect(gen.calls, ['alpha']);
    expect(all.calls..sort(), ['alpha', 'beta']);
    final text = '$out';
    expect(':gen'.allMatches(text).length, 1, reason: text);
    expect(text, isNot(contains('=== Skipped ===')));
    expect(
      result.itemResults
          .where((r) => r.commandName == 'gen')
          .map((r) => r.name),
      ['alpha'],
    );
  });

  test('BLDBAS-APL-2: --list does not list a project the executor does not '
      'apply to [2026-12-22]', () async {
    final gen = _ConfiguredOnly();
    await ToolRunner(
      tool: _multi,
      output: out,
      executors: {'gen': gen, 'all': _Every()},
    ).run([...nav(), '--list', ':gen']);
    expect(gen.calls, isEmpty);
    expect('$out', contains('alpha'));
    expect('$out', isNot(contains('beta')));
  });

  test('BLDBAS-APL-3: a single-command tool passes such a project over too '
      '[2026-12-22]', () async {
    final gen = _ConfiguredOnly();
    final runner = ToolRunner(
      tool: _single,
      output: out,
      executors: {'default': gen},
    );
    final result = await runner.run(nav());
    expect(result.success, isTrue);
    expect(gen.calls, ['alpha']);
    expect(result.itemResults.map((r) => r.name), ['alpha']);
  });
}
