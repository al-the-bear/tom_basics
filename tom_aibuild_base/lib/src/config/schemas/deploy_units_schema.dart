/// The `deploy:` section of `buildkit.yaml`: the units a project yields for
/// Tom Deploy (tom_ai/deploy `tom_deploy/doc/model.md` § 2). Its readers are
/// deploykit and tom_deploy (the project setup reads the units).
library;

import '../schema_node.dart';

/// The key of the section.
const deployKey = 'deploy';

/// The unit kinds (model.md § 2.1) with the packaging formats each may
/// declare.
const deployUnitFormats = <String, List<String>>{
  'server': ['docker-image', 'linux-service'],
  'worker': ['docker-image', 'linux-service'],
  'relay': ['docker-image', 'linux-service'],
  'web-client': ['web-bundle', 'web-image'],
  'desktop-app': [
    'dmg',
    'pkg',
    'msix',
    'deb',
    'rpm',
    'appimage',
    'flatpak',
    'snap',
  ],
  'mobile-app': ['apk', 'aab', 'ipa'],
  'cli-tool': [
    'archive',
    'deb',
    'rpm',
    'homebrew',
    'chocolatey',
    'winget',
    'scoop',
    'docker-image',
  ],
  'language-package': [
    'pub',
    'npm',
    'pypi',
    'maven',
    'go-module',
    'crate',
    'vcpkg',
    'conan',
  ],
  'vscode-extension': ['vsix'],
  'browser-extension': ['chrome', 'firefox', 'edge', 'safari'],
  'custom': ['docker-image', 'archive'],
};

/// The platforms a unit builds for (model.md § 2.2).
const deployUnitPlatforms = [
  'macos',
  'windows',
  'linux',
  'android',
  'ios',
  'web',
];

/// Every format some kind may declare, in first-seen order.
final List<String> _allFormats = [
  ...{for (final formats in deployUnitFormats.values) ...formats},
];

SchemaNode _namesOf(String description, String pattern) => SchemaNode(
  description: description,
  type: 'array',
  items: SchemaNode(type: 'string', pattern: pattern),
  uniqueItems: true,
);

const _envName = r'^[A-Za-z_][A-Za-z0-9_]*$';

/// The kinds whose units need [field], as a condition: such a unit has it.
SchemaNode _kindsNeed(List<String> kinds, List<String> fields) => SchemaNode(
  anyOf: [
    SchemaNode(
      not: SchemaNode(
        properties: {'kind': SchemaNode(enumValues: kinds)},
        required: const ['kind'],
      ),
    ),
    SchemaNode(required: fields),
  ],
);

/// `deploy:`.
final deploySchema = SchemaNode(
  description:
      'The units the project yields for Tom Deploy (tom_deploy doc/model.md § 2): what the project is and what its build produces, never where it goes. Read by deploykit and tom_deploy (the project setup).',
  type: 'object',
  properties: {
    'units': SchemaNode(
      description: 'The units; `<project_id>/<id>` is a unit\'s global id.',
      type: 'array',
      items: SchemaNode(ref: '#/definitions/deployUnit'),
      minItems: 1,
    ),
  },
  required: const ['units'],
  additionalProperties: false,
);

/// One unit of `deploy: units:`.
final deployUnitSchema = SchemaNode(
  description:
      'A unit (model.md § 2.2). A custom unit names `dockerfile:`, or `build:` with its `artifacts:`, instead of `entry:`.',
  type: 'object',
  properties: {
    'id': SchemaNode(
      description: 'The unit id within the project.',
      type: 'string',
      pattern: r'^[a-z0-9][a-z0-9-]*$',
    ),
    'kind': SchemaNode(
      description: 'The unit kind (model.md § 2.1).',
      type: 'string',
      enumValues: deployUnitFormats.keys.toList(),
    ),
    'entry': SchemaNode(
      description:
          'The Dart entry point, relative to the project (servers, workers, relays, CLI tools).',
      type: 'string',
      minLength: 1,
    ),
    'platforms': SchemaNode(
      description: 'The platforms it builds for (apps, CLI tools).',
      type: 'array',
      items: SchemaNode(type: 'string', enumValues: deployUnitPlatforms),
      minItems: 1,
      uniqueItems: true,
    ),
    'assets': SchemaNode(
      description:
          'Folders the runtime reads relative to its working directory.',
      type: 'array',
      items: SchemaNode(type: 'string', minLength: 1),
      uniqueItems: true,
    ),
    'health': SchemaNode(
      description:
          'The readiness and liveness paths and the port (servers, relays).',
      type: 'object',
      properties: {
        'readiness': SchemaNode(type: 'string', pattern: '^/'),
        'liveness': SchemaNode(type: 'string', pattern: '^/'),
        'port': SchemaNode(type: 'integer', minimum: 1, maximum: 65535),
      },
      required: const ['port'],
      additionalProperties: false,
    ),
    'config': SchemaNode(
      description:
          'The environment variables it reads; secrets are filled from references at deployment.',
      type: 'object',
      properties: {
        'variables': _namesOf('Plain variables.', _envName),
        'secrets': _namesOf(
          'Variables filled from secret references at deployment; never a value.',
          _envName,
        ),
      },
      additionalProperties: false,
    ),
    'uses': _namesOf(
      'The backing service kinds it needs (postgresql, mariadb, nats, ...; model.md § 3.3).',
      r'^[a-z][a-z0-9-]*$',
    ),
    'formats': SchemaNode(
      description:
          'The packaging formats the project supports; each must be one its kind may declare (model.md § 2.1).',
      type: 'array',
      items: SchemaNode(type: 'string', enumValues: _allFormats),
      minItems: 1,
      uniqueItems: true,
    ),
    'dockerfile': SchemaNode(
      description: 'A custom unit\'s Dockerfile, relative to the project.',
      type: 'string',
      minLength: 1,
    ),
    'build': SchemaNode(
      description:
          'A custom unit\'s build: a shell command producing its artifacts.',
      type: 'string',
      minLength: 1,
    ),
    'artifacts': SchemaNode(
      description: 'The paths a custom unit\'s build produces.',
      type: 'array',
      items: SchemaNode(type: 'string', minLength: 1),
      minItems: 1,
    ),
  },
  required: const ['id', 'kind', 'formats'],
  additionalProperties: false,
  allOf: [
    // Why: each kind declares only its own formats (model.md § 2.1).
    for (final MapEntry(key: kind, value: formats) in deployUnitFormats.entries)
      SchemaNode(
        anyOf: [
          SchemaNode(
            not: SchemaNode(
              properties: {
                'kind': SchemaNode(enumValues: [kind]),
              },
              required: const ['kind'],
            ),
          ),
          SchemaNode(
            properties: {
              'formats': SchemaNode(items: SchemaNode(enumValues: formats)),
            },
          ),
        ],
      ),
    _kindsNeed(
      const ['server', 'worker', 'relay', 'cli-tool'],
      const ['entry'],
    ),
    _kindsNeed(const ['server', 'relay'], const ['health']),
    _kindsNeed(
      const ['desktop-app', 'mobile-app', 'cli-tool'],
      const ['platforms'],
    ),
    // A custom unit: dockerfile, or build with artifacts; no entry.
    SchemaNode(
      anyOf: [
        SchemaNode(
          not: SchemaNode(
            properties: {
              'kind': SchemaNode(enumValues: ['custom']),
            },
            required: const ['kind'],
          ),
        ),
        SchemaNode(
          not: SchemaNode(required: const ['entry']),
          anyOf: [
            SchemaNode(required: const ['dockerfile']),
            SchemaNode(required: const ['build', 'artifacts']),
          ],
        ),
      ],
    ),
    // Only a custom unit has its own build.
    SchemaNode(
      anyOf: [
        SchemaNode(
          properties: {
            'kind': SchemaNode(enumValues: ['custom']),
          },
        ),
        SchemaNode(
          not: SchemaNode(
            anyOf: [
              SchemaNode(required: const ['dockerfile']),
              SchemaNode(required: const ['build']),
              SchemaNode(required: const ['artifacts']),
            ],
          ),
        ),
      ],
    ),
  ],
);
