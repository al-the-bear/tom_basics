/// buildkit's part of tom_build_kit_base's generic commands
/// ([BuildKitHooks]), filled from the workspace tooling (tom_aibuild_base's
/// `kit_hooks.dart`): its tool definition and version.
library;

import 'package:tom_aibuild_base/kit_hooks.dart' show kitHooks;
import 'package:tom_build_kit_base/commands.dart';

import '../version.versioner.dart';
import 'buildkit_tool.dart';

/// buildkit's version, as its `version.versioner.dart` states it.
final buildkitVersion = ToolVersion(
  version: BuildkitVersionInfo.version,
  versionShort: BuildkitVersionInfo.versionShort,
  versionLong: BuildkitVersionInfo.versionLong,
  buildNumber: BuildkitVersionInfo.buildNumber,
  gitCommit: BuildkitVersionInfo.gitCommit,
  buildTime: BuildkitVersionInfo.buildTime,
  dartSdkVersion: BuildkitVersionInfo.dartSdkVersion,
);

/// buildkit's hooks.
final buildkitHooks = kitHooks(tool: buildkitTool, version: buildkitVersion);

/// Installs [buildkitHooks] (`bin/buildkit.dart`, `bin/wssetup.dart`,
/// [createBuildkitExecutors] and the tests that run executors directly).
void installBuildkitHooks() => BuildKitHooks.install(buildkitHooks);
