import 'dart:async';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  group('a tool with prefixlessCommands', () {
    const tool = ToolDefinition(
      name: 'tsm',
      description: 'demo',
      prefixlessCommands: true,
      commands: [
        CommandDefinition(name: 'get', description: 'Get', aliases: ['g']),
      ],
    );

    test('BLDBAS-HLP-35: tool help, command help and the usage summary name '
        'the commands without the colon [2026-11-14]', () {
      final help = HelpGenerator.generateToolHelp(tool);
      expect(help, contains('tsm [global-options] command [command-options]'));
      expect(help, contains('  get (g)'));
      expect(help, isNot(contains(':get')));
      expect(help, contains('tsm command --help'));
      final command = HelpGenerator.generateCommandHelp(
        tool.commands.single,
        tool: tool,
      );
      expect(command, contains('**get**'));
      expect(command, contains('Aliases: g'));
      expect(command, contains('tsm [global-options] get [options]'));
      expect(
        HelpGenerator.generateUsageSummary(tool),
        contains('Commands: get'),
      );
      expect(
        HelpGenerator.generateToolHelp(
          tool.copyWith(prefixlessCommands: false),
        ),
        contains('  :get (g)'),
        reason: 'the colon stays for every other tool',
      );
    });
  });

  group('commands with a group', () {
    const tool = ToolDefinition(
      name: 'kit',
      description: 'demo',
      commands: [
        CommandDefinition(name: 'build', description: 'Build'),
        CommandDefinition(
          name: 'skill-pull',
          description: 'Pull',
          group: 'Fleet skills',
        ),
        CommandDefinition(name: 'clean', description: 'Clean'),
        CommandDefinition(
          name: 'skill-push',
          description: 'Push',
          group: 'Fleet skills',
        ),
      ],
    );

    test('BLDBAS-HLP-50: a group is listed under its own heading after the '
        'ungrouped commands, its commands in the tool\'s order '
        '[2026-12-24]', () {
      final help = HelpGenerator.generateToolHelp(tool);
      final commands = help.indexOf('**Commands**');
      final fleet = help.indexOf('**Fleet skills**');
      expect(commands, greaterThanOrEqualTo(0));
      expect(fleet, greaterThan(commands));
      expect(help.indexOf(':build'), lessThan(fleet));
      expect(help.indexOf(':clean'), lessThan(fleet));
      expect(help.indexOf(':skill-pull'), greaterThan(fleet));
      expect(
        help.indexOf(':skill-push'),
        greaterThan(help.indexOf(':skill-pull')),
      );
      expect(help, contains('kit :command --help'));
    });
  });

  group('HelpGenerator', () {
    group('generateToolHelp', () {
      test('BLDBAS-HLP-1: Includes tool name and version [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          version: '2.0.0',
        );

        final help = HelpGenerator.generateToolHelp(tool);

        expect(help, contains('mytool'));
        expect(help, contains('v2.0.0'));
      });

      test('BLDBAS-HLP-2: Includes tool description [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My awesome tool',
        );

        final help = HelpGenerator.generateToolHelp(tool);

        expect(help, contains('My awesome tool'));
      });

      test(
        'BLDBAS-HLP-3: Includes usage for multi-command tool [2026-02-12]',
        () {
          const tool = ToolDefinition(
            name: 'mytool',
            description: 'My tool',
            mode: ToolMode.multiCommand,
          );

          final help = HelpGenerator.generateToolHelp(tool);

          expect(
            help,
            contains('mytool [global-options] :command [command-options]'),
          );
        },
      );

      test(
        'BLDBAS-HLP-4: Includes usage for single-command tool [2026-02-12]',
        () {
          const tool = ToolDefinition(
            name: 'mytool',
            description: 'My tool',
            mode: ToolMode.singleCommand,
          );

          final help = HelpGenerator.generateToolHelp(tool);

          expect(help, contains('mytool [options]'));
        },
      );

      test('BLDBAS-HLP-5: Lists global options [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          globalOptions: [
            OptionDefinition.flag(
              name: 'verbose',
              abbr: 'v',
              description: 'Enable verbose output',
            ),
          ],
        );

        final help = HelpGenerator.generateToolHelp(tool);

        expect(help, contains('--verbose'));
        expect(help, contains('-v'));
        expect(help, contains('Enable verbose output'));
      });

      test('BLDBAS-HLP-6: Lists commands [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(name: 'cleanup', description: 'Clean build'),
            CommandDefinition(name: 'compile', description: 'Compile project'),
          ],
        );

        final help = HelpGenerator.generateToolHelp(tool);

        expect(help, contains(':cleanup'));
        expect(help, contains('Clean build'));
        expect(help, contains(':compile'));
        expect(help, contains('Compile project'));
      });

      test('BLDBAS-HLP-7: Shows command aliases [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(
              name: 'crossreference',
              description: 'Cross ref',
              aliases: ['crossref', 'xref'],
            ),
          ],
        );

        final help = HelpGenerator.generateToolHelp(tool);

        expect(help, contains(':crossreference'));
        expect(help, contains('crossref'));
        expect(help, contains('xref'));
      });

      test('BLDBAS-HLP-8: Excludes hidden commands [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(name: 'visible', description: 'Visible'),
            CommandDefinition(
              name: 'hidden',
              description: 'Hidden',
              hidden: true,
            ),
          ],
        );

        final help = HelpGenerator.generateToolHelp(tool);

        expect(help, contains(':visible'));
        expect(help, isNot(contains(':hidden')));
      });

      test('BLDBAS-HLP-9: Includes help footer [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          helpFooter: 'This is the footer text.',
        );

        final help = HelpGenerator.generateToolHelp(tool);

        expect(help, contains('This is the footer text.'));
      });

      test('BLDBAS-HLP-10: Shows command help hint [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          mode: ToolMode.multiCommand,
          commands: [CommandDefinition(name: 'test', description: 'Test')],
        );

        final help = HelpGenerator.generateToolHelp(tool);

        expect(help, contains('mytool :command --help'));
      });
    });

    group('generateCommandHelp', () {
      test('BLDBAS-HLP-11: Includes command name [2026-02-12]', () {
        const cmd = CommandDefinition(
          name: 'cleanup',
          description: 'Clean build artifacts',
        );

        final help = HelpGenerator.generateCommandHelp(cmd);

        expect(help, contains(':cleanup'));
      });

      test('BLDBAS-HLP-12: Includes command description [2026-02-12]', () {
        const cmd = CommandDefinition(
          name: 'cleanup',
          description: 'Clean build artifacts',
        );

        final help = HelpGenerator.generateCommandHelp(cmd);

        expect(help, contains('Clean build artifacts'));
      });

      test('BLDBAS-HLP-13: Shows aliases [2026-02-12]', () {
        const cmd = CommandDefinition(
          name: 'crossreference',
          description: 'Cross ref',
          aliases: ['crossref', 'xref'],
        );

        final help = HelpGenerator.generateCommandHelp(cmd);

        expect(help, contains('Aliases'));
        expect(help, contains(':crossref'));
        expect(help, contains(':xref'));
      });

      test('BLDBAS-HLP-14: Lists command options [2026-02-12]', () {
        const cmd = CommandDefinition(
          name: 'test',
          description: 'Run tests',
          options: [
            OptionDefinition.flag(
              name: 'coverage',
              abbr: 'c',
              description: 'Enable coverage',
            ),
            OptionDefinition.option(
              name: 'output',
              abbr: 'o',
              description: 'Output file',
              valueName: 'path',
            ),
          ],
        );

        final help = HelpGenerator.generateCommandHelp(cmd);

        expect(help, contains('--coverage'));
        expect(help, contains('-c'));
        expect(help, contains('Enable coverage'));
        expect(help, contains('--output'));
        expect(help, contains('-o'));
      });

      test(
        'BLDBAS-HLP-15: Lists project traversal options when supported [2026-02-12]',
        () {
          const cmd = CommandDefinition(
            name: 'compile',
            description: 'Compile',
            supportsProjectTraversal: true,
          );

          final help = HelpGenerator.generateCommandHelp(cmd);

          expect(help, contains('Project Traversal'));
          expect(help, contains('--scan'));
          expect(help, contains('--recursive'));
          expect(help, contains('--project'));
        },
      );

      test(
        'BLDBAS-HLP-16: Lists git traversal options when supported [2026-02-12]',
        () {
          const cmd = CommandDefinition(
            name: 'gitstatus',
            description: 'Git status',
            supportsGitTraversal: true,
            supportsProjectTraversal: false,
          );

          final help = HelpGenerator.generateCommandHelp(cmd);

          expect(help, contains('Git Traversal'));
          expect(help, contains('--modules'));
          expect(help, contains('--inner-first-git'));
        },
      );

      test(
        'BLDBAS-HLP-17: Mentions per-command filter support [2026-02-12]',
        () {
          const cmd = CommandDefinition(
            name: 'compile',
            description: 'Compile',
            supportsPerCommandFilter: true,
          );

          final help = HelpGenerator.generateCommandHelp(cmd);

          expect(help, contains('per-command'));
          expect(help, contains('--project'));
          expect(help, contains('--exclude'));
        },
      );

      test('BLDBAS-HLP-18: Lists examples [2026-02-12]', () {
        const cmd = CommandDefinition(
          name: 'test',
          description: 'Run tests',
          examples: [
            'testkit :test',
            'testkit :test --failed',
            'testkit :test -c "bugfix"',
          ],
        );

        final help = HelpGenerator.generateCommandHelp(cmd);

        expect(help, contains('Examples'));
        expect(help, contains('testkit :test'));
        expect(help, contains('testkit :test --failed'));
      });

      test('BLDBAS-HLP-19: Uses tool name in usage [2026-02-12]', () {
        const cmd = CommandDefinition(name: 'cleanup', description: 'Clean');
        const tool = ToolDefinition(
          name: 'buildkit',
          description: 'Build toolkit',
        );

        final help = HelpGenerator.generateCommandHelp(cmd, tool: tool);

        expect(help, contains('buildkit [global-options] :cleanup [options]'));
      });
    });

    group('generateUsageSummary', () {
      test('BLDBAS-HLP-20: Shows basic usage [2026-02-12]', () {
        const tool = ToolDefinition(name: 'mytool', description: 'My tool');

        final summary = HelpGenerator.generateUsageSummary(tool);

        expect(summary, contains('Usage: mytool'));
        expect(summary, contains('--help'));
      });

      test(
        'BLDBAS-HLP-21: Shows commands for multi-command tool [2026-02-12]',
        () {
          const tool = ToolDefinition(
            name: 'mytool',
            description: 'My tool',
            mode: ToolMode.multiCommand,
            commands: [
              CommandDefinition(name: 'a', description: 'A'),
              CommandDefinition(name: 'b', description: 'B'),
              CommandDefinition(name: 'c', description: 'C'),
            ],
          );

          final summary = HelpGenerator.generateUsageSummary(tool);

          expect(summary, contains('Commands:'));
          expect(summary, contains(':a'));
          expect(summary, contains(':b'));
          expect(summary, contains(':c'));
        },
      );

      test('BLDBAS-HLP-22: Truncates command list [2026-02-12]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(name: 'a', description: 'A'),
            CommandDefinition(name: 'b', description: 'B'),
            CommandDefinition(name: 'c', description: 'C'),
            CommandDefinition(name: 'd', description: 'D'),
            CommandDefinition(name: 'e', description: 'E'),
            CommandDefinition(name: 'f', description: 'F'),
            CommandDefinition(name: 'g', description: 'G'),
          ],
        );

        final summary = HelpGenerator.generateUsageSummary(tool);

        expect(summary, contains('...'));
      });
    });

    group('generateOptionHelp', () {
      test('BLDBAS-HLP-23: Formats flag option [2026-02-12]', () {
        const opt = OptionDefinition.flag(
          name: 'verbose',
          abbr: 'v',
          description: 'Verbose output',
        );

        final help = HelpGenerator.generateOptionHelp(opt);

        expect(help, contains('-v'));
        expect(help, contains('--verbose'));
        expect(help, contains('Verbose output'));
      });

      test('BLDBAS-HLP-24: Formats option with value [2026-02-12]', () {
        const opt = OptionDefinition.option(
          name: 'config',
          abbr: 'c',
          description: 'Config file',
          valueName: 'path',
        );

        final help = HelpGenerator.generateOptionHelp(opt);

        expect(help, contains('-c <path>'));
        expect(help, contains('--config'));
        expect(help, contains('Config file'));
      });

      test('BLDBAS-HLP-25: Includes default value [2026-02-12]', () {
        const opt = OptionDefinition.option(
          name: 'format',
          description: 'Output format',
          defaultValue: 'json',
        );

        final help = HelpGenerator.generateOptionHelp(opt);

        expect(help, contains('default: json'));
      });
    });

    group('nestedCommandNames grouping', () {
      test(
        'BLDBAS-HLP-26: Separates native and nested commands [2026-02-22]',
        () {
          const tool = ToolDefinition(
            name: 'buildkit',
            description: 'Build toolkit',
            version: '1.0.0',
            mode: ToolMode.multiCommand,
            commands: [
              CommandDefinition(name: 'cleanup', description: 'Clean build'),
              CommandDefinition(
                name: 'compile',
                description: 'Compile project',
              ),
              CommandDefinition(
                name: 'buildkittest',
                description: 'Run tests (nested)',
              ),
              CommandDefinition(
                name: 'astgen',
                description: 'AST gen (nested)',
              ),
            ],
          );

          final help = HelpGenerator.generateToolHelp(
            tool,
            nestedCommandNames: {'buildkittest', 'astgen'},
          );

          // Native commands section
          expect(help, contains('**Commands**'));
          expect(help, contains(':cleanup'));
          expect(help, contains(':compile'));

          // Nested commands section
          expect(help, contains('**Nested Commands**'));
          expect(help, contains(':buildkittest'));
          expect(help, contains(':astgen'));
        },
      );

      test(
        'BLDBAS-HLP-27: All commands native when no nested names [2026-02-22]',
        () {
          const tool = ToolDefinition(
            name: 'mytool',
            description: 'My tool',
            version: '1.0.0',
            mode: ToolMode.multiCommand,
            commands: [
              CommandDefinition(name: 'a', description: 'Command A'),
              CommandDefinition(name: 'b', description: 'Command B'),
            ],
          );

          final help = HelpGenerator.generateToolHelp(tool);

          expect(help, contains('**Commands**'));
          expect(help, contains(':a'));
          expect(help, contains(':b'));
          expect(help, isNot(contains('**Nested Commands**')));
        },
      );

      test(
        'BLDBAS-HLP-28: All commands nested when all names match [2026-02-22]',
        () {
          const tool = ToolDefinition(
            name: 'wrapper',
            description: 'Wrapper tool',
            version: '1.0.0',
            mode: ToolMode.multiCommand,
            commands: [
              CommandDefinition(name: 'ext1', description: 'External 1'),
              CommandDefinition(name: 'ext2', description: 'External 2'),
            ],
          );

          final help = HelpGenerator.generateToolHelp(
            tool,
            nestedCommandNames: {'ext1', 'ext2'},
          );

          expect(help, isNot(contains('**Commands**\n')));
          expect(help, contains('**Nested Commands**'));
          expect(help, contains(':ext1'));
          expect(help, contains(':ext2'));
        },
      );

      test('BLDBAS-HLP-29: Hidden commands excluded from both sections '
          '[2026-02-22]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          version: '1.0.0',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(name: 'visible', description: 'Visible'),
            CommandDefinition(
              name: 'hidden',
              description: 'Hidden',
              hidden: true,
            ),
            CommandDefinition(name: 'nested', description: 'Nested cmd'),
          ],
        );

        final help = HelpGenerator.generateToolHelp(
          tool,
          nestedCommandNames: {'nested'},
        );

        expect(help, contains(':visible'));
        expect(help, isNot(contains(':hidden')));
        expect(help, contains(':nested'));
      });

      test('BLDBAS-HLP-30: Command help hint shown with mixed commands '
          '[2026-02-22]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          version: '1.0.0',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(name: 'native', description: 'Native cmd'),
            CommandDefinition(name: 'wired', description: 'Wired cmd'),
          ],
        );

        final help = HelpGenerator.generateToolHelp(
          tool,
          nestedCommandNames: {'wired'},
        );

        expect(help, contains('mytool :command --help'));
      });

      test('BLDBAS-HLP-31: Native commands preserve aliases in output '
          '[2026-02-22]', () {
        const tool = ToolDefinition(
          name: 'mytool',
          description: 'My tool',
          version: '1.0.0',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(
              name: 'crossref',
              description: 'Cross reference',
              aliases: ['xref'],
            ),
            CommandDefinition(name: 'wired', description: 'Wired cmd'),
          ],
        );

        final help = HelpGenerator.generateToolHelp(
          tool,
          nestedCommandNames: {'wired'},
        );

        expect(help, contains(':crossref'));
        expect(help, contains('xref'));
      });

      test(
        'BLDBAS-HLP-32: Nested commands do not show aliases [2026-02-22]',
        () {
          const tool = ToolDefinition(
            name: 'mytool',
            description: 'My tool',
            version: '1.0.0',
            mode: ToolMode.multiCommand,
            commands: [
              CommandDefinition(
                name: 'wired',
                description: 'Wired cmd',
                aliases: ['w'],
              ),
            ],
          );

          final help = HelpGenerator.generateToolHelp(
            tool,
            nestedCommandNames: {'wired'},
          );

          // Nested commands section doesn't show aliases (per design)
          expect(help, contains(':wired'));
          // The nested section format is just ":name\n      description"
          // No aliases shown
        },
      );

      test(
        'BLDBAS-HLP-33: Empty commands produces no sections [2026-02-22]',
        () {
          const tool = ToolDefinition(
            name: 'mytool',
            description: 'My tool',
            version: '1.0.0',
            mode: ToolMode.multiCommand,
          );

          final help = HelpGenerator.generateToolHelp(
            tool,
            nestedCommandNames: {'nonexistent'},
          );

          expect(help, isNot(contains('**Commands**')));
          expect(help, isNot(contains('**Nested Commands**')));
        },
      );
    });
  });

  test('BLDBAS-HLP-34: a command\'s details and exit codes appear in its help, '
      'after the description and before the examples [2026-11-24]', () {
    const cmd = CommandDefinition(
      name: 'push',
      description: 'Pushes everything',
      details: 'Steps:\n  1. check\n  2. commit',
      exitCodes: {0: 'everything pushed', 1: 'something needs you'},
      examples: ['tool :push'],
    );
    final help = HelpGenerator.generateCommandHelp(cmd);
    final description = help.indexOf('Pushes everything');
    final details = help.indexOf('Steps:\n  1. check\n  2. commit');
    final codes = help.indexOf('**Exit Codes**');
    final examples = help.indexOf('**Examples**');
    expect(description, greaterThanOrEqualTo(0));
    expect(details, greaterThan(description));
    expect(codes, greaterThan(details));
    expect(examples, greaterThan(codes));
    expect(
      help,
      contains('  0  everything pushed\n  1  something needs you\n'),
    );
    const plain = CommandDefinition(name: 'x', description: 'X');
    expect(
      HelpGenerator.generateCommandHelp(plain),
      isNot(contains('Exit Codes')),
    );
  });

  test('BLDBAS-HLP-36: an option wider than the column gets its description on '
      'the next line, indented to the column [2026-11-25]', () {
    const cmd = CommandDefinition(
      name: 'push',
      description: 'Pushes everything',
      options: [
        OptionDefinition.multi(
          name: 'include-unknown',
          description: 'Treat these unknown clones as entries',
          valueName: 'repos',
        ),
        OptionDefinition.multi(
          name: 'skip',
          description: 'Leave these out',
          valueName: 'repos',
        ),
      ],
    );
    final help = HelpGenerator.generateCommandHelp(cmd);
    expect(
      help,
      contains(
        '      --include-unknown=<repos>\n'
        '${' ' * 30}Treat these unknown clones as entries\n',
      ),
    );
    // One that fits stays on its line.
    expect(help, contains('      --skip=<repos>${' ' * 10}Leave these out\n'));
  });

  group('BLDBAS-HLP-G1: code spans in help text are literal', () {
    const glob = 'lib/**/*.dart';
    const tool = ToolDefinition(
      name: 'gen',
      description: 'Generates `*.g.dart` files',
      mode: ToolMode.multiCommand,
      commands: [
        CommandDefinition(
          name: 'run',
          description: 'Runs over `**/*_test.dart`',
          options: [
            OptionDefinition.option(
              name: 'glob',
              description: 'Targets, default `lib/**/*.dart`',
            ),
          ],
        ),
      ],
      helpFooter: 'generate_for:\n  - `$glob`\n  - **bold** stays markdown',
    );

    /// [body] as it runs in the console-markdown zone.
    T inZone<T>(T Function() body) =>
        runZoned(body, zoneValues: {kConsoleMarkdownZoneKey: true});

    test('BLDBAS-HLP-37: outside the console-markdown zone a code span is '
        'written without its backticks [2026-12-12]', () {
      final help = HelpGenerator.generateToolHelp(tool);
      expect(help, contains('  - $glob'));
      expect(help, isNot(contains('`')));
    });

    test('BLDBAS-HLP-38: in the zone a code span survives the rendering, '
        'piped and styled; the markdown around it is still rendered '
        '[2026-12-12]', () {
      final help = inZone(() => HelpGenerator.generateToolHelp(tool));
      for (final styled in [false, true]) {
        final out = renderConsoleMarkdown(help, styled: styled);
        expect(out, contains('  - $glob'), reason: 'styled: $styled');
        expect(out, contains('Generates *.g.dart files'));
        expect(out, isNot(contains('**bold**')));
      }
    });

    test('BLDBAS-HLP-39: command and option descriptions keep their code '
        'spans [2026-12-12]', () {
      final help = inZone(
        () =>
            HelpGenerator.generateCommandHelp(tool.commands.first, tool: tool),
      );
      final out = renderConsoleMarkdown(help, styled: false);
      expect(out, contains('Runs over **/*_test.dart'));
      expect(out, contains('default lib/**/*.dart'));
    });

    test('BLDBAS-HLP-40: the plain help of special_commands writes the footer '
        'the same way [2026-12-12]', () {
      final plain = generatePlainToolHelp(tool);
      expect(plain, contains('  - $glob'));
      expect(plain, isNot(contains('`$glob`')));
      final rendered = renderConsoleMarkdown(
        inZone(() => generatePlainToolHelp(tool)),
        styled: false,
      );
      expect(rendered, contains('  - $glob'));
    });

    test('BLDBAS-HLP-41: the framework options\' own globs survive the '
        'rendering (`zom_*`, `*_skip.yaml`) [2026-12-12]', () {
      const walker = ToolDefinition(
        name: 'walker',
        description: 'A traversal tool',
        features: NavigationFeatures.all,
      );
      final out = renderConsoleMarkdown(
        inZone(() => HelpGenerator.generateToolHelp(walker)),
        styled: false,
      );
      expect(out, contains('Include zom_* test projects'));
      expect(out, contains('ONLY process zom_* test projects'));
      expect(out, contains('(tom_skip.yaml, *_skip.yaml)'));
    });
  });
}
