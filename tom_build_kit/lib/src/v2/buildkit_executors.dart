/// The executors of the buildkit tool: tom_build_kit_base's generic ones
/// and those of the commands that stay with buildkit (check, model, the
/// Markdown links, diskcare, the ws commands, the fleet skills, the merge
/// drivers).
library;

import 'package:tom_build_base/tom_build_base.dart';
import 'package:tom_build_kit_base/commands.dart';

import 'binaries/binaries_executors.dart';
import 'buildkit_hooks.dart';
import 'executors/check_executor.dart';
import 'executors/md_links_executor.dart';
import 'executors/model_executor.dart';
import 'merge_drivers/merge_drivers_commands.dart' show mergeDriverExecutors;
import 'skill/ai/ai_commands.dart' show aiSkillExecutors;
import 'skill/code/code_commands.dart' show codeSkillExecutors;
import 'skill/dirty/dirty_commands.dart' show dirtySkillExecutors;
import 'skill/fleet_run/fleet_run_commands.dart' show fleetRunSkillExecutors;
import 'skill/fleet_status/fleet_status_commands.dart'
    show fleetStatusSkillExecutors;
import 'skill/misc/misc_commands.dart' show miscSkillExecutors;
import 'skill/skill_dirty_scan.dart';
import 'skill/skill_fleet_executors.dart';
import 'skill/skill_reconcile_code.dart';
import 'skill/skill_status.dart';
import 'skill/stash/stash_commands.dart' show stashSkillExecutors;
import 'ws/ws_install_command.dart' show WsInstallExecutor;
import 'ws/ws_push.dart';
import 'ws/ws_repo_cleanup.dart';
import 'workspace_commands/diskcare/diskcare.dart';
import 'ws/ws_update.dart';

/// Every executor of buildkit, by command name; installs buildkit's
/// [BuildKitHooks] first (the generic executors read them).
Map<String, CommandExecutor> createBuildkitExecutors() {
  installBuildkitHooks();
  return {
    ...createBuildKitBaseExecutors(),
    checkCommandName: CheckExecutor(),
    modelCommandName: ModelExecutor(),
    mdLinksCommandName: MdLinksExecutor(),
    mdRelinkCommandName: MdRelinkExecutor(),
    diskcareCommandName: DiskcareExecutor(),
    'ws-push': WsPushExecutor(),
    'ws-update': WsUpdateExecutor(),
    'ws-repo-cleanup': WsRepoCleanupExecutor(),
    'ws-install': WsInstallExecutor(),
    'skill-reconcile-code': SkillReconcileExecutor(),
    'skill-status': SkillStatusExecutor(),
    'skill-dirty-scan': SkillDirtyScanExecutor(),
    'skill-build-binaries': SkillBuildBinariesExecutor(all: false),
    'skill-build-all-binaries': SkillBuildBinariesExecutor(all: true),
    'skill-build-core-binaries': SkillBuildBinariesExecutor(
      all: false,
      core: true,
    ),
    'skill-push-binaries': SkillPushBinariesExecutor(),
    'skill-repos': SkillReposExecutor(),
    'skill-workspaces': SkillWorkspacesExecutor(),
    'skill-setup-workspace': SkillSetupWorkspaceExecutor(),
    ...mergeDriverExecutors(),
    ...dirtySkillExecutors(),
    ...stashSkillExecutors(),
    ...fleetStatusSkillExecutors(),
    ...fleetRunSkillExecutors(),
    ...codeSkillExecutors(),
    ...aiSkillExecutors(),
    ...miscSkillExecutors(),
  };
}
