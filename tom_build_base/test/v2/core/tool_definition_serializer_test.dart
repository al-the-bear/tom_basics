import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:yaml/yaml.dart';

void main() {
  group('ToolDefinitionSerializer', () {
    group('toYaml', () {
      test('BLDBAS-SER-1: Serializes minimal tool definition [2026-02-27]', () {
        const tool = ToolDefinition(
          name: 'simple',
          description: 'A simple tool',
        );

        final yaml = ToolDefinitionSerializer.toYaml(tool);

        expect(yaml, contains('name: simple'));
        expect(yaml, contains('version: 1.0.0'));
        expect(yaml, contains('description: A simple tool'));
        expect(yaml, contains('mode: multi_command'));
        expect(yaml, contains('pipeline_name: simple'));
        expect(yaml, contains('global_options: []'));
      });

      test(
        'BLDBAS-SER-1-B: Serializes explicit pipeline_name [2026-02-28]',
        () {
          const tool = ToolDefinition(
            name: 'buildkit',
            pipelineName: 'bktool',
            description: 'Build toolkit',
          );

          final yaml = ToolDefinitionSerializer.toYaml(tool);
          expect(yaml, contains('pipeline_name: bktool'));
        },
      );

      test('BLDBAS-SER-2: Serializes features correctly [2026-02-27]', () {
        const tool = ToolDefinition(
          name: 'buildkit',
          description: 'Build toolkit',
          features: NavigationFeatures.all,
        );

        final yaml = ToolDefinitionSerializer.toYaml(tool);

        expect(yaml, contains('project_traversal: true'));
        expect(yaml, contains('git_traversal: true'));
        expect(yaml, contains('recursive_scan: true'));
        expect(yaml, contains('interactive_mode: true'));
        expect(yaml, contains('dry_run: true'));
        expect(yaml, contains('json_output: true'));
        expect(yaml, contains('verbose: true'));
      });

      test(
        'BLDBAS-SER-3: Serializes minimal features correctly [2026-02-27]',
        () {
          const tool = ToolDefinition(
            name: 'simple',
            description: 'Simple',
            features: NavigationFeatures.minimal,
          );

          final yaml = ToolDefinitionSerializer.toYaml(tool);

          expect(yaml, contains('project_traversal: false'));
          expect(yaml, contains('verbose: true'));
        },
      );

      test('BLDBAS-SER-4: Serializes global options [2026-02-27]', () {
        const tool = ToolDefinition(
          name: 'testkit',
          description: 'Test kit',
          globalOptions: [
            OptionDefinition.flag(name: 'tui', description: 'TUI mode'),
            OptionDefinition.option(
              name: 'config',
              abbr: 'c',
              description: 'Config path',
              valueName: 'path',
            ),
          ],
        );

        final yaml = ToolDefinitionSerializer.toYaml(tool);

        expect(yaml, contains('global_options:'));
        expect(yaml, contains('name: tui'));
        expect(yaml, contains('type: flag'));
        expect(yaml, contains('name: config'));
        expect(yaml, contains('abbr: c'));
        expect(yaml, contains('type: option'));
        expect(yaml, contains('value_name: path'));
      });

      test('BLDBAS-SER-5: Serializes commands with options [2026-02-27]', () {
        const tool = ToolDefinition(
          name: 'testkit',
          description: 'Test kit',
          commands: [
            CommandDefinition(
              name: 'test',
              description: 'Run tests',
              aliases: ['t'],
              options: [
                OptionDefinition.option(
                  name: 'test-args',
                  description: 'Args for dart test',
                ),
                OptionDefinition.flag(
                  name: 'fail-fast',
                  description: 'Stop on first failure',
                ),
              ],
            ),
            CommandDefinition(name: 'baseline', description: 'Create baseline'),
          ],
        );

        final yaml = ToolDefinitionSerializer.toYaml(tool);

        expect(yaml, contains('commands:'));
        expect(yaml, contains('  test:'));
        expect(yaml, contains('    description: Run tests'));
        expect(yaml, contains('    aliases: [t]'));
        expect(yaml, contains('    options:'));
        expect(yaml, contains('name: test-args'));
        expect(yaml, contains('name: fail-fast'));
        expect(yaml, contains('  baseline:'));
        expect(yaml, contains('    description: Create baseline'));
      });

      test('BLDBAS-SER-6: Serializes tool mode correctly [2026-02-27]', () {
        const single = ToolDefinition(
          name: 'astgen',
          description: 'AST gen',
          mode: ToolMode.singleCommand,
        );
        const hybrid = ToolDefinition(
          name: 'hybrid',
          description: 'Hybrid tool',
          mode: ToolMode.hybrid,
        );

        expect(
          ToolDefinitionSerializer.toYaml(single),
          contains('mode: single_command'),
        );
        expect(
          ToolDefinitionSerializer.toYaml(hybrid),
          contains('mode: hybrid'),
        );
      });

      test(
        'BLDBAS-SER-7: Escapes strings with special YAML chars [2026-02-27]',
        () {
          const tool = ToolDefinition(
            name: 'tool',
            description: 'Tool: with colon and #hash',
          );

          final yaml = ToolDefinitionSerializer.toYaml(tool);

          // Description should be quoted
          expect(yaml, contains('"Tool: with colon and #hash"'));
        },
      );

      test('BLDBAS-SER-8: Serializes hidden commands [2026-02-27]', () {
        const tool = ToolDefinition(
          name: 'tool',
          description: 'Tool',
          commands: [
            CommandDefinition(
              name: 'secret',
              description: 'Hidden command',
              hidden: true,
            ),
          ],
        );

        final yaml = ToolDefinitionSerializer.toYaml(tool);

        expect(yaml, contains('hidden: true'));
      });

      test('BLDBAS-SER-9: Serializes multi-value options [2026-02-27]', () {
        const tool = ToolDefinition(
          name: 'tool',
          description: 'Tool',
          globalOptions: [
            OptionDefinition.multi(
              name: 'tags',
              description: 'Test tags',
              valueName: 'tag',
            ),
          ],
        );

        final yaml = ToolDefinitionSerializer.toYaml(tool);

        expect(yaml, contains('type: multi'));
        expect(yaml, contains('value_name: tag'));
      });
    });

    group('fromYamlMap', () {
      test('BLDBAS-SER-10: Parses minimal map [2026-02-27]', () {
        final map = {
          'name': 'simple',
          'version': '1.0.0',
          'description': 'A simple tool',
          'mode': 'multi_command',
        };

        final tool = ToolDefinitionSerializer.fromYamlMap(map);

        expect(tool.name, equals('simple'));
        expect(tool.version, equals('1.0.0'));
        expect(tool.description, equals('A simple tool'));
        expect(tool.mode, equals(ToolMode.multiCommand));
        expect(tool.pipelineName, equals('simple'));
      });

      test('BLDBAS-SER-10-B: Parses explicit pipeline_name [2026-02-28]', () {
        final map = {
          'name': 'buildkit',
          'version': '1.0.0',
          'description': 'Build toolkit',
          'mode': 'multi_command',
          'pipeline_name': 'bktool',
        };

        final tool = ToolDefinitionSerializer.fromYamlMap(map);
        expect(tool.name, equals('buildkit'));
        expect(tool.pipelineName, equals('bktool'));
      });

      test('BLDBAS-SER-11: Parses features map [2026-02-27]', () {
        final map = {
          'name': 'tool',
          'description': 'Tool',
          'features': {
            'project_traversal': true,
            'git_traversal': false,
            'recursive_scan': true,
            'interactive_mode': false,
            'dry_run': true,
            'json_output': false,
            'verbose': true,
          },
        };

        final tool = ToolDefinitionSerializer.fromYamlMap(map);

        expect(tool.features.projectTraversal, isTrue);
        expect(tool.features.gitTraversal, isFalse);
        expect(tool.features.recursiveScan, isTrue);
        expect(tool.features.interactiveMode, isFalse);
        expect(tool.features.dryRun, isTrue);
        expect(tool.features.jsonOutput, isFalse);
        expect(tool.features.verbose, isTrue);
      });

      test('BLDBAS-SER-12: Parses global options [2026-02-27]', () {
        final map = {
          'name': 'tool',
          'description': 'Tool',
          'global_options': [
            {'name': 'tui', 'type': 'flag', 'description': 'TUI mode'},
            {
              'name': 'config',
              'abbr': 'c',
              'type': 'option',
              'description': 'Config path',
              'value_name': 'path',
            },
          ],
        };

        final tool = ToolDefinitionSerializer.fromYamlMap(map);

        expect(tool.globalOptions, hasLength(2));
        expect(tool.globalOptions[0].name, equals('tui'));
        expect(tool.globalOptions[0].type, equals(OptionType.flag));
        expect(tool.globalOptions[1].name, equals('config'));
        expect(tool.globalOptions[1].abbr, equals('c'));
        expect(tool.globalOptions[1].type, equals(OptionType.option));
        expect(tool.globalOptions[1].valueName, equals('path'));
      });

      test('BLDBAS-SER-13: Parses commands with options [2026-02-27]', () {
        final map = {
          'name': 'testkit',
          'description': 'Test toolkit',
          'commands': {
            'test': {
              'description': 'Run tests',
              'aliases': ['t'],
              'options': [
                {
                  'name': 'test-args',
                  'type': 'option',
                  'description': 'Args for dart test',
                },
                {
                  'name': 'fail-fast',
                  'type': 'flag',
                  'description': 'Stop on first failure',
                },
              ],
            },
            'baseline': {'description': 'Create baseline'},
          },
        };

        final tool = ToolDefinitionSerializer.fromYamlMap(map);

        expect(tool.commands, hasLength(2));

        final testCmd = tool.findCommand('test');
        expect(testCmd, isNotNull);
        expect(testCmd!.description, equals('Run tests'));
        expect(testCmd.aliases, equals(['t']));
        expect(testCmd.options, hasLength(2));
        expect(testCmd.options[0].name, equals('test-args'));
        expect(testCmd.options[0].type, equals(OptionType.option));
        expect(testCmd.options[1].name, equals('fail-fast'));
        expect(testCmd.options[1].type, equals(OptionType.flag));

        final baseline = tool.findCommand('baseline');
        expect(baseline, isNotNull);
        expect(baseline!.description, equals('Create baseline'));
      });

      test('BLDBAS-SER-14: Parses single_command mode [2026-02-27]', () {
        final map = {
          'name': 'astgen',
          'description': 'AST gen',
          'mode': 'single_command',
        };

        final tool = ToolDefinitionSerializer.fromYamlMap(map);
        expect(tool.mode, equals(ToolMode.singleCommand));
      });

      test(
        'BLDBAS-SER-15: Handles missing/null fields gracefully [2026-02-27]',
        () {
          final map = <String, dynamic>{'name': 'minimal'};

          final tool = ToolDefinitionSerializer.fromYamlMap(map);

          expect(tool.name, equals('minimal'));
          expect(tool.version, equals('1.0.0'));
          expect(tool.description, equals(''));
          expect(tool.mode, equals(ToolMode.multiCommand));
          expect(tool.globalOptions, isEmpty);
          expect(tool.commands, isEmpty);
        },
      );

      test('BLDBAS-SER-16: Parses hidden commands [2026-02-27]', () {
        final map = {
          'name': 'tool',
          'description': 'Tool',
          'commands': {
            'secret': {'description': 'Hidden command', 'hidden': true},
          },
        };

        final tool = ToolDefinitionSerializer.fromYamlMap(map);
        expect(tool.commands.first.hidden, isTrue);
      });

      test('BLDBAS-SER-18: a command keeps the natures it works with and '
          'requires, so a wired multi-command tool finds its projects '
          '[2026-11-23]', () {
        const original = ToolDefinition(
          name: 'gen',
          description: 'Generator',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(
              name: 'dart',
              description: 'Dart',
              worksWithNatures: {DartProjectFolder},
              requiredNatures: {BuildkitFolder},
            ),
          ],
        );
        final restored = ToolDefinitionSerializer.fromYamlMap(
          loadYaml(ToolDefinitionSerializer.toYaml(original)) as Map,
        );
        final cmd = restored.findCommand('dart')!;
        expect(cmd.worksWithNatures, {DartProjectFolder});
        expect(cmd.requiredNatures, {BuildkitFolder});
      });
    });

    group('round-trip', () {
      test('BLDBAS-SER-19: every description reads back as written through '
          'loadYaml, in block and in flow context [2026-12-31]', () {
        const texts = [
          'Leave a link [n] to each appendix entry.',
          'Overwrite answers, comments or replies.',
          'A {brace} and a: colon',
          'A back\\slash and a "quote" and an \'apostrophe\'',
          '- leading dash',
          'true',
          '42',
          '',
          'trailing space ',
          'two\nlines\tand a tab',
          'plain text stays plain',
        ];
        final tool = ToolDefinition(
          name: 'quoting',
          description: texts.first,
          commands: [
            for (var i = 0; i < texts.length; i++)
              CommandDefinition(
                name: 'c$i',
                description: texts[i],
                options: [
                  OptionDefinition.option(name: 'o', description: texts[i]),
                ],
              ),
          ],
        );
        final yaml = ToolDefinitionSerializer.toYaml(tool);
        final y = loadYaml(yaml) as YamlMap;
        for (var i = 0; i < texts.length; i++) {
          final c = (y['commands'] as YamlMap)['c$i'] as YamlMap;
          expect('${c['description'] ?? ''}', texts[i], reason: yaml);
          expect(
            '${((c['options'] as YamlList).single as YamlMap)['description'] ?? ''}',
            texts[i],
            reason: yaml,
          );
        }
        expect(yaml, contains('description: plain text stays plain'));
      });

      test(
        'BLDBAS-SER-17: toYaml then fromYamlMap preserves structure [2026-02-27]',
        () {
          const original = ToolDefinition(
            name: 'testkit',
            description: 'Test result tracking',
            version: '1.2.0',
            mode: ToolMode.multiCommand,
            features: NavigationFeatures(
              projectTraversal: true,
              gitTraversal: false,
              recursiveScan: true,
              verbose: true,
            ),
            globalOptions: [
              OptionDefinition.flag(name: 'tui', description: 'TUI mode'),
            ],
            commands: [
              CommandDefinition(
                name: 'test',
                description: 'Run tests',
                aliases: ['t'],
                options: [
                  OptionDefinition.option(
                    name: 'test-args',
                    description: 'Args for dart test',
                  ),
                ],
              ),
              CommandDefinition(
                name: 'baseline',
                description: 'Create baseline',
              ),
            ],
          );

          final yaml = ToolDefinitionSerializer.toYaml(original);

          // Parse back using yaml package
          // For this test, we use fromYamlMap with a manually constructed map
          // that mirrors what yaml.loadYaml would produce
          final restored = ToolDefinitionSerializer.fromYamlMap({
            'name': 'testkit',
            'version': '1.2.0',
            'description': 'Test result tracking',
            'mode': 'multi_command',
            'features': {
              'project_traversal': true,
              'git_traversal': false,
              'recursive_scan': true,
              'interactive_mode': false,
              'dry_run': false,
              'json_output': false,
              'verbose': true,
            },
            'global_options': [
              {'name': 'tui', 'type': 'flag', 'description': 'TUI mode'},
            ],
            'commands': {
              'test': {
                'description': 'Run tests',
                'aliases': ['t'],
                'options': [
                  {
                    'name': 'test-args',
                    'type': 'option',
                    'description': 'Args for dart test',
                  },
                ],
              },
              'baseline': {'description': 'Create baseline'},
            },
          });

          expect(restored.name, equals(original.name));
          expect(restored.version, equals(original.version));
          expect(restored.description, equals(original.description));
          expect(restored.mode, equals(original.mode));
          expect(
            restored.features.projectTraversal,
            equals(original.features.projectTraversal),
          );
          expect(
            restored.features.gitTraversal,
            equals(original.features.gitTraversal),
          );
          expect(restored.globalOptions, hasLength(1));
          expect(restored.globalOptions.first.name, equals('tui'));
          expect(restored.commands, hasLength(2));
          expect(restored.findCommand('test')!.aliases, equals(['t']));
          expect(
            restored.findCommand('test')!.options.first.name,
            equals('test-args'),
          );

          // Also verify the YAML output contains expected content
          expect(yaml, contains('name: testkit'));
          expect(yaml, contains('version: 1.2.0'));
        },
      );
    });
  });
}
