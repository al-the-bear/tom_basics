/// The schema of `buildkit_master.yaml`, ported from the hand-written JSON schema
/// once; the JSON file under `.tom/json-schema/buildkit/` is generated from
/// it (`buildkit :config-schemas`). Edit here, not there.
library;

import '../schema_node.dart';
import 'checks_schema.dart';

/// `buildkit_master.yaml`.
const buildkitMasterSchema = SchemaDocument(
  fileName: 'buildkit_master.schema.json',
  id: 'https://tom.ai/schemas/yaml/buildkit/buildkit_master.schema.json',
  title: 'buildkit_master.yaml',
  root: SchemaNode(
    description:
        'The workspace file of the build tools (tom_build_base and the tools on it): its presence marks the workspace root; buildkit reads its navigation defaults, pipelines, macros and defines, nested-tool wiring, environment checks and the workspace defaults of versioner and runner; issuekit reads its `issuekit:` section. Every key here has a reader in tom_build_base, tom_build_kit or tom_issue_kit; keys marked \'not read\' are accepted as documentation only.',
    type: 'object',
    properties: {
      checksKey: SchemaNode(ref: '#/definitions/checks'),
      scopesKey: scopesSchema,
      'buildkit': SchemaNode(
        description:
            'buildkit\'s own section: defines persisted by `buildkit :define` (defines, <MODE>-defines) and, when the file has no top-level `pipelines`, the pipelines.',
        type: ['object', 'null'],
        properties: {
          'pipelines': SchemaNode(ref: '#/definitions/pipelines'),
          'defines': SchemaNode(ref: '#/definitions/defines'),
        },
        patternProperties: {
          '^.+-defines\$': SchemaNode(ref: '#/definitions/defines'),
        },
        additionalProperties: false,
      ),
      'macros': SchemaNode(
        description:
            'Runtime macros persisted by `buildkit :macro` (name -> expansion).',
        type: 'object',
        additionalProperties: SchemaNode(type: 'string'),
      ),
      'pipelines': SchemaNode(ref: '#/definitions/pipelines'),
      'natures': SchemaNode(
        description:
            'Natures the workspace declares, detected in every project folder below it (tom_build_base declared natures); they replace a tool\'s of the same name.',
        ref: '#/definitions/natureDeclarations',
      ),
      'required-environment': SchemaNode(
        description:
            'Checked before every run of the tool (not for help, version, --nested, the setup pipeline, or a run of commands that need no environment such as :projects; not with TOM_BOOTSTRAP_ALLOW_MISSING_SETUP set): an error stops the run and the output says how to fix it; warnings show with -v and in `doctor`. Version tests run in `doctor` only.',
        type: 'object',
        properties: {
          'setup': SchemaNode(
            type: 'object',
            properties: {
              'instructions': SchemaNode(
                description: 'Printed when a check fails with an error.',
                type: 'string',
              ),
              'setup-pipeline': SchemaNode(
                description:
                    'The pipeline that sets up what is missing: named in the how-to-fix output, and not held back by the checks itself.',
                type: 'string',
              ),
            },
            additionalProperties: false,
          ),
          'env-variables': SchemaNode(
            type: 'array',
            items: SchemaNode(
              type: 'object',
              properties: {
                'name': SchemaNode(
                  description: 'The environment variable that must be set.',
                  type: 'string',
                ),
                'error': SchemaNode(
                  description:
                      'Message when it is missing (an error; wins over warning).',
                  type: 'string',
                ),
                'warning': SchemaNode(
                  description: 'Message when it is missing (a warning).',
                  type: 'string',
                ),
              },
              additionalProperties: false,
              required: ['name'],
            ),
          ),
          'folders': SchemaNode(
            type: 'array',
            items: SchemaNode(
              type: 'object',
              properties: {
                'name': SchemaNode(type: 'string'),
                'path': SchemaNode(
                  description: '\$VAR and \$[VAR] are expanded.',
                  type: 'string',
                ),
                'error': SchemaNode(type: 'string'),
                'warning': SchemaNode(type: 'string'),
              },
              additionalProperties: false,
              required: ['path'],
            ),
          ),
          'binaries': SchemaNode(
            type: 'array',
            items: SchemaNode(
              type: 'object',
              properties: {
                'name': SchemaNode(
                  description: 'Not read by the tools (documentation only).',
                  type: 'string',
                ),
                'binary': SchemaNode(
                  description:
                      'Looked up in binaryPath, binaryPath/<os>-<arch>, then on PATH.',
                  type: 'string',
                ),
                'version-test': SchemaNode(
                  description:
                      'Shell command; the first N.N[.N] in its output is the version.',
                  type: 'string',
                ),
                'version-constraint': SchemaNode(
                  description: 'Only the caret form ^X.Y[.Z] is enforced.',
                  type: 'string',
                ),
                'version-error': SchemaNode(
                  description: '%{version-constraint} is substituted.',
                  type: 'string',
                ),
                'error': SchemaNode(
                  description:
                      'When the binary is missing; %{version-constraint} is substituted.',
                  type: 'string',
                ),
                'warning': SchemaNode(
                  description:
                      'When the binary is missing; %{version-constraint} is substituted.',
                  type: 'string',
                ),
              },
              additionalProperties: false,
              required: ['binary'],
            ),
          ),
          'pipelines': SchemaNode(
            ref: '#/definitions/pipelines',
            description:
                'Read only when the file has no top-level `pipelines`.',
          ),
          'binaryPath': SchemaNode(
            description:
                'Where the binaries checked under `binaries` are looked for first, the folder and its <os>-<arch> folder; \$VAR and \$[VAR] are expanded.',
            type: 'string',
          ),
        },
        additionalProperties: false,
      ),
      'nested_tools': SchemaNode(
        description:
            'Tools buildkit runs as its own :commands with the same traversal (nested tool wiring).',
        type: 'object',
        additionalProperties: SchemaNode(
          type: 'object',
          properties: {
            'binary': SchemaNode(
              description: 'Default: the entry\'s key.',
              type: 'string',
            ),
            'mode': SchemaNode(
              type: 'string',
              enumValues: ['standalone', 'multi_command'],
              defaultValue: 'standalone',
            ),
            'commands': SchemaNode(
              description:
                  'multi_command only: host command name -> the tool\'s command.',
              type: 'object',
              additionalProperties: SchemaNode(type: 'string'),
            ),
            'natures': SchemaNode(
              description:
                  'The natures the tool recognises, detected in every project folder of the workspace (tom_build_base declared natures).',
              ref: '#/definitions/natureDeclarations',
            ),
          },
          additionalProperties: false,
        ),
      ),
      'navigation': SchemaNode(
        description:
            'Traversal defaults of the build commands; command-line options win, and the lists add to the command line\'s.',
        type: 'object',
        properties: {
          'scan': SchemaNode(type: 'string', defaultValue: '.'),
          'recursive': SchemaNode(type: 'boolean', defaultValue: false),
          'exclude': SchemaNode(ref: '#/definitions/stringList'),
          'exclude-projects': SchemaNode(ref: '#/definitions/stringList'),
          'excludeProjects': SchemaNode(ref: '#/definitions/stringList'),
          'recursion-exclude': SchemaNode(ref: '#/definitions/stringList'),
          'recursionExclude': SchemaNode(ref: '#/definitions/stringList'),
        },
        additionalProperties: false,
      ),
      'versioner': SchemaNode(
        ref: '#/definitions/versioner',
        description:
            'Workspace defaults of `buildkit :versioner`; a project\'s own `versioner:` section wins, and only a project with one gets a version file.',
      ),
      'build_runner': SchemaNode(
        ref: '#/definitions/buildRunner',
        description:
            'Workspace defaults of `buildkit :runner` when neither the command line nor the project sets a builder filter.',
      ),
      'issuekit': SchemaNode(
        description: 'issuekit\'s settings (tom_issue_kit IssuekitConfig).',
        type: 'object',
        properties: {
          'issue_tracking': SchemaNode(
            type: 'object',
            properties: {
              'issues_repo': SchemaNode(
                description: 'owner/repo of the issues.',
                type: 'string',
                pattern: '^[^/\\s]+/[^/\\s]+\$',
              ),
              'tests_repo': SchemaNode(
                description: 'owner/repo of the test entries.',
                type: 'string',
                pattern: '^[^/\\s]+/[^/\\s]+\$',
              ),
              'default_severity': SchemaNode(
                type: 'string',
                defaultValue: 'normal',
              ),
              'default_reporter': SchemaNode(type: 'string'),
              'migrated': SchemaNode(
                description:
                    'The date `issuekit :migrate-issues` moved the workspace\'s old GitHub-numbered issues into the quests (YYYY-MM-DD). Written by issuekit; while it is missing, the first command that works on issues runs the migration.',
                pattern: '^[0-9]{4}-[0-9]{2}-[0-9]{2}\$',
              ),
            },
            additionalProperties: false,
            required: ['issues_repo', 'tests_repo'],
          ),
          'github_auth': SchemaNode(
            type: 'object',
            properties: {
              'token': SchemaNode(type: 'string'),
              'env_variable': SchemaNode(
                type: 'string',
                defaultValue: 'GITHUB_TOKEN',
              ),
              'token_file': SchemaNode(type: 'string'),
            },
            additionalProperties: false,
          ),
          'tests_clone': SchemaNode(
            description:
                'A local clone of the tests repository, absolute or relative to the workspace root: `issuekit :aggregate` writes the consolidated baseline (baselines/consolidated_<MMDD_HHMM>.csv) and the regression report (reports/regression_report.md) into it, without committing them.',
            type: 'string',
            minLength: 1,
          ),
        },
        additionalProperties: false,
      ),
      'doccheck': SchemaNode(
        description:
            '`buildkit :doccheck`: the documents every package carries (packages opt out in their buildkit.yaml).',
        type: 'object',
        properties: {
          'checks': SchemaNode(
            description: 'The checks that apply; default all.',
            type: 'array',
            items: SchemaNode(
              enumValues: [
                'readme',
                'attribution',
                'readme-sections',
                'changelog',
                'example',
                'doc',
                'guidelines-index',
              ],
            ),
            uniqueItems: true,
          ),
          'readme-sections': SchemaNode(
            description:
                'The README headings every package must have, each matched on its opening words (case-insensitive); default Features, Installation, Quick start, Documentation.',
            type: 'array',
            items: SchemaNode(type: 'string', minLength: 1),
          ),
        },
        additionalProperties: false,
      ),
      'binaries': SchemaNode(
        description:
            'The release binaries (beside the `release: true` executables of the projects\' buildkit.yaml; the set is the sum, an entry in both is fine): any project\'s executable, what no project compiles (bundled applications and libraries, binaries another tool builds), the short names and per-platform limits. buildkit :skill-build-binaries --list prints the set and where each entry is declared.',
        type: 'array',
        items: SchemaNode(
          type: 'object',
          properties: {
            'name': SchemaNode(
              description:
                  'The file or folder name in tom_binaries/tom/<platform>/ (an executable without .exe), or under `path`.',
              type: 'string',
              minLength: 1,
            ),
            'project': SchemaNode(
              description:
                  'The project whose :compiler writes it: its folder name or its path from the workspace root.',
              type: 'string',
            ),
            'built-by': SchemaNode(
              description:
                  'What builds it when no project\'s :compiler does (another tool, a script); :skill-build-binaries names it and leaves the files alone.',
              type: 'string',
            ),
            'bundled': SchemaNode(
              description:
                  'true: put there by hand and never built (an application, a third-party library); kept as it is.',
              type: 'boolean',
            ),
            'path': SchemaNode(
              description:
                  'The folder in tom_binaries that holds it, when not tom/<platform> (e.g. pdfium); %{platform} is the platform.',
              type: 'string',
            ),
            'files': SchemaNode(
              ref: '#/definitions/stringList',
              description:
                  'More files of it in the same folder (a library the executable loads).',
            ),
            'short': SchemaNode(
              description:
                  'Short names: on macOS and Linux a symlink to it; on Windows a Git Bash script and a .cmd that call it (and a hard link, with windows-hard-link).',
              type: 'array',
              items: SchemaNode(
                oneOf: [
                  SchemaNode(type: 'string', minLength: 1),
                  SchemaNode(
                    type: 'object',
                    properties: {
                      'name': SchemaNode(type: 'string', minLength: 1),
                      'target': SchemaNode(
                        description:
                            'What it points to, relative to the folder (default: the entry itself).',
                        type: 'string',
                      ),
                    },
                    additionalProperties: false,
                    required: ['name'],
                  ),
                ],
              ),
            ),
            'windows-hard-link': SchemaNode(
              description:
                  'On Windows also `<short>.exe`, a hard link to the executable.',
              type: 'boolean',
            ),
            'platforms': SchemaNode(
              ref: '#/definitions/stringList',
              description:
                  'The platforms it exists on (darwin-arm64, linux-x64, win32-x64, ...); default every one.',
            ),
            'notes': SchemaNode(type: 'string'),
          },
          additionalProperties: false,
          required: ['name'],
        ),
      ),
      'testkit': SchemaNode(
        description: 'testkit\'s workspace settings.',
        type: 'object',
        properties: {
          'runners': SchemaNode(
            ref: '#/definitions/runnerTemplates',
            description:
                'Test-runner templates every project of the workspace sees: detected by their applies:, or picked with testkit: runner: in a project\'s buildkit.yaml.',
          ),
        },
        additionalProperties: false,
      ),
    },
    additionalProperties: false,
  ),
  definitions: {
    'natureDeclarations': natureDeclarationsSchema,
    'checks': checksSchema,
    'checkException': checkExceptionSchema,
    'scriptRule': scriptRuleSchema,
    'stringList': SchemaNode(
      type: 'array',
      items: SchemaNode(type: 'string'),
    ),
    'stringOrList': SchemaNode(
      oneOf: [
        SchemaNode(type: 'string'),
        SchemaNode(
          type: 'array',
          items: SchemaNode(type: 'string'),
        ),
      ],
    ),
    'defines': SchemaNode(
      description:
          'name -> value; a value may refer to another define as @[name].',
      type: ['object', 'null'],
      additionalProperties: SchemaNode(type: ['string', 'number', 'boolean']),
    ),
    'pipelines': SchemaNode(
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
            additionalProperties: SchemaNode(
              type: ['string', 'number', 'boolean'],
            ),
          ),
          'precore': SchemaNode(ref: '#/definitions/pipelineSteps'),
          'core': SchemaNode(ref: '#/definitions/pipelineSteps'),
          'postcore': SchemaNode(ref: '#/definitions/pipelineSteps'),
        },
        additionalProperties: false,
      ),
    ),
    'pipelineSteps': SchemaNode(
      type: 'array',
      items: SchemaNode(
        type: 'object',
        properties: {
          'commands': SchemaNode(
            type: 'array',
            items: SchemaNode(
              description:
                  'Starts with the tool\'s name (buildkit), shell, shell-scan, stdin (multi-line: the rest is stdin) or print.',
              type: 'string',
              pattern: '^\\s*(buildkit|shell|shell-scan|stdin|print)(\\s|\$)',
            ),
          ),
        },
        additionalProperties: false,
        required: ['commands'],
      ),
    ),
    'versioner': SchemaNode(
      type: ['object', 'null'],
      properties: {
        'variable-prefix': SchemaNode(
          description: 'Gives <Prefix>VersionInfo; default Tom.',
          type: 'string',
        ),
        'variablePrefix': SchemaNode(type: 'string'),
        'output': SchemaNode(
          type: 'string',
          defaultValue: 'lib/src/version.versioner.dart',
        ),
        'version': SchemaNode(
          description: 'Overrides the pubspec version.',
          type: 'string',
        ),
        'includeGitCommit': SchemaNode(type: 'boolean', defaultValue: true),
      },
      additionalProperties: false,
    ),
    'buildRunner': SchemaNode(
      type: ['object', 'null'],
      properties: {
        'include-builders': SchemaNode(ref: '#/definitions/stringOrList'),
        'include_builders': SchemaNode(ref: '#/definitions/stringOrList'),
        'exclude-builders': SchemaNode(ref: '#/definitions/stringOrList'),
        'exclude_builders': SchemaNode(ref: '#/definitions/stringOrList'),
      },
      additionalProperties: false,
    ),
    'runnerFilter': SchemaNode(
      description:
          'How the runner selects tests by name for --failed / --mismatched: arguments appended to its command.',
      type: 'object',
      properties: {
        'args': SchemaNode(
          description:
              '{names} in an argument: the selected names joined with join; an argument that is exactly {name}: one argument per name.',
          type: 'array',
          items: SchemaNode(type: 'string'),
          minItems: 1,
        ),
        'join': SchemaNode(
          description: 'What joins the names in {names}.',
          type: 'string',
          defaultValue: '|',
        ),
        'regex': SchemaNode(
          description: 'Escape each name as a regular expression.',
          type: 'boolean',
          defaultValue: true,
        ),
        'cut': SchemaNode(
          description:
              'Cut each name at the first occurrence of this text (/ for a Go subtest, [ for a parametrized pytest test).',
          type: 'string',
        ),
        'tail': SchemaNode(
          description:
              'Keep what follows the last occurrence of this text in each name (\' > \' for vitest\'s \'math > adds\').',
          type: 'string',
        ),
        'each': SchemaNode(
          description:
              'Arguments repeated once per name after args, {name} replaced: [--match, \'{name}\'].',
          type: 'array',
          items: SchemaNode(type: 'string'),
          minItems: 1,
        ),
        'qualify': SchemaNode(
          description:
              'Hand each name with its group before it, joined by this text (\'.\': tests.test_calc.TestCalc.test_adds).',
          type: 'string',
        ),
      },
      additionalProperties: false,
      anyOf: [
        SchemaNode(required: ['args']),
        SchemaNode(required: ['each']),
      ],
    ),
    'runnerApplies': SchemaNode(
      description:
          'When the template is detected for a project: every condition given holds.',
      type: 'object',
      properties: {
        'nature': SchemaNode(
          description: 'One of the project\'s natures.',
          anyOf: [
            SchemaNode(ref: '#/definitions/runnerNature'),
            SchemaNode(
              type: 'array',
              items: SchemaNode(ref: '#/definitions/runnerNature'),
              minItems: 1,
            ),
          ],
        ),
        'files': SchemaNode(
          description:
              'One of these files (globs, relative to the project) exists.',
          type: 'array',
          items: SchemaNode(type: 'string'),
        ),
        'contains': SchemaNode(
          description:
              'Each file exists and matches its regular expression; a glob as the file: one of its matches.',
          type: 'object',
          additionalProperties: SchemaNode(type: 'string'),
        ),
        'any': SchemaNode(
          description:
              'One of these condition sets holds, besides the other conditions.',
          type: 'array',
          items: SchemaNode(ref: '#/definitions/runnerApplies'),
          minItems: 1,
        ),
        'scripts': SchemaNode(
          description:
              'Each package.json script exists and matches its regular expression.',
          type: 'object',
          additionalProperties: SchemaNode(type: 'string'),
        ),
        'dependency': SchemaNode(
          description:
              'package.json names one of these in dependencies or devDependencies.',
          anyOf: [
            SchemaNode(type: 'string'),
            SchemaNode(
              type: 'array',
              items: SchemaNode(type: 'string'),
            ),
          ],
        ),
      },
      additionalProperties: false,
      minProperties: 1,
    ),
    'runnerNature': SchemaNode(
      type: 'string',
      enumValues: [
        'typescript',
        'javascript',
        'python',
        'java',
        'scala',
        'go',
        'rust',
        'cpp',
        'c',
      ],
    ),
    'runnerReport': SchemaNode(
      type: 'string',
      enumValues: [
        'testkit',
        'junit',
        'go-json',
        'libtest',
        'libtest-json',
        'jest-json',
        'mocha-json',
        'testng',
        'cppunit',
        'check',
        'unity',
        'tap',
      ],
    ),
    'runnerTemplate': SchemaNode(
      description:
          'A test-runner template. A template named like a built-in (jest, node-test, pytest, maven, gradle, sbt, gotestsum, go-test, cargo-nextest, cargo-test, ctest, gtest, ...) or a workspace template changes it, taking the fields it leaves out from it.',
      type: 'object',
      properties: {
        'command': SchemaNode(
          description: '{report} is replaced with the report path.',
          type: 'string',
          minLength: 1,
        ),
        'report': SchemaNode(
          ref: '#/definitions/runnerReport',
          defaultValue: 'testkit',
        ),
        'report-path': SchemaNode(
          description: 'Path or glob of the report the command writes.',
          type: 'string',
        ),
        'binaries': SchemaNode(
          description:
              'Test programs (globs): the command runs once for each executable they match, {binary} its path, {binary-name} its name, {report} a report file of its own.',
          anyOf: [
            SchemaNode(type: 'string', minLength: 1),
            SchemaNode(
              type: 'array',
              items: SchemaNode(type: 'string', minLength: 1),
            ),
          ],
        ),
        'build': SchemaNode(
          description:
              'A command run once before the tests, which builds them; a failing build stops the run.',
          type: 'string',
          minLength: 1,
        ),
        'env': SchemaNode(
          description:
              'Environment variables for the command; {report}, {report-dir}, {binary} and {binary-name} are replaced in the values.',
          type: 'object',
          additionalProperties: SchemaNode(type: 'string'),
        ),
        'filter': SchemaNode(
          anyOf: [
            SchemaNode(ref: '#/definitions/runnerFilter'),
            SchemaNode(type: 'null'),
          ],
        ),
        'applies': SchemaNode(
          anyOf: [
            SchemaNode(ref: '#/definitions/runnerApplies'),
            SchemaNode(type: 'null'),
          ],
        ),
      },
      additionalProperties: false,
    ),
    'runnerTemplates': SchemaNode(
      description: 'Test-runner templates by name.',
      type: 'object',
      additionalProperties: SchemaNode(ref: '#/definitions/runnerTemplate'),
    ),
  },
);

/// A `natures:` map of declared natures (tom_build_base
/// `NatureDeclaration.parseAll`): a name and the tests that detect it.
const natureDeclarationsSchema = SchemaNode(
  type: 'object',
  propertyNames: SchemaNode(pattern: r'^[a-z][a-z0-9-]*$'),
  additionalProperties: SchemaNode(
    type: 'object',
    properties: {
      'description': SchemaNode(
        description: 'What the nature means, one line.',
        type: 'string',
      ),
      'when': SchemaNode(
        description:
            'The nature holds when any entry holds; an entry holds when all its tests hold.',
        type: 'array',
        minItems: 1,
        items: SchemaNode(
          type: 'object',
          properties: {
            'buildkit': SchemaNode(
              description:
                  'A key or key path (a.b) of the folder\'s buildkit.yaml.',
              type: 'string',
            ),
            'file': SchemaNode(
              description:
                  'A file or glob in the folder; wildcards in the last segment only.',
              type: 'string',
            ),
            'pattern': SchemaNode(
              description:
                  'A regular expression (multi-line) the file of file: or in: matches.',
              type: 'string',
            ),
            'key': SchemaNode(
              description:
                  'A key path present in the in: file (YAML, JSON, TOML).',
              type: 'string',
            ),
            'in': SchemaNode(
              description: 'The file key: (and pattern:) is read in.',
              type: 'string',
            ),
            'dependency': SchemaNode(
              description:
                  'A dependency the project declares in a manifest of its languages.',
              type: 'string',
            ),
          },
          minProperties: 1,
          additionalProperties: false,
        ),
      ),
    },
    required: ['when'],
    additionalProperties: false,
  ),
);
