/// The runner of the `agentkit` binary: its commands, the wired generators,
/// and the run recorder that writes every command's and pipeline's record
/// (tom_build_base's one result format, `testlog/results/`).
library;

import 'package:tom_aibuild_base/d4rt.dart' show ScriptEngine, ScriptHost;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/commands.dart' show wrapWiredGenerator;

import 'version.versioner.dart';
import 'agentkit_executors.dart';
import 'agentkit_hooks.dart';
import 'agentkit_tool.dart';

import 'package:tom_aibuild_base/kit_hooks.dart' show kitPipelineStepHandlers;

/// The recorder of agentkit's runs.
RunRecorder agentkitRecorder() => RunRecorder(
  tool: 'agentkit',
  toolVersion: AgentkitVersionInfo.versionShort,
);

/// The runner `bin/agentkit.dart` runs: every command, the wired generators
/// skipping a project whose inputs did not change, the pipeline step
/// handlers, and every run recorded. [output] and [executors] replace the
/// defaults (tests). agentkit is the D4rt engine's host: a script's
/// `// requires: agentkit >= x.y` is checked against its version.
ToolRunner createAgentkitRunner({
  StringSink? output,
  Map<String, CommandExecutor>? executors,
  RunRecorder? recorder,
}) {
  ScriptEngine.host = const ScriptHost('agentkit', AgentkitVersionInfo.version);
  installAgentkitHooks();
  return _runner(output, executors, recorder);
}

ToolRunner _runner(
  StringSink? output,
  Map<String, CommandExecutor>? executors,
  RunRecorder? recorder,
) => ToolRunner(
  tool: agentkitTool,
  executors: executors ?? createAgentkitExecutors(),
  // The wired generators skip a project whose inputs did not change.
  wiredExecutorWrapper: wrapWiredGenerator,
  verbose: true,
  output: output,
  recorder: recorder ?? agentkitRecorder(),
  pipelineStepHandlers: kitPipelineStepHandlers,
);
