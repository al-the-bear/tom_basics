/// The runner of the `buildkit` binary: its commands, the wired generators,
/// and the run recorder that writes every command's and pipeline's record
/// (tom_build_base's one result format, `testlog/results/`).
library;

import 'package:tom_aibuild_base/d4rt.dart'
    show ScriptEngine, ScriptHost, d4rtStepHandler;
import 'package:tom_aibuild_base/tom_aibuild_base.dart' show WorkspaceModel;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../version.versioner.dart';
import 'buildkit_executors.dart';
import 'buildkit_tool.dart';
import 'incremental/generator_steps.dart';

/// The recorder of buildkit's runs.
RunRecorder buildkitRecorder() => RunRecorder(
  tool: 'buildkit',
  toolVersion: BuildkitVersionInfo.versionShort,
);

/// The pipeline step handlers of buildkit: `d4rt <script> [args...]` runs a
/// D4rt step script in this process, on its warm interpreter.
final buildkitPipelineStepHandlers = <String, PipelineStepHandler>{
  'd4rt': d4rtStepHandler(
    (dir) => WorkspaceModel.discover(dir, projectRoot: dir),
  ),
};

/// The runner `bin/buildkit.dart` runs: every command, the wired generators
/// skipping a project whose inputs did not change, the pipeline step
/// handlers, and every run recorded. [output] and [executors] replace the
/// defaults (tests). buildkit is the D4rt engine's host: a script's
/// `// requires: buildkit >= x.y` is checked against its version.
ToolRunner createBuildkitRunner({
  StringSink? output,
  Map<String, CommandExecutor>? executors,
  RunRecorder? recorder,
}) {
  ScriptEngine.host = const ScriptHost('buildkit', BuildkitVersionInfo.version);
  return _runner(output, executors, recorder);
}

ToolRunner _runner(
  StringSink? output,
  Map<String, CommandExecutor>? executors,
  RunRecorder? recorder,
) => ToolRunner(
  tool: buildkitTool,
  executors: executors ?? createBuildkitExecutors(),
  // The wired generators skip a project whose inputs did not change.
  wiredExecutorWrapper: wrapWiredGenerator,
  verbose: true,
  output: output,
  recorder: recorder ?? buildkitRecorder(),
  pipelineStepHandlers: buildkitPipelineStepHandlers,
);
