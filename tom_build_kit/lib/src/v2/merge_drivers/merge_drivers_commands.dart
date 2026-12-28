/// The command definitions and executors of the merge drivers: the six `_ai`
/// drivers (build_tom 04_wst3) and the two L1 drivers of build artefacts
/// (build_tom 04_wst21).
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import 'merge_drivers_executors.dart';

/// `:merge-driver`.
const mergeDriverCommand = CommandDefinition(
  name: 'merge-driver',
  description:
      'One merge driver as git runs it: <driver> %O %A %B %L %P - merges '
      'theirs into ours (%A)',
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

The two L1 drivers of build artefacts never line-merge: one side wins whole
and they always exit 0. generated-newer-wins (versioner, reflection and bridge
files): the higher buildNumber, then the later build time, else theirs.
pubspec-lock-last-changed (an application's tracked pubspec.lock): the side
whose content the newer commit wrote, else theirs. On a peer of a fleet run
(TOM_FR_ROLE=peer) theirs, the target, wins. The skills' attributes file
(tom_generated.gitattributes, the global core.attributesFile) binds them.
''',
  exitCodes: {
    0: 'merged (%A written), or ours kept; always for the L1 drivers',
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
      'Register the merge drivers in the global git config (--register) and '
      'probe them by behaviour (--check)',
  details: '''
--register writes merge.<driver>.name and merge.<driver>.driver for the eight
drivers (the six `_ai` drivers and the two L1 drivers generated-newer-wins and
pubspec-lock-last-changed), each run through this buildkit (its absolute path;
--command names another). --check registers them, then runs each registered
driver on a small three-way merge through the command line git runs: an `_ai`
driver must keep both sides with LF line endings (the probe of
probe_ai_merge_drivers.py), generated-newer-wins must keep the side with the
higher build whole, pubspec-lock-last-changed the side theirs whole where no
commit wrote either. The attributes binding the L1 drivers to their files is
the skills' (tom_register_generated_merge_driver).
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
      description: 'Only these drivers (comma-separated); default all eight',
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
