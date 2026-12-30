/// The `test-profiles:` section of `buildkit.yaml`: typed reading, the
/// problems it reports, durations, and the schema's declaration.
///
/// Test IDs: AIBBAS-TPR-1..5.
library;

import 'package:test/test.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:yaml/yaml.dart';

const _nats = '''
nats:
  description: The bus against a NATS server.
  services:
    - image: nats:2.10-alpine
      args: [-js, -m, "8222"]
      ports: {"4222": 14222, "8222": 18222}
      env: {NATS_X: 1}
      ready: {http: "http://127.0.0.1:18222/healthz", timeout: 90s}
  env: {TOM_NATS_TEST_URL: "nats://127.0.0.1:14222"}
  tags: [nats]
  all-skipped: fail
db:
  services:
    - compose: docker-compose.test.yaml
      services: [db]
      ready: {eval: "succeeds('true')", timeout: 2m}
  tags: db
  exclude-tags: [slow]
  zones: [UTC, Europe/Berlin]
  path: {prepend: [tool/bin], exclude: ["git*"]}
  needs-token: [GITHUB_TEST_TOKEN]
  when: "tool('docker')"
''';

void main() {
  test('AIBBAS-TPR-1: test-profiles: is read with services of an image and '
      'of a Compose file, env, tags, zones, path, tokens, all-skipped and '
      'when [2026-12-22]', () {
    final problems = <ConfigProblem>[];
    final profiles = TestProfile.read(
      loadYaml(_nats),
      file: 'p/buildkit.yaml',
      problems: problems,
    );
    expect(problems, isEmpty);
    expect(profiles.keys, ['nats', 'db']);
    final nats = profiles['nats']!;
    expect(nats.description, 'The bus against a NATS server.');
    final service = nats.services.single as ImageService;
    expect(service.image, 'nats:2.10-alpine');
    expect(service.label, 'nats');
    expect(service.args, ['-js', '-m', '8222']);
    expect(service.ports, {'4222': 14222, '8222': 18222});
    expect(service.env, {'NATS_X': '1'});
    expect(service.ready.http, 'http://127.0.0.1:18222/healthz');
    expect(service.ready.timeout, const Duration(seconds: 90));
    expect(nats.env, {'TOM_NATS_TEST_URL': 'nats://127.0.0.1:14222'});
    expect(nats.tags, ['nats']);
    expect(nats.allSkippedFails, isTrue);
    expect(nats.when, isNull);

    final db = profiles['db']!;
    final compose = db.services.single as ComposeService;
    expect(compose.file, 'docker-compose.test.yaml');
    expect(compose.services, ['db']);
    expect(compose.ready.eval, "succeeds('true')");
    expect(compose.ready.timeout, const Duration(minutes: 2));
    expect(db.tags, ['db']);
    expect(db.excludeTags, ['slow']);
    expect(db.zones, ['UTC', 'Europe/Berlin']);
    expect(db.path.prepend, ['tool/bin']);
    expect(db.path.exclude, ['git*']);
    expect(db.needsToken, ['GITHUB_TEST_TOKEN']);
    expect(db.allSkippedFails, isFalse);
    expect(db.when, "tool('docker')");
  });

  test('AIBBAS-TPR-2: a profile that breaks the rules is left out, each '
      'fault a problem naming it [2026-12-22]', () {
    final problems = <ConfigProblem>[];
    final profiles = TestProfile.read(
      loadYaml('''
ok: {tags: [a]}
Bad: {tags: [a]}
both: {services: [{image: x, compose: y.yaml}]}
neither: {services: [{ports: {"1": 2}}]}
odd: {colour: red, all-skipped: maybe}
port: {services: [{image: x, ports: {"80": eighty}}]}
slow: {services: [{image: x, ready: {timeout: soon}}]}
'''),
      file: 'p/buildkit.yaml',
      problems: problems,
    );
    expect(profiles.keys, ['ok']);
    expect(problems.map((x) => '${x.key}: ${x.message}'), [
      'test-profiles.Bad: not a profile name (lower case, digits, - and _)',
      'test-profiles.both: services[0] names either `image:` or `compose:`',
      'test-profiles.neither: services[0] names either `image:` or `compose:`',
      'test-profiles.odd: unknown key `colour`',
      'test-profiles.odd: `all-skipped` is `fail` or `pass`',
      'test-profiles.port: services[0].ports.80: the host port is no number',
      'test-profiles.slow: services[0].ready.timeout is no duration '
          '(`60s`, `2m`, seconds)',
    ]);
    expect(TestProfile.read(['x'], file: 'f', problems: problems), isEmpty);
    expect(problems.last.message, 'not a mapping');
  });

  test('AIBBAS-TPR-3: durations read as ms, s, m, h or seconds '
      '[2026-12-22]', () {
    expect(parseDuration('500ms'), const Duration(milliseconds: 500));
    expect(parseDuration('60s'), const Duration(seconds: 60));
    expect(parseDuration('2m'), const Duration(minutes: 2));
    expect(parseDuration('1h'), const Duration(hours: 1));
    expect(parseDuration(45), const Duration(seconds: 45));
    expect(parseDuration('45'), const Duration(seconds: 45));
    expect(parseDuration('soon'), isNull);
  });

  test('AIBBAS-TPR-4: the schema of buildkit.yaml declares test-profiles: '
      '[2026-12-22]', () {
    expect(
      validateSchema(buildkitSchema, {'test-profiles': loadYaml(_nats)}),
      isEmpty,
    );
    final violations = validateSchema(buildkitSchema, {
      'test-profiles': {
        'Bad': {'tags': 'a'},
        'svc': {
          'services': [
            {'image': 'x', 'compose': 'y.yaml'},
          ],
          'all-skipped': 'maybe',
          'colour': 'red',
        },
      },
    });
    expect(violations.map((v) => v.pointer).toSet(), {
      '/test-profiles/Bad',
      '/test-profiles/svc/services/0',
      '/test-profiles/svc/all-skipped',
      '/test-profiles/svc/colour',
    });
  });

  test('AIBBAS-TPR-5: files: and concurrency: select the test files a run '
      'is given and how many run at once [2026-12-27]', () {
    final problems = <ConfigProblem>[];
    final profiles = TestProfile.read(
      loadYaml('''
guards:
  files: [test/a_test.dart, "test/b_*_test.dart"]
  concurrency: 1
one: {files: test/c_test.dart}
app:
  files: [test/a_test.dart]
  companion-app: {app: a, drive: [t.dart]}
zero: {concurrency: 0}
word: {concurrency: many}
'''),
      file: 'p/buildkit.yaml',
      problems: problems,
    );
    expect(profiles.keys, ['guards', 'one']);
    expect(profiles['guards']!.files, [
      'test/a_test.dart',
      'test/b_*_test.dart',
    ]);
    expect(profiles['guards']!.concurrency, 1);
    expect(profiles['one']!.files, ['test/c_test.dart']);
    expect(profiles['one']!.concurrency, isNull);
    expect(profiles['one']!.runsFamily, isFalse);
    expect(problems.map((x) => '${x.key}: ${x.message}'), [
      "test-profiles.app: `files` selects the project's tests; a profile "
          'with a family (memcheck, companion-app, platform) runs that '
          'instead',
      'test-profiles.zero: `concurrency` is a whole number from 1',
      'test-profiles.word: `concurrency` is a whole number from 1',
    ]);
    expect(
      validateSchema(buildkitSchema, {
        'test-profiles': {
          'guards': {
            'files': ['test/a_test.dart'],
            'concurrency': 1,
          },
        },
      }),
      isEmpty,
    );
    expect(
      validateSchema(buildkitSchema, {
        'test-profiles': {
          'guards': {'concurrency': 0},
        },
      }).map((v) => v.pointer),
      ['/test-profiles/guards/concurrency'],
    );
  });
}
