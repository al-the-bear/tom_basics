import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base.dart' show ProcessRunner;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

/// A pipeline's arguments (pipeline_arguments.dart): the words after `--`,
/// else `defaultArgs:`, named by a step as `%{args}`, `%{args.<n>}` and
/// `%{args.count}`; quoted for bash and cmd, read back by
/// tomSplitCommandWords.
void main() {
  group('quoting and splitting', () {
    test('BLDBAS-PARG-1: a POSIX-quoted argument reads back as one word', () {
      const samples = [
        ':test',
        'two words',
        "it's",
        'say "hi"',
        r'back\slash',
        '',
        r'$HOME and `cmd`',
        '\ttab',
      ];
      expect(tomPosixShellQuote(':test'), ':test');
      expect(tomPosixShellQuote('two words'), "'two words'");
      expect(tomPosixShellQuote("it's"), r"'it'\''s'");
      expect(tomPosixShellQuote(''), "''");
      expect(
        tomSplitCommandWords(samples.map(tomPosixShellQuote).join(' ')),
        samples,
      );
    });

    test(
      'BLDBAS-PARG-2: Windows cmd quoting follows the C runtime\'s rules',
      () {
        expect(tomCmdQuote(':test'), ':test');
        expect(tomCmdQuote(r'C:\work\a.txt'), r'C:\work\a.txt');
        expect(tomCmdQuote('two words'), '"two words"');
        expect(tomCmdQuote('say "hi"'), r'"say \"hi\""');
        expect(tomCmdQuote(r'ends\'), r'ends\');
        expect(tomCmdQuote(r'a b\'), r'"a b\\"');
        expect(tomCmdQuote(r'x\"y'), r'"x\\\"y"');
        expect(tomCmdQuote(''), '""');
        expect(tomCmdQuote('a&b'), '"a&b"');
      },
    );

    test('BLDBAS-PARG-3: the splitter reads double quotes, escapes and empty '
        'words', () {
      expect(tomSplitCommandWords('a  "b c"  d'), ['a', 'b c', 'd']);
      expect(tomSplitCommandWords(r'"a \"q\" b"'), ['a "q" b']);
      expect(tomSplitCommandWords(r'one\ word'), ['one word']);
      expect(tomSplitCommandWords("'' x"), ['', 'x']);
      expect(tomSplitCommandWords('   '), isEmpty);
    });
  });

  group('expansion', () {
    test('BLDBAS-PARG-4: %{args}, %{args.<n>} and %{args.count}', () {
      final args = [':test', 'two words'];
      expect(
        tomExpandPipelineArgs(
          'run %{args} first=%{args.0} third=%{args.2} n=%{args.count}',
          args,
          quote: tomPosixShellQuote,
        ),
        "run :test 'two words' first=:test third= n=2",
      );
      expect(
        tomExpandPipelineArgs('run %{args}', const [], quote: (a) => a),
        'run ',
      );
      expect(tomNamesPipelineArgs('x %{args.1}'), isTrue);
      expect(tomNamesPipelineArgs('x %{root}'), isFalse);
    });

    test('BLDBAS-PARG-5: a tool step\'s %{args} token becomes the arguments '
        'themselves', () {
      expect(
        tomExpandPipelineArgTokens(
          [':analyze', '%{args}', '--x=%{args.1}'],
          [':test', 'two words'],
        ),
        [':analyze', ':test', 'two words', '--x=two words'],
      );
      expect(tomExpandPipelineArgTokens(['%{args}'], const []), isEmpty);
    });
  });

  group('configuration and command line', () {
    test('BLDBAS-PARG-6: defaultArgs as a list or as one string of words', () {
      final pipelines = ToolPipelineConfigLoader.parsePipelines(
        loadYaml('''
ci:
  defaultArgs: [':all']
  core:
    - commands:
        - shell dart run bin/tool.dart %{args}
words:
  defaultArgs: ":test ':docs extra'"
  core:
    - commands:
        - print %{args}
none:
  core:
    - commands:
        - print x
''')
            as YamlMap,
        toolPrefix: 'testtool',
      );
      expect(pipelines['ci']!.defaultArgs, [':all']);
      expect(pipelines['words']!.defaultArgs, [':test', ':docs extra']);
      expect(pipelines['none']!.defaultArgs, isEmpty);
    });

    test('BLDBAS-PARG-7: the words after -- are the pipeline\'s arguments', () {
      final tool = ToolDefinition(
        name: 'testtool',
        description: 'Test tool',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
      );
      final args = CliArgParser(
        toolDefinition: tool,
      ).parse([':pipeline', 'ci', '--', ':test', 'two words']);
      expect(args.passthroughArgs, [':test', 'two words']);
    });
  });

  group('cmd on Windows', () {
    test('BLDBAS-PARG-11: a cmd command line carries its double quotes as '
        '%TOM_CMD_QUOTE%; on Windows a quoted path and %CD% work through '
        'ProcessRunner.runShell', () async {
      expect(tomCmdArguments('echo "a b" > "x y.txt"'), [
        '/s',
        '/c',
        'echo %TOM_CMD_QUOTE%a b%TOM_CMD_QUOTE% > %TOM_CMD_QUOTE%x y.txt'
            '%TOM_CMD_QUOTE%',
      ]);
      expect(tomCmdArguments(r'dir C:\work\'), ['/s', '/c', r'dir C:\work\ ']);
      expect(tomCmdEnvironment({'A': '1'}), {'A': '1', 'TOM_CMD_QUOTE': '"'});
      if (!Platform.isWindows) return;
      final dir = await Directory.systemTemp.createTemp('bb parg ');
      try {
        final file = '${dir.path}\\out file.txt';
        final result = await ProcessRunner.runShell(
          'echo "a & b" > "$file" && type "$file" && echo %CD%',
          workingDirectory: dir.path,
        );
        expect(result.exitCode, 0, reason: result.stderr);
        expect(result.stdout, contains('"a & b"'));
        expect(result.stdout, contains(dir.path));
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('execution', () {
    late Directory tempRoot;
    late File master;
    final tool = ToolDefinition(
      name: 'testtool',
      description: 'Test tool',
      version: '1.0.0',
      mode: ToolMode.multiCommand,
    );

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('bb_parg_');
      master = File('${tempRoot.path}/testtool_master.yaml')
        ..writeAsStringSync('pipelines: {}\n');
    });
    tearDown(() => tempRoot.delete(recursive: true));

    ToolPipelineConfig config(
      List<PipelineCommandSpec> commands, {
      List<String> defaultArgs = const [],
    }) => ToolPipelineConfig(
      sourcePath: master.path,
      pipelines: {
        'p': PipelineDefinition(
          defaultArgs: defaultArgs,
          core: [PipelineStepConfig(commands: commands)],
        ),
      },
    );

    PipelineCommandSpec shell(String body) => PipelineCommandSpec(
      raw: 'shell $body',
      prefix: PipelineCommandPrefix.shell,
      body: body,
    );

    test('BLDBAS-PARG-8: a shell step gets each argument as one argument; with '
        'none given, the defaults', () async {
      final out = '${tempRoot.path}/args.txt';
      final step = shell(
        Platform.isWindows
            ? 'for %a in (%{args}) do @echo %~a>> "$out"'
            : "printf '%s\\n' %{args} > '$out'",
      );
      Future<List<String>> run(List<String> passthrough) async {
        final ok =
            await ToolPipelineExecutor(
              tool: tool,
              output: StringBuffer(),
            ).executeInvocation(
              pipelineName: 'p',
              config: config([step], defaultArgs: const [':all']),
              cliArgs: CliArgs(passthroughArgs: passthrough),
            );
        expect(ok, isTrue);
        final lines = File(out).readAsLinesSync();
        File(out).deleteSync();
        return lines;
      }

      expect(await run(const []), [':all']);
      expect(await run(const [':test', ':licences']), [':test', ':licences']);
      expect(await run(const ['two words', "it's", r'$HOME']), [
        'two words',
        "it's",
        r'$HOME',
      ]);
    });

    test('BLDBAS-PARG-9: a handler step (d4rt) gets the arguments quoted in '
        'its body and as a list', () async {
      final seen = <PipelineStepRequest>[];
      final ok =
          await ToolPipelineExecutor(
            tool: tool,
            output: StringBuffer(),
            stepHandlers: {
              'd4rt': (r) async {
                seen.add(r);
                return true;
              },
            },
          ).executeInvocation(
            pipelineName: 'p',
            config: config([
              const PipelineCommandSpec(
                raw: 'd4rt step.dart %{args}',
                prefix: PipelineCommandPrefix.print,
                body: 'step.dart %{args}',
                handler: 'd4rt',
              ),
            ]),
            cliArgs: const CliArgs(passthroughArgs: [':test', 'two words']),
          );
      expect(ok, isTrue);
      expect(seen.single.arguments, [':test', 'two words']);
      expect(tomSplitCommandWords(seen.single.body), [
        'step.dart',
        ':test',
        'two words',
      ]);
    });

    test('BLDBAS-PARG-10: a tool step and a print step see the arguments as '
        'given (dry run preview)', () async {
      final output = StringBuffer();
      final ok = await ToolPipelineExecutor(tool: tool, output: output)
          .executeInvocation(
            pipelineName: 'p',
            config: config(const [
              PipelineCommandSpec(
                raw: 'testtool :simple %{args}',
                prefix: PipelineCommandPrefix.tool,
                body: ':simple %{args}',
              ),
              PipelineCommandSpec(
                raw: 'print got %{args.count}: %{args}',
                prefix: PipelineCommandPrefix.print,
                body: 'got %{args.count}: %{args}',
              ),
            ]),
            cliArgs: const CliArgs(
              dryRun: true,
              passthroughArgs: [':test', 'two words'],
            ),
          );
      expect(ok, isTrue);
      expect(
        output.toString(),
        contains('testtool --dry-run :simple :test two words'),
      );
      expect(output.toString(), contains('got 2: :test two words'));
    });
  });
}
