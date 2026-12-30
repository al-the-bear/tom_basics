/// Native v2 executors of the Buildkit Editor's commands: `:model` (the
/// workspace model, as JSON with `--json`) and `:config-set`, `:config-add`,
/// `:config-remove` (one edit of a `buildkit_master.yaml` or `buildkit.yaml`,
/// comments and layout kept). The editor calls them as it calls `:projects`.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:tom_aibuild_base/tom_aibuild_base.dart';
import 'package:tom_build_kit_base/tom_build_kit_base.dart';
import 'package:tom_build_base/tom_build_base_v2.dart';

import '../../version.versioner.dart';

/// The name of the model command.
const String modelCommandName = 'model';

/// The names of the edit commands.
const String configSetCommandName = 'config-set';
const String configAddCommandName = 'config-add';
const String configRemoveCommandName = 'config-remove';

/// Exit code of an edit that was refused or could not be made.
const int configEditExitRefused = 2;

/// Prints the workspace model: a summary, or with `--json` the JSON of
/// `buildkit_model.schema.json` (stdout holds only the JSON).
class ModelExecutor extends CommandExecutor {
  ModelExecutor({this.out, this.rules = builtinRules});

  /// Where the output goes (tests); default stdout.
  final StringSink? out;

  /// The rules whose declarations and effective settings the JSON carries.
  final List<CheckRule> rules;

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':model reads the whole workspace, not per project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(modelCommandName);
    final start = p.normalize(p.absolute(args.root ?? Directory.current.path));
    final root = findWorkspaceRootOrNull(start) ?? start;
    final model = await WorkspaceModel.discover(
      root,
      projectRoot: root,
      log: stderr.writeln,
    );
    final json = modelToJson(
      model,
      rules: rules,
      toolVersion: BuildkitVersionInfo.versionShort,
    );
    if (options['json'] == true) {
      sink.writeln(const JsonEncoder.withIndent('  ').convert(json));
      return const ToolResult.success();
    }
    int count(String key) => (json[key]! as List).length;
    sink
      ..writeln('Tom root:          ${model.root.path}')
      ..writeln('workspace folder:  ${model.projectScope}')
      ..writeln('workspace folders: ${count('workspaceFolders')}')
      ..writeln('repositories:      ${count('repositories')}')
      ..writeln('projects:          ${count('projects')}')
      ..writeln('build files:       ${count('configFiles')}')
      ..writeln('rules:             ${count('rules')}')
      ..writeln('quests:            ${count('quests')}')
      ..writeln(
        'problems:          ${count('problems')} discovery, '
        '${count('configProblems')} configuration',
      )
      ..writeln('notes:             ${model.notes.length} repos.yaml');
    if (args.verbose) {
      for (final x in model.problems) {
        sink.writeln('  $x');
      }
      for (final x in model.notes) {
        sink.writeln('  note: $x');
      }
      for (final x in model.configProblems) {
        sink.writeln('  ${x.file} ${x.key}: ${x.message}');
      }
    }
    return const ToolResult.success();
  }
}

/// One edit of a build file: `:config-set <file> <pointer> <value>`,
/// `:config-add <file> <pointer> <value>`,
/// `:config-remove <file> <pointer> [<value>]`.
class ConfigEditExecutor extends CommandExecutor {
  ConfigEditExecutor(this.op, {this.out});

  final ConfigEditOp op;

  /// Where the report goes (tests); default stdout.
  final StringSink? out;

  String get _name => switch (op) {
    ConfigEditOp.set => configSetCommandName,
    ConfigEditOp.add => configAddCommandName,
    ConfigEditOp.remove => configRemoveCommandName,
  };

  @override
  Future<ItemResult> execute(CommandContext context, CliArgs args) async =>
      ItemResult.failure(
        path: context.path,
        name: context.name,
        error: ':$_name edits the file it names, not per project',
      );

  @override
  Future<ToolResult> executeWithoutTraversal(CliArgs args) async {
    final sink = out ?? stdout;
    final options = args.optionsFor(_name);
    final json = options['json'] == true;
    final positional =
        args.commandArgs[_name]?.positionalArgs ?? args.positionalArgs;
    final rawValue =
        options['value'] as String? ??
        (positional.length > 2 ? positional[2] : null);
    final needsValue = op != ConfigEditOp.remove;
    if (positional.length < 2 || (needsValue && rawValue == null)) {
      return _refuse(
        sink,
        json,
        'usage: buildkit :$_name <file> <pointer>'
        '${needsValue ? ' <value>' : ' [<value>]'}',
      );
    }
    final base = args.root ?? Directory.current.path;
    final file = p.isAbsolute(positional[0])
        ? positional[0]
        : p.join(base, positional[0]);
    try {
      final result = editConfigFile(
        file,
        op,
        positional[1],
        value: rawValue == null
            ? null
            : parseConfigValue(rawValue, asString: options['string'] == true),
        hasValue: rawValue != null,
        force: options['force'] == true,
        dryRun: args.dryRun,
      );
      _report(sink, json, result, args.dryRun);
      if (result.refused) {
        return ToolResult.failure(
          ':$_name refused: the edit breaks the file\'s schema (--force '
          'writes it anyway)',
          exitCode: configEditExitRefused,
        );
      }
      return const ToolResult.success();
    } on ConfigEditException catch (e) {
      return _refuse(sink, json, e.message);
    }
  }

  ToolResult _refuse(StringSink sink, bool json, String message) {
    if (json) {
      sink.writeln(jsonEncode({'ok': false, 'error': message}));
    }
    return ToolResult.failure(message, exitCode: configEditExitRefused);
  }

  void _report(
    StringSink sink,
    bool json,
    ConfigEditResult result,
    bool dryRun,
  ) {
    if (json) {
      sink.writeln(
        const JsonEncoder.withIndent(
          '  ',
        ).convert({'ok': !result.refused, ...result.toJson()}),
      );
      return;
    }
    final where = '/${result.keyPath.map(pointerSegment).join('/')}';
    final state = !result.changed
        ? 'unchanged'
        : result.refused
        ? 'refused'
        : dryRun
        ? 'would change'
        : 'written';
    sink.writeln('$state: ${result.file} ($_name $where)');
    for (final v in result.introduced) {
      sink.writeln('  schema: $v');
    }
    if (dryRun && result.changed) sink.write(result.text);
  }
}
