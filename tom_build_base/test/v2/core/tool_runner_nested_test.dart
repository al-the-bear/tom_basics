import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// Test tool without wiring — used for nested mode and dump-definitions tests.
const _baseTool = ToolDefinition(
  name: 'hosttool',
  description: 'Host tool for nested tests',
  version: '3.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.projectTool,
  globalOptions: [
    OptionDefinition.flag(name: 'verbose', abbr: 'v', description: 'Verbose'),
  ],
  commands: [
    CommandDefinition(
      name: 'native',
      description: 'A native command',
      requiresTraversal: false,
    ),
    CommandDefinition(
      name: 'compile',
      description: 'Compile command',
      requiresTraversal: false,
    ),
  ],
);

/// Test tool with default command.
const _defaultCmdTool = ToolDefinition(
  name: 'hosttool',
  description: 'Host tool with default command',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  defaultCommand: 'compile',
  commands: [
    CommandDefinition(
      name: 'compile',
      description: 'Compile command',
      requiresTraversal: false,
    ),
  ],
);

/// Single-command tool for nested mode tests.
const _singleCommandTool = ToolDefinition(
  name: 'singletool',
  description: 'Single command tool',
  version: '1.0.0',
  mode: ToolMode.singleCommand,
);

/// Executor that tracks calls for verification.
class _TrackingExecutor extends CommandExecutor {
  final List<String> calls = [];
  bool shouldSucceed;

  // ignore: unused_element_parameter
  _TrackingExecutor({this.shouldSucceed = true});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    calls.add('execute:${context.path}');
    if (shouldSucceed) {
      return ItemResult.success(path: context.path, name: context.name);
    }
    return ItemResult.failure(
      path: context.path,
      name: context.name,
      error: 'Test failure',
    );
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    calls.add('no-traversal');
    if (shouldSucceed) {
      return const ToolResult.success();
    }
    return const ToolResult.failure('Test failure');
  }
}

/// An executor that implements only [execute]: a tool that works on the
/// project it is run in (d4rtgen, the reflection generators).
class _ProjectOnly extends CommandExecutor {
  final paths = <String>[];

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    paths.add(Directory(context.path).resolveSymbolicLinksSync());
    return ItemResult.success(path: context.path, name: context.name);
  }
}

/// Runs [body] with a temporary current directory; answers its resolved path.
Future<String> _inTempDir(Future<void> Function() body) async {
  final dir = Directory(
    Directory.systemTemp
        .createTempSync('bb_run_nested_')
        .resolveSymbolicLinksSync(),
  );
  final previous = Directory.current.path;
  Directory.current = dir.path;
  try {
    await body();
  } finally {
    Directory.current = previous;
    dir.deleteSync(recursive: true);
  }
  return dir.path;
}

void main() {
  group('ToolRunner --nested mode, an executor with only execute()', () {
    test('BLDBAS-RUN-75: --nested runs a single-command tool whose executor '
        'implements only execute() on the current directory, once '
        '[2026-11-30]', () async {
      final executor = _ProjectOnly();
      late ToolResult result;
      final dir = await _inTempDir(() async {
        result = await ToolRunner(
          tool: _singleCommandTool,
          output: StringBuffer(),
          executors: {'default': executor},
        ).run(['--nested']);
      });
      expect(result.success, isTrue);
      expect(executor.paths, [dir]);
    });

    test('BLDBAS-RUN-76: --nested runs a command without traversal whose '
        'executor implements only execute() on the current directory '
        '[2026-11-30]', () async {
      final executor = _ProjectOnly();
      late ToolResult result;
      final dir = await _inTempDir(() async {
        result = await ToolRunner(
          tool: _baseTool,
          output: StringBuffer(),
          executors: {'native': executor},
        ).run(['--nested', ':native']);
      });
      expect(result.success, isTrue);
      expect(executor.paths, [dir]);
    });
  });

  group('ToolRunner --dump-definitions', () {
    test('BLDBAS-RUN-25: --dump-definitions outputs YAML and returns success '
        '[2026-02-22]', () async {
      final output = StringBuffer();
      final runner = ToolRunner(tool: _baseTool, output: output);

      final result = await runner.run(['--dump-definitions']);

      expect(result.success, isTrue);
      final yaml = output.toString();
      expect(yaml, contains('name: hosttool'));
      expect(yaml, contains('version: 3.0.0'));
      expect(yaml, contains('description:'));
    });

    test(
      'BLDBAS-RUN-26: --dump-definitions serializes commands [2026-02-22]',
      () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: _baseTool, output: output);

        final result = await runner.run(['--dump-definitions']);

        expect(result.success, isTrue);
        final yaml = output.toString();
        expect(yaml, contains('native'));
        expect(yaml, contains('compile'));
      },
    );

    test('BLDBAS-RUN-27: --dump-definitions takes priority over --help '
        '[2026-02-22]', () async {
      final output = StringBuffer();
      final runner = ToolRunner(tool: _baseTool, output: output);

      final result = await runner.run(['--dump-definitions', '--help']);

      expect(result.success, isTrue);
      final yaml = output.toString();
      // Should be YAML output, not help text
      expect(yaml, contains('name: hosttool'));
    });

    test('BLDBAS-RUN-28: --dump-definitions takes priority over commands '
        '[2026-02-22]', () async {
      final output = StringBuffer();
      final runner = ToolRunner(tool: _baseTool, output: output);

      final result = await runner.run(['--dump-definitions', ':native']);

      expect(result.success, isTrue);
      final yaml = output.toString();
      expect(yaml, contains('name: hosttool'));
    });
  });

  group('ToolRunner --nested mode', () {
    test('BLDBAS-RUN-29: --nested routes command to executeWithoutTraversal '
        '[2026-02-22]', () async {
      final executor = _TrackingExecutor();
      final runner = ToolRunner(
        tool: _baseTool,
        executors: {'native': executor},
      );

      final result = await runner.run(['--nested', ':native']);

      expect(result.success, isTrue);
      expect(executor.calls, contains('no-traversal'));
    });

    test(
      'BLDBAS-RUN-30: --nested shows help when --help also set [2026-02-22]',
      () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: _baseTool, output: output);

        final result = await runner.run(['--nested', '--help']);

        expect(result.success, isTrue);
        expect(output.toString(), contains('hosttool'));
      },
    );

    test('BLDBAS-RUN-31: --nested shows command help for --help with command '
        '[2026-02-22]', () async {
      final output = StringBuffer();
      final runner = ToolRunner(tool: _baseTool, output: output);

      // --help before :native sets global help=true with commands=['native']
      final result = await runner.run(['--nested', '--help', ':native']);

      expect(result.success, isTrue);
      final text = output.toString();
      expect(text, contains(':native'));
      expect(text, contains('A native command'));
    });

    test(
      'BLDBAS-RUN-32: --nested shows version for --version [2026-02-22]',
      () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: _baseTool, output: output);

        final result = await runner.run(['--nested', '--version']);

        expect(result.success, isTrue);
        expect(output.toString(), contains('hosttool v3.0.0'));
      },
    );

    test(
      'BLDBAS-RUN-33: --nested fails for unknown command [2026-02-22]',
      () async {
        final runner = ToolRunner(tool: _baseTool, executors: {});

        final result = await runner.run(['--nested', ':nonexistent']);

        expect(result.success, isFalse);
        expect(result.errorMessage, contains('Unknown command'));
      },
    );

    test(
      'BLDBAS-RUN-34: --nested fails when no command and no default [2026-02-22]',
      () async {
        final runner = ToolRunner(tool: _baseTool, executors: {});

        final result = await runner.run(['--nested']);

        expect(result.success, isFalse);
        expect(result.errorMessage, contains('No command specified'));
      },
    );

    test('BLDBAS-RUN-35: --nested uses default command when available '
        '[2026-02-22]', () async {
      final executor = _TrackingExecutor();
      final runner = ToolRunner(
        tool: _defaultCmdTool,
        executors: {'compile': executor},
      );

      final result = await runner.run(['--nested']);

      expect(result.success, isTrue);
      expect(executor.calls, contains('no-traversal'));
    });

    test('BLDBAS-RUN-36: --nested runs only first command in multi-command '
        '[2026-02-22]', () async {
      final nativeExec = _TrackingExecutor();
      final compileExec = _TrackingExecutor();
      final runner = ToolRunner(
        tool: _baseTool,
        executors: {'native': nativeExec, 'compile': compileExec},
      );

      final result = await runner.run(['--nested', ':native', ':compile']);

      expect(result.success, isTrue);
      expect(nativeExec.calls, contains('no-traversal'));
      // Second command should not be executed in nested mode
      expect(compileExec.calls, isEmpty);
    });

    test('BLDBAS-RUN-37: --nested single-command tool runs default executor '
        '[2026-02-22]', () async {
      final executor = _TrackingExecutor();
      final runner = ToolRunner(
        tool: _singleCommandTool,
        executors: {'default': executor},
      );

      final result = await runner.run(['--nested']);

      expect(result.success, isTrue);
      expect(executor.calls, contains('no-traversal'));
    });

    test('BLDBAS-RUN-38: --nested single-command tool fails without executor '
        '[2026-02-22]', () async {
      final runner = ToolRunner(tool: _singleCommandTool, executors: {});

      final result = await runner.run(['--nested']);

      expect(result.success, isFalse);
      expect(result.errorMessage, contains('No default executor'));
    });

    test('BLDBAS-RUN-39: --nested takes priority over wiring (no lazy wire) '
        '[2026-02-22]', () async {
      // Tool with hasWiring=true but --nested should skip wiring
      final toolWithWiring = _baseTool.copyWith(
        wiringFile: ToolDefinition.kAutoWiringFile,
      );
      final executor = _TrackingExecutor();
      final runner = ToolRunner(
        tool: toolWithWiring,
        executors: {'native': executor},
      );

      // --nested should run directly without attempting wiring
      final result = await runner.run(['--nested', ':native']);

      expect(result.success, isTrue);
      expect(executor.calls, contains('no-traversal'));
    });
  });

  group('ToolRunner _findExecutor', () {
    test('BLDBAS-RUN-40: Finds native executor [2026-02-22]', () async {
      final executor = _TrackingExecutor();
      final runner = ToolRunner(
        tool: _baseTool,
        executors: {'native': executor},
      );

      final result = await runner.run([':native']);

      expect(result.success, isTrue);
      expect(executor.calls, contains('no-traversal'));
    });

    test(
      'BLDBAS-RUN-41: Returns error when executor not found [2026-02-22]',
      () async {
        final runner = ToolRunner(tool: _baseTool, executors: {});

        final result = await runner.run([':native']);

        expect(result.success, isFalse);
      },
    );
  });

  group('ToolRunner help routing', () {
    test(
      'BLDBAS-RUN-42: --help shows tool help with command list [2026-02-22]',
      () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: _baseTool, output: output);

        final result = await runner.run(['--help']);

        expect(result.success, isTrue);
        final text = output.toString();
        expect(text, contains('hosttool'));
        expect(text, contains(':native'));
        expect(text, contains(':compile'));
      },
    );

    test(
      'BLDBAS-RUN-43: :command --help shows command help [2026-02-22]',
      () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: _baseTool, output: output);

        final result = await runner.run([':native', '--help']);

        expect(result.success, isTrue);
        final text = output.toString();
        expect(text, contains(':native'));
        expect(text, contains('A native command'));
      },
    );

    test(
      'BLDBAS-RUN-44: help for unknown command shows error [2026-02-22]',
      () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: _baseTool, output: output);

        final result = await runner.run(['--help', ':nonexistent']);

        expect(result.success, isFalse);
        expect(output.toString(), contains('Unknown command'));
      },
    );
  });
}
