import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../execute_placeholder.dart';
import 'pipeline_arguments.dart';
import '../folder/fs_folder.dart';
import '../traversal/build_base.dart';
import '../traversal/command_context.dart';
import 'binary_helpers.dart';
import 'cli_arg_parser.dart';
import 'pipeline_config.dart';
import 'tool_definition.dart';
import 'tool_runner.dart' show formatDuration;
import '../workspace_utils.dart' show isSkippedFolderName;

class PipelineOptionResolver {
  static Map<String, String> resolveEffectiveOptions({
    required Map<String, String> pipelineOptions,
    required Map<String, String> invocationOptions,
    required Map<String, String> commandOptions,
  }) {
    return <String, String>{
      ...pipelineOptions,
      ...invocationOptions,
      ...commandOptions,
    };
  }

  static bool hasDisqualifyingTraversalOptions(CliArgs cliArgs) {
    if (cliArgs.root != null) return true;
    if (cliArgs.projectPatterns.isNotEmpty) return true;
    if (cliArgs.excludePatterns.isNotEmpty) return true;
    if (cliArgs.excludeProjects.isNotEmpty) return true;
    if (cliArgs.groups.isNotEmpty) return true;
    if (cliArgs.natureSelectors.isNotEmpty) return true;
    return false;
  }

  static bool shouldDelegateToNestedWorkspaces(
    CliArgs cliArgs, {
    required bool pipelineOnlyInvocation,
  }) {
    if (hasDisqualifyingTraversalOptions(cliArgs)) {
      return false;
    }
    if (cliArgs.workspaceRecursion) {
      return true;
    }
    return pipelineOnlyInvocation;
  }
}

class ToolPipelineExecutor {
  final ToolDefinition tool;
  final StringSink output;
  final bool verbose;

  final Set<String> _visitedPipelines = <String>{};
  final List<String> _stack = <String>[];

  ToolPipelineExecutor({
    required this.tool,
    required this.output,
    this.verbose = false,
    this.onStep,
    this.stepHandlers = const {},
  });

  /// The tool's step handlers by prefix: a `<prefix> <body>` command runs in
  /// this process through its handler (`ToolRunner.pipelineStepHandlers`).
  final Map<String, PipelineStepHandler> stepHandlers;

  /// Told the time of every step a pipeline runs: the pipeline, the step's
  /// command line (its first line), how long it took, whether it passed.
  /// The run's record takes them as parts.
  final void Function(String pipeline, String step, Duration took, bool ok)?
  onStep;

  Future<bool> executeInvocation({
    required String pipelineName,
    required ToolPipelineConfig config,
    required CliArgs cliArgs,
  }) async {
    final workspaceRoot = p.dirname(config.sourcePath);

    final success = await _executePipelineInWorkspace(
      pipelineName: pipelineName,
      config: config,
      workspaceDir: workspaceRoot,
      cliArgs: cliArgs,
    );
    if (!success) return false;
    if (config.isProject) return true;

    final nestedWorkspaces = _discoverNestedWorkspaces(
      rootDir: workspaceRoot,
      masterFileName: '${tool.configName}_master.yaml',
    );
    if (nestedWorkspaces.isEmpty) return true;

    final shouldDelegate =
        PipelineOptionResolver.shouldDelegateToNestedWorkspaces(
          cliArgs,
          pipelineOnlyInvocation: cliArgs.commands.isEmpty,
        );
    if (!shouldDelegate) {
      return true;
    }

    final disqualified =
        PipelineOptionResolver.hasDisqualifyingTraversalOptions(cliArgs);
    for (final wsDir in nestedWorkspaces) {
      if (disqualified) {
        output.writeln(
          'Skipped workspace: ${p.basename(wsDir)}, global traversal option specified.',
        );
        continue;
      }

      final delegatedArgs = <String>[
        if (cliArgs.verbose) '--verbose',
        if (cliArgs.dryRun) '--dry-run',
        pipelineName,
        if (cliArgs.passthroughArgs.isNotEmpty) ...[
          '--',
          ...cliArgs.passthroughArgs,
        ],
      ];

      if (cliArgs.dryRun || verbose) {
        output.writeln(
          '[PIPELINE] Delegate workspace ${p.basename(wsDir)}: '
          '${tool.name} ${delegatedArgs.join(' ')}',
        );
      }

      if (cliArgs.dryRun) continue;

      final result = await runSelf(tool.name, delegatedArgs, wsDir);
      if (result.stdout.toString().trim().isNotEmpty) {
        output.writeln(result.stdout.toString().trimRight());
      }
      if (result.stderr.toString().trim().isNotEmpty) {
        output.writeln(result.stderr.toString().trimRight());
      }
      if (result.exitCode != 0) {
        output.writeln(
          'Pipeline delegation failed in ${p.basename(wsDir)} '
          '(exit code ${result.exitCode}).',
        );
        return false;
      }
    }

    return true;
  }

  Future<bool> _executePipelineInWorkspace({
    required String pipelineName,
    required ToolPipelineConfig config,
    required String workspaceDir,
    required CliArgs cliArgs,
  }) async {
    final definition = config.pipelines[pipelineName];
    if (definition == null) {
      output.writeln('Unknown pipeline: $pipelineName');
      return false;
    }
    if (_stack.isEmpty && !definition.executable) {
      output.writeln('Pipeline "$pipelineName" is not executable.');
      return false;
    }

    if (_visitedPipelines.contains(pipelineName)) return true;
    if (_stack.contains(pipelineName)) {
      output.writeln(
        'Circular pipeline dependency: ${_stack.join(' -> ')} -> $pipelineName',
      );
      return false;
    }

    _stack.add(pipelineName);
    try {
      for (final before in definition.runBefore) {
        final ok = await _executePipelineInWorkspace(
          pipelineName: before,
          config: config,
          workspaceDir: workspaceDir,
          cliArgs: cliArgs,
        );
        if (!ok) return false;
      }

      final invocationOptions = _invocationOptions(cliArgs);
      // The words after `--`, else the pipeline's own defaults.
      final args = cliArgs.passthroughArgs.isNotEmpty
          ? cliArgs.passthroughArgs
          : definition.defaultArgs;

      final sections = <List<PipelineStepConfig>>[
        definition.precore,
        definition.core,
        definition.postcore,
      ];

      // The time of each command, printed when the pipeline's own steps
      // end (failed or not): the per-step summary of a pipeline run.
      final timings = <(String, Duration, bool)>[];
      final total = Stopwatch()..start();
      try {
        for (final steps in sections) {
          for (final step in steps) {
            for (final command in step.commands) {
              final watch = Stopwatch()..start();
              final ok = await _executeCommand(
                command: command,
                workspaceDir: workspaceDir,
                cliArgs: cliArgs,
                pipelineOptions: definition.globalOptions,
                invocationOptions: invocationOptions,
                args: args,
              );
              timings.add((_firstLine(command.raw), watch.elapsed, ok));
              if (!cliArgs.dryRun) {
                onStep?.call(
                  pipelineName,
                  _firstLine(command.raw),
                  watch.elapsed,
                  ok,
                );
              }
              if (!ok) return false; // fail-fast
            }
          }
        }
      } finally {
        // A dry run measures nothing; its steps are only previewed.
        if (timings.isNotEmpty && !cliArgs.dryRun) {
          output.writeln('');
          output.writeln('=== Pipeline $pipelineName: timing ===');
          for (final (command, took, ok) in timings) {
            output.writeln(
              '  $command  ${formatDuration(took)}${ok ? '' : '  (failed)'}',
            );
          }
          output.writeln('  Total ${formatDuration(total.elapsed)}');
        }
      }

      for (final after in definition.runAfter) {
        final ok = await _executePipelineInWorkspace(
          pipelineName: after,
          config: config,
          workspaceDir: workspaceDir,
          cliArgs: cliArgs,
        );
        if (!ok) return false;
      }

      _visitedPipelines.add(pipelineName);
      return true;
    } finally {
      _stack.removeLast();
    }
  }

  Future<bool> _executeCommand({
    required PipelineCommandSpec command,
    required String workspaceDir,
    required CliArgs cliArgs,
    required Map<String, String> pipelineOptions,
    required Map<String, String> invocationOptions,
    List<String> args = const [],
  }) async {
    // A shell step's arguments quoted for the shell it runs in.
    String forShell(String body) => tomExpandPipelineArgs(
      body,
      args,
      quote: Platform.isWindows ? tomCmdQuote : tomPosixShellQuote,
    );
    if (command.handler != null) {
      return _runHandler(command, workspaceDir, cliArgs, args);
    }
    switch (command.prefix) {
      case PipelineCommandPrefix.shell:
        return _runShell(forShell(command.body), workspaceDir, cliArgs.dryRun);
      case PipelineCommandPrefix.shellScan:
        return _runShellScan(forShell(command.body), workspaceDir, cliArgs);
      case PipelineCommandPrefix.stdin:
        return _runStdin(forShell(command.body), workspaceDir, cliArgs.dryRun);
      case PipelineCommandPrefix.print:
        return _runPrint(
          tomExpandPipelineArgs(command.body, args, quote: (a) => a),
          workspaceDir,
        );
      case PipelineCommandPrefix.tool:
        return _runToolCommand(
          command.body,
          workspaceDir,
          cliArgs,
          pipelineOptions,
          invocationOptions,
          args,
        );
    }
  }

  /// Build a placeholder context for workspace-level commands (shell, stdin).
  ///
  /// Uses the workspace root as both root and folder, so placeholders like
  /// `%{root}`, `%{current-os}`, `%{current-platform}`, `%{folder.name}` etc.
  /// are available in shell and stdin pipeline commands.
  ExecutePlaceholderContext _workspacePlaceholderContext(String workspaceDir) {
    return ExecutePlaceholderContext(
      rootPath: workspaceDir,
      folder: FsFolder(path: workspaceDir),
    );
  }

  Future<bool> _runShell(String body, String workspaceDir, bool dryRun) async {
    final raw = body.trim();
    if (raw.isEmpty) {
      output.writeln('Invalid empty shell command.');
      return false;
    }

    final ctx = _workspacePlaceholderContext(workspaceDir);
    final command = ExecutePlaceholderResolver.resolveCommand(
      raw,
      ctx,
      skipUnknown: true,
    );

    if (dryRun || verbose) {
      // Mark dry-run previews with a `[DRY RUN]` indicator so they are
      // unambiguous (a real command may also produce no output). Verbose real
      // runs keep the bare `[PIPELINE:shell]` marker. Consistent with the
      // mklink / versioner executors' `[DRY RUN]` prefix.
      final prefix = dryRun ? '[DRY RUN] ' : '';
      output.writeln('$prefix[PIPELINE:shell] $command');
    }
    if (dryRun) return true;

    // Use streaming for live output
    final exitCode = await _runShellStreaming(command, workspaceDir);
    return exitCode == 0;
  }

  Future<bool> _runStdin(String body, String workspaceDir, bool dryRun) async {
    // body format: first line is the shell command, remaining lines are stdin
    // content that will be piped to that command.
    final newlineIdx = body.indexOf('\n');
    final rawCommand = (newlineIdx == -1 ? body : body.substring(0, newlineIdx))
        .trim();
    final stdinContent = newlineIdx == -1 ? '' : body.substring(newlineIdx + 1);

    if (rawCommand.isEmpty) {
      output.writeln('Invalid empty stdin command.');
      return false;
    }

    final ctx = _workspacePlaceholderContext(workspaceDir);
    final command = ExecutePlaceholderResolver.resolveCommand(
      rawCommand,
      ctx,
      skipUnknown: true,
    );

    if (dryRun || verbose) {
      // See `_runShell`: dry-run previews carry a `[DRY RUN]` indicator;
      // verbose real runs keep the bare `[PIPELINE:stdin]` marker.
      final prefix = dryRun ? '[DRY RUN] ' : '';
      output.writeln('$prefix[PIPELINE:stdin] $command');
      if (stdinContent.isNotEmpty) {
        for (final line in stdinContent.split('\n')) {
          output.writeln('  | $line');
        }
      }
    }
    if (dryRun) return true;

    final process = Platform.isWindows
        ? await Process.start(
            'cmd',
            tomCmdArguments(command),
            workingDirectory: workspaceDir,
            environment: tomCmdEnvironment(),
          )
        : await Process.start('/bin/bash', [
            '-lc',
            command,
          ], workingDirectory: workspaceDir);
    if (stdinContent.isNotEmpty) {
      process.stdin.write(stdinContent);
    }
    await process.stdin.close();

    final stdoutFuture = process.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final stderrFuture = process.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .join();
    final exitCode = await process.exitCode;
    final out = await stdoutFuture;
    final err = await stderrFuture;

    if (out.trimRight().isNotEmpty) {
      output.writeln(out.trimRight());
    }
    if (err.trimRight().isNotEmpty) {
      output.writeln(err.trimRight());
    }
    return exitCode == 0;
  }

  Future<bool> _runShellScan(
    String body,
    String workspaceDir,
    CliArgs cliArgs,
  ) async {
    final command = body.trim();
    if (command.isEmpty) {
      output.writeln('Invalid empty shell-scan command.');
      return false;
    }

    final traversal = cliArgs.toProjectTraversalInfo(
      executionRoot: workspaceDir,
    );

    final result = await BuildBase.traverse(
      info: traversal,
      requiredNatures: const {FsFolder},
      run: (CommandContext context) async {
        final placeholderCtx = ExecutePlaceholderContext.fromCommandContext(
          context,
          workspaceDir,
        );
        final resolved = ExecutePlaceholderResolver.resolveCommand(
          command,
          placeholderCtx,
          skipUnknown: true,
        );

        if (cliArgs.dryRun || verbose) {
          output.writeln(
            '[PIPELINE:shell-scan] ${context.relativePath}: $resolved',
          );
        }
        if (cliArgs.dryRun) return true;

        // Use streaming for live output
        final exitCode = await _runShellStreaming(resolved, context.path);
        return exitCode == 0;
      },
      verbose: verbose,
      allowUnmatchedProjectPatterns: cliArgs.allowEmpty,
    );

    // A shell-scan over a selection that was never found ran the command
    // nowhere. Report the selector rather than let the step pass for having
    // done nothing.
    if (result.hasUnmatchedSelectors && !cliArgs.allowEmpty) {
      if (result.unmatchedProjectPatterns.isNotEmpty) {
        output.writeln(
          'Error: ${describeUnmatchedProjectPatterns(result.unmatchedProjectPatterns, scanRoot: traversal.absoluteScanRoot)}',
        );
      }
      if (result.unmatchedGroups.isNotEmpty) {
        output.writeln(
          'Error: ${describeUnmatchedGroups(result.unmatchedGroups, scanRoot: traversal.absoluteScanRoot)}',
        );
      }
      if (result.unmatchedNatures.isNotEmpty) {
        output.writeln(
          'Error: ${describeUnmatchedNatures(result.unmatchedNatures, scanRoot: traversal.absoluteScanRoot)}',
        );
      }
      output.writeln('Use --allow-empty if matching nothing is intended.');
      return false;
    }

    return result.allSucceeded;
  }

  Future<bool> _runToolCommand(
    String body,
    String workspaceDir,
    CliArgs cliArgs,
    Map<String, String> pipelineOptions,
    Map<String, String> invocationOptions, [
    List<String> args = const [],
  ]) async {
    // Each argument one token, as given: no shell reads it.
    final tokens = tomExpandPipelineArgTokens(_tokenize(body), args);
    if (tokens.isEmpty) {
      output.writeln('Invalid empty tool-prefixed pipeline command.');
      return false;
    }

    final commandLevelOptions = _extractLongOptions(tokens);
    final mergedOptions = PipelineOptionResolver.resolveEffectiveOptions(
      pipelineOptions: pipelineOptions,
      invocationOptions: invocationOptions,
      commandOptions: commandLevelOptions,
    );

    final prepended = _optionsToArgs(mergedOptions, existingTokens: tokens);
    final argv = <String>[...prepended, ...tokens];

    if (cliArgs.dryRun || verbose) {
      output.writeln(
        '[PIPELINE:${tool.pipelineName}] ${tool.name} ${argv.join(' ')}',
      );
    }
    if (cliArgs.dryRun) return true;

    // Use streaming to show output as it happens
    final exitCode = await runBinaryStreaming(tool.name, argv, workspaceDir);
    return exitCode == 0;
  }

  Future<bool> _runHandler(
    PipelineCommandSpec command,
    String workspaceDir,
    CliArgs cliArgs, [
    List<String> args = const [],
  ]) async {
    final handler = stepHandlers[command.handler];
    if (handler == null) {
      output.writeln('No step handler for "${command.handler}".');
      return false;
    }
    // Quoted as tomSplitCommandWords reads the body back into words.
    final body = tomExpandPipelineArgs(
      command.body,
      args,
      quote: tomPosixShellQuote,
    );
    if (cliArgs.dryRun || verbose) {
      final prefix = cliArgs.dryRun ? '[DRY RUN] ' : '';
      output.writeln('$prefix[PIPELINE:${command.handler}] $body');
    }
    if (cliArgs.dryRun) return true;
    return handler(
      PipelineStepRequest(
        body: body,
        workspaceDir: workspaceDir,
        verbose: verbose,
        output: output,
        arguments: args,
      ),
    );
  }

  Future<bool> _runPrint(String body, String workspaceDir) async {
    final ctx = _workspacePlaceholderContext(workspaceDir);
    final message = ExecutePlaceholderResolver.resolveCommand(
      body,
      ctx,
      skipUnknown: true,
    );
    output.writeln(message);
    return true;
  }

  Map<String, String> _invocationOptions(CliArgs cliArgs) {
    final map = <String, String>{
      if (cliArgs.verbose) 'verbose': 'true',
      if (cliArgs.dryRun) 'dry-run': 'true',
      if (cliArgs.root != null) 'root': cliArgs.root!,
      if (cliArgs.scan != null) 'scan': cliArgs.scan!,
      if (cliArgs.recursive) 'recursive': 'true',
      if (cliArgs.notRecursive) 'not-recursive': 'true',
      if (cliArgs.projectPatterns.isNotEmpty)
        'project': cliArgs.projectPatterns.join(','),
      if (cliArgs.excludePatterns.isNotEmpty)
        'exclude': cliArgs.excludePatterns.join(','),
      if (cliArgs.excludeProjects.isNotEmpty)
        'exclude-projects': cliArgs.excludeProjects.join(','),
      if (cliArgs.groups.isNotEmpty) 'group': cliArgs.groups.join(','),
      if (cliArgs.natureSelectors.isNotEmpty)
        'nature': cliArgs.natureSelectors.join(','),
      if (cliArgs.modes.isNotEmpty) 'modes': cliArgs.modes.join(','),
    };
    return map;
  }

  /// The short forms of the options [_invocationOptions] forwards.
  static const _shortKeys = {
    'v': 'verbose',
    'n': 'dry-run',
    'R': 'root',
    's': 'scan',
    'r': 'recursive',
    'p': 'project',
    'x': 'exclude',
  };

  List<String> _optionsToArgs(
    Map<String, String> options, {
    required List<String> existingTokens,
  }) {
    // A step's own option wins over the run's, in its long or short form
    // (`--scan` / `-s`): appending the run's would give it twice, which the
    // parser refuses (build_completion30).
    final existingKeys = {
      for (final t in existingTokens)
        if (t.startsWith('--'))
          t.substring(2).split('=').first
        else if (t.length >= 2 && t.startsWith('-') && _shortKeys[t[1]] != null)
          _shortKeys[t[1]]!,
    };

    final keys = options.keys.toList()..sort();
    final args = <String>[];
    for (final key in keys) {
      if (existingKeys.contains(key)) continue;
      final value = options[key] ?? 'true';
      if (value == 'true') {
        args.add('--$key');
      } else {
        args.add('--$key=$value');
      }
    }
    return args;
  }

  Map<String, String> _extractLongOptions(List<String> tokens) {
    final options = <String, String>{};
    for (var index = 0; index < tokens.length; index++) {
      final token = tokens[index];
      if (!token.startsWith('--')) continue;
      final withoutPrefix = token.substring(2);
      if (withoutPrefix.contains('=')) {
        final parts = withoutPrefix.split('=');
        options[parts.first] = parts.skip(1).join('=');
      } else {
        final next = index + 1 < tokens.length ? tokens[index + 1] : null;
        if (next != null && !next.startsWith('-')) {
          options[withoutPrefix] = next;
        } else {
          options[withoutPrefix] = 'true';
        }
      }
    }
    return options;
  }

  List<String> _tokenize(String input) {
    final matches = RegExp(r'''("[^"]*"|'[^']*'|\S+)''').allMatches(input);
    return matches.map((m) => m.group(0)!).map((s) {
      if ((s.startsWith('"') && s.endsWith('"')) ||
          (s.startsWith("'") && s.endsWith("'"))) {
        return s.substring(1, s.length - 1);
      }
      return s;
    }).toList();
  }

  /// Run a shell command with streaming output directly to stdout/stderr.
  ///
  /// Uses [ProcessStartMode.inheritStdio] to connect the child process's
  /// stdin/stdout/stderr directly to the parent's.
  Future<int> _runShellStreaming(String command, String dir) async {
    final process = Platform.isWindows
        ? await Process.start(
            'cmd',
            tomCmdArguments(command),
            workingDirectory: dir,
            environment: tomCmdEnvironment(),
            mode: ProcessStartMode.inheritStdio,
          )
        : await Process.start(
            '/bin/bash',
            ['-lc', command],
            workingDirectory: dir,
            mode: ProcessStartMode.inheritStdio,
          );
    return process.exitCode;
  }

  /// Directories that should never be treated as nested workspaces.
  /// Covers test fixtures, build outputs, and generated directories.
  static const _nestedWsSkipNames = {
    'test',
    'build',
    'node_modules',
    'example',
  };

  List<String> _discoverNestedWorkspaces({
    required String rootDir,
    required String masterFileName,
  }) {
    final result = <String>[];
    final root = Directory(rootDir);
    if (!root.existsSync()) return result;

    void walk(Directory dir) {
      try {
        for (final entity in dir.listSync(followLinks: false)) {
          if (entity is! Directory) continue;
          final name = p.basename(entity.path);
          if (isSkippedFolderName(name) || _nestedWsSkipNames.contains(name)) {
            continue;
          }
          // A skip file leaves the folder out, a workspace in it included.
          if (File(p.join(entity.path, 'tom_skip.yaml')).existsSync() ||
              File(
                p.join(entity.path, '${tool.configName}_skip.yaml'),
              ).existsSync()) {
            continue;
          }

          final master = File(p.join(entity.path, masterFileName));
          if (master.existsSync()) {
            result.add(entity.path);
            continue;
          }
          walk(entity);
        }
      } catch (_) {}
    }

    walk(root);
    return result;
  }
}

/// [command]'s first line, with ` …` when it has more: a multi-line step
/// (`stdin` with its piped text) is named, not repeated.
String _firstLine(String command) {
  final lines = command.trim().split('\n');
  return lines.length == 1 ? lines.first : '${lines.first.trimRight()} …';
}

/// What a step handler gets: the command's text after its prefix, the
/// workspace folder it runs in, and where to write.
class PipelineStepRequest {
  const PipelineStepRequest({
    required this.body,
    required this.workspaceDir,
    required this.verbose,
    required this.output,
    this.arguments = const [],
  });

  /// The command's text after its prefix, the pipeline arguments it names
  /// (`%{args}`) written in, each quoted as [tomSplitCommandWords] reads it
  /// back.
  final String body;

  /// The pipeline's arguments (the words after `--`, else its
  /// `defaultArgs:`), whether the command names them or not.
  final List<String> arguments;
  final String workspaceDir;
  final bool verbose;
  final StringSink output;
}

/// Runs one `<prefix> <body>` pipeline command in the tool's process;
/// answers whether it passed.
typedef PipelineStepHandler =
    Future<bool> Function(PipelineStepRequest request);
