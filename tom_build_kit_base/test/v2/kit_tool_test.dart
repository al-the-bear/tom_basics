/// What buildkit and agentkit share: the moved commands buildkit refuses
/// (decision BP-5), and that none of them is a generic command.
///
/// Test IDs: BKB-KIT-1..3.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/commands.dart';

void main() {
  test('BKB-KIT-1: a moved command in the arguments is found; a generic one '
      'or an option value is not', () {
    expect(movedToAgentkitCommandOf([':check', '--rule', 'links']), 'check');
    expect(
      movedToAgentkitCommandOf([':pubget', ':skill-status']),
      'skill-status',
    );
    expect(movedToAgentkitCommandOf([':projects', '--json']), isNull);
    expect(movedToAgentkitCommandOf(['--rule', 'check']), isNull);
    expect(movedToAgentkitCommandOf(['build']), isNull);
  });

  test('BKB-KIT-2: the message names the agentkit command to run', () {
    expect(
      movedToAgentkitMessage('check'),
      'buildkit :check moved to agentkit: run `agentkit :check`',
    );
  });

  test('BKB-KIT-3: no moved command is one of the generic commands', () {
    final generic = {
      for (final c in buildKitBaseCommands) ...[c.name, ...c.aliases],
    };
    expect(generic.intersection(movedToAgentkitCommands), isEmpty);
  });
}
