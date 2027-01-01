/// The schema of `buildkit.yaml`, ported from the hand-written JSON schema
/// once; the JSON file under `.tom/json-schema/buildkit/` is generated from
/// it (`buildkit :config-schemas`). Edit here, not there.
library;

import 'package:tom_build_base/tom_build_base_v2.dart' show projectIdPattern;

import '../bundle_native_config.dart'
    show bundleIdentifierPattern, bundleNativeKey;
import '../schema_node.dart';
import '../project_tools.dart' show toolNamePattern, toolsKey;
import '../profiles_config.dart'
    show
        applicationKey,
        applicationPlatforms,
        benchKey,
        buildProfilesKey,
        profileEntryNamePattern,
        runConfigurations,
        runProfilesKey;
import '../regenerate_config.dart'
    show regenerateKey, regenerateKinds, regenerateNamePattern;
import '../test_families.dart' show conformanceKey, examplesKey, goldenKey;
import '../test_profiles.dart' show profileNamePattern, testProfilesKey;
import 'test_families_schema.dart';
import 'checks_schema.dart';
import 'deploy_units_schema.dart';
import 'package_release_schema.dart';
import 'pipelines_schema.dart';

/// `buildkit.yaml`.
///
/// Not `const`: the `project_id` pattern is tom_build_base's
/// `projectIdPattern`, the one place it is written.
final buildkitSchema = SchemaDocument(
  fileName: 'buildkit.schema.json',
  id: 'https://tom.ai/schemas/yaml/buildkit/buildkit.schema.json',
  title: 'buildkit.yaml',
  root: SchemaNode(
    description:
        'A project\'s build file: its identity at the top level and one section per tool or buildkit command that has settings for it. Every key here has a reader in tom_build_base, tom_build_kit, tom_test_kit, tom_package_scanner, the generators (d4rtgen, astgen, reflection generator, reflector / analyzer), the dart editor bundler or Tom Deploy (deploykit, tom_deploy: `deploy:`). A bare section (`versioner:`) switches a tool on with its defaults. Pipelines are not read from a project file: they belong in buildkit_master.yaml.',
    type: 'object',
    properties: {
      checksKey: SchemaNode(ref: '#/definitions/checks'),
      deployKey: SchemaNode(ref: '#/definitions/deploy'),
      'project_id': SchemaNode(
        description:
            'The project\'s short id: 2 to 8 upper-case letters and digits, starting with a letter, unique in the workspace folder (the rules project.id and project.id-unique of buildkit :check); listings, `--project <id>`, test ids.',
        type: 'string',
        pattern: projectIdPattern.pattern,
      ),
      'name': SchemaNode(
        description:
            'The project\'s listed name where the one its project file states is not unique or says nothing; also matched by `--project`.',
        type: 'string',
      ),
      'natures': SchemaNode(
        description:
            'Custom natures beyond the detected ones (tom-framework, tom-flutter, tom-server, tom-forge, ...): listed after them, selected by --nature=<name>, checked by the rule project.id (no nature buildkit detects itself).',
        oneOf: [
          SchemaNode(
            type: 'array',
            items: SchemaNode(type: 'string', pattern: '^[a-z][a-z0-9-]*\$'),
          ),
          SchemaNode(type: 'string', pattern: '^[a-z][a-z0-9-]*\$'),
        ],
      ),
      'description': SchemaNode(type: 'string'),
      'license': SchemaNode(
        description: 'SPDX id (tom_package_scanner).',
        type: 'string',
      ),
      'recursive': SchemaNode(
        description:
            'false keeps every tool\'s walk out of the project\'s subfolders, also with -r (FolderScanner).',
        type: 'boolean',
        defaultValue: true,
      ),
      'build': SchemaNode(
        ref: '#/definitions/actionStep',
        description:
            '`buildkit :build` for this project, replacing its language\'s default.',
      ),
      'test': SchemaNode(
        ref: '#/definitions/actionStep',
        description:
            '`testkit :test` for this project: the test command testkit runs for a non-Dart project without a `testkit:` section.',
      ),
      'clean': SchemaNode(
        ref: '#/definitions/actionStep',
        description: '`buildkit :clean` for this project.',
      ),
      'defines': SchemaNode(ref: '#/definitions/defines'),
      toolsKey: SchemaNode(
        description:
            'The project\'s own Dart programs: `buildkit :tool <name> [args]` runs one, compiled AOT on first use into buildkit\'s cache (`.dart_tool/buildkit/tools/` of the workspace folder) and compiled again when its sources or its lock change; testkit\'s custom testers (`testkit: testers:`) name one with `tool:`. No entry in buildkit_master.yaml and no PATH entry.',
        type: 'object',
        propertyNames: SchemaNode(pattern: toolNamePattern),
        additionalProperties: SchemaNode(
          type: 'object',
          additionalProperties: false,
          required: ['entry'],
          properties: {
            'entry': SchemaNode(
              description:
                  'The entry point, relative to the project (`tool/gen_tables.dart`).',
              type: 'string',
              pattern: r'\.dart$',
            ),
            'description': SchemaNode(type: 'string'),
            'inputs': SchemaNode(
              description: 'The files it reads: globs relative to the project.',
              type: 'array',
              items: SchemaNode(type: 'string', minLength: 1),
            ),
            'outputs': SchemaNode(
              description:
                  'The files it writes: globs relative to the project.',
              type: 'array',
              items: SchemaNode(type: 'string', minLength: 1),
            ),
            'freshness': SchemaNode(
              description:
                  'The arguments that make it check, writing nothing, whether its outputs are current (exit 0 when they are): `buildkit :tool <name> --fresh`.',
              type: 'array',
              items: SchemaNode(type: 'string'),
            ),
          },
        ),
      ),
      'pipelines': SchemaNode(
        ref: '#/definitions/pipelines',
        description:
            'The project\'s own pipelines, with the steps and options of the workspace\'s: `buildkit :pipeline <name>` or `buildkit <name>` in the project runs one in the project folder; inside the project its pipeline wins over the workspace\'s of the same name. A step may be a D4rt script (`d4rt <script>`) or a chained tool (`buildkit :<tool>`).',
      ),
      buildProfilesKey: SchemaNode(
        description:
            'Named builds of the project: `buildkit :build --profile <name>` runs the steps in order in the project folder (a web compile probe, a packaging script, a platform build) with the environment, then checks that each output exists.',
        type: 'object',
        propertyNames: SchemaNode(pattern: profileEntryNamePattern),
        additionalProperties: SchemaNode(
          type: 'object',
          additionalProperties: false,
          required: ['steps'],
          properties: {
            'description': SchemaNode(type: 'string'),
            'steps': SchemaNode(
              description:
                  'Shell commands, run in order in the project folder; the first failure stops the profile.',
              type: 'array',
              minItems: 1,
              items: SchemaNode(type: 'string', minLength: 1),
            ),
            'env': SchemaNode(
              type: 'object',
              additionalProperties: SchemaNode(
                type: ['string', 'number', 'boolean'],
              ),
            ),
            'outputs': SchemaNode(
              description:
                  'What it produces: globs relative to the project, each of which must match a file after the steps.',
              type: 'array',
              items: SchemaNode(type: 'string', minLength: 1),
            ),
          },
        ),
      ),
      applicationKey: SchemaNode(
        description:
            'The project\'s application: `buildkit :build --profile application` builds it for the host\'s platform, `--profile <platform>` for that platform (a Dart entry with `dart compile`, a Flutter app with `flutter build <platform>`), into `<output>/<platform>/` with the bundled files beside it.',
        type: 'object',
        additionalProperties: false,
        required: ['name'],
        properties: {
          'name': SchemaNode(
            description: 'The application\'s name, and its executable\'s.',
            type: 'string',
            minLength: 1,
          ),
          'entry': SchemaNode(
            description:
                'The Dart entry point (`bin/main.dart`); none for a Flutter app.',
            type: 'string',
            pattern: r'\.dart$',
          ),
          'platforms': SchemaNode(
            description: 'The platforms it is built for; default the host\'s.',
            type: 'array',
            items: SchemaNode(enumValues: applicationPlatforms),
          ),
          'bundle': SchemaNode(
            description:
                'Files copied beside the executable: globs relative to the project.',
            type: 'array',
            items: SchemaNode(type: 'string', minLength: 1),
          ),
          'output': SchemaNode(
            description: 'The output folder, relative to the project.',
            type: 'string',
            defaultValue: 'build/application',
          ),
        },
      ),
      runProfilesKey: SchemaNode(
        description:
            'Named runs of the project\'s program: `buildkit :run --profile <name>` runs it (a Flutter app with `flutter run`, a Dart program with `dart run`, or the command) with the device, configuration, arguments and environment; `--device` and `--config` override the profile\'s.',
        type: 'object',
        propertyNames: SchemaNode(pattern: profileEntryNamePattern),
        additionalProperties: SchemaNode(
          type: 'object',
          additionalProperties: false,
          properties: {
            'description': SchemaNode(type: 'string'),
            'target': SchemaNode(
              description:
                  'The entry point (`bin/server.dart`, `lib/main.dart`); default the package\'s.',
              type: 'string',
            ),
            'command': SchemaNode(
              description:
                  'The program and its arguments instead of `target` (no shell).',
              type: 'array',
              minItems: 1,
              items: SchemaNode(type: 'string'),
            ),
            'device': SchemaNode(
              description: 'The Flutter device (`-d`).',
              type: 'string',
            ),
            'configuration': SchemaNode(enumValues: runConfigurations),
            'args': SchemaNode(
              type: 'array',
              items: SchemaNode(type: 'string'),
            ),
            'env': SchemaNode(
              type: 'object',
              additionalProperties: SchemaNode(
                type: ['string', 'number', 'boolean'],
              ),
            ),
            'before': SchemaNode(
              description:
                  'Shell commands run first, in order, in the folder the program runs in; the run stops at the first that fails.',
              type: 'array',
              items: SchemaNode(type: 'string', minLength: 1),
            ),
            'dir': SchemaNode(
              description:
                  'The folder the program runs in, relative to the project (an app nested in it); default the project folder.',
              type: 'string',
              minLength: 1,
            ),
          },
        ),
      ),
      benchKey: SchemaNode(
        description:
            'The project\'s benchmarks: programs whose output carries `[PERF] op=<name> ms=<n> [key=value ...]` lines. `buildkit :bench` runs them and shows the measurements, `--collect` keeps each run as `testlog/bench/<name>_<YYYYMMDD-HHMM>[-<label>].csv`, `--compare` compares two runs op by op.',
        type: 'object',
        propertyNames: SchemaNode(pattern: profileEntryNamePattern),
        additionalProperties: SchemaNode(
          type: 'object',
          additionalProperties: false,
          required: ['command'],
          properties: {
            'description': SchemaNode(type: 'string'),
            'command': SchemaNode(
              description:
                  'The program and its arguments (no shell), run in the project folder.',
              type: 'array',
              minItems: 1,
              items: SchemaNode(type: 'string'),
            ),
            'env': SchemaNode(
              type: 'object',
              additionalProperties: SchemaNode(
                type: ['string', 'number', 'boolean'],
              ),
            ),
          },
        ),
      ),
      'package': packageSchema,
      bundleNativeKey: SchemaNode(
        description:
            'The native binaries `buildkit :bundle-native` places in the project\'s macOS application bundle (an Xcode Run Script phase calls it with the build settings CONFIGURATION, TARGET_BUILD_DIR and WRAPPER_NAME): each copied from the binaries layer (TOM_BINARIES_ROOT, else the parent of TOM_BINARY_PATH, else `root`, else the workspace\'s repository of kind binaries) into the bundle; one with `sign` is copied to a new file, signed ad hoc and renamed into place. Release and Profile builds bundle; Debug only with `debug: true`; TOM_BUNDLE_NATIVE_BINARIES=YES or NO overrides.',
        type: 'object',
        additionalProperties: false,
        required: ['files'],
        properties: {
          'root': SchemaNode(
            description:
                'The binaries layer, relative to the project, when the environment names none; default the workspace\'s repository of kind binaries.',
            type: 'string',
            minLength: 1,
          ),
          'debug': SchemaNode(
            description: 'Debug builds bundle too.',
            type: 'boolean',
            defaultValue: false,
          ),
          'files': SchemaNode(
            description: 'The files, in the order they are placed.',
            type: 'array',
            minItems: 1,
            items: SchemaNode(
              type: 'object',
              additionalProperties: false,
              required: ['from', 'to'],
              properties: {
                'from': SchemaNode(
                  description:
                      'The source, relative to the binaries layer; `{platform}` is the host\'s binaries platform (darwin-arm64). A trailing `/` copies a folder\'s contents.',
                  type: 'string',
                  minLength: 1,
                ),
                'to': SchemaNode(
                  description:
                      'The destination folder, relative to the application bundle (`Contents/MacOS`).',
                  type: 'string',
                ),
                'sign': SchemaNode(
                  description:
                      'Sign it ad hoc with this identifier (`codesign --force --sign - --identifier <sign>`).',
                  type: 'string',
                  pattern: bundleIdentifierPattern,
                ),
                'optional': SchemaNode(
                  description: 'A missing source is skipped, not a failure.',
                  type: 'boolean',
                  defaultValue: false,
                ),
                'fresh': SchemaNode(
                  description:
                      'The destination folder is emptied before this entry is copied.',
                  type: 'boolean',
                  defaultValue: false,
                ),
              },
            ),
          ),
        },
      ),
      conformanceKey: conformanceSchema,
      goldenKey: goldenSchema,
      examplesKey: examplesSchema,
      regenerateKey: SchemaNode(
        description:
            'The project\'s generated artefacts other than its D4rt bridges and reflection files: `buildkit :regenerate` runs each entry\'s generator when the hashes of its inputs, its outputs or the generator changed since its last run (`.dart_tool/buildkit/regenerate.json`), and `--check` says whether the outputs are current, writing none of them.',
        type: 'object',
        propertyNames: SchemaNode(pattern: regenerateNamePattern),
        additionalProperties: SchemaNode(
          type: 'object',
          additionalProperties: false,
          required: ['kind', 'inputs', 'outputs'],
          properties: {
            'kind': SchemaNode(
              description: 'What the entry generates.',
              enumValues: regenerateKinds,
            ),
            'description': SchemaNode(type: 'string'),
            'inputs': SchemaNode(
              description:
                  'The files it reads: globs relative to the project; `../<project>/...` reads another project of the same repository.',
              type: 'array',
              minItems: 1,
              items: SchemaNode(type: 'string', minLength: 1),
            ),
            'outputs': SchemaNode(
              description:
                  'The files it writes: globs relative to the project; `../<project>/...` writes into another project of the same repository.',
              type: 'array',
              minItems: 1,
              items: SchemaNode(type: 'string', minLength: 1),
            ),
            'command': SchemaNode(
              description:
                  'The generator as a command (the program and its arguments, no shell), run in the project folder; or `tool`.',
              type: 'array',
              minItems: 1,
              items: SchemaNode(type: 'string'),
            ),
            'tool': SchemaNode(
              description:
                  'The generator as a program of the project\'s `tools:` section, run compiled as `buildkit :tool` runs it; or `command`.',
              type: 'string',
              pattern: toolNamePattern,
            ),
            'args': SchemaNode(
              description: 'The arguments of `tool`.',
              type: 'array',
              items: SchemaNode(type: 'string'),
            ),
            'check': SchemaNode(
              description:
                  'A command that checks, writing nothing, whether the outputs are current (exit 0 when they are); without it a tool\'s `freshness:` arguments, else `--check` regenerates in place, compares and puts the outputs back.',
              type: 'array',
              items: SchemaNode(type: 'string'),
            ),
          },
        ),
      ),
      testProfilesKey: SchemaNode(
        description:
            'Named test runs with what they need around them: `testkit :test --profile <name>` starts the services, runs the tests with the profile\'s environment, tags, time zones and PATH, records every test, and removes the services. A host without Docker, a missing token or a false `when:` skips the profile with the reason, counted apart from pass and fail.',
        type: 'object',
        propertyNames: SchemaNode(pattern: profileNamePattern),
        additionalProperties: SchemaNode(
          type: 'object',
          additionalProperties: false,
          properties: {
            'description': SchemaNode(type: 'string'),
            'services': SchemaNode(
              description:
                  'Services started before the tests and removed after them (also on a stop); a container left by a crashed run is removed by the next run of the same profile.',
              type: 'array',
              items: SchemaNode(
                oneOf: [
                  SchemaNode(
                    description: 'A container started from a Docker image.',
                    type: 'object',
                    additionalProperties: false,
                    required: ['image'],
                    properties: {
                      'image': SchemaNode(type: 'string', minLength: 1),
                      'name': SchemaNode(
                        description:
                            'A short name for messages; default the image name.',
                        type: 'string',
                      ),
                      'args': SchemaNode(
                        description: 'The container\'s command arguments.',
                        type: 'array',
                        items: SchemaNode(type: 'string'),
                      ),
                      'ports': SchemaNode(
                        description:
                            'Container port to host port, published on 127.0.0.1.',
                        type: 'object',
                        additionalProperties: SchemaNode(type: 'integer'),
                      ),
                      'env': SchemaNode(
                        description: 'The container\'s environment.',
                        type: 'object',
                        additionalProperties: SchemaNode(
                          type: ['string', 'number', 'boolean'],
                        ),
                      ),
                      'ready': SchemaNode(ref: '#/definitions/serviceReady'),
                    },
                  ),
                  SchemaNode(
                    description:
                        'The services of a Docker Compose file of the project, started with `docker compose up --wait` (their health checks are the readiness).',
                    type: 'object',
                    additionalProperties: false,
                    required: ['compose'],
                    properties: {
                      'compose': SchemaNode(
                        description:
                            'The Compose file, relative to the project.',
                        type: 'string',
                        minLength: 1,
                      ),
                      'services': SchemaNode(
                        description:
                            'The file\'s services to start; default all of them.',
                        type: 'array',
                        items: SchemaNode(type: 'string'),
                      ),
                      'ready': SchemaNode(ref: '#/definitions/serviceReady'),
                    },
                  ),
                ],
              ),
            ),
            'env': SchemaNode(
              description: 'The tests\' environment, added to the process\'s.',
              type: 'object',
              additionalProperties: SchemaNode(
                type: ['string', 'number', 'boolean'],
              ),
            ),
            'tags': SchemaNode(
              description: 'Test tags the run selects (`dart test --tags`).',
              ref: '#/definitions/stringOrList',
            ),
            'exclude-tags': SchemaNode(
              description:
                  'Test tags the run leaves out (`dart test --exclude-tags`).',
              ref: '#/definitions/stringOrList',
            ),
            'files': SchemaNode(
              description:
                  'The test files the run is given (globs, relative to the project) instead of every test of the project; not with a family (memcheck, companion-app, platform).',
              ref: '#/definitions/stringOrList',
            ),
            'concurrency': SchemaNode(
              description:
                  'How many test files run at once (`dart test --concurrency`); default the runner\'s.',
              type: 'integer',
              minimum: 1,
            ),
            'zones': SchemaNode(
              description:
                  'Time zones (IANA names): the suite runs once per zone with `TZ` set; each test is recorded per zone (`<zone> > <test>`).',
              type: 'array',
              items: SchemaNode(type: 'string', minLength: 1),
            ),
            'path': SchemaNode(
              description:
                  'The PATH the tests see: `prepend:` folders before it; `exclude:` executable names (globs, `git*`) made unreachable — the tests get a PATH of one folder linking every other executable.',
              type: 'object',
              additionalProperties: false,
              properties: {
                'prepend': SchemaNode(
                  type: 'array',
                  items: SchemaNode(type: 'string'),
                ),
                'exclude': SchemaNode(
                  type: 'array',
                  items: SchemaNode(type: 'string'),
                ),
              },
            ),
            'needs-token': SchemaNode(
              description:
                  'Environment variables holding tokens the tests need; without one the profile is skipped, never failed.',
              ref: '#/definitions/stringOrList',
            ),
            'all-skipped': SchemaNode(
              description:
                  '`fail`: a run in which every test skipped fails (the services never answered).',
              type: 'string',
              enumValues: ['fail', 'pass'],
            ),
            'when': SchemaNode(
              description:
                  'A D4rt eval callback: the profile runs only when it answers true, else it is skipped (`project`, `env`, `tool(name)`, `exists(path)`, `succeeds(command, args)` in scope).',
              type: 'string',
            ),

            'memcheck': memcheckSchema,
            'companion-app': companionAppSchema,
            'platform': platformSchema,
          },
        ),
      ),
      'navigation': SchemaNode(
        ref: '#/definitions/navigation',
        description:
            'Merged under each tool section loaded through TomBuildConfig.',
      ),
      'buildkit': SchemaNode(
        ref: '#/definitions/definesOnly',
        description: 'buildkit\'s own section of the project: its defines.',
      ),
      'release': SchemaNode(
        description:
            'Release marker read by tom_package_scanner (a release.md file has the same effect).',
        type: 'object',
        properties: {
          'state': SchemaNode(
            description: '`released` marks the package released.',
            type: 'string',
          ),
        },
        additionalProperties: false,
      ),
      'versioner': SchemaNode(
        description:
            '`buildkit :versioner` writes a version file only for a project with this section; buildkit_master.yaml supplies defaults.',
        type: ['object', 'null'],
        properties: {
          'variable-prefix': SchemaNode(
            description: 'Gives <Prefix>VersionInfo.',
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
      'compiler': SchemaNode(
        description:
            '`buildkit :compiler`; merged over the compiler section of the workspace root\'s buildkit.yaml.',
        type: 'object',
        properties: {
          'skip-compile-with-buildkit': SchemaNode(
            description:
                'true: a buildkit-driven :compiler run skips this project (buildkit itself is built by the bootstrap script).',
            type: 'boolean',
          ),
          'executables': SchemaNode(
            description:
                'The executables this project compiles, by the name they are written as (without .exe). `release: true` puts one in the release set, which :skill-build-binaries builds into tom_binaries/tom/<platform>/. The set is the sum of these flags and the `binaries:` list of buildkit_master.yaml (buildkit :skill-build-binaries --list).',
            type: 'object',
            additionalProperties: SchemaNode(
              type: 'object',
              properties: {
                'release': SchemaNode(
                  description:
                      'true: a release binary, tracked in tom_binaries/tom/<platform>/.',
                  type: 'boolean',
                ),
              },
              additionalProperties: false,
            ),
          ),
          'precompile': SchemaNode(
            type: 'array',
            items: SchemaNode(ref: '#/definitions/commandSection'),
          ),
          'compiles': SchemaNode(
            type: 'array',
            items: SchemaNode(ref: '#/definitions/compileSection'),
          ),
          'postcompile': SchemaNode(
            type: 'array',
            items: SchemaNode(ref: '#/definitions/commandSection'),
          ),
        },
        additionalProperties: false,
      ),
      'cleanup': SchemaNode(
        description:
            '`buildkit :cleanup`: a list of entries, or a map; merged over the workspace\'s.',
        oneOf: [
          SchemaNode(type: 'null'),
          SchemaNode(
            type: 'array',
            items: SchemaNode(ref: '#/definitions/cleanupEntry'),
          ),
          SchemaNode(
            type: 'object',
            properties: {
              'cleanup': SchemaNode(
                type: 'array',
                items: SchemaNode(ref: '#/definitions/cleanupEntry'),
              ),
              'excludes': SchemaNode(ref: '#/definitions/stringOrList'),
              'exclude': SchemaNode(ref: '#/definitions/stringOrList'),
              'protected-folders': SchemaNode(
                ref: '#/definitions/stringOrList',
              ),
              'protectedFolders': SchemaNode(ref: '#/definitions/stringOrList'),
            },
            additionalProperties: false,
          ),
        ],
      ),
      'build_runner': SchemaNode(
        description:
            '`buildkit :runner` builder filters (command line, then project, then buildkit_master.yaml).',
        type: ['object', 'null'],
        properties: {
          'include-builders': SchemaNode(ref: '#/definitions/stringOrList'),
          'include_builders': SchemaNode(ref: '#/definitions/stringOrList'),
          'exclude-builders': SchemaNode(ref: '#/definitions/stringOrList'),
          'exclude_builders': SchemaNode(ref: '#/definitions/stringOrList'),
        },
        additionalProperties: false,
      ),
      'unreferenced': SchemaNode(
        description:
            '`buildkit :unreferenced`: public API nobody in the consumer repositories uses.',
        type: 'object',
        properties: {
          'package-prefix': SchemaNode(type: 'string', minLength: 1),
          'root': SchemaNode(type: 'string', defaultValue: '.'),
          'exclude': SchemaNode(ref: '#/definitions/stringOrList'),
          'consumer-repositories': SchemaNode(
            ref: '#/definitions/stringOrList',
          ),
          'allow': SchemaNode(
            type: 'array',
            items: SchemaNode(
              type: 'object',
              properties: {
                'package': SchemaNode(type: 'string'),
                'symbol': SchemaNode(type: 'string'),
                'reason': SchemaNode(type: 'string', minLength: 1),
              },
              additionalProperties: false,
              required: ['package', 'symbol', 'reason'],
            ),
          ),
        },
        additionalProperties: false,
        required: ['package-prefix'],
      ),
      'boundaries': SchemaNode(
        description:
            '`buildkit :boundaries`: the project\'s contexts and what each may depend on.',
        type: 'object',
        properties: {
          'contexts': SchemaNode(
            type: 'array',
            items: SchemaNode(
              type: 'object',
              properties: {
                'name': SchemaNode(type: 'string'),
                'libraries': SchemaNode(ref: '#/definitions/stringOrList'),
                'public': SchemaNode(ref: '#/definitions/stringOrList'),
                'dependsOn': SchemaNode(ref: '#/definitions/stringOrList'),
                'tests': SchemaNode(ref: '#/definitions/stringOrList'),
              },
              additionalProperties: false,
              required: ['name', 'libraries'],
            ),
            minItems: 1,
          ),
          'tests': SchemaNode(type: 'boolean'),
        },
        additionalProperties: false,
        required: ['contexts'],
      ),
      'tom-resources': SchemaNode(
        description:
            '`buildkit :tom-resources` (and `:build`, which runs it first): the application\'s resource files assembled from the packages it mounts, each under its scope: the text files, one per language, from `lib/resources/<package>_<language>.json` (workspace guideline `_agent_guidelines/i18n.md`, section 8), and the authorization file from `lib/resources/<package>_auth.json` and the application\'s policy (`_agent_guidelines/ui_authorization.md`, section 6).',
        type: 'object',
        properties: {
          'languages': SchemaNode(
            description:
                'The languages, the reference language first (default [en]).',
            type: 'array',
            items: SchemaNode(
              type: 'string',
              pattern: '^[a-z]{2,3}(_[A-Za-z0-9]+)?\$',
            ),
            minItems: 1,
          ),
          'output': SchemaNode(
            description:
                'Where each language\'s JSON file is written, relative to the project; {app} is the pubspec name, {language} the code. Default assets/resources/{app}_{language}.json.',
            type: 'string',
            minLength: 1,
          ),
          'dart': SchemaNode(
            description:
                'Where every language\'s map is written as a Dart const map (textResources), for a program that cannot read a file at start; {app} as in output.',
            type: 'string',
            minLength: 1,
          ),
          'overrides': SchemaNode(
            description:
                'The overrides file per language ({language}), with the output\'s shape, laid over the result last; its top-level form and file sections (Tom Core\'s global captions) are added, every other text must replace one that exists.',
            type: 'string',
            minLength: 1,
          ),
          'auth-output': SchemaNode(
            description:
                'Where the authorization file is written, relative to the project; {app} is the pubspec name. Default assets/resources/{app}_auth.json. Written when a mounted package has lib/resources/<package>_auth.json or the application has a policy.',
            type: 'string',
            minLength: 1,
          ),
          'auth-policy': SchemaNode(
            description:
                'The application\'s policy (YAML: global.paths, roles.<role> with fallback, paths and tags), relative to the project; optional. Default auth_policy.yaml. Checked with Tom Core\'s parser against the assembled catalogue.',
            type: 'string',
            minLength: 1,
          ),
          'functions': SchemaNode(
            description:
                'Text functions the application registers itself (TomTextFunctions.register), besides Tom Core\'s. The resource check refuses a text calling a function that is in neither.',
            type: 'array',
            items: SchemaNode(
              type: 'string',
              pattern: '^[A-Za-z_][A-Za-z0-9_]*\$',
            ),
          ),
          'script-evaluator': SchemaNode(
            description:
                'Whether the application installs a TomTextScriptEvaluator, so a text may hold !{ } scripts. Default false: the resource check refuses such a text.',
            type: 'boolean',
          ),
          'mounts': SchemaNode(
            description:
                'The packages and the scopes they are mounted under, in order; the application\'s own texts are a mount like any other.',
            type: 'array',
            items: SchemaNode(
              type: 'object',
              properties: {
                'scope': SchemaNode(
                  description: 'The scope path (a.b nests one level deeper).',
                  type: 'string',
                  pattern:
                      '^[A-Za-z_][A-Za-z0-9_]*(\\.[A-Za-z_][A-Za-z0-9_]*)*\$',
                ),
                'package': SchemaNode(
                  description:
                      'A dependency of the application with lib/resources/<package>_<language>.json (and, optionally, lib/resources/<package>_auth.json).',
                  type: 'string',
                  minLength: 1,
                ),
              },
              additionalProperties: false,
              required: ['scope', 'package'],
            ),
            minItems: 1,
          ),
        },
        additionalProperties: false,
        required: ['mounts'],
      ),
      'tom-resource-translation': SchemaNode(
        description:
            '`buildkit :tom-resource-export` and `:tom-resource-import`: the languages a package\'s texts are translated into through XLIFF 2.0 files for translation tools (the buildkit user guide, Tom-resource-export and Tom-resource-import Commands).',
        type: 'object',
        properties: {
          'reference': SchemaNode(
            description:
                'The language the texts are written in (default: the first of tom-resources: languages, else en).',
            type: 'string',
            pattern: '^[a-z]{2,3}(_[A-Za-z0-9]+)?\$',
          ),
          'languages': SchemaNode(
            description:
                'The target languages (default: the other languages of tom-resources:, else the language files lib/resources/<package>_<language>.json the package has).',
            type: 'array',
            items: SchemaNode(
              type: 'string',
              pattern: '^[a-z]{2,3}(_[A-Za-z0-9]+)?\$',
            ),
          ),
          'dir': SchemaNode(
            description:
                'The exchange folder the XLIFF files <package>_<language>.xlf are written to and read from, relative to the package (default build/translations).',
            type: 'string',
            minLength: 1,
          ),
        },
        additionalProperties: false,
      ),
      'doccheck': SchemaNode(
        description:
            '`buildkit :doccheck`: this package\'s exceptions to the documents the guidelines ask for; every opt-out carries its reason.',
        type: 'object',
        properties: {
          'skip': SchemaNode(
            description:
                'Leave the whole package out of the check, for this reason (a fixture, a tool-only package).',
            type: 'string',
            minLength: 1,
          ),
          'exclude': SchemaNode(
            description: 'Single checks left out, each with its reason.',
            type: 'object',
            additionalProperties: SchemaNode(type: 'string', minLength: 1),
            propertyNames: SchemaNode(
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
          ),
          'readme-sections': SchemaNode(
            description:
                'The README headings this package must have, replacing the workspace\'s list.',
            type: 'array',
            items: SchemaNode(type: 'string', minLength: 1),
          ),
        },
        additionalProperties: false,
      ),
      'publish': SchemaNode(
        description:
            '`buildkit :publish`: what this package\'s release accepts.',
        type: 'object',
        properties: {
          'accepted-warnings': SchemaNode(
            description:
                'The warnings of `pub publish --dry-run` the package carries on purpose: a dry run with no error and no warning but these publishes; every other warning stops it. An entry that matches no warning any more is reported as stale.',
            type: 'array',
            items: SchemaNode(
              type: 'object',
              properties: {
                'contains': SchemaNode(
                  description: 'A substring of the warning as pub prints it.',
                  type: 'string',
                  minLength: 1,
                ),
                'reason': SchemaNode(
                  description: 'Why the package keeps the warning.',
                  type: 'string',
                  minLength: 1,
                ),
              },
              required: ['contains', 'reason'],
              additionalProperties: false,
            ),
          ),
        },
        additionalProperties: false,
      ),
      'testkit': SchemaNode(
        description:
            'testkit\'s runner for the project: wins over the `test:` step and the language default, Dart included. `runner:` picks a template (built-in, the workspace\'s or this file\'s `runners:`) and the other keys change it; without `runner:`, `command:` is the runner. A section holding only defines, or only `runners:`, names no runner.',
        type: 'object',
        properties: {
          'runner': SchemaNode(
            description: 'A template by name.',
            type: 'string',
            minLength: 1,
          ),
          'runners': SchemaNode(ref: '#/definitions/runnerTemplates'),
          'testers': SchemaNode(
            description:
                'Custom testers: external test programs run after the project\'s runner, their results recorded in the same run as its tests. Each names a program of `tools:` (`tool:`, compiled AOT by buildkit\'s cache) or a shell `command:`, and the format of its report (default `testkit`: one JSON object per line in the file `\$TESTKIT_REPORT` names).',
            type: 'array',
            items: SchemaNode(
              type: 'object',
              additionalProperties: false,
              required: ['name'],
              properties: {
                'name': SchemaNode(
                  description:
                      'The tester\'s name; a test it reports twice under one name is told apart by it.',
                  type: 'string',
                  minLength: 1,
                ),
                'tool': SchemaNode(
                  description: 'A program of this project\'s `tools:`.',
                  type: 'string',
                  pattern: toolNamePattern,
                ),
                'command': SchemaNode(
                  description:
                      'A shell command, run in the project folder; {report} is replaced with the report path.',
                  type: 'string',
                  minLength: 1,
                ),
                'args': SchemaNode(
                  description:
                      'With `tool:`, its arguments; {report} is replaced with the report path.',
                  type: 'array',
                  items: SchemaNode(type: 'string'),
                ),
                'report': SchemaNode(
                  ref: '#/definitions/runnerReport',
                  defaultValue: 'testkit',
                ),
                'report-path': SchemaNode(
                  description: 'Path or glob of the report it writes.',
                  type: 'string',
                ),
                'each': SchemaNode(
                  ref: '#/definitions/eachEntries',
                  description:
                      'Instead of `tool:` or `command:`: programs run one by one after `build:`, each run one test.',
                ),
                'build': SchemaNode(
                  description:
                      'With `each:`, a command run first; a failing build stops the run.',
                  type: 'string',
                  minLength: 1,
                ),
                'env': SchemaNode(
                  description:
                      'With `each:`, environment variables for every run.',
                  type: 'object',
                  additionalProperties: SchemaNode(type: 'string'),
                ),
              },
              oneOf: [
                SchemaNode(required: ['tool']),
                SchemaNode(required: ['command']),
                SchemaNode(required: ['each']),
              ],
              not: SchemaNode(
                anyOf: [
                  // build: and env: go with each:.
                  SchemaNode(
                    allOf: [
                      SchemaNode(not: SchemaNode(required: ['each'])),
                      SchemaNode(
                        anyOf: [
                          SchemaNode(required: ['build']),
                          SchemaNode(required: ['env']),
                        ],
                      ),
                    ],
                  ),
                  // each: reports by exit codes.
                  SchemaNode(
                    allOf: [
                      SchemaNode(required: ['each']),
                      SchemaNode(
                        anyOf: [
                          SchemaNode(required: ['report']),
                          SchemaNode(required: ['report-path']),
                          SchemaNode(required: ['args']),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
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
          'filter': SchemaNode(ref: '#/definitions/runnerFilter'),
          'binaries': SchemaNode(
            ref: '#/definitions/runnerTemplate/properties/binaries',
          ),
          'build': SchemaNode(
            ref: '#/definitions/runnerTemplate/properties/build',
          ),
          'env': SchemaNode(ref: '#/definitions/runnerTemplate/properties/env'),
          'each': SchemaNode(
            ref: '#/definitions/eachEntries',
            description:
                'The per-file runner, in place of `runner:` and `command:`: after `build:`, each entry runs its `command:` once for every file its `files:` globs match (sorted, relative to the project), or once without `files:`, and records one test per run, passed when it exits 0. `env:` applies to every run.',
          ),
          'coverage': SchemaNode(
            description:
                'The coverage gate of a Dart or Flutter package (`testkit :coverage`): the threshold it is held to and the files left out of its figure.',
            type: 'object',
            properties: {
              'threshold': SchemaNode(
                description:
                    'The line coverage, in percent, the package must reach; below it `:coverage` exits 1.',
                type: 'number',
                minimum: 0,
                maximum: 100,
                defaultValue: 80,
              ),
              'exclude': SchemaNode(
                description:
                    'Globs, relative to the package, of further files left out (added to the generated-file defaults).',
                type: 'array',
                items: SchemaNode(type: 'string', minLength: 1),
              ),
              'defaultExcludes': SchemaNode(
                description:
                    'Leave out the generated files (*.g.dart, *.reflection.dart, *.reflection_segment.dart, *.b.dart, *.versioner.dart); false: only `exclude:` applies.',
                type: 'boolean',
                defaultValue: true,
              ),
            },
            additionalProperties: false,
          ),
          'defines': SchemaNode(ref: '#/definitions/defines'),
        },
        patternProperties: {
          '^.+-defines\$': SchemaNode(ref: '#/definitions/defines'),
        },
        additionalProperties: false,
        not: SchemaNode(
          anyOf: [
            // A runner's settings without a runner, `command:` or `each:`.
            SchemaNode(
              allOf: [
                SchemaNode(not: SchemaNode(required: ['runner'])),
                SchemaNode(not: SchemaNode(required: ['command'])),
                SchemaNode(not: SchemaNode(required: ['each'])),
                SchemaNode(
                  anyOf: [
                    SchemaNode(required: ['report']),
                    SchemaNode(required: ['report-path']),
                    SchemaNode(required: ['filter']),
                    SchemaNode(required: ['binaries']),
                    SchemaNode(required: ['build']),
                    SchemaNode(required: ['env']),
                  ],
                ),
              ],
            ),
            // `each:` beside a runner, a command or a report setting.
            SchemaNode(
              allOf: [
                SchemaNode(required: ['each']),
                SchemaNode(
                  anyOf: [
                    SchemaNode(required: ['runner']),
                    SchemaNode(required: ['command']),
                    SchemaNode(required: ['report']),
                    SchemaNode(required: ['report-path']),
                    SchemaNode(required: ['filter']),
                    SchemaNode(required: ['binaries']),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
      'd4rtgen': SchemaNode(ref: '#/definitions/d4rtgen'),
      'astgen': SchemaNode(ref: '#/definitions/astgen'),
      'tom_reflection_generator': SchemaNode(
        description: 'The reflection generator (tool `reflectiongenerator`).',
        type: ['object', 'null'],
        properties: {
          'generate_for': SchemaNode(ref: '#/definitions/stringOrList'),
          'package': SchemaNode(type: 'string', defaultValue: 'tom_reflection'),
          'extension': SchemaNode(
            type: 'string',
            defaultValue: '.reflection.dart',
          ),
          'use_all_capabilities': SchemaNode(type: 'boolean'),
          'reflection_segment': SchemaNode(
            description:
                'Also generate the package\'s reflection segment (lib/src/<package>.reflection_segment.dart with its manifest): the reflection data of its own classes, which every seed reaching the package links against.',
            type: 'boolean',
          ),
        },
        additionalProperties: false,
      ),
      'tom_reflector': SchemaNode(
        ref: '#/definitions/analyzerConfig',
        description: 'The reflector (tool `reflector`).',
      ),
      'tom_analyzer': SchemaNode(
        ref: '#/definitions/analyzerConfig',
        description:
            'The analyzer (tools `tom_analyzer`, `reflection_analyzer`).',
      ),
      'dart-editor-bundler': SchemaNode(
        description:
            'tom_dart_editor_bundler: analyzer summaries for the Dart editor. Unknown keys are refused by the bundler; the section\'s defines are not handed to it.',
        type: 'object',
        properties: {
          'defines': SchemaNode(ref: '#/definitions/defines'),
          'out-dir': SchemaNode(
            type: 'string',
            defaultValue: 'assets/summaries',
          ),
          'generated-helper': SchemaNode(
            type: 'string',
            defaultValue: 'lib/generated/summary_scopes.g.dart',
          ),
          'sdk-summary': SchemaNode(
            type: 'string',
            defaultValue: 'sdk_summary.sum',
          ),
          'bundles': SchemaNode(
            type: 'array',
            items: SchemaNode(
              type: 'object',
              properties: {
                'name': SchemaNode(type: 'string'),
                'packages': SchemaNode(
                  type: 'array',
                  items: SchemaNode(type: 'string'),
                ),
                'sdk-only': SchemaNode(type: 'boolean', defaultValue: false),
                'implicit-imports': SchemaNode(
                  type: 'array',
                  items: SchemaNode(type: 'string'),
                ),
                'allowed-package-prefixes': SchemaNode(
                  type: 'array',
                  items: SchemaNode(type: 'string'),
                ),
                'include-all-package-completions': SchemaNode(
                  type: 'boolean',
                  defaultValue: false,
                ),
              },
              additionalProperties: false,
              required: ['name'],
            ),
            minItems: 1,
          ),
        },
        patternProperties: {
          '^.+-defines\$': SchemaNode(ref: '#/definitions/defines'),
        },
        additionalProperties: false,
        required: ['bundles'],
      ),
    },
    patternProperties: {
      '^.+-defines\$': SchemaNode(ref: '#/definitions/defines'),
    },
    additionalProperties: false,
  ),
  definitions: {
    'checks': checksSchema,
    'deploy': deploySchema,
    'deployUnit': deployUnitSchema,
    'checkException': checkExceptionSchema,
    'scriptRule': scriptRuleSchema,
    'toolRule': toolRuleSchema,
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
    'serviceReady': SchemaNode(
      description:
          'When a service is ready: `http:` a URL answering 2xx, `eval:` a D4rt eval callback answering true (both polled), within `timeout:` (`60s`, `2m` or seconds; default 60 s).',
      type: 'object',
      additionalProperties: false,
      properties: {
        'http': SchemaNode(type: 'string', minLength: 1),
        'eval': SchemaNode(type: 'string', minLength: 1),
        'timeout': SchemaNode(
          type: ['string', 'integer'],
          pattern: r'^\s*\d+\s*(ms|s|m|h)?\s*$',
        ),
      },
    ),
    'pipelines': pipelinesSchema,
    'pipelineSteps': pipelineStepsSchema,
    'eachEntries': SchemaNode(
      description:
          'Commands run once per file of a glob, or once: each run is one test, passed when it exits 0. In the command and the name, {file} is the file\'s path relative to the project and {file-name} its name without the extension.',
      type: 'array',
      minItems: 1,
      items: SchemaNode(
        type: 'object',
        additionalProperties: false,
        required: ['command'],
        properties: {
          'files': SchemaNode(
            ref: '#/definitions/stringOrList',
            description:
                'Globs, relative to the project, of the files the command runs for; a glob that matches no file fails the run.',
          ),
          'command': SchemaNode(
            description: 'The shell command, run in the project folder.',
            type: 'string',
            minLength: 1,
          ),
          'name': SchemaNode(
            description:
                'The test\'s name; default {file}. Needed without `files:`.',
            type: 'string',
            minLength: 1,
          ),
        },
        anyOf: [
          SchemaNode(required: ['files']),
          SchemaNode(required: ['name']),
        ],
      ),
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
    'stringList': SchemaNode(
      type: 'array',
      items: SchemaNode(type: 'string'),
    ),
    'defines': SchemaNode(
      description:
          'name -> value for `-m <MODE>` runs and placeholders; a value may refer to another define as @[name].',
      type: ['object', 'null'],
      additionalProperties: SchemaNode(type: ['string', 'number', 'boolean']),
    ),
    'definesOnly': SchemaNode(
      type: ['object', 'null'],
      properties: {'defines': SchemaNode(ref: '#/definitions/defines')},
      patternProperties: {
        '^.+-defines\$': SchemaNode(ref: '#/definitions/defines'),
      },
      additionalProperties: false,
    ),
    'actionStep': SchemaNode(
      description:
          'One command, a list of commands run in order, or false / null for nothing to do.',
      oneOf: [
        SchemaNode(type: 'string'),
        SchemaNode(
          type: 'array',
          items: SchemaNode(type: 'string'),
        ),
        SchemaNode(type: 'boolean', enumValues: [false]),
        SchemaNode(type: 'null'),
      ],
    ),
    'navigation': SchemaNode(
      type: 'object',
      properties: {
        'project': SchemaNode(type: 'string'),
        'projects': SchemaNode(ref: '#/definitions/stringOrList'),
        'config': SchemaNode(type: 'string'),
        'scan': SchemaNode(type: 'string'),
        'recursive': SchemaNode(type: 'boolean'),
        'verbose': SchemaNode(type: 'boolean'),
        'exclude': SchemaNode(ref: '#/definitions/stringOrList'),
        'exclude-projects': SchemaNode(ref: '#/definitions/stringOrList'),
        'excludeProjects': SchemaNode(ref: '#/definitions/stringOrList'),
        'recursion-exclude': SchemaNode(ref: '#/definitions/stringOrList'),
        'recursionExclude': SchemaNode(ref: '#/definitions/stringOrList'),
      },
      additionalProperties: false,
    ),
    'platforms': SchemaNode(
      ref: '#/definitions/stringOrList',
      description:
          'darwin-arm64, darwin-x64, linux-x64, linux-arm64, linux-armhf, win32-x64, win32-arm64 (windows-*), the generic linux / macos / darwin / windows / win32, or a glob such as linux-*.',
    ),
    'commandSection': SchemaNode(
      description: 'Exactly one of pipeline, commandline, command.',
      type: 'object',
      properties: {
        'pipeline': SchemaNode(ref: '#/definitions/stringOrList'),
        'commandline': SchemaNode(ref: '#/definitions/stringOrList'),
        'command': SchemaNode(ref: '#/definitions/stringOrList'),
        'platforms': SchemaNode(ref: '#/definitions/platforms'),
      },
      additionalProperties: false,
      oneOf: [
        SchemaNode(required: ['pipeline']),
        SchemaNode(required: ['commandline']),
        SchemaNode(required: ['command']),
      ],
    ),
    'compileSection': SchemaNode(
      description:
          'Exactly one of pipeline, commandline, command; `files` unless pipeline is used. Placeholders: %{file}, %{file.path|name|basename|extension|dir}, %{target-os|target-arch|dart-target-os|dart-target-arch|target-platform|target-platform-vs|current-os|current-arch|current-platform|current-platform-vs}.',
      type: 'object',
      properties: {
        'pipeline': SchemaNode(ref: '#/definitions/stringOrList'),
        'commandline': SchemaNode(ref: '#/definitions/stringOrList'),
        'command': SchemaNode(ref: '#/definitions/stringOrList'),
        'files': SchemaNode(ref: '#/definitions/stringOrList'),
        'targets': SchemaNode(ref: '#/definitions/platforms'),
        'platforms': SchemaNode(ref: '#/definitions/platforms'),
      },
      additionalProperties: false,
      oneOf: [
        SchemaNode(required: ['pipeline']),
        SchemaNode(required: ['commandline', 'files']),
        SchemaNode(required: ['command', 'files']),
      ],
    ),
    'cleanupEntry': SchemaNode(
      oneOf: [
        SchemaNode(description: 'A glob.', type: 'string'),
        SchemaNode(
          type: 'object',
          properties: {
            'globs': SchemaNode(ref: '#/definitions/stringOrList'),
            'glob': SchemaNode(ref: '#/definitions/stringOrList'),
            'excludes': SchemaNode(ref: '#/definitions/stringOrList'),
            'exclude': SchemaNode(ref: '#/definitions/stringOrList'),
          },
          additionalProperties: false,
          anyOf: [
            SchemaNode(required: ['globs']),
            SchemaNode(required: ['glob']),
          ],
        ),
      ],
    ),
    'd4rtgen': SchemaNode(
      description: 'd4rtgen (tom_d4rt_generator BridgeConfig).',
      type: ['object', 'null'],
      properties: {
        'name': SchemaNode(type: 'string'),
        'modules': SchemaNode(
          type: 'array',
          items: SchemaNode(
            type: 'object',
            properties: {
              'name': SchemaNode(type: 'string'),
              'outputPath': SchemaNode(type: 'string'),
              'barrelImport': SchemaNode(type: 'string'),
              'barrelFiles': SchemaNode(ref: '#/definitions/stringList'),
              'excludePatterns': SchemaNode(ref: '#/definitions/stringList'),
              'excludeClasses': SchemaNode(ref: '#/definitions/stringList'),
              'excludeEnums': SchemaNode(ref: '#/definitions/stringList'),
              'excludeFunctions': SchemaNode(ref: '#/definitions/stringList'),
              'excludeConstructors': SchemaNode(
                ref: '#/definitions/stringList',
              ),
              'excludeVariables': SchemaNode(ref: '#/definitions/stringList'),
              'excludeSourcePatterns': SchemaNode(
                ref: '#/definitions/stringList',
              ),
              'followAllReExports': SchemaNode(
                type: 'boolean',
                defaultValue: true,
              ),
              'skipReExports': SchemaNode(ref: '#/definitions/stringList'),
              'followReExports': SchemaNode(ref: '#/definitions/stringList'),
              'importShowClause': SchemaNode(ref: '#/definitions/stringList'),
              'importHideClause': SchemaNode(ref: '#/definitions/stringList'),
              'generateDeprecatedElements': SchemaNode(
                type: 'boolean',
                defaultValue: false,
              ),
              'deprecatedAllowlist': SchemaNode(
                ref: '#/definitions/stringList',
              ),
              'strictNamedArgs': SchemaNode(
                description:
                    'This module\'s strictNamedArgs setting; overrides the d4rtgen-level one.',
                type: 'boolean',
              ),
            },
            additionalProperties: false,
            required: ['name', 'outputPath'],
          ),
        ),
        'helpersImport': SchemaNode(type: 'string'),
        'd4rtImport': SchemaNode(type: 'string'),
        'generateBarrel': SchemaNode(type: 'boolean', defaultValue: true),
        'barrelPath': SchemaNode(type: 'string'),
        'generateDartscript': SchemaNode(type: 'boolean', defaultValue: true),
        'dartscriptPath': SchemaNode(type: 'string'),
        'registrationClass': SchemaNode(type: 'string'),
        'libraryPath': SchemaNode(type: 'string'),
        'generateTestRunner': SchemaNode(type: 'boolean', defaultValue: false),
        'testRunnerPath': SchemaNode(type: 'string'),
        'importedBridges': SchemaNode(
          type: 'array',
          items: SchemaNode(
            type: 'object',
            properties: {
              'import': SchemaNode(type: 'string'),
              'class': SchemaNode(type: 'string'),
            },
            additionalProperties: false,
            required: ['import', 'class'],
          ),
        ),
        'recursiveBoundTypes': SchemaNode(ref: '#/definitions/stringList'),
        'generateProxies': SchemaNode(type: 'boolean', defaultValue: false),
        'proxiesOutputPath': SchemaNode(type: 'string'),
        'proxyClasses': SchemaNode(
          type: 'array',
          items: SchemaNode(
            oneOf: [
              SchemaNode(type: 'string'),
              SchemaNode(
                type: 'object',
                properties: {
                  'className': SchemaNode(type: 'string'),
                  'proxyName': SchemaNode(type: 'string'),
                  'mixinVariants': SchemaNode(ref: '#/definitions/stringList'),
                  'typeArgVariants': SchemaNode(
                    type: 'array',
                    items: SchemaNode(
                      type: 'object',
                      properties: {
                        'typeArg': SchemaNode(type: 'string'),
                        'defaultExpr': SchemaNode(type: 'string'),
                      },
                      additionalProperties: false,
                      required: ['typeArg', 'defaultExpr'],
                    ),
                  ),
                  'superArgDefaults': SchemaNode(
                    type: 'object',
                    additionalProperties: SchemaNode(type: 'string'),
                  ),
                  'instantiations': SchemaNode(
                    type: 'array',
                    items: SchemaNode(ref: '#/definitions/stringList'),
                  ),
                  'libraryPath': SchemaNode(type: 'string'),
                },
                additionalProperties: false,
                required: ['className'],
              ),
            ],
          ),
        ),
        'relaxerOutputPath': SchemaNode(type: 'string'),
        'priorRelaxerModules': SchemaNode(ref: '#/definitions/stringList'),
        'generateAllRelaxers': SchemaNode(type: 'boolean', defaultValue: true),
        'relaxerClasses': SchemaNode(
          type: 'array',
          items: SchemaNode(
            oneOf: [
              SchemaNode(type: 'string'),
              SchemaNode(
                type: 'object',
                properties: {'className': SchemaNode(type: 'string')},
                additionalProperties: false,
                required: ['className'],
              ),
            ],
          ),
        ),
        'additionalRelaxerTypes': SchemaNode(ref: '#/definitions/stringList'),
        'recreatorClasses': SchemaNode(
          type: 'array',
          items: SchemaNode(
            oneOf: [
              SchemaNode(type: 'string'),
              SchemaNode(
                type: 'object',
                properties: {
                  'className': SchemaNode(type: 'string'),
                  'innerTypes': SchemaNode(ref: '#/definitions/stringList'),
                },
                additionalProperties: false,
                required: ['className'],
              ),
            ],
          ),
        ),
        'genericInterceptors': SchemaNode(
          type: 'array',
          items: SchemaNode(
            type: 'object',
            properties: {
              'className': SchemaNode(type: 'string'),
              'methodName': SchemaNode(type: 'string'),
              'isStatic': SchemaNode(type: 'boolean', defaultValue: false),
              'typeArgVariants': SchemaNode(ref: '#/definitions/stringList'),
              'contextArgIndex': SchemaNode(type: 'integer', defaultValue: 0),
              'contextArgType': SchemaNode(
                type: 'string',
                defaultValue: 'BuildContext',
              ),
              'fallbackExpr': SchemaNode(type: 'string'),
            },
            additionalProperties: false,
            required: ['className', 'methodName'],
          ),
        ),
        'genericConstructors': SchemaNode(
          type: 'array',
          items: SchemaNode(
            type: 'object',
            properties: {
              'className': SchemaNode(type: 'string'),
              'kind': SchemaNode(
                type: 'string',
                enumValues: ['namedPassthrough', 'nullableValue'],
                defaultValue: 'nullableValue',
              ),
              'typeArgVariants': SchemaNode(ref: '#/definitions/stringList'),
              'namedArgs': SchemaNode(
                type: 'array',
                items: SchemaNode(
                  type: 'object',
                  properties: {
                    'name': SchemaNode(type: 'string'),
                    'type': SchemaNode(type: 'string'),
                  },
                  additionalProperties: false,
                  required: ['name', 'type'],
                ),
              ),
              'includeDynamicArm': SchemaNode(
                type: 'boolean',
                defaultValue: false,
              ),
            },
            additionalProperties: false,
            required: ['className'],
          ),
        ),
        'yieldVoidCallbacks': SchemaNode(type: 'boolean', defaultValue: false),
        'stableCallbackWrappers': SchemaNode(
          description:
              'Every generated callback wrapper is handed out through D4.stableCallback, so one script function gets one native wrapper per native function type and a bridged remove*(callback) finds the function add*(callback) registered (GEN-136). Needs an interpreter with D4.stableCallback (tom_d4rt 1.298.0, tom_d4rt_ast 0.279.0).',
          type: 'boolean',
          defaultValue: false,
        ),
        'strictNamedArgs': SchemaNode(
          description:
              'Generated adapters that take named arguments refuse the ones their declaration does not have (D4.rejectUnknownNamedArgs, tom_d4rt 1.284.0 / tom_d4rt_ast 0.265.0). A module\'s own strictNamedArgs overrides it.',
          type: 'boolean',
          defaultValue: false,
        ),
        'receiverProxies': SchemaNode(type: 'boolean', defaultValue: true),
        'receiverProxyExclude': SchemaNode(ref: '#/definitions/stringList'),
        'omitDeprecatedBefore': SchemaNode(
          description:
              'Leave out what was deprecated before this SDK version (major.minor.patch, e.g. 3.9.0), read from each @Deprecated message: class members, constructors, optional named parameters, top-level declarations (tom_d4rt_generator 1.82.0).',
          type: 'string',
          pattern: r'^\d+\.\d+\.\d+(-[0-9A-Za-z.]+)?$',
        ),
        'typeMappings': SchemaNode(
          type: 'object',
          additionalProperties: SchemaNode(type: 'string'),
        ),
        'additionalImports': SchemaNode(ref: '#/definitions/stringList'),
        'defines': SchemaNode(ref: '#/definitions/defines'),
      },
      patternProperties: {
        '^.+-defines\$': SchemaNode(ref: '#/definitions/defines'),
      },
      additionalProperties: false,
    ),
    'astgen': SchemaNode(
      description: 'astgen (tom_ast_generator).',
      type: ['object', 'null'],
      properties: {
        'convert': SchemaNode(
          type: 'array',
          items: SchemaNode(
            type: 'object',
            properties: {
              'entrypoints': SchemaNode(description: 'Glob.', type: 'string'),
              'output': SchemaNode(type: 'string'),
              'root': SchemaNode(type: 'string', defaultValue: '.'),
              'exclude': SchemaNode(ref: '#/definitions/stringOrList'),
              'preserve_structure': SchemaNode(
                type: 'boolean',
                defaultValue: false,
              ),
              'include_sourcemap': SchemaNode(
                type: 'boolean',
                defaultValue: false,
              ),
              'include_imports': SchemaNode(
                type: 'boolean',
                defaultValue: false,
              ),
              'import_depth': SchemaNode(type: 'integer', defaultValue: 1),
              'include_relative_imports': SchemaNode(
                type: 'boolean',
                defaultValue: true,
              ),
            },
            additionalProperties: false,
            required: ['entrypoints', 'output'],
          ),
        ),
        'project': SchemaNode(type: 'string'),
        'verbose': SchemaNode(type: 'boolean'),
        'defines': SchemaNode(ref: '#/definitions/defines'),
      },
      patternProperties: {
        '^.+-defines\$': SchemaNode(ref: '#/definitions/defines'),
      },
      additionalProperties: false,
    ),
    'analyzerConfig': SchemaNode(
      description: 'tom_reflector_model TomAnalyzerConfig.',
      type: ['object', 'null'],
      properties: {
        'barrels': SchemaNode(ref: '#/definitions/stringList'),
        'output_format': SchemaNode(
          description: 'json gives JSON, anything else YAML (analyzer only).',
          type: 'string',
          defaultValue: 'yaml',
        ),
        'output_file': SchemaNode(type: 'string'),
        'reflection_output_file': SchemaNode(type: 'string'),
        'reflectionOutputFile': SchemaNode(type: 'string'),
        'workspace_root': SchemaNode(type: 'string'),
        'followReExports': SchemaNode(
          oneOf: [
            SchemaNode(type: 'boolean'),
            SchemaNode(ref: '#/definitions/stringOrList'),
          ],
        ),
        'follow_re_exports': SchemaNode(
          oneOf: [
            SchemaNode(type: 'boolean'),
            SchemaNode(ref: '#/definitions/stringOrList'),
          ],
        ),
        'skipReExports': SchemaNode(ref: '#/definitions/stringList'),
        'skip_re_exports': SchemaNode(ref: '#/definitions/stringList'),
        'include_deprecated_members': SchemaNode(
          type: 'boolean',
          defaultValue: false,
        ),
        'includeDeprecatedMembers': SchemaNode(
          type: 'boolean',
          defaultValue: false,
        ),
        'defines': SchemaNode(ref: '#/definitions/defines'),
      },
      patternProperties: {
        '^.+-defines\$': SchemaNode(ref: '#/definitions/defines'),
      },
      additionalProperties: false,
    ),
  },
);
