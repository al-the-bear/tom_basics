/// The test families of `buildkit.yaml`: `conformance:`, `golden:`,
/// `examples:` and the `memcheck:`, `companion-app:` and `platform:` keys of
/// a test profile — typed reading, the problems they report, and the
/// schema's declarations.
///
/// Test IDs: AIBBAS-TFM-1..9.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

const _project = r'''
conformance:
  corpus: ../tom_som_conformance/corpus
  runners:
    dart: dart test test/conformance_test.dart
    javascript:
      dir: ../tom_som_javascript_runtime
      command: node tests/conformance_runner.js {corpus}
      needs: node
  parity:
    embedded_cases.json: [dart]
golden:
  reference: dart
  writers:
    dart: {command: dart run tool/golden_log.dart, output: ../tom_som_conformance/golden/dart.log}
    python:
      dir: ../tom_som_python_v0
      command: python3 tool/golden_log.py
      output: ../tom_som_conformance/golden/python.log
examples:
  expect: expected_output.txt
  placeholders:
    model-version: '\d+\.\d+\.\d+'
  run:
    dart: dart run
    c:
      dir: c
      build: [make -s -j4]
      command: ./build/sample
      needs: [make, cc]
    failing: {command: ./bad.sh, expect: bad.txt, exit: 3}
test-profiles:
  memcheck:
    memcheck:
      c:
        dir: c
        build: [make -s all asan]
        program: build/sample
        sanitized: build/sample_asan
  base:
    companion-app:
      app: test/app
      build: [flutter pub get]
      drive: test/flutter_base_*_test.dart
      idle-timeout: 70s
      stages:
        attribution: {command: "dart run test/run_attribution.dart . {app} {id}", skip: "!tool('dart')"}
        inventory: {at: after, command: "dart run tool/inventory.dart {out}"}
  linux:
    platform:
      os: linux
      dockerfile: tool/platform_check/linux
      build-args: {DART_VERSION: '{dart-version}'}
      prepare: ["dart compile kernel tool/check.dart -o {out}/check.dill"]
      closure: true
      mounts: {tool/platform_check/linux: /platform}
      command: sh /platform/check.sh
''';

ConfigFile _file(String text) => ConfigFile(
  kind: ConfigFileKind.project,
  path: 'p/buildkit.yaml',
  absolutePath: '/r/p/buildkit.yaml',
  raw: (plainJson(loadYaml(text))! as Map).cast<String, Object?>(),
);

ProjectConfig _read(String text, List<ConfigProblem> problems) =>
    ProjectConfig.read(_file(text), problems: problems);

void main() {
  test('AIBBAS-TFM-1: conformance: reads the corpus, a runner per language '
      'and the parity table [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final c = _read(_project, problems).conformance!;
    expect(problems, isEmpty);
    expect(c.corpus, '../tom_som_conformance/corpus');
    expect(c.runners.keys, ['dart', 'javascript']);
    expect(c.runners['dart']!.dir, '.');
    expect(c.runners['javascript']!.dir, '../tom_som_javascript_runtime');
    expect(c.runners['javascript']!.needs, ['node']);
    expect(c.runnersFor('embedded_cases.json'), ['dart']);
    expect(c.runnersFor('cursor_cases.json'), ['dart', 'javascript']);
  });

  test('AIBBAS-TFM-2: golden: and examples: read their writers and '
      'examples [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = _read(_project, problems);
    expect(problems, isEmpty);
    final golden = config.golden!;
    expect(golden.reference, 'dart');
    expect(
      golden.writers['python']!.output,
      '../tom_som_conformance/golden/python.log',
    );
    expect(golden.writers['python']!.run.dir, '../tom_som_python_v0');
    final examples = config.examples!;
    expect(examples.placeholders, {'model-version': r'\d+\.\d+\.\d+'});
    expect(examples.run.keys, ['dart', 'c', 'failing']);
    expect(examples.run['dart']!.expect, 'expected_output.txt');
    expect(examples.run['c']!.run.build, ['make -s -j4']);
    expect(examples.run['failing']!.expect, 'bad.txt');
    expect(examples.run['failing']!.exit, 3);
  });

  test('AIBBAS-TFM-3: the profile families read typed: memcheck, '
      'companion-app with its stages, platform [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final profiles = _read(_project, problems).testProfiles;
    expect(problems, isEmpty);
    final mem = profiles['memcheck']!;
    expect(mem.runsFamily, isTrue);
    expect(mem.memcheck['c']!.sanitized, 'build/sample_asan');
    expect(mem.memcheck['c']!.leaks, 'auto');
    final app = profiles['base']!.companionApp!;
    expect(app.drive, ['test/flutter_base_*_test.dart']);
    expect(app.driveCommand, defaultDriveCommand);
    expect(app.idleTimeout, const Duration(seconds: 70));
    expect(app.timeout, defaultFileTimeout);
    expect(app.stages.map((s) => '${s.name}@${s.at}'), [
      'attribution@before',
      'inventory@after',
    ]);
    expect(app.stages.first.skip, "!tool('dart')");
    final platform = profiles['linux']!.platform!;
    expect(platform.os, 'linux');
    expect(platform.closure, isTrue);
    expect(platform.buildArgs, {'DART_VERSION': '{dart-version}'});
    expect(platform.mounts, {'tool/platform_check/linux': '/platform'});
  });

  test('AIBBAS-TFM-4: a family that breaks its rules is left out with its '
      'problems [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final config = _read('''
conformance:
  corpus: corpus
  runners: {dart: {command: x, colour: red}}
  parity: {a.json: [dart, cobol]}
golden:
  reference: go
  writers: {dart: {command: x}}
examples:
  placeholders: {v: '('}
  run: {a: {command: x}}
''', problems);
    expect(config.conformance, isNull);
    expect(config.golden, isNull);
    expect(config.examples, isNull);
    expect(problems.map((p) => '${p.key}: ${p.message}'), [
      'conformance.runners.dart: unknown key `colour`',
      'conformance.parity.a.json: names no runner cobol',
      'golden.writers.dart.output: is missing',
      'golden.reference: names no writer `go`',
      'examples.placeholders.v: no regular expression: Unterminated group',
      'examples.run.a: has no `expect` (and `examples: expect:` is not set)',
    ]);
  });

  test('AIBBAS-TFM-5: a profile runs one family; a platform needs an image '
      'or a Dockerfile; a drive command needs {file} [2026-12-25]', () {
    final problems = <ConfigProblem>[];
    final profiles = _read('''
test-profiles:
  both:
    memcheck: {c: {program: a}}
    platform: {os: linux, image: x, command: y}
  noimage:
    platform: {os: macos, command: y}
  app:
    companion-app: {app: a, drive: [t.dart], drive-command: flutter test, ready: up}
''', problems).testProfiles;
    expect(profiles, isEmpty);
    expect(problems.map((p) => '${p.key}: ${p.message}'), [
      'test-profiles.both: a profile runs one family (memcheck, platform)',
      'test-profiles.noimage: platform.os: is `linux` or `windows`',
      'test-profiles.noimage: platform: names either `image` or `dockerfile`',
      'test-profiles.app: companion-app.drive-command: has no `{file}`',
      'test-profiles.app: companion-app.ready: goes with `start`',
    ]);
  });

  test('AIBBAS-TFM-6: the schema declares the three sections and the '
      'profile families [2026-12-25]', () {
    expect(
      validateSchema(
        buildkitSchema,
        (plainJson(loadYaml(_project))! as Map).cast<String, Object?>(),
      ),
      isEmpty,
    );
    final bad = validateSchema(buildkitSchema, {
      'golden': {
        'writers': {
          'dart': {'command': 'x'},
        },
      },
      'test-profiles': {
        'm': {
          'memcheck': {
            'c': {'program': 'a', 'leaks': 'purify'},
          },
        },
        'p': {
          'platform': {'os': 'linux', 'command': 'y', 'closure': 'yes'},
        },
      },
    });
    expect(
      bad.map((v) => v.pointer).toSet(),
      containsAll([
        '/golden/writers/dart',
        '/test-profiles/m/memcheck/c/leaks',
        '/test-profiles/p/platform/closure',
      ]),
    );
  });

  test('AIBBAS-TFM-7: the family keys are typed keys of the project file '
      '[2026-12-25]', () {
    final config = _read(_project, []);
    expect(config.rawSections.keys, isNot(contains('conformance')));
    expect(config.rawSections.keys, isNot(contains('golden')));
    expect(config.rawSections.keys, isNot(contains('examples')));
  });

  test('AIBBAS-TFM-8: a companion app names its run id and log folder; the '
      'folder holds {id}, the id is part of a folder name [2026-12-27]', () {
    final problems = <ConfigProblem>[];
    final profiles = _read('''
test-profiles:
  base:
    companion-app:
      app: test/app
      drive: [test/flutter_base_*_test.dart]
      run-id: "{date}-base"
      logs: testlog/basetestlog_{id}
  plain:
    companion-app: {app: test/app, drive: [t.dart]}
  nofolder:
    companion-app: {app: a, drive: [t.dart], logs: testlog/one}
  slash:
    companion-app: {app: a, drive: [t.dart], run-id: "a/b"}
''', problems).testProfiles;
    expect(profiles.keys, ['base', 'plain']);
    final base = profiles['base']!.companionApp!;
    expect(base.runId, '{date}-base');
    expect(base.logs, 'testlog/basetestlog_{id}');
    final plain = profiles['plain']!.companionApp!;
    expect(plain.runId, defaultCompanionRunId);
    expect(plain.logs, defaultCompanionLogs);
    expect(problems.map((p) => '${p.key}: ${p.message}'), [
      'test-profiles.nofolder: companion-app.logs: has no `{id}`: every run '
          'needs its own folder',
      'test-profiles.slash: companion-app.run-id: is part of a folder name: '
          'no `/` or `\\`',
    ]);
    expect(
      validateSchema(buildkitSchema, {
        'test-profiles': {
          'base': {
            'companion-app': {
              'app': 'a',
              'drive': ['t.dart'],
              'run-id': '{date}-base',
              'logs': 'testlog/base_{id}',
            },
          },
        },
      }),
      isEmpty,
    );
  });

  test('AIBBAS-TFM-9: a companion app\'s drive report names the file the '
      'drive command reports to, one per driven file [2026-12-27]', () {
    final problems = <ConfigProblem>[];
    final profiles = _read('''
test-profiles:
  base:
    companion-app:
      app: test/app
      drive: [t.dart]
      drive-command: flutter test {file} --file-reporter json:{out}/{base}.result.json
      drive-report: "{out}/{base}.result.json"
  plain:
    companion-app: {app: test/app, drive: [t.dart]}
  shared:
    companion-app: {app: a, drive: [t.dart], drive-report: "{out}/all.json"}
''', problems).testProfiles;
    expect(profiles.keys, ['base', 'plain']);
    expect(
      profiles['base']!.companionApp!.driveReport,
      '{out}/{base}.result.json',
    );
    expect(profiles['plain']!.companionApp!.driveReport, isNull);
    expect(problems.map((p) => '${p.key}: ${p.message}'), [
      'test-profiles.shared: companion-app.drive-report: has no `{base}` or '
          '`{file}`: every driven file needs its own report',
    ]);
    expect(
      validateSchema(buildkitSchema, {
        'test-profiles': {
          'base': {
            'companion-app': {
              'app': 'a',
              'drive': ['t.dart'],
              'drive-report': '{out}/{base}.json',
            },
          },
        },
      }),
      isEmpty,
    );
  });
}
