/// The workspace commands `:publish`, `:doc-index`, `:licenses` and
/// `:doctor` as buildkit offers them: registered with an executor, and
/// their help (description, details, exit codes, examples) printed by
/// `buildkit :<command> --help`. `:diskcare` moved to agentkit (its test:
/// tom_agent_kit's `test/workspace_commands/diskcare_help_test.dart`).
///
/// Test IDs: BK-WSC-1..2.
library;

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/src/v2/buildkit_executors.dart';
import 'package:tom_build_kit/src/v2/buildkit_runner.dart';
import 'package:tom_build_kit/src/v2/buildkit_tool.dart';

void main() {
  const names = ['publish', 'doc-index', 'licenses', 'doctor'];

  test('BK-WSC-1: each command is defined with its details, exit codes and '
      'examples, and has an executor [2026-12-27]', () {
    final executors = createBuildkitExecutors();
    for (final name in names) {
      final def = buildkitTool.commands.firstWhere((c) => c.name == name);
      expect(def.details, isNotEmpty, reason: name);
      expect(def.exitCodes, isNotEmpty, reason: name);
      expect(def.examples, isNotEmpty, reason: name);
      expect(executors[name], isNotNull, reason: name);
    }
  });

  test('BK-WSC-2: `buildkit :<command> --help` prints the details and the '
      'options [2026-12-27]', () async {
    final wants = {
      'publish': ['accepted-warnings', '--scan', '--verify', '--newest-only'],
      'doc-index': ['package-index:start', '--check'],
      'licenses': ['NOT_MEASURED', '--offline', '--write'],
      'doctor': ['package_config.json', '--summary'],
    };
    for (final name in names) {
      final out = StringBuffer();
      await createBuildkitRunner(
        output: out,
        executors: createBuildkitExecutors(),
        recorder: RunRecorder(tool: 'buildkit', readLoad: false),
      ).runToCompletion([':$name', '--help']);
      for (final want in wants[name]!) {
        expect('$out', contains(want), reason: '$name --help: $want');
      }
    }
  });
}
