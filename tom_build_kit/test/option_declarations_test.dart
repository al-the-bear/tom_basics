import 'dart:async';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/tom_build_kit.dart';
import 'package:tom_build_kit_base/commands.dart';

/// buildkit declares the framework options its code reads, since a tool on
/// tom_build_base accepts only the options it declares (build_tom unkopt1):
/// `--guide` (`-g`) for the guided flows, `--dump-config` for the commands
/// that show their configuration.
///
/// Test IDs: BK-OPTDECL-1..4.
void main() {
  CliArgs parse(List<String> args) =>
      CliArgParser(toolDefinition: buildkitTool).parse(args);

  test('BK-OPTDECL-1: --guide and its documented -g are accepted and set '
      'guided mode [2026-12-12]', () {
    for (final args in [
      ['--guide', ':gitcommit'],
      ['-g', ':gitcommit'],
      [':gitcommit', '-g'],
    ]) {
      final parsed = parse(args);
      expect(parsed.argumentErrors, isEmpty, reason: '$args');
      expect(parsed.guide, isTrue, reason: '$args');
    }
  });

  test('BK-OPTDECL-2: --dump-config is accepted by the commands that show '
      'their configuration [2026-12-12]', () {
    for (final command in [
      'versioner',
      'bumpversion',
      'bumppubspec',
      'compiler',
      'runner',
      'cleanup',
    ]) {
      // After the command it is the command's own flag (tom_build_base
      // 2.63.0), before it the framework's: the executors read both with
      // flagFor.
      final parsed = parse([':$command', '--dump-config']);
      expect(parsed.argumentErrors, isEmpty, reason: command);
      expect(parsed.flagFor(command, 'dump-config'), isTrue, reason: command);
      final before = parse(['--dump-config', ':$command']);
      expect(before.argumentErrors, isEmpty, reason: 'before $command');
      expect(
        before.flagFor(command, 'dump-config'),
        isTrue,
        reason: 'before $command',
      );
    }
  });

  test('BK-OPTDECL-3: a command that does not read --dump-config refuses it, '
      'and an unknown option is refused [2026-12-12]', () {
    expect(parse([':status', '--dump-config']).argumentErrors, [
      contains('`:status` has no option `--dump-config`'),
    ]);
    expect(parse(['--bogus']).argumentErrors, [
      contains('`buildkit` has no option `--bogus`'),
    ]);
  });
  test('BK-OPTDECL-4: :dcli takes --init-source written after the command, '
      'the documented form (build_tom optcoll1) [2026-12-13]', () async {
    for (final argv in [
      [':dcli', 'x.dart', '--init-source', 'init.dart', '-n'],
      ['--init-source', 'init.dart', '-n', ':dcli', 'x.dart'],
    ]) {
      final args = parse(argv);
      expect(args.argumentErrors, isEmpty, reason: '$argv');
      final printed = <String>[];
      await runZoned(
        () => DcliExecutor().executeWithoutTraversal(args),
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => printed.add(line),
        ),
      );
      expect(printed, [
        '[DRY RUN] Would run: dcli -init-source init.dart x.dart',
      ], reason: '$argv');
    }
  });
}
