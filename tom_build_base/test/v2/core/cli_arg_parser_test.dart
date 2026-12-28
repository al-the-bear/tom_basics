import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  late CliArgParser parser;

  setUp(() {
    parser = CliArgParser();
  });

  // A command line a tool passes on (`tsm run -- cmd -v`), commands named
  // without the `:` (`tsm get <ref>`), and a command's own short flags over
  // the navigation letters (tsm's `-n`).
  group('passthrough, prefixless commands, command short flags', () {
    const tool = ToolDefinition(
      name: 'tsm',
      description: 'demo',
      prefixlessCommands: true,
      features: NavigationFeatures(dryRun: true),
      commands: [
        CommandDefinition(
          name: 'get',
          description: 'get',
          options: [
            OptionDefinition.flag(name: 'newline', abbr: 'n', description: ''),
            OptionDefinition.option(name: 'field', description: ''),
          ],
        ),
        CommandDefinition(
          name: 'run',
          description: 'run',
          aliases: ['r'],
          options: [OptionDefinition.multi(name: 'map', description: '')],
        ),
      ],
    );

    test('BLDBAS-CLI-102: everything after a bare -- is passed through as '
        'given [2026-11-14]', () {
      final args = CliArgParser(
        toolDefinition: tool,
      ).parse(['run', '--map', 'X=a/b', '--', 'env', '-v', ':x', '--', 'y']);
      expect(args.commands, ['run']);
      expect(args.passthroughArgs, ['env', '-v', ':x', '--', 'y']);
      expect(args.verbose, isFalse, reason: 'the -v is the command\'s');
      expect(args.positionalArgs, isEmpty);
      expect(
        args.commandArgs['run']!.options['map'],
        anyOf('X=a/b', ['X=a/b']),
      );
      expect(parser.parse(['--']).passthroughArgs, isEmpty);
    });

    test('BLDBAS-CLI-103: a tool with prefixlessCommands takes a first bare word '
        'naming a command as the command [2026-11-14]', () {
      final p = CliArgParser(toolDefinition: tool);
      final get = p.parse(['get', 'team/Api/Token', '--field', 'user']);
      expect(get.commands, ['get']);
      expect(get.positionalArgs, ['team/Api/Token']);
      expect(get.commandArgs['get']!.options['field'], 'user');
      expect(p.parse(['r', '--', 'x']).commands, ['run'], reason: 'alias');
      expect(p.parse(['get', 'run']).positionalArgs, [
        'run',
      ], reason: 'only the first word');
      expect(p.parse(['nothing']).commands, isEmpty);
      expect(p.parse([':get', 'x']).commands, ['get'], reason: 'still works');
      final off = CliArgParser(
        toolDefinition: tool.copyWith(prefixlessCommands: false),
      ).parse(['get', 'x']);
      expect(off.commands, isEmpty);
      expect(off.positionalArgs, ['get', 'x']);
    });

    test('BLDBAS-CLI-104: a short flag the current command declares is its own, '
        'not the navigation letter [2026-11-14]', () {
      final p = CliArgParser(toolDefinition: tool);
      final get = p.parse(['get', 'a/b', '-n']);
      expect(get.dryRun, isFalse);
      expect(get.commandArgs['get']!.options['newline'], isTrue);
      expect(
        p.parse(['run', '-n']).dryRun,
        isTrue,
        reason: 'not declared by :run: the tool\'s --dry-run',
      );
    });
  });

  // BLDBAS-NEGFLAG (sce51): `negatable` and `defaultValue` were declared on
  // OptionDefinition from the start and read by nothing. A tool could therefore
  // not express a default-ON flag at all: `--no-x` landed in extraOptions under
  // the key `no-x`, so the opt-out silently did nothing and the flag still read
  // as unset. d4rtgen's --verify-output is the first flag that needs both.
  group('negatable flags and flag defaults', () {
    const verify = OptionDefinition.flag(
      name: 'verify-output',
      description: 'Verify generated output',
      defaultValue: 'true',
      negatable: true,
    );
    const plain = OptionDefinition.flag(
      name: 'show',
      description: 'Show configuration',
    );

    CliArgParser parserWith(List<OptionDefinition> options) =>
        CliArgParser(allowedOptions: options);

    test(
      'BLDBAS-NEGFLAG-1: a declared default-on flag is on when nothing is passed '
      '[2026-09-18]',
      () {
        final args = parserWith([verify, plain]).parse(['.']);

        expect(args.extraOptions['verify-output'], isTrue);
      },
    );

    test(
      'BLDBAS-NEGFLAG-2: --no-<flag> turns a declared negatable flag off under its '
      'own key [2026-09-18]',
      () {
        final args = parserWith([verify]).parse(['--no-verify-output']);

        expect(args.extraOptions['verify-output'], isFalse);
        expect(
          args.extraOptions.containsKey('no-verify-output'),
          isFalse,
          reason:
              'the opt-out must not land under a second key, which is how '
              'it used to be silently ignored',
        );
      },
    );

    test('BLDBAS-NEGFLAG-3: passing the flag explicitly still turns it on '
        '[2026-09-18]', () {
      final args = parserWith([verify]).parse(['--verify-output']);

      expect(args.extraOptions['verify-output'], isTrue);
    });

    test('BLDBAS-NEGFLAG-4: a flag with no declared default stays absent '
        '[2026-09-18]', () {
      final args = parserWith([verify, plain]).parse(['.']);

      expect(args.extraOptions.containsKey('show'), isFalse);
    });

    test('BLDBAS-NEGFLAG-5: --no-<name> for an UNdeclared option keeps its old '
        'meaning [2026-09-18]', () {
      // Nothing declares `cache`, so `--no-cache` is an extra option named
      // `no-cache` exactly as before. Narrowing the new behaviour to declared
      // negatable flags is what keeps every existing tool unchanged.
      final args = parserWith([verify]).parse(['--no-cache']);

      expect(args.extraOptions['no-cache'], isTrue);
      expect(args.extraOptions.containsKey('cache'), isFalse);
    });

    test(
      'BLDBAS-NEGFLAG-6: --no-<name> for a declared NON-negatable flag keeps its '
      'old meaning [2026-09-18]',
      () {
        final args = parserWith([plain]).parse(['--no-show']);

        expect(args.extraOptions['no-show'], isTrue);
        expect(args.extraOptions.containsKey('show'), isFalse);
      },
    );

    test(
      'BLDBAS-NEGFLAG-7: --no-skip stays the global navigation flag it always was '
      '[2026-09-18]',
      () {
        // The one `no-` name the parser handles by name. It is resolved before
        // the negation path, so a tool declaring a negatable `skip` cannot
        // capture it.
        const skip = OptionDefinition.flag(
          name: 'skip',
          description: 'Skip things',
          negatable: true,
        );
        final args = parserWith([skip]).parse(['--no-skip']);

        expect(args.noSkip, isTrue);
        expect(args.extraOptions.containsKey('skip'), isFalse);
      },
    );

    test(
      'BLDBAS-NEGFLAG-8: a tool-definition global option gets the same treatment '
      '[2026-09-18]',
      () {
        final tool = ToolDefinition(
          name: 'gen',
          description: 'Generator',
          version: '1.0.0',
          mode: ToolMode.singleCommand,
          globalOptions: const [verify],
        );
        final parser = CliArgParser(toolDefinition: tool);

        expect(parser.parse(['.']).extraOptions['verify-output'], isTrue);
        expect(
          parser.parse(['--no-verify-output']).extraOptions['verify-output'],
          isFalse,
        );
      },
    );
  });

  group('CliArgs', () {
    group('constructor', () {
      test('BLDBAS-CLI-1: Creates args with defaults [2026-02-12]', () {
        const args = CliArgs();

        expect(args.scan, isNull);
        expect(args.recursive, isFalse);
        expect(args.notRecursive, isFalse);
        expect(args.root, isNull);
        expect(args.bareRoot, isFalse);
        expect(args.excludePatterns, isEmpty);
        expect(args.excludeProjects, isEmpty);
        expect(args.recursionExclude, isEmpty);
        expect(args.projectPatterns, isEmpty);
        expect(args.modes, isEmpty);
        expect(args.modules, isEmpty);
        expect(args.skipModules, isEmpty);
        expect(args.innerFirstGit, isFalse);
        expect(args.outerFirstGit, isFalse);
        expect(args.topRepo, isFalse);
        expect(args.buildOrder, isTrue);
        expect(args.excludeDev, isFalse);
        expect(args.workspaceRecursion, isFalse);
        expect(args.verbose, isFalse);
        expect(args.dryRun, isFalse);
        expect(args.listOnly, isFalse);
        expect(args.force, isFalse);
        expect(args.guide, isFalse);
        expect(args.dumpConfig, isFalse);
        expect(args.configPath, isNull);
        expect(args.help, isFalse);
        expect(args.version, isFalse);
        expect(args.includeTestProjects, isFalse);
        expect(args.testProjectsOnly, isFalse);
        expect(args.positionalArgs, isEmpty);
        expect(args.commands, isEmpty);
        expect(args.commandArgs, isEmpty);
        expect(args.extraOptions, isEmpty);
      });
    });

    group('effectiveRecursive', () {
      test(
        'BLDBAS-CLI-2: effectiveRecursive true when recursive set [2026-02-12]',
        () {
          const args = CliArgs(recursive: true, notRecursive: false);
          expect(args.effectiveRecursive, isTrue);
        },
      );

      test(
        'BLDBAS-CLI-3: effectiveRecursive false when both flags set [2026-02-12]',
        () {
          const args = CliArgs(recursive: true, notRecursive: true);
          expect(args.effectiveRecursive, isFalse);
        },
      );

      test(
        'BLDBAS-CLI-4: effectiveRecursive false when not recursive [2026-02-12]',
        () {
          const args = CliArgs(recursive: false, notRecursive: false);
          expect(args.effectiveRecursive, isFalse);
        },
      );
    });

    group('isHelpOrVersion', () {
      test('BLDBAS-CLI-5: isHelpOrVersion true when help set [2026-02-12]', () {
        const args = CliArgs(help: true);
        expect(args.isHelpOrVersion, isTrue);
      });

      test('BLDBAS-CLI-6: isHelpOrVersion true when version set [2026-02-12]', () {
        const args = CliArgs(version: true);
        expect(args.isHelpOrVersion, isTrue);
      });

      test('BLDBAS-CLI-7: isHelpOrVersion false when neither set [2026-02-12]', () {
        const args = CliArgs();
        expect(args.isHelpOrVersion, isFalse);
      });
    });

    group('toProjectTraversalInfo', () {
      test(
        'BLDBAS-CLI-8: Converts basic args to ProjectTraversalInfo [2026-02-12]',
        () {
          const args = CliArgs(
            scan: './src',
            recursive: true,
            recursiveExplicitlySet: true, // CLI explicitly set -r
            projectPatterns: ['tom_*'],
            excludeProjects: ['tom_test_*'],
          );

          final info = args.toProjectTraversalInfo(executionRoot: '/workspace');

          expect(info.scan, equals('./src'));
          expect(info.recursive, isTrue);
          expect(info.executionRoot, equals('/workspace'));
          expect(info.projectPatterns, equals(['tom_*']));
          expect(info.excludeProjects, equals(['tom_test_*']));
          // Dev dependencies stay out of the build order unless asked for.
          expect(info.includeDevDependencies, isFalse);
        },
      );

      test(
        'BLDBAS-CLI-8-B: --exclude-dev disables dev dependency ordering [2026-03-11]',
        () {
          const args = CliArgs(excludeDev: true);

          final info = args.toProjectTraversalInfo(executionRoot: '/workspace');
          expect(info.includeDevDependencies, isFalse);
        },
      );

      test(
        'BLDBAS-CLI-8-C: --include-dev puts dev dependencies into the build order '
        '[2026-11-12]',
        () {
          const args = CliArgs(includeDev: true);
          expect(
            args
                .toProjectTraversalInfo(executionRoot: '/workspace')
                .includeDevDependencies,
            isTrue,
          );
          const both = CliArgs(includeDev: true, excludeDev: true);
          expect(
            both
                .toProjectTraversalInfo(executionRoot: '/workspace')
                .includeDevDependencies,
            isFalse,
            reason: '--exclude-dev wins when both are given',
          );
        },
      );

      test('BLDBAS-CLI-9: Uses root from args if provided [2026-02-12]', () {
        const args = CliArgs(root: '/custom/root');

        final info = args.toProjectTraversalInfo(executionRoot: '/default');
        expect(info.executionRoot, equals('/custom/root'));
      });

      test('BLDBAS-CLI-10: Respects notRecursive override [2026-02-12]', () {
        const args = CliArgs(recursive: true, notRecursive: true);

        final info = args.toProjectTraversalInfo(executionRoot: '/workspace');
        expect(info.recursive, isFalse);
      });

      test('BLDBAS-CLI-11: Defaults scan to current directory [2026-02-12]', () {
        const args = CliArgs();

        final info = args.toProjectTraversalInfo(executionRoot: '/workspace');
        expect(info.scan, equals('.'));
      });

      test('BLDBAS-CLI-11-B: Defaults to not recursive [2026-02-18]', () {
        const args = CliArgs();

        final info = args.toProjectTraversalInfo(executionRoot: '/workspace');
        expect(
          info.recursive,
          isFalse,
          reason: 'Default is --scan . -R --not-recursive',
        );
      });
    });

    group('toGitTraversalInfo', () {
      test(
        'BLDBAS-CLI-12: Converts basic args to GitTraversalInfo [2026-02-12]',
        () {
          const args = CliArgs(
            modules: ['basics', 'd4rt'],
            skipModules: ['crypto'],
            innerFirstGit: true,
          );

          final info = args.toGitTraversalInfo(executionRoot: '/workspace');

          expect(info, isNotNull);
          expect(info!.modules, equals(['basics', 'd4rt']));
          expect(info.skipModules, equals(['crypto']));
          expect(info.gitMode, equals(GitTraversalMode.innerFirst));
        },
      );

      test(
        'BLDBAS-CLI-13: Returns null when git mode not specified [2026-02-12]',
        () {
          const args = CliArgs();

          final info = args.toGitTraversalInfo(executionRoot: '/workspace');
          expect(info, isNull, reason: 'Git mode must be explicitly specified');
        },
      );

      test(
        'BLDBAS-CLI-13-B: Uses command default git mode when provided [2026-02-12]',
        () {
          const args = CliArgs();

          final info = args.toGitTraversalInfo(
            executionRoot: '/workspace',
            commandDefaultGitOrder: GitTraversalOrder.innerFirst,
          );
          expect(info, isNotNull);
          expect(info!.gitMode, equals(GitTraversalMode.innerFirst));
        },
      );

      test('BLDBAS-CLI-14: Uses outerFirst when specified [2026-02-12]', () {
        const args = CliArgs(outerFirstGit: true);

        final info = args.toGitTraversalInfo(executionRoot: '/workspace');
        expect(info, isNotNull);
        expect(info!.gitMode, equals(GitTraversalMode.outerFirst));
      });
    });
  });

  group('PerCommandArgs', () {
    test('BLDBAS-CLI-15: Creates PerCommandArgs with defaults [2026-02-12]', () {
      const args = PerCommandArgs(commandName: 'test');

      expect(args.commandName, equals('test'));
      expect(args.projectPatterns, isEmpty);
      expect(args.excludePatterns, isEmpty);
      expect(args.options, isEmpty);
    });

    test('BLDBAS-CLI-16: Creates PerCommandArgs with all fields [2026-02-12]', () {
      const args = PerCommandArgs(
        commandName: 'compile',
        projectPatterns: ['tom_*'],
        excludePatterns: ['tom_test_*'],
        options: {'force': true, 'verbose': true},
      );

      expect(args.commandName, equals('compile'));
      expect(args.projectPatterns, equals(['tom_*']));
      expect(args.excludePatterns, equals(['tom_test_*']));
      expect(args.options['force'], isTrue);
    });
  });

  group('CliArgParser', () {
    group('long options', () {
      test('BLDBAS-CLI-17: Parses --help [2026-02-12]', () {
        final args = parser.parse(['--help']);
        expect(args.help, isTrue);
      });

      test('BLDBAS-CLI-18: Parses --version [2026-02-12]', () {
        final args = parser.parse(['--version']);
        expect(args.version, isTrue);
      });

      test('BLDBAS-CLI-19: Parses --verbose [2026-02-12]', () {
        final args = parser.parse(['--verbose']);
        expect(args.verbose, isTrue);
      });

      test('BLDBAS-CLI-20: Parses --dry-run [2026-02-12]', () {
        final args = parser.parse(['--dry-run']);
        expect(args.dryRun, isTrue);
      });

      test('BLDBAS-CLI-21: Parses --recursive [2026-02-12]', () {
        final args = parser.parse(['--recursive']);
        expect(args.recursive, isTrue);
      });

      test('BLDBAS-CLI-22: Parses --not-recursive [2026-02-12]', () {
        final args = parser.parse(['--not-recursive']);
        expect(args.notRecursive, isTrue);
      });

      test('BLDBAS-CLI-23: Parses --scan with = value [2026-02-12]', () {
        final args = parser.parse(['--scan=./src']);
        expect(args.scan, equals('./src'));
      });

      test('BLDBAS-CLI-24: Parses --scan with space value [2026-02-12]', () {
        final args = parser.parse(['--scan', './src']);
        expect(args.scan, equals('./src'));
      });

      test('BLDBAS-CLI-25: Parses --exclude with multiple values [2026-02-12]', () {
        final args = parser.parse(['--exclude=*.dart', '--exclude=*.yaml']);
        expect(args.excludePatterns, equals(['*.dart', '*.yaml']));
      });

      test(
        'BLDBAS-CLI-26: Parses --exclude with comma-separated values [2026-02-12]',
        () {
          final args = parser.parse(['--exclude=*.dart,*.yaml']);
          expect(args.excludePatterns, equals(['*.dart', '*.yaml']));
        },
      );

      test('BLDBAS-CLI-27: Parses --project patterns [2026-02-12]', () {
        final args = parser.parse(['--project=tom_*', '--project=d4rt_*']);
        expect(args.projectPatterns, equals(['tom_*', 'd4rt_*']));
      });

      test('BLDBAS-CLI-28: Parses --modules [2026-02-12]', () {
        final args = parser.parse(['--modules=basics,d4rt']);
        expect(args.modules, equals(['basics', 'd4rt']));
      });

      test('BLDBAS-CLI-29: Parses --skip-modules [2026-02-12]', () {
        final args = parser.parse(['--skip-modules=crypto']);
        expect(args.skipModules, equals(['crypto']));
      });

      test('BLDBAS-CLI-30: Parses --inner-first-git [2026-02-12]', () {
        final args = parser.parse(['--inner-first-git']);
        expect(args.innerFirstGit, isTrue);
      });

      test('BLDBAS-CLI-31: Parses --outer-first-git [2026-02-12]', () {
        final args = parser.parse(['--outer-first-git']);
        expect(args.outerFirstGit, isTrue);
      });

      test('BLDBAS-CLI-31-B: Parses --top-repo [2026-02-14]', () {
        final args = parser.parse(['--top-repo']);
        expect(args.topRepo, isTrue);
      });

      test('BLDBAS-CLI-32: Parses --build-order [2026-02-12]', () {
        final args = parser.parse(['--build-order']);
        expect(args.buildOrder, isTrue);
      });

      test('BLDBAS-CLI-32-C: Parses --include-dev [2026-11-12]', () {
        final args = parser.parse(['--include-dev']);
        expect(args.includeDev, isTrue);
      });

      test('BLDBAS-CLI-32-B: Parses --exclude-dev [2026-03-11]', () {
        final args = parser.parse(['--exclude-dev']);
        expect(args.excludeDev, isTrue);
      });
    });

    group('short options', () {
      test('BLDBAS-CLI-33: Parses -h [2026-02-12]', () {
        final args = parser.parse(['-h']);
        expect(args.help, isTrue);
      });

      test('BLDBAS-CLI-34: Parses -V [2026-02-12]', () {
        final args = parser.parse(['-V']);
        expect(args.version, isTrue);
      });

      test('BLDBAS-CLI-35: Parses -v [2026-02-12]', () {
        final args = parser.parse(['-v']);
        expect(args.verbose, isTrue);
      });

      test('BLDBAS-CLI-36: Parses -r [2026-02-12]', () {
        final args = parser.parse(['-r']);
        expect(args.recursive, isTrue);
      });

      test('BLDBAS-CLI-37: Parses -s with value [2026-02-12]', () {
        final args = parser.parse(['-s', './src']);
        expect(args.scan, equals('./src'));
      });

      test('BLDBAS-CLI-38: Parses -s with attached value [2026-02-12]', () {
        final args = parser.parse(['-s./src']);
        expect(args.scan, equals('./src'));
      });

      test('BLDBAS-CLI-39: Parses -x [2026-02-12]', () {
        final args = parser.parse(['-x', '*.dart']);
        expect(args.excludePatterns, equals(['*.dart']));
      });

      test('BLDBAS-CLI-40: Parses -p [2026-02-12]', () {
        final args = parser.parse(['-p', 'tom_*']);
        expect(args.projectPatterns, equals(['tom_*']));
      });

      test('BLDBAS-CLI-41: Parses -m [2026-02-12]', () {
        final args = parser.parse(['-m', 'basics']);
        expect(args.modules, equals(['basics']));
      });

      test('BLDBAS-CLI-42: Parses -i [2026-02-12]', () {
        final args = parser.parse(['-i']);
        expect(args.innerFirstGit, isTrue);
      });

      test('BLDBAS-CLI-43: Parses -o [2026-02-12]', () {
        final args = parser.parse(['-o']);
        expect(args.outerFirstGit, isTrue);
      });

      test('BLDBAS-CLI-43-B: Parses -T [2026-02-14]', () {
        final args = parser.parse(['-T']);
        expect(args.topRepo, isTrue);
      });

      test('BLDBAS-CLI-44: Parses -b [2026-02-12]', () {
        final args = parser.parse(['-b']);
        expect(args.buildOrder, isTrue);
      });

      test('BLDBAS-CLI-45: Parses -n [2026-02-12]', () {
        final args = parser.parse(['-n']);
        expect(args.dryRun, isTrue);
      });

      test('BLDBAS-CLI-46: Parses -l [2026-02-12]', () {
        final args = parser.parse(['-l']);
        expect(args.listOnly, isTrue);
      });

      test('BLDBAS-CLI-47: Parses -f [2026-02-12]', () {
        final args = parser.parse(['-f']);
        expect(args.force, isTrue);
      });
    });

    group('bundled short options', () {
      test('BLDBAS-CLI-48: Parses -rv bundled [2026-02-12]', () {
        final args = parser.parse(['-rv']);
        expect(args.recursive, isTrue);
        expect(args.verbose, isTrue);
      });

      test('BLDBAS-CLI-49: Parses -rvb bundled [2026-02-12]', () {
        final args = parser.parse(['-rvb']);
        expect(args.recursive, isTrue);
        expect(args.verbose, isTrue);
        expect(args.buildOrder, isTrue);
      });
    });

    group('commands', () {
      test('BLDBAS-CLI-50: Parses single command [2026-02-12]', () {
        final args = parser.parse([':cleanup']);
        expect(args.commands, equals(['cleanup']));
      });

      test('BLDBAS-CLI-51: Parses multiple commands [2026-02-12]', () {
        final args = parser.parse([':cleanup', ':compile']);
        expect(args.commands, equals(['cleanup', 'compile']));
      });

      test('BLDBAS-CLI-52: Parses command with options [2026-02-12]', () {
        final args = parser.parse(['-r', ':cleanup', ':compile']);
        expect(args.recursive, isTrue);
        expect(args.commands, equals(['cleanup', 'compile']));
      });
    });

    group('per-command options', () {
      test('BLDBAS-CLI-53: Parses per-command --project [2026-02-12]', () {
        final args = parser.parse([':cleanup', '--project=tom_*']);

        expect(args.commands, equals(['cleanup']));
        expect(args.commandArgs['cleanup'], isNotNull);
        expect(args.commandArgs['cleanup']!.projectPatterns, equals(['tom_*']));
      });

      test('BLDBAS-CLI-54: Parses per-command --exclude [2026-02-12]', () {
        final args = parser.parse([':compile', '--exclude=*.bak']);

        expect(args.commandArgs['compile']!.excludePatterns, equals(['*.bak']));
      });

      test('BLDBAS-CLI-55: Parses per-command custom options [2026-02-12]', () {
        final args = parser.parse([':test', '--failed', '--coverage']);

        expect(args.commandArgs['test']!.options['failed'], isTrue);
        expect(args.commandArgs['test']!.options['coverage'], isTrue);
      });

      test(
        'BLDBAS-CLI-56: Parses multiple commands with per-command options [2026-02-12]',
        () {
          final args = parser.parse([
            ':cleanup',
            '--project=tom_*',
            ':compile',
            '--project=d4rt_*',
          ]);

          expect(args.commands, equals(['cleanup', 'compile']));
          expect(
            args.commandArgs['cleanup']!.projectPatterns,
            equals(['tom_*']),
          );
          expect(
            args.commandArgs['compile']!.projectPatterns,
            equals(['d4rt_*']),
          );
        },
      );
    });

    group('positional arguments', () {
      test('BLDBAS-CLI-57: Captures positional args at start [2026-02-12]', () {
        final args = parser.parse(['script.dart']);
        expect(args.positionalArgs, equals(['script.dart']));
      });

      test(
        'BLDBAS-CLI-58: Captures positional args before options [2026-02-12]',
        () {
          final args = parser.parse(['file1.dart', 'file2.dart', '-v']);
          expect(args.positionalArgs, equals(['file1.dart', 'file2.dart']));
          expect(args.verbose, isTrue);
        },
      );

      test(
        'BLDBAS-CLI-59: Captures positional args before commands [2026-02-12]',
        () {
          final args = parser.parse(['config.yaml', ':build']);
          expect(args.positionalArgs, equals(['config.yaml']));
          expect(args.commands, equals(['build']));
        },
      );
    });

    group('extra options', () {
      test('BLDBAS-CLI-60: Captures unknown options [2026-02-12]', () {
        final args = parser.parse(['--custom-flag']);
        expect(args.extraOptions['custom-flag'], isTrue);
      });

      test('BLDBAS-CLI-61: Captures unknown options with values [2026-02-12]', () {
        final args = parser.parse(['--custom-option=value']);
        expect(args.extraOptions['custom-option'], equals('value'));
      });
    });

    group('complex command lines', () {
      test('BLDBAS-CLI-62: Parses buildkit-style command [2026-02-12]', () {
        final args = parser.parse([
          '-s',
          '.',
          '-r',
          '-p',
          'tom_*',
          ':cleanup',
          ':compile',
        ]);

        expect(args.scan, equals('.'));
        expect(args.recursive, isTrue);
        expect(args.projectPatterns, equals(['tom_*']));
        expect(args.commands, equals(['cleanup', 'compile']));
      });

      test('BLDBAS-CLI-63: Parses testkit-style command [2026-02-12]', () {
        final args = parser.parse([
          '-v',
          ':test',
          '--failed',
          '--test-args=--name parser',
        ]);

        expect(args.verbose, isTrue);
        expect(args.commands, equals(['test']));
        expect(args.commandArgs['test']!.options['failed'], isTrue);
        expect(
          args.commandArgs['test']!.options['test-args'],
          equals('--name parser'),
        );
      });

      test('BLDBAS-CLI-64: Parses git command line [2026-02-12]', () {
        final args = parser.parse([
          '-s',
          '.',
          '-r',
          '--inner-first-git',
          ':gitstatus',
          ':commit',
        ]);

        expect(args.scan, equals('.'));
        expect(args.recursive, isTrue);
        expect(args.innerFirstGit, isTrue);
        expect(args.commands, equals(['gitstatus', 'commit']));
      });
    });

    group('conflicting abbreviations', () {
      test('BLDBAS-CLI-65: Short option -c resolves to current command option '
          'when multiple commands share same abbr [2026-02-14]', () {
        // Simulates the buildkit scenario where both 'runner' (command option)
        // and 'execute' (condition option) use abbr 'c'.
        final tool = ToolDefinition(
          name: 'test-tool',
          description: 'Test tool with conflicting abbreviations',
          version: '1.0',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(
              name: 'runner',
              description: 'Runner command',
              options: [
                OptionDefinition.option(
                  name: 'command',
                  abbr: 'c',
                  description: 'Runner command option',
                ),
              ],
            ),
            CommandDefinition(
              name: 'execute',
              description: 'Execute command',
              options: [
                OptionDefinition.option(
                  name: 'condition',
                  abbr: 'c',
                  description: 'Execute condition option',
                ),
              ],
            ),
          ],
        );
        final toolParser = CliArgParser(toolDefinition: tool);

        // When using -c after :execute, it should resolve to 'condition'
        // (execute's option), not 'command' (runner's option).
        final args = toolParser.parse([
          '-s',
          '.',
          ':execute',
          '-c',
          'dart.exists',
          'echo',
          'test',
        ]);

        expect(args.commands, equals(['execute']));
        final perCmd = args.commandArgs['execute'];
        expect(perCmd, isNotNull, reason: 'execute per-cmd should exist');
        expect(
          perCmd!.options['condition'],
          equals('dart.exists'),
          reason: '-c after :execute should resolve to condition, not command',
        );
        expect(
          perCmd.options['command'],
          isNull,
          reason: 'command should not be set when -c is used in :execute',
        );
      });

      test('BLDBAS-CLI-66: Short option -c resolves correctly for each command '
          'context [2026-02-14]', () {
        final tool = ToolDefinition(
          name: 'test-tool',
          description: 'Test tool with conflicting abbreviations',
          version: '1.0',
          mode: ToolMode.multiCommand,
          commands: [
            CommandDefinition(
              name: 'runner',
              description: 'Runner command',
              options: [
                OptionDefinition.option(
                  name: 'command',
                  abbr: 'c',
                  description: 'Runner command option',
                ),
              ],
            ),
            CommandDefinition(
              name: 'execute',
              description: 'Execute command',
              options: [
                OptionDefinition.option(
                  name: 'condition',
                  abbr: 'c',
                  description: 'Execute condition option',
                ),
              ],
            ),
          ],
        );
        final toolParser = CliArgParser(toolDefinition: tool);

        // When using -c after :runner, it should resolve to 'command'
        final args = toolParser.parse(['-s', '.', ':runner', '-c', 'build']);

        expect(args.commands, equals(['runner']));
        final perCmd = args.commandArgs['runner'];
        expect(perCmd, isNotNull);
        expect(
          perCmd!.options['command'],
          equals('build'),
          reason: '-c after :runner should resolve to command',
        );
      });
    });

    group('nested tool options', () {
      test('BLDBAS-CLI-67: Parses --nested flag [2026-02-22]', () {
        final args = parser.parse(['--nested']);
        expect(args.nested, isTrue);
      });

      test('BLDBAS-CLI-68: Parses --dump-definitions flag [2026-02-22]', () {
        final args = parser.parse(['--dump-definitions']);
        expect(args.dumpDefinitions, isTrue);
      });

      test('BLDBAS-CLI-69: nested defaults to false [2026-02-22]', () {
        const args = CliArgs();
        expect(args.nested, isFalse);
      });

      test('BLDBAS-CLI-70: dumpDefinitions defaults to false [2026-02-22]', () {
        const args = CliArgs();
        expect(args.dumpDefinitions, isFalse);
      });

      test('BLDBAS-CLI-71: --nested combined with command [2026-02-22]', () {
        final args = parser.parse(['--nested', ':build']);
        expect(args.nested, isTrue);
        expect(args.commands, equals(['build']));
      });

      test('BLDBAS-CLI-72: --nested combined with --help [2026-02-22]', () {
        final args = parser.parse(['--nested', '--help']);
        expect(args.nested, isTrue);
        expect(args.help, isTrue);
      });

      test(
        'BLDBAS-CLI-73: --dump-definitions ignores other flags [2026-02-22]',
        () {
          final args = parser.parse(['--dump-definitions', '-v', ':build']);
          expect(args.dumpDefinitions, isTrue);
          expect(args.verbose, isTrue);
          expect(args.commands, equals(['build']));
        },
      );
    });

    group('isHelpMode', () {
      test('BLDBAS-CLI-74: isHelpMode true when help set [2026-02-22]', () {
        const args = CliArgs(help: true);
        expect(args.isHelpMode, isTrue);
      });

      test('BLDBAS-CLI-75: isHelpMode true when version set [2026-02-22]', () {
        const args = CliArgs(version: true);
        expect(args.isHelpMode, isTrue);
      });

      test('BLDBAS-CLI-76: isHelpMode true when listOnly set [2026-02-22]', () {
        const args = CliArgs(listOnly: true);
        expect(args.isHelpMode, isTrue);
      });

      test('BLDBAS-CLI-77: isHelpMode true when guide set [2026-02-22]', () {
        const args = CliArgs(guide: true);
        expect(args.isHelpMode, isTrue);
      });

      test('BLDBAS-CLI-78: isHelpMode false when none set [2026-02-22]', () {
        const args = CliArgs();
        expect(args.isHelpMode, isFalse);
      });
    });

    group('withResolvedStrings preserves nested fields', () {
      test(
        'BLDBAS-CLI-79: withResolvedStrings preserves nested=true [2026-02-22]',
        () {
          const args = CliArgs(nested: true);
          final resolved = args.withResolvedStrings((s) => s);
          expect(resolved.nested, isTrue);
        },
      );

      test(
        'BLDBAS-CLI-80: withResolvedStrings preserves dumpDefinitions=true [2026-02-22]',
        () {
          const args = CliArgs(dumpDefinitions: true);
          final resolved = args.withResolvedStrings((s) => s);
          expect(resolved.dumpDefinitions, isTrue);
        },
      );

      test(
        'BLDBAS-CLI-105: withResolvedStrings keeps and resolves each '
        "command's positional arguments [2026-12-04]",
        () {
          final args = parser.parse([':a', 'x', ':b', 'y']);
          final resolved = args.withResolvedStrings((s) => s.toUpperCase());
          expect(resolved.commandArgs['a']!.positionalArgs, ['X']);
          expect(resolved.commandArgs['b']!.positionalArgs, ['Y']);
        },
      );
    });

    group('global flags after command name', () {
      test(
        'BLDBAS-CLI-81: --dry-run after command routes to global state [2026-02-28]',
        () {
          final args = parser.parse([':compiler', '--dry-run']);
          expect(args.dryRun, isTrue);
          expect(args.commands, equals(['compiler']));
        },
      );

      test(
        'BLDBAS-CLI-82: --verbose after command routes to global state [2026-02-28]',
        () {
          final args = parser.parse([':compiler', '--verbose']);
          expect(args.verbose, isTrue);
          expect(args.commands, equals(['compiler']));
        },
      );

      test(
        'BLDBAS-CLI-83: -n shorthand after command routes to global dry-run [2026-02-28]',
        () {
          final args = parser.parse([':compiler', '-n']);
          expect(args.dryRun, isTrue);
          expect(args.commands, equals(['compiler']));
        },
      );

      test(
        'BLDBAS-CLI-84: custom flag after command still goes to per-command [2026-02-28]',
        () {
          final args = parser.parse([':compiler', '--all-platforms']);
          expect(args.dryRun, isFalse);
          expect(
            args.commandArgs['compiler']?.options['all-platforms'],
            isTrue,
          );
        },
      );

      test(
        'BLDBAS-CLI-85: --dry-run before command same as after command [2026-02-28]',
        () {
          final before = parser.parse(['--dry-run', ':compiler']);
          final after = parser.parse([':compiler', '--dry-run']);
          expect(before.dryRun, isTrue);
          expect(after.dryRun, isTrue);
          expect(before.commands, equals(['compiler']));
          expect(after.commands, equals(['compiler']));
        },
      );
    });
  });

  group('BLDBAS-CLI-86+: macro/define greedy positional parsing', () {
    late CliArgParser parser;
    setUp(() {
      parser = CliArgParser();
    });

    test('BLDBAS-CLI-86: :command token after :macro is treated as positional arg, '
        'not a new command [2026-05-30]', () {
      // Simulates: buildkit :macro vc=:v $1 :comp $2
      // (with $1/$2 already substituted or literal)
      final args = parser.parse([':macro', 'vc=:v', r'$1', ':comp', r'$2']);
      expect(args.commands, equals(['macro']));
      expect(args.positionalArgs, equals(['vc=:v', r'$1', ':comp', r'$2']));
    });

    test(
      'BLDBAS-CLI-87: :command token after :define is treated as positional arg, '
      'not a new command [2026-05-30]',
      () {
        final args = parser.parse([
          ':define',
          'prefix=hello',
          ':other',
          'extra',
        ]);
        expect(args.commands, equals(['define']));
        expect(
          args.positionalArgs,
          equals(['prefix=hello', ':other', 'extra']),
        );
      },
    );

    test(
      'BLDBAS-CLI-88: :command before :macro is still a regular command [2026-05-30]',
      () {
        final args = parser.parse([':comp', ':macro', 'vc=:v', ':other']);
        expect(args.commands, equals(['comp', 'macro']));
        // 'vc=:v' and ':other' are both positional — ':macro' activates the
        // greedy mode so ':other' is absorbed as a positional arg, not a command
        expect(args.positionalArgs, equals(['vc=:v', ':other']));
      },
    );

    test('BLDBAS-CLI-89: Parses --modes as global flag [2026-06-14]', () {
      final args = parser.parse(['--modes', 'DEV', ':simple']);
      expect(args.modes, equals(['DEV']));
      expect(args.commands, equals(['simple']));
    });

    test(
      'BLDBAS-CLI-90: Parses --modes with comma-separated values [2026-06-14]',
      () {
        final args = parser.parse(['--modes', 'DEV,CI', ':simple']);
        expect(args.modes, equals(['DEV', 'CI']));
      },
    );

    test('BLDBAS-CLI-91: --modes after command is still global [2026-06-14]', () {
      final args = parser.parse([':simple', '--modes', 'PROD']);
      expect(args.modes, equals(['PROD']));
      expect(args.commands, equals(['simple']));
    });

    test('BLDBAS-CLI-92: modes defaults to empty list [2026-06-14]', () {
      final args = parser.parse([':simple']);
      expect(args.modes, isEmpty);
    });
  });

  group('command option vs global flag collision', () {
    ToolDefinition buildVersionerLikeTool() => ToolDefinition(
      name: 'test-tool',
      description:
          'Tool whose command declares a value option colliding '
          'with the global --version flag',
      version: '1.0',
      mode: ToolMode.multiCommand,
      commands: [
        CommandDefinition(
          name: 'versioner',
          description: 'Versioner command',
          options: [
            OptionDefinition.option(
              name: 'version',
              description: 'Override version string',
            ),
          ],
        ),
      ],
    );

    test('BLDBAS-CLI-93: per-command --version with a value routes to the command, '
        'not the global version flag [2026-06-14]', () {
      // Regression for VER_OVR01: `buildkit :versioner --version 9.9.9` was
      // hijacked by the global --version print-version flag, dropping 9.9.9
      // and skipping the command entirely.
      final toolParser = CliArgParser(toolDefinition: buildVersionerLikeTool());
      final args = toolParser.parse([':versioner', '--version', '9.9.9']);

      expect(args.commands, equals(['versioner']));
      expect(
        args.version,
        isFalse,
        reason:
            'global version flag must NOT be set when --version carries '
            'a value for a command that declares it',
      );
      expect(
        args.commandArgs['versioner']!.options['version'],
        equals('9.9.9'),
        reason: 'the value 9.9.9 must reach the command option',
      );
    });

    test(
      'BLDBAS-CLI-94: bare per-command --version (no value) still sets the global '
      'version flag [2026-06-14]',
      () {
        // A bare --version with no value preserves the print-version behavior.
        final toolParser = CliArgParser(
          toolDefinition: buildVersionerLikeTool(),
        );
        final args = toolParser.parse([':versioner', '--version']);

        expect(
          args.version,
          isTrue,
          reason: 'bare --version (no value) falls through to the global flag',
        );
        expect(
          args.commandArgs['versioner']!.options['version'],
          isNull,
          reason: 'no value means the command option is not populated',
        );
      },
    );

    test(
      'BLDBAS-CLI-95: per-command --version=value (eq form) routes to the command '
      '[2026-06-14]',
      () {
        final toolParser = CliArgParser(
          toolDefinition: buildVersionerLikeTool(),
        );
        final args = toolParser.parse([':versioner', '--version=2.0.0']);

        expect(args.version, isFalse);
        expect(
          args.commandArgs['versioner']!.options['version'],
          equals('2.0.0'),
        );
      },
    );
  });

  group('CliArgs field carry-through', () {
    test('BLDBAS-CLI-96: _fieldsOf covers every CliArgs constructor field '
        '[2026-08-04]', () {
      expect(
        _fieldsOf(const CliArgs()).keys.toSet(),
        equals(_constructorFieldNames()),
        reason:
            'A field was added to CliArgs but not to _fieldsOf in this test. '
            'Add it there so the carry-through tests below cover it, and '
            'make sure CliArgs.copyWith carries it too.',
      );
    });

    test('BLDBAS-CLI-97: the populated fixture differs from the defaults in every '
        'field [2026-08-04]', () {
      final defaults = _fieldsOf(const CliArgs());
      final populated = _fieldsOf(_populatedArgs);

      for (final name in populated.keys) {
        expect(
          populated[name],
          isNot(equals(defaults[name])),
          reason:
              'Field "$name" has its default value in _populatedArgs, so a '
              'copy that drops it would still look correct. Give it a '
              'distinct value.',
        );
      }
    });

    test('BLDBAS-CLI-98: withResolvedStrings carries every field through '
        '[2026-08-04]', () {
      final resolved = _populatedArgs.withResolvedStrings((s) => s);

      expect(_fieldsOf(resolved), equals(_fieldsOf(_populatedArgs)));
    });

    test('BLDBAS-CLI-99: copyWith carries every field through [2026-08-04]', () {
      expect(
        _fieldsOf(_populatedArgs.copyWith()),
        equals(_fieldsOf(_populatedArgs)),
      );
    });

    test(
      'BLDBAS-CLI-100: --exclude-dev survives placeholder resolution [2026-08-04]',
      () {
        final args = CliArgParser().parse(['--exclude-dev']);
        final resolved = args.withResolvedStrings((s) => s);

        expect(resolved.excludeDev, isTrue);
        expect(
          resolved
              .toProjectTraversalInfo(executionRoot: '.')
              .includeDevDependencies,
          isFalse,
        );
      },
    );

    test('BLDBAS-CLI-101: withResolvedStrings still resolves the string fields '
        '[2026-08-04]', () {
      final resolved = _populatedArgs.withResolvedStrings(
        (s) => s.toUpperCase(),
      );

      expect(resolved.positionalArgs, equals(['POS']));
      expect(resolved.extraOptions['extra'], equals('X'));
      expect(resolved.commandArgs['build']!.options['opt'], equals('V'));
      // Non-string configuration is left alone.
      expect(resolved.excludePatterns, equals(['ex']));
      expect(resolved.commands, equals(['build']));
    });
  });
}

/// A [CliArgs] whose every field differs from the constructor default.
///
/// Used by the carry-through tests: a copy that silently drops a field falls
/// back to that field's default, which is only detectable if the source value
/// is not the default already. BLDBAS-CLI-97 enforces that property.
const CliArgs _populatedArgs = CliArgs(
  scan: 'sub/dir',
  recursive: true,
  notRecursive: true,
  root: '/root',
  bareRoot: true,
  scanExplicitlySet: true,
  recursiveExplicitlySet: true,
  excludePatterns: ['ex'],
  excludeProjects: ['exp'],
  recursionExclude: ['rex'],
  projectPatterns: ['pp'],
  groups: ['gg'],
  natureSelectors: ['nat'],
  allowEmpty: true,
  modes: ['mode'],
  modules: ['mod'],
  skipModules: ['skip'],
  innerFirstGit: true,
  outerFirstGit: true,
  topRepo: true,
  buildOrder: false,
  excludeDev: true,
  includeDev: true,
  workspaceRecursion: true,
  verbose: true,
  dryRun: true,
  listOnly: true,
  force: true,
  guide: true,
  dumpConfig: true,
  configPath: 'cfg.yaml',
  help: true,
  version: true,
  noSkip: true,
  manifest: 'elsewhere/repos.yaml',
  nested: true,
  dumpDefinitions: true,
  completion: 'bash',
  includeTestProjects: true,
  testProjectsOnly: true,
  positionalArgs: ['pos'],
  passthroughArgs: ['--rest'],
  commands: ['build'],
  commandArgs: {
    'build': PerCommandArgs(
      commandName: 'build',
      projectPatterns: ['cp'],
      excludePatterns: ['ce'],
      options: {'opt': 'v'},
    ),
  },
  commandOccurrences: [
    PerCommandArgs(
      commandName: 'build',
      projectPatterns: ['cp'],
      excludePatterns: ['ce'],
      options: {'opt': 'v'},
      positionalArgs: ['occ'],
    ),
  ],
  extraOptions: {'extra': 'x'},
  argumentErrors: ['`-s-`: refused'],
);

/// Every field of [CliArgs], projected onto values that compare by value.
///
/// [PerCommandArgs] has no `==`, so `commandArgs` is projected onto its
/// contents; everything else is read straight off the instance. The key set is
/// checked against the constructor's parameter list by BLDBAS-CLI-96, which is what
/// makes the carry-through tests catch a *future* field rather than only the
/// ones known when they were written.
Map<String, Object?> _fieldsOf(CliArgs a) => {
  'scan': a.scan,
  'recursive': a.recursive,
  'notRecursive': a.notRecursive,
  'root': a.root,
  'bareRoot': a.bareRoot,
  'scanExplicitlySet': a.scanExplicitlySet,
  'recursiveExplicitlySet': a.recursiveExplicitlySet,
  'excludePatterns': a.excludePatterns,
  'excludeProjects': a.excludeProjects,
  'recursionExclude': a.recursionExclude,
  'projectPatterns': a.projectPatterns,
  'groups': a.groups,
  'natureSelectors': a.natureSelectors,
  'allowEmpty': a.allowEmpty,
  'modes': a.modes,
  'modules': a.modules,
  'skipModules': a.skipModules,
  'innerFirstGit': a.innerFirstGit,
  'outerFirstGit': a.outerFirstGit,
  'topRepo': a.topRepo,
  'buildOrder': a.buildOrder,
  'excludeDev': a.excludeDev,
  'includeDev': a.includeDev,
  'workspaceRecursion': a.workspaceRecursion,
  'verbose': a.verbose,
  'dryRun': a.dryRun,
  'listOnly': a.listOnly,
  'force': a.force,
  'guide': a.guide,
  'dumpConfig': a.dumpConfig,
  'configPath': a.configPath,
  'help': a.help,
  'version': a.version,
  'noSkip': a.noSkip,
  'manifest': a.manifest,
  'nested': a.nested,
  'dumpDefinitions': a.dumpDefinitions,
  'completion': a.completion,
  'includeTestProjects': a.includeTestProjects,
  'testProjectsOnly': a.testProjectsOnly,
  'positionalArgs': a.positionalArgs,
  'passthroughArgs': a.passthroughArgs,
  'commands': a.commands,
  'commandArgs': a.commandArgs.map(
    (name, per) => MapEntry(name, <Object?>[
      per.commandName,
      per.projectPatterns,
      per.excludePatterns,
      per.options,
    ]),
  ),
  'commandOccurrences': [
    for (final per in a.commandOccurrences)
      <Object?>[per.projectPatterns, per.excludePatterns, per.options,
        per.positionalArgs],
  ],
  'extraOptions': a.extraOptions,
  'argumentErrors': a.argumentErrors,
};

/// The `this.<field>` parameter names of the `CliArgs` constructor, read from
/// the source so the test cannot drift from the class it guards.
Set<String> _constructorFieldNames() {
  final source = File(
    p.join('lib', 'src', 'v2', 'core', 'cli_arg_parser.dart'),
  );
  expect(
    source.existsSync(),
    isTrue,
    reason:
        'Expected to read ${source.path} relative to the package root; run '
        'the suite from the tom_build_base directory.',
  );

  final text = source.readAsStringSync();
  final start = text.indexOf('const CliArgs({');
  expect(start, greaterThan(-1), reason: 'CliArgs constructor not found.');
  final end = text.indexOf('});', start);
  expect(end, greaterThan(start), reason: 'CliArgs constructor not closed.');

  final body = text.substring(start, end);
  return RegExp(
    r'this\.(\w+)',
  ).allMatches(body).map((m) => m.group(1)!).toSet();
}
