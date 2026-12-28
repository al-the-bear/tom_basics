import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// A command given more than once in one call runs once per occurrence, each
/// with its own options and positionals (`tool :a x :a y` runs `:a x`, then
/// `:a y`). The parser kept one state per command name, so the second `:a`
/// replaced the first one's arguments and both occurrences ran with the last
/// (`tomspecs :spec-validate a :spec-validate b` validated `b` twice and
/// never `a`).
///
/// Test IDs: BLDBAS-RPC-1..5.

const _tool = ToolDefinition(
  name: 'reptool',
  description: 'Tool for the repeated-command tests',
  version: '1.0.0',
  mode: ToolMode.multiCommand,
  features: NavigationFeatures.all,
  commands: [
    CommandDefinition(
      name: 'validate',
      description: 'Works on the files it is given (no traversal)',
      requiresTraversal: false,
      options: [
        OptionDefinition.option(name: 'root-type', description: 'One value'),
      ],
    ),
    CommandDefinition(
      name: 'write',
      description: 'Visits projects',
      requiresTraversal: true,
      supportsProjectTraversal: true,
      worksWithNatures: {DartProjectFolder},
      options: [OptionDefinition.option(name: 'out', description: 'One value')],
    ),
  ],
);

/// Records each run without traversal: its positionals and option.
class _Validate extends CommandExecutor {
  final runs = <(List<String>, Object?)>[];

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.success(path: context.path, name: context.name);

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    runs.add((
      args.commandArgs['validate']!.positionalArgs,
      args.optionsFor('validate')['root-type'],
    ));
    return const ToolResult.success();
  }
}

/// Records each project visit with the option it saw, and its summaries.
class _Write extends CommandExecutor {
  final visits = <String>[];
  var summaries = 0;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async {
    visits.add('${context.name}:${args.optionsFor('write')['out']}');
    return ItemResult.success(path: context.path, name: context.name);
  }

  @override
  Future<ItemResult?> afterTraversal(
    List<ItemResult> results,
    CliArgs args,
  ) async {
    summaries++;
    return null;
  }
}

void main() {
  CliArgs parse(List<String> args) =>
      CliArgParser(toolDefinition: _tool).parse(args);

  group('the parser', () {
    test('BLDBAS-RPC-1: each occurrence keeps its own positionals and options; '
        'a one-value option once per occurrence is no repetition '
        '[2026-12-28]', () {
      final args = parse([
        'lead',
        ':validate',
        'a.yaml',
        '--root-type',
        'SBP',
        ':validate',
        'b.yaml',
        'c.yaml',
        '--root-type',
        'RSP',
      ]);
      expect(args.argumentErrors, isEmpty);
      expect(args.commands, ['validate', 'validate']);
      expect(
        [for (final o in args.commandOccurrences) o.positionalArgs],
        [
          ['a.yaml'],
          ['b.yaml', 'c.yaml'],
        ],
      );
      expect(
        [for (final o in args.commandOccurrences) o.options['root-type']],
        ['SBP', 'RSP'],
      );
    });

    test('BLDBAS-RPC-2: a one-value option twice within one occurrence is '
        'still refused [2026-12-28]', () {
      final args = parse([
        ':validate',
        'a.yaml',
        '--root-type',
        'SBP',
        '--root-type',
        'RSP',
        ':validate',
        'b.yaml',
      ]);
      expect(args.argumentErrors.single, contains('`--root-type` given twice'));
    });

    test('BLDBAS-RPC-3: forOccurrence gives each occurrence its own view; a '
        'command given once is the run as it is [2026-12-28]', () {
      final args = parse([
        'lead',
        ':validate',
        'a.yaml',
        '--root-type',
        'SBP',
        ':validate',
        'b.yaml',
      ]);
      final first = args.forOccurrence(0);
      final second = args.forOccurrence(1);
      expect(first.commandArgs['validate']!.positionalArgs, ['a.yaml']);
      expect(first.positionalArgs, ['lead', 'a.yaml']);
      expect(first.optionsFor('validate')['root-type'], 'SBP');
      expect(second.commandArgs['validate']!.positionalArgs, ['b.yaml']);
      expect(second.positionalArgs, ['lead', 'b.yaml']);
      expect(second.optionsFor('validate')['root-type'], isNull);
      final once = parse([':validate', 'a.yaml', ':write']);
      expect(identical(once.forOccurrence(0), once), isTrue);
    });
  });

  group('the run', () {
    late Directory root;
    late StringBuffer out;

    setUp(() {
      root = Directory(
        Directory.systemTemp
            .createTempSync('bb_rpc_')
            .resolveSymbolicLinksSync(),
      );
      File(p.join(root.path, 'buildkit_master.yaml')).writeAsStringSync('');
      for (final name in ['alpha', 'beta']) {
        File(p.join(root.path, name, 'pubspec.yaml'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync('name: $name\n');
      }
      out = StringBuffer();
    });
    tearDown(() => root.deleteSync(recursive: true));

    test(
      'BLDBAS-RPC-4: a repeated command without traversal runs once per '
      'occurrence with its own positionals and options [2026-12-28]',
      () async {
        final validate = _Validate();
        final result =
            await ToolRunner(
              tool: _tool,
              output: out,
              executors: {'validate': validate, 'write': _Write()},
            ).run([
              '-R',
              root.path,
              '-s',
              root.path,
              ':validate',
              'a.yaml',
              '--root-type',
              'SBP',
              ':validate',
              'b.yaml',
            ]);
        expect(result.success, isTrue, reason: out.toString());
        expect(validate.runs, hasLength(2));
        expect(validate.runs[0].$1, ['a.yaml']);
        expect(validate.runs[0].$2, 'SBP');
        expect(validate.runs[1].$1, ['b.yaml']);
        expect(validate.runs[1].$2, isNull);
      },
    );

    test('BLDBAS-RPC-5: a repeated traversal command visits each project once '
        'per occurrence with that occurrence\'s options; its summary runs '
        'once [2026-12-28]', () async {
      final write = _Write();
      final result =
          await ToolRunner(
            tool: _tool,
            output: out,
            executors: {'validate': _Validate(), 'write': write},
          ).run([
            '-R',
            root.path,
            '-s',
            root.path,
            '-r',
            ':write',
            '--out',
            'one',
            ':write',
            '--out',
            'two',
          ]);
      expect(result.success, isTrue, reason: out.toString());
      expect(write.visits..sort(), [
        'alpha:one',
        'alpha:two',
        'beta:one',
        'beta:two',
      ]);
      expect(write.summaries, 1);
    });
  });
}
