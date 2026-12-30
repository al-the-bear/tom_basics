/// Native v2 executor for the `:mdformat` command: the workspace's Markdown
/// in one layout ([formatMarkdown]), the files under the paths it is given
/// ([formatMarkdownFiles]).
library;

import 'dart:io';

import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../mdformat/md_format_files.dart';

/// The name of the command.
const String mdformatCommandName = 'mdformat';

/// Exit code of `--check` when a file is not formatted.
const int mdformatExitUnformatted = 1;

/// Formats the Markdown under the given paths (default: the current
/// folder); with `--check` lists the files that are not formatted and exits
/// [mdformatExitUnformatted], writing nothing. A line only a person can fix
/// (a `+ ` line under prose) is listed with its file and line and fails the
/// run with the same exit code, in either mode.
class MdformatExecutor extends CommandExecutor {
  MdformatExecutor({this.out});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':mdformat takes paths, not the project traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    // Straight to stdout: print() runs through the console-markdown zone.
    final sink = out ?? stdout;
    final options = args.optionsFor(mdformatCommandName);
    final check = options['check'] == true || args.dryRun;
    final exclude = switch (options['exclude']) {
      final List<dynamic> l => [for (final e in l) '$e'],
      final String s => [s],
      _ => const <String>[],
    };
    final paths =
        args.commandArgs[mdformatCommandName]?.positionalArgs ??
        args.positionalArgs;
    final watch = Stopwatch()..start();
    final MdformatReport report;
    try {
      report = formatMarkdownFiles(
        paths,
        workingDirectory: Directory.current.path,
        check: check,
        exclude: exclude,
      );
    } on FileSystemException catch (e) {
      return ToolResult.failure('${e.message}: ${e.path}', exitCode: 2);
    }
    for (final f in report.skipped) {
      sink.writeln('  skipped ${f.path} (${f.skipped})');
    }
    for (final f in report.changed) {
      sink.writeln('  ${check ? 'not formatted' : 'formatted'} ${f.path}');
    }
    for (final (file, finding) in report.findings) {
      sink.writeln('  ${file.path}:${finding.line}: ${finding.message}');
    }
    final changed = report.changed.length;
    sink.writeln(
      'mdformat: ${report.checked} file(s), $changed '
      '${check ? 'not formatted' : 'formatted'} '
      '(${watch.elapsedMilliseconds} ms)',
    );
    final findings = report.findings.length;
    if (findings > 0) {
      sink.writeln(
        'mdformat: $findings line(s) to fix by hand (left as they are)',
      );
    }
    if (findings > 0 && !args.dryRun) {
      return ToolResult.failure(
        '$findings line(s) to fix by hand',
        exitCode: mdformatExitUnformatted,
      );
    }
    if (check && changed > 0 && !args.dryRun) {
      return ToolResult.failure(
        '$changed file(s) not formatted (run buildkit :mdformat)',
        exitCode: mdformatExitUnformatted,
      );
    }
    return const ToolResult.success();
  }
}
