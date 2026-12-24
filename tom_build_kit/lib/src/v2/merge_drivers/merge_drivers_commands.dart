/// The command definitions and executors of the `_ai` merge drivers
/// (build_tom 04_wst3).
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import 'merge_drivers_executors.dart';

/// `:merge-driver`.
const mergeDriverCommand = CommandDefinition(
  name: 'merge-driver',
  description:
      'One `_ai` merge driver as git runs it: <driver> %O %A %B %L %P - '
      'merges theirs into ours (%A)',
  details: '''
The six `_ai` merge drivers, in Dart (the TypeScript bundle's port; decision
DP-part-bootstrap-5 (a)). Git runs them from the global git config, as
`buildkit :merge-drivers --register` writes it:

  "<buildkit>" :merge-driver <driver> %O %A %B %L %P

Drivers: ai-yaml-smart (todo files and configs, key by key; entries the merge
does not touch keep their text), ai-block-history (compacted_history.md),
ai-trail (live and summary trails), ai-history-json, ai-history-md,
ai-md-sections (Markdown by ## section). The sides are read with LF line
endings and %A is written with LF.
''',
  exitCodes: {
    0: 'merged (%A written), or ours kept',
    1:
        'git keeps its conflict markers (unrecognised or unparseable input, '
        'bad arguments), or ai-md-sections wrote its own markers',
  },
  examples: ['buildkit :merge-driver ai-trail O A B 7 live-trail.md'],
  canRunStandalone: true,
  requiresTraversal: false,
  needsEnvironment: false,
);

/// `:merge-drivers`.
const mergeDriversCommand = CommandDefinition(
  name: 'merge-drivers',
  description:
      'Register the `_ai` merge drivers in the global git config (--register) '
      'and probe them by behaviour (--check)',
  details: '''
--register writes merge.<driver>.name and merge.<driver>.driver for the six
`_ai` drivers, each run through this buildkit (its absolute path; --command
names another). --check registers them, then runs each registered driver on a
small three-way merge through the command line git runs and requires both
sides kept and LF line endings (the probe of probe_ai_merge_drivers.py).
''',
  exitCodes: {
    0: 'registered; with --check every driver passed its probe',
    1: 'git config failed, no buildkit found, or a driver failed its probe',
    2: 'neither or both of --register and --check, or an unknown driver',
  },
  options: [
    OptionDefinition.flag(
      name: 'register',
      description: 'Register the drivers',
    ),
    OptionDefinition.flag(
      name: 'check',
      description: 'Register the drivers and probe each by behaviour',
    ),
    OptionDefinition.option(
      name: 'drivers',
      description: 'Only these drivers (comma-separated); default all six',
      valueName: 'a,b',
    ),
    OptionDefinition.option(
      name: 'command',
      description:
          'The buildkit git runs (default this buildkit, else buildkit on the '
          'PATH)',
      valueName: 'path',
    ),
  ],
  examples: [
    'buildkit :merge-drivers --register',
    'buildkit :merge-drivers --check',
    'buildkit -n :merge-drivers --register',
  ],
  canRunStandalone: true,
  requiresTraversal: false,
  needsEnvironment: false,
);

/// The definitions.
const List<CommandDefinition> mergeDriverCommands = [
  mergeDriverCommand,
  mergeDriversCommand,
];

/// The executors by command name.
Map<String, CommandExecutor> mergeDriverExecutors() => {
  'merge-driver': MergeDriverExecutor(),
  'merge-drivers': MergeDriversExecutor(),
};
