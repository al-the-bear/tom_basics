/// The executors of the buildkit tool: tom_build_kit_base's generic ones.
library;

import 'package:tom_build_base/tom_build_base.dart';
import 'package:tom_build_kit_base/commands.dart';

import 'buildkit_hooks.dart';

/// Every executor of buildkit, by command name; installs buildkit's
/// [BuildKitHooks] first (the generic executors read them).
Map<String, CommandExecutor> createBuildkitExecutors() {
  installBuildkitHooks();
  return createBuildKitBaseExecutors();
}
