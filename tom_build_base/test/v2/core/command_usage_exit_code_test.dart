/// A command may set the exit code its argument errors end with
/// (`CommandDefinition.usageExitCode`): an option it does not declare ends
/// the run with that code instead of the tool's `usageErrorExitCode`; the
/// other commands keep the tool's.
///
/// Test IDs: BLDBAS-CUEC-1..2.
library;

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

class _Ok extends CommandExecutor {
  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.success(path: context.path, name: context.name);

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async =>
      const ToolResult.success();
}

void main() {
  const tool = ToolDefinition(
    name: 'host',
    description: 'A host tool',
    version: '1.0.0',
    mode: ToolMode.multiCommand,
    features: NavigationFeatures.minimal,
    strictCommandOptions: true,
    commands: [
      CommandDefinition(
        name: 'skill',
        description: 'A command whose refusals exit 2',
        requiresTraversal: false,
        canRunStandalone: true,
        usageExitCode: 2,
      ),
      CommandDefinition(
        name: 'plain',
        description: 'A command with the tool\'s exit code',
        requiresTraversal: false,
        canRunStandalone: true,
      ),
    ],
  );

  Future<ToolResult> run(List<String> args) => ToolRunner(
    tool: tool,
    executors: {'skill': _Ok(), 'plain': _Ok()},
    output: StringBuffer(),
    errorOutput: StringBuffer(),
  ).run(args);

  test('BLDBAS-CUEC-1: an option the command does not declare exits with '
      'its usageExitCode [2026-12-28]', () async {
    final result = await run([':skill', '--bogus']);
    expect(result.success, isFalse);
    expect(result.failureExitCode, 2);
    expect((await run([':skill'])).success, isTrue);
  });

  test('BLDBAS-CUEC-2: a command without one keeps the tool\'s exit code '
      '[2026-12-28]', () async {
    final result = await run([':plain', '--bogus']);
    expect(result.success, isFalse);
    expect(result.failureExitCode ?? 1, 1);
  });
}
