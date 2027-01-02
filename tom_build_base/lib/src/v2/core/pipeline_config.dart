import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import '../workspace_utils.dart';
import 'pipeline_arguments.dart';
import 'tool_definition.dart';

/// How a pipeline command runs: as the tool's own command, a shell command,
/// a shell command per project, a shell command with stdin, or a printed
/// line. A step handler's command (`PipelineCommandSpec.handler`) is none of
/// these.
enum PipelineCommandPrefix { tool, shell, shellScan, stdin, print }

class PipelineCommandSpec {
  final String raw;
  final PipelineCommandPrefix prefix;
  final String body;

  /// The prefix of the step handler that runs it (`d4rt`), or null.
  ///
  /// Why its [prefix] is then `print`: the enum is switched over
  /// exhaustively by published tools, so it gets no new value; a consumer
  /// that does not know step handlers only prints such a command.
  final String? handler;

  const PipelineCommandSpec({
    required this.raw,
    required this.prefix,
    required this.body,
    this.handler,
  });
}

class PipelineStepConfig {
  final List<PipelineCommandSpec> commands;

  const PipelineStepConfig({required this.commands});
}

class PipelineDefinition {
  final bool executable;

  /// The arguments the pipeline's steps get (`%{args}`, pipeline_arguments)
  /// when the command line gives none after `--` (`defaultArgs:`).
  final List<String> defaultArgs;
  final List<String> runBefore;
  final List<String> runAfter;
  final Map<String, String> globalOptions;
  final List<PipelineStepConfig> precore;
  final List<PipelineStepConfig> core;
  final List<PipelineStepConfig> postcore;

  const PipelineDefinition({
    this.executable = true,
    this.defaultArgs = const [],
    this.runBefore = const [],
    this.runAfter = const [],
    this.globalOptions = const {},
    this.precore = const [],
    this.core = const [],
    this.postcore = const [],
  });
}

class ToolPipelineConfig {
  final String sourcePath;
  final Map<String, PipelineDefinition> pipelines;

  /// The pipelines of one project (`pipelines:` of its `<tool>.yaml`,
  /// [ToolPipelineConfigLoader.loadProject]): they run in the project's
  /// folder and are never delegated to nested workspaces.
  final bool isProject;

  const ToolPipelineConfig({
    required this.sourcePath,
    required this.pipelines,
    this.isProject = false,
  });

  bool get hasPipelines => pipelines.isNotEmpty;
}

class PipelineCommandPrefixParser {
  /// [handlers] are the prefixes of the step handlers the tool registers
  /// (`ToolRunner.pipelineStepHandlers`); a command starting with one is a
  /// handler command ([PipelineCommandSpec.handler]).
  static PipelineCommandSpec? parse(
    String rawCommand, {
    required String toolPrefix,
    Set<String> handlers = const {},
  }) {
    final trimmed = rawCommand.trim();
    if (trimmed.isEmpty) return null;

    final firstSpace = trimmed.indexOf(RegExp(r'\s'));
    final prefixToken = firstSpace == -1
        ? trimmed
        : trimmed.substring(0, firstSpace);
    final body = firstSpace == -1 ? '' : trimmed.substring(firstSpace).trim();

    if (prefixToken == toolPrefix) {
      return PipelineCommandSpec(
        raw: rawCommand,
        prefix: PipelineCommandPrefix.tool,
        body: body,
      );
    }
    if (prefixToken == 'shell') {
      return PipelineCommandSpec(
        raw: rawCommand,
        prefix: PipelineCommandPrefix.shell,
        body: body,
      );
    }
    if (prefixToken == 'shell-scan') {
      return PipelineCommandSpec(
        raw: rawCommand,
        prefix: PipelineCommandPrefix.shellScan,
        body: body,
      );
    }
    if (prefixToken == 'stdin') {
      // body may be multiline: first line is the shell command,
      // remaining lines are stdin content piped to that command.
      return PipelineCommandSpec(
        raw: rawCommand,
        prefix: PipelineCommandPrefix.stdin,
        body: body,
      );
    }
    if (prefixToken == 'print') {
      return PipelineCommandSpec(
        raw: rawCommand,
        prefix: PipelineCommandPrefix.print,
        body: body,
      );
    }
    if (handlers.contains(prefixToken)) {
      return PipelineCommandSpec(
        raw: rawCommand,
        prefix: PipelineCommandPrefix.print,
        body: body,
        handler: prefixToken,
      );
    }

    return null;
  }
}

class ToolPipelineConfigLoader {
  static bool isEligible({
    required ToolDefinition tool,
    required String fromDirectory,
  }) {
    if (tool.mode != ToolMode.multiCommand) return false;
    return _findMasterFile(tool.configName, fromDirectory) != null;
  }

  /// [handlers]: the prefixes of the tool's step handlers
  /// (`ToolRunner.pipelineStepHandlers`), accepted as commands.
  static ToolPipelineConfig? load({
    required ToolDefinition tool,
    String? fromDirectory,
    Set<String> handlers = const {},
  }) {
    final dir = fromDirectory ?? Directory.current.path;
    if (!isEligible(tool: tool, fromDirectory: dir)) return null;

    final masterFile = _findMasterFile(tool.configName, dir);
    if (masterFile == null || !masterFile.existsSync()) return null;

    final parsed = loadYaml(masterFile.readAsStringSync());
    if (parsed is! YamlMap) return null;

    final root = parsed;
    final toolSection = root[tool.configName] is YamlMap
        ? root[tool.configName] as YamlMap
        : null;

    final pipelinesNode =
        _extractPipelinesMap(root) ??
        (toolSection != null ? _extractPipelinesMap(toolSection) : null);
    if (pipelinesNode == null) {
      return ToolPipelineConfig(
        sourcePath: masterFile.path,
        pipelines: const {},
      );
    }

    return ToolPipelineConfig(
      sourcePath: masterFile.path,
      pipelines: parsePipelines(
        pipelinesNode,
        toolPrefix: tool.pipelineName,
        handlers: handlers,
      ),
    );
  }

  /// The `pipelines:` of the project holding [fromDirectory] (default the
  /// current folder): the `<tool>.yaml` of that folder or the nearest one
  /// above it, below the workspace root; null when there is no such project
  /// file. Same steps and options as the workspace's pipelines.
  static ToolPipelineConfig? loadProject({
    required ToolDefinition tool,
    String? fromDirectory,
    Set<String> handlers = const {},
  }) {
    if (tool.mode != ToolMode.multiCommand) return null;
    final file = findProjectFile(
      tool.configName,
      fromDirectory ?? Directory.current.path,
    );
    if (file == null) return null;
    final parsed = loadYaml(file.readAsStringSync());
    final node = parsed is YamlMap ? _extractPipelinesMap(parsed) : null;
    return ToolPipelineConfig(
      sourcePath: file.path,
      pipelines: node == null
          ? const {}
          : parsePipelines(
              node,
              toolPrefix: tool.pipelineName,
              handlers: handlers,
            ),
      isProject: true,
    );
  }

  /// The `<toolName>.yaml` of [fromDirectory] or the nearest folder above
  /// it, strictly below the workspace root (`<toolName>_master.yaml`); null
  /// outside a workspace or a project.
  static File? findProjectFile(String toolName, String fromDirectory) {
    final root = findWorkspaceRootOrNull(fromDirectory);
    if (root == null) return null;
    final rootDir = p.normalize(p.absolute(root));
    var dir = p.normalize(p.absolute(fromDirectory));
    while (dir != rootDir && p.isWithin(rootDir, dir)) {
      final file = File(p.join(dir, '$toolName.yaml'));
      if (file.existsSync()) return file;
      dir = p.dirname(dir);
    }
    return null;
  }

  /// The pipelines of a `pipelines:` map, by name; a step command that is
  /// none of the allowed prefixes throws [FormatException].
  static Map<String, PipelineDefinition> parsePipelines(
    YamlMap node, {
    required String toolPrefix,
    Set<String> handlers = const {},
  }) {
    final pipelines = <String, PipelineDefinition>{};
    for (final entry in node.entries) {
      final value = entry.value;
      if (value is! YamlMap) continue;
      pipelines[entry.key.toString()] = _parsePipeline(
        value,
        toolPrefix,
        handlers,
      );
    }
    return pipelines;
  }

  static File? _findMasterFile(String toolName, String fromDirectory) {
    final root = findWorkspaceRootOrNull(fromDirectory);
    if (root == null) return null;
    final file = File('$root/${toolName}_master.yaml');
    return file.existsSync() ? file : null;
  }

  static YamlMap? _extractPipelinesMap(YamlMap container) {
    final direct = container['pipelines'];
    if (direct is YamlMap) return direct;

    final requiredEnv = container['required-environment'];
    if (requiredEnv is YamlMap) {
      final nested = requiredEnv['pipelines'];
      if (nested is YamlMap) return nested;
    }

    return null;
  }

  static PipelineDefinition _parsePipeline(
    YamlMap yaml,
    String toolPrefix,
    Set<String> handlers,
  ) {
    return PipelineDefinition(
      executable: yaml['executable'] as bool? ?? true,
      defaultArgs: _parseArgs(yaml['defaultArgs']),
      runBefore: _parseStringList(yaml['runBefore']),
      runAfter: _parseStringList(yaml['runAfter']),
      globalOptions: _parseStringMap(yaml['global-options']),
      precore: _parseSteps(yaml['precore'], toolPrefix, handlers),
      core: _parseSteps(yaml['core'], toolPrefix, handlers),
      postcore: _parseSteps(yaml['postcore'], toolPrefix, handlers),
    );
  }

  static List<PipelineStepConfig> _parseSteps(
    dynamic value,
    String toolPrefix,
    Set<String> handlers,
  ) {
    if (value is! YamlList) return const [];

    final steps = <PipelineStepConfig>[];
    for (final item in value) {
      if (item is! YamlMap) continue;
      final commandsRaw = item['commands'];
      if (commandsRaw is! YamlList) continue;

      final commands = <PipelineCommandSpec>[];
      for (final commandRaw in commandsRaw) {
        final text = commandRaw.toString();
        final parsed = PipelineCommandPrefixParser.parse(
          text,
          toolPrefix: toolPrefix,
          handlers: handlers,
        );
        if (parsed == null) {
          // The command does not start with any recognised prefix, so it is
          // neither a built-in tool command (prefixed with the tool name) nor
          // an explicitly allowed shell/stdin/print command. Rejecting it here
          // is a security boundary: an unprefixed command such as "rm -rf /"
          // must never reach process execution. The wording mentions both
          // "Unknown command" and "Only built-in" so callers and tests can
          // recognise the rejection.
          throw FormatException(
            'Unknown command "$text" in pipeline. Only built-in tool commands '
            '(prefixed with "$toolPrefix ") or shell, shell-scan, stdin, print '
            '${handlers.isEmpty ? '' : '${handlers.join(', ')} '}'
            'commands are allowed.',
          );
        }
        commands.add(parsed);
      }

      steps.add(PipelineStepConfig(commands: commands));
    }

    return steps;
  }

  /// `defaultArgs:`: a list of arguments as written, or one string split
  /// into words as a shell splits them (`:test ':docs extra'`).
  static List<String> _parseArgs(dynamic value) {
    if (value is String) return tomSplitCommandWords(value);
    if (value is YamlList) return [for (final e in value) '$e'];
    return const [];
  }

  static List<String> _parseStringList(dynamic value) {
    if (value == null) return const [];
    if (value is String) {
      return value
          .split(',')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    if (value is YamlList) {
      return value.map((e) => e.toString()).toList();
    }
    return const [];
  }

  static Map<String, String> _parseStringMap(dynamic value) {
    if (value is! YamlMap) return const {};
    final result = <String, String>{};
    for (final entry in value.entries) {
      result[entry.key.toString()] = entry.value.toString();
    }
    return result;
  }
}
