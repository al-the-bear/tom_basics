/// Running an external tool from a rule: its output, and paths reported by
/// it made relative to the Tom root.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// What a tool answered; [missing] when it could not be started.
typedef ToolRun = ({int exitCode, String stdout, String stderr, bool missing});

/// Runs [executable] with [arguments] in [workingDirectory].
Future<ToolRun> runTool(
  String executable,
  List<String> arguments, {
  required String workingDirectory,
}) async {
  try {
    final r = await Process.run(
      executable,
      arguments,
      workingDirectory: workingDirectory,
      runInShell: Platform.isWindows,
    );
    return (
      exitCode: r.exitCode,
      stdout: '${r.stdout}',
      stderr: '${r.stderr}',
      missing: false,
    );
  } on ProcessException catch (e) {
    return (exitCode: -1, stdout: '', stderr: e.message, missing: true);
  }
}

/// [path] as a tool printed it — absolute, or relative to [base] — relative
/// to [tomRoot] with `/`.
String rootRelative(String tomRoot, String base, String path) {
  final abs = p.normalize(p.isAbsolute(path) ? path : p.join(base, path));
  return p.split(p.relative(abs, from: tomRoot)).join('/');
}

/// The last [lines] lines of [text], trimmed: a failing tool's output in a
/// finding.
String tail(String text, [int lines = 8]) {
  final all = text.trim().split('\n');
  return all.sublist(all.length > lines ? all.length - lines : 0).join('\n');
}

/// Whether the Dart package in [projectDir] has resolved its dependencies
/// (`dart pub get` wrote `.dart_tool/package_config.json`).
bool dartPackageResolved(String projectDir) =>
    File(p.join(projectDir, '.dart_tool', 'package_config.json')).existsSync();

/// The natures of a Dart package (the language natures of tom_build_base).
const dartNatures = {'dart', 'dart_package', 'dart_console', 'flutter'};
