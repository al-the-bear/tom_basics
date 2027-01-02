/// What the AI skills' library takes from `core_lib.sh` beyond the log:
/// the Python interpreter (`tom_py`), the short host name of a snapshot
/// commit (`hostname -s`), the platform's path form (`_tom_native_path`)
/// and a program looked up on `PATH` (`command -v`).
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// How the skills run Python: `tom_py`'s probe, resolved once per instance.
class AiPython {
  AiPython({this.environment, List<String>? candidates})
    : candidates = candidates ?? const ['python3', 'python'];

  /// The environment Python runs with.
  final Map<String, String>? environment;

  /// The interpreters tried, in order.
  final List<String> candidates;

  String? _resolved;
  bool _probed = false;

  /// The first candidate that actually runs (a Windows Store stub under
  /// `WindowsApps` is skipped without being run); null when none does.
  String? get interpreter {
    if (_probed) return _resolved;
    _probed = true;
    for (final cand in candidates) {
      final path = aiWhich(cand, environment);
      if (path == null) continue;
      if (path.contains('/WindowsApps/') || path.contains(r'\WindowsApps\')) {
        continue;
      }
      try {
        final r = Process.runSync(cand, [
          '-c',
          'import sys; sys.exit(0)',
        ], environment: environment);
        if (r.exitCode == 0) return _resolved = cand;
      } on ProcessException {
        continue;
      }
    }
    return null;
  }

  /// `tom_py <args>`: the interpreter's result, carriage returns dropped
  /// from both streams; exit 127 when there is no interpreter.
  Future<ProcessResult> run(
    List<String> args, {
    String? workingDirectory,
  }) async {
    final py = interpreter;
    if (py == null) {
      return ProcessResult(
        0,
        127,
        '',
        '[err]  no working Python interpreter found (tried python3, python)\n',
      );
    }
    final r = await Process.run(
      py,
      args,
      workingDirectory: workingDirectory,
      environment: environment,
      stdoutEncoding: const Utf8Codec(allowMalformed: true),
      stderrEncoding: const Utf8Codec(allowMalformed: true),
    );
    return ProcessResult(
      r.pid,
      r.exitCode,
      '${r.stdout}'.replaceAll('\r', ''),
      '${r.stderr}'.replaceAll('\r', ''),
    );
  }

  /// `tom_py -c 'import <modules>' >/dev/null 2>&1`.
  Future<bool> imports(String modules) async =>
      (await run(['-c', 'import $modules'])).exitCode == 0;
}

/// `command -v <program>`: its path on the environment's `PATH`, or null.
String? aiWhich(String program, [Map<String, String>? environment]) {
  final env = environment ?? Platform.environment;
  final path = env['PATH'] ?? env['Path'] ?? '';
  final sep = Platform.isWindows ? ';' : ':';
  final exts = Platform.isWindows ? const ['.exe', '.cmd', '.bat', ''] : [''];
  for (final dir in path.split(sep)) {
    if (dir.isEmpty) continue;
    for (final ext in exts) {
      final f = File(p.join(dir, '$program$ext'));
      if (f.existsSync()) return f.path;
    }
  }
  return null;
}

/// `_tom_native_path`: a path as the platform's programs take it (`C:/...`
/// on Windows, unchanged elsewhere).
String aiNativePath(String path) =>
    Platform.isWindows ? path.replaceAll(r'\', '/') : path;

/// `hostname -s 2>/dev/null || hostname`.
String aiShortHostname() {
  for (final args in const [
    ['-s'],
    <String>[],
  ]) {
    try {
      final r = Process.runSync('hostname', args);
      final name = '${r.stdout}'.trim();
      if (r.exitCode == 0 && name.isNotEmpty) return name;
    } on ProcessException {
      break;
    }
  }
  return Platform.localHostname.split('.').first;
}

/// Whether anything exists at [path] (`[[ -e ]]`, links followed).
bool aiExists(String path) =>
    FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;

/// `[[ -n "$(ls -A <path>)" ]]`: a file, or a folder holding anything.
bool aiHasContent(String path) {
  final type = FileSystemEntity.typeSync(path);
  if (type == FileSystemEntityType.notFound) return false;
  if (type != FileSystemEntityType.directory) return true;
  try {
    return Directory(path).listSync().isNotEmpty;
  } on FileSystemException {
    return false;
  }
}
