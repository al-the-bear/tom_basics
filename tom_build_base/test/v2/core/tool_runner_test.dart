import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

/// Test tool definition for use in tests.
const testTool = ToolDefinition(
  name: 'testtool',
  description: 'Test tool for testing',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.projectTool,
  globalOptions: [
    OptionDefinition.flag(name: 'verbose', abbr: 'v', description: 'Verbose'),
    OptionDefinition.flag(name: 'dry-run', description: 'Dry run'),
  ],
  commands: [
    CommandDefinition(
      name: 'simple',
      description: 'Simple command',
      requiresTraversal: false,
    ),
    CommandDefinition(
      name: 'traverse',
      description: 'Traverse command',
      requiresTraversal: true,
      supportsProjectTraversal: true,
    ),
    CommandDefinition(
      name: 'hidden',
      description: 'Hidden command',
      hidden: true,
    ),
    CommandDefinition(
      name: 'alias',
      description: 'Command with aliases',
      aliases: ['a', 'al'],
    ),
  ],
  helpFooter: 'Test footer',
);

/// Test executor that tracks calls.
class TrackingExecutor extends CommandExecutor {
  final List<String> calls = [];
  bool shouldSucceed;

  TrackingExecutor({this.shouldSucceed = true});

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    calls.add(context.path);
    if (shouldSucceed) {
      return ItemResult.success(path: context.path, name: context.name);
    } else {
      return ItemResult.failure(
        path: context.path,
        name: context.name,
        error: 'Test failure',
      );
    }
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    calls.add('no-traversal');
    return const ToolResult.success();
  }
}

void main() {
  group('ItemResult', () {
    group('constructor', () {
      test(
        'BLDBAS-RUN-1: Creates result with required fields [2026-02-12]',
        () {
          const result = ItemResult(path: '/test', name: 'test');

          expect(result.path, equals('/test'));
          expect(result.name, equals('test'));
          expect(result.success, isTrue);
          expect(result.message, isNull);
          expect(result.error, isNull);
        },
      );

      test('BLDBAS-RUN-2: Creates result with all fields [2026-02-12]', () {
        const result = ItemResult(
          path: '/test',
          name: 'test',
          success: false,
          message: 'info',
          error: 'failed',
        );

        expect(result.success, isFalse);
        expect(result.message, equals('info'));
        expect(result.error, equals('failed'));
      });
    });

    group('success factory', () {
      test('BLDBAS-RUN-3: Creates success result [2026-02-12]', () {
        const result = ItemResult.success(
          path: '/test',
          name: 'test',
          message: 'OK',
        );

        expect(result.success, isTrue);
        expect(result.error, isNull);
        expect(result.message, equals('OK'));
      });
    });

    group('failure factory', () {
      test('BLDBAS-RUN-4: Creates failure result [2026-02-12]', () {
        const result = ItemResult.failure(
          path: '/test',
          name: 'test',
          error: 'Something went wrong',
        );

        expect(result.success, isFalse);
        expect(result.error, equals('Something went wrong'));
        expect(result.message, isNull);
      });
    });
  });

  group('ToolResult', () {
    group('constructor', () {
      test('BLDBAS-RUN-5: Creates result with defaults [2026-02-12]', () {
        const result = ToolResult();

        expect(result.success, isTrue);
        expect(result.processedCount, equals(0));
        expect(result.failedCount, equals(0));
        expect(result.errorMessage, isNull);
        expect(result.itemResults, isEmpty);
      });

      test('BLDBAS-RUN-6: Creates result with all fields [2026-02-12]', () {
        const result = ToolResult(
          success: false,
          processedCount: 5,
          failedCount: 2,
          errorMessage: 'Some failed',
          itemResults: [],
        );

        expect(result.success, isFalse);
        expect(result.processedCount, equals(5));
        expect(result.failedCount, equals(2));
        expect(result.errorMessage, equals('Some failed'));
      });
    });

    group('success factory', () {
      test('BLDBAS-RUN-7: Creates success result [2026-02-12]', () {
        const result = ToolResult.success(processedCount: 3);

        expect(result.success, isTrue);
        expect(result.processedCount, equals(3));
        expect(result.failedCount, equals(0));
        expect(result.errorMessage, isNull);
      });

      test('BLDBAS-RUN-8: Creates success with item results [2026-02-12]', () {
        const items = [
          ItemResult.success(path: '/a', name: 'a'),
          ItemResult.success(path: '/b', name: 'b'),
        ];
        const result = ToolResult.success(itemResults: items);

        expect(result.itemResults, hasLength(2));
      });
    });

    group('failure factory', () {
      test('BLDBAS-RUN-9: Creates failure result [2026-02-12]', () {
        const result = ToolResult.failure('Something went wrong');

        expect(result.success, isFalse);
        expect(result.errorMessage, equals('Something went wrong'));
        expect(result.processedCount, equals(0));
        expect(result.failedCount, equals(0));
      });
    });

    group('fromItems factory', () {
      test(
        'BLDBAS-RUN-10: Creates result from all successful items [2026-02-12]',
        () {
          final result = ToolResult.fromItems([
            const ItemResult.success(path: '/a', name: 'a'),
            const ItemResult.success(path: '/b', name: 'b'),
            const ItemResult.success(path: '/c', name: 'c'),
          ]);

          expect(result.success, isTrue);
          expect(result.processedCount, equals(3));
          expect(result.failedCount, equals(0));
        },
      );

      test('BLDBAS-RUN-11: Creates result from mixed items [2026-02-12]', () {
        final result = ToolResult.fromItems([
          const ItemResult.success(path: '/a', name: 'a'),
          const ItemResult.failure(path: '/b', name: 'b', error: 'err'),
          const ItemResult.success(path: '/c', name: 'c'),
        ]);

        expect(result.success, isFalse);
        expect(result.processedCount, equals(3));
        expect(result.failedCount, equals(1));
      });

      test(
        'BLDBAS-RUN-12: Creates result from all failed items [2026-02-12]',
        () {
          final result = ToolResult.fromItems([
            const ItemResult.failure(path: '/a', name: 'a', error: 'err'),
            const ItemResult.failure(path: '/b', name: 'b', error: 'err'),
          ]);

          expect(result.success, isFalse);
          expect(result.processedCount, equals(2));
          expect(result.failedCount, equals(2));
        },
      );

      test('BLDBAS-RUN-13: Creates result from empty items [2026-02-12]', () {
        final result = ToolResult.fromItems([]);

        expect(result.success, isTrue);
        expect(result.processedCount, equals(0));
        expect(result.failedCount, equals(0));
      });
    });
  });

  group('ToolRunner', () {
    group('constructor', () {
      test(
        'BLDBAS-RUN-14: Creates runner with required fields [2026-02-12]',
        () {
          final runner = ToolRunner(tool: testTool);

          expect(runner.tool, equals(testTool));
          expect(runner.executors, isEmpty);
          expect(runner.verbose, isTrue);
        },
      );

      test('BLDBAS-RUN-15: Creates runner with executors [2026-02-12]', () {
        final executor = TrackingExecutor();
        final runner = ToolRunner(
          tool: testTool,
          executors: {'simple': executor},
        );

        expect(runner.executors['simple'], equals(executor));
      });
    });

    group('run', () {
      test('BLDBAS-RUN-16: Shows tool help for --help [2026-02-12]', () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: testTool, output: output);

        final result = await runner.run(['--help']);

        expect(result.success, isTrue);
        expect(output.toString(), contains('testtool'));
        expect(output.toString(), contains('Test tool for testing'));
      });

      test('BLDBAS-RUN-17: Shows version for --version [2026-02-12]', () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: testTool, output: output);

        final result = await runner.run(['--version']);

        expect(result.success, isTrue);
        expect(output.toString(), contains('1.0.0'));
      });

      test('BLDBAS-RUN-17-B: the version banner names the copy that answered, on a '
          'second line [2026-09-18] (PASS)', () async {
        // SCE8. The FIRST line is held byte-identical because things parse it;
        // the origin goes beneath. A version alone cannot tell a working tree
        // carrying an unpublished fix from a pub-cache copy or a binary on
        // PATH out of another clone, and SCC70 discarded a regeneration batch
        // over exactly that ambiguity.
        final output = StringBuffer();
        final runner = ToolRunner(tool: testTool, output: output);

        final result = await runner.run(['--version']);

        expect(result.success, isTrue);
        final lines = output.toString().trim().split('\n');
        expect(lines, hasLength(2));
        expect(lines.first, 'testtool v1.0.0');
        // Running under `dart test`, so this run is a source run by
        // construction — which is also the half a compiled binary cannot
        // exercise from here.
        //
        // NOT asserted to end in `.dart`, which is what this expected first
        // and got wrong: under the test harness the entry point is a kernel
        // file in a temp directory (`…/dart_test.kernel.XXX/test.dart_1.dill`).
        // That is the right answer — the line reports the entry point the
        // RUNTIME was given, whatever form it takes — and it is worth knowing
        // that a snapshot or a `.dill` is a shape a reader will meet.
        expect(lines[1], startsWith('source: '));
        expect(lines[1].substring('source: '.length), isNotEmpty);
      });

      test(
        'BLDBAS-RUN-59: Emits bash completion for --completion bash [2026-07-05]',
        () async {
          final output = StringBuffer();
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run(['--completion', 'bash']);

          expect(result.success, isTrue);
          final script = output.toString();
          expect(script, contains('# Bash completion for testtool'));
          expect(
            script,
            contains('complete -F _testtool_completions testtool'),
          );
          // Reflects the tool's actual commands/options.
          expect(script, contains(':simple'));
          expect(script, contains('--verbose'));
        },
      );

      test(
        'BLDBAS-RUN-60: Emits zsh completion for --completion=zsh [2026-07-05]',
        () async {
          final output = StringBuffer();
          final runner = ToolRunner(tool: testTool, output: output);

          // `=`-joined value form.
          final result = await runner.run(['--completion=zsh']);

          expect(result.success, isTrue);
          final script = output.toString();
          expect(script, contains('#compdef testtool'));
          expect(script, contains(':simple:'));
        },
      );

      test(
        'BLDBAS-RUN-61: Emits fish completion for --completion fish [2026-07-05]',
        () async {
          final output = StringBuffer();
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run(['--completion', 'fish']);

          expect(result.success, isTrue);
          final script = output.toString();
          expect(script, contains('# Fish completion for testtool'));
          expect(script, contains('complete -c testtool'));
        },
      );

      test('BLDBAS-RUN-62: Fails with non-zero for unknown --completion shell '
          '[2026-07-05]', () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: testTool, output: output);

        final result = await runner.run(['--completion', 'powershell']);

        expect(result.success, isFalse);
        expect(output.toString(), contains('unknown shell'));
        expect(output.toString(), contains('bash, zsh, fish'));
      });

      test(
        'BLDBAS-RUN-18: Shows command help for :command --help [2026-02-12]',
        () async {
          final output = StringBuffer();
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run([':simple', '--help']);

          expect(result.success, isTrue);
          expect(output.toString(), contains(':simple'));
          expect(output.toString(), contains('Simple command'));
        },
      );

      test('BLDBAS-RUN-19: Finds command by alias [2026-02-12]', () async {
        final output = StringBuffer();
        final executor = TrackingExecutor();
        final runner = ToolRunner(
          tool: testTool,
          executors: {'alias': executor},
          output: output,
        );

        // Using alias 'a' should find command 'alias'
        final result = await runner.run([':a', '--help']);

        expect(result.success, isTrue);
        expect(output.toString(), contains(':alias'));
      });

      test(
        'BLDBAS-RUN-20: Returns error for unknown command [2026-02-12]',
        () async {
          final output = StringBuffer();
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run([':unknown']);

          expect(result.success, isFalse);
          expect(output.toString(), contains('Unknown command'));
        },
      );

      test(
        'BLDBAS-RUN-21: Shows usage when no command specified [2026-02-12]',
        () async {
          final output = StringBuffer();
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run([]);

          expect(result.success, isFalse);
          expect(output.toString(), contains('No command specified'));
        },
      );

      test(
        'BLDBAS-RUN-22: Executes command without traversal [2026-02-12]',
        () async {
          final executor = TrackingExecutor();
          final runner = ToolRunner(
            tool: testTool,
            executors: {'simple': executor},
          );

          final result = await runner.run([':simple']);

          expect(result.success, isTrue);
          expect(executor.calls, contains('no-traversal'));
        },
      );

      test(
        'BLDBAS-RUN-23: Returns error when no executor for command [2026-02-12]',
        () async {
          final runner = ToolRunner(tool: testTool, executors: {});

          final result = await runner.run([':traverse']);

          expect(result.success, isFalse);
        },
      );

      test('BLDBAS-RUN-55: Multi-command traversal runs folder-by-folder '
          '[2026-03-04]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_order_');
        final previousCwd = Directory.current.path;
        try {
          final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
          File('${projectA.path}/pubspec.yaml').writeAsStringSync(
            'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );

          final projectB = Directory('${tempRoot.path}/b_proj')..createSync();
          File('${projectB.path}/pubspec.yaml').writeAsStringSync(
            'name: b_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );

          final orderLog = <String>[];
          final runner = ToolRunner(
            tool: _twoTraversalCommandsTool,
            verbose: false,
            executors: {
              'first': _OrderTrackingExecutor('first', orderLog),
              'second': _OrderTrackingExecutor('second', orderLog),
            },
          );

          Directory.current = tempRoot.path;

          final result = await runner.run([
            '-r',
            '--root',
            tempRoot.path,
            '--scan',
            '.',
            ':first',
            ':second',
          ]);

          expect(result.success, isTrue);
          expect(orderLog.length, equals(4));

          for (var i = 0; i < orderLog.length; i += 2) {
            final first = orderLog[i].split('|');
            final second = orderLog[i + 1].split('|');
            expect(first[0], equals(second[0]));
            expect(first[1], equals('first'));
            expect(second[1], equals('second'));
          }

          final folders = orderLog
              .map((entry) => entry.split('|').first)
              .toSet();
          expect(folders.length, equals(2));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-86: a command with devDependencyOrder visits a dev '
          'dependency first; a plain command keeps the dependency order '
          '[2027-01-02]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_devorder_');
        final previousCwd = Directory.current.path;
        try {
          // a_proj's tests need z_proj: alphabetical order would be a, z.
          Directory('${tempRoot.path}/a_proj').createSync();
          File('${tempRoot.path}/a_proj/pubspec.yaml').writeAsStringSync(
            'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n'
            'dev_dependencies:\n  z_proj: ^1.0.0\n',
          );
          Directory('${tempRoot.path}/z_proj').createSync();
          File('${tempRoot.path}/z_proj/pubspec.yaml').writeAsStringSync(
            'name: z_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );
          Directory.current = tempRoot.path;
          Future<List<String>> order(List<String> commands) async {
            final log = <String>[];
            final runner = ToolRunner(
              tool: _devOrderTool,
              verbose: false,
              executors: {
                'plain': _OrderTrackingExecutor('plain', log),
                'devfirst': _OrderTrackingExecutor('devfirst', log),
              },
            );
            final result = await runner.run([
              '--root',
              tempRoot.path,
              '--scan',
              '.',
              '-r',
              ...commands,
            ]);
            expect(result.success, isTrue);
            return [for (final e in log) e.split('|').first];
          }

          expect(await order([':plain']), ['a_proj', 'z_proj']);
          expect(await order([':devfirst']), ['z_proj', 'a_proj']);
          // In a run with both, the order the dev-first command asks for.
          expect(await order([':plain', ':devfirst']), [
            'z_proj',
            'z_proj',
            'a_proj',
            'a_proj',
          ]);
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      // AC2: the --project path guards (within-root + existence) must also
      // cover a --project placed AFTER the command name, which lands in the
      // per-command args rather than the global projectPatterns.
      test('BLDBAS-RUN-63: per-command --project non-existent path is rejected '
          '[2026-07-05]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_pcguard_');
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
          File('${projectA.path}/pubspec.yaml').writeAsStringSync(
            'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );

          final executor = TrackingExecutor();
          final runner = ToolRunner(
            tool: testTool,
            output: output,
            executors: {'traverse': executor},
          );

          Directory.current = tempRoot.path;
          final result = await runner.run([
            '--root',
            tempRoot.path,
            ':traverse',
            '--project',
            'sub/nonexistent',
          ]);

          expect(
            result.success,
            isFalse,
            reason: 'a non-existent per-command --project path must fail',
          );
          expect(output.toString().toLowerCase(), contains('not found'));
          expect(
            executor.calls,
            isEmpty,
            reason: 'traversal must not run when the guard rejects the path',
          );
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-64: per-command --project absolute path outside root is '
          'rejected [2026-07-05]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_pcguard_');
        final outsideDir = await Directory.systemTemp.createTemp('bb_outside_');
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
          File('${projectA.path}/pubspec.yaml').writeAsStringSync(
            'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );

          final executor = TrackingExecutor();
          final runner = ToolRunner(
            tool: testTool,
            output: output,
            executors: {'traverse': executor},
          );

          Directory.current = tempRoot.path;
          final result = await runner.run([
            '--root',
            tempRoot.path,
            ':traverse',
            '--project',
            outsideDir.path, // absolute path outside the workspace root
          ]);

          expect(
            result.success,
            isFalse,
            reason: 'an out-of-root per-command --project must fail',
          );
          expect(output.toString().toLowerCase(), contains('outside'));
          expect(executor.calls, isEmpty);
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
          if (outsideDir.existsSync()) {
            await outsideDir.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-65: valid per-command --project name is accepted and '
          'filters traversal [2026-07-05]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_pcguard_');
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
          File('${projectA.path}/pubspec.yaml').writeAsStringSync(
            'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );
          final projectB = Directory('${tempRoot.path}/b_proj')..createSync();
          File('${projectB.path}/pubspec.yaml').writeAsStringSync(
            'name: b_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );

          final orderLog = <String>[];
          final runner = ToolRunner(
            tool: _twoTraversalCommandsTool,
            output: output,
            executors: {
              'first': _OrderTrackingExecutor('first', orderLog),
              'second': _OrderTrackingExecutor('second', orderLog),
            },
          );

          Directory.current = tempRoot.path;
          final result = await runner.run([
            '-r',
            '--root',
            tempRoot.path,
            '--scan',
            '.',
            ':first',
            '--project',
            'a_proj',
          ]);

          expect(
            result.success,
            isTrue,
            reason: 'a valid per-command --project must not be rejected',
          );
          expect(
            orderLog.any((e) => e.startsWith('a_proj|')),
            isTrue,
            reason: 'traversal should run on the selected project a_proj',
          );
          expect(
            orderLog.any((e) => e.startsWith('b_proj|')),
            isFalse,
            reason: 'per-command --project must still filter traversal',
          );
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test(
        'BLDBAS-RUN-66: per-command --project guard also fires in multi-command '
        'traversal [2026-07-05]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp('bb_pcguard_');
          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
            File('${projectA.path}/pubspec.yaml').writeAsStringSync(
              'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
            );

            final orderLog = <String>[];
            final runner = ToolRunner(
              tool: _twoTraversalCommandsTool,
              output: output,
              executors: {
                'first': _OrderTrackingExecutor('first', orderLog),
                'second': _OrderTrackingExecutor('second', orderLog),
              },
            );

            Directory.current = tempRoot.path;
            final result = await runner.run([
              '-r',
              '--root',
              tempRoot.path,
              '--scan',
              '.',
              ':first',
              ':second',
              '--project',
              'sub/nonexistent',
            ]);

            expect(
              result.success,
              isFalse,
              reason: 'the multi-command guard must reject the bad path too',
            );
            expect(output.toString().toLowerCase(), contains('not found'));
            expect(orderLog, isEmpty);
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      // ----------------------------------------------------------------
      // tccc4 — a --project selector that matches nothing is a user error.
      //
      // The path guards above (BLDBAS-RUN-63/64) catch two *shapes* of mistake:
      // an out-of-workspace absolute path, and a non-glob path that does not
      // exist. They cannot catch the general case, because a selector is not
      // only a path — it is also an id, a name, or a glob, and those three
      // are exempt from the existence check by design (a glob "may match
      // zero"). The result was that every other way of mistyping a selector
      // produced a silent, successful no-op: nothing generated, nothing
      // printed, exit 0 — indistinguishable from a run that did its job.
      //
      // These tests pin the general rule instead of the shapes: whatever the
      // selector's form, if it matches no scanned project the run fails and
      // names it. `--allow-empty` is the deliberate opt-out.
      // ----------------------------------------------------------------

      test(
        'BLDBAS-RUN-69: a --project name matching no project fails and names '
        'the selector [2026-08-04]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp('bb_nomatch_');
          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
            File('${projectA.path}/pubspec.yaml').writeAsStringSync(
              'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
            );

            final orderLog = <String>[];
            final runner = ToolRunner(
              tool: _twoTraversalCommandsTool,
              output: output,
              executors: {
                'first': _OrderTrackingExecutor('first', orderLog),
                'second': _OrderTrackingExecutor('second', orderLog),
              },
            );

            Directory.current = tempRoot.path;
            final result = await runner.run([
              '-r',
              '--root',
              tempRoot.path,
              '--scan',
              '.',
              '--project',
              'typo_proj',
              ':first',
            ]);

            expect(
              result.success,
              isFalse,
              reason: 'a selector that matches nothing is a typo, not a no-op',
            );
            expect(
              output.toString(),
              contains('typo_proj'),
              reason: 'the message must name the offending selector',
            );
            expect(
              orderLog,
              isEmpty,
              reason: 'nothing should run when the selection is a mistake',
            );
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test(
        'BLDBAS-RUN-70: a --project glob matching no project fails, which the '
        'existence guard cannot catch [2026-08-04]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp('bb_nomatch_');
          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
            File('${projectA.path}/pubspec.yaml').writeAsStringSync(
              'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
            );

            final orderLog = <String>[];
            final runner = ToolRunner(
              tool: _twoTraversalCommandsTool,
              output: output,
              executors: {
                'first': _OrderTrackingExecutor('first', orderLog),
                'second': _OrderTrackingExecutor('second', orderLog),
              },
            );

            Directory.current = tempRoot.path;
            final result = await runner.run([
              '-r',
              '--root',
              tempRoot.path,
              '--scan',
              '.',
              '--project',
              './*',
              ':first',
            ]);

            expect(
              result.success,
              isFalse,
              reason:
                  "'./*' is the form the CLI guide documented; it selects "
                  'nothing and must say so',
            );
            expect(orderLog, isEmpty);
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test(
        'BLDBAS-RUN-71: one bad selector among good ones still fails, and only '
        'the bad one is named [2026-08-04]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp('bb_nomatch_');
          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
            File('${projectA.path}/pubspec.yaml').writeAsStringSync(
              'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
            );

            final orderLog = <String>[];
            final runner = ToolRunner(
              tool: _twoTraversalCommandsTool,
              output: output,
              executors: {
                'first': _OrderTrackingExecutor('first', orderLog),
                'second': _OrderTrackingExecutor('second', orderLog),
              },
            );

            Directory.current = tempRoot.path;
            final result = await runner.run([
              '-r',
              '--root',
              tempRoot.path,
              '--scan',
              '.',
              '--project',
              'a_proj',
              '--project',
              'typo_proj',
              ':first',
            ]);

            // A typo hidden inside a list is *more* silent than a lone one: the
            // run does real work, so nothing looks wrong.
            expect(result.success, isFalse);
            expect(output.toString(), contains('typo_proj'));
            expect(
              output.toString(),
              isNot(contains('a_proj')),
              reason: 'a selector that did match must not be blamed',
            );
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test('BLDBAS-RUN-72: --allow-empty restores the old permissive behaviour '
          '[2026-08-04]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_nomatch_');
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
          File('${projectA.path}/pubspec.yaml').writeAsStringSync(
            'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );

          final orderLog = <String>[];
          final runner = ToolRunner(
            tool: _twoTraversalCommandsTool,
            output: output,
            executors: {
              'first': _OrderTrackingExecutor('first', orderLog),
              'second': _OrderTrackingExecutor('second', orderLog),
            },
          );

          Directory.current = tempRoot.path;
          final result = await runner.run([
            '-r',
            '--root',
            tempRoot.path,
            '--scan',
            '.',
            '--allow-empty',
            '--project',
            'a_proj',
            '--project',
            'typo_proj',
            ':first',
          ]);

          expect(
            result.success,
            isTrue,
            reason:
                'a shared script may legitimately use an "if present" '
                'selector across differing workspaces',
          );
          expect(
            orderLog.any((e) => e.startsWith('a_proj|')),
            isTrue,
            reason: 'the matching selector must still do its work',
          );
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test(
        'BLDBAS-RUN-73: a per-command --project matching no project fails too '
        '[2026-08-04]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp('bb_nomatch_');
          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
            File('${projectA.path}/pubspec.yaml').writeAsStringSync(
              'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
            );

            final orderLog = <String>[];
            final runner = ToolRunner(
              tool: _twoTraversalCommandsTool,
              output: output,
              executors: {
                'first': _OrderTrackingExecutor('first', orderLog),
                'second': _OrderTrackingExecutor('second', orderLog),
              },
            );

            Directory.current = tempRoot.path;
            final result = await runner.run([
              '-r',
              '--root',
              tempRoot.path,
              '--scan',
              '.',
              ':first',
              '--project',
              'typo_proj',
            ]);

            expect(
              result.success,
              isFalse,
              reason: 'the same silence, one flag position away',
            );
            expect(output.toString(), contains('typo_proj'));
            expect(orderLog, isEmpty);
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test('BLDBAS-RUN-74: a selector that matches but is then excluded is not '
          'reported as unmatched [2026-08-04]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_nomatch_');
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          final projectA = Directory('${tempRoot.path}/a_proj')..createSync();
          File('${projectA.path}/pubspec.yaml').writeAsStringSync(
            'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
          );

          final orderLog = <String>[];
          final runner = ToolRunner(
            tool: _twoTraversalCommandsTool,
            output: output,
            executors: {
              'first': _OrderTrackingExecutor('first', orderLog),
              'second': _OrderTrackingExecutor('second', orderLog),
            },
          );

          Directory.current = tempRoot.path;
          final result = await runner.run([
            '-r',
            '--root',
            tempRoot.path,
            '--scan',
            '.',
            '--project',
            'a_proj',
            '--exclude-projects',
            'a_proj',
            ':first',
          ]);

          // "Select A, then exclude A" is a coherent (if useless) request, and
          // the selector is not mistyped — it names a project that exists. The
          // audit is about typos, so it must look at what was *scanned*, not
          // at what survived the other filters.
          expect(result.success, isTrue);
          expect(orderLog, isEmpty);
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-77: help skips env checks for fast startup '
          '[2026-03-11]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_help_checks_',
        );
        final workspace = _workspace(tempRoot);
        final master = File('${workspace.path}/testtool_master.yaml');
        master.writeAsStringSync('''
required-environment:
  setup:
    instructions: Please run "testtool setup".
  env-variables:
    - name: TESTTOOL_REQUIRED
      warning: Missing TESTTOOL_REQUIRED
''');

        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = workspace.path;
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run(['--help']);

          expect(result.success, isTrue);
          expect(output.toString(), isNot(contains('Environment warnings:')));
          expect(
            output.toString(),
            isNot(contains('Missing TESTTOOL_REQUIRED')),
          );
          expect(output.toString(), contains('**Usage**'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-40-B: --verbose prints startup timing lines '
          '[2026-03-11]', () async {
        final output = StringBuffer();
        final runner = ToolRunner(tool: testTool, output: output);

        final result = await runner.run(['--help', '--verbose']);

        expect(result.success, isTrue);
        expect(
          output.toString(),
          contains('[startup] Load macros + expand args:'),
        );
        expect(
          output.toString(),
          contains('[startup] Normalize + parse args:'),
        );
      });

      test('BLDBAS-RUN-78: a regular run stops on a required-environment error '
          'and says how to fix it [2026-11-16]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_run_checks_',
        );
        final workspace = _workspace(tempRoot);
        final master = File('${workspace.path}/testtool_master.yaml');
        master.writeAsStringSync('''
required-environment:
  setup:
    instructions: Please run "testtool setup".
  env-variables:
    - name: TESTTOOL_REQUIRED_RUN
      error: Missing TESTTOOL_REQUIRED_RUN
''');

        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = workspace.path;
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run([':simple']);

          expect(result.success, isFalse);
          expect(result.errorMessage, 'Installation requirements not met');
          expect(output.toString(), contains('Missing TESTTOOL_REQUIRED_RUN'));
          expect(output.toString(), contains('How to fix:'));
          expect(output.toString(), contains('Please run "testtool setup".'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-79: doctor warnings print setup instructions '
          '[2026-02-28]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_doctor_checks_',
        );
        final workspace = _workspace(tempRoot);
        final master = File('${workspace.path}/testtool_master.yaml');
        master.writeAsStringSync('''
required-environment:
  setup:
    instructions: Please run "testtool setup".
  env-variables:
    - name: TESTTOOL_REQUIRED_DOCTOR
      warning: Missing TESTTOOL_REQUIRED_DOCTOR
''');

        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = workspace.path;
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run(['doctor']);

          expect(result.success, isTrue);
          expect(output.toString(), contains('Environment warnings:'));
          expect(
            output.toString(),
            contains('Missing TESTTOOL_REQUIRED_DOCTOR'),
          );
          expect(output.toString(), isNot(contains('Setup instructions:')));
          expect(output.toString(), contains('Doctor check passed.'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-80: ToolRunner dispatches pipeline invocation '
          '[2026-02-28]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_pipe_run_');
        final workspace = _workspace(tempRoot);
        final master = File('${workspace.path}/testtool_master.yaml');
        master.writeAsStringSync('''
required-environment:
  pipelines:
    ci:
      executable: true
      core:
        - commands:
          - print ci
''');

        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = workspace.path;
          // A tool must declare a dry-run mode to be asked for one; buildkit,
          // the real pipeline tool, sets `dryRun: true`. `testTool` is built on
          // `NavigationFeatures.projectTool`, which does not.
          final runner = ToolRunner(
            tool: testTool.copyWith(
              features: const NavigationFeatures(dryRun: true),
            ),
            output: output,
          );

          final result = await runner.run(['--dry-run', 'ci']);

          expect(result.success, isTrue);
          expect(output.toString(), contains('ci'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-81: ToolRunner hands a pipeline\'s handler command '
          'to its pipelineStepHandlers [2026-12-22]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_pipe_hdl_');
        final workspace = _workspace(tempRoot);
        File('${workspace.path}/testtool_master.yaml').writeAsStringSync('''
pipelines:
  ci:
    executable: true
    core:
      - commands:
        - d4rt tool/steps/a.dart
''');
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        final bodies = <String>[];
        try {
          Directory.current = workspace.path;
          final runner = ToolRunner(
            tool: testTool,
            output: output,
            pipelineStepHandlers: {
              'd4rt': (r) async {
                bodies.add(r.body);
                return true;
              },
            },
          );
          final result = await runner.run(['ci']);
          expect(result.success, isTrue, reason: output.toString());
          expect(bodies, ['tool/steps/a.dart']);
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-84: inside a project, `testtool <name>` runs the '
          'project\'s own pipeline in its folder, before a workspace one of '
          'the same name [2026-12-25]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_pipe_prj_');
        final workspace = _workspace(tempRoot);
        File('${workspace.path}/testtool_master.yaml').writeAsStringSync('''
pipelines:
  ci: {core: [{commands: [shell echo ws > ws.txt]}]}
  other: {core: [{commands: [shell echo other > other.txt]}]}
''');
        final project = Directory('${workspace.path}/app')..createSync();
        File('${project.path}/testtool.yaml').writeAsStringSync('''
pipelines:
  ci:
    core:
      - commands:
        - shell echo project > project.txt
        - d4rt tool/steps/a.dart
''');
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        final dirs = <String>[];
        try {
          Directory.current = project.path;
          final runner = ToolRunner(
            tool: testTool,
            output: output,
            pipelineStepHandlers: {
              'd4rt': (r) async {
                dirs.add(r.workspaceDir);
                return true;
              },
            },
          );
          expect(
            (await runner.run(['ci'])).success,
            isTrue,
            reason: output.toString(),
          );
          expect(File('${project.path}/project.txt').existsSync(), isTrue);
          expect(File('${workspace.path}/ws.txt').existsSync(), isFalse);
          expect(dirs.map((d) => Directory(d).resolveSymbolicLinksSync()), [
            project.resolveSymbolicLinksSync(),
          ]);
          // A name the project does not define is the workspace's.
          expect((await runner.run(['other'])).success, isTrue);
          expect(File('${workspace.path}/other.txt').existsSync(), isTrue);
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-85: --list names the project\'s pipelines beside the '
          'workspace\'s [2026-12-25]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_pipe_lst_');
        final workspace = _workspace(tempRoot);
        File('${workspace.path}/testtool_master.yaml').writeAsStringSync(
          'pipelines:\n  ci: {core: [{commands: [print ci]}]}\n',
        );
        final project = Directory('${workspace.path}/app')..createSync();
        File('${project.path}/testtool.yaml').writeAsStringSync(
          'pipelines:\n  bundle: {core: [{commands: [print b]}]}\n',
        );
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = project.path;
          final runner = ToolRunner(tool: testTool, output: output);
          expect((await runner.run(['--list'])).success, isTrue);
          expect(output.toString(), contains('Pipelines:\n  ci'));
          expect(output.toString(), contains('Pipelines of this project ('));
          expect(output.toString(), contains('  bundle'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test(
        'BLDBAS-RUN-58: pipeline rejects unprefixed unknown command on stdout '
        '[2026-06-29]',
        () async {
          // SEC_CMD01: a pipeline whose command is neither a built-in tool
          // command nor a shell/stdin/print command (e.g. "rm -rf /") must be
          // rejected with a clear message on stdout and a non-zero result —
          // never escape as an unhandled exception to stderr.
          final tempRoot = await Directory.systemTemp.createTemp(
            'bb_pipe_unknown_',
          );
          final workspace = _workspace(tempRoot);
          final master = File('${workspace.path}/testtool_master.yaml');
          master.writeAsStringSync('''
required-environment:
  pipelines:
    test-malicious:
      executable: true
      core:
        - commands:
          - "rm -rf /"
''');

          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            Directory.current = workspace.path;
            final runner = ToolRunner(tool: testTool, output: output);

            final result = await runner.run(['test-malicious']);

            expect(result.success, isFalse);
            final out = output.toString();
            expect(out, contains('Unknown command'));
            expect(out, contains('Only built-in'));
            expect(out, contains('rm -rf /'));
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test('BLDBAS-RUN-81: macro/macros runtime built-ins work when eligible '
          '[2026-02-28]', () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_macro_');
        final workspace = _workspace(tempRoot);
        File('${workspace.path}/testtool_master.yaml')
          ..createSync()
          ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = workspace.path;
          final runner = ToolRunner(tool: testTool, output: output);

          final add = await runner.run([':macro', 'x=:simple']);
          expect(add.success, isTrue);

          output.clear();
          final list = await runner.run([':macros']);
          expect(list.success, isTrue);
          expect(output.toString(), contains('x=:simple'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test(
        'BLDBAS-RUN-42-B: macros defined in one ToolRunner instance persist and '
        'are visible in a fresh instance (simulating separate buildkit calls) '
        '[2026-03-01]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp(
            'bb_macro_persist_',
          );
          final workspace = _workspace(tempRoot);
          File('${workspace.path}/testtool_master.yaml')
            ..createSync()
            ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

          final previousCwd = Directory.current.path;
          try {
            Directory.current = workspace.path;

            // First "invocation" — defines the macro
            {
              final output = StringBuffer();
              final runner1 = ToolRunner(tool: testTool, output: output);
              final add = await runner1.run([
                ':macro',
                'vc=:v',
                r'$1',
                ':comp',
                r'$2',
              ]);
              expect(add.success, isTrue);
              expect(
                output.toString(),
                contains(r'Added macro: vc: :v $1 :comp $2'),
              );
            }

            // Second "invocation" — fresh ToolRunner, must see the macro
            {
              final output = StringBuffer();
              final runner2 = ToolRunner(tool: testTool, output: output);
              final list = await runner2.run([':macros']);
              expect(list.success, isTrue);
              expect(
                output.toString(),
                allOf(
                  isNot(contains('No macros defined')),
                  contains(r'vc=:v $1 :comp $2'),
                ),
              );
            }

            // Third "invocation" — unmacro, then fourth should see it gone
            {
              final output = StringBuffer();
              final runner3 = ToolRunner(tool: testTool, output: output);
              final remove = await runner3.run([':unmacro', 'vc']);
              expect(remove.success, isTrue);
            }

            // Fourth "invocation" — should be empty again
            {
              final output = StringBuffer();
              final runner4 = ToolRunner(tool: testTool, output: output);
              final list = await runner4.run([':macros']);
              expect(list.success, isTrue);
              expect(output.toString(), contains('No macros defined'));
            }
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test(
        'BLDBAS-RUN-82: define/undefine persist sorted defines in master yaml '
        '[2026-02-28]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp('bb_define_');
          final workspace = _workspace(tempRoot);
          final master = File('${workspace.path}/testtool_master.yaml')
            ..createSync()
            ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            Directory.current = workspace.path;
            final runner = ToolRunner(tool: testTool, output: output);

            expect((await runner.run([':define', 'Z_LAST=2'])).success, isTrue);
            expect(
              (await runner.run([':define', 'A_FIRST=1'])).success,
              isTrue,
            );

            output.clear();
            final list = await runner.run([':defines']);
            expect(list.success, isTrue);
            final lines = output
                .toString()
                .split('\n')
                .where((l) => l.contains('='))
                .toList();
            expect(lines.first.trim(), 'A_FIRST=1');
            expect(lines.last.trim(), 'Z_LAST=2');

            output.clear();
            final remove = await runner.run([':undefine', 'A_FIRST']);
            expect(remove.success, isTrue);
            expect(output.toString(), contains('Removed define: A_FIRST : 1'));

            final yaml = master.readAsStringSync();
            final doc = loadYaml(yaml) as YamlMap;
            expect(doc['testtool']['defines'], {'Z_LAST': '2'});
            expect(yaml, isNot(contains('A_FIRST')));
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test(
        'BLDBAS-RUN-83: built-in define commands show master yaml error when '
        'file is missing [2026-02-28]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp('bb_gate_');
          final workspace = _workspace(tempRoot);

          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            Directory.current = workspace.path;
            final runner = ToolRunner(tool: testTool, output: output);

            final result = await runner.run([':define', 'A=1']);
            expect(result.success, isFalse);
            expect(
              output.toString(),
              contains('Cannot find testtool_master.yaml'),
            );
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test('BLDBAS-RUN-45: macros stored in master.yaml under macros: section '
          '[2026-03-01]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_macro_master_',
        );
        final workspace = _workspace(tempRoot);
        final master = File('${workspace.path}/testtool_master.yaml')
          ..createSync()
          ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = workspace.path;
          final runner = ToolRunner(tool: testTool, output: output);

          // Add a macro
          expect(
            (await runner.run([':macro', 'build=:comp :runner'])).success,
            isTrue,
          );
          expect(output.toString(), contains('Added macro: build'));

          // Verify it's stored under macros: section in master.yaml
          final yaml = master.readAsStringSync();
          expect(yaml, contains('macros:'));
          expect(yaml, contains('build:'));

          // Verify no separate macros file was created
          final macrosFile = File('${workspace.path}/testtool_macros.yaml');
          expect(macrosFile.existsSync(), isFalse);

          // New runner instance should see the macro
          output.clear();
          final runner2 = ToolRunner(tool: testTool, output: output);
          expect((await runner2.run([':macros'])).success, isTrue);
          expect(output.toString(), contains('build'));

          // Verify macro expansion works via @macro invocation
          output.clear();
          final runner3 = ToolRunner(tool: testTool, output: output);
          await runner3.run(['@build']);
          // The macro should expand to :comp :runner commands
          // Even if they fail (no executors), the macro was expanded
          expect(output.toString(), isNot(contains('No command specified')));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-46: :define -m MODE stores mode-specific define '
          '[2026-03-01]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_define_mode_',
        );
        final workspace = _workspace(tempRoot);
        final master = File('${workspace.path}/testtool_master.yaml')
          ..createSync()
          ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = workspace.path;
          final runner = ToolRunner(tool: testTool, output: output);

          // Add a mode-specific define
          expect(
            (await runner.run([':define', '-m', 'DEV', 'DEBUG=true'])).success,
            isTrue,
          );
          expect(output.toString(), contains('Added define'));
          expect(output.toString(), contains('DEV'));

          // Verify it's stored under testtool: DEV-defines: section
          final yaml = master.readAsStringSync();
          expect(yaml, contains('testtool:'));
          expect(yaml, contains('DEV-defines:'));
          expect(yaml, contains('DEBUG'));

          // Add another mode-specific define
          output.clear();
          expect(
            (await runner.run([
              ':define',
              '-m',
              'CI',
              'VERBOSE=false',
            ])).success,
            isTrue,
          );

          final yaml2 = master.readAsStringSync();
          expect(yaml2, contains('CI-defines:'));
          expect(yaml2, contains('VERBOSE'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test(
        'BLDBAS-RUN-47: :define without -m stores in default defines section '
        '[2026-03-01]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp(
            'bb_define_default_',
          );
          final workspace = _workspace(tempRoot);
          final master = File('${workspace.path}/testtool_master.yaml')
            ..createSync()
            ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            Directory.current = workspace.path;
            final runner = ToolRunner(tool: testTool, output: output);

            // Add a default define (no mode)
            expect(
              (await runner.run([':define', 'OUTPUT=/build'])).success,
              isTrue,
            );

            // Verify it's stored under testtool: defines: section
            final yaml = master.readAsStringSync();
            expect(yaml, contains('testtool:'));
            expect(yaml, contains('defines:'));
            expect(yaml, contains('OUTPUT'));
            // Should NOT have a mode prefix
            expect(yaml, isNot(contains('-defines:')));
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test(
        'BLDBAS-RUN-48: :defines lists both default and mode-specific defines '
        '[2026-03-01]',
        () async {
          final tempRoot = await Directory.systemTemp.createTemp(
            'bb_defines_list_',
          );
          final workspace = _workspace(tempRoot);
          File('${workspace.path}/testtool_master.yaml')
            ..createSync()
            ..writeAsStringSync('''
required-environment:
  pipelines: {}
testtool:
  defines:
    BASE_PATH: /base
  DEV-defines:
    DEBUG: true
  CI-defines:
    VERBOSE: false
''');

          final previousCwd = Directory.current.path;
          final output = StringBuffer();
          try {
            Directory.current = workspace.path;
            final runner = ToolRunner(tool: testTool, output: output);

            expect((await runner.run([':defines'])).success, isTrue);
            final out = output.toString();
            expect(out, contains('BASE_PATH'));
            expect(out, contains('DEV-defines:'));
            expect(out, contains('DEBUG'));
            expect(out, contains('CI-defines:'));
            expect(out, contains('VERBOSE'));
          } finally {
            Directory.current = previousCwd;
            if (tempRoot.existsSync()) {
              await tempRoot.delete(recursive: true);
            }
          }
        },
      );

      test('BLDBAS-RUN-49: :undefine -m MODE removes mode-specific define '
          '[2026-03-01]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_undefine_mode_',
        );
        final workspace = _workspace(tempRoot);
        final master = File('${workspace.path}/testtool_master.yaml')
          ..createSync()
          ..writeAsStringSync('''
required-environment:
  pipelines: {}
testtool:
  defines:
    BASE: /base
  DEV-defines:
    DEBUG: true
    EXTRA: value
''');

        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = workspace.path;
          final runner = ToolRunner(tool: testTool, output: output);

          // Remove mode-specific define
          expect(
            (await runner.run([':undefine', '-m', 'DEV', 'DEBUG'])).success,
            isTrue,
          );
          expect(output.toString(), contains('Removed define'));
          expect(output.toString(), contains('DEV'));

          // Verify DEBUG is removed but EXTRA remains
          final yaml = master.readAsStringSync();
          expect(yaml, isNot(contains('DEBUG')));
          expect(yaml, contains('EXTRA'));
          expect(yaml, contains('BASE'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-50: macro/define commands show error when master yaml '
          'is missing [2026-03-01]', () async {
        // A workspace (buildkit_master.yaml) without the tool's master yaml.
        final tempRoot = await Directory.systemTemp.createTemp('bb_no_master_');
        File('${tempRoot.path}/buildkit_master.yaml').writeAsStringSync('');
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = tempRoot.path;
          final runner = ToolRunner(tool: testTool, output: output);

          // :define should produce an error mentioning the missing file.
          final result = await runner.run([':define', 'x=1']);
          expect(result.success, isFalse);
          expect(
            output.toString(),
            contains('Cannot find testtool_master.yaml'),
          );

          // :macros should also produce the error.
          output.clear();
          final result2 = await runner.run([':macros']);
          expect(result2.success, isFalse);
          expect(output.toString(), contains('testtool_master.yaml'));

          // Outside any workspace the error says so instead.
          File('${tempRoot.path}/buildkit_master.yaml').deleteSync();
          output.clear();
          final result3 = await runner.run([':define', 'x=1']);
          expect(result3.success, isFalse);
          expect(
            output.toString(),
            contains('Not inside a workspace: no buildkit_master.yaml above'),
          );
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-51: @[name] defines resolve per-folder from master yaml '
          '[2026-06-14]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_define_resolve_',
        );
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          // Create master yaml with defines
          File('${tempRoot.path}/buildkit_master.yaml').writeAsStringSync('');
          final master = File('${tempRoot.path}/testtool_master.yaml');
          master.writeAsStringSync('''
testtool:
  defines:
    mode: PROD
    buildPath: /home/user/build
''');
          // Create a project folder
          final projectDir = Directory('${tempRoot.path}/my_project');
          projectDir.createSync();
          File(
            '${projectDir.path}/pubspec.yaml',
          ).writeAsStringSync('name: my_project\nversion: 1.0.0\n');

          Directory.current = tempRoot.path;

          // Create a capturing executor that records resolved args
          final captured = <CliArgs>[];
          final captureExecutor = _CapturingExecutor(captured);

          final runner = ToolRunner(
            tool: _singleExecuteTool,
            output: output,
            executors: {'execute': captureExecutor},
          );

          final result = await runner.run([
            '-r',
            ':execute',
            'echo',
            '@[mode]',
            '@[buildPath]',
          ]);

          expect(result.success, isTrue);
          expect(captured, isNotEmpty);
          // The positional args should have @[mode] and @[buildPath] resolved
          final resolvedArgs = captured.first;
          expect(resolvedArgs.positionalArgs, contains('PROD'));
          expect(resolvedArgs.positionalArgs, contains('/home/user/build'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-52: @[name] resolves mode-specific defines with --modes '
          '[2026-06-14]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_define_mode_',
        );
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          File('${tempRoot.path}/buildkit_master.yaml').writeAsStringSync('');
          final master = File('${tempRoot.path}/testtool_master.yaml');
          master.writeAsStringSync('''
testtool:
  defines:
    mode: PROD
    debug: "false"
  DEV-defines:
    mode: DEV
    debug: "true"
''');
          final projectDir = Directory('${tempRoot.path}/my_project');
          projectDir.createSync();
          File(
            '${projectDir.path}/pubspec.yaml',
          ).writeAsStringSync('name: my_project\nversion: 1.0.0\n');

          Directory.current = tempRoot.path;

          final captured = <CliArgs>[];
          final captureExecutor = _CapturingExecutor(captured);

          final runner = ToolRunner(
            tool: _singleExecuteTool,
            output: output,
            executors: {'execute': captureExecutor},
          );

          final result = await runner.run([
            '-r',
            '--modes',
            'DEV',
            ':execute',
            'echo',
            '@[mode]',
            '@[debug]',
          ]);

          expect(result.success, isTrue);
          expect(captured, isNotEmpty);
          final resolvedArgs = captured.first;
          // DEV-defines should override default defines
          expect(resolvedArgs.positionalArgs, contains('DEV'));
          expect(resolvedArgs.positionalArgs, contains('true'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-53: project buildkit.yaml overrides master defines '
          '[2026-06-14]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_define_project_',
        );
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          File('${tempRoot.path}/buildkit_master.yaml').writeAsStringSync('');
          final master = File('${tempRoot.path}/testtool_master.yaml');
          master.writeAsStringSync('''
testtool:
  defines:
    mode: PROD
    target: default
''');
          final projectDir = Directory('${tempRoot.path}/my_project');
          projectDir.createSync();
          File(
            '${projectDir.path}/pubspec.yaml',
          ).writeAsStringSync('name: my_project\nversion: 1.0.0\n');
          // Project-level buildkit.yaml overrides 'target'
          File('${projectDir.path}/buildkit.yaml').writeAsStringSync('''
defines:
  target: custom
''');

          Directory.current = tempRoot.path;

          final captured = <CliArgs>[];
          final captureExecutor = _CapturingExecutor(captured);

          final runner = ToolRunner(
            tool: _singleExecuteTool,
            output: output,
            executors: {'execute': captureExecutor},
          );

          final result = await runner.run([
            '-r',
            ':execute',
            'echo',
            '@[mode]',
            '@[target]',
          ]);

          expect(result.success, isTrue);
          expect(captured, isNotEmpty);
          final resolvedArgs = captured.first;
          // mode comes from master, target overridden by project
          expect(resolvedArgs.positionalArgs, contains('PROD'));
          expect(resolvedArgs.positionalArgs, contains('custom'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-54: unresolved @[name] placeholders are left as-is '
          '[2026-06-14]', () async {
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_define_unresolved_',
        );
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          File('${tempRoot.path}/buildkit_master.yaml').writeAsStringSync('');
          final master = File('${tempRoot.path}/testtool_master.yaml');
          master.writeAsStringSync('''
testtool:
  defines:
    mode: PROD
''');
          final projectDir = Directory('${tempRoot.path}/my_project');
          projectDir.createSync();
          File(
            '${projectDir.path}/pubspec.yaml',
          ).writeAsStringSync('name: my_project\nversion: 1.0.0\n');

          Directory.current = tempRoot.path;

          final captured = <CliArgs>[];
          final captureExecutor = _CapturingExecutor(captured);

          final runner = ToolRunner(
            tool: _singleExecuteTool,
            output: output,
            executors: {'execute': captureExecutor},
          );

          final result = await runner.run([
            '-r',
            ':execute',
            'echo',
            '@[mode]',
            '@[unknown]',
          ]);

          expect(result.success, isTrue);
          expect(captured, isNotEmpty);
          final resolvedArgs = captured.first;
          expect(resolvedArgs.positionalArgs, contains('PROD'));
          // Unknown define stays as-is
          expect(resolvedArgs.positionalArgs, contains('@[unknown]'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-56: --help hides macro/define appendix when master yaml '
          'is missing [2026-06-14]', () async {
        // In an ineligible context (no <tool>_master.yaml in the workspace),
        // the macro/define/pipeline help appendix must not be shown — those
        // features are unavailable, so advertising them is misleading.
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_help_no_master_',
        );
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          Directory.current = tempRoot.path;
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run(['--help']);
          expect(result.success, isTrue);

          final help = output.toString();
          expect(help, isNot(contains('Runtime Macros')));
          expect(help, isNot(contains('Persistent Defines')));
          // Gated commands must not leak into the listing either.
          expect(help, isNot(contains(':macro')));
          expect(help, isNot(contains(':define')));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });

      test('BLDBAS-RUN-57: --help shows macro/define appendix when master yaml '
          'is present [2026-06-14]', () async {
        // In an eligible context (a <tool>_master.yaml exists in the
        // workspace), the appendix advertising macros/defines/pipelines is
        // shown so the user can discover those features.
        final tempRoot = await Directory.systemTemp.createTemp(
          'bb_help_with_master_',
        );
        final previousCwd = Directory.current.path;
        final output = StringBuffer();
        try {
          File('${tempRoot.path}/buildkit_master.yaml').writeAsStringSync('');
          File(
            '${tempRoot.path}/testtool_master.yaml',
          ).writeAsStringSync('testtool:\n  defines:\n    mode: PROD\n');
          Directory.current = tempRoot.path;
          final runner = ToolRunner(tool: testTool, output: output);

          final result = await runner.run(['--help']);
          expect(result.success, isTrue);

          final help = output.toString();
          expect(help, contains('Runtime Macros'));
          expect(help, contains('Persistent Defines'));
        } finally {
          Directory.current = previousCwd;
          if (tempRoot.existsSync()) {
            await tempRoot.delete(recursive: true);
          }
        }
      });
    });

    group('normalizeArgs', () {
      test(
        'BLDBAS-RUN-67: converts single-dash -help/-version at any position, '
        'leaves other args untouched [2026-07-05]',
        () {
          // Canonical conversions.
          expect(ToolRunner.normalizeArgs(['-help']), ['--help']);
          expect(ToolRunner.normalizeArgs(['-version']), ['--version']);

          // Converts at any position, not just the first token.
          expect(ToolRunner.normalizeArgs([':test', '-help']), [
            ':test',
            '--help',
          ]);
          expect(ToolRunner.normalizeArgs(['create', '--foo', '-version']), [
            'create',
            '--foo',
            '--version',
          ]);

          // Non-legacy forms and bare positionals are passed through as-is.
          expect(
            ToolRunner.normalizeArgs(['--help', 'help', 'version', '-v']),
            ['--help', 'help', 'version', '-v'],
          );

          // Empty is returned unchanged (identity).
          final empty = <String>[];
          expect(identical(ToolRunner.normalizeArgs(empty), empty), isTrue);

          // Idempotent: applying twice yields the same result.
          final once = ToolRunner.normalizeArgs([':test', '-help', '-version']);
          expect(ToolRunner.normalizeArgs(once), once);
        },
      );
    });

    group('runToCompletion', () {
      test(
        'BLDBAS-RUN-68: prints the run summary and sets exitCode per the shared '
        'entrypoint contract [2026-07-05]',
        () async {
          final savedExit = exitCode;
          try {
            // Success, single-shot (empty summary): returns success, no summary
            // block is printed, and the exit code is left untouched at 0.
            exitCode = 0;
            final okOut = StringBuffer();
            final okResult = await ToolRunner(
              tool: _singleExecuteTool,
              output: okOut,
            ).runToCompletion(['--version']);
            expect(okResult.success, isTrue);
            expect(okOut.toString(), contains('1.0.0'));
            expect(okOut.toString(), isNot(contains('error(s) in')));
            expect(
              exitCode,
              0,
              reason: 'a successful run must not set a failure exit code',
            );

            // Failure via traversal (non-empty summary): returns failure, the
            // summary is printed with a leading blank line, and exitCode = 1.
            // Uses a command whose nature is a DartProjectFolder so the temp
            // project is actually processed (and the executor is invoked).
            exitCode = 0;
            final tempRoot = await Directory.systemTemp.createTemp(
              'bb_runtocomp_',
            );
            final previousCwd = Directory.current.path;
            try {
              final proj = Directory('${tempRoot.path}/a_proj')..createSync();
              File('${proj.path}/pubspec.yaml').writeAsStringSync(
                'name: a_proj\nversion: 1.0.0\nenvironment:\n  sdk: ^3.0.0\n',
              );

              final failOut = StringBuffer();
              final runner = ToolRunner(
                tool: _singleExecuteTool,
                output: failOut,
                executors: {'execute': TrackingExecutor(shouldSucceed: false)},
              );

              Directory.current = tempRoot.path;
              final failResult = await runner.runToCompletion([
                '--root',
                tempRoot.path,
                ':execute',
              ]);

              expect(failResult.success, isFalse);
              expect(failOut.toString(), contains('error(s) in'));
              expect(exitCode, 1, reason: 'a failed run must set exitCode = 1');
            } finally {
              Directory.current = previousCwd;
              if (tempRoot.existsSync()) {
                await tempRoot.delete(recursive: true);
              }
            }
          } finally {
            exitCode = savedExit;
          }
        },
      );
    });
  });

  group('CommandExecutor', () {
    test(
      'BLDBAS-RUN-24: Base class has default executeWithoutTraversal [2026-02-12]',
      () async {
        final executor = _MinimalExecutor();

        final result = await executor.executeWithoutTraversal(const CliArgs());
        expect(result.success, isTrue);
      },
    );
  });
}

/// Minimal executor for testing base class defaults.
class _MinimalExecutor extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    return ItemResult.success(path: context.path, name: context.name);
  }
}

/// Executor that captures the resolved CliArgs for inspection.
class _CapturingExecutor extends CommandExecutor {
  final List<CliArgs> capturedArgs;

  _CapturingExecutor(this.capturedArgs);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    capturedArgs.add(args);
    return ItemResult.success(path: context.path, name: context.name);
  }

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    capturedArgs.add(args);
    return const ToolResult.success();
  }
}

class _OrderTrackingExecutor extends CommandExecutor {
  final String commandName;
  final List<String> orderLog;

  _OrderTrackingExecutor(this.commandName, this.orderLog);

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    orderLog.add('${context.name}|$commandName');
    return ItemResult.success(path: context.path, name: context.name);
  }
}

/// Multi-command execute tool for testing define resolution.
const _singleExecuteTool = ToolDefinition(
  name: 'testtool',
  description: 'Test tool for define resolution',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.projectTool,
  commands: [
    CommandDefinition(
      name: 'execute',
      description: 'Execute command',
      requiresTraversal: true,
      supportsProjectTraversal: true,
      worksWithNatures: {DartProjectFolder},
    ),
  ],
);

const _twoTraversalCommandsTool = ToolDefinition(
  name: 'ordertool',
  description: 'Test tool for traversal order',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.projectTool,
  commands: [
    CommandDefinition(
      name: 'first',
      description: 'First command',
      requiresTraversal: true,
      supportsProjectTraversal: true,
      worksWithNatures: {DartProjectFolder},
    ),
    CommandDefinition(
      name: 'second',
      description: 'Second command',
      requiresTraversal: true,
      supportsProjectTraversal: true,
      worksWithNatures: {DartProjectFolder},
    ),
  ],
);

/// A tool with a plain command and one that orders by dev dependencies.
const _devOrderTool = ToolDefinition(
  name: 'devordertool',
  description: 'Test tool for the dev-dependency build order',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.projectTool,
  commands: [
    CommandDefinition(
      name: 'plain',
      description: 'Plain command',
      requiresTraversal: true,
      supportsProjectTraversal: true,
      worksWithNatures: {DartProjectFolder},
    ),
    CommandDefinition(
      name: 'devfirst',
      description: 'A command whose step resolves dev dependencies',
      requiresTraversal: true,
      supportsProjectTraversal: true,
      worksWithNatures: {DartProjectFolder},
      devDependencyOrder: true,
    ),
  ],
);

/// A workspace for a test tool's master yaml: the directory `ws` under
/// [tempRoot], marked as the workspace root by its `buildkit_master.yaml`.
Directory _workspace(Directory tempRoot) {
  final ws = Directory('${tempRoot.path}/ws')..createSync();
  File('${ws.path}/buildkit_master.yaml').writeAsStringSync('');
  return ws;
}
