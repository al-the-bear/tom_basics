/// The agentkit tool: buildkit's generic commands (tom_build_kit_base) and
/// the commands that moved out of buildkit because they need the workspace,
/// fleet or project object models (decision BP-5).
library;

import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/commands.dart';

import 'agentkit_commands.dart';
import 'skill/skill_messages.dart' show skillAllMessages, skillJsonTopic;
import 'version.versioner.dart';
import 'ws/ws_messages.dart' show wsAllMessages;
import 'ws/ws_topics.dart';

/// agentkit's tool definition.
final agentkitTool = ToolDefinition(
  name: 'agentkit',
  description:
      'The Tom AI command line: buildkit\'s commands, the workspace checks, '
      'the model, the fleet skills and the _ai merge drivers',
  version: AgentkitVersionInfo.version,
  versionString: 'AgentKit ${AgentkitVersionInfo.versionLong}',
  mode: ToolMode.multiCommand,
  // agentkit has every buildkit command and reads buildkit's configuration:
  // buildkit_master.yaml (pipelines, defines, macros), its buildkit:
  // section and the projects' buildkit.yaml; `buildkit :<command>` pipeline
  // steps run in this process.
  configName: 'buildkit',
  pipelineName: 'buildkit',
  wiringFile: ToolDefinition.kAutoWiringFile,
  helpTopics: [
    ...defaultHelpTopics,
    ...gitstatusMessages.helpTopics,
    wsTopic,
    wsOptionsTopic({
      ':ws-push': {for (final o in wspushOptions) o.name},
      ':ws-update': {for (final o in wsupdateOptions) o.name},
      ':ws-repo-cleanup': {for (final o in wsrepocleanupOptions) o.name},
    }),
    ...wsAllMessages.helpTopics,
    ...skillAllMessages.helpTopics,
    skillJsonTopic,
    ...binAllMessages.helpTopics,
  ],
  features: buildKitFeatures,
  globalOptions: buildKitGlobalOptions,
  commands: [...buildKitBaseCommands, ...agentkitCommands],
  helpFooter: buildKitHelpFooter('agentkit'),
);
