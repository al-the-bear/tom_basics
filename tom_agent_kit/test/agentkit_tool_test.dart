/// agentkit's tool: every buildkit command and the commands that moved out
/// of buildkit (decision BP-5), each once; the moved ones are exactly the
/// set buildkit refuses.
///
/// Test IDs: AGK-TOOL-1..4.
library;

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart' show CommandDefinition;
import 'package:tom_agent_kit/tom_agent_kit.dart';
import 'package:tom_build_kit_base/commands.dart';

void main() {
  Set<String> names(Iterable<CommandDefinition> commands) => {
    for (final c in commands) ...[c.name, ...c.aliases],
  };

  test('AGK-TOOL-1: the commands beyond buildkit\'s are exactly the ones '
      'buildkit refuses as moved', () {
    expect(names(agentkitCommands), movedToAgentkitCommands);
  });

  test('AGK-TOOL-2: agentkit has every buildkit command and every moved '
      'one, each name once', () {
    final all = [for (final c in agentkitTool.commands) c.name];
    expect(all.toSet(), hasLength(all.length));
    expect(all.toSet(), {
      for (final c in buildKitBaseCommands) c.name,
      ...movedToAgentkitCommands,
    });
  });

  test('AGK-TOOL-3: every command agentkit lists has its executor', () {
    final executors = createAgentkitExecutors();
    final missing = [
      for (final c in agentkitTool.commands)
        if (!executors.containsKey(c.name)) c.name,
    ];
    expect(missing, isEmpty);
  });

  test('AGK-TOOL-4: agentkit reads buildkit\'s configuration and runs '
      'buildkit\'s pipeline steps in process', () {
    expect(agentkitTool.name, 'agentkit');
    expect(agentkitTool.configName, 'buildkit');
    expect(agentkitTool.pipelineName, 'buildkit');
  });
}
