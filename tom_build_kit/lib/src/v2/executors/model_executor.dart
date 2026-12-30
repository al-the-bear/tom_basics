/// Native v2 executor of the Buildkit Editor's `:model` command (the
/// workspace model, as JSON with `--json`). The editor calls it as it calls
/// `:projects`; its edit commands are tom_build_kit_base's
/// (`config_edit_executor.dart`).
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
