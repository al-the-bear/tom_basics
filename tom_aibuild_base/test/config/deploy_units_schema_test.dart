/// `deploy:` of `buildkit.yaml`: the units of Tom Deploy (tom_deploy
/// doc/model.md § 2) in the buildkit schema.
///
/// Test IDs: AIBBAS-DPU-1..6.
library;

import 'package:test/test.dart';
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:yaml/yaml.dart';

/// The example of model.md § 2.
const _modelExample = '''
project_id: ADVAPP
natures: [tom-framework]

deploy:
  units:
    - id: app-server
      kind: server
      entry: bin/app_server_start.dart
      assets: [assets, database_migrations, openapi]
      health:
        readiness: /health/ready
        liveness: /health/live
        port: 8080
      config:
        variables: [JWT_ISSUER, JWT_AUDIENCE, APP_DB_HOST, APP_DB_NAME, APP_DB_USER]
        secrets: [APP_DB_PASSWORD, FIELD_KEK, JWT_SIGNING_PRIVATE]
      uses: [mariadb]
      formats: [docker-image, linux-service]
''';

List<SchemaViolation> _check(String yaml) =>
    validateSchema(buildkitSchema, plainJson(loadYaml(yaml)));

/// A `deploy:` section of one unit.
String _unit(String body) => 'deploy:\n  units:\n    - $body\n';

void main() {
  test('AIBBAS-DPU-1: the model\'s deploy: example validates [2027-01-01]', () {
    expect(_check(_modelExample), isEmpty);
  });

  test('AIBBAS-DPU-2: an unknown unit kind fails naming kind [2027-01-01]', () {
    final violations = _check(
      _modelExample.replaceFirst('kind: server', 'kind: daemon'),
    );
    expect(violations.map((v) => v.pointer), contains('/deploy/units/0/kind'));
  });

  test('AIBBAS-DPU-3: a format the kind may not declare fails '
      '[2027-01-01]', () {
    expect(
      _check(_unit('{id: web, kind: web-client, formats: [web-bundle]}')),
      isEmpty,
    );
    expect(
      _check(_unit('{id: web, kind: web-client, formats: [deb]}')),
      isNotEmpty,
    );
    expect(
      _check(
        _unit('{id: web, kind: web-client, formats: [tarball]}'),
      ).map((v) => v.pointer),
      contains('/deploy/units/0/formats/0'),
    );
  });

  test('AIBBAS-DPU-4: the fields each kind needs [2027-01-01]', () {
    // A server needs entry and health.
    expect(
      _check(_unit('{id: s, kind: server, formats: [docker-image]}')),
      isNotEmpty,
    );
    // A CLI tool needs entry and platforms.
    expect(
      _check(
        _unit(
          '{id: t, kind: cli-tool, entry: bin/t.dart, '
          'platforms: [macos, linux], formats: [archive, homebrew]}',
        ),
      ),
      isEmpty,
    );
    expect(
      _check(
        _unit('{id: t, kind: cli-tool, entry: bin/t.dart, formats: [archive]}'),
      ),
      isNotEmpty,
    );
    // A language package needs neither.
    expect(
      _check(_unit('{id: lib, kind: language-package, formats: [pub]}')),
      isEmpty,
    );
  });

  test('AIBBAS-DPU-5: a custom unit names dockerfile, or build with '
      'artifacts, instead of entry [2027-01-01]', () {
    expect(
      _check(
        _unit(
          '{id: c, kind: custom, dockerfile: Dockerfile, '
          'formats: [docker-image]}',
        ),
      ),
      isEmpty,
    );
    expect(
      _check(
        _unit(
          '{id: c, kind: custom, build: make dist, '
          'artifacts: [dist/c.tar.gz], formats: [archive]}',
        ),
      ),
      isEmpty,
    );
    for (final wrong in [
      '{id: c, kind: custom, formats: [archive]}',
      '{id: c, kind: custom, build: make, formats: [archive]}',
      '{id: c, kind: custom, entry: bin/c.dart, dockerfile: D, '
          'formats: [docker-image]}',
      '{id: l, kind: language-package, dockerfile: D, formats: [pub]}',
    ]) {
      expect(_check(_unit(wrong)), isNotEmpty, reason: wrong);
    }
  });

  test('AIBBAS-DPU-6: unknown keys, bad ids and variable names fail '
      '[2027-01-01]', () {
    for (final (wrong, pointer) in [
      ('deploy: {units: []}', '/deploy/units'),
      ('deploy: {targets: []}', '/deploy'),
      (
        _unit('{id: Bad_Id, kind: language-package, formats: [pub]}'),
        '/deploy/units/0/id',
      ),
      (
        _unit(
          '{id: l, kind: language-package, formats: [pub], '
          'config: {secrets: [not-a-name]}}',
        ),
        '/deploy/units/0/config/secrets/0',
      ),
      (
        _unit('{id: l, kind: language-package, formats: [pub], where: x}'),
        '/deploy/units/0/where',
      ),
    ]) {
      expect(
        _check(wrong).map((v) => v.pointer),
        contains(pointer),
        reason: wrong,
      );
    }
  });
}
