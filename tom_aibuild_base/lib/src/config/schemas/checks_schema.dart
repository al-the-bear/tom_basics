/// The `checks:` section of `buildkit_master.yaml` and `buildkit.yaml`, and
/// the repository scopes of `buildkit_master.yaml` (`scopes:`), as schema
/// declarations. The typed reader (`ChecksConfig`) reads the same keys.
library;

import '../schema_node.dart';

/// A rule id: `<group>.<name>`, lower case, e.g. `links.dead`, `docs.as-is`.
const ruleIdPattern = r'^[a-z][a-z0-9-]*(\.[a-z0-9][a-z0-9-]*)+$';

/// A date `YYYY-MM-DD`.
const datePattern = r'^\d{4}-\d{2}-\d{2}$';

/// A todo `<quest>/<id>`.
const todoRefPattern = r'^[A-Za-z0-9_-]+/[^/\s]+$';

/// The severities a rule's findings may have.
const severityNames = ['error', 'warning', 'note'];

/// The key of `checks:` in both files.
const checksKey = 'checks';

/// The key of the repository scopes in `buildkit_master.yaml`.
const scopesKey = 'scopes';

/// The `checks:` section.
const checksSchema = SchemaNode(
  description:
      'The checks of `buildkit :check` for this file\'s level (the workspace, '
      'a repository scope, the project): parameters, severities, rules '
      'switched off and exceptions, each off entry and exception with its '
      'reason. Paths in `buildkit.yaml` are relative to the project, in '
      '`buildkit_master.yaml` to the workspace (in a scope, to the '
      'repository).',
  type: 'object',
  additionalProperties: false,
  properties: {
    'settings': SchemaNode(
      description:
          'Parameters per rule: `<rule id>: {<parameter>: <value>}`, within '
          'what the rule allows at this level.',
      type: 'object',
      propertyNames: SchemaNode(pattern: ruleIdPattern),
      additionalProperties: SchemaNode(type: 'object'),
    ),
    'severity': SchemaNode(
      description: 'A rule\'s severity: `<rule id>: error|warning|note`.',
      type: 'object',
      propertyNames: SchemaNode(pattern: ruleIdPattern),
      additionalProperties: SchemaNode(
        type: 'string',
        enumValues: severityNames,
      ),
    ),
    'off': SchemaNode(
      description:
          'Rules switched off at this level: `<rule id>: <reason>`. An entry '
          'without a reason is refused.',
      type: 'object',
      propertyNames: SchemaNode(pattern: ruleIdPattern),
      additionalProperties: SchemaNode(type: 'string', minLength: 1),
    ),
    'exceptions': SchemaNode(
      description:
          'Findings exempted, each with its reason: an exception that matches '
          'nothing, or is past its `until` date or its todo, is a finding '
          'itself.',
      type: 'array',
      items: SchemaNode(ref: '#/definitions/checkException'),
    ),
    'when': SchemaNode(
      description:
          'Conditions per rule: `<rule id>: <D4rt expression>`, an eval '
          'callback with `project`, `env`, `tool(name)` and `exists(path)` in '
          'scope, e.g. `project.hasNature(\'flutter\') && tool(\'docker\')`. '
          'Where it is false the rule is skipped; the deepest level\'s wins.',
      type: 'object',
      propertyNames: SchemaNode(pattern: ruleIdPattern),
      additionalProperties: SchemaNode(type: 'string', minLength: 1),
    ),
    'scripts': SchemaNode(
      description:
          'Rules of this level written as D4rt scripts: `<rule id>: '
          '{script, title, ...}`. The script (relative to this file\'s folder, '
          'in a scope to the repository) defines `void check(CheckContext c)` '
          'and imports only `package:tom_aibuild_base/scripting.dart`, DCli, '
          'path and `dart:` libraries. In `buildkit.yaml` it is a rule of the '
          'project, in a scope of its repository, at the top of '
          '`buildkit_master.yaml` of the workspace.',
      type: 'object',
      propertyNames: SchemaNode(pattern: ruleIdPattern),
      additionalProperties: SchemaNode(ref: '#/definitions/scriptRule'),
    ),
    'tools': SchemaNode(
      description:
          'Rules of this level that run a program of a project\'s `tools:` '
          'section: `<rule id>: {tool, args, title, ...}`. The rule passes '
          'when the program exits 0; any other exit is a finding with its '
          'last lines. In `buildkit.yaml` the tool is the project\'s own and '
          'the rule a project rule; in a scope (a repository rule) or at the '
          'top of `buildkit_master.yaml` (a workspace rule) `project` names '
          'the project declaring it.',
      type: 'object',
      propertyNames: SchemaNode(pattern: ruleIdPattern),
      additionalProperties: SchemaNode(ref: '#/definitions/toolRule'),
    ),
  },
);

/// One rule of `checks: tools:`.
const toolRuleSchema = SchemaNode(
  type: 'object',
  additionalProperties: false,
  required: ['tool', 'title'],
  properties: {
    'tool': SchemaNode(
      description: 'The program: a name of the project\'s `tools:` section.',
      type: 'string',
      pattern: r'^[a-z][a-z0-9_-]*$',
    ),
    'project': SchemaNode(
      description:
          'The project declaring the tool: its id or its path relative to '
          'the scope. Not in `buildkit.yaml` (there: the project itself).',
      type: 'string',
      minLength: 1,
    ),
    'args': SchemaNode(
      description: 'The arguments that make the program check, e.g. `--check`.',
      type: 'array',
      items: SchemaNode(type: 'string'),
    ),
    'title': SchemaNode(description: 'What it checks.', type: 'string'),
    'rationale': SchemaNode(
      description: 'Why: the guideline or document it holds to.',
      type: 'string',
    ),
    'version': SchemaNode(
      description: 'Raised when what it checks changes (the cache key).',
      type: 'integer',
      minimum: 1,
      defaultValue: 1,
    ),
    'inputs': SchemaNode(
      description:
          'The files it reads, globs relative to its scope; the cache key '
          'covers them and the program\'s sources.',
      type: 'array',
      items: SchemaNode(type: 'string', minLength: 1),
    ),
    'deterministic': SchemaNode(
      description:
          'False when it reads the network, the clock or the pub cache: never cached.',
      type: 'boolean',
      defaultValue: true,
    ),
    'severity': SchemaNode(type: 'string', enumValues: severityNames),
    'applies': SchemaNode(
      description:
          'An eval callback: the rule runs only where it is true (see `when`).',
      type: 'string',
      minLength: 1,
    ),
  },
);

/// One rule of `checks: scripts:`.
const scriptRuleSchema = SchemaNode(
  type: 'object',
  additionalProperties: false,
  required: ['script', 'title'],
  properties: {
    'script': SchemaNode(
      description: 'The script, e.g. `tool/checks/tooling_table.dart`.',
      type: 'string',
      pattern: r'\.dart$',
    ),
    'title': SchemaNode(description: 'What it checks.', type: 'string'),
    'rationale': SchemaNode(
      description: 'Why: the guideline or document it holds to.',
      type: 'string',
    ),
    'version': SchemaNode(
      description: 'Raised when what it checks changes (the cache key).',
      type: 'integer',
      minimum: 1,
      defaultValue: 1,
    ),
    'inputs': SchemaNode(
      description:
          'The files it reads, globs relative to its scope; the cache key '
          'covers them and the script.',
      type: 'array',
      items: SchemaNode(type: 'string', minLength: 1),
    ),
    'deterministic': SchemaNode(
      description:
          'False when it reads the network or the clock: never cached.',
      type: 'boolean',
      defaultValue: true,
    ),
    'severity': SchemaNode(type: 'string', enumValues: severityNames),
    'applies': SchemaNode(
      description:
          'An eval callback: the rule runs only where it is true (see `when`).',
      type: 'string',
      minLength: 1,
    ),
    'parameters': SchemaNode(
      description: 'The rule\'s parameters with their defaults.',
      type: 'object',
    ),
  },
);

/// One exception of `checks: exceptions:`.
const checkExceptionSchema = SchemaNode(
  type: 'object',
  additionalProperties: false,
  required: ['rule', 'reason'],
  properties: {
    'rule': SchemaNode(
      description: 'The rule whose findings are exempted.',
      type: 'string',
      pattern: ruleIdPattern,
    ),
    'path': SchemaNode(
      description: 'A glob of the paths whose findings are exempted.',
      type: 'string',
      minLength: 1,
    ),
    'match': SchemaNode(
      description: 'The finding\'s subject (a name, an id) exempted.',
      type: 'string',
      minLength: 1,
    ),
    'count': SchemaNode(
      description: 'The exact number of findings exempted in the path.',
      type: 'integer',
      minimum: 0,
    ),
    'reason': SchemaNode(
      description: 'Why the findings are exempted.',
      type: 'string',
      minLength: 1,
    ),
    'until': SchemaNode(
      description: 'The date the exception ends (`YYYY-MM-DD`).',
      type: 'string',
      pattern: datePattern,
    ),
    'todo': SchemaNode(
      description:
          'The todo that ends the exception when it is completed '
          '(`<quest>/<id>`).',
      type: 'string',
      pattern: todoRefPattern,
    ),
  },
);

/// `scopes:` of `buildkit_master.yaml`.
const scopesSchema = SchemaNode(
  description:
      'Repository-scoped settings: each entry names a repository by its path '
      '(relative to this file\'s folder) and holds its `checks:`, which apply '
      'between the workspace\'s and a project\'s.',
  type: 'array',
  items: SchemaNode(
    type: 'object',
    additionalProperties: false,
    required: ['scope'],
    properties: {
      'scope': SchemaNode(
        description: 'The repository\'s path, e.g. `tom_ai/core`.',
        type: 'string',
        minLength: 1,
      ),
      'checks': SchemaNode(ref: '#/definitions/checks'),
      'release': SchemaNode(
        ref: '#/definitions/release',
        description:
            'The repository\'s release entries (`buildkit :release`); paths relative to the repository.',
      ),
    },
  ),
);
