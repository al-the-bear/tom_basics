#!/usr/bin/env dart

/// wssetup: set up the directory tree after a checkout, from repos.yaml.
///
/// Run with `--help` for usage; `buildkit :wssetup` runs the same.
library;

import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit/tom_build_kit.dart';
import 'package:tom_build_kit_base/commands.dart';

Future<void> main(List<String> args) async {
  // wssetupTool states buildkit's version, read from the installed hooks.
  installBuildkitHooks();
  await ToolRunner(
    tool: wssetupTool,
    executors: {'default': WssetupExecutor()},
    recorder: RunRecorder(
      tool: 'wssetup',
      toolVersion: BuildkitVersionInfo.versionShort,
    ),
  ).runToCompletion(args);
}
