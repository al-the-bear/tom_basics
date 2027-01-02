/// What buildkit and agentkit share in their tool definitions: the generic
/// commands in the order both list them, the global options, the navigation
/// features and the help footer.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';

import 'buildkit_commands.dart';

/// The generic commands, in the order the tools list them.
const buildKitBaseCommands = <CommandDefinition>[
  // Build tools
  buildCommand,
  cleanCommand,
  versionerCommand,
  bumpversionCommand,
  bumppubspecCommand,
  compilerCommand,
  runnerCommand,
  cleanupCommand,
  dependenciesCommand,
  boundariesCommand,
  apidocCommand,
  apisummaryCommand,
  apireferenceCommand,
  doccheckCommand,
  mdformatCommand,
  configSchemasCommand,
  statsCommand,
  locksCommand,
  publishCommand,
  docIndexCommand,
  licensesCommand,
  doctorCommand,
  toolCommand,
  regenerateCommand,
  runCommand,
  benchCommand,
  pipelineCommand,
  packageCommand,
  bundleNativeCommand,
  releaseCommand,
  configSetCommand,
  configAddCommand,
  configRemoveCommand,
  docsiteCommand,
  publisherCommand,
  projectsCommand,
  statusCommand,
  buildsorterCommand,
  unreferencedCommand,
  executeCommand,
  // Pub commands
  pubgetCommand,
  pubgetallCommand,
  pubupdateCommand,
  pubupdateallCommand,
  // Git tools
  gitCommand,
  gitstatusCommand,
  gitcommitCommand,
  gitpushCommand,
  gitpullCommand,
  gitbranchCommand,
  gittagCommand,
  gitcheckoutCommand,
  gitresetCommand,
  gitcleanCommand,
  gitsyncCommand,
  gitpruneCommand,
  gitstashCommand,
  gitunstashCommand,
  gitcompareCommand,
  gitmergeCommand,
  gitsquashCommand,
  gitrebaseCommand,
  // Other
  findProjectCommand,
  wssetupCommand,
  dcliCommand,
];

/// The navigation features of both tools.
const buildKitFeatures = NavigationFeatures(
  projectTraversal: true,
  gitTraversal: true,
  recursiveScan: true,
  interactiveMode: false,
  dryRun: true,
  jsonOutput: false,
  verbose: true,
);

/// The global options of both tools.
const buildKitGlobalOptions = <OptionDefinition>[
  OptionDefinition.flag(
    name: 'guide',
    abbr: 'g',
    description:
        'Ask the questions of a guided flow first (the git commands that '
        'have one), then run with the answers',
  ),
  OptionDefinition.flag(
    name: 'list',
    abbr: 'l',
    description:
        'Run nothing; list the commands and pipelines, or with a '
        'command the projects it would run on',
  ),
  OptionDefinition.flag(
    name: 'workspace-recursion',
    abbr: 'w',
    description:
        'Also run in the sub-workspaces the scan skips (each with its own '
        'buildkit_master.yaml)',
  ),
];

/// The help footer of the tool [tool] (`buildkit`, `agentkit`).
String buildKitHelpFooter(String tool) =>
    '''
Execution Modes:
  Project Mode (default): Runs from current directory with -s . -r -b defaults
  Workspace Mode:         Runs from workspace root (triggered by -R, -s <path>, -i, -o)

Pipeline Execution:
  Pipelines are defined in buildkit_master.yaml under pipelines: (not in a project's buildkit.yaml).
  Run a pipeline by name: $tool <pipeline-name>

Configuration:
  buildkit_master.yaml — Workspace-level configuration
  buildkit.yaml        — Project-level configuration
''';

/// The commands that moved out of buildkit to agentkit because they need the
/// workspace, fleet or project object models (decision BP-5): buildkit
/// refuses them with [movedToAgentkitMessage] and exit code 2; agentkit's
/// tests hold this set equal to its commands beyond buildkit's.
const movedToAgentkitCommands = <String>{
  'md-links',
  'md-relink',
  'check',
  'diskcare',
  'model',
  'ws-push',
  'ws-update',
  'ws-repo-cleanup',
  'ws-install',
  'skill-reconcile-code',
  'skill-status',
  'skill-dirty-scan',
  'skill-build-binaries',
  'skill-build-all-binaries',
  'skill-build-core-binaries',
  'skill-push-binaries',
  'skill-repos',
  'skill-workspaces',
  'skill-setup-workspace',
  'merge-driver',
  'merge-drivers',
  'skill-dirty-work',
  'skill-stash-triage',
  'skill-fleet-status',
  'skill-fleet-verify',
  'skill-pull',
  'skill-push',
  'skill-reconcile',
  'skill-full-reconcile',
  'skill-full-reconcile-code',
  'skill-full-reconcile-ai',
  'skill-create-all-binaries',
  'skill-pull-code',
  'skill-push-code',
  'skill-local-push',
  'skill-pull-ai',
  'skill-push-ai',
  'skill-reconcile-ai',
  'skill-ai-quests',
  'skill-todo-corpus-sweep',
  'skill-clone',
  'skill-release',
  'skill-pull-binaries',
  'skill-app-locks',
};

/// The first command of [args] (a `:name` argument) that moved to agentkit,
/// or null when none did.
String? movedToAgentkitCommandOf(List<String> args) {
  for (final a in args) {
    if (a.startsWith(':') && movedToAgentkitCommands.contains(a.substring(1))) {
      return a.substring(1);
    }
  }
  return null;
}

/// What buildkit prints for the moved command [name].
String movedToAgentkitMessage(String name) =>
    'buildkit :$name moved to agentkit: run `agentkit :$name`';
