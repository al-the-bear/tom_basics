/// The buildkit tool: its definition from tom_build_kit_base's generic
/// commands. The commands that need the workspace, fleet or project object
/// models moved to agentkit (decision BP-5): [movedToAgentkit] names them.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/commands.dart';

import '../version.versioner.dart';

/// Buildkit tool definition.
final buildkitTool = ToolDefinition(
  name: 'buildkit',
  description: 'Pipeline-based build orchestration tool',
  version: BuildkitVersionInfo.version,
  versionString: 'BuildKit ${BuildkitVersionInfo.versionLong}',
  mode: ToolMode.multiCommand,
  wiringFile: ToolDefinition.kAutoWiringFile,
  helpTopics: [...defaultHelpTopics, ...gitstatusMessages.helpTopics],
  features: buildKitFeatures,
  globalOptions: buildKitGlobalOptions,
  commands: buildKitBaseCommands,
  helpFooter: buildKitHelpFooter('buildkit'),
);
