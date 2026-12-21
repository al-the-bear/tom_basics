import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  group('PipelineOptionResolver', () {
    test('BLDBAS-PLX-1: command options override invocation and pipeline', () {
      final resolved = PipelineOptionResolver.resolveEffectiveOptions(
        pipelineOptions: const {'scan': '.', 'verbose': 'false'},
        invocationOptions: const {'verbose': 'true', 'root': '/tmp/ws'},
        commandOptions: const {'verbose': 'false', 'project': 'tom_build_base'},
      );

      expect(resolved['scan'], '.');
      expect(resolved['root'], '/tmp/ws');
      expect(resolved['project'], 'tom_build_base');
      expect(resolved['verbose'], 'false');
    });

    test('BLDBAS-PLX-2: disqualifying traversal options are detected', () {
      const args = CliArgs(root: '/tmp/ws', projectPatterns: ['tom_*']);
      expect(
        PipelineOptionResolver.hasDisqualifyingTraversalOptions(args),
        isTrue,
      );
    });

    test('BLDBAS-PLX-3: verbose and dry-run alone are not disqualifying', () {
      const args = CliArgs(verbose: true, dryRun: true);
      expect(
        PipelineOptionResolver.hasDisqualifyingTraversalOptions(args),
        isFalse,
      );
    });

    test(
      'BLDBAS-PLX-3-B: pipeline-only invocation delegates by default [2026-03-11]',
      () {
        const args = CliArgs();
        expect(
          PipelineOptionResolver.shouldDelegateToNestedWorkspaces(
            args,
            pipelineOnlyInvocation: true,
          ),
          isTrue,
        );
      },
    );

    test(
      'BLDBAS-PLX-3-C: mixed invocation requires workspace-recursion [2026-03-11]',
      () {
        const mixedArgs = CliArgs(commands: ['pubget']);
        expect(
          PipelineOptionResolver.shouldDelegateToNestedWorkspaces(
            mixedArgs,
            pipelineOnlyInvocation: false,
          ),
          isFalse,
        );

        const mixedRecursiveArgs = CliArgs(
          commands: ['pubget'],
          workspaceRecursion: true,
        );
        expect(
          PipelineOptionResolver.shouldDelegateToNestedWorkspaces(
            mixedRecursiveArgs,
            pipelineOnlyInvocation: false,
          ),
          isTrue,
        );
      },
    );

    test(
      'BLDBAS-PLX-4: delegated tool argv honors precedence and command tokens',
      () async {
        final tempRoot = await Directory.systemTemp.createTemp('bb_plx_argv_');
        final workspace = Directory('${tempRoot.path}/ws')..createSync();
        final master = File('${workspace.path}/testtool_master.yaml')
          ..createSync()
          ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

        final tool = ToolDefinition(
          name: 'testtool',
          description: 'Test tool',
          version: '1.0.0',
          mode: ToolMode.multiCommand,
        );
        final config = ToolPipelineConfig(
          sourcePath: master.path,
          pipelines: {
            'ci': PipelineDefinition(
              executable: true,
              globalOptions: const {
                'scan': '.',
                'project': 'pipeline-proj',
                'verbose': 'false',
              },
              core: const [
                PipelineStepConfig(
                  commands: [
                    PipelineCommandSpec(
                      raw:
                          'testtool --project=cmd-proj --root=/cmd-root :simple',
                      prefix: PipelineCommandPrefix.tool,
                      body: '--project=cmd-proj --root=/cmd-root :simple',
                    ),
                  ],
                ),
              ],
            ),
          },
        );

        final output = StringBuffer();
        final executor = ToolPipelineExecutor(tool: tool, output: output);
        const args = CliArgs(
          dryRun: true,
          verbose: true,
          root: '/inv-root',
          scan: 'inv-scan',
        );

        final ok = await executor.executeInvocation(
          pipelineName: 'ci',
          config: config,
          cliArgs: args,
        );

        expect(ok, isTrue);
        final out = output.toString();
        expect(
          out,
          contains(
            '[PIPELINE:testtool] testtool --dry-run --scan=inv-scan --verbose '
            '--project=cmd-proj --root=/cmd-root :simple',
          ),
        );

        if (tempRoot.existsSync()) {
          await tempRoot.delete(recursive: true);
        }
      },
    );

    test('BLDBAS-PLX-9: a step\'s short-form -s / -R keeps its own value; the '
        'run\'s is not appended, which would give the option twice '
        '[2026-11-14]', () async {
      final tempRoot = await Directory.systemTemp.createTemp('bb_plx_short_');
      addTearDown(() => tempRoot.delete(recursive: true));
      final master = File('${tempRoot.path}/testtool_master.yaml')
        ..writeAsStringSync('required-environment:\n  pipelines: {}\n');
      const tool = ToolDefinition(
        name: 'testtool',
        description: 'Test tool',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
      );
      final config = ToolPipelineConfig(
        sourcePath: master.path,
        pipelines: {
          'ci': PipelineDefinition(
            executable: true,
            core: const [
              PipelineStepConfig(
                commands: [
                  PipelineCommandSpec(
                    raw: 'testtool -s cmd-scan -R /cmd-root :simple',
                    prefix: PipelineCommandPrefix.tool,
                    body: '-s cmd-scan -R /cmd-root :simple',
                  ),
                ],
              ),
            ],
          ),
        },
      );
      final output = StringBuffer();
      final ok = await ToolPipelineExecutor(tool: tool, output: output)
          .executeInvocation(
            pipelineName: 'ci',
            config: config,
            cliArgs: const CliArgs(
              dryRun: true,
              root: '/inv-root',
              scan: 'inv-scan',
            ),
          );
      expect(ok, isTrue);
      final out = output.toString();
      expect(out, contains('-s cmd-scan -R /cmd-root :simple'));
      expect(out, isNot(contains('--scan=inv-scan')));
      expect(out, isNot(contains('--root=/inv-root')));
    });

    test('BLDBAS-PLX-6: shell dry-run preview carries a [DRY RUN] indicator '
        '[2026-07-05]', () async {
      final tempRoot = await Directory.systemTemp.createTemp('bb_plx_drysh_');
      final workspace = Directory('${tempRoot.path}/ws')..createSync();
      final master = File('${workspace.path}/testtool_master.yaml')
        ..createSync()
        ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

      final tool = ToolDefinition(
        name: 'testtool',
        description: 'Test tool',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
      );
      ToolPipelineConfig shellConfig() => ToolPipelineConfig(
        sourcePath: master.path,
        pipelines: {
          'sh': PipelineDefinition(
            executable: true,
            core: const [
              PipelineStepConfig(
                commands: [
                  PipelineCommandSpec(
                    raw: 'echo dry-run-marker-probe',
                    prefix: PipelineCommandPrefix.shell,
                    body: 'echo dry-run-marker-probe',
                  ),
                ],
              ),
            ],
          ),
        },
      );

      // Dry-run: preview is prefixed with [DRY RUN] and the command is not
      // executed (the echoed token never appears on its own line).
      final dryOutput = StringBuffer();
      final dryOk = await ToolPipelineExecutor(tool: tool, output: dryOutput)
          .executeInvocation(
            pipelineName: 'sh',
            config: shellConfig(),
            cliArgs: const CliArgs(dryRun: true),
          );
      expect(dryOk, isTrue);
      final dry = dryOutput.toString();
      expect(dry, contains('[DRY RUN] [PIPELINE:shell]'));
      expect(
        dry.split('\n').map((l) => l.trim()),
        isNot(contains('dry-run-marker-probe')),
        reason: 'dry-run must not execute the shell command',
      );

      // Verbose real run (executor.verbose = true): bare [PIPELINE:shell]
      // marker, no [DRY RUN] prefix — the indicator is dry-run-only.
      final verboseOutput = StringBuffer();
      await ToolPipelineExecutor(
        tool: tool,
        output: verboseOutput,
        verbose: true,
      ).executeInvocation(
        pipelineName: 'sh',
        config: shellConfig(),
        cliArgs: const CliArgs(),
      );
      final verbose = verboseOutput.toString();
      expect(verbose, contains('[PIPELINE:shell]'));
      expect(verbose, isNot(contains('[DRY RUN]')));

      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('BLDBAS-PLX-7: stdin dry-run preview carries a [DRY RUN] indicator '
        '[2026-07-05]', () async {
      final tempRoot = await Directory.systemTemp.createTemp('bb_plx_dryin_');
      final workspace = Directory('${tempRoot.path}/ws')..createSync();
      final master = File('${workspace.path}/testtool_master.yaml')
        ..createSync()
        ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

      final tool = ToolDefinition(
        name: 'testtool',
        description: 'Test tool',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
      );
      final config = ToolPipelineConfig(
        sourcePath: master.path,
        pipelines: {
          'in': PipelineDefinition(
            executable: true,
            core: const [
              PipelineStepConfig(
                commands: [
                  PipelineCommandSpec(
                    raw: 'cat\nstdin-probe-line',
                    prefix: PipelineCommandPrefix.stdin,
                    body: 'cat\nstdin-probe-line',
                  ),
                ],
              ),
            ],
          ),
        },
      );

      final output = StringBuffer();
      final ok = await ToolPipelineExecutor(tool: tool, output: output)
          .executeInvocation(
            pipelineName: 'in',
            config: config,
            cliArgs: const CliArgs(dryRun: true),
          );
      expect(ok, isTrue);
      final out = output.toString();
      expect(out, contains('[DRY RUN] [PIPELINE:stdin]'));
      // Piped content is previewed as '  | <line>', not executed.
      expect(out, contains('  | stdin-probe-line'));
      expect(
        out.split('\n').map((l) => l.trim()),
        isNot(contains('stdin-probe-line')),
        reason: 'dry-run must not pipe content to / execute the command',
      );

      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    test('BLDBAS-PLX-10: a handler command runs in-process through its '
        'step handler; a dry run only previews it; a failing handler fails '
        'the pipeline [2026-12-22]', () async {
      final tempRoot = await Directory.systemTemp.createTemp('bb_plx_hdl_');
      final master = File('${tempRoot.path}/testtool_master.yaml')
        ..writeAsStringSync('pipelines: {}\n');
      final tool = ToolDefinition(
        name: 'testtool',
        description: 'Test tool',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
      );
      ToolPipelineConfig config(String body) => ToolPipelineConfig(
        sourcePath: master.path,
        pipelines: {
          'p': PipelineDefinition(
            core: [
              PipelineStepConfig(
                commands: [
                  PipelineCommandSpec(
                    raw: 'd4rt $body',
                    prefix: PipelineCommandPrefix.handler,
                    body: body,
                    handler: 'd4rt',
                  ),
                ],
              ),
            ],
          ),
        },
      );
      final seen = <PipelineStepRequest>[];
      Future<bool> handler(PipelineStepRequest r) async {
        seen.add(r);
        r.output.writeln('ran ${r.body}');
        return r.body != 'fail.dart';
      }

      final output = StringBuffer();
      ToolPipelineExecutor executor() => ToolPipelineExecutor(
        tool: tool,
        output: output,
        stepHandlers: {'d4rt': handler},
      );
      expect(
        await executor().executeInvocation(
          pipelineName: 'p',
          config: config('step.dart'),
          cliArgs: const CliArgs(),
        ),
        isTrue,
      );
      expect(seen.single.body, 'step.dart');
      expect(seen.single.workspaceDir, tempRoot.path);
      expect(output.toString(), contains('ran step.dart'));
      expect(
        await executor().executeInvocation(
          pipelineName: 'p',
          config: config('dry.dart'),
          cliArgs: const CliArgs(dryRun: true),
        ),
        isTrue,
      );
      expect(seen, hasLength(1));
      expect(output.toString(), contains('[DRY RUN] [PIPELINE:d4rt] dry.dart'));
      expect(
        await executor().executeInvocation(
          pipelineName: 'p',
          config: config('fail.dart'),
          cliArgs: const CliArgs(),
        ),
        isFalse,
      );
      await tempRoot.delete(recursive: true);
    });

    test('BLDBAS-PLX-5: print command outputs message once', () async {
      final tempRoot = await Directory.systemTemp.createTemp('bb_plx_print_');
      final workspace = Directory('${tempRoot.path}/ws')..createSync();
      final master = File('${workspace.path}/testtool_master.yaml')
        ..createSync()
        ..writeAsStringSync('required-environment:\n  pipelines: {}\n');

      final tool = ToolDefinition(
        name: 'testtool',
        description: 'Test tool',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
      );

      final config = ToolPipelineConfig(
        sourcePath: master.path,
        pipelines: {
          'notify': PipelineDefinition(
            executable: true,
            core: const [
              PipelineStepConfig(
                commands: [
                  PipelineCommandSpec(
                    raw: 'print hello once',
                    prefix: PipelineCommandPrefix.print,
                    body: 'hello once',
                  ),
                ],
              ),
            ],
          ),
        },
      );

      final output = StringBuffer();
      final executor = ToolPipelineExecutor(tool: tool, output: output);

      final ok = await executor.executeInvocation(
        pipelineName: 'notify',
        config: config,
        cliArgs: const CliArgs(verbose: true),
      );

      expect(ok, isTrue);
      final out = output.toString();
      // The message line once; the pipeline's timing block names the
      // command (`print hello once`), which is not the message.
      expect(
        out.split('\n').where((l) => l.trim() == 'hello once').length,
        equals(1),
      );

      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });

    // A shell-scan step runs its command once per selected project. With a
    // selector that matches nothing it ran the command nowhere — and used to
    // report the step as passed, because "every folder succeeded" is trivially
    // true of no folders. Same rule as the tool path: name the selector, fail.
    test('BLDBAS-PLX-8: shell-scan over an unmatched --project selector fails '
        '[2026-08-04]', () async {
      final tempRoot = await Directory.systemTemp.createTemp('bb_plx_empty_');
      final workspace = Directory('${tempRoot.path}/ws')..createSync();
      File('${workspace.path}/testtool_master.yaml')
        ..createSync()
        ..writeAsStringSync('required-environment:\n  pipelines: {}\n');
      Directory('${workspace.path}/a_proj').createSync();
      File('${workspace.path}/a_proj/pubspec.yaml')
        ..createSync()
        ..writeAsStringSync('name: a_proj\n');

      final tool = ToolDefinition(
        name: 'testtool',
        description: 'Test tool',
        version: '1.0.0',
        mode: ToolMode.multiCommand,
      );
      final config = ToolPipelineConfig(
        sourcePath: '${workspace.path}/testtool_master.yaml',
        pipelines: {
          'scan': PipelineDefinition(
            executable: true,
            core: const [
              PipelineStepConfig(
                commands: [
                  PipelineCommandSpec(
                    raw: 'shell-scan echo scanned-probe',
                    prefix: PipelineCommandPrefix.shellScan,
                    body: 'echo scanned-probe',
                  ),
                ],
              ),
            ],
          ),
        },
      );

      final output = StringBuffer();
      final ok = await ToolPipelineExecutor(tool: tool, output: output)
          .executeInvocation(
            pipelineName: 'scan',
            config: config,
            cliArgs: CliArgs(
              root: workspace.path,
              projectPatterns: const ['typo_proj'],
            ),
          );

      expect(ok, isFalse);
      expect(output.toString(), contains('typo_proj'));

      // ...and --allow-empty keeps the step passing for callers that mean it.
      final allowedOutput = StringBuffer();
      final allowedOk =
          await ToolPipelineExecutor(
            tool: tool,
            output: allowedOutput,
          ).executeInvocation(
            pipelineName: 'scan',
            config: config,
            cliArgs: CliArgs(
              root: workspace.path,
              projectPatterns: const ['typo_proj'],
              allowEmpty: true,
            ),
          );
      expect(allowedOk, isTrue);

      if (tempRoot.existsSync()) {
        await tempRoot.delete(recursive: true);
      }
    });
  });
}
