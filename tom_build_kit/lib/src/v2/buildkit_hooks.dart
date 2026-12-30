/// buildkit's part of tom_build_kit_base's generic commands
/// ([BuildKitHooks]): its tool definition and version, the D4rt engine and
/// the analyzer checks of tom_aibuild_base, and the fleet helpers of its
/// skill code.
library;

import 'package:tom_aibuild_base/d4rt.dart' show ScriptEngine, ScriptException;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show checkApiSummary, exportedSymbolsOf, questKeys;
import 'package:tom_build_kit_base/commands.dart';

import '../version.versioner.dart';
import 'buildkit_tool.dart';
import 'skill/misc/skill_release.dart' show skillReleaseLeaks;
import 'skill/skill_fleet.dart'
    show FleetSetupMissing, fleetLoad, fleetPrivateRe;
import 'step_handlers.dart';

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
final buildkitHooks = BuildKitHooks(
  tool: buildkitTool,
  version: buildkitVersion,
  runScript: _runScript,
  pipelineStepHandlers: buildkitPipelineStepHandlers,
  checkApiSummary: _checkApiSummary,
  exportedSymbols: (dir, name) => exportedSymbolsOf(dir, name),
  questKeys: questKeys,
  releaseLeaks: skillReleaseLeaks,
  privatePattern: _privatePattern,
);

/// Installs [buildkitHooks] (`bin/buildkit.dart`, `bin/wssetup.dart`,
/// [createBuildkitExecutors] and the tests that run executors directly).
void installBuildkitHooks() => BuildKitHooks.install(buildkitHooks);

Future<void> _runScript(String source, String path, {String? initSource}) async {
  try {
    await ScriptEngine.instance.runScript(source, path, initSource: initSource);
  } on ScriptException catch (e) {
    throw ScriptRunException('$e');
  }
}

ApiSummaryOutcome _checkApiSummary(String packageDir, String packageName) {
  final report = checkApiSummary(packageDir, packageName);
  return ApiSummaryOutcome(
    summaryFileCount: report.summaryFiles.length,
    apiSymbols: report.apiSymbols,
    claims: report.claims,
    missing: [for (final f in report.missing) '$f'],
    stale: [for (final f in report.stale) '$f'],
  );
}

String _privatePattern(String root) {
  try {
    return fleetPrivateRe(fleetLoad(root));
  } on FleetSetupMissing {
    return defaultPrivatePattern;
  }
}
