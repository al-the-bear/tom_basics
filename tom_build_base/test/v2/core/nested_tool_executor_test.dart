import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  group('NestedToolExecutor', () {
    group('buildNestedArgs', () {
      test('BLDBAS-NTE-1: Minimal args for multi-command tool [2026-02-27]', () {
        final args = NestedToolExecutor.buildNestedArgs(
          hostArgs: const CliArgs(),
          hostCommandName: 'buildkittest',
          nestedCommand: 'test',
          isStandalone: false,
        );

        expect(args, equals(['--nested', ':test']));
      });

      test('BLDBAS-NTE-2: Minimal args for standalone tool [2026-02-27]', () {
        final args = NestedToolExecutor.buildNestedArgs(
          hostArgs: const CliArgs(),
          hostCommandName: 'astgen',
          nestedCommand: '',
          isStandalone: true,
        );

        expect(args, equals(['--nested']));
      });

      test(
        'BLDBAS-NTE-3: Forwards verbose always, and dry-run to a nested tool that '
        'supports it [2026-02-27]',
        () {
          final args = NestedToolExecutor.buildNestedArgs(
            hostArgs: const CliArgs(verbose: true, dryRun: true),
            hostCommandName: 'buildkittest',
            nestedCommand: 'test',
            isStandalone: false,
            nestedSupportsDryRun: true,
          );

          expect(args, contains('--nested'));
          expect(args, contains('--verbose'));
          expect(args, contains('--dry-run'));
          expect(args, contains(':test'));
        },
      );

      test(
        'BLDBAS-NTE-17: Forwards a global --force, which the nested tool '
        'reads as its own (binstamps1), only to a nested tool that declares '
        'it: a tool refuses an option it does not declare (unkopt1) '
        '[2026-12-10]',
        () {
          final forced = NestedToolExecutor.buildNestedArgs(
            hostArgs: const CliArgs(force: true),
            hostCommandName: 'd4rtgen',
            nestedCommand: '',
            isStandalone: true,
            nestedSupportsForce: true,
          );
          expect(forced, equals(['--nested', '--force']));

          final undeclared = NestedToolExecutor.buildNestedArgs(
            hostArgs: const CliArgs(force: true),
            hostCommandName: 'reflector',
            nestedCommand: '',
            isStandalone: true,
          );
          expect(undeclared, equals(['--nested']));

          final plain = NestedToolExecutor.buildNestedArgs(
            hostArgs: const CliArgs(),
            hostCommandName: 'd4rtgen',
            nestedCommand: '',
            isStandalone: true,
          );
          expect(plain, isNot(contains('--force')));
        },
      );

      test('BLDBAS-NTE-4: Forwards command-specific flag options [2026-02-27]', () {
        final args = NestedToolExecutor.buildNestedArgs(
          hostArgs: CliArgs(
            commandArgs: {
              'buildkittest': PerCommandArgs(
                commandName: 'buildkittest',
                options: {'fail-fast': true},
              ),
            },
          ),
          hostCommandName: 'buildkittest',
          nestedCommand: 'test',
          isStandalone: false,
        );

        expect(args, contains('--nested'));
        expect(args, contains(':test'));
        expect(args, contains('--fail-fast'));
      });

      test(
        'BLDBAS-NTE-5: Forwards command-specific string options [2026-02-27]',
        () {
          final args = NestedToolExecutor.buildNestedArgs(
            hostArgs: CliArgs(
              commandArgs: {
                'buildkittest': PerCommandArgs(
                  commandName: 'buildkittest',
                  options: {'test-args': '--name parser'},
                ),
              },
            ),
            hostCommandName: 'buildkittest',
            nestedCommand: 'test',
            isStandalone: false,
          );

          expect(args, contains('--test-args'));
          expect(args, contains('--name parser'));
        },
      );

      test('BLDBAS-NTE-6: Forwards command-specific list options [2026-02-27]', () {
        final args = NestedToolExecutor.buildNestedArgs(
          hostArgs: CliArgs(
            commandArgs: {
              'buildkittest': PerCommandArgs(
                commandName: 'buildkittest',
                options: {
                  'tags': ['unit', 'fast'],
                },
              ),
            },
          ),
          hostCommandName: 'buildkittest',
          nestedCommand: 'test',
          isStandalone: false,
        );

        expect(args, contains('--tags'));
        // Each list item gets its own --tags
        final tagsIndices = <int>[];
        for (var i = 0; i < args.length; i++) {
          if (args[i] == '--tags') tagsIndices.add(i);
        }
        expect(tagsIndices, hasLength(2));
        expect(args[tagsIndices[0] + 1], equals('unit'));
        expect(args[tagsIndices[1] + 1], equals('fast'));
      });

      test('BLDBAS-NTE-7: Does not forward traversal options [2026-02-27]', () {
        final args = NestedToolExecutor.buildNestedArgs(
          hostArgs: const CliArgs(
            scan: '.',
            recursive: true,
            root: '/workspace',
            innerFirstGit: true,
          ),
          hostCommandName: 'buildkittest',
          nestedCommand: 'test',
          isStandalone: false,
        );

        // Should only have --nested and :test
        expect(args, equals(['--nested', ':test']));
        expect(args, isNot(contains('-s')));
        expect(args, isNot(contains('--scan')));
        expect(args, isNot(contains('-r')));
        expect(args, isNot(contains('-R')));
        expect(args, isNot(contains('-i')));
      });

      test('BLDBAS-NTE-8: Does not forward host-specific options [2026-02-27]', () {
        final args = NestedToolExecutor.buildNestedArgs(
          hostArgs: const CliArgs(listOnly: true, workspaceRecursion: true),
          hostCommandName: 'buildkittest',
          nestedCommand: 'test',
          isStandalone: false,
        );

        expect(args, equals(['--nested', ':test']));
        expect(args, isNot(contains('--list')));
        expect(args, isNot(contains('--workspace-recursion')));
      });

      test('BLDBAS-NTE-9: Skips false flag options [2026-02-27]', () {
        final args = NestedToolExecutor.buildNestedArgs(
          hostArgs: CliArgs(
            commandArgs: {
              'cmd': PerCommandArgs(
                commandName: 'cmd',
                options: {'enabled': true, 'disabled': false},
              ),
            },
          ),
          hostCommandName: 'cmd',
          nestedCommand: 'run',
          isStandalone: false,
        );

        expect(args, contains('--enabled'));
        expect(args, isNot(contains('--disabled')));
      });

      test('BLDBAS-NTE-10: Full invocation chain example [2026-02-27]', () {
        // Simulates: buildkit -r -v :buildkittest --test-args="--name parser"
        final args = NestedToolExecutor.buildNestedArgs(
          hostArgs: CliArgs(
            verbose: true,
            recursive: true,
            commandArgs: {
              'buildkittest': PerCommandArgs(
                commandName: 'buildkittest',
                options: {'test-args': '--name parser'},
              ),
            },
          ),
          hostCommandName: 'buildkittest',
          nestedCommand: 'test',
          isStandalone: false,
        );

        // Expected: testkit --nested --verbose :test --test-args "--name parser"
        expect(args[0], equals('--nested'));
        expect(args[1], equals('--verbose'));
        expect(args[2], equals(':test'));
        expect(args[3], equals('--test-args'));
        expect(args[4], equals('--name parser'));
      });
    });

    group('constructor and properties', () {
      test('BLDBAS-NTE-11: Multi-command executor properties [2026-02-27]', () {
        final executor = NestedToolExecutor(
          binary: 'testkit',
          hostCommandName: 'buildkittest',
          nestedCommand: 'test',
        );

        expect(executor.binary, equals('testkit'));
        expect(executor.hostCommandName, equals('buildkittest'));
        expect(executor.nestedCommand, equals('test'));
        expect(executor.isStandalone, isFalse);
      });

      test('BLDBAS-NTE-12: Standalone executor properties [2026-02-27]', () {
        final executor = NestedToolExecutor(
          binary: 'astgen',
          hostCommandName: 'astgen',
          isStandalone: true,
        );

        expect(executor.binary, equals('astgen'));
        expect(executor.isStandalone, isTrue);
        expect(executor.nestedCommand, isNull);
      });

      test('BLDBAS-NTE-13: toString for multi-command [2026-02-27]', () {
        final executor = NestedToolExecutor(
          binary: 'testkit',
          hostCommandName: 'buildkittest',
          nestedCommand: 'test',
        );

        final str = executor.toString();
        expect(str, contains('testkit'));
        expect(str, contains(':test'));
        expect(str, contains('buildkittest'));
      });

      test('BLDBAS-NTE-14: toString for standalone [2026-02-27]', () {
        final executor = NestedToolExecutor(
          binary: 'astgen',
          hostCommandName: 'astgen',
          isStandalone: true,
        );

        final str = executor.toString();
        expect(str, contains('astgen'));
        expect(str, contains('standalone'));
      });
    });

    group('execute (streaming path)', () {
      // These spawn a real child binary through the streaming path. Output is
      // inherited by the parent's stdio (not capturable here); the assertable
      // contract is that the child's exit code maps to ItemResult. POSIX-only:
      // the test fixtures are shell scripts.
      late Directory tmp;

      setUp(() {
        tmp = Directory.systemTemp.createTempSync('nte_exec_');
      });

      tearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      String writeScript(String name, int exitCode) {
        final file = File('${tmp.path}/$name');
        // Ignores all forwarded args (--nested, …) and just exits.
        file.writeAsStringSync(
          '#!/bin/sh\necho "NESTED_RAN"\nexit $exitCode\n',
        );
        Process.runSync('chmod', ['+x', file.path]);
        return file.path;
      }

      CommandContext contextAt(String path) => CommandContext(
        fsFolder: FsFolder(path: path),
        natures: const [],
        executionRoot: path,
      );

      test(
        'BLDBAS-NTE-15: exit 0 → ItemResult.success [2026-06-30]',
        () async {
          final binary = writeScript('ok_tool', 0);
          final executor = NestedToolExecutor(
            binary: binary,
            hostCommandName: 'ok_tool',
            isStandalone: true,
          );

          final result = await executor.execute(
            contextAt(tmp.path),
            const CliArgs(),
          );

          expect(result.success, isTrue);
        },
        skip: Platform.isWindows ? 'POSIX shell-script fixture' : null,
      );

      test(
        'BLDBAS-NTE-16: non-zero exit → ItemResult.failure with code [2026-06-30]',
        () async {
          final binary = writeScript('fail_tool', 3);
          final executor = NestedToolExecutor(
            binary: binary,
            hostCommandName: 'fail_tool',
            isStandalone: true,
          );

          final result = await executor.execute(
            contextAt(tmp.path),
            const CliArgs(),
          );

          expect(result.success, isFalse);
          expect(result.error, contains('3'));
        },
        skip: Platform.isWindows ? 'POSIX shell-script fixture' : null,
      );
    });
  });
}
