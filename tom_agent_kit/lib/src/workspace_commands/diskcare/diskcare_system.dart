/// What `:diskcare` asks of the machine: the files processes hold open, the
/// running commands, sizes, the free space, external commands and deletion.
/// One interface, so the rules run on fixtures in tests and on the machine
/// in a run.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// The result of an external command.
class DiskcareRun {
  const DiskcareRun(this.exitCode, this.stdout, this.stderr);

  final int exitCode;
  final String stdout;
  final String stderr;

  bool get ok => exitCode == 0;
}

/// The paths processes hold: open files and working directories, from one
/// snapshot.
class OpenPaths {
  OpenPaths(Iterable<String> paths)
    : _paths = {for (final x in paths) p.normalize(x)};

  final Set<String> _paths;

  /// Whether a process holds [path] or anything below it.
  bool holds(String path) {
    final root = p.normalize(path);
    for (final x in _paths) {
      if (x == root || p.isWithin(root, x)) return true;
    }
    return false;
  }
}

/// The machine, as `:diskcare` sees it.
abstract class DiskcareSystem {
  /// The time the run measures against.
  DateTime now();

  /// One snapshot of what processes hold open (files and working folders).
  Future<OpenPaths> openPaths();

  /// The command lines of the running processes.
  Future<List<String>> processes();

  /// Free bytes on the volume holding [path]; null when unknown.
  Future<int?> freeBytes(String path);

  /// The disk usage of each of [paths] in bytes (0 for a path that is gone).
  Future<Map<String, int>> sizes(List<String> paths);

  /// Runs [executable] with [arguments].
  Future<DiskcareRun> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  });

  /// Removes [path] (a file or a folder with everything below it).
  void delete(String path);
}

/// The machine itself: `lsof`, `ps`, `df`, `du`, and the commands found on
/// [environment]'s PATH.
class LocalDiskcareSystem implements DiskcareSystem {
  LocalDiskcareSystem({Map<String, String>? environment})
    : environment = environment ?? Platform.environment;

  final Map<String, String> environment;

  @override
  DateTime now() => DateTime.now();

  @override
  Future<OpenPaths> openPaths() async {
    // -F n: one `n<path>` line per open file, the working folder included.
    final r = await run('lsof', ['-n', '-P', '-Fn']);
    final paths = <String>[];
    for (final line in r.stdout.split('\n')) {
      if (line.length > 1 && line.startsWith('n/')) {
        paths.add(line.substring(1));
      }
    }
    return OpenPaths(paths);
  }

  @override
  Future<List<String>> processes() async {
    final r = await run('ps', ['-axo', 'command=']);
    return [
      for (final l in r.stdout.split('\n'))
        if (l.trim().isNotEmpty) l.trim(),
    ];
  }

  @override
  Future<int?> freeBytes(String path) async {
    final r = await run('df', ['-k', path]);
    if (!r.ok) return null;
    final lines = r.stdout.trim().split('\n');
    if (lines.length < 2) return null;
    final cols = lines.last.trim().split(RegExp(r'\s+'));
    if (cols.length < 4) return null;
    final kb = int.tryParse(cols[3]);
    return kb == null ? null : kb * 1024;
  }

  @override
  Future<Map<String, int>> sizes(List<String> paths) async {
    final result = <String, int>{for (final x in paths) x: 0};
    final present = [
      for (final x in paths)
        if (FileSystemEntity.typeSync(x, followLinks: false) !=
            FileSystemEntityType.notFound)
          x,
    ];
    for (var i = 0; i < present.length; i += 200) {
      final batch = present.sublist(i, (i + 200).clamp(0, present.length));
      final r = await run('du', ['-sk', ...batch]);
      for (final line in r.stdout.split('\n')) {
        final tab = line.indexOf('\t');
        if (tab < 0) continue;
        final kb = int.tryParse(line.substring(0, tab).trim());
        if (kb != null) result[line.substring(tab + 1)] = kb * 1024;
      }
    }
    return result;
  }

  @override
  Future<DiskcareRun> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
  }) async {
    try {
      final r = await Process.run(
        _resolve(executable),
        arguments,
        workingDirectory: workingDirectory,
        environment: environment,
        includeParentEnvironment: false,
      );
      return DiskcareRun(r.exitCode, '${r.stdout}', '${r.stderr}');
    } on ProcessException catch (e) {
      return DiskcareRun(127, '', e.message);
    }
  }

  /// [executable] as found on [environment]'s PATH (the process's own PATH
  /// is not the one a test or a caller gave), else as it is.
  String _resolve(String executable) {
    if (executable.contains(Platform.pathSeparator)) return executable;
    final sep = Platform.isWindows ? ';' : ':';
    for (final dir in (environment['PATH'] ?? '').split(sep)) {
      if (dir.isEmpty) continue;
      final candidate = p.join(dir, executable);
      if (File(candidate).existsSync()) return candidate;
    }
    return executable;
  }

  @override
  void delete(String path) {
    final type = FileSystemEntity.typeSync(path, followLinks: false);
    if (type == FileSystemEntityType.directory) {
      Directory(path).deleteSync(recursive: true);
    } else if (type != FileSystemEntityType.notFound) {
      File(path).deleteSync();
    }
  }
}
