/// How the tests start a Dart script: the one place, so that no test runs
/// `dart run <file>`.
///
/// `dart run` reads an argument holding `@` as `package@version`: in a
/// worktree whose folder holds `@` (`tom_basics@api_migration`, a release
/// worktree `<clone>@release-1.2.0`) `dart run <path>/bin/buildkit.dart`
/// fails with "Not a valid package name". `dart <file>` takes the path as it
/// is. The rule is the tool's own ([dartScriptCommand]); `script_paths_test`
/// fails when a test or tool passes a file to `dart run` again.
library;

// The assembled buildkit's tests also check tom_build_kit_base's internal
// steps it runs (one repository, released together).
// ignore_for_file: implementation_imports
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_build_kit_base/src/v2/dart_script_command.dart';

/// This package's `bin/buildkit.dart`, absolute (tests run in the package
/// folder).
final String buildkitScript = p.join(
  Directory.current.path,
  'bin',
  'buildkit.dart',
);

/// The arguments after `dart` that run the Dart file [script] with [args]:
/// `[script, ...args]` — no `run` before the script.
List<String> dartScriptArgs(String script, [List<String> args = const []]) =>
    dartScriptCommand(script, args).sublist(1);
