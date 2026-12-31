/// The pipelines of the build files: `pipelines:` of `buildkit_master.yaml`
/// (the workspace's, `buildkit <name>`) and of a project's `buildkit.yaml`
/// (`buildkit :pipeline <name>` and `buildkit <name>` in that project), the
/// same steps and options in both.
library;

import '../schema_node.dart';

/// Pipeline name -> pipeline.
const pipelinesSchema = SchemaNode(
  description: 'Pipeline name -> pipeline; `buildkit <name>` runs one.',
  type: 'object',
  additionalProperties: SchemaNode(
    type: 'object',
    properties: {
      'executable': SchemaNode(
        description:
            'false: only runnable through another pipeline\'s runBefore / runAfter.',
        type: 'boolean',
        defaultValue: true,
      ),
      'description': SchemaNode(
        description: 'Not read by the tools (documentation only).',
        type: 'string',
      ),
      'runBefore': SchemaNode(ref: '#/definitions/stringOrList'),
      'runAfter': SchemaNode(ref: '#/definitions/stringOrList'),
      'global-options': SchemaNode(
        description:
            'Lowest-priority option values for the pipeline\'s commands.',
        type: 'object',
        additionalProperties: SchemaNode(type: ['string', 'number', 'boolean']),
      ),
      'defaultArgs': SchemaNode(
        description:
            'The arguments %{args} names when no words follow -- on the '
            'command line: a list, or one string of words.',
        ref: '#/definitions/stringOrList',
      ),
      'precore': SchemaNode(ref: '#/definitions/pipelineSteps'),
      'core': SchemaNode(ref: '#/definitions/pipelineSteps'),
      'postcore': SchemaNode(ref: '#/definitions/pipelineSteps'),
    },
    additionalProperties: false,
  ),
);

/// A pipeline phase's steps.
const pipelineStepsSchema = SchemaNode(
  type: 'array',
  items: SchemaNode(
    type: 'object',
    properties: {
      'commands': SchemaNode(
        type: 'array',
        items: SchemaNode(
          description:
              'Starts with the tool\'s name (buildkit), shell, shell-scan, stdin (multi-line: the rest is stdin), print, or d4rt (a D4rt step script, run in the process\'s one warm interpreter).',
          type: 'string',
          pattern: '^\\s*(buildkit|shell|shell-scan|stdin|print|d4rt)(\\s|\$)',
        ),
      ),
    },
    additionalProperties: false,
    required: ['commands'],
  ),
);
