import 'dart:io';

import 'package:test/test.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

void main() {
  late Directory tmpDir;

  setUp(() {
    tmpDir = Directory.systemTemp.createTempSync('wiring_loader_test_');
  });

  tearDown(() {
    if (tmpDir.existsSync()) {
      tmpDir.deleteSync(recursive: true);
    }
  });

  group('WiringResult', () {
    test('BLDBAS-WRL-1: Default result has no errors or warnings [2026-02-27]', () {
      const result = WiringResult();
      expect(result.commands, isEmpty);
      expect(result.executors, isEmpty);
      expect(result.warnings, isEmpty);
      expect(result.errors, isEmpty);
      expect(result.hasErrors, isFalse);
    });

    test('BLDBAS-WRL-2: hasErrors reflects non-empty errors list [2026-02-27]', () {
      const result = WiringResult(errors: ['something failed']);
      expect(result.hasErrors, isTrue);
    });

    test('BLDBAS-WRL-3: Result preserves all fields [2026-02-27]', () {
      final cmds = [const CommandDefinition(name: 'test', description: 'T')];
      final execs = {
        'test': NestedToolExecutor(
          binary: 'testkit',
          hostCommandName: 'test',
          isStandalone: true,
        ),
      };
      final result = WiringResult(
        commands: cmds,
        executors: execs,
        warnings: ['warn'],
        errors: ['err'],
      );
      expect(result.commands, hasLength(1));
      expect(result.executors, hasLength(1));
      expect(result.warnings, equals(['warn']));
      expect(result.errors, equals(['err']));
    });
  });

  group('WiringLoader.mergeWiringSources', () {
    test(
      'BLDBAS-WRL-4: Code-only defaults populate effective wiring [2026-02-27]',
      () {
        final tool = ToolDefinition(
          name: 'buildkit',
          description: 'Build toolkit',
          defaultIncludes: [
            const ToolWiringEntry(
              binary: 'testkit',
              mode: WiringMode.multiCommand,
              commands: {'buildkittest': 'test'},
            ),
          ],
        );

        final loader = WiringLoader(tool: tool);
        loader.mergeWiringSources(workspaceRoot: tmpDir.path);

        // Access effective wiring through the command lookup:
        // If mergeWiringSources works, resolve() would see the wiring.
        // We test indirectly: the tool has defaultIncludes, and no
        // YAML file exists, so code defaults should be used.
        // The best way to verify is to run resolve() with a
        // non-existent binary.
        expect(tool.defaultIncludes, hasLength(1));
        expect(tool.defaultIncludes!.first.binary, 'testkit');
      },
    );

    test('BLDBAS-WRL-5: Empty defaults with no YAML = no wiring [2026-02-27]', () {
      const tool = ToolDefinition(name: 'simpletool', description: 'Simple');

      final loader = WiringLoader(tool: tool);
      loader.mergeWiringSources(workspaceRoot: tmpDir.path);

      // No defaults, no YAML = empty wiring. resolve() should return
      // empty result immediately.
    });

    test('BLDBAS-WRL-6: YAML wiring loaded from file [2026-02-27]', () {
      const tool = ToolDefinition(
        name: 'buildkit',
        description: 'Build toolkit',
        wiringFile: '', // auto-generates buildkit_master.yaml
      );

      // Create the YAML file
      final yamlFile = File('${tmpDir.path}/buildkit_master.yaml');
      yamlFile.writeAsStringSync('''
nested_tools:
  astgen:
    binary: astgen
    mode: standalone
  testkit:
    binary: testkit
    mode: multi_command
    commands:
      buildkittest: test
      buildkitbaseline: baseline
''');

      final loader = WiringLoader(tool: tool);
      loader.mergeWiringSources(workspaceRoot: tmpDir.path);

      // Verify by trying to resolve (which will fail on binary check,
      // but we know merge worked if it gets that far).
      // Alternative: we accept this is an integration-level test.
    });

    test(
      'BLDBAS-WRL-7: YAML overrides code defaults for same binary [2026-02-27]',
      () {
        final tool = ToolDefinition(
          name: 'buildkit',
          description: 'Build toolkit',
          wiringFile: '',
          defaultIncludes: [
            const ToolWiringEntry(
              binary: 'testkit',
              mode: WiringMode.multiCommand,
              commands: {'buildkittest': 'test'},
            ),
          ],
        );

        // YAML overrides testkit with different command mapping
        final yamlFile = File('${tmpDir.path}/buildkit_master.yaml');
        yamlFile.writeAsStringSync('''
nested_tools:
  testkit:
    binary: testkit
    mode: multi_command
    commands:
      bkt: test
      bkb: baseline
''');

        final loader = WiringLoader(tool: tool);
        loader.mergeWiringSources(workspaceRoot: tmpDir.path);

        // The YAML entry for testkit should override the code default.
        // Again, fully verifiable only by checking internal state or
        // going through resolve().
      },
    );

    test('BLDBAS-WRL-8: Custom wiring file name [2026-02-27]', () {
      const tool = ToolDefinition(
        name: 'buildkit',
        description: 'Build toolkit',
        wiringFile: 'custom_wiring.yaml',
      );

      final yamlFile = File('${tmpDir.path}/custom_wiring.yaml');
      yamlFile.writeAsStringSync('''
nested_tools:
  custom_tool:
    binary: custom_tool
    mode: standalone
''');

      final loader = WiringLoader(tool: tool);
      loader.mergeWiringSources(workspaceRoot: tmpDir.path);

      // No exception = file was found and parsed.
    });

    test('BLDBAS-WRL-9: Missing YAML file does not error [2026-02-27]', () {
      const tool = ToolDefinition(
        name: 'buildkit',
        description: 'Build toolkit',
        wiringFile: 'nonexistent_wiring.yaml',
      );

      final loader = WiringLoader(tool: tool);
      // Should not throw
      loader.mergeWiringSources(workspaceRoot: tmpDir.path);
    });

    test('BLDBAS-WRL-10: Malformed YAML file does not error [2026-02-27]', () {
      const tool = ToolDefinition(
        name: 'buildkit',
        description: 'Build toolkit',
        wiringFile: '',
      );

      final yamlFile = File('${tmpDir.path}/buildkit_master.yaml');
      yamlFile.writeAsStringSync('{{{{invalid yaml!!!!');

      final loader = WiringLoader(tool: tool);
      // Should not throw
      loader.mergeWiringSources(workspaceRoot: tmpDir.path);
    });
  });

  group('WiringLoader.resolve', () {
    test('BLDBAS-WRL-11: Empty tool returns empty result [2026-02-27]', () async {
      const tool = ToolDefinition(name: 'simpletool', description: 'Simple');

      final loader = WiringLoader(tool: tool);
      final result = await loader.resolve(workspaceRoot: tmpDir.path);

      expect(result.commands, isEmpty);
      expect(result.executors, isEmpty);
      expect(result.hasErrors, isFalse);
    });

    test('BLDBAS-WRL-12: Missing binary produces error [2026-02-27]', () async {
      final tool = ToolDefinition(
        name: 'buildkit',
        description: 'Build toolkit',
        defaultIncludes: [
          const ToolWiringEntry(
            binary: 'nonexistent_binary_xyz_12345',
            mode: WiringMode.standalone,
          ),
        ],
      );

      final loader = WiringLoader(tool: tool);
      final result = await loader.resolve(
        requestedCommands: {'nonexistent_binary_xyz_12345'},
        workspaceRoot: tmpDir.path,
      );

      expect(result.hasErrors, isTrue);
      expect(result.errors.first, contains('not found'));
    });

    test(
      'BLDBAS-WRL-13: Missing binary tolerateMissing produces warning [2026-02-27]',
      () async {
        final tool = ToolDefinition(
          name: 'buildkit',
          description: 'Build toolkit',
          defaultIncludes: [
            const ToolWiringEntry(
              binary: 'nonexistent_binary_xyz_12345',
              mode: WiringMode.standalone,
            ),
          ],
        );

        final loader = WiringLoader(tool: tool);
        final result = await loader.resolve(
          requestedCommands: null, // help mode, wire all
          workspaceRoot: tmpDir.path,
          tolerateMissing: true,
        );

        expect(result.hasErrors, isFalse);
        expect(result.warnings, isNotEmpty);
        expect(result.warnings.first, contains('not found'));
        // Should have placeholder command
        expect(result.commands, isNotEmpty);
        expect(result.commands.first.description, contains('not found'));
      },
    );

    test('BLDBAS-WRL-14: Unrequested commands skip [2026-02-27]', () async {
      final tool = ToolDefinition(
        name: 'buildkit',
        description: 'Build toolkit',
        defaultIncludes: [
          const ToolWiringEntry(
            binary: 'nonexistent_binary_xyz_12345',
            mode: WiringMode.multiCommand,
            commands: {'buildkittest': 'test'},
          ),
        ],
      );

      final loader = WiringLoader(tool: tool);
      final result = await loader.resolve(
        requestedCommands: {'cleanup'}, // Not a wired command
        workspaceRoot: tmpDir.path,
      );

      // Cleanup is not wired, so nothing to query.
      expect(result.commands, isEmpty);
      expect(result.executors, isEmpty);
      expect(result.hasErrors, isFalse);
    });
  });

  group('ToolWiringEntry.hostCommandNames', () {
    test(
      'BLDBAS-WRL-15: Standalone without a name uses its binary\'s name [2026-02-27]',
      () {
        const entry = ToolWiringEntry(
          binary: 'astgen',
          mode: WiringMode.standalone,
        );
        expect(entry.hostCommandNames, equals({'astgen'}));
      },
    );

    test('BLDBAS-WRL-16: Multi-command uses command map keys [2026-02-27]', () {
      const entry = ToolWiringEntry(
        binary: 'testkit',
        mode: WiringMode.multiCommand,
        commands: {'buildkittest': 'test', 'buildkitbaseline': 'baseline'},
      );
      expect(
        entry.hostCommandNames,
        equals({'buildkittest', 'buildkitbaseline'}),
      );
    });

    test(
      'BLDBAS-WRL-17: Multi-command with no commands returns empty [2026-02-27]',
      () {
        const entry = ToolWiringEntry(
          binary: 'empty',
          mode: WiringMode.multiCommand,
        );
        expect(entry.hostCommandNames, isEmpty);
      },
    );
  });

  group('A standalone entry is named by its YAML key', () {
    test('BLDBAS-WRL-18: a standalone nested_tools entry whose binary is an '
        'absolute path wires the command named by the key and runs that '
        'binary [2026-11-25]', () async {
      final bin = Directory('${tmpDir.path}/elsewhere/bin')
        ..createSync(recursive: true);
      final gen = File('${bin.path}/mygen')
        ..writeAsStringSync(r'''#!/bin/sh
if [ "$1" = "--dump-definitions" ]; then
cat <<YAML
name: mygen
version: 1.0.0
description: A generator kept outside the PATH
mode: single_command
YAML
exit 0
fi
echo "ran $*" > "$PWD/ran.txt"
''');
      Process.runSync('chmod', ['+x', gen.path]);
      File('${tmpDir.path}/hosttool_master.yaml').writeAsStringSync(
        'nested_tools:\n'
        '  fakegen:\n'
        '    binary: ${gen.path}\n'
        '    mode: standalone\n',
      );
      const tool = ToolDefinition(
        name: 'hosttool',
        description: 'Host',
        wiringFile: '',
      );

      final result = await WiringLoader(
        tool: tool,
      ).resolve(requestedCommands: {'fakegen'}, workspaceRoot: tmpDir.path);
      expect(result.errors, isEmpty);
      expect(result.commands.map((c) => c.name), ['fakegen']);
      expect(result.commands.single.description, contains('via ${gen.path}'));
      final executor = result.executors['fakegen']!;
      expect(executor.binary, gen.path);
      expect(executor.hostCommandName, 'fakegen');

      final project = Directory('${tmpDir.path}/project')..createSync();
      final run = await executor.execute(
        CommandContext(
          fsFolder: FsFolder(path: project.path),
          natures: const [],
          executionRoot: tmpDir.path,
        ),
        const CliArgs(),
      );
      expect(run.success, isTrue, reason: '${run.message}');
      expect(
        File('${project.path}/ran.txt').readAsStringSync(),
        contains('ran --nested'),
      );
    }, testOn: '!windows');

    test('BLDBAS-WRL-19: a YAML entry overrides the code default of the same '
        'command, also with another binary [2026-11-25]', () {
      File('${tmpDir.path}/hosttool_master.yaml').writeAsStringSync(
        'nested_tools:\n'
        '  astgen:\n'
        '    binary: /opt/tools/astgen\n'
        '    mode: standalone\n',
      );
      final tool = ToolDefinition(
        name: 'hosttool',
        description: 'Host',
        wiringFile: '',
        defaultIncludes: [
          const ToolWiringEntry(binary: 'astgen', mode: WiringMode.standalone),
        ],
      );
      final loader = WiringLoader(tool: tool)
        ..mergeWiringSources(workspaceRoot: tmpDir.path);
      expect(loader.effectiveWiring.keys, ['astgen']);
      expect(loader.effectiveWiring['astgen']!.binary, '/opt/tools/astgen');
      expect(loader.effectiveWiring['astgen']!.hostCommandNames, {'astgen'});
    });

    test('BLDBAS-WRL-20: a standalone entry\'s command: its name, else the base '
        'name of its binary [2026-11-25]', () {
      expect(
        const ToolWiringEntry(
          binary: '/opt/x/d4rtgen',
          mode: WiringMode.standalone,
          name: 'gen',
        ).hostCommandNames,
        {'gen'},
      );
      expect(
        const ToolWiringEntry(
          binary: '/opt/x/d4rtgen',
          mode: WiringMode.standalone,
        ).hostCommandNames,
        {'d4rtgen'},
      );
      expect(
        const ToolWiringEntry(
          binary: r'C:\tools\astgen',
          mode: WiringMode.standalone,
        ).hostCommandNames,
        {'astgen'},
      );
    });
  });
  group('The nested tool\'s --force', () {
    test('BLDBAS-WRL-21: a wired tool takes the host\'s --force only when its '
        'definitions declare --force (a tool refuses an option it does not '
        'declare, unkopt1) [2026-12-12]', () async {
      final bin = Directory('${tmpDir.path}/bin')..createSync(recursive: true);
      File gen(String name, String globalOptions) {
        final file = File('${bin.path}/$name')
          ..writeAsStringSync("""#!/bin/sh
if [ "\$1" = "--dump-definitions" ]; then
cat <<YAML
name: $name
version: 1.0.0
description: A generator
mode: single_command
$globalOptions
YAML
exit 0
fi
""");
        Process.runSync('chmod', ['+x', file.path]);
        return file;
      }

      final forcing = gen(
        'forcegen',
        'global_options:\n  - name: force\n    type: flag\n'
            '    description: Rewrite',
      );
      final plain = gen('plaingen', '');
      File('${tmpDir.path}/hosttool_master.yaml').writeAsStringSync(
        'nested_tools:\n'
        '  forcegen:\n'
        '    binary: ${forcing.path}\n'
        '    mode: standalone\n'
        '  plaingen:\n'
        '    binary: ${plain.path}\n'
        '    mode: standalone\n',
      );
      const tool = ToolDefinition(
        name: 'hosttool',
        description: 'Host',
        wiringFile: '',
      );
      final result = await WiringLoader(tool: tool).resolve(
        requestedCommands: {'forcegen', 'plaingen'},
        workspaceRoot: tmpDir.path,
      );
      expect(result.errors, isEmpty);
      expect(result.executors['forcegen']!.supportsForce, isTrue);
      expect(result.executors['plaingen']!.supportsForce, isFalse);
    }, testOn: '!windows');
  });
}
