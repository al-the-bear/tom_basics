/// Native v2 executor for the `:tool` command: runs a program a project
/// declares in its `buildkit.yaml` `tools:` section, compiled AOT on first
/// use into buildkit's cache (tom_aibuild_base `ToolCache`).
library;

import 'dart:io';

import 'package:glob/glob.dart';
import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

/// The name of the command.
const String toolCommandName = 'tool';

/// Exit code when the tool is unknown, ambiguous or does not compile.
const int toolExitRefused = 2;

/// Runs `buildkit :tool <name> [args] [-- args]`: finds the program among the
/// projects' `tools:` (the current project's first, then `-p`, then the
/// only project declaring it), compiles it when its cache entry is missing
/// or stale, and runs it in its project folder with the arguments; its exit
/// code is the command's. `--list` lists the declared programs, `--fresh`
/// runs its freshness arguments, `--rebuild` compiles it again.
class ToolExecutor extends CommandExecutor {
  ToolExecutor({this.out, this.err});

  /// Where listings go (tests); default stdout.
  final StringSink? out;

  /// Where compile messages go (tests); default stderr.
  final StringSink? err;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':tool runs one program, not per project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final log = err ?? stderr;
    final options = args.optionsFor(toolCommandName);
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = findWorkspaceRootOrNull(start) ?? start;
    final model = await WorkspaceModel.discover(
      root,
      projectRoot: root,
      log: log.writeln,
    );
    final declared = [
      for (final project in model.projects)
        for (final tool
            in (model.projectConfig(project)?.tools ??
                    const <String, ProjectTool>{})
                .values)
          (project: project, tool: tool),
    ];
    if (options['list'] == true) {
      for (final d in declared) {
        sink.writeln(
          '${d.project.id.padRight(10)} ${d.tool.name.padRight(24)} '
          '${d.tool.entry}${d.tool.description.isEmpty ? '' : '  ${d.tool.description}'}',
        );
      }
      sink.writeln('${declared.length} program(s)');
      return const ToolResult.success();
    }
    final positional =
        args.commandArgs[toolCommandName]?.positionalArgs ??
        args.positionalArgs;
    if (positional.isEmpty) {
      return ToolResult.failure(
        'usage: buildkit :tool <name> [args] [-- args]; buildkit :tool --list',
        exitCode: toolExitRefused,
      );
    }
    final name = positional.first;
    final found = _pick(
      [
        for (final d in declared)
          if (d.tool.name == name) d,
      ],
      start,
      args.projectPatterns,
      model,
    );
    if (found.error != null) {
      return ToolResult.failure(found.error!, exitCode: toolExitRefused);
    }
    final project = found.project!;
    final tool = found.tool!;
    final cache = ToolCache(
      p.join(model.paths.join(model.projectScope), toolCacheFolder),
    );
    final CompiledTool compiled;
    try {
      compiled = await cache.ensure(
        projectDir: project.absolutePath,
        projectId: project.id,
        tool: tool,
        force: options['rebuild'] == true,
        log: (m) => log.writeln('[tool] $m'),
      );
    } on ToolCacheException catch (e) {
      return ToolResult.failure('$e', exitCode: toolExitRefused);
    }
    if (compiled.compiled) {
      log.writeln(
        '[tool] compiled ${tool.name} in '
        '${formatDuration(compiled.duration)}',
      );
    }
    final fresh = options['fresh'] == true;
    if (fresh && tool.freshness.isEmpty) {
      return ToolResult.failure(
        '${tool.name} declares no freshness: arguments',
        exitCode: toolExitRefused,
      );
    }
    final programArgs = fresh
        ? tool.freshness
        : [...positional.skip(1), ...args.passthroughArgs];
    if (args.dryRun) {
      sink.writeln(
        '[DRY RUN] ${compiled.binary} ${programArgs.join(' ')} '
        '(in ${project.path})',
      );
      return const ToolResult.success();
    }
    final process = await Process.start(
      compiled.binary,
      programArgs,
      workingDirectory: project.absolutePath,
      mode: out == null
          ? ProcessStartMode.inheritStdio
          : ProcessStartMode.normal,
    );
    if (out != null) {
      await Future.wait([
        process.stdout.transform(systemEncoding.decoder).forEach(sink.write),
        process.stderr.transform(systemEncoding.decoder).forEach(log.write),
      ]);
    }
    final code = await process.exitCode;
    return code == 0
        ? const ToolResult.success()
        : ToolResult.failure(
            '${tool.name} exited with code $code',
            exitCode: code,
          );
  }

  /// The one declaration [candidates] (the programs named so) means: the
  /// project holding [start], else the projects `-p` selects, else the only
  /// one.
  static ({Project? project, ProjectTool? tool, String? error}) _pick(
    List<({Project project, ProjectTool tool})> candidates,
    String start,
    List<String> patterns,
    WorkspaceModel model,
  ) {
    if (candidates.isEmpty) {
      return (
        project: null,
        tool: null,
        error:
            'no project declares a program by that name in its tools: '
            '(buildkit :tool --list)',
      );
    }
    final here = model.projectAt(start);
    for (final c in candidates) {
      if (here != null && c.project.path == here.path) {
        return (project: c.project, tool: c.tool, error: null);
      }
    }
    var narrowed = candidates;
    if (patterns.isNotEmpty) {
      narrowed = [
        for (final c in candidates)
          if (patterns.any((g) {
            final glob = Glob(g, context: p.posix);
            return glob.matches(c.project.id) ||
                glob.matches(c.project.name) ||
                glob.matches(c.project.path);
          }))
            c,
      ];
    }
    if (narrowed.length == 1) {
      return (
        project: narrowed.single.project,
        tool: narrowed.single.tool,
        error: null,
      );
    }
    return (
      project: null,
      tool: null,
      error: narrowed.isEmpty
          ? 'no selected project declares it'
          : 'several projects declare it (${narrowed.map((c) => c.project.id).join(', ')}): '
                'run it in the project or name the project with -p',
    );
  }
}
