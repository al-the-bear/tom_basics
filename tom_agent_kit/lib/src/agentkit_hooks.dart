/// agentkit's part of tom_build_kit_base's generic commands ([BuildKitHooks]),
/// filled from the workspace tooling (tom_aibuild_base's `kit_hooks.dart`).
library;

import 'package:tom_aibuild_base/kit_hooks.dart' show kitHooks;
import 'package:tom_build_kit_base/commands.dart';

import 'agentkit_tool.dart';
import 'version.versioner.dart';

/// agentkit's version, as its `version.versioner.dart` states it.
final agentkitVersion = ToolVersion(
  version: AgentkitVersionInfo.version,
  versionShort: AgentkitVersionInfo.versionShort,
  versionLong: AgentkitVersionInfo.versionLong,
  buildNumber: AgentkitVersionInfo.buildNumber,
  gitCommit: AgentkitVersionInfo.gitCommit,
  buildTime: AgentkitVersionInfo.buildTime,
  dartSdkVersion: AgentkitVersionInfo.dartSdkVersion,
);

/// agentkit's hooks.
final agentkitHooks = kitHooks(tool: agentkitTool, version: agentkitVersion);

/// Installs [agentkitHooks] (`bin/agentkit.dart`, [createAgentkitExecutors]
/// and the tests that run executors directly).
void installAgentkitHooks() => BuildKitHooks.install(agentkitHooks);
