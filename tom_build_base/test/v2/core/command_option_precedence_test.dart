import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// After a command, an option the command declares is the command's, also
/// when the framework handles an option of the same name (`--exclude`,
/// `--dry-run`, `--force`, `--list`); before the commands it stays the
/// framework's. `CliArgs.flagFor` reads a flag from both places (build_tom
/// optcoll1).
///
/// Test IDs: BLDBAS-COP-1..6.

const _tool = ToolDefinition(
  name: 'coptool',
  description: 'Commands that declare framework-named options',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures(dryRun: true),
  commands: [
    CommandDefinition(
      name: 'document',
      description: 'Declares --exclude',
      options: [
        OptionDefinition.multi(name: 'exclude', description: 'Path prefixes'),
      ],
    ),
    CommandDefinition(
      name: 'grants',
      description: 'Declares --dry-run, --force, --list',
      requiresTraversal: false,
      options: [
        OptionDefinition.flag(name: 'dry-run', description: 'Preview'),
        OptionDefinition.flag(name: 'force', description: 'Force'),
        OptionDefinition.flag(name: 'list', description: 'List'),
      ],
    ),
    CommandDefinition(name: 'plain', description: 'Declares none'),
  ],
);

CliArgs _parse(List<String> args) =>
    CliArgParser(toolDefinition: _tool).parse(args);

void main() {
  test('BLDBAS-COP-1: a command\'s own --exclude reaches the command, not the '
      'exclude patterns [2026-12-13]', () {
    final args = _parse([':document', '--exclude', 'a', '--exclude', 'b']);
    expect(args.argumentErrors, isEmpty);
    expect(args.optionsFor('document')['exclude'], ['a', 'b']);
    expect(args.excludePatterns, isEmpty);
    expect(args.commandArgs['document']!.excludePatterns, isEmpty);
  });

  test('BLDBAS-COP-2: a command\'s own --dry-run, --force and --list are the '
      'command\'s flags; the framework\'s stay off [2026-12-13]', () {
    final args = _parse([':grants', '--dry-run', '--force', '--list']);
    expect(args.argumentErrors, isEmpty);
    final own = args.commandArgs['grants']!.options;
    expect(own['dry-run'], isTrue);
    expect(own['force'], isTrue);
    expect(own['list'], isTrue);
    expect(args.dryRun, isFalse);
    expect(args.force, isFalse);
    expect(args.listOnly, isFalse);
  });

  test('BLDBAS-COP-3: after a command that does not declare them, they are '
      'the framework\'s, as before [2026-12-13]', () {
    final args = _parse([':plain', '--dry-run', '--list', '-x', 'gen']);
    expect(args.argumentErrors, isEmpty);
    expect(args.dryRun, isTrue);
    expect(args.listOnly, isTrue);
    expect(args.commandArgs['plain']!.excludePatterns, ['gen']);
  });

  test('BLDBAS-COP-4: before the commands they are the framework\'s, also for '
      'a command that declares them [2026-12-13]', () {
    final args = _parse(['--force', ':grants']);
    expect(args.argumentErrors, isEmpty);
    expect(args.force, isTrue);
    expect(args.commandArgs['grants']!.options.containsKey('force'), isFalse);
  });

  test('BLDBAS-COP-5: flagFor reads a flag from either place [2026-12-13]', () {
    expect(_parse([':grants', '--force']).flagFor('grants', 'force'), isTrue);
    expect(_parse(['--force', ':grants']).flagFor('grants', 'force'), isTrue);
    expect(_parse([':grants']).flagFor('grants', 'force'), isFalse);
    expect(
      _parse(['--dry-run', ':grants']).flagFor('grants', 'dry-run'),
      isTrue,
    );
    expect(_parse(['--list', ':grants']).flagFor('grants', 'list'), isTrue);
  });

  test('BLDBAS-COP-6: a tool without a dry-run mode runs a command whose own '
      '--dry-run it declares (tsm grants --dry-run) [2026-12-13]', () async {
    final seen = <CliArgs>[];
    final result = await ToolRunner(
      tool: _tool.copyWith(features: NavigationFeatures.minimal),
      output: StringBuffer(),
      errorOutput: StringBuffer(),
      executors: {
        'grants': CallbackExecutor(
          onExecute: (context, _) async =>
              ItemResult.success(path: context.path, name: context.name),
          onExecuteWithoutTraversal: (args) async {
            seen.add(args);
            return const ToolResult.success();
          },
        ),
      },
    ).run([':grants', '--dry-run']);
    expect(result.success, isTrue, reason: '${result.errorMessage}');
    expect(seen.single.flagFor('grants', 'dry-run'), isTrue);
    expect(seen.single.dryRun, isFalse);
  });
}
