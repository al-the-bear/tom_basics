import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// A tool accepts exactly the options its help lists (build_tom unkopt1): an
/// option it does not support stops the run with a usage error, naming the
/// closest option it has, instead of being stored and ignored.
///
/// Test IDs: BLDBAS-UNK-1..10.

const _multi = ToolDefinition(
  name: 'multitool',
  description: 'A multi-command tool',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures(dryRun: true),
  globalOptions: [
    OptionDefinition.flag(name: 'tui', description: 'Interactive view'),
    OptionDefinition.flag(
      name: 'cache',
      description: 'Use the cache',
      negatable: true,
      defaultValue: 'true',
    ),
  ],
  commands: [
    CommandDefinition(
      name: 'build',
      description: 'Builds',
      options: [
        OptionDefinition.option(name: 'output', description: 'Where'),
        OptionDefinition.flag(name: 'quick', description: 'Fast'),
      ],
    ),
    CommandDefinition(
      name: 'check',
      description: 'Checks',
      options: [OptionDefinition.flag(name: 'strict', description: 'Strict')],
    ),
  ],
);

const _single = ToolDefinition(
  name: 'singletool',
  description: 'A single-command tool without traversal',
  version: '1.0.0',
  mode: ToolMode.singleCommand,
  features: NavigationFeatures.minimal,
  globalOptions: [
    OptionDefinition.option(name: 'barrel', description: 'The barrel'),
  ],
);

CliArgs _parse(ToolDefinition tool, List<String> args) =>
    CliArgParser(toolDefinition: tool).parse(args);

class _Recorder extends CommandExecutor {
  int runs = 0;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    runs++;
    return ItemResult.success(path: context.path, name: context.name);
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    runs++;
    return const ToolResult.success();
  }
}

void main() {
  test('BLDBAS-UNK-1: an option nobody declares is refused, naming the closest '
      'option the tool has [2026-12-12]', () {
    final errors = _parse(_single, ['--barel']).argumentErrors;
    expect(errors, hasLength(1));
    expect(errors.single, contains('`singletool` has no option `--barel`'));
    expect(errors.single, contains('Did you mean `--barrel`?'));
    expect(errors.single, contains('`singletool --help`'));
    expect(
      _parse(_single, ['--bogus']).argumentErrors.single,
      isNot(contains('Did you mean')),
      reason: 'nothing close to it',
    );
    expect(_parse(_single, ['-z']).argumentErrors.single, contains('`-z`'));
  });

  test('BLDBAS-UNK-2: the run stops before anything runs, with the tool\'s '
      'usage-error exit code [2026-12-12]', () async {
    for (final code in [1, 2]) {
      final recorder = _Recorder();
      final errors = StringBuffer();
      final result = await ToolRunner(
        tool: _single.copyWith(usageErrorExitCode: code),
        executors: {'default': recorder},
        output: StringBuffer(),
        errorOutput: errors,
      ).run(['--bogus']);
      expect(result.success, isFalse);
      expect(result.exitCode, code);
      expect(recorder.runs, 0);
      expect(errors.toString(), contains('has no option `--bogus`'));
    }
  });

  test('BLDBAS-UNK-3: a framework option the tool does not support is refused '
      'like any other; one it declares is accepted [2026-12-12]', () {
    // No traversal: no --scan, --project, --root; no --config, which only a
    // tool that reads it declares; no --dry-run without the feature.
    for (final args in [
      ['--scan', '.'],
      ['-p', 'x'],
      ['--config=x.yaml'],
      ['-n'],
      ['--guide'],
    ]) {
      expect(_parse(_single, args).argumentErrors, [
        contains('`singletool` has no option'),
      ], reason: '$args');
    }
    final declared = _single.copyWith(
      globalOptions: [
        ..._single.globalOptions,
        const OptionDefinition.option(name: 'config', description: 'Config'),
      ],
    );
    final args = _parse(declared, ['--config=x.yaml']);
    expect(args.argumentErrors, isEmpty);
    expect(args.configPath, 'x.yaml');
  });

  test('BLDBAS-UNK-4: after a command, an option of neither the command nor '
      'the tool is refused, naming the command [2026-12-12]', () {
    final errors = _parse(_multi, [':build', '--outptu', 'x']).argumentErrors;
    expect(errors, hasLength(1));
    expect(errors.single, contains('`:build` has no option `--outptu`'));
    expect(errors.single, contains('Did you mean `--output`?'));
    expect(errors.single, contains('`multitool :build --help`'));
    expect(_parse(_multi, [':check', '--quick']).argumentErrors, [
      contains('`:check` has no option `--quick`'),
    ], reason: 'another command\'s option');
    expect(_parse(_multi, [':build', '--quick', '-n']).argumentErrors, isEmpty);
  });

  test('BLDBAS-UNK-5: a tool\'s own global option after a command is accepted '
      'and is the tool\'s [2026-12-12]', () {
    final args = _parse(_multi, [':build', '--tui']);
    expect(args.argumentErrors, isEmpty);
    expect(args.extraOptions['tui'], isTrue);
    expect(args.optionsFor('build')['tui'], isTrue);
  });

  test('BLDBAS-UNK-6: before the commands, an option only commands declare '
      'must be one of the run\'s commands [2026-12-12]', () {
    expect(_parse(_multi, ['--quick', ':build']).argumentErrors, isEmpty);
    expect(
      _parse(_multi, ['--quick', ':build', ':check']).argumentErrors,
      isEmpty,
      reason: 'one of the run\'s commands declares it',
    );
    final errors = _parse(_multi, ['--quick', ':check']).argumentErrors;
    expect(errors, [contains('`--quick` is an option of `:build`, not of')]);
    expect(errors.single, contains('`:check`'));
    expect(
      _parse(_multi.copyWith(defaultCommand: 'check'), [
        '--quick',
      ]).argumentErrors,
      [contains('not of `:check`')],
      reason: 'the default command is the run\'s command',
    );
  });

  test('BLDBAS-UNK-7: options after a command the definition does not know '
      '(a wired nested tool checks them itself) are left as given '
      '[2026-12-12]', () {
    final args = _parse(_multi, [':wired', '--anything', 'x']);
    expect(args.argumentErrors, isEmpty);
    expect(args.optionsFor('wired')['anything'], isTrue);
  });

  test('BLDBAS-UNK-8: --no-<flag> only for a declared negatable flag; --help '
      'is shown whatever else the command line holds [2026-12-12]', () {
    expect(_parse(_multi, ['--no-cache']).extraOptions['cache'], isFalse);
    expect(_parse(_multi, ['--no-tui']).argumentErrors, [
      contains('has no option `--no-tui`'),
    ]);
    final help = _parse(_multi, ['--bogus', '--help']);
    expect(help.help, isTrue);
    expect(help.argumentErrors, isEmpty);
  });

  test('BLDBAS-UNK-9: every option a tool\'s help lists is accepted, the '
      'framework options the runner acts on among them [2026-12-12]', () {
    const tool = ToolDefinition(
      name: 'walker',
      description: 'A traversal tool',
      version: '1.0.0',
      mode: ToolMode.multiCommand,
      features: NavigationFeatures.all,
      commands: [CommandDefinition(name: 'walk', description: 'Walks')],
    );
    final names = tool.allGlobalOptions.map((o) => o.name).toSet();
    expect(
      names,
      containsAll([
        'root',
        'list',
        'workspace-recursion',
        'include-test-projects',
        'test-projects-only',
        'nested',
        'jobs',
      ]),
    );
    for (final opt in tool.allGlobalOptions) {
      final value = opt.type == OptionType.flag
          ? <String>[]
          : <String>[opt.allowedValues?.first ?? 'x'];
      expect(
        _parse(tool, ['--${opt.name}', ...value, ':walk']).argumentErrors,
        isEmpty,
        reason: '--${opt.name}',
      );
    }
  });

  test('BLDBAS-UNK-10: a parser without a tool definition keeps every option '
      'as given (nothing to check it against) [2026-12-12]', () {
    final args = CliArgParser().parse(['--custom-flag', '--x=1']);
    expect(args.argumentErrors, isEmpty);
    expect(args.extraOptions['custom-flag'], isTrue);
  });
}
