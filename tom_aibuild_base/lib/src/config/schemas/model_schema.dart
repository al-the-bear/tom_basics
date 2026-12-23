/// The schema of the workspace model's JSON (`buildkit :model --json`,
/// `modelToJson`); the JSON file under `.tom/json-schema/buildkit/` is
/// generated from it (`buildkit :config-schemas`). Edit here, not there.
library;

import '../schema_node.dart';

const _string = SchemaNode(type: 'string');
const _optString = SchemaNode(type: ['string', 'null']);
const _bool = SchemaNode(type: 'boolean');
const _strings = SchemaNode(type: 'array', items: _string);
const _origin = SchemaNode(
  type: 'string',
  enumValues: ['modelDefault', 'workspace', 'repository', 'project'],
);
const _levels = SchemaNode(type: 'array', items: _origin);

/// A closed object: [properties], all of them required.
SchemaNode _object(String description, Map<String, SchemaNode> properties) =>
    SchemaNode(
      description: description,
      type: 'object',
      properties: properties,
      required: properties.keys.toList(),
      additionalProperties: false,
    );

/// The model's JSON.
final buildkitModelSchema = SchemaDocument(
  fileName: 'buildkit_model.schema.json',
  id: 'https://tom.ai/schemas/json/buildkit/buildkit_model.schema.json',
  title: 'buildkit :model --json',
  root: SchemaNode(
    description:
        'The workspace model of the Tom build tools as `buildkit :model --json` prints it (tom_aibuild_base `modelToJson`): the root, workspace folders, repositories, projects with their effective settings, every build file with its content, the rules, the quests and the problems. Paths are relative to the Tom root, with `/`. Edits go through `buildkit :config-set`, `:config-add` and `:config-remove`.',
    type: 'object',
    properties: {
      'formatVersion': const SchemaNode(
        description:
            'The version of this form; raised only for a change a reader of the older form cannot follow.',
        type: 'integer',
        enumValues: [1],
      ),
      'toolVersion': const SchemaNode(
        description: 'The version of the buildkit that wrote it.',
        type: 'string',
      ),
      'host': const SchemaNode(
        description: 'The fleet host the model was read on.',
        type: 'string',
      ),
      'root': _object('The Tom root.', {
        'path': const SchemaNode(description: 'Absolute.', type: 'string'),
        'standalone': const SchemaNode(
          description: 'A standalone workspace (no `.tom/tom_root.yaml`).',
          type: 'boolean',
        ),
        'tomRootFile': _optString,
        'reposManifest': _optString,
        'configFolder': _string,
        'aiFolder': _string,
      }),
      'projectScope': const SchemaNode(
        description:
            'The workspace folder the projects were listed in (empty: the root).',
        type: 'string',
      ),
      'workspaceFolders': const SchemaNode(
        type: 'array',
        items: SchemaNode(ref: '#/definitions/workspaceFolder'),
      ),
      'repositories': const SchemaNode(
        type: 'array',
        items: SchemaNode(ref: '#/definitions/repository'),
      ),
      'projects': const SchemaNode(
        type: 'array',
        items: SchemaNode(ref: '#/definitions/project'),
      ),
      'configFiles': const SchemaNode(
        description:
            'Every buildkit_master.yaml and buildkit.yaml of the model, with its content.',
        type: 'array',
        items: SchemaNode(ref: '#/definitions/configFile'),
      ),
      'rules': const SchemaNode(
        description: 'The rules of `buildkit :check`, as declared.',
        type: 'array',
        items: SchemaNode(ref: '#/definitions/rule'),
      ),
      'quests': const SchemaNode(
        type: 'array',
        items: SchemaNode(ref: '#/definitions/quest'),
      ),
      'problems': const SchemaNode(
        description: 'What discovery found wrong in the layout.',
        type: 'array',
        items: SchemaNode(ref: '#/definitions/problem'),
      ),
      'configProblems': const SchemaNode(
        description: 'What the typed configuration found wrong.',
        type: 'array',
        items: SchemaNode(ref: '#/definitions/configProblem'),
      ),
    },
    required: const [
      'formatVersion',
      'host',
      'root',
      'projectScope',
      'workspaceFolders',
      'repositories',
      'projects',
      'configFiles',
      'rules',
      'quests',
      'problems',
      'configProblems',
    ],
    additionalProperties: false,
  ),
  definitions: {
    'setting': _object(
      'A setting\'s effective value and where it comes from.',
      {
        'value': const SchemaNode(),
        'origin': _origin,
        'file': const SchemaNode(
          description: 'The file it is written in; null for a model default.',
          type: ['string', 'null'],
        ),
      },
    ),
    'optSetting': const SchemaNode(
      oneOf: [
        SchemaNode(type: 'null'),
        SchemaNode(ref: '#/definitions/setting'),
      ],
    ),
    'workspaceFolder': _object('A workspace folder of the root.', {
      'path': _string,
      'present': _bool,
      'description': _optString,
      'reposManifest': _optString,
      'config': const SchemaNode(
        description: 'Its buildkit_master.yaml, when it has one.',
        type: ['string', 'null'],
      ),
    }),
    'repository': _object('A repository of the tree.', {
      'path': _string,
      'class': const SchemaNode(
        type: 'string',
        enumValues: [
          'entry',
          'questClone',
          'unmanaged',
          'toolOwned',
          'unknown',
          'missing',
        ],
      ),
      'kind': const SchemaNode(
        type: ['string', 'null'],
        enumValues: [
          'code',
          'fork',
          'ai',
          'binaries',
          'upstream',
          'workspace',
          null,
        ],
      ),
      'isRoot': _bool,
      'url': _optString,
      'branch': _optString,
      'pin': _optString,
      'parent': _optString,
      'listedIn': _optString,
      'description': _optString,
      'present': _bool,
      'onDisk': _bool,
      'fork': const SchemaNode(
        description:
            'A fork\'s record in the fork registry (null for another kind): '
            'its upstream, licence, package (else the folder\'s name) and '
            'consumers, the pubspecs that take it (`<pubspec>@<ref>` a git '
            'pin, `<pubspec>` its package), relative to the folder of the '
            'repos.yaml listing it.',
        type: ['object', 'null'],
        properties: {
          'upstream': _optString,
          'license': _optString,
          'package': _string,
          'consumers': _strings,
        },
        required: ['upstream', 'license', 'package', 'consumers'],
        additionalProperties: false,
      ),
      'worktrees': SchemaNode(
        type: 'array',
        items: _object('A worktree of the repository.', {
          'path': _string,
          'kind': const SchemaNode(
            type: 'string',
            enumValues: ['release', 'run'],
          ),
          'release': _optString,
        }),
      ),
    }),
    'project': _object('A project the build tools see.', {
      'id': _string,
      'idFromBuildkit': const SchemaNode(
        description: 'The id is the `project_id` of its buildkit.yaml.',
        type: 'boolean',
      ),
      'name': _string,
      'path': _string,
      'language': _string,
      'primaryNature': _string,
      'natures': _strings,
      'customNatures': _strings,
      'version': _optString,
      'description': _optString,
      'repository': _optString,
      'workspaceFolder': _optString,
      'groups': _strings,
      'manifests': _strings,
      'config': const SchemaNode(
        description: 'Its buildkit.yaml, when it has one.',
        type: ['string', 'null'],
      ),
      'governedBy': const SchemaNode(
        description: 'The buildkit_master.yaml whose settings reach it.',
        type: ['string', 'null'],
      ),
      'navigation': _object('The effective traversal settings.', {
        for (final k in [
          'scan',
          'recursive',
          'exclude',
          'excludeProjects',
          'recursionExclude',
        ])
          k: const SchemaNode(ref: '#/definitions/setting'),
      }),
      'checks': const SchemaNode(
        description: 'The effective settings of every rule here.',
        type: 'array',
        items: SchemaNode(ref: '#/definitions/ruleSettings'),
      ),
    }),
    'ruleSettings': _object('A rule\'s effective settings in a project.', {
      'rule': _string,
      'off': const SchemaNode(ref: '#/definitions/optSetting'),
      'severity': const SchemaNode(ref: '#/definitions/optSetting'),
      'parameters': const SchemaNode(
        type: 'object',
        additionalProperties: SchemaNode(ref: '#/definitions/setting'),
      ),
      'exceptions': SchemaNode(
        type: 'array',
        items: _object('An exception that covers the project.', {
          'reason': _string,
          'path': _optString,
          'match': _optString,
          'count': const SchemaNode(type: ['integer', 'null']),
          'until': const SchemaNode(
            type: ['string', 'null'],
            pattern: r'^\d{4}-\d{2}-\d{2}$',
          ),
          'todo': _optString,
          'origin': _origin,
          'file': _string,
        }),
      ),
    }),
    'configFile': _object('A build file.', {
      'path': _string,
      'kind': const SchemaNode(
        type: 'string',
        enumValues: ['master', 'project'],
      ),
      'schema': const SchemaNode(
        description: 'The schema its `yaml-language-server` comment names.',
        type: ['string', 'null'],
      ),
      'content': const SchemaNode(
        description: 'Its top-level mapping as read.',
        type: 'object',
      ),
    }),
    'rule': _object('A rule of `buildkit :check`.', {
      'id': _string,
      'version': const SchemaNode(type: 'integer'),
      'title': _string,
      'rationale': _string,
      'runClass': const SchemaNode(
        type: 'string',
        enumValues: ['file', 'project', 'repository', 'workspace'],
      ),
      'severity': const SchemaNode(
        type: 'string',
        enumValues: ['error', 'warning', 'note'],
      ),
      'severityLevels': _levels,
      'defaultOn': _bool,
      'parameters': SchemaNode(
        type: 'array',
        items: _object('A parameter of the rule.', {
          'name': _string,
          'default': const SchemaNode(),
          'description': _string,
          'levels': _levels,
        }),
      ),
    }),
    'quest': _object('A quest of the AI state.', {
      'id': _string,
      'type': _string,
      'key': _optString,
      'folder': _optString,
      'record': _optString,
      'repositories': _strings,
      'products': SchemaNode(
        type: 'array',
        items: _object('A product of the quest.', {
          'id': _string,
          'name': _string,
          'description': _optString,
          'folder': _optString,
          'projects': _strings,
        }),
      ),
    }),
    'problem': _object('A discovery problem.', {
      'code': _string,
      'path': _string,
      'message': _string,
    }),
    'configProblem': _object('A configuration problem.', {
      'file': _string,
      'key': _string,
      'message': _string,
    }),
  },
);
