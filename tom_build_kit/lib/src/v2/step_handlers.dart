/// The pipeline step handlers of buildkit, shared by its runner
/// (`buildkit <pipeline>`) and `:pipeline`.
library;

import 'package:tom_aibuild_base/d4rt.dart' show d4rtStepHandler;
import 'package:tom_build_kit_base/tom_build_kit_base.dart' show WorkspaceModel;
import 'package:tom_build_base/tom_build_base_v2.dart' show PipelineStepHandler;

/// `d4rt <script> [args...]` runs a D4rt step script in this process, on its
/// one warm interpreter (created on first use, kept for the whole process).
final buildkitPipelineStepHandlers = <String, PipelineStepHandler>{
  'd4rt': d4rtStepHandler(
    (dir) => WorkspaceModel.discover(dir, projectRoot: dir),
  ),
};
