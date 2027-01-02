/// `:diskcare` as agentkit offers it (it moved out of buildkit): registered
/// with an executor, and its help (description, details, exit codes,
/// examples) printed by `agentkit :diskcare --help`.
///
/// Test IDs: AGK-WSC-1..2.
library;

import 'package:test/test.dart';
import 'package:tom_agent_kit/tom_agent_kit.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  test('AGK-WSC-1: :diskcare is defined with its details, exit codes and '
      'examples, and has an executor', () {
    final def = agentkitTool.commands.firstWhere((c) => c.name == 'diskcare');
    expect(def.details, isNotEmpty);
    expect(def.exitCodes, isNotEmpty);
    expect(def.examples, isNotEmpty);
    expect(createAgentkitExecutors()['diskcare'], isNotNull);
  });

  test('AGK-WSC-2: `agentkit :diskcare --help` prints the details and the '
      'options', () async {
    final out = StringBuffer();
    await createAgentkitRunner(
      output: out,
      executors: createAgentkitExecutors(),
      recorder: RunRecorder(tool: 'agentkit', readLoad: false),
    ).runToCompletion([':diskcare', '--help']);
    for (final want in ['history.json', '--dry-run', '--json']) {
      expect('$out', contains(want), reason: want);
    }
  });
}
