/// Native v2 executors for `:md-links` (the links of Markdown files listed,
/// the ones that open nothing marked, with the verdicts `links.dead` and
/// `links.anchor` report) and `:md-relink` (links rewritten by mappings, so a
/// moved or copied document links again), on tom_aibuild_base's
/// `markdown_links.dart`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:tom_aibuild_base/tom_aibuild_base.dart'
    show MdRelinkMapping, markdownFiles, readMdLinks, relinkMarkdown;
import 'package:tom_build_base/tom_build_base_v2.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart' show findModelRoot;

/// The name of the listing command.
const String mdLinksCommandName = 'md-links';

/// The name of the relinking command.
const String mdRelinkCommandName = 'md-relink';

List<String> _paths(CliArgs args, String command) =>
    args.commandArgs[command]?.positionalArgs ?? args.positionalArgs;

/// Lists the inline links to local files of the Markdown files and folders
/// given; with `--dead` only those that open nothing (exit 1 when there
/// are); with `--json` as JSON.
class MdLinksExecutor extends CommandExecutor {
  MdLinksExecutor({this.out});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':md-links takes paths, not the project traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(mdLinksCommandName);
    final deadOnly = options['dead'] == true;
    final json = options['json'] == true;
    final paths = _paths(args, mdLinksCommandName);
    if (paths.isEmpty) {
      return const ToolResult.failure(
        'name the Markdown files or folders to list',
        exitCode: 2,
      );
    }
    for (final path in paths) {
      if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
        return ToolResult.failure('no such file or folder: $path', exitCode: 2);
      }
    }
    final tomRoot = findModelRoot(Directory.current.path).path;
    final cache = <String, Set<String>?>{};
    final links = [
      for (final f in markdownFiles(paths))
        ...readMdLinks(f, anchorCache: cache, tomRoot: tomRoot),
    ];
    final dead = links.where((l) => l.isDead).toList();
    final shown = deadOnly ? dead : links;
    if (json) {
      sink.writeln(
        const JsonEncoder.withIndent('  ').convert({
          'links': [for (final l in shown) l.toJson()],
        }),
      );
    } else {
      for (final l in shown) {
        final a = l.anchor == null ? '' : '#${l.anchor}';
        final tag = l.isDead
            ? 'DEAD'
            : l.dead == null
            ? 'OK  '
            : 'SKIP';
        sink.writeln(
          '$tag  ${l.file}:${l.line}  ${l.target}$a'
          '${l.dead == null ? '' : '  (${l.dead})'}',
        );
      }
      sink.writeln('md-links: ${links.length} link(s), ${dead.length} dead');
    }
    if (deadOnly && dead.isNotEmpty) {
      return ToolResult.failure(
        '${dead.length} link(s) open nothing',
        exitCode: 1,
      );
    }
    return const ToolResult.success();
  }
}

/// Rewrites the links of the Markdown files and folders given by the
/// `--map` mappings; with `--dry-run` reports what would change.
class MdRelinkExecutor extends CommandExecutor {
  MdRelinkExecutor({this.out});

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':md-relink takes paths, not the project traversal',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(mdRelinkCommandName);
    final dryRun = options['dry-run'] == true || args.dryRun;
    final specs = switch (options['map']) {
      final List<dynamic> l => [for (final e in l) '$e'],
      final String s => [s],
      _ => const <String>[],
    };
    final paths = _paths(args, mdRelinkCommandName);
    if (specs.isEmpty || paths.isEmpty) {
      return const ToolResult.failure(
        'give at least one --map <mapping> and the Markdown files or folders '
        'to relink',
        exitCode: 2,
      );
    }
    final List<MdRelinkMapping> mappings;
    try {
      mappings = [for (final m in specs) MdRelinkMapping.parse(m)];
    } on FormatException catch (e) {
      return ToolResult.failure(e.message, exitCode: 2);
    }
    for (final path in paths) {
      if (FileSystemEntity.typeSync(path) == FileSystemEntityType.notFound) {
        return ToolResult.failure('no such file or folder: $path', exitCode: 2);
      }
    }
    var total = 0, files = 0;
    for (final f in markdownFiles(paths)) {
      final (next, n) = relinkMarkdown(f, f.readAsStringSync(), mappings);
      if (n == 0) continue;
      total += n;
      files++;
      sink.writeln('${dryRun ? 'would move' : 'moved'}  $n link(s)  ${f.path}');
      if (!dryRun) f.writeAsStringSync(next);
    }
    sink.writeln(
      'md-relink: $total link(s) in $files file(s)'
      '${dryRun ? ', dry run, nothing written' : ''}',
    );
    return const ToolResult.success();
  }
}
