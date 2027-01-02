/// `buildkit :script <path> [args] [-- args]`: runs a script that is not
/// yet Dart through buildkit and counts the run in the run statistics
/// (build_tom tomchecks_p01_9; decision DP-part-buildkit-10).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show ScriptStat, ScriptStats, scriptIdOf, scriptInterpreter;
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../script_stats_recorder.dart' show scriptStatsFolderOf;

/// The command's name.
const String scriptCommandName = 'script';

/// Exit code when the script cannot be started (usage, missing file, no
/// interpreter).
const int scriptExitRefused = 2;

/// Runs one script with the interpreter its shebang or extension names
/// (`scriptInterpreter`), in the current folder, passing stdin, stdout,
/// stderr and the exit code through, and counts the run for the script -
/// its path relative to the workspace folder - with the code `wrapped`.
class ScriptExecutor extends CommandExecutor {
  ScriptExecutor({this.out, this.err, this.windows});

  /// Where the script's stdout goes (tests); default: inherited.
  final StringSink? out;

  /// Where the script's stderr and the command's messages go (tests);
  /// default: inherited / stderr.
  final StringSink? err;

  /// Whether the interpreter is looked up as on Windows (tests); default the
  /// host's.
  final bool? windows;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':script runs one script, not per project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final log = err ?? stderr;
    final positional =
        args.commandArgs[scriptCommandName]?.positionalArgs ??
        args.positionalArgs;
    if (positional.isEmpty) {
      return const ToolResult.failure(
        'usage: buildkit :script <path> [args] [-- args]',
        exitCode: scriptExitRefused,
      );
    }
    final cwd = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final path = p.normalize(p.absolute(cwd, positional.first));
    final file = File(path);
    if (!file.existsSync()) {
      return ToolResult.failure(
        'no script at $path',
        exitCode: scriptExitRefused,
      );
    }
    final interpreter = scriptInterpreter(
      path,
      head: _head(file),
      windows: windows ?? Platform.isWindows,
    );
    if (interpreter == null) {
      return ToolResult.failure(
        'no interpreter for $path: no shebang line, and its extension '
        "'${p.extension(path)}' names none (.py .sh .bash .dart .js .mjs "
        '.cjs .ts .rb .pl .ps1)',
        exitCode: scriptExitRefused,
      );
    }
    final scriptArgs = [...positional.skip(1), ...args.passthroughArgs];
    final command = [...interpreter, path, ...scriptArgs];
    if (args.dryRun) {
      (out ?? stdout).writeln('[DRY RUN] ${command.join(' ')}');
      return const ToolResult.success();
    }
    final started = DateTime.now();
    final watch = Stopwatch()..start();
    final Process process;
    try {
      process = await Process.start(
        command.first,
        command.skip(1).toList(),
        workingDirectory: cwd,
        runInShell: Platform.isWindows,
        mode: out == null && err == null
            ? ProcessStartMode.inheritStdio
            : ProcessStartMode.normal,
      );
    } on ProcessException catch (e) {
      return ToolResult.failure(
        'could not start ${command.first} for $path: ${e.message}',
        exitCode: scriptExitRefused,
      );
    }
    if (out != null || err != null) {
      await process.stdin.close();
      await Future.wait([
        process.stdout
            .transform(systemEncoding.decoder)
            .forEach((s) => (out ?? stdout).write(s)),
        process.stderr.transform(systemEncoding.decoder).forEach(log.write),
      ]);
    }
    final code = await process.exitCode;
    watch.stop();
    final folder = scriptStatsFolderOf(cwd);
    try {
      ScriptStats.record(
        folder,
        scriptIdOf(folder, path),
        watch.elapsed,
        at: started,
        code: ScriptStat.wrapped,
      );
    } on FileSystemException catch (e) {
      log.writeln('[script] the run statistics were not written: $e');
    }
    return code == 0
        ? const ToolResult.success()
        : ToolResult.failure(
            '${p.basename(path)} exited with code $code',
            exitCode: code,
          );
  }

  /// The first line of [file] (a shebang is at most a line), or null.
  static String? _head(File file) {
    try {
      final raf = file.openSync();
      try {
        final bytes = raf.readSync(256);
        return utf8.decode(bytes, allowMalformed: true);
      } finally {
        raf.closeSync();
      }
    } on FileSystemException {
      return null;
    }
  }
}
