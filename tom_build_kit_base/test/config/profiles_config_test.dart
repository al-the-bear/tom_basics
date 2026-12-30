/// The `build-profiles:`, `application:`, `run:` and `bench:` sections of
/// `buildkit.yaml` and its `pipelines:`: typed reading, the problems they
/// report, and the schemas' declarations (the pipelines shared with
/// `buildkit_master.yaml`, a D4rt step allowed in both).
///
/// Test IDs: AIBBAS-PRF-1..7.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

const _project = '''
build-profiles:
  web:
    description: The web build, compiled to wasm.
    steps: [flutter build web --wasm]
    env: {TOM_WEB: 1}
    outputs: [build/web/main.dart.wasm]
application:
  name: tom_brain
  entry: bin/tom_brain.dart
  platforms: [macos, linux]
  bundle: [config/*.yaml]
run:
  gateways:
    target: bin/tom_brain.dart
    configuration: release
    args: [--gateways, all]
    env: {TOM_BRAIN_PORT: 8080}
  phone:
    device: iphone
  probe:
    command: [dart, run, tool/probe.dart]
bench:
  reflection:
    description: The reflector's performance tests.
    command: [dart, test, test/reflection/performance_test.dart]
    env: {TOM_PERF: 1}
pipelines:
  bundle:
    core:
      - commands:
          - buildkit :versioner
          - d4rt tool/steps/pack.dart
          - shell echo done
''';

ProjectConfig _config(Object? raw, List<ConfigProblem> problems) =>
    ProjectConfig.read(
      ConfigFile(
        kind: ConfigFileKind.project,
        path: 'p/buildkit.yaml',
        absolutePath: '/r/p/buildkit.yaml',
        raw: (raw! as Map).cast<String, Object?>(),
      ),
      problems: problems,
    );

void main() {
  test('AIBBAS-PRF-1: build-profiles: and application: are read typed '
      '[2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = _config(loadYaml(_project), problems);
    expect(problems, isEmpty);
    final web = config.buildProfiles['web']!;
    expect(web.description, 'The web build, compiled to wasm.');
    expect(web.steps, ['flutter build web --wasm']);
    expect(web.env, {'TOM_WEB': '1'});
    expect(web.outputs, ['build/web/main.dart.wasm']);
    final app = config.application!;
    expect(app.name, 'tom_brain');
    expect(app.entry, 'bin/tom_brain.dart');
    expect(app.platforms, ['macos', 'linux']);
    expect(app.bundle, ['config/*.yaml']);
    expect(app.output, ApplicationConfig.defaultOutput);
    expect(config.rawSections.keys, ['pipelines']);
  });

  test('AIBBAS-PRF-2: run: and bench: are read typed [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = _config(loadYaml(_project), problems);
    expect(problems, isEmpty);
    final gateways = config.runProfiles['gateways']!;
    expect(gateways.target, 'bin/tom_brain.dart');
    expect(gateways.configuration, 'release');
    expect(gateways.args, ['--gateways', 'all']);
    expect(gateways.env, {'TOM_BRAIN_PORT': '8080'});
    expect(config.runProfiles['phone']!.device, 'iphone');
    expect(config.runProfiles['probe']!.command, [
      'dart',
      'run',
      'tool/probe.dart',
    ]);
    final bench = config.bench['reflection']!;
    expect(bench.description, "The reflector's performance tests.");
    expect(bench.command.last, 'test/reflection/performance_test.dart');
    expect(bench.env, {'TOM_PERF': '1'});
  });

  test('AIBBAS-PRF-3: an entry that breaks a section\'s rules is left out, '
      'each fault a problem naming it [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = _config(
      loadYaml('''
build-profiles:
  ok: {steps: [make]}
  empty: {steps: []}
  Bad: {steps: [make]}
application: {entry: main.js, platforms: [amiga]}
run:
  both: {target: a.dart, command: [x]}
  odd: {configuration: fast, colour: red}
bench:
  none: {description: no command}
'''),
      problems,
    );
    expect(config.buildProfiles.keys, ['ok']);
    expect(config.application, isNull);
    expect(config.runProfiles, isEmpty);
    expect(config.bench, isEmpty);
    expect(problems.map((x) => '${x.key}: ${x.message}'), [
      'build-profiles.empty: `steps` is no list of commands',
      'build-profiles.Bad: not a name (lower case, digits, - and _)',
      'application: `name` is no text',
      'application: `entry` is no .dart path',
      'application: `amiga` is none of the platforms macos, linux, windows, '
          'web, android, ios',
      'run.both: one of `target` and `command`, not both',
      'run.odd: unknown key `colour`',
      'run.odd: `configuration` is none of debug, profile, release',
      'bench.none: `command` is no list',
    ]);
  });

  test('AIBBAS-PRF-4: the schema of buildkit.yaml declares the sections and '
      'the project\'s pipelines [2026-12-25]', () {
    expect(
      validateSchema(
        buildkitSchema,
        (loadYaml(_project) as Map).cast<String, Object?>(),
      ),
      isEmpty,
    );
    final violations = validateSchema(buildkitSchema, {
      'build-profiles': {
        'web': {'steps': <String>[]},
      },
      'application': {'entry': 'x.dart'},
      'run': {
        'r': {'configuration': 'fast'},
      },
      'bench': {'b': <String, Object?>{}},
      'pipelines': {
        'p': {
          'core': [
            {
              'commands': ['rm -rf /'],
            },
          ],
        },
      },
    });
    expect(violations.map((v) => v.pointer).toSet(), {
      '/build-profiles/web/steps',
      '/application',
      '/run/r/configuration',
      '/bench/b',
      '/pipelines/p/core/0/commands/0',
    });
  });

  test('AIBBAS-PRF-5: buildkit_master.yaml and buildkit.yaml share the '
      'pipelines declaration; a d4rt step is allowed in both [2026-12-25]', () {
    final pipelines = {
      'pipelines': {
        'ci': {
          'core': [
            {
              'commands': [
                'buildkit :check',
                'd4rt tool/steps/a.dart',
                'shell echo ok',
              ],
            },
          ],
        },
      },
    };
    expect(validateSchema(buildkitMasterSchema, pipelines), isEmpty);
    expect(validateSchema(buildkitSchema, pipelines), isEmpty);
    expect(
      identical(
        buildkitMasterSchema.definitions['pipelineSteps'],
        buildkitSchema.definitions['pipelineSteps'],
      ),
      isTrue,
    );
  });

  test('AIBBAS-PRF-6: a section that is no mapping is a problem '
      '[2026-12-25]', () {
    final problems = <ConfigProblem>[];
    _config({
      'build-profiles': 'web',
      'application': 'x',
      'bench': <Object?>[],
    }, problems);
    expect(problems.map((x) => '${x.key}: ${x.message}'), [
      'build-profiles: not a mapping',
      'application: not a mapping',
      'bench: not a mapping',
    ]);
  });

  test('AIBBAS-PRF-7: a run profile names commands run before it and the '
      'folder it runs in [2026-12-27]', () {
    final problems = <ConfigProblem>[];
    final config = _config(
      loadYaml('''
run:
  ipad:
    device: ipad
    before: [flutter test tool/compile_samples_to_bundles.dart]
  profile-app:
    dir: test/app
    configuration: profile
    before: [dart run tool/pods_check.dart, flutter pub get]
  away:
    dir: /tmp/app
'''),
      problems,
    );
    expect(config.runProfiles.keys, ['ipad', 'profile-app']);
    expect(config.runProfiles['ipad']!.before, [
      'flutter test tool/compile_samples_to_bundles.dart',
    ]);
    expect(config.runProfiles['ipad']!.dir, isNull);
    final app = config.runProfiles['profile-app']!;
    expect(app.dir, 'test/app');
    expect(app.before, ['dart run tool/pods_check.dart', 'flutter pub get']);
    expect(problems.map((p) => p.message), [
      '`dir` is relative to the project',
    ]);
    expect(
      validateSchema(buildkitSchema, {
        'run': {
          'app': {
            'dir': 'test/app',
            'before': ['flutter pub get'],
          },
        },
      }),
      isEmpty,
    );
  });
}
