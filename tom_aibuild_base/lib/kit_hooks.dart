/// The [BuildKitHooks] an application of buildkit's commands fills from the
/// workspace tooling: buildkit (tom_build_kit) and agentkit (tom_agent_kit)
/// each pass only their tool definition and version.
///
/// Kept apart from `tom_aibuild_base.dart`, as `d4rt.dart` is: it loads the
/// interpreter.
library;

import 'package:tom_build_base/tom_build_base_v2.dart'
    show PipelineStepHandler, ToolDefinition;
import 'package:tom_build_kit_base/commands.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart' show WorkspaceModel;

import 'd4rt.dart' show ScriptEngine, ScriptException, d4rtStepHandler;
import 'tom_aibuild_base.dart'
    show checkApiSummary, exportedSymbolsOf, questKeys;

/// The pipeline step handlers of an application: `d4rt <script> [args...]`
/// runs a D4rt step script in this process, on its one warm interpreter
/// (created on first use, kept for the whole process).
final Map<String, PipelineStepHandler> kitPipelineStepHandlers = {
  'd4rt': d4rtStepHandler(
    (dir) => WorkspaceModel.discover(dir, projectRoot: dir),
  ),
};

/// The hooks of the application [tool] at [version]: the D4rt engine, the
/// `d4rt` pipeline step, the API-summary check, the exported-symbol reader,
/// the quests' issue keys, and the release's gitleaks check and private-name
/// pattern (tom_build_kit_base).
BuildKitHooks kitHooks({
  required ToolDefinition tool,
  required ToolVersion version,
}) => BuildKitHooks(
  tool: tool,
  version: version,
  runScript: _runScript,
  pipelineStepHandlers: kitPipelineStepHandlers,
  checkApiSummary: _checkApiSummary,
  exportedSymbols: (dir, name) => exportedSymbolsOf(dir, name),
  questKeys: questKeys,
  releaseLeaks: skillReleaseLeaks,
  privatePattern: releasePrivatePattern,
);

Future<void> _runScript(
  String source,
  String path, {
  String? initSource,
}) async {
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
