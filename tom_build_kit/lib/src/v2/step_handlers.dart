/// The pipeline step handlers of buildkit, shared by its runner
/// (`buildkit <pipeline>`) and `:pipeline`: tom_aibuild_base's
/// [kitPipelineStepHandlers] (`d4rt <script> [args...]`).
library;

import 'package:tom_aibuild_base/kit_hooks.dart' show kitPipelineStepHandlers;
import 'package:tom_build_base/tom_build_base_v2.dart' show PipelineStepHandler;

/// buildkit's pipeline step handlers.
final Map<String, PipelineStepHandler> buildkitPipelineStepHandlers =
    kitPipelineStepHandlers;
