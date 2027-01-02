/// buildkit refuses the commands that moved to agentkit (decision BP-5):
/// it prints that the command moved and exits 2, running nothing.
///
/// Test IDs: BK-MOVED-1..2.
library;

import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_kit/tom_build_kit.dart';
import 'package:tom_build_kit_base/commands.dart';

import 'helpers/dart_script.dart';

void main() {
  test('BK-MOVED-1: buildkit lists none of the moved commands', () {
    final listed = {
      for (final c in buildkitTool.commands) ...[c.name, ...c.aliases],
    };
    expect(listed.intersection(movedToAgentkitCommands), isEmpty);
  });

  test('BK-MOVED-2: `buildkit :check` prints that it moved to agentkit and '
      'exits 2', () async {
    final r = await Process.run(Platform.resolvedExecutable, [
      ...dartScriptArgs(buildkitScript),
      ':check',
      '--rule',
      'links',
    ]);
    expect(r.exitCode, 2, reason: '${r.stdout}\n${r.stderr}');
    expect(
      '${r.stderr}',
      contains('buildkit :check moved to agentkit: run `agentkit :check`'),
    );
  }, timeout: const Timeout(Duration(minutes: 5)));
}
