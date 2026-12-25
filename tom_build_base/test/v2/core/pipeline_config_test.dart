import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  group('PipelineCommandPrefixParser', () {
    test('BLDBAS-PLC-1: parses strict tool prefix', () {
      final parsed = PipelineCommandPrefixParser.parse(
        'buildkit :versioner --project foo',
        toolPrefix: 'buildkit',
      );

      expect(parsed, isNotNull);
      expect(parsed!.prefix, PipelineCommandPrefix.tool);
      expect(parsed.body, ':versioner --project foo');
    });

    test('BLDBAS-PLC-2: parses shell prefix', () {
      final parsed = PipelineCommandPrefixParser.parse(
        'shell pwd',
        toolPrefix: 'buildkit',
      );

      expect(parsed, isNotNull);
      expect(parsed!.prefix, PipelineCommandPrefix.shell);
      expect(parsed.body, 'pwd');
    });

    test('BLDBAS-PLC-3: parses shell-scan prefix', () {
      final parsed = PipelineCommandPrefixParser.parse(
        'shell-scan dart test',
        toolPrefix: 'buildkit',
      );

      expect(parsed, isNotNull);
      expect(parsed!.prefix, PipelineCommandPrefix.shellScan);
      expect(parsed.body, 'dart test');
    });

    test('BLDBAS-PLC-4: rejects non-strict tool alias prefix', () {
      final parsed = PipelineCommandPrefixParser.parse(
        'bk :versioner',
        toolPrefix: 'buildkit',
      );

      expect(parsed, isNull);
    });

    test('BLDBAS-PLC-10: parses print prefix', () {
      final parsed = PipelineCommandPrefixParser.parse(
        'print hello world',
        toolPrefix: 'buildkit',
      );

      expect(parsed, isNotNull);
      expect(parsed!.prefix, PipelineCommandPrefix.print);
      expect(parsed.body, 'hello world');
    });
  });

  group('ToolPipelineConfigLoader', () {
    late Directory tempRoot;
    late Directory workspace;

    setUp(() async {
      tempRoot = await Directory.systemTemp.createTemp('bb_pipeline_cfg_');
      workspace = Directory(p.join(tempRoot.path, 'ws'))..createSync();
    });

    tearDown(() async {
      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('BLDBAS-PLC-5: eligibility requires multiCommand + master file', () {
      final tool = const ToolDefinition(
        name: 'buildkit',
        description: 'Build tool',
        mode: ToolMode.multiCommand,
      );

      expect(
        ToolPipelineConfigLoader.isEligible(
          tool: tool,
          fromDirectory: workspace.path,
        ),
        isFalse,
      );

      File(p.join(workspace.path, 'buildkit_master.yaml'))
        ..createSync()
        ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

      expect(
        ToolPipelineConfigLoader.isEligible(
          tool: tool,
          fromDirectory: workspace.path,
        ),
        isTrue,
      );
    });

    test(
      'BLDBAS-PLC-6: ineligible for singleCommand even with master file',
      () {
        final tool = const ToolDefinition(
          name: 'buildkit',
          description: 'Build tool',
          mode: ToolMode.singleCommand,
        );

        File(p.join(workspace.path, 'buildkit_master.yaml'))
          ..createSync()
          ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

        expect(
          ToolPipelineConfigLoader.isEligible(
            tool: tool,
            fromDirectory: workspace.path,
          ),
          isFalse,
        );
        expect(
          ToolPipelineConfigLoader.load(
            tool: tool,
            fromDirectory: workspace.path,
          ),
          isNull,
        );
      },
    );

    test(
      'BLDBAS-PLC-7: loads required-environment pipelines and parses prefixes',
      () {
        final tool = const ToolDefinition(
          name: 'buildkit',
          description: 'Build tool',
          mode: ToolMode.multiCommand,
          pipelineName: 'buildkit',
        );

        File(p.join(workspace.path, 'buildkit_master.yaml'))
          ..createSync()
          ..writeAsStringSync('''
required-environment:
  pipelines:
    setup:
      executable: true
      core:
        - commands:
            - print setup
            - shell-scan dart pub get
            - buildkit :versioner --project tom_build_base
''');

        final loaded = ToolPipelineConfigLoader.load(
          tool: tool,
          fromDirectory: workspace.path,
        );

        expect(loaded, isNotNull);
        expect(loaded!.pipelines.containsKey('setup'), isTrue);
        final setup = loaded.pipelines['setup']!;
        expect(setup.core, isNotEmpty);
        expect(setup.core.first.commands, hasLength(3));
        expect(
          setup.core.first.commands[0].prefix,
          PipelineCommandPrefix.print,
        );
        expect(
          setup.core.first.commands[1].prefix,
          PipelineCommandPrefix.shellScan,
        );
        expect(setup.core.first.commands[2].prefix, PipelineCommandPrefix.tool);
      },
    );

    test('BLDBAS-PLC-8: throws on unsupported prefix', () {
      final tool = const ToolDefinition(
        name: 'buildkit',
        description: 'Build tool',
        mode: ToolMode.multiCommand,
      );

      File(p.join(workspace.path, 'buildkit_master.yaml'))
        ..createSync()
        ..writeAsStringSync('''
required-environment:
  pipelines:
    setup:
      core:
        - commands:
            - bk :versioner
''');

      expect(
        () => ToolPipelineConfigLoader.load(
          tool: tool,
          fromDirectory: workspace.path,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(contains('Unknown command'), contains('Only built-in')),
          ),
        ),
      );
    });

    test('BLDBAS-PLC-12: a registered step handler\'s prefix is a command; '
        'without the registration it stays unknown [2026-12-22]', () {
      final tool = const ToolDefinition(
        name: 'buildkit',
        description: 'Build tool',
        mode: ToolMode.multiCommand,
      );
      File(p.join(workspace.path, 'buildkit_master.yaml'))
        ..createSync()
        ..writeAsStringSync('''
pipelines:
  setup:
    core:
      - commands:
          - d4rt tool/steps/prepare.dart --fast
''');
      final config = ToolPipelineConfigLoader.load(
        tool: tool,
        fromDirectory: workspace.path,
        handlers: {'d4rt'},
      )!;
      final command = config.pipelines['setup']!.core.single.commands.single;
      expect(command.prefix, PipelineCommandPrefix.print);
      expect(command.handler, 'd4rt');
      expect(command.body, 'tool/steps/prepare.dart --fast');
      expect(
        () => ToolPipelineConfigLoader.load(
          tool: tool,
          fromDirectory: workspace.path,
        ),
        throwsA(isA<FormatException>()),
      );
    });

    test('BLDBAS-PLC-11: rejects unprefixed dangerous command (security)', () {
      // An unprefixed command such as "rm -rf /" is neither a built-in tool
      // command (prefixed with the tool name) nor an explicitly allowed
      // shell/stdin/print command. It must be rejected at load time so it can
      // never reach process execution (SEC_CMD01).
      final tool = const ToolDefinition(
        name: 'buildkit',
        description: 'Build tool',
        mode: ToolMode.multiCommand,
      );

      File(p.join(workspace.path, 'buildkit_master.yaml'))
        ..createSync()
        ..writeAsStringSync('''
buildkit:
  pipelines:
    test-malicious:
      executable: true
      core:
        - commands:
            - "rm -rf /"
''');

      expect(
        () => ToolPipelineConfigLoader.load(
          tool: tool,
          fromDirectory: workspace.path,
        ),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            allOf(
              contains('Unknown command'),
              contains('rm -rf /'),
              contains('Only built-in'),
            ),
          ),
        ),
      );
    });

    test('BLDBAS-PLC-9: loads pipelines from tool section layout', () {
      final tool = const ToolDefinition(
        name: 'buildkit',
        description: 'Build tool',
        mode: ToolMode.multiCommand,
      );

      File(p.join(workspace.path, 'buildkit_master.yaml'))
        ..createSync()
        ..writeAsStringSync('''
buildkit:
  pipelines:
    ci:
      executable: true
      core:
        - commands:
            - print ci
''');

      final loaded = ToolPipelineConfigLoader.load(
        tool: tool,
        fromDirectory: workspace.path,
      );

      expect(loaded, isNotNull);
      expect(loaded!.pipelines.containsKey('ci'), isTrue);
      expect(
        loaded.pipelines['ci']!.core.first.commands.first.prefix,
        PipelineCommandPrefix.print,
      );
    });

    test('BLDBAS-PLC-13: a project\'s pipelines: are loaded from its '
        'buildkit.yaml or the nearest one above, below the workspace root '
        '[2026-12-25]', () {
      const tool = ToolDefinition(
        name: 'buildkit',
        description: 'Build tool',
        mode: ToolMode.multiCommand,
      );
      File(p.join(workspace.path, 'buildkit_master.yaml'))
        ..createSync()
        ..writeAsStringSync(
          'pipelines:\n  ws: {core: [{commands: [print ws]}]}\n',
        );
      final project = Directory(p.join(workspace.path, 'app', 'lib'))
        ..createSync(recursive: true);
      File(p.join(workspace.path, 'app', 'buildkit.yaml')).writeAsStringSync('''
pipelines:
  bundle:
    global-options: {verbose: "true"}
    core:
      - commands:
          - buildkit :versioner
          - shell echo bundled
          - d4rt tool/steps/pack.dart
''');
      final loaded = ToolPipelineConfigLoader.loadProject(
        tool: tool,
        fromDirectory: project.path,
        handlers: {'d4rt'},
      );
      expect(loaded, isNotNull);
      expect(loaded!.isProject, isTrue);
      expect(loaded.sourcePath, p.join(workspace.path, 'app', 'buildkit.yaml'));
      expect(loaded.pipelines.keys, ['bundle']);
      final commands = loaded.pipelines['bundle']!.core.single.commands;
      expect(commands.map((c) => c.prefix), [
        PipelineCommandPrefix.tool,
        PipelineCommandPrefix.shell,
        PipelineCommandPrefix.print,
      ]);
      expect(commands.last.handler, 'd4rt');
      expect(loaded.pipelines['bundle']!.globalOptions, {'verbose': 'true'});
      expect(
        ToolPipelineConfigLoader.loadProject(
          tool: tool,
          fromDirectory: workspace.path,
        ),
        isNull,
        reason: 'the workspace root is no project',
      );
      expect(
        ToolPipelineConfigLoader.load(
          tool: tool,
          fromDirectory: project.path,
        )!.isProject,
        isFalse,
      );
    });

    test('BLDBAS-PLC-14: a project pipeline with an unprefixed command is '
        'refused like a workspace one [2026-12-25]', () {
      const tool = ToolDefinition(
        name: 'buildkit',
        description: 'Build tool',
        mode: ToolMode.multiCommand,
      );
      File(
        p.join(workspace.path, 'buildkit_master.yaml'),
      ).writeAsStringSync('');
      Directory(p.join(workspace.path, 'app')).createSync();
      File(p.join(workspace.path, 'app', 'buildkit.yaml')).writeAsStringSync(
        'pipelines:\n  bad: {core: [{commands: [rm -rf x]}]}\n',
      );
      expect(
        () => ToolPipelineConfigLoader.loadProject(
          tool: tool,
          fromDirectory: p.join(workspace.path, 'app'),
        ),
        throwsFormatException,
      );
    });
  });
}
