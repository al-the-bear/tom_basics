/// The schemas of the test families (`test_families.dart`): `conformance:`,
/// `golden:` and `examples:` of a `buildkit.yaml`, and the `memcheck:`,
/// `companion-app:` and `platform:` keys of a test profile. The typed
/// readers check what crosses keys (a parity entry naming a runner, a
/// profile running one family).
library;

import '../schema_node.dart';
import '../test_families.dart' show leakCheckers, platformSystems, stageTimes;

const _strings = SchemaNode(
  type: 'array',
  items: SchemaNode(type: 'string', minLength: 1),
);

const _stringOrList = SchemaNode(ref: '#/definitions/stringOrList');

const _env = SchemaNode(
  type: 'object',
  additionalProperties: SchemaNode(type: ['string', 'number', 'boolean']),
);

const _duration = SchemaNode(
  description: 'A duration: `500ms`, `60s`, `5m`, `1h`, or seconds.',
  type: ['string', 'integer'],
);

/// The keys of a family command beside its own.
const _commandProperties = <String, SchemaNode>{
  'command': SchemaNode(
    description: 'The shell command, run in `dir`.',
    type: 'string',
    minLength: 1,
  ),
  'dir': SchemaNode(
    description: 'Its folder, relative to the project (default the project).',
    type: 'string',
  ),
  'build': SchemaNode(
    description: 'Commands run first, in `dir`; a failing one fails the item.',
    type: 'array',
    items: SchemaNode(type: 'string'),
  ),
  'env': _env,
  'needs': SchemaNode(
    description:
        'Programs that must be on the PATH; without one the item is skipped with the reason.',
    ref: '#/definitions/stringOrList',
  ),
};

/// A family command: a string (the command alone) or a mapping with
/// [extra] beside the command's keys, [required] among them.
SchemaNode _command(
  String description, {
  Map<String, SchemaNode> extra = const {},
  List<String> required = const ['command'],
}) => SchemaNode(
  description: description,
  oneOf: [
    const SchemaNode(type: 'string', minLength: 1),
    SchemaNode(
      type: 'object',
      additionalProperties: false,
      required: required,
      properties: {..._commandProperties, ...extra},
    ),
  ],
);

/// `conformance:` of a `buildkit.yaml`.
final conformanceSchema = SchemaNode(
  description:
      'A shared corpus replayed by one runner per language: `testkit :test` records `conformance > <language>` per runner; `testkit :parity` flips one expectation of a corpus file and requires every runner the parity table names to fail.',
  type: 'object',
  additionalProperties: false,
  required: ['corpus', 'runners'],
  properties: {
    'corpus': const SchemaNode(
      description:
          'The corpus folder, relative to the project; `{corpus}` in a runner\'s command is its absolute path.',
      type: 'string',
      minLength: 1,
    ),
    'runners': SchemaNode(
      description: 'The runner of each language.',
      type: 'object',
      additionalProperties: _command('A language\'s conformance runner.'),
    ),
    'parity': const SchemaNode(
      description:
          'Corpus file (relative to the corpus) to the runners that replay it; a file not named is replayed by every runner.',
      type: 'object',
      additionalProperties: _strings,
    ),
  },
);

/// `golden:` of a `buildkit.yaml`.
final goldenSchema = SchemaNode(
  description:
      'A golden writer per language: `testkit :test` runs each and records `golden > <language>` — the log byte-identical to the `reference` writer\'s, else to its committed version.',
  type: 'object',
  additionalProperties: false,
  required: ['writers'],
  properties: {
    'reference': const SchemaNode(
      description: 'The writer whose log every other log must equal.',
      type: 'string',
    ),
    'writers': SchemaNode(
      type: 'object',
      additionalProperties: _command(
        'A language\'s golden writer and the log it writes.',
        required: const ['command', 'output'],
        extra: const {
          'output': SchemaNode(
            description: 'The log it writes, relative to the project.',
            type: 'string',
            minLength: 1,
          ),
        },
      ),
    ),
  },
);

/// `examples:` of a `buildkit.yaml`.
final examplesSchema = SchemaNode(
  description:
      'Programs whose output must equal an expected output: `testkit :test` runs each and records `example > <name>`.',
  type: 'object',
  additionalProperties: false,
  required: ['run'],
  properties: {
    'expect': const SchemaNode(
      description:
          'The expected output of every example that names none, relative to the project.',
      type: 'string',
    ),
    'placeholders': const SchemaNode(
      description:
          'Name to regular expression: a `{{name}}` in a line of the expected output matches what it describes (a version, a timestamp).',
      type: 'object',
      additionalProperties: SchemaNode(type: 'string'),
    ),
    'run': SchemaNode(
      type: 'object',
      additionalProperties: _command(
        'An example: its command, its expected output and exit code.',
        extra: const {
          'expect': SchemaNode(type: 'string'),
          'exit': SchemaNode(type: 'integer'),
        },
      ),
    ),
  },
);

/// `memcheck:` of a test profile.
const memcheckSchema = SchemaNode(
  description:
      'Native programs checked instead of the project\'s tests: per target `memcheck > <target> > sanitizers` (the sanitizer build runs clean and prints what the plain build prints) and `memcheck > <target> > leaks`.',
  type: 'object',
  additionalProperties: SchemaNode(
    type: 'object',
    additionalProperties: false,
    required: ['program'],
    properties: {
      'dir': SchemaNode(type: 'string'),
      'build': SchemaNode(
        description: 'Commands that build the program and its sanitizer build.',
        type: 'array',
        items: SchemaNode(type: 'string'),
      ),
      'program': SchemaNode(
        description: 'The plain build, relative to `dir`.',
        type: 'string',
        minLength: 1,
      ),
      'args': SchemaNode(
        type: 'array',
        items: SchemaNode(type: 'string'),
      ),
      'sanitized': SchemaNode(
        description:
            'The AddressSanitizer / UBSan build, relative to `dir`; without it only the leak check runs.',
        type: 'string',
      ),
      'leaks': SchemaNode(
        description:
            '`auto`: `leaks --atExit` on macOS, else valgrind, else LeakSanitizer on Linux.',
        type: 'string',
        enumValues: leakCheckers,
      ),
      'needs': _stringOrList,
    },
  ),
);

/// `companion-app:` of a test profile.
const companionAppSchema = SchemaNode(
  description:
      'An app the tests drive: built, started (when `start` is set), the `drive` files run one by one under an idle watchdog, each test recorded; stages run before or after them, each skippable by a D4rt eval callback.',
  type: 'object',
  additionalProperties: false,
  required: ['app', 'drive'],
  properties: {
    'app': SchemaNode(
      description: 'The app folder, relative to the project (`{app}`).',
      type: 'string',
      minLength: 1,
    ),
    'build': SchemaNode(
      description: 'Commands run in the app folder first.',
      type: 'array',
      items: SchemaNode(type: 'string'),
    ),
    'start': SchemaNode(
      description:
          'The command that starts the app (in its folder), stopped after the run.',
      type: 'string',
    ),
    'ready': SchemaNode(
      description:
          'A regular expression the started app\'s output matches once it is ready.',
      type: 'string',
    ),
    'ready-timeout': _duration,
    'drive': SchemaNode(
      description:
          'The test files (globs, relative to the project) driven one by one.',
      ref: '#/definitions/stringOrList',
    ),
    'drive-command': SchemaNode(
      description:
          'How a file is driven; `{file}` is the file, `{base}` its name without `.dart`, `{out}` the log folder, `{id}` the run id. It reports in the package:test JSON protocol. Default `flutter test {file} --reporter json`.',
      type: 'string',
    ),
    'idle-timeout': _duration,
    'timeout': _duration,
    'run-id': SchemaNode(
      description:
          'The run\'s id (`{id}`), with `{date}` its start minute (`yyyymmdd-HHMM`); default `{date}`. `testkit :test --run-id` gives a run another, so two runs can share one.',
      type: 'string',
      minLength: 1,
    ),
    'drive-report': SchemaNode(
      description:
          'The file the drive command writes its package:test JSON report to (`--file-reporter json:<file>`), relative to the project, with `{out}`, `{base}`, `{file}`, `{id}`; its results are read from there and the command\'s output stays the file\'s log. Default: the command reports on stdout.',
      type: 'string',
      minLength: 1,
    ),
    'logs': SchemaNode(
      description:
          'The folder of the run\'s logs, relative to the project, with `{profile}` and `{id}` (it must contain `{id}`); default `testlog/families/companion_{profile}_{id}`.',
      type: 'string',
      minLength: 1,
    ),
    'stages': SchemaNode(
      description:
          'Commands run before or after the driven files (`{app}`, `{out}`, `{id}`), each recorded as `stage > <name>`.',
      type: 'object',
      additionalProperties: SchemaNode(
        type: 'object',
        additionalProperties: false,
        required: ['command'],
        properties: {
          'command': SchemaNode(type: 'string', minLength: 1),
          'at': SchemaNode(type: 'string', enumValues: stageTimes),
          'skip': SchemaNode(
            description:
                'A D4rt eval callback: the stage is skipped when it answers true (the process\'s one interpreter).',
            type: 'string',
          ),
        },
      ),
    ),
  },
);

/// `platform:` of a test profile.
const platformSchema = SchemaNode(
  description:
      'The tests on another platform from this machine: `command` in a Linux container, or under Wine for `windows` (an amd64 container), recorded as `platform > <profile>`.',
  type: 'object',
  additionalProperties: false,
  required: ['os', 'command'],
  properties: {
    'os': SchemaNode(type: 'string', enumValues: platformSystems),
    'image': SchemaNode(type: 'string'),
    'dockerfile': SchemaNode(
      description:
          'A folder with a Dockerfile, relative to the project, built first.',
      type: 'string',
    ),
    'build-args': SchemaNode(
      description:
          'Build arguments; `{dart-version}` is this host\'s Dart version, '
          '`{flutter-version}` its Flutter version (read only when used; a '
          'profile using it is skipped on a host without flutter).',
      type: 'object',
      additionalProperties: SchemaNode(type: 'string'),
    ),
    'mounts': SchemaNode(
      description:
          'Project folder to container path: mounted read-only, or copied in with `closure`.',
      type: 'object',
      additionalProperties: SchemaNode(type: 'string'),
    ),
    'prepare': SchemaNode(
      description:
          'Commands run on this machine first, in the project; `{out}` is the run\'s folder, at `/check` in the container; `{dart-version}` and `{flutter-version}` are filled as in `build-args`.',
      type: 'array',
      items: SchemaNode(type: 'string'),
    ),
    'closure': SchemaNode(
      description:
          'Copy the project\'s `path:` dependency closure in instead of mounting anything: the files git does not ignore in each folder, with the repository and workspace markers, archived on this machine, copied into the container as `/packages.tar` and unpacked at `/src` before the command; the run\'s folder and the `mounts` are copied in, `/check` copied back after the run; the folders, relative to `/src`, in `/check/closure.txt`.',
      type: 'boolean',
    ),
    'env': _env,
    'command': SchemaNode(
      description: 'The command run in the container.',
      type: 'string',
      minLength: 1,
    ),
  },
);
